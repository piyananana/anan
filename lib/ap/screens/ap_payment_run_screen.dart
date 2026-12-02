// lib/ap/screens/ap_payment_run_screen.dart
// lib/ap/screens/ap_payment_run_screen.dart — ข้อมูลขออนุมัติจ่าย แบบ IM design B (user 2026-12-02, project_ap_redesign_parts ส่วนที่ 2)
//   ซ้าย: ใบขออนุมัติจ่าย (ค้นหา ชิปสถานะ ที่ลบแล้ว) · ขวา: แถบหัวพร้อมปุ่มตามสถานะ (ปุ่มที่ทำไม่ได้ล็อกพร้อมเหตุผล),
//   ตัวเลขสรุป (ยอดจ่าย จ่ายบางส่วน ไม่มีบัญชีธนาคาร เกินกำหนด), การ์ดการจ่าย, แท็บ รายการ (จัดกลุ่มผู้ขาย) / รายการบัญชี / การอนุมัติ / ประวัติ
//   ตรรกะเดิมทั้งหมด: บันทึก ส่งอนุมัติ ถอย/ยกเลิก/ลบพร้อมเหตุผล ส่งชำระ (บันทึกร่าง/ผ่านรายการ) พิมพ์ RA สร้างไฟล์ธนาคาร
//   ใบที่อยู่ในใบขออนุมัติจ่าย/ชุดจ่ายอื่นที่ยังไม่จ่ายเลือกไม่ได้ (backend กันซ้ำ — utils/apPayGuard.js)
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../../widgets/zoomable_pdf_preview.dart';

import 'package:provider/provider.dart';
import '../models/ap_payment_run.dart';
import '../models/ap_vendor.dart';
import '../services/ap_payment_run_service.dart';
import '../services/ap_vendor_service.dart';
import '../../cm/models/cm_bank_file_format.dart';
import '../../cm/services/cm_bank_file_format_service.dart';
import '../../cm/models/cm_payment_method.dart';
import '../../cm/services/cm_payment_method_service.dart';
import '../../cm/models/cm_checkbook.dart';
import '../../cm/services/cm_checkbook_service.dart';
import '../../sa/models/sa_module_document.dart';
import '../../sa/models/sa_document_reverse_log.dart';
import '../../sa/widgets/sa_document_reverse_widgets.dart';
import '../../sa/services/sa_module_document_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_app_l10n.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../utils/date_utils.dart';
import '../../utils/file_download.dart';
import '../../sa/widgets/sa_doc_approval_panel.dart';
import '../../cd/services/cd_currency_service.dart';
import '../../utils/dot_matrix_pdf.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../../sa/widgets/sa_report_kit.dart';

final _fmt = NumberFormat('#,##0.00');
final _dateFmt = DateFormat('dd/MM/yyyy');
String _fmtDate(DateTime? d) => d == null ? '' : _dateFmt.format(d);

// ── Status helpers ────────────────────────────────────────────────────────────
Color _statusColor(String s) {
  switch (s) {
    case 'Draft':     return Colors.grey;
    case 'Submitted': return Colors.orange[700]!;
    case 'Approved':  return Colors.green[700]!;
    case 'Rejected':  return Colors.red[700]!;
    case 'Completed': return Colors.blue[700]!;
    case 'Void':      return Colors.grey[600]!;
    case 'Deleted':   return Colors.brown;
    default:          return Colors.grey;
  }
}

Widget _statusChip(String s, bool isEnglish) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
          color: _statusColor(s).withOpacity(0.15),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: _statusColor(s).withOpacity(0.6))),
      child: Text(apPaymentRunStatusLabel(s, isEnglish),
          style: TextStyle(
              color: _statusColor(s),
              fontSize: 11,
              fontWeight: FontWeight.w600)),
    );

// ── Editable line row (mutable) ───────────────────────────────────────────────
class _LineRow {
  final ApPaymentRunLine source;
  final TextEditingController amtCtrl;

  _LineRow(this.source)
      : amtCtrl = TextEditingController(
            text: source.paymentAmountLc.toStringAsFixed(2));

  ApPaymentRunLine toLine() => source.copyWith(
      paymentAmountLc: double.tryParse(amtCtrl.text.replaceAll(',', '')) ??
          source.paymentAmountLc);

  void dispose() => amtCtrl.dispose();
}

// ── Screen ────────────────────────────────────────────────────────────────────
class ApPaymentRunScreen extends StatefulWidget {
  // เปิดตรงไปที่ payment run นี้ทันที (เช่น จากกระดิ่งแจ้งเตือนรายการรออนุมัติ) แทนที่จะเปิดหน้าว่างให้เลือกเองก่อน
  final int? initialRunId;
  const ApPaymentRunScreen({super.key, this.initialRunId});

  @override
  State<ApPaymentRunScreen> createState() => _ApPaymentRunScreenState();
}

class _ApPaymentRunScreenState extends State<ApPaymentRunScreen>
    with AutomaticKeepAliveClientMixin, ImMasterKit {
  bool _isEnglish = false;
  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => false;
  final _searchCtrl = TextEditingController();
  final _svc    = ApPaymentRunService();
  final _fmtSvc = CmBankFileFormatService();

  List<ApPaymentRun> _runs = [];
  bool _listLoading = true;
  String _statusFilter = 'All';

  ApPaymentRun? _selected;
  bool _isAdding = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _loadList();
    if (widget.initialRunId != null) _openInitialRun(widget.initialRunId!);
  }

  Future<void> _loadList() async {
    setState(() => _listLoading = true);
    try {
      final rows = await _svc.fetchRows(status: _statusFilter == 'Deleted' ? 'Deleted' : null);
      if (mounted) setState(() { _runs = rows; _listLoading = false; });
    } catch (_) {
      if (mounted) setState(() => _listLoading = false);
    }
  }

  Future<void> _openInitialRun(int id) async {
    try {
      final full = await _svc.fetchRow(id);
      if (mounted) setState(() { _isAdding = false; _selected = full; });
    } catch (_) {}
  }

  void _onAdd() => setState(() { _selected = null; _isAdding = true; });

  void _onSelect(ApPaymentRun run) async {
    setState(() { _isAdding = false; _selected = run; });
    try {
      final full = await _svc.fetchRow(run.id!);
      if (mounted) setState(() => _selected = full);
    } catch (_) {}
  }

  void _onSaved(ApPaymentRun saved) {
    setState(() { _selected = saved; _isAdding = false; });
    _loadList();
  }

  void _onCancel() => setState(() { _selected = null; _isAdding = false; });

  Widget _list(bool e) {
    final q = _searchCtrl.text.trim().toLowerCase();
    final base = _statusFilter == 'Deleted' ? _runs : _runs.where((r) => r.status != 'Deleted').toList();
    final l = base.where((r) {
      if (_statusFilter != 'All' && _statusFilter != 'Deleted' && r.status != _statusFilter) return false;
      return q.isEmpty || '${r.runNumber ?? ''} ${r.description ?? ''}'.toLowerCase().contains(q);
    }).toList();
    int n(String st) => _runs.where((r) => r.status == st).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ImMasterListHeader(
        searchCtrl: _searchCtrl,
        hint: e ? 'Search run no. / description' : 'ค้นหาเลขที่ / คำอธิบาย',
        onSearch: (_) => setState(() {}),
        filters: [
          ImMasterFilterChip(label: '${e ? 'All' : 'ทั้งหมด'} ${_statusFilter == 'Deleted' ? '' : _runs.length}', on: _statusFilter == 'All', onTap: () {
            final reload = _statusFilter == 'Deleted';
            setState(() => _statusFilter = 'All');
            if (reload) _loadList();
          }),
          if (_statusFilter != 'Deleted')
            for (final st in const ['Draft', 'Submitted', 'Approved', 'Completed', 'Void'])
              if (n(st) > 0) ImMasterFilterChip(label: '${apPaymentRunStatusLabel(st, e)} ${n(st)}', on: _statusFilter == st, onTap: () => setState(() => _statusFilter = st)),
          ImMasterFilterChip(
              label: e ? 'Deleted' : 'ที่ลบแล้ว',
              on: _statusFilter == 'Deleted',
              fg: ImKit.red,
              onTap: () {
                setState(() {
                  _statusFilter = _statusFilter == 'Deleted' ? 'All' : 'Deleted';
                  _selected = null;
                  _isAdding = false;
                });
                _loadList();
              }),
        ],
        countText: e ? '${l.length} runs' : '${l.length} ฉบับ',
      ),
      Expanded(
        child: _listLoading
            ? const Center(child: CircularProgressIndicator())
            : ListView(children: [
                if (_isAdding) ImMasterListCard(code: e ? 'New (not saved)' : 'สร้างใหม่ (ยังไม่บันทึก)', name: _fmtDate(DateTime.now()), selected: true, onTap: () {}),
                for (final r in l)
                  ImMasterListCard(
                    code: r.runNumber ?? (e ? '(new)' : '(ใหม่)'),
                    chips: [_statusChip(r.status, e)],
                    name: '${e ? 'pay' : 'จ่าย'} ${_fmtDate(r.paymentDate ?? r.runDate)}${(r.description ?? '').isEmpty ? '' : ' · ${r.description}'}',
                    meta: TextSpan(text: _fmt.format(r.totalAmountLc)),
                    selected: !_isAdding && _selected?.id == r.id,
                    active: r.status != 'Void' && r.status != 'Deleted',
                    onTap: () => _onSelect(r),
                  ),
              ]),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final isEnglish = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = isEnglish;
    final canCreate = MenuScope.of(context)?.canCreate ?? true;
    return ImMasterShell(
      isEnglish: isEnglish,
      initialListWidth: 300,
      barActions: [
        IconButton(icon: const Icon(Icons.refresh), tooltip: isEnglish ? 'Refresh' : 'รีเฟรช', onPressed: _loadList),
        if (canCreate) ImKit.barButton(context, isEnglish ? 'New' : 'สร้างใหม่', Icons.add, _onAdd, primary: true),
      ],
      list: _list(isEnglish),
      detail: (_selected == null && !_isAdding)
          ? kPlaceholder(Icons.request_quote_outlined, isEnglish ? 'Select a payment run or press New' : 'เลือกใบขออนุมัติจ่าย หรือกด "สร้างใหม่"')
          : _DetailPanel(
              key: ValueKey(_selected?.id ?? 'new_$_isAdding'),
              run: _selected,
              svc: _svc,
              fmtSvc: _fmtSvc,
              onSaved: _onSaved,
              onCancel: _onCancel,
              onRefresh: _loadList,
            ),
    );
  }
}

// ── Detail panel ──────────────────────────────────────────────────────────────
class _DetailPanel extends StatefulWidget {
  final ApPaymentRun? run;
  final ApPaymentRunService svc;
  final CmBankFileFormatService fmtSvc;
  final ValueChanged<ApPaymentRun> onSaved;
  final VoidCallback onCancel;
  final VoidCallback onRefresh;

  const _DetailPanel({
    super.key,
    required this.run,
    required this.svc,
    required this.fmtSvc,
    required this.onSaved,
    required this.onCancel,
    required this.onRefresh,
  });

  @override
  State<_DetailPanel> createState() => _DetailPanelState();
}

class _DetailPanelState extends State<_DetailPanel> with ImMasterKit {
  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => _readOnly;
  int _tab = 0;
  final _descCtrl = TextEditingController();
  DateTime _runDate = DateTime.now();
  DateTime? _paymentDate;
  int? _bankFmtId;
  int? _checkPrintConfigId;
  int? _paymentMethodId;
  DateTime? _dueDateFilter;
  List<CmBankFileFormat> _fmtOptions = [];
  List<CmCheckPrintConfig> _checkPrintConfigOptions = [];
  List<CmPaymentMethod> _paymentMethodOptions = [];

  // ค่า paymentMethodId/dueDateFilter ที่ใช้ครั้งล่าสุดตอนเลือกใบแจ้งหนี้/บันทึก —
  // ถ้าเปลี่ยนไปจากนี้ ต้องเปิดปุ่มเลือกใบแจ้งหนี้/บันทึกใหม่อีกครั้ง
  int? _lastAppliedPaymentMethodId;
  DateTime? _lastAppliedDueDateFilter;

  late List<_LineRow> _lineRows;
  bool _saving = false;
  bool _readOnly = false;
  bool _isEnglish = false;
  final _companySvc = CompanyService();
  final _vendorSvc = ApVendorService();
  final _paymentMethodSvc = CmPaymentMethodService();
  final _checkbookSvc = CmCheckbookService();
  List<ApVendor> _allVendors = [];

  @override
  void initState() {
    super.initState();
    _init();
    _loadFormats();
    _loadCheckPrintConfigs();
    _loadVendors();
    _loadPaymentMethods();
  }

  Future<void> _loadCheckPrintConfigs() async {
    try {
      final rows = await _checkbookSvc.fetchPrintConfigs();
      if (mounted) setState(() => _checkPrintConfigOptions = rows);
    } catch (_) {}
  }

  Future<void> _loadPaymentMethods() async {
    try {
      final rows = await _paymentMethodSvc.fetchRows();
      if (mounted) setState(() => _paymentMethodOptions = rows.where((m) => m.isActive).toList());
    } catch (_) {}
  }

  // เปลี่ยนประเภทการชำระหรือวันที่ครบกำหนดชำระ → ต้องเลือกใบแจ้งหนี้/บันทึกใหม่อีกครั้ง
  bool get _filtersChanged =>
      _paymentMethodId != _lastAppliedPaymentMethodId ||
      _dueDateFilter != _lastAppliedDueDateFilter;

  bool get _canPickOrSave => _isDraft && _filtersChanged;

  Future<void> _loadVendors() async {
    try {
      final vendors = await _vendorSvc.fetchRows();
      if (mounted) setState(() => _allVendors = vendors);
    } catch (_) {}
  }

  String _vendorLabel(int vendorId, String fallbackThai) {
    if (_isEnglish) {
      final match = _allVendors.where((v) => v.id == vendorId);
      if (match.isNotEmpty && (match.first.vendorNameEn ?? '').isNotEmpty) {
        return match.first.vendorNameEn!;
      }
    }
    return fallbackThai;
  }

  void _init() {
    final r = widget.run;
    _readOnly = r != null && !['Draft'].contains(r.status);
    _runDate = r?.runDate ?? DateTime.now();
    _descCtrl.text = r?.description ?? '';
    _bankFmtId = r?.bankFileFormatId;
    _checkPrintConfigId = r?.checkPrintConfigId;
    _paymentDate = r?.paymentDate;
    _paymentMethodId = r?.paymentMethodId;
    _dueDateFilter = r?.dueDateFilter;
    // ค่าตัวกรองที่ถูกใช้ไปแล้วตอนโหลดเอกสาร (หรือ null ทั้งคู่สำหรับเอกสารใหม่) —
    // ต้องเปลี่ยนไปจากนี้ก่อน ปุ่มเลือกใบแจ้งหนี้/บันทึกจึงจะ enable
    _lastAppliedPaymentMethodId = r?.paymentMethodId;
    _lastAppliedDueDateFilter = r?.dueDateFilter;
    _lineRows = (r?.lines ?? []).map(_LineRow.new).toList();
  }

  @override
  void dispose() {
    _descCtrl.dispose();
    for (final row in _lineRows) { row.dispose(); }
    super.dispose();
  }

  Future<void> _loadFormats() async {
    try {
      final fmts = await widget.fmtSvc.fetchRows();
      if (mounted) setState(() => _fmtOptions = fmts.where((f) => f.isActive).toList());
    } catch (_) {}
  }

  double get _totalPayment =>
      _lineRows.fold(0, (s, r) =>
          s + (double.tryParse(r.amtCtrl.text.replaceAll(',', '')) ?? r.source.paymentAmountLc));

  bool get _isDraft => widget.run == null || widget.run!.status == 'Draft';

  Future<void> _save() async {
    final l = AppL10n(context.read<LanguageProvider>().isEnglish);
    final lines = _lineRows.map((r) => r.toLine()).toList();
    final run = ApPaymentRun(
      id: widget.run?.id,
      runDate: _runDate,
      description: _descCtrl.text.trim().isEmpty ? null : _descCtrl.text.trim(),
      bankFileFormatId: _bankFmtId,
      checkPrintConfigId: _checkPrintConfigId,
      paymentDate: _paymentDate,
      paymentMethodId: _paymentMethodId,
      dueDateFilter: _dueDateFilter,
      lines: lines,
    );
    setState(() => _saving = true);
    try {
      final saved = widget.run?.id == null
          ? await widget.svc.createRun(run)
          : await widget.svc.updateRun(run);
      if (mounted) {
        _lastAppliedPaymentMethodId = _paymentMethodId;
        _lastAppliedDueDateFilter = _dueDateFilter;
        widget.onSaved(saved);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l.savedSuccess)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e'), backgroundColor: Colors.red));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _submit() async {
    final l = AppL10n(context.read<LanguageProvider>().isEnglish);
    final isEnglish = l.isEnglish;
    if (!(MenuScope.of(context)?.canEdit ?? true)) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isEnglish ? 'Confirm Submit for Approval' : 'ยืนยันการส่งอนุมัติ'),
        content: Text(
            isEnglish ? 'Submit ${widget.run!.runNumber} for approval?' : 'ส่งอนุมัติ ${widget.run!.runNumber}?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l.cancel)),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(isEnglish ? 'Submit' : 'ส่งอนุมัติ')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final menuId = MenuScope.of(context)?.id;
    if (menuId == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(isEnglish ? 'Cannot determine current menu' : 'ไม่สามารถระบุเมนูปัจจุบันได้'),
          backgroundColor: Colors.red));
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.svc.submitRun(widget.run!.id!, menuId: menuId);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(isEnglish ? 'Submitted for approval successfully' : 'ส่งอนุมัติสำเร็จ')));
        widget.onRefresh();
        final updated = await widget.svc.fetchRow(widget.run!.id!);
        if (mounted) widget.onSaved(updated);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e'), backgroundColor: Colors.red));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // ถอย / ยกเลิก / ลบ — ต้องกรอกเหตุผล (บันทึกในประวัติ)
  Future<void> _reasonAction({
    required String title,
    required String message,
    required String confirmLabel,
    required Color color,
    required Future<void> Function(int id, String reason) action,
    bool closeAfter = false,
  }) async {
    final isEnglish = _isEnglish;
    final reason = await showDocReasonDialog(context,
        isEnglish: isEnglish, title: title, message: message, confirmLabel: confirmLabel, confirmColor: color);
    if (reason == null || !mounted) return;
    setState(() => _saving = true);
    try {
      await action(widget.run!.id!, reason);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(isEnglish ? 'Done' : 'สำเร็จ')));
      widget.onRefresh();
      if (closeAfter) {
        widget.onCancel();
      } else {
        final updated = await widget.svc.fetchRow(widget.run!.id!);
        if (mounted) widget.onSaved(updated);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(e.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _reverse() {
    final isEnglish = _isEnglish;
    final fromCompleted = widget.run?.status == 'Completed';
    _reasonAction(
      title: fromCompleted ? (isEnglish ? 'Reverse Payment Sending' : 'ถอยการส่งชำระ') : (isEnglish ? 'Reverse to Draft' : 'ถอยเป็นร่าง'),
      message: fromCompleted
          ? (isEnglish
              ? 'Return this run to Approved? Its payments must already be voided or deleted in AP. You can send it for payment again.'
              : 'ถอยใบอนุมัติจ่ายนี้กลับเป็นอนุมัติแล้ว? ใบจ่ายชำระที่สร้างไว้ต้องถูกยกเลิกหรือลบในหน้าจอเจ้าหนี้แล้ว ส่งชำระใหม่ได้')
          : (isEnglish
              ? 'Reverse this run to draft? Pending approvals are skipped. You can edit it and submit it again.'
              : 'ถอยใบอนุมัติจ่ายนี้เป็นร่าง? ผู้อนุมัติที่ยังไม่ตัดสินจะถูกข้าม แก้ไขแล้วส่งอนุมัติใหม่ได้'),
      confirmLabel: fromCompleted ? (isEnglish ? 'Reverse' : 'ถอยการส่งชำระ') : (isEnglish ? 'Reverse to Draft' : 'ถอยเป็นร่าง'),
      color: Colors.orange[800]!,
      action: widget.svc.reverseRun,
    );
  }

  void _void() {
    final isEnglish = _isEnglish;
    _reasonAction(
      title: isEnglish ? 'Void Payment Run' : 'ยกเลิกใบอนุมัติจ่าย',
      message: isEnglish
          ? 'Void payment run ${widget.run?.runNumber ?? ''}? Its invoices will be released.'
          : 'ยกเลิกใบอนุมัติจ่าย ${widget.run?.runNumber ?? ''}? ใบแจ้งหนี้ในรอบนี้จะถูกปล่อยให้ใช้ได้อีก',
      confirmLabel: isEnglish ? 'Void Document' : 'ยกเลิกเอกสาร',
      color: Colors.red[700]!,
      action: widget.svc.voidRun,
    );
  }

  void _delete() {
    final isEnglish = _isEnglish;
    _reasonAction(
      title: isEnglish ? 'Delete Draft' : 'ลบร่าง',
      message: isEnglish
          ? 'Delete this draft? It will be kept as Deleted for audit and cannot be used again.'
          : 'ลบร่างใบอนุมัติจ่ายนี้? ระบบเก็บไว้ด้วยสถานะ "ลบแล้ว" เพื่อตรวจสอบ และนำกลับมาใช้ไม่ได้',
      confirmLabel: isEnglish ? 'Delete' : 'ลบ',
      color: Colors.red[700]!,
      action: widget.svc.deleteRun,
      closeAfter: true,
    );
  }

  // ── Remittance Advice PDF ──────────────────────────────────────────────────

  Future<Uint8List> _buildRaPdf(PdfPageFormat format) async {
    final isEnglish = _isEnglish;
    final run = widget.run!;
    final company = await _companySvc.fetchCompany();
    final companyName = company?.displayName(isEnglish) ?? '';

    final fontData     = await rootBundle.load('assets/fonts/THSarabun.ttf');
    final fontBoldData = await rootBundle.load('assets/fonts/THSarabun Bold.ttf');
    final font     = pw.Font.ttf(fontData);
    final fontBold = pw.Font.ttf(fontBoldData);

    final numFmt  = NumberFormat('#,##0.00');
    final dateFmt = DateFormat('dd/MM/yyyy');
    String fd(DateTime? d) => d == null ? '' : dateFmt.format(d);

    // Group lines by vendor
    final Map<int, List<ApPaymentRunLine>> byVendor = {};
    for (final line in run.lines) {
      byVendor.putIfAbsent(line.vendorId, () => []).add(line);
    }

    final doc = pw.Document();
    final theme = pw.ThemeData.withFont(base: font, bold: fontBold);

    const headerBg   = PdfColor.fromInt(0xFFD6E4F7); // light blue
    const borderColor = PdfColor.fromInt(0xFF9E9E9E);

    pw.Widget col(String t, double w,
        {pw.TextAlign align = pw.TextAlign.left,
        bool bold = false,
        pw.TextStyle? style}) =>
        pw.Container(
          width: w,
          padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
          child: pw.Text(t,
              textAlign: align,
              style: style ??
                  pw.TextStyle(
                      fontSize: 10,
                      fontWeight:
                          bold ? pw.FontWeight.bold : pw.FontWeight.normal)),
        );

    for (final entry in byVendor.entries) {
      final lines = entry.value;
      final first = lines.first;
      final vendorTotal =
          lines.fold<double>(0, (s, l) => s + l.paymentAmountLc);

      final bankLine = [
        first.bankName,
        first.bankBranchName,
      ].where((e) => e != null && e.isNotEmpty).join(isEnglish ? ' Branch ' : ' สาขา ');
      final vendorDisplayName = _vendorLabel(first.vendorId, first.vendorNameTh);

      doc.addPage(pw.Page(
        pageFormat: dotMatrixPage(PdfPageFormat.a4),
        theme: theme,
        margin: const pw.EdgeInsets.fromLTRB(20, 20, 20, 20),
        build: (ctx) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            // ── Company & title ──────────────────────────────────────
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Expanded(
                  child: pw.Text(companyName,
                      style: pw.TextStyle(
                          fontSize: 14, fontWeight: pw.FontWeight.bold)),
                ),
                pw.Text(
                  '${isEnglish ? 'Printed' : 'พิมพ์'}: ${dateFmt.format(DateTime.now())}',
                  style: const pw.TextStyle(fontSize: 9),
                ),
              ],
            ),
            pw.SizedBox(height: 4),
            pw.Center(
              child: pw.Text('ใบแจ้งรายการโอนเงิน / Remittance Advice',
                  style: pw.TextStyle(
                      fontSize: 14, fontWeight: pw.FontWeight.bold)),
            ),
            pw.Divider(color: borderColor, thickness: 0.5),
            pw.SizedBox(height: 4),
            // ── Run header info ──────────────────────────────────────
            pw.Row(children: [
              pw.SizedBox(
                width: 260,
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Row(children: [
                      pw.SizedBox(
                          width: 90,
                          child: pw.Text(
                              isEnglish ? 'Payment Run No.:' : 'เลขที่ Payment Run:',
                              style: const pw.TextStyle(fontSize: 10))),
                      pw.Text(run.runNumber ?? '-',
                          style: pw.TextStyle(
                              fontSize: 10,
                              fontWeight: pw.FontWeight.bold)),
                    ]),
                    pw.SizedBox(height: 2),
                    pw.Row(children: [
                      pw.SizedBox(
                          width: 90,
                          child: pw.Text(isEnglish ? 'Transfer Date:' : 'วันที่โอนเงิน:',
                              style: const pw.TextStyle(fontSize: 10))),
                      pw.Text(fd(run.runDate),
                          style: const pw.TextStyle(fontSize: 10)),
                    ]),
                    if (run.description != null &&
                        run.description!.isNotEmpty) ...[
                      pw.SizedBox(height: 2),
                      pw.Row(children: [
                        pw.SizedBox(
                            width: 90,
                            child: pw.Text(isEnglish ? 'Note:' : 'หมายเหตุ:',
                                style:
                                    const pw.TextStyle(fontSize: 10))),
                        pw.Expanded(
                          child: pw.Text(run.description!,
                              style: const pw.TextStyle(fontSize: 10)),
                        ),
                      ]),
                    ],
                  ],
                ),
              ),
              pw.Expanded(child: pw.SizedBox()),
              // Vendor info box
              pw.Container(
                width: 240,
                padding: const pw.EdgeInsets.all(6),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: borderColor, width: 0.5),
                  borderRadius: const pw.BorderRadius.all(
                      pw.Radius.circular(3)),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('ผู้รับเงิน / Payee',
                        style: pw.TextStyle(
                            fontSize: 9,
                            fontWeight: pw.FontWeight.bold,
                            color: PdfColors.grey600)),
                    pw.SizedBox(height: 2),
                    pw.Text(
                        '${first.vendorCode}  $vendorDisplayName',
                        style: pw.TextStyle(
                            fontSize: 11,
                            fontWeight: pw.FontWeight.bold)),
                    pw.SizedBox(height: 4),
                    pw.Text('${isEnglish ? 'Bank' : 'ธนาคาร'}: $bankLine',
                        style: const pw.TextStyle(fontSize: 10)),
                    pw.Text('${isEnglish ? 'Account' : 'บัญชี'}: ${first.accountNumber ?? '-'}',
                        style: const pw.TextStyle(fontSize: 10)),
                    if ((first.accountName ?? '').isNotEmpty)
                      pw.Text(
                          '${isEnglish ? 'Account Name' : 'ชื่อบัญชี'}: ${first.accountName}',
                          style: const pw.TextStyle(fontSize: 10)),
                  ],
                ),
              ),
            ]),
            pw.SizedBox(height: 10),
            // ── Lines table ──────────────────────────────────────────
            pw.Table(
              border: pw.TableBorder.all(
                  color: borderColor, width: 0.4),
              columnWidths: const {
                0: pw.FixedColumnWidth(130),
                1: pw.FixedColumnWidth(72),
                2: pw.FixedColumnWidth(72),
                3: pw.FlexColumnWidth(1),
                4: pw.FixedColumnWidth(82),
                5: pw.FixedColumnWidth(82),
              },
              children: [
                // Header
                pw.TableRow(
                  decoration:
                      const pw.BoxDecoration(color: headerBg),
                  children: [
                    col(isEnglish ? 'Invoice No.' : 'เลขที่ใบแจ้งหนี้', 130, bold: true),
                    col(isEnglish ? 'Invoice Date' : 'วันที่ใบ', 72,
                        align: pw.TextAlign.center, bold: true),
                    col(isEnglish ? 'Due Date' : 'วันครบกำหนด', 72,
                        align: pw.TextAlign.center, bold: true),
                    col(isEnglish ? 'Description' : 'รายละเอียด', 0, bold: true),
                    col(isEnglish ? 'Invoice Amount' : 'ยอดใบแจ้งหนี้', 82,
                        align: pw.TextAlign.right, bold: true),
                    col(isEnglish ? 'Payment Amount' : 'ยอดชำระ', 82,
                        align: pw.TextAlign.right, bold: true),
                  ],
                ),
                // Data rows
                for (final line in lines)
                  pw.TableRow(children: [
                    col(line.invoiceNo, 130),
                    col(fd(line.invoiceDate), 72,
                        align: pw.TextAlign.center),
                    col(fd(line.dueDate), 72,
                        align: pw.TextAlign.center),
                    col('', 0),
                    col(numFmt.format(line.invoiceAmountLc), 82,
                        align: pw.TextAlign.right),
                    col(numFmt.format(line.paymentAmountLc), 82,
                        align: pw.TextAlign.right),
                  ]),
                // Total row
                pw.TableRow(
                  decoration:
                      const pw.BoxDecoration(color: headerBg),
                  children: [
                    col(isEnglish ? 'Grand Total' : 'รวมทั้งสิ้น', 130,
                        bold: true,
                        style: pw.TextStyle(
                            fontSize: 10,
                            fontWeight: pw.FontWeight.bold)),
                    col('', 72),
                    col('', 72),
                    col('', 0),
                    col('', 82),
                    col(numFmt.format(vendorTotal), 82,
                        align: pw.TextAlign.right,
                        bold: true,
                        style: pw.TextStyle(
                            fontSize: 11,
                            fontWeight: pw.FontWeight.bold,
                            color: PdfColors.blue900)),
                  ],
                ),
              ],
            ),
            pw.SizedBox(height: 16),
            // ── Signature area ───────────────────────────────────────
            pw.Row(children: [
              _sigBox('ผู้จัดทำ / Prepared by', isEnglish),
              pw.SizedBox(width: 20),
              _sigBox('ผู้ตรวจสอบ / Checked by', isEnglish),
              pw.SizedBox(width: 20),
              _sigBox('ผู้อนุมัติ / Approved by', isEnglish),
            ]),
          ],
        ),
      ));
    }

    return doc.save();
  }

  pw.Widget _sigBox(String label, bool isEnglish) => pw.Expanded(
        child: pw.Column(children: [
          pw.Container(
            height: 50,
            decoration: const pw.BoxDecoration(
              border: pw.Border(
                  bottom: pw.BorderSide(
                      color: PdfColor.fromInt(0xFF9E9E9E),
                      width: 0.5)),
            ),
          ),
          pw.SizedBox(height: 2),
          pw.Center(
            child: pw.Text(label,
                style: const pw.TextStyle(fontSize: 9)),
          ),
          pw.Center(
            child: pw.Text(isEnglish ? 'Date: __________' : 'วันที่: __________',
                style: const pw.TextStyle(fontSize: 9)),
          ),
        ]),
      );

  // ── Bank file generation ──────────────────────────────────────────────────

  String _fmtBankDate(DateTime d, String pattern) {
    final y = d.year.toString();
    final m = d.month.toString().padLeft(2, '0');
    final dd = d.day.toString().padLeft(2, '0');
    return pattern
        .replaceAll('YYYY', y)
        .replaceAll('MM', m)
        .replaceAll('DD', dd);
  }

  String _fmtBankAmount(double v, int decimalPlaces, bool fixedWidth) {
    if (decimalPlaces <= 0) return v.truncate().toString();
    if (fixedWidth) {
      // Remove decimal point: 1234.56 with 2 dp → "123456"
      final factor = _pow10(decimalPlaces);
      return (v * factor).round().toString();
    }
    return v.toStringAsFixed(decimalPlaces);
  }

  int _pow10(int n) {
    int r = 1;
    for (int i = 0; i < n; i++) { r *= 10; }
    return r;
  }

  String _padField(String value, int length, String align, String padChar) {
    final pad = padChar.isEmpty ? ' ' : padChar[0];
    if (value.length >= length) return value.substring(0, length);
    return align == 'R'
        ? value.padLeft(length, pad)
        : value.padRight(length, pad);
  }

  String _rawFieldValue(
      CmBankFileFormatColumn col,
      ApPaymentRunLine line,
      ApPaymentRun run,
      int seqNo,
      String companyCode,
      bool fixedWidth) {
    switch (col.fieldCode) {
      case 'payment_date':
        return _fmtBankDate(run.runDate, col.dateFormat);
      case 'amount':
        return _fmtBankAmount(
            line.paymentAmountLc, col.decimalPlaces, fixedWidth);
      case 'currency':
        return line.currencyCode;
      case 'vendor_code':
        return line.vendorCode;
      case 'vendor_name':
        return line.vendorNameTh;
      case 'bank_code':
        return line.bankName ?? '';
      case 'bank_branch_code':
        return line.bankBranchName ?? '';
      case 'account_number':
        return line.accountNumber ?? '';
      case 'account_name':
        return line.accountName ?? '';
      case 'reference':
        return line.invoiceNo;
      case 'doc_number':
        return run.runNumber ?? '';
      case 'sequence':
        return seqNo.toString();
      case 'company_code':
        return companyCode;
      case 'branch_code':
        return '';
      case 'constant':
        return col.constantValue ?? '';
      default:
        return '';
    }
  }

  Future<void> _generateBankFile() async {
    final isEnglish = _isEnglish;
    final run = widget.run;
    if (run == null || _bankFmtId == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(isEnglish
              ? 'Please select a bank file format before generating the file'
              : 'กรุณาเลือกรูปแบบไฟล์ธนาคารก่อนสร้างไฟล์')));
      return;
    }
    if (run.lines.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(isEnglish ? 'No payment lines' : 'ไม่มีรายการชำระเงิน')));
      return;
    }

    setState(() => _saving = true);
    try {
      final fmt = await widget.fmtSvc.fetchRow(_bankFmtId!);
      final company = await _companySvc.fetchCompany();
      final companyCode = company?.taxIdNumber ?? '';
      final fixedWidth = fmt.delimiter.isEmpty;

      final lines = <String>[];

      // Optional header line (column labels or blank)
      if (fmt.hasHeader) {
        if (fixedWidth) {
          lines.add(fmt.columns
              .map((c) => _padField(c.columnLabel, c.length, c.align, c.padChar))
              .join());
        } else {
          lines.add(fmt.columns.map((c) => c.columnLabel).join(fmt.delimiter));
        }
      }

      // Data rows
      for (int i = 0; i < run.lines.length; i++) {
        final line = run.lines[i];
        if (fixedWidth) {
          lines.add(fmt.columns.map((col) {
            final raw = _rawFieldValue(col, line, run, i + 1, companyCode, true);
            return _padField(raw, col.length, col.align, col.padChar);
          }).join());
        } else {
          lines.add(fmt.columns.map((col) {
            return _rawFieldValue(col, line, run, i + 1, companyCode, false);
          }).join(fmt.delimiter));
        }
      }

      // Optional footer line (total count + total amount)
      if (fmt.hasFooter) {
        final totalAmt = run.lines
            .fold<double>(0, (s, l) => s + l.paymentAmountLc);
        final footerAmtCol = fmt.columns.firstWhere(
            (c) => c.fieldCode == 'amount',
            orElse: () => CmBankFileFormatColumn(fieldCode: 'amount'));
        final amtStr = _fmtBankAmount(
            totalAmt, footerAmtCol.decimalPlaces, fixedWidth);
        final countStr = run.lines.length.toString();
        if (fixedWidth) {
          final countLen = footerAmtCol.length ~/ 2;
          final amtLen = footerAmtCol.length - countLen;
          lines.add(
              _padField(countStr, countLen, 'R', '0') +
              _padField(amtStr, amtLen, 'R', '0'));
        } else {
          lines.add('$countStr${fmt.delimiter}$amtStr');
        }
      }

      final content = lines.join('\r\n');
      final bytes = utf8.encode(content);
      final filename =
          '${run.runNumber ?? 'payment_run'}.${fmt.fileExtension}';

      if (!mounted) return;
      await downloadFile(bytes, filename);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(isEnglish
                ? 'File $filename downloaded successfully'
                : 'ดาวน์โหลดไฟล์ $filename สำเร็จ')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
                content: Text(
                    isEnglish ? 'Failed to generate file: $e' : 'สร้างไฟล์ล้มเหลว: $e'),
                backgroundColor: Colors.red));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showRaPreview() {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        child: SizedBox(
          width: 820,
          height: 700,
          child: Column(children: [
            Container(
              color: Colors.blue[700],
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(children: [
                const Icon(Icons.picture_as_pdf, color: Colors.white, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                      _isEnglish
                          ? 'Remittance Advice'
                          : 'ใบแจ้งรายการโอนเงิน (Remittance Advice)',
                      style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 14)),
                ),
                IconButton(
                    icon: const Icon(Icons.close, color: Colors.white, size: 18),
                    onPressed: () => Navigator.of(ctx).pop()),
              ]),
            ),
            Expanded(
              child: ZoomablePdfPreview(
                documentVersion: 0,
                build: (format) => _buildRaPdf(format),
                initialPageFormat: PdfPageFormat.a4,
                canChangeOrientation: false,
                canDebug: false,
                pdfFileName:
                    'RA_${widget.run?.runNumber ?? 'draft'}.pdf',
              ),
            ),
          ]),
        ),
      ),
    );
  }

  // ── Post GL ───────────────────────────────────────────────────────────────

  // ส่งชำระ — เลือกประเภทเอกสาร (AP, doc type 80) แล้วสร้างธุรกรรมจ่ายชำระจริง 1 ใบต่อ 1 เจ้าหนี้
  Future<void> _sendForPayment() async {
    final l = AppL10n(context.read<LanguageProvider>().isEnglish);
    final isEnglish = l.isEnglish;
    final run = widget.run;
    if (run == null) return;

    final picked = await showDialog<ModuleDocument>(
      context: context,
      builder: (ctx) => const _PaymentDocTypeSearchDialog(),
    );
    if (picked == null || !mounted) return;

    final vendorCount = run.lines.map((l) => l.vendorId).toSet().length;
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isEnglish ? 'Send for Payment' : 'ส่งชำระ'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(isEnglish
                ? 'Document type: ${picked.docNameEng.isNotEmpty ? picked.docNameEng : picked.docNameThai}'
                : 'ประเภทเอกสาร: ${picked.docNameThai}'),
            const SizedBox(height: 8),
            Text(
                isEnglish
                    ? 'This will create $vendorCount payment transaction(s), one per vendor'
                    : 'ระบบจะสร้างธุรกรรมจ่ายชำระ $vendorCount ใบ (1 ใบต่อ 1 เจ้าหนี้)',
                style: const TextStyle(fontSize: 13)),
            Text(
              isEnglish
                  ? 'Total amount: ${_fmt.format(run.totalAmountLc)} ${CurrencyService.baseCode}'
                  : 'ยอดรวม: ${_fmt.format(run.totalAmountLc)} ${CurrencyService.baseCode}',
              style: const TextStyle(fontSize: 13),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, null),
              child: Text(l.back)),
          OutlinedButton(
            onPressed: () => Navigator.pop(ctx, 'draft'),
            child: Text(isEnglish ? 'Save as Draft' : 'บันทึกร่าง'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, 'post'),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.green[700]),
            child: Text(isEnglish ? 'Save & Post' : 'บันทึกและ Post',
                style: const TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    if (action == null || !mounted) return;

    setState(() => _saving = true);
    try {
      final result = await widget.svc.finalizeRun(run.id!, docId: picked.id, post: action == 'post');
      final created = (result['created'] as List?) ?? [];
      final errors = (result['errors'] as List?) ?? [];
      if (mounted) {
        widget.onRefresh();
        final updated = await widget.svc.fetchRow(run.id!);
        if (mounted) {
          widget.onSaved(updated);
          showDialog(
            context: context,
            builder: (ctx) => AlertDialog(
              title: Row(children: [
                Icon(errors.isEmpty ? Icons.check_circle : Icons.warning_amber_rounded,
                    color: errors.isEmpty ? Colors.green[700] : Colors.orange[700]),
                const SizedBox(width: 8),
                Text(isEnglish ? 'Send for Payment Result' : 'ผลการส่งชำระ'),
              ]),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(isEnglish
                      ? 'Created: ${created.length} transaction(s)'
                      : 'สร้างสำเร็จ: ${created.length} ใบ'),
                  if (errors.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(isEnglish ? 'Failed:' : 'ล้มเหลว:',
                        style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
                    ...errors.map((e) => Text('- ${e['message']}', style: const TextStyle(color: Colors.red, fontSize: 12))),
                  ],
                  const SizedBox(height: 8),
                  Text('${l.status}: ${apPaymentRunStatusLabel(updated.status, isEnglish)}'),
                ],
              ),
              actions: [
                ElevatedButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: Text(l.ok)),
              ],
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
                content: Text(isEnglish ? 'Failed to send for payment: $e' : 'ส่งชำระล้มเหลว: $e'),
                backgroundColor: Colors.red));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openInvoicePicker() async {
    final existingTxnIds = _lineRows.map((r) => r.source.apTransactionId).toSet();
    final added = await showDialog<List<ApPaymentRunLine>>(
      context: context,
      builder: (ctx) => _InvoicePickerDialog(
        svc: widget.svc,
        runId: widget.run?.id,
        existingTxnIds: existingTxnIds,
        paymentMethodId: _paymentMethodId,
        dueDateMax: _dueDateFilter,
      ),
    );
    if (added == null || added.isEmpty || !mounted) return;
    setState(() {
      for (final line in added) {
        _lineRows.add(_LineRow(line));
      }
    });
  }

  ApVendor? _vendorById(int vendorId) {
    try {
      return _allVendors.firstWhere((v) => v.id == vendorId);
    } catch (_) {
      return null;
    }
  }

  CmPaymentMethod? get _selectedPaymentMethod {
    if (_paymentMethodId == null) return null;
    try {
      return _paymentMethodOptions.firstWhere((m) => m.id == _paymentMethodId);
    } catch (_) {
      return null;
    }
  }

  // ── แท็บรายการ: จัดกลุ่มตามผู้ขาย แก้ยอดจ่ายได้เมื่อเป็นร่าง ──
  Widget _linesCard(bool e) {
    final groups = <int, List<_LineRow>>{};
    for (final r in _lineRows) {
      groups.putIfAbsent(r.source.vendorId, () => []).add(r);
    }
    double amt(_LineRow r) => double.tryParse(r.amtCtrl.text.replaceAll(',', '')) ?? r.source.paymentAmountLc;
    final transfer = _selectedPaymentMethod?.methodType == 'TRANSFER';
    final rows = <List<Widget>>[];
    final colors = <Color?>[];
    for (final g in groups.entries) {
      final f = g.value.first.source;
      final noBank = (f.accountNumber ?? '').trim().isEmpty;
      rows.add([
        Row(mainAxisSize: MainAxisSize.min, children: [
          Flexible(child: kCell('${f.vendorCode}  ${_vendorLabel(f.vendorId, f.vendorNameTh)}  (${g.value.length})', bold: true)),
          if (noBank && transfer) ...[const SizedBox(width: 6), ImKit.chip(e ? 'no bank account' : 'ไม่มีบัญชีธนาคาร', ImKit.redSoft, ImKit.red)],
        ]),
        kCell([if ((f.bankName ?? '').isNotEmpty) f.bankName!, if ((f.accountNumber ?? '').isNotEmpty) f.accountNumber!].join(' '), color: ImKit.ink2),
        kCell(''),
        kCell(_fmt.format(g.value.fold(0.0, (s, r) => s + r.source.invoiceAmountLc)), mono: true, bold: true),
        kCell(_fmt.format(g.value.fold(0.0, (s, r) => s + amt(r))), mono: true, bold: true),
        if (_isDraft) const SizedBox(),
      ]);
      colors.add(const Color(0xFFF3F5F6));
      for (final r in g.value) {
        final s = r.source;
        final partial = amt(r) < s.invoiceAmountLc - 0.005;
        final over = s.dueDate != null && s.dueDate!.isBefore(DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day));
        rows.add([
          Padding(padding: const EdgeInsets.only(left: 20), child: kCell('${s.invoiceNo}  ${_fmtDate(s.invoiceDate)}')),
          kCell(''),
          Row(mainAxisSize: MainAxisSize.min, children: [kCell(_fmtDate(s.dueDate)), if (over) ...[const SizedBox(width: 4), ImKit.chip(e ? 'overdue' : 'เกิน', ImKit.redSoft, ImKit.red)]]),
          kCell(_fmt.format(s.invoiceAmountLc), mono: true),
          _isDraft
              ? Row(mainAxisSize: MainAxisSize.min, children: [
                  if (partial) ...[ImKit.chip(e ? 'partial' : 'บางส่วน', ImKit.goldSoft, ImKit.amber), const SizedBox(width: 4)],
                  SizedBox(
                    width: 120,
                    child: TextField(
                      controller: r.amtCtrl,
                      textAlign: TextAlign.right,
                      style: const TextStyle(fontSize: 12.5),
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.,]'))],
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 7)),
                    ),
                  ),
                ])
              : kCell('${partial ? (e ? '(partial) ' : '(บางส่วน) ') : ''}${_fmt.format(s.paymentAmountLc)}', mono: true, color: partial ? ImKit.amber : null),
          if (_isDraft)
            IconButton(
              icon: const Icon(Icons.delete_outline, size: 16),
              color: ImKit.red,
              tooltip: e ? 'Remove' : 'เอาออก',
              onPressed: () => setState(() {
                _lineRows.remove(r);
                r.dispose();
              }),
            ),
        ]);
        colors.add(null);
      }
    }
    return kCard(
      title: e ? 'Bills to pay' : 'ใบตั้งหนี้ที่จ่าย',
      count: _isDraft
          ? (e ? 'Grouped by vendor · edit amounts while draft' : 'จัดกลุ่มตามผู้ขาย · แก้ยอดจ่ายได้ขณะเป็นร่าง')
          : (e ? 'Grouped by vendor' : 'จัดกลุ่มตามผู้ขาย'),
      trailing: _isDraft
          ? kGhost(e ? 'Select bills' : 'เลือกใบตั้งหนี้', Icons.add, _canPickOrSave ? _openInvoicePicker : null)
          : null,
      padding: EdgeInsets.zero,
      child: kTable([
        KCol(e ? 'Vendor / bill' : 'ผู้ขาย / ใบตั้งหนี้', 7),
        KCol(e ? 'Pay to account' : 'บัญชีรับเงิน', 4),
        KCol(e ? 'Due' : 'ครบกำหนด', 3),
        KCol(e ? 'Bill amount' : 'ยอดใบตั้งหนี้', 3, num: true),
        KCol(e ? 'Amount to pay' : 'ยอดจ่าย', 4, num: true),
        if (_isDraft) const KCol('', 1),
      ], rows, rowColors: colors, minWidth: 1000, rowMinHeight: 40, empty: e ? 'No bills yet — press Select bills' : 'ยังไม่มีรายการ — กด "เลือกใบตั้งหนี้"'),
    );
  }

  // ── แท็บรายการบัญชี: Dr บัญชีเจ้าหนี้ของผู้ขาย / Cr บัญชีตามประเภทการชำระ (เดิมเป็น dialog) ──
  Widget _glCard(bool e) {
    final cr = _selectedPaymentMethod;
    double amt(_LineRow r) => double.tryParse(r.amtCtrl.text.replaceAll(',', '')) ?? r.source.paymentAmountLc;
    final rows = <List<Widget>>[
      for (final r in _lineRows)
        () {
          final v = _vendorById(r.source.vendorId);
          return [
            kCell(v?.apAccountId != null ? '${v!.apAccountCode}  ${v.apAccountNameThai ?? ''}' : (e ? '(no AP account on vendor)' : '(ยังไม่ได้ตั้งบัญชีเจ้าหนี้ให้ผู้ขาย)'),
                color: v?.apAccountId != null ? null : ImKit.amber),
            kCell('${r.source.vendorCode} · ${r.source.invoiceNo}', color: ImKit.ink2),
            kCell(_fmt.format(amt(r)), mono: true),
            kCell(''),
          ];
        }(),
      [
        kCell(cr != null ? '${cr.glAccountCode ?? ''}  ${cr.glAccountName ?? cr.displayName}' : (e ? '(no payment method selected)' : '(ยังไม่ได้เลือกประเภทการชำระ)'),
            bold: true, color: cr != null ? null : ImKit.amber),
        kCell(cr?.displayName ?? '', color: ImKit.ink2),
        kCell(''),
        kCell(_fmt.format(_totalPayment), mono: true, bold: true),
      ],
    ];
    return kCard(
      title: e ? 'Journal' : 'รายการบัญชี',
      count: e ? 'DR vendor AP account · CR cash/bank of the payment method' : 'เดบิตบัญชีเจ้าหนี้ของผู้ขาย · เครดิตบัญชีเงินสด/ธนาคารตามประเภทการชำระ',
      padding: EdgeInsets.zero,
      child: kTable([
        KCol(e ? 'Account' : 'บัญชี', 6),
        KCol(e ? 'Reference' : 'อ้างอิง', 4),
        KCol(e ? 'Debit' : 'เดบิต', 3, num: true),
        KCol(e ? 'Credit' : 'เครดิต', 3, num: true),
      ], _lineRows.isEmpty ? [] : rows, minWidth: 760, empty: e ? 'No bills selected yet' : 'ยังไม่ได้เลือกใบตั้งหนี้'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isEnglish = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = isEnglish;
    final e = isEnglish;
    final status = widget.run?.status ?? 'Draft';
    final actions = widget.run?.actions ?? const DocActions();
    final menu = MenuScope.of(context);
    final canDelete = menu?.canDelete ?? true;
    final canApprove = menu?.canApprove ?? true;
    DocBarAction lock(DocBlock? b, String label, VoidCallback f, {Color? fg, Color bg = Colors.white, bool primary = false}) =>
        DocBarAction(label, b == null && !_saving ? f : null, fg: fg ?? kInk, bg: bg, primary: primary, tooltip: b?.text(e));
    final hasLines = widget.run != null && widget.run!.lines.isNotEmpty;
    final acts = <DocBarAction>[
      if (_isDraft) DocBarAction(e ? 'Cancel' : 'ยกเลิก', _saving ? null : widget.onCancel, fg: kInk),
      if (widget.run != null && status == 'Draft' && canDelete) lock(actions.deleteBlock, e ? 'Delete' : 'ลบ', _delete, fg: ImKit.red),
      if (['Submitted', 'Approved', 'Completed'].contains(status) && (status == 'Submitted' || canApprove))
        lock(actions.reverseBlock, status == 'Completed' ? (e ? 'Reverse payment' : 'ถอยการส่งชำระ') : (e ? 'Reverse to draft' : 'ถอยเป็นร่าง'), _reverse),
      if (status == 'Approved' && canDelete) lock(actions.voidBlock, e ? 'Void' : 'ยกเลิกเอกสาร', _void, fg: ImKit.red),
      if (['Approved', 'Completed'].contains(status) && hasLines) DocBarAction(e ? 'Print RA' : 'พิมพ์ใบขออนุมัติจ่าย', _saving ? null : _showRaPreview, fg: kInk),
      if (['Approved', 'Completed'].contains(status) && hasLines && _bankFmtId != null)
        DocBarAction(e ? 'Bank file' : 'สร้างไฟล์ธนาคาร', _saving ? null : _generateBankFile, fg: kInk),
      if (_isDraft)
        DocBarAction(e ? 'Save' : 'บันทึก', _saving || !(_canPickOrSave || widget.run != null) ? null : _save,
            fg: widget.run != null && status == 'Draft' ? kInk : const Color(0xFF0B3A2A), bg: widget.run != null && status == 'Draft' ? Colors.white : ImKit.gold, primary: widget.run == null),
      if (widget.run != null && status == 'Draft') DocBarAction(e ? 'Submit for approval' : 'ส่งอนุมัติ', _saving ? null : _submit, fg: const Color(0xFF0B3A2A), bg: ImKit.gold, primary: true),
      if (status == 'Approved' && hasLines) DocBarAction(e ? 'Send for payment' : 'ส่งชำระ', _saving ? null : _sendForPayment, fg: const Color(0xFF0B3A2A), bg: ImKit.gold, primary: true),
    ];

    // ตัวเลขสรุป
    double amt(_LineRow r) => double.tryParse(r.amtCtrl.text.replaceAll(',', '')) ?? r.source.paymentAmountLc;
    final vendors = {for (final r in _lineRows) r.source.vendorId}.length;
    final partial = _lineRows.where((r) => amt(r) < r.source.invoiceAmountLc - 0.005).length;
    final noBank = {for (final r in _lineRows) if ((r.source.accountNumber ?? '').trim().isEmpty) r.source.vendorCode};
    final today = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);
    final overdue = _lineRows.where((r) => r.source.dueDate != null && r.source.dueDate!.isBefore(today)).toList();
    final transfer = _selectedPaymentMethod?.methodType == 'TRANSFER';

    Widget dateField(String label, DateTime? v, ValueChanged<DateTime?> on, {bool clearable = false}) => kDate(label, v, on);

    final showApproval = widget.run != null && !['Draft', 'Void', 'Deleted'].contains(status);
    final tabs = <(int, String)>[
      (0, '${e ? 'Bills' : 'รายการ'} ${_lineRows.length}'),
      (1, e ? 'Journal' : 'รายการบัญชี'),
      if (showApproval) (2, e ? 'Approval' : 'การอนุมัติ'),
      if (widget.run != null) (3, '${e ? 'History' : 'ประวัติการถอย/ยกเลิก'} ${actions.history.length}'),
    ];
    final tab = tabs.any((t) => t.$1 == _tab) ? _tab : 0;

    return kPage(
      header: kHeaderBar(
        code: widget.run?.runNumber ?? (e ? '(new)' : '(ใหม่)'),
        title: '${e ? 'pay' : 'จ่าย'} ${_fmtDate(_paymentDate ?? _runDate)}${_selectedPaymentMethod == null ? '' : ' · ${_selectedPaymentMethod!.displayName}'}',
        badges: [
          if (widget.run != null) _statusChip(status, e),
          if (widget.run?.glDocNo != null) Text('GL ${widget.run!.glDocNo}', style: const TextStyle(color: Colors.white, fontSize: 12)),
        ],
        acts: acts,
        busy: _saving,
      ),
      top: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        kKpis([
          ImKpi(e ? 'Total to pay' : 'ยอดจ่ายรวม', _fmt.format(_totalPayment), e ? '$vendors vendors · ${_lineRows.length} bills' : '$vendors ผู้ขาย · ${_lineRows.length} ใบ'),
          ImKpi(e ? 'Partial payments' : 'จ่ายบางส่วน', '$partial', e ? 'less than the bill amount' : 'ยอดจ่ายน้อยกว่ายอดใบตั้งหนี้', warn: partial > 0),
          if (transfer) ImKpi(e ? 'No bank account' : 'ไม่มีบัญชีธนาคาร', '${noBank.length}', noBank.isEmpty ? (e ? 'all vendors can be paid by transfer' : 'โอนได้ทุกราย') : noBank.take(3).join(', '), warn: noBank.isNotEmpty),
          ImKpi(e ? 'Already overdue' : 'เกินกำหนดแล้ว', _fmt.format(overdue.fold(0.0, (s, r) => s + amt(r))), e ? '${overdue.length} bills' : '${overdue.length} ใบ'),
        ]),
        if (widget.run?.status == 'Void' && (widget.run?.voidReason ?? '').isNotEmpty) ...[
          const SizedBox(height: 8),
          kNote('${e ? 'Void reason' : 'เหตุผลการยกเลิก'}: ${widget.run!.voidReason}', color: ImKit.red),
        ],
        const SizedBox(height: 12),
        kCard(
          title: e ? 'Payment' : 'การจ่าย',
          count: _readOnly ? (e ? 'Read-only — not a draft' : 'อ่านอย่างเดียว — ไม่ใช่ร่าง') : null,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            kRow([
              dateField(e ? 'Process date' : 'วันที่ทำจ่าย', _runDate, (d) {
                if (d != null) setState(() => _runDate = d);
              }),
              dateField(e ? 'Payment date' : 'วันที่จ่าย', _paymentDate, (d) => setState(() => _paymentDate = d)),
              dateField(e ? 'Due on/before' : 'ครบกำหนดชำระไม่เกิน', _dueDateFilter, (d) => setState(() => _dueDateFilter = d)),
            ]),
            const SizedBox(height: 8),
            kRow([
              DropdownButtonFormField<int?>(
                value: _paymentMethodId,
                isExpanded: true,
                decoration: kDec(e ? 'Payment method' : 'ประเภทการชำระ'),
                items: [
                  DropdownMenuItem(value: null, child: Text(e ? '(Not specified)' : '(ไม่ระบุ)')),
                  ..._paymentMethodOptions.map((m) => DropdownMenuItem(value: m.id, child: Text(m.displayName, overflow: TextOverflow.ellipsis))),
                ],
                onChanged: _readOnly
                    ? null
                    : (v) => setState(() {
                          _paymentMethodId = v;
                          final t = _selectedPaymentMethod?.methodType;
                          if (t != 'TRANSFER') _bankFmtId = null;
                          if (t != 'CHECK') _checkPrintConfigId = null;
                        }),
              ),
              DropdownButtonFormField<int?>(
                value: _bankFmtId,
                isExpanded: true,
                decoration: kDec(e ? 'Bank file format' : 'รูปแบบไฟล์ธนาคาร'),
                items: [
                  DropdownMenuItem(value: null, child: Text(e ? '(Not specified)' : '(ไม่ระบุ)')),
                  ..._fmtOptions.map((x) => DropdownMenuItem(value: x.id, child: Text('${x.formatCode} - ${x.formatName}', overflow: TextOverflow.ellipsis))),
                ],
                onChanged: (_readOnly || _selectedPaymentMethod?.methodType != 'TRANSFER') ? null : (v) => setState(() => _bankFmtId = v),
              ),
              DropdownButtonFormField<int?>(
                value: _checkPrintConfigId,
                isExpanded: true,
                decoration: kDec(e ? 'Cheque format' : 'รูปแบบเช็ค'),
                items: [
                  DropdownMenuItem(value: null, child: Text(e ? '(Not specified)' : '(ไม่ระบุ)')),
                  ..._checkPrintConfigOptions.map((c) => DropdownMenuItem(value: c.id, child: Text(c.configName, overflow: TextOverflow.ellipsis))),
                ],
                onChanged: (_readOnly || _selectedPaymentMethod?.methodType != 'CHECK') ? null : (v) => setState(() => _checkPrintConfigId = v),
              ),
            ]),
            const SizedBox(height: 8),
            kTxt(e ? 'Description' : 'คำอธิบาย', _descCtrl),
            if (_isDraft && _filtersChanged && _lineRows.isNotEmpty) ...[
              const SizedBox(height: 6),
              kNote(e ? 'Payment method or due date changed — select bills again if needed, then save.' : 'เปลี่ยนประเภทการชำระหรือวันครบกำหนดแล้ว — เลือกใบตั้งหนี้ใหม่ถ้าต้องการ แล้วกดบันทึก', color: ImKit.amber),
            ],
          ]),
        ),
        const SizedBox(height: 12),
        Wrap(spacing: 6, runSpacing: 6, children: [for (final t in tabs) ReportChip(t.$2, tab == t.$1, () => setState(() => _tab = t.$1))]),
      ]),
      sections: [
        (0, '', switch (tab) {
          1 => _glCard(e),
          2 => kCard(
              title: e ? 'Approval' : 'การอนุมัติ',
              // แผงอนุมัติกลาง (ตามลำดับ / คนใดคนหนึ่ง) — ปฏิเสธ = กลับเป็นร่าง
              child: DocApprovalPanel(
                docNo: widget.run!.runNumber ?? '',
                approvals: widget.run!.approvals,
                approvalMode: widget.run!.approvalMode,
                awaiting: status == 'Submitted',
                onApprove: (r) => widget.svc.approveRun(widget.run!.id!, remarks: r),
                onReject: (r) => widget.svc.rejectRun(widget.run!.id!, remarks: r),
                onDone: () async {
                  widget.onRefresh();
                  final updated = await widget.svc.fetchRow(widget.run!.id!);
                  if (mounted) widget.onSaved(updated);
                },
              )),
          3 => kCard(
              title: e ? 'Reverse / void history' : 'ประวัติการถอย/ยกเลิก',
              child: DocReverseHistoryPanel(history: actions.history, isDeleted: status == 'Deleted', isEnglish: e, margin: EdgeInsets.zero)),
          _ => _linesCard(e),
        }),
      ],
    );
  }
}

class _InvoicePickerDialog extends StatefulWidget {
  final int? runId; // ฉบับที่กำลังแก้ — ไม่นับว่าซ้ำ
  final ApPaymentRunService svc;
  final Set<int> existingTxnIds;
  final int? paymentMethodId;
  final DateTime? dueDateMax;

  const _InvoicePickerDialog({
    this.runId,
    required this.svc,
    required this.existingTxnIds,
    this.paymentMethodId,
    this.dueDateMax,
  });

  @override
  State<_InvoicePickerDialog> createState() => _InvoicePickerDialogState();
}

class _InvoicePickerDialogState extends State<_InvoicePickerDialog> {
  final _vendorCtrl = TextEditingController();
  final _refNoCtrl = TextEditingController();
  DateTime? _dateFrom;
  DateTime? _dateTo;

  List<ApOpenInvoice> _invoices = [];
  final Set<int> _selected = {};
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _search();
  }

  @override
  void dispose() {
    _vendorCtrl.dispose();
    _refNoCtrl.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    setState(() => _loading = true);
    try {
      final rows = await widget.svc.fetchOpenInvoices(
        vendorCode: _vendorCtrl.text.trim().isEmpty ? null : _vendorCtrl.text.trim(),
        dateFrom: _dateFrom == null ? null : formatLocalDate(_dateFrom!),
        dateTo:   _dateTo   == null ? null : formatLocalDate(_dateTo!),
        paymentMethodId: widget.paymentMethodId,
        dueDateMax: widget.dueDateMax == null ? null : formatLocalDate(widget.dueDateMax!),
        refNo: _refNoCtrl.text.trim().isEmpty ? null : _refNoCtrl.text.trim(),
        runId: widget.runId,
      );
      if (mounted) {
        setState(() {
          _invoices = rows.where((r) => !widget.existingTxnIds.contains(r.txnId)).toList();
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _addSelected() {
    final lines = _invoices
        .where((inv) => _selected.contains(inv.txnId))
        .map((inv) => ApPaymentRunLine(
              apTransactionId: inv.txnId,
              vendorId: inv.vendorId,
              vendorCode: inv.vendorCode,
              vendorNameTh: inv.vendorNameTh,
              bankName: inv.bankName,
              bankBranchName: inv.bankBranchName,
              accountNumber: inv.accountNumber,
              accountName: inv.accountName,
              invoiceNo: inv.docNo,
              invoiceDate: inv.docDate,
              dueDate: inv.dueDate,
              invoiceAmountLc: inv.totalAmountLc,
              paymentAmountLc: inv.balanceAmountLc,
              currencyCode: inv.currencyCode,
              exchangeRate: inv.exchangeRate,
            ))
        .toList();
    Navigator.of(context).pop(lines);
  }

  @override
  Widget build(BuildContext context) {
    final isEnglish = context.watch<LanguageProvider>().isEnglish;
    final l = AppL10n(isEnglish);
    return Dialog(
      child: SizedBox(
        width: 900,
        height: 600,
        child: Column(children: [
          // Title
          Container(
            color: Colors.blue[700],
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(children: [
              const Icon(Icons.receipt_long, color: Colors.white, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(isEnglish ? 'Select Invoices' : 'เลือกใบแจ้งหนี้',
                    style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 14)),
              ),
              IconButton(
                  icon: const Icon(Icons.close, color: Colors.white, size: 18),
                  onPressed: () => Navigator.of(context).pop(null)),
            ]),
          ),
          if (widget.paymentMethodId != null || widget.dueDateMax != null)
            Container(
              width: double.infinity,
              color: Colors.amber.shade50,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Text(
                isEnglish
                    ? 'Scoped by the payment approval note\'s filters: '
                        '${widget.paymentMethodId != null ? 'payment method' : ''}'
                        '${widget.paymentMethodId != null && widget.dueDateMax != null ? ', ' : ''}'
                        '${widget.dueDateMax != null ? 'due date on/before ${formatLocalDate(widget.dueDateMax!)}' : ''}'
                    : 'กรองตามใบอนุมัติจ่าย: '
                        '${widget.paymentMethodId != null ? 'ประเภทการชำระ' : ''}'
                        '${widget.paymentMethodId != null && widget.dueDateMax != null ? ', ' : ''}'
                        '${widget.dueDateMax != null ? 'ครบกำหนดชำระไม่เกิน ${formatLocalDate(widget.dueDateMax!)}' : ''}',
                style: TextStyle(fontSize: 11, color: Colors.amber.shade900),
              ),
            ),
          // Filter row
          Container(
            color: Colors.blue.shade50,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(children: [
              SizedBox(
                width: 180,
                child: TextField(
                  autofocus: true,
                  controller: _vendorCtrl,
                  decoration: InputDecoration(
                      labelText: isEnglish ? 'Vendor Code' : 'รหัสเจ้าหนี้',
                      isDense: true,
                      border: const OutlineInputBorder(),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6)),
                  onSubmitted: (_) => _search(),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 180,
                child: TextField(
                  controller: _refNoCtrl,
                  decoration: InputDecoration(
                      labelText: isEnglish ? 'Vendor Invoice No.' : 'เลขที่ใบกำกับผู้ขาย',
                      isDense: true,
                      border: const OutlineInputBorder(),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6)),
                  onSubmitted: (_) => _search(),
                ),
              ),
              const SizedBox(width: 8),
              _DateBtn(
                label: isEnglish ? 'From Date' : 'วันที่จาก',
                date: _dateFrom,
                onPick: (d) => setState(() => _dateFrom = d),
              ),
              const SizedBox(width: 8),
              _DateBtn(
                label: isEnglish ? 'To Date' : 'วันที่ถึง',
                date: _dateTo,
                onPick: (d) => setState(() => _dateTo = d),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                icon: const Icon(Icons.search, size: 16),
                label: Text(l.search),
                onPressed: _search,
              ),
              const Spacer(),
              Text(
                  isEnglish
                      ? '${_selected.length} selected'
                      : '${_selected.length} รายการที่เลือก',
                  style: TextStyle(color: Colors.grey[600], fontSize: 12)),
            ]),
          ),
          // Table header
          Container(
            color: Colors.blue[100],
            child: Row(children: [
              SizedBox(width: 40, child: Checkbox(
                tristate: true,
                value: _selected.isEmpty ? false : (_selected.length == _invoices.length ? true : null),
                onChanged: (v) => setState(() {
                  if (v == true) {
                    _selected.addAll(_invoices.where((i) => i.inRef == null).map((i) => i.txnId));
                  } else {
                    _selected.clear();
                  }
                }),
              )),
              _ph(isEnglish ? 'Vendor Code' : 'รหัสเจ้าหนี้', 110),
              _ph(isEnglish ? 'Vendor Name' : 'ชื่อเจ้าหนี้', 160),
              _ph(isEnglish ? 'Account No.' : 'เลขที่บัญชี', 120),
              _ph(isEnglish ? 'Invoice No.' : 'เลขที่ใบแจ้งหนี้', 130),
              _ph(isEnglish ? 'Vendor Invoice No.' : 'เลขที่ใบกำกับผู้ขาย', 130),
              _ph(isEnglish ? 'Invoice Date' : 'วันที่ใบ', 90),
              _ph(isEnglish ? 'Due Date' : 'วันครบกำหนด', 90),
              _ph(isEnglish ? 'Invoice Amount' : 'ยอดใบแจ้งหนี้', 110, right: true),
              _ph(isEnglish ? 'Balance' : 'ยอดคงเหลือ', 110, right: true),
            ]),
          ),
          // Rows
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _invoices.isEmpty
                    ? Center(child: Text(
                        isEnglish ? 'No outstanding invoices found' : 'ไม่พบใบแจ้งหนี้ที่ค้างชำระ',
                        style: TextStyle(color: Colors.grey[500])))
                    : ListView.builder(
                        itemCount: _invoices.length,
                        itemBuilder: (ctx, i) {
                          final inv = _invoices[i];
                          final sel = _selected.contains(inv.txnId);
                          return Container(
                            decoration: BoxDecoration(
                                color: sel ? Colors.blue.shade50 : null,
                                border: const Border(
                                    bottom: BorderSide(color: Color(0xFFE0E0E0)))),
                            child: InkWell(
                              onTap: inv.inRef != null ? null : () => setState(() {
                                if (sel) {
                                  _selected.remove(inv.txnId);
                                } else {
                                  _selected.add(inv.txnId);
                                }
                              }),
                              child: Row(children: [
                                SizedBox(width: 40,
                                    child: Checkbox(
                                        value: sel,
                                        onChanged: inv.inRef != null ? null : (v) => setState(() {
                                              if (v == true) {
                                                _selected.add(inv.txnId);
                                              } else {
                                                _selected.remove(inv.txnId);
                                              }
                                            }))),
                                _pd(inv.vendorCode, 110),
                                _pd(
                                    isEnglish && (inv.vendorNameEn ?? '').isNotEmpty
                                        ? inv.vendorNameEn!
                                        : inv.vendorNameTh,
                                    160),
                                _pd(inv.accountNumber ?? '', 120),
                                _pd(inv.inRef == null ? inv.docNo : '${inv.docNo}\n(${isEnglish ? 'in' : 'อยู่ใน'} ${inv.inRef})', 130),
                                _pd(inv.refNo ?? '', 130),
                                _pd(_fmtDate(inv.docDate), 90),
                                _pd(_fmtDate(inv.dueDate), 90),
                                _pd(_fmt.format(inv.totalAmountLc), 110, right: true),
                                _pd(_fmt.format(inv.balanceAmountLc), 110,
                                    right: true,
                                    color: Colors.blue[700]),
                              ]),
                            ),
                          );
                        }),
          ),
          // Footer
          Container(
            padding: const EdgeInsets.all(10),
            child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              TextButton(
                  onPressed: () => Navigator.of(context).pop(null),
                  child: Text(l.cancel)),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                icon: const Icon(Icons.check, size: 16),
                label: Text(isEnglish
                    ? 'Add ${_selected.length} items'
                    : 'เพิ่ม ${_selected.length} รายการ'),
                style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.blue[600],
                    foregroundColor: Colors.white),
                onPressed: _selected.isEmpty ? null : _addSelected,
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _ph(String label, double w, {bool right = false}) => Container(
        width: w,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        alignment: right ? Alignment.centerRight : Alignment.centerLeft,
        child: Text(label,
            style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: Colors.blue[800])),
      );

  Widget _pd(String text, double w, {bool right = false, Color? color}) => Container(
        width: w,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        alignment: right ? Alignment.centerRight : Alignment.centerLeft,
        child: Text(text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: color)),
      );
}

// ── Small date button ─────────────────────────────────────────────────────────
class _DateBtn extends StatelessWidget {
  final String label;
  final DateTime? date;
  final ValueChanged<DateTime?> onPick;
  const _DateBtn({required this.label, required this.date, required this.onPick});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () async {
        final d = await showDatePicker(
          context: context,
          initialDate: date ?? DateTime.now(),
          firstDate: DateTime(2000),
          lastDate: DateTime(2099),
        );
        onPick(d);
      },
      child: InputDecorator(
        decoration: InputDecoration(
            labelText: label,
            isDense: true,
            border: const OutlineInputBorder(),
            contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            suffixIcon: date != null
                ? GestureDetector(
                    onTap: () => onPick(null),
                    child: const Icon(Icons.clear, size: 14))
                : null),
        child: SizedBox(
          width: 90,
          child: Text(date == null ? '' : DateFormat('dd/MM/yyyy').format(date!),
              style: const TextStyle(fontSize: 12)),
        ),
      ),
    );
  }
}

// ── Document type search dialog (ค้นหาจากตาราง sa_module_document — เฉพาะโมดูล AP ประเภทเอกสาร 80) ──
class _PaymentDocTypeSearchDialog extends StatefulWidget {
  const _PaymentDocTypeSearchDialog();

  @override
  State<_PaymentDocTypeSearchDialog> createState() => _PaymentDocTypeSearchDialogState();
}

class _PaymentDocTypeSearchDialogState extends State<_PaymentDocTypeSearchDialog> {
  final _docSvc = ModuleDocumentService();
  List<ModuleDocument> _allDocs = [];
  bool _loading = true;
  String _search = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final rows = await _docSvc.fetchRows();
      if (!mounted) return;
      setState(() {
        _allDocs = rows.where((d) => d.isDocType && d.sysModule == '21' && d.sysDocType == '80').toList();
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEnglish = context.watch<LanguageProvider>().isEnglish;
    final filtered = _allDocs.where((d) {
      if (_search.isEmpty) return true;
      final q = _search.toLowerCase();
      return d.docCode.toLowerCase().contains(q) ||
          d.docNameThai.toLowerCase().contains(q) ||
          d.docNameEng.toLowerCase().contains(q);
    }).toList();

    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480, maxHeight: 520),
        child: Column(
          children: [
            Container(
              color: Colors.green[700],
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(children: [
                const Icon(Icons.search, color: Colors.white, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isEnglish ? 'Select payment document type' : 'เลือกประเภทเอกสารการจ่ายชำระ',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, color: Colors.white, size: 20),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.all(8.0),
              child: TextField(
                autofocus: true,
                decoration: InputDecoration(
                  labelText: isEnglish ? 'Search by code or name' : 'ค้นหาด้วยรหัสหรือชื่อ',
                  prefixIcon: const Icon(Icons.search),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                onChanged: (v) => setState(() => _search = v),
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : filtered.isEmpty
                      ? Center(
                          child: Text(
                              isEnglish
                                  ? 'No payment document type found.\nPlease set one up in Document Type Setup (AP, doc type 80).'
                                  : 'ไม่พบประเภทเอกสารการจ่ายชำระ\nกรุณาตั้งค่าที่หน้าจอตั้งค่าประเภทเอกสาร (AP, ประเภทเอกสาร 80)',
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: Colors.grey)),
                        )
                      : ListView.builder(
                          itemCount: filtered.length,
                          itemBuilder: (_, i) {
                            final d = filtered[i];
                            return ListTile(
                              dense: true,
                              title: Text(isEnglish
                                  ? (d.docNameEng.isNotEmpty ? d.docNameEng : d.docNameThai)
                                  : d.docNameThai),
                              subtitle: Text(d.docCode),
                              onTap: () => Navigator.of(context).pop(d),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }
}

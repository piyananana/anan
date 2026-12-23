// lib/po/screens/po_pr_po_status_report_screen.dart — สถานะใบขอซื้อ → ใบสั่งซื้อ → รับสินค้า ระดับบรรทัด บนชุดรายงานกลาง
// (user 2026-12-04, project_po_redesign ข้อ 8)
//   ซ้าย: ณ วันที่ + ช่วงวันที่ใบขอซื้อ · สถานะใบขอซื้อ · ความคืบหน้า · สินค้า · คลัง (+ ใบสั่งซื้อที่ไม่มีใบขอซื้อ) · เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป (ใบขอซื้อในช่วง อนุมัติแล้วยังไม่ออก PO + อายุเก่าสุด สั่งแล้วรอรับ รอบเวลาเฉลี่ย PR->PO เลยวันที่ต้องการ)
//        + ตาราง/PDF/Excel จัดกลุ่มตามใบขอซื้อ: ขอ / สั่งแล้ว / ใบสั่งซื้อ / รับแล้ว / ความคืบหน้า / ต้องการภายใน
//        ตัวกรองผู้ขอบนแถบเครื่องมือ (จากผลลัพธ์) · กดแถวเพื่อเปิดใบขอซื้อ/ใบสั่งซื้อ
//   backend: GET /pr_po_status_report
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../im/widgets/im_report_kit.dart';
import '../../sa/models/sa_company.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../widgets/po_report_kit.dart';
import '../../im/models/im_uom.dart';

class PrPoStatusReportScreen extends StatefulWidget {
  const PrPoStatusReportScreen({super.key});
  @override
  State<PrPoStatusReportScreen> createState() => _State();
}

const _prStatuses = ['Draft', 'Submitted', 'Approved', 'PartiallyConverted', 'FullyConverted', 'Rejected', 'Closed', 'Void'];
const _progresses = ['not_ordered', 'partial_order', 'waiting', 'partial_receipt', 'received', 'closed'];

class _State extends State<PrPoStatusReportScreen> {
  final _im = ImFilter()..types.clear();
  final Set<int> _wh = {};
  final Set<String> _st = {};
  final Set<String> _pg = {};
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  DateTime _asOf = DateTime.now();
  DateTime _from = DateTime(DateTime.now().year, DateTime.now().month - 1, 1);
  DateTime _to = DateTime.now();
  bool _withPo = true;

  List<Map<String, dynamic>> _rows = [];
  String? _requester; // กรองผู้ขอจากผลลัพธ์
  String _runCond = '';
  int _version = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _im.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      _userName = (await AuthService().getAuthHeader())['UserName'] ?? '';
      _company = await CompanyService().fetchCompany();
      await ImFilter.loadLookups();
    } catch (ex) {
      _error = ex.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _generate() async {
    setState(() => _generating = true);
    try {
      final j = await poGet('pr_po_status_report', {
        'as_of': arYmd.format(_asOf),
        'pr_date_from': arYmd.format(_from),
        'pr_date_to': arYmd.format(_to),
        if (_st.isNotEmpty) 'pr_statuses': _st.join(','),
        if (_pg.isNotEmpty) 'progress': _pg.join(','),
        ..._im.params(branch: false, uom: false, warehouse: false),
        if (_wh.isNotEmpty) 'warehouse_ids': _wh.join(','),
        if (_withPo) 'include_po': '1',
      });
      if (!mounted) return;
      final e = _isEnglish;
      setState(() {
        _rows = [for (final x in (j as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        _generated = true;
        _requester = null;
        _runCond = [
          '${e ? 'PR date' : 'วันที่ใบขอซื้อ'} ${arDmy.format(_from)} - ${arDmy.format(_to)}',
          '${e ? 'as of' : 'ณ'} ${arDmy.format(_asOf)}',
          if (_st.isNotEmpty) '${e ? 'Status' : 'สถานะ'}: ${_st.map((s) => poStatusName(s, e)).join(', ')}',
          if (_pg.isNotEmpty) '${e ? 'Progress' : 'ความคืบหน้า'}: ${_pg.map((s) => poProgressName(s, e)).join(', ')}',
          _im.label(e, warehouse: false),
          PoWarehouseCard.label2(_wh, e),
          if (_withPo) e ? 'incl. POs without PR' : 'รวมใบสั่งซื้อที่ไม่มีใบขอซื้อ',
        ].where((s) => s.isNotEmpty).join('  |  ');
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Map<String, dynamic> _presetNow() => {'im': _im.toPreset(), 'wh': _wh.toList(), 'st': _st.toList(), 'pg': _pg.toList(), 'po': _withPo};
  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      if (p['im'] is Map) _im.applyPreset(Map<String, dynamic>.from(p['im'] as Map));
      _wh
        ..clear()
        ..addAll(((p['wh'] as List?) ?? const []).map((x) => (x as num).toInt()));
      _st
        ..clear()
        ..addAll(((p['st'] as List?) ?? const []).map((x) => '$x'));
      _pg
        ..clear()
        ..addAll(((p['pg'] as List?) ?? const []).map((x) => '$x'));
      _withPo = p['po'] != false;
    });
    _generate();
  }

  Widget _chips(bool e, Set<String> sel, List<String> keys, String Function(String, bool) name) => Wrap(spacing: 4, runSpacing: 4, children: [
        ReportChip(e ? 'All' : 'ทั้งหมด', sel.isEmpty, () => setState(sel.clear)),
        for (final k in keys)
          ReportChip(name(k, e), sel.contains(k), () => setState(() {
                sel.contains(k) ? sel.remove(k) : sel.add(k);
                if (sel.length == keys.length) sel.clear();
              })),
      ]);

  List<Widget> _filters(bool e) => [
        ArDateRangeCard(
            no: 1,
            isEnglish: e,
            label: e ? 'PR date' : 'วันที่ใบขอซื้อ',
            from: _from,
            to: _to,
            onChanged: (a, b) => setState(() {
                  _from = a;
                  _to = b;
                })),
        ReportFilterCard(no: 2, title: e ? 'Status and progress' : 'สถานะและความคืบหน้า', color: ImKit.gDoc, children: [
          ReportLabel(e ? 'As of (orders and receipts up to)' : 'ณ วันที่ (นับใบสั่ง/ใบรับถึงวันนี้)'),
          ArDateField('', _asOf, (d) => setState(() => _asOf = d ?? _asOf)),
          ReportLabel(e ? 'PR status' : 'สถานะใบขอซื้อ'),
          _chips(e, _st, _prStatuses, poStatusName),
          ReportLabel(e ? 'Line progress' : 'ความคืบหน้าของบรรทัด'),
          _chips(e, _pg, _progresses, poProgressName),
        ]),
        ImItemFilterCard(filter: _im, no: 3, isEnglish: e, onChanged: () => setState(() {}), showType: false, showCosting: false),
        PoWarehouseCard(no: 4, isEnglish: e, selected: _wh, onChanged: () => setState(() {}), extra: [
          ReportCheck(e ? 'Include POs without a PR' : 'รวมใบสั่งซื้อที่ไม่มีใบขอซื้อ', _withPo, (v) => setState(() => _withPo = v)),
        ]),
        ReportFilterCard(no: 5, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'po_pr_po_status', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'PR / PO Status Report' : 'รายงานสถานะใบขอซื้อ / ใบสั่งซื้อ'));
    return Scaffold(
      appBar: AppBar(title: const MenuTitle(), backgroundColor: ScreenTheme.of(context).bar, foregroundColor: Colors.white),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text(_error!, style: const TextStyle(color: ImKit.red)))
              : ReportShell(
                  title: title,
                  condition: _generated ? _runCond : '',
                  generating: _generating,
                  onGenerate: _generate,
                  filters: _filters(e),
                  body: !_generated
                      ? Center(child: Text(e ? 'Choose conditions and press Generate' : 'เลือกเงื่อนไขแล้วกด "ประมวลผล"', style: const TextStyle(color: ImKit.ink2)))
                      : _result(e, title, menu?.canPrint ?? true, menu?.canExport ?? true),
                ),
    );
  }

  String _item(Map<String, dynamic> r, bool e) => '${r['item_code'] ?? ''}  ${e && '${r['item_name_en'] ?? ''}'.trim().isNotEmpty ? r['item_name_en'] : r['item_name'] ?? ''}';

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final requesters = ({for (final r in _rows) '${r['requested_by_name'] ?? ''}'}..remove('')).toList()..sort();
    final shown = _requester == null ? _rows : _rows.where((r) => '${r['requested_by_name'] ?? ''}' == _requester).toList();
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final r in shown) {
      final k = r['kind'] == 'PO' ? 'PO|${r['po_id']}' : 'PR|${r['pr_id']}';
      groups.putIfAbsent(k, () => []).add(r);
    }
    final rows = <ArRow>[];
    final prs = <dynamic>{};
    var prLines = 0, notOrdered = 0, waiting = 0, overdueNeed = 0, oldest = 0;
    final cycles = <int>[];
    for (final g in groups.entries) {
      final f = g.value.first;
      final isPo = f['kind'] == 'PO';
      if (isPo) {
        rows.add(ArRow(ArRowKind.group, [
          '${e ? 'PO without PR' : 'ใบสั่งซื้อไม่มีใบขอซื้อ'} ${f['po_docs']} · ${f['vendor_code'] ?? ''} · ${arDate(f['first_po_date'])} · ${poStatusName('${f['status']}', e)}',
          null, null, '', null, '', '', '', '',
        ]));
      } else {
        prs.add(f['pr_id']);
        final appr = '${f['approver_names'] ?? ''}';
        rows.add(ArRow(ArRowKind.group, [
          [
            '${f['pr_doc_no']}',
            arDate(f['pr_doc_date']),
            if ('${f['requested_by_name'] ?? ''}'.isNotEmpty) '${f['requested_by_name']}',
            if (f['warehouse_code'] != null) '${f['warehouse_code']}',
            poStatusName('${f['status']}', e),
            if (f['approved_date'] != null) '${e ? 'approved' : 'อนุมัติ'} ${arDate(f['approved_date'])}${appr.isEmpty ? '' : ' ${e ? 'by' : 'โดย'} $appr'}',
          ].join(' · '),
          null, null, '', null, '', '', '', '',
        ]));
      }
      for (final r in g.value) {
        final p = '${r['progress']}';
        final wd = (r['waiting_days'] as num?)?.toInt();
        final cd = (r['cycle_days'] as num?)?.toInt();
        if (!isPo) {
          prLines++;
          if (wd != null) {
            notOrdered++;
            if (wd > oldest) oldest = wd;
          }
          if (cd != null) cycles.add(cd);
        }
        if (p == 'waiting' || p == 'partial_receipt') waiting++;
        final od = r['overdue_need'] == true;
        if (od) overdueNeed++;
        final pct = arNum(r['qty_ordered']) > 0 ? (arNum(r['qty_received']) / arNum(r['qty_ordered']) * 100).round() : 0;
        final prog = switch (p) {
          'not_ordered' || 'partial_order' => '${poProgressName(p, e)}${wd != null ? ' · $wd ${e ? 'd' : 'วัน'}' : ''}',
          'partial_receipt' => '${poProgressName(p, e)} $pct%',
          _ => poProgressName(p, e),
        };
        rows.add(ArRow(ArRowKind.detail, [
          _item(r, e),
          r['qty_requested'] == null ? null : arNum(r['qty_requested']),
          arNum(r['qty_ordered']),
          isPo ? '' : '${r['po_docs'] ?? ''}',
          arNum(r['qty_received']),
          uomNameOf(r, e),
          prog,
          arDate(r['needed_by_date']),
          cd == null ? '' : '$cd ${e ? 'd' : 'วัน'}',
        ],
            indent: 1,
            customerCode: isPo ? 'PO:${r['po_id']}' : 'PR:${r['pr_id']}',
            customerName: isPo ? '${r['po_docs']}' : '${r['pr_doc_no']}',
            color: od ? ImKit.red : (p == 'not_ordered' || p == 'partial_order' ? ImKit.amber : (p == 'received' ? ImKit.ok : null))));
      }
    }
    final avgCycle = cycles.isEmpty ? null : cycles.reduce((a, b) => a + b) / cycles.length;
    final kpis = [
      ImKpi(e ? 'PRs in range' : 'ใบขอซื้อในช่วง', '${prs.length}', e ? '$prLines lines' : '$prLines บรรทัด'),
      ImKpi(e ? 'Approved, not ordered' : 'อนุมัติแล้วยังไม่ออก PO', e ? '$notOrdered lines' : '$notOrdered บรรทัด', notOrdered > 0 ? (e ? 'oldest $oldest days' : 'เก่าสุด $oldest วัน') : '',
          warn: notOrdered > 0),
      ImKpi(e ? 'Ordered, waiting' : 'สั่งแล้วรอรับ', e ? '$waiting lines' : '$waiting บรรทัด', ''),
      ImKpi(e ? 'Average PR -> PO' : 'รอบเวลาเฉลี่ย PR -> PO', avgCycle == null ? '-' : '${avgCycle.toStringAsFixed(1)} ${e ? 'days' : 'วัน'}', e ? 'approval to first PO' : 'วันอนุมัติ ถึงวันที่ PO แรก'),
      ImKpi(e ? 'Past needed-by date' : 'เลยวันที่ต้องการ', e ? '$overdueNeed lines' : '$overdueNeed บรรทัด', e ? 'not fully received' : 'ยังรับไม่ครบ', warn: overdueNeed > 0),
    ];
    return ArReportResult(
      key: const ValueKey('poprstatus'),
      kpis: kpis,
      toolbar: requesters.length < 2
          ? null
          : Row(mainAxisSize: MainAxisSize.min, children: [
              Text(e ? 'Requester ' : 'ผู้ขอ ', style: const TextStyle(fontSize: 12.5, color: ImKit.ink2)),
              DropdownButton<String?>(
                value: _requester,
                isDense: true,
                style: Theme.of(context).textTheme.bodyMedium!.copyWith(fontSize: 12.5, color: Colors.black87),
                items: [
                  DropdownMenuItem<String?>(value: null, child: Text(e ? 'All' : 'ทั้งหมด')),
                  for (final n in requesters) DropdownMenuItem<String?>(value: n, child: Text(n)),
                ],
                onChanged: (v) => setState(() {
                  _requester = v;
                  _version++;
                }),
              ),
            ]),
      cols: [
        ArCol(e ? 'Item' : 'สินค้า', 10),
        ArCol(e ? 'Requested' : 'ขอ', 2.4, fmt: ArFmt.qty),
        ArCol(e ? 'Ordered' : 'สั่งแล้ว', 2.4, fmt: ArFmt.qty),
        ArCol(e ? 'PO' : 'ใบสั่งซื้อ', 4.5),
        ArCol(e ? 'Received' : 'รับแล้ว', 2.4, fmt: ArFmt.qty),
        ArCol(e ? 'Unit' : 'หน่วย', 2),
        ArCol(e ? 'Progress' : 'ความคืบหน้า', 5),
        ArCol(e ? 'Needed by' : 'ต้องการภายใน', 3),
        ArCol(e ? 'PR -> PO' : 'PR -> PO', 2.4),
      ],
      rows: rows,
      title: title,
      fileTh: 'สถานะใบขอซื้อ_ใบสั่งซื้อ',
      fileEn: 'PrPoStatus',
      condition: _requester == null ? _runCond : '$_runCond  |  ${e ? 'Requester' : 'ผู้ขอ'}: $_requester',
      summary: e
          ? '${prs.length} PRs · $notOrdered lines not ordered · $waiting waiting'
          : 'ใบขอซื้อ ${prs.length} ใบ · ยังไม่ออก PO $notOrdered บรรทัด · รอรับ $waiting บรรทัด',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      emptyText: e ? 'No documents in this range' : 'ไม่มีเอกสารในช่วงนี้',
      onCustomer: (code, name) {
        final kind = code.startsWith('PR:') ? 'PR' : 'PO';
        final id = int.tryParse(code.substring(3));
        if (id != null) showPoDocView(context, kind: kind, id: id, docNo: name, isEnglish: e);
      },
    );
  }
}

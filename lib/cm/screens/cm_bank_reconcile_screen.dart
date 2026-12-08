// lib/cm/screens/cm_bank_reconcile_screen.dart — กระทบยอดเงินฝากธนาคาร บนชุดรายงานกลาง (user 2026-12-02, project_cm_redesign_parts ส่วนที่ 3)
//   ซ้าย: 1 บัญชีและวันที่กระทบยอด (รายการที่ยังไม่จับคู่จากงวดก่อนแสดงด้วยเสมอ) / 2 จับคู่อัตโนมัติ / 3 แสดง
//   ขวา: ตัวเลขสรุป + แท็บ จับคู่รายการ (บรรทัด Statement ⇄ เอกสาร — หนึ่งบรรทัดหลายเอกสารได้) / งบกระทบยอด (PDF/Excel)
//   backend: GET /cm_reconcile/items (บรรทัด, เอกสาร, คู่ที่แนะนำ, ตัวเลขงบกระทบยอด)
//            POST /cm_reconcile/match (ตรวจยอด ทิศทาง จับคู่ซ้ำ บัญชี — เอกสารรอเคลียร์เป็นเคลียร์แล้วอัตโนมัติ)
//            PUT /cm_reconcile/statement_line/:id/unreconcile (กลับเป็นรอเคลียร์เฉพาะที่เคลียร์โดยการจับคู่)
//            POST /cm_reconcile/statement_line/:id/record_fee (สร้างธุรกรรม CM ร่าง 70/90 จากบรรทัดที่ไม่มีเอกสาร)
//   เมนูท้ายแถวเอกสาร (user 2026-12-04 ย้ายมาจากหน้ารายการรับ/จ่ายเงินเดิมที่ลบแล้ว — ใช้เมื่อไม่มี Statement):
//            PUT /cm_receipt|cm_payment/:id/clear | unclear (เคลียร์เอง / ยกเลิกการเคลียร์ — ต้องมีเหตุผล)
//            PUT /cm_receipt/:id/bounce (เช็คคืน — ยกเลิกใบเสร็จ AR ต้นทาง ใบแจ้งหนี้กลับมามียอดค้าง)
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_company.dart';
import '../../sa/models/sa_module_document.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_document_reverse_widgets.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../models/cm_bank_account.dart';
import '../models/cm_bank_statement.dart';
import '../services/cm_bank_account_service.dart';
import '../services/cm_bank_statement_service.dart';
import '../services/cm_transaction_service.dart';
import '../widgets/cm_report_kit.dart';

class CmBankReconcileScreen extends StatefulWidget {
  const CmBankReconcileScreen({super.key});
  @override
  State<CmBankReconcileScreen> createState() => _State();
}

class _State extends State<CmBankReconcileScreen> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  final _svc = CmBankStatementService();
  bool _isEnglish = false;
  bool _loading = true, _generating = false, _busy = false;
  Company? _company;
  String _userName = '';

  List<CmBankAccount> _accounts = [];
  int? _accId;
  DateTime _asOf = DateTime(DateTime.now().year, DateTime.now().month, 0); // สิ้นเดือนก่อน
  int _days = 3;
  bool _useRef = true;
  bool _showAll = false;

  CmReconcileData? _data;
  String _runCond = '';
  int _version = 0;
  int _tab = 0;
  int? _lineId; // บรรทัด Statement ที่เลือก
  final Set<String> _docKeys = {}; // เอกสารที่ติ๊ก (type+id)

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      _userName = (await AuthService().getAuthHeader())['UserName'] ?? '';
      _company = await CompanyService().fetchCompany();
      final acc = await CmBankAccountService().fetchRows();
      _accounts = acc.where((a) => a.cmType == 'BANK' && a.isActive).toList()..sort((a, b) => a.accountCode.compareTo(b.accountCode));
      if (_accounts.isNotEmpty) _accId = _accounts.first.id;
    } catch (ex) {
      _err('$ex');
    }
    if (mounted) setState(() => _loading = false);
  }

  void _err(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m.replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
  }

  void _ok(String m, {SnackBarAction? action}) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m), backgroundColor: Colors.green.shade700, action: action));
  }

  CmBankAccount? get _acc => _accounts.where((a) => a.id == _accId).firstOrNull;

  Future<void> _generate({bool keepSelection = false}) async {
    final e = _isEnglish;
    if (_accId == null) return _err(e ? 'Please select a bank account' : 'กรุณาเลือกบัญชีธนาคาร');
    setState(() => _generating = true);
    try {
      final d = await _svc.fetchReconcile(bankAccountId: _accId!, asOfDate: arYmd.format(_asOf), showAll: _showAll, days: _days, useRef: _useRef);
      if (!mounted) return;
      setState(() {
        _data = d;
        _version++;
        if (!keepSelection || !d.lines.any((l) => l.id == _lineId)) _lineId = null;
        _docKeys.removeWhere((k) => !d.docs.any((x) => x.key == k && !x.isReconciled));
        _runCond = [
          '${_acc?.accountCode ?? ''} ${e ? 'as of' : 'ณ'} ${arDmy.format(_asOf)}',
          _showAll ? (e ? 'all items' : 'ทั้งหมด') : (e ? 'unmatched' : 'ยังไม่จับคู่'),
        ].join('  |  ');
      });
    } catch (ex) {
      _err('$ex');
    }
    if (mounted) setState(() => _generating = false);
  }

  // คู่ที่แนะนำ: บรรทัด → เอกสาร
  Map<int, List<String>> get _suggest => {
        for (final s in _data?.suggestions ?? const <Map<String, dynamic>>[])
          s['statement_line_id'] as int: [for (final x in (s['docs'] as List? ?? const [])) '${(x as Map)['type']}${x['id']}'],
      };
  Set<String> get _suggestedDocs => {for (final v in _suggest.values) ...v};

  CmBankStatementLine? get _line => _data?.lines.where((l) => l.id == _lineId).firstOrNull;
  List<CmReconcileDoc> get _pickedDocs => (_data?.docs ?? const []).where((d) => _docKeys.contains(d.key)).toList();

  void _pickLine(CmBankStatementLine l) {
    setState(() {
      _lineId = _lineId == l.id ? null : l.id;
      _docKeys.clear();
      final sug = _suggest[l.id];
      if (_lineId != null && sug != null && !l.isReconciled) _docKeys.addAll(sug);
    });
  }

  Future<void> _match(List<Map<String, dynamic>> matches, String okMsg) async {
    final e = _isEnglish;
    if (!(MenuScope.of(context)?.canEdit ?? true)) return;
    setState(() => _busy = true);
    try {
      final r = await _svc.match(matches);
      final notCleared = (r['not_cleared'] as num?)?.toInt() ?? 0;
      _ok(notCleared > 0
          ? '$okMsg${e ? ' ($notCleared document(s) stay pending: CM period closed)' : ' ($notCleared เอกสารยังรอเคลียร์: งวด CM ปิดแล้ว)'}'
          : okMsg);
      _docKeys.clear();
      _lineId = null;
      await _generate();
    } catch (ex) {
      _err('$ex');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _matchSelected() async {
    final l = _line;
    if (l == null) return;
    await _match([
      {
        'statement_line_id': l.id,
        'docs': [for (final d in _pickedDocs) {'type': d.type, 'id': d.id}],
      }
    ], _isEnglish ? 'Matched' : 'จับคู่แล้ว');
  }

  Future<void> _matchSuggested() async {
    final e = _isEnglish;
    final s = _data?.suggestions ?? const [];
    if (s.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(e ? 'Match suggestions' : 'จับคู่ตามที่แนะนำ'),
        content: Text(e
            ? 'Match ${s.length} suggested pair(s)? Pending documents will be marked cleared on the statement date.'
            : 'จับคู่ตามที่แนะนำ ${s.length} คู่? เอกสารที่รอเคลียร์จะเปลี่ยนเป็นเคลียร์แล้วตามวันที่ใน Statement'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(e ? 'Match' : 'จับคู่')),
        ],
      ),
    );
    if (ok != true) return;
    await _match([for (final x in s) {'statement_line_id': x['statement_line_id'], 'docs': x['docs']}], e ? 'Matched ${s.length} pair(s)' : 'จับคู่แล้ว ${s.length} คู่');
  }

  Future<void> _unmatch() async {
    final l = _line;
    if (l == null) return;
    final e = _isEnglish;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(e ? 'Unmatch' : 'ยกเลิกจับคู่'),
        content: Text(e
            ? 'Unmatch this line from ${l.matchedDocs.map((m) => m.label).join(', ')}? Documents cleared by the match go back to pending.'
            : 'ยกเลิกการจับคู่บรรทัดนี้กับ ${l.matchedDocs.map((m) => m.label).join(', ')}? เอกสารที่เคลียร์จากการจับคู่จะกลับเป็นรอเคลียร์'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: Colors.orange), onPressed: () => Navigator.pop(c, true), child: Text(e ? 'Unmatch' : 'ยกเลิกจับคู่')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await _svc.unreconcileStatementLine(l.id);
      _ok(e ? 'Unmatched' : 'ยกเลิกจับคู่แล้ว');
      await _generate(keepSelection: true);
    } catch (ex) {
      _err('$ex');
    }
    if (mounted) setState(() => _busy = false);
  }

  // บรรทัดค่าธรรมเนียม/ดอกเบี้ยที่ไม่มีเอกสาร → ธุรกรรม CM ร่าง
  Future<void> _recordFee() async {
    final l = _line;
    if (l == null) return;
    final e = _isEnglish;
    List<ModuleDocument> docs;
    try {
      docs = (await CmTransactionService().fetchDocTypesByUser())
          .where((d) => d.isActive && (d.sysDocType == '90' || (d.sysDocType == '70' && !l.isDeposit)))
          .toList();
    } catch (ex) {
      return _err('$ex');
    }
    if (!mounted) return;
    if (docs.isEmpty) {
      return _err(e
          ? 'You have no document type for bank charges (70) or interest (90)'
          : 'ไม่มีประเภทเอกสารค่าธรรมเนียมธนาคาร (70) หรือดอกเบี้ย (90) ที่มีสิทธิ์ใช้');
    }
    int docId = (docs.where((d) => d.sysDocType == (l.isDeposit ? '90' : '70')).firstOrNull ?? docs.first).id;
    final picked = await showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text(e ? 'Record bank charge / interest' : 'บันทึกค่าธรรมเนียม / ดอกเบี้ย'),
          content: SizedBox(
            width: 440,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${arDmy.format(l.lineDate)}  ${l.description ?? ''}  ${l.reference ?? ''}'),
              Text('${l.isDeposit ? (e ? 'Deposit' : 'ฝาก') : (e ? 'Withdrawal' : 'ถอน')} ${arMoney.format(l.amount)}',
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                value: docId,
                isExpanded: true,
                decoration: InputDecoration(labelText: e ? 'Document type' : 'ประเภทเอกสาร', border: const OutlineInputBorder(), isDense: true),
                items: [
                  for (final d in docs)
                    DropdownMenuItem(value: d.id, child: Text('${d.docCode} ${e && d.docNameEng.isNotEmpty ? d.docNameEng : d.docNameThai}', overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) => set(() => docId = v ?? docId),
              ),
              const SizedBox(height: 10),
              Text(
                  e
                      ? 'A draft CM transaction is created with this amount and date. Review and post it on the CM transaction screen, then match it here.'
                      : 'ระบบสร้างธุรกรรม CM ร่างตามยอดและวันที่ของบรรทัดนี้ ตรวจและผ่านรายการที่หน้าธุรกรรม CM แล้วกลับมาจับคู่ที่หน้านี้',
                  style: const TextStyle(fontSize: 12, color: ImKit.ink2)),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(e ? 'Cancel' : 'ยกเลิก')),
            FilledButton(onPressed: () => Navigator.pop(ctx, docId), child: Text(e ? 'Create draft' : 'สร้างร่าง')),
          ],
        ),
      ),
    );
    if (picked == null) return;
    setState(() => _busy = true);
    try {
      final r = await _svc.recordFee(l.id, docId: picked);
      _ok(e ? 'Draft ${r['doc_no'] ?? ''} created' : 'สร้างร่าง ${r['doc_no'] ?? ''} แล้ว',
          action: SnackBarAction(
              label: e ? 'Open CM transactions' : 'เปิดธุรกรรม CM',
              textColor: Colors.white,
              onPressed: () => ImKit.openMenu(context, 'CmTransactionScreen', 'ธุรกรรม CM', 'CM Transactions', e)));
      await _generate(keepSelection: true);
    } catch (ex) {
      _err('$ex');
    }
    if (mounted) setState(() => _busy = false);
  }

  // ── เคลียร์เอง / ยกเลิกการเคลียร์ / เช็คคืน (เมนูท้ายแถวเอกสาร) ──────────────────
  Widget? _docMenu(bool e, CmReconcileDoc x) {
    final canBounce = x.isReceipt && x.isPending && x.isCheck;
    if (!x.isPending && !x.isCleared) return null;
    return PopupMenuButton<String>(
      tooltip: e ? 'Actions' : 'คำสั่ง',
      padding: EdgeInsets.zero,
      iconSize: 18,
      icon: const Icon(Icons.more_vert, size: 18, color: ImKit.ink2),
      onSelected: (v) => switch (v) {
        'clear' => _clearDoc(x),
        'unclear' => _unclearDoc(x),
        _ => _bounceDoc(x),
      },
      itemBuilder: (_) => [
        if (x.isPending) PopupMenuItem(value: 'clear', child: Text(e ? 'Clear manually' : 'เคลียร์เอง')),
        if (x.isCleared) PopupMenuItem(value: 'unclear', child: Text(e ? 'Unclear' : 'ยกเลิกการเคลียร์')),
        if (canBounce) PopupMenuItem(value: 'bounce', child: Text(e ? 'Cheque bounced' : 'เช็คคืน', style: const TextStyle(color: ImKit.red))),
      ],
    );
  }

  String _docLabel(CmReconcileDoc x, bool e) =>
      '${x.docNo ?? ''}${(x.checkNo ?? '').isNotEmpty ? ' ${e ? 'chq' : 'เช็ค'} ${x.checkNo}' : ''}  ${arMoney.format(x.amount)}';

  // okMsg: ข้อความ หรือฟังก์ชันที่สร้างข้อความหลังทำเสร็จ (เช่น เลขที่รายการบัญชีผ่านเช็ค)
  Future<void> _runDoc(Future<void> Function() fn, Object okMsg) async {
    setState(() => _busy = true);
    try {
      await fn();
      _ok(okMsg is String Function() ? okMsg() : '$okMsg');
      await _generate(keepSelection: true);
    } catch (ex) {
      _err('$ex');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _clearDoc(CmReconcileDoc x) async {
    final e = _isEnglish;
    DateTime date = DateTime.now();
    final noteCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text(e ? 'Clear manually' : 'เคลียร์เอง'),
          content: SizedBox(
            width: 420,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_docLabel(x, e), style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text(
                  e
                      ? 'Use when the money has passed through the bank but no statement is imported. If the source document posted to a holding account (e.g. post-dated cheques), the amount moves to the bank GL account on the clearing date.'
                      : 'ใช้เมื่อเงินผ่านธนาคารแล้วแต่ไม่ได้นำเข้า Statement ถ้าเอกสารต้นทางลงบัญชีพักไว้ (เช่น เช็คลงวันที่ล่วงหน้า) ระบบลงบัญชีย้ายเข้าบัญชี GL ธนาคาร ณ วันที่เคลียร์',
                  style: const TextStyle(fontSize: 12, color: ImKit.ink2)),
              const SizedBox(height: 12),
              ArDateField(e ? 'Clearing date' : 'วันที่เคลียร์', date, (d) => set(() => date = d ?? date)),
              const SizedBox(height: 10),
              TextField(
                controller: noteCtrl,
                decoration: InputDecoration(labelText: e ? 'Note' : 'หมายเหตุ', border: const OutlineInputBorder(), isDense: true),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(e ? 'Clear' : 'เคลียร์')),
          ],
        ),
      ),
    );
    final note = noteCtrl.text.trim();
    noteCtrl.dispose();
    if (ok != true) return;
    String? glNo;
    await _runDoc(() async => glNo = await _svc.clearDoc(x.type, x.id, clearingDate: arYmd.format(date), note: note.isEmpty ? null : note),
        () => glNo == null ? (e ? 'Cleared' : 'เคลียร์แล้ว') : (e ? 'Cleared, posted $glNo' : 'เคลียร์แล้ว ลงบัญชี $glNo'));
  }

  Future<void> _unclearDoc(CmReconcileDoc x) async {
    final e = _isEnglish;
    final reason = await showDocReasonDialog(context,
        isEnglish: e,
        title: e ? 'Unclear' : 'ยกเลิกการเคลียร์',
        message: e
            ? '${_docLabel(x, e)}\nThe item goes back to pending. A clearing entry, if any, is reversed today.'
            : '${_docLabel(x, e)}\nรายการจะกลับเป็นรอเคลียร์ ถ้ามีรายการบัญชีผ่านเช็คจะลงรายการกลับวันนี้',
        confirmLabel: e ? 'Unclear' : 'ยกเลิกการเคลียร์',
        confirmColor: Colors.orange.shade800);
    if (reason == null) return;
    await _runDoc(() => _svc.unclearDoc(x.type, x.id, reason), e ? 'Set back to pending' : 'กลับเป็นรอเคลียร์แล้ว');
  }

  Future<void> _bounceDoc(CmReconcileDoc x) async {
    final e = _isEnglish;
    final reason = await showDocReasonDialog(context,
        isEnglish: e,
        title: e ? 'Cheque bounced' : 'เช็คคืน',
        message: e
            ? '${_docLabel(x, e)}\nThe source AR receipt is voided today and the invoices become outstanding again. Other bank items of the same receipt are voided with it; issue a new receipt for any part actually received.'
            : '${_docLabel(x, e)}\nระบบยกเลิกใบเสร็จ AR ต้นทาง (ลงวันที่วันนี้) ใบแจ้งหนี้กลับมามียอดค้าง รายการรับอื่นของใบเสร็จเดียวกันถูกยกเลิกด้วย ส่วนที่ได้รับจริงให้ออกใบเสร็จใหม่',
        confirmLabel: e ? 'Cheque bounced' : 'บันทึกเช็คคืน');
    if (reason == null) return;
    await _runDoc(() => _svc.bounceReceipt(x.id, reason), e ? 'Cheque bounce recorded' : 'บันทึกเช็คคืนแล้ว');
  }

  // ── UI ──────────────────────────────────────────────────────────────────────
  List<Widget> _filters(bool e) => [
        ReportFilterCard(no: 1, title: e ? 'Account and date' : 'บัญชีและงวด', color: ImKit.gDoc, children: [
          ReportLabel(e ? 'Bank account' : 'บัญชีธนาคาร'),
          DropdownButtonFormField<int>(
            value: _accId,
            isExpanded: true,
            isDense: true,
            decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true, filled: true, fillColor: Colors.white),
            items: [for (final a in _accounts) DropdownMenuItem(value: a.id, child: Text('${a.accountCode} ${a.name(e)}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)))],
            onChanged: (v) => setState(() => _accId = v),
          ),
          ReportLabel(e ? 'Reconcile as of' : 'กระทบยอด ณ วันที่'),
          ArDateField('', _asOf, (d) => setState(() => _asOf = d ?? _asOf)),
          Text(e ? 'Unmatched items of earlier periods are always shown' : 'รายการที่ยังไม่จับคู่จากงวดก่อนแสดงด้วยเสมอ',
              style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
        ]),
        ReportFilterCard(no: 2, title: e ? 'Auto-match' : 'จับคู่อัตโนมัติ', color: ImKit.gFin, children: [
          ReportLabel(e ? 'Date difference up to' : 'วันที่ต่างกันได้ไม่เกิน'),
          ReportSeg<int>(options: [(0, e ? 'same day' : 'วันเดียวกัน'), (3, e ? '3 days' : '3 วัน'), (7, e ? '7 days' : '7 วัน'), (15, e ? '15 days' : '15 วัน')], value: _days, onChanged: (v) => setState(() => _days = v)),
          Text(e ? 'Amount and direction must be equal' : 'ยอดเงินและทิศทางต้องเท่ากัน', style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
          ReportCheck(e ? 'Use cheque / document no. found in the description' : 'ใช้เลขเช็ค/เลขที่เอกสารในคำอธิบายช่วยจับ', _useRef, (v) => setState(() => _useRef = v)),
        ]),
        ReportFilterCard(no: 3, title: e ? 'Show' : 'แสดง', color: ImKit.gParty, children: [
          ReportSeg<bool>(options: [(false, e ? 'Unmatched' : 'ยังไม่จับคู่'), (true, e ? 'All (this month)' : 'ทั้งหมด (เดือนนี้)')], value: _showAll, onChanged: (v) => setState(() => _showAll = v)),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Bank Reconciliation' : 'กระทบยอดเงินฝากธนาคาร'));
    final d = _data;
    final canEdit = menu?.canEdit ?? true;
    return Scaffold(
      appBar: AppBar(title: const MenuTitle(), backgroundColor: ScreenTheme.of(context).bar, foregroundColor: Colors.white),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ReportShell(
              title: title,
              condition: d == null ? '' : _runCond,
              generating: _generating,
              onGenerate: _generate,
              filters: _filters(e),
              actions: [
                if (d != null && canEdit)
                  ReportBarButton(e ? 'Match suggestions (${d.suggestions.length})' : 'จับคู่ตามที่แนะนำ (${d.suggestions.length})', Icons.auto_fix_high,
                      d.suggestions.isEmpty || _busy ? null : _matchSuggested),
                if (d != null) ReportBarButton(e ? 'Reconciliation statement' : 'งบกระทบยอด', Icons.print, () => setState(() => _tab = 1)),
              ],
              body: _accounts.isEmpty
                  ? Center(child: Text(e ? 'No active bank account' : 'ยังไม่มีบัญชีธนาคารที่ใช้งาน', style: const TextStyle(color: ImKit.ink2)))
                  : d == null
                      ? Center(child: Text(e ? 'Choose the account and date, then press Generate' : 'เลือกบัญชีและวันที่ แล้วกด "ประมวลผล"', style: const TextStyle(color: ImKit.ink2)))
                      : _result(e, d, canEdit),
            ),
    );
  }

  Widget _result(bool e, CmReconcileData d, bool canEdit) {
    final unLines = d.lines.where((l) => !l.isReconciled).length;
    final unDocs = d.docs.where((x) => !x.isReconciled).length;
    final cur = d.currencyCode;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
        child: ReportKpiRow([
          ImKpi(e ? 'Per statement' : 'ยอดตาม Statement', d.statementBalance == null ? '-' : arMoney.format(d.statementBalance),
              d.statementBalance == null ? (e ? 'no confirmed statement' : 'ยังไม่มี Statement ที่ยืนยัน') : '${e ? 'as of' : 'ณ'} ${arDmy.format(_asOf)} $cur',
              warn: d.statementBalance == null),
          ImKpi(e ? 'Per books (CM)' : 'ยอดตามบัญชี (CM)', arMoney.format(d.bookBalance), '${e ? 'as of' : 'ณ'} ${arDmy.format(_asOf)} $cur'),
          ImKpi(e ? 'Unmatched' : 'ยังไม่จับคู่', '$unLines / $unDocs', e ? 'statement lines / documents' : 'Statement / เอกสาร'),
          ImKpi(e ? 'Suggested matches' : 'แนะนำให้จับคู่', '${d.suggestions.length}', e ? 'same amount, close dates' : 'ยอดเท่ากันและวันที่ใกล้กัน'),
          ImKpi(e ? 'Unexplained difference' : 'ผลต่างที่อธิบายไม่ได้', d.difference == null ? '-' : arMoney.format(d.difference),
              e ? 'see reconciliation statement' : 'ดูงบกระทบยอด',
              warn: (d.difference ?? 0).abs() >= 0.005, onTap: () => setState(() => _tab = 1)),
        ]),
      ),
      if (d.openingDate != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
          child: Text(
              e
                  ? 'Items dated on or before the opening balance date (${arDmy.format(d.openingDate!)}) are not included'
                  : 'ไม่รวมรายการที่ลงวันที่ก่อนหรือตรงวันยอดยกมา (${arDmy.format(d.openingDate!)})',
              style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
        child: ReportTabs(labels: [e ? 'Match items' : 'จับคู่รายการ', e ? 'Reconciliation statement' : 'งบกระทบยอด'], index: _tab, onChanged: (i) => setState(() => _tab = i)),
      ),
      Expanded(child: _tab == 0 ? _matchTab(e, d, canEdit) : _reconTab(e, d)),
    ]);
  }

  // ── แท็บจับคู่ ───────────────────────────────────────────────────────────────
  Widget _box(String title, String sub, Widget child) => Container(
        decoration: BoxDecoration(color: Colors.white, border: Border.all(color: ImKit.line), borderRadius: BorderRadius.circular(10)),
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 9, 12, 7),
            child: Row(children: [
              Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5))),
              Text(sub, style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
            ]),
          ),
          const Divider(height: 1, color: ImKit.line),
          Expanded(child: child),
        ]),
      );

  Widget _row(List<(String, int, bool)> cells, {bool head = false, Color? bg, VoidCallback? onTap, Widget? lead, Widget? trail, bool trailSlot = false, Color? color}) => InkWell(
        onTap: onTap,
        child: Container(
          color: bg ?? (head ? const Color(0xFFF6F8FA) : null),
          padding: EdgeInsets.symmetric(horizontal: 8, vertical: head ? 6 : 5),
          decoration: null,
          child: Row(children: [
            SizedBox(width: 28, child: lead),
            for (final (t, f, right) in cells)
              Expanded(
                flex: f,
                child: Text(t,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: right ? TextAlign.right : TextAlign.left,
                    style: TextStyle(fontSize: 12.5, fontWeight: head ? FontWeight.w600 : null, color: head ? ImKit.ink2 : color)),
              ),
            if (trailSlot) SizedBox(width: 30, child: trail),
          ]),
        ),
      );

  String _m(double v) => v == 0 ? '' : arMoney.format(v);

  Widget _matchTab(bool e, CmReconcileData d, bool canEdit) {
    final sel = _line;
    final sug = _suggest;
    final sugDocs = _suggestedDocs;
    final docs = d.docs.where((x) => sel == null || x.isReceipt == sel.isDeposit).toList();
    final picked = _pickedDocs;
    final sum = picked.fold<double>(0, (t, x) => t + x.amount);
    final equal = sel != null && picked.isNotEmpty && (sum - sel.amount).abs() < 0.005;
    const pick = Color(0xFFFFFCF2), sugBg = Color(0xFFF2FAF5);

    final lines = _box(
      e ? 'Statement' : 'Statement',
      e ? '${d.lines.where((l) => !l.isReconciled).length} unmatched' : 'ยังไม่จับคู่ ${d.lines.where((l) => !l.isReconciled).length} รายการ',
      Column(children: [
        _row([(e ? 'Date' : 'วันที่', 9, false), (e ? 'Description' : 'คำอธิบาย', 18, false), (e ? 'Withdrawal' : 'ถอน', 10, true), (e ? 'Deposit' : 'ฝาก', 10, true)], head: true),
        Expanded(
          child: d.lines.isEmpty
              ? Center(child: Text(e ? 'No statement lines' : 'ไม่มีรายการใน Statement', style: const TextStyle(color: ImKit.ink3)))
              : ListView(children: [
                  for (final l in d.lines)
                    Tooltip(
                      message: l.isReconciled
                          ? '${e ? 'Matched with' : 'จับคู่กับ'} ${l.matchedDocs.map((m) => m.label).join(', ')}'
                          : [l.reference ?? '', if (l.hasLiveFee) '${e ? 'Draft' : 'ร่าง'} ${l.feeDocNo}'].where((s) => s.isNotEmpty).join(' · '),
                      child: _row(
                        [
                          (arDmy.format(l.lineDate), 9, false),
                          ('${l.description ?? ''}${l.isReconciled ? '  [${l.matchedDocs.map((m) => m.docNo ?? '').join(', ')}]' : ''}', 18, false),
                          (_m(l.withdrawalAmount), 10, true),
                          (_m(l.depositAmount), 10, true),
                        ],
                        bg: l.id == _lineId ? pick : (sug.containsKey(l.id) ? sugBg : null),
                        color: l.isReconciled ? ImKit.ink3 : null,
                        lead: Icon(
                            l.isReconciled
                                ? Icons.link
                                : (l.id == _lineId ? Icons.radio_button_checked : Icons.radio_button_unchecked),
                            size: 16,
                            color: l.isReconciled ? ImKit.ok : (sug.containsKey(l.id) ? ImKit.ok : ImKit.ink3)),
                        onTap: () => _pickLine(l),
                      ),
                    ),
                ]),
        ),
      ]),
    );

    final mid = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (sel != null && !sel.isReconciled) ...[
        Text(arMoney.format(sum), textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.bold, color: equal ? ImKit.ok : ImKit.ink2)),
        Text(equal ? '=' : '≠', textAlign: TextAlign.center, style: TextStyle(color: equal ? ImKit.ok : ImKit.red)),
        Text(arMoney.format(sel.amount), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
      ],
      FilledButton.icon(
        onPressed: canEdit && equal && !_busy && !sel.isReconciled ? _matchSelected : null,
        icon: const Icon(Icons.compare_arrows, size: 16),
        label: Text(e ? 'Match' : 'จับคู่'),
      ),
      const SizedBox(height: 6),
      OutlinedButton(
        onPressed: canEdit && sel != null && !sel.isReconciled && picked.isEmpty && !sel.hasLiveFee && !_busy ? _recordFee : null,
        child: Text(e ? 'Record fee' : 'บันทึกค่าธรรมเนียม', textAlign: TextAlign.center),
      ),
      if (sel != null && sel.hasLiveFee)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text('${e ? 'Draft' : 'ร่าง'} ${sel.feeDocNo ?? ''}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 11.5, color: ImKit.amber)),
        ),
      if (sel != null && sel.isReconciled) ...[
        const SizedBox(height: 6),
        OutlinedButton(
          style: OutlinedButton.styleFrom(foregroundColor: Colors.orange.shade800),
          onPressed: canEdit && !_busy ? _unmatch : null,
          child: Text(e ? 'Unmatch' : 'ยกเลิกจับคู่'),
        ),
      ],
      const SizedBox(height: 8),
      Text(
          sel == null
              ? (e ? 'Select a statement line, then tick documents' : 'เลือกบรรทัด Statement แล้วติ๊กเอกสาร')
              : (e ? 'Tick one or more documents' : 'ติ๊กเอกสารได้หลายรายการ'),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
    ]);

    final docBox = _box(
      e ? 'Documents in the system' : 'เอกสารในระบบ',
      sel == null ? (e ? 'select several' : 'เลือกได้หลายรายการ') : (sel.isDeposit ? (e ? 'money in only' : 'เฉพาะเงินเข้า') : (e ? 'money out only' : 'เฉพาะเงินออก')),
      Column(children: [
        _row([(e ? 'Date' : 'วันที่', 9, false), (e ? 'Doc no.' : 'เลขที่', 14, false), (e ? 'Name' : 'ชื่อ', 12, false), (e ? 'In' : 'รับ', 10, true), (e ? 'Out' : 'จ่าย', 10, true)],
            head: true, trailSlot: true),
        Expanded(
          child: docs.isEmpty
              ? Center(child: Text(e ? 'No documents' : 'ไม่มีเอกสาร', style: const TextStyle(color: ImKit.ink3)))
              : ListView(children: [
                  for (final x in docs)
                    _row(
                      [
                        (arDmy.format(x.date), 9, false),
                        ('${x.docNo ?? ''}${(x.checkNo ?? '').isNotEmpty ? ' ${e ? 'chq' : 'เช็ค'} ${x.checkNo}' : ''}${!x.isReconciled && x.isCleared ? ' · ${e ? 'cleared' : 'เคลียร์'} ${x.clearingDate == null ? '' : arDmy.format(x.clearingDate!)}' : ''}', 14, false),
                        (x.partyName ?? '', 12, false),
                        (x.isReceipt ? _m(x.amount) : '', 10, true),
                        (x.isReceipt ? '' : _m(x.amount), 10, true),
                      ],
                      bg: _docKeys.contains(x.key) ? pick : (sugDocs.contains(x.key) ? sugBg : null),
                      color: x.isReconciled ? ImKit.ink3 : (x.isCleared ? ImKit.ok : null),
                      trailSlot: true,
                      trail: canEdit && !x.isReconciled && !_busy ? _docMenu(e, x) : null,
                      lead: x.isReconciled
                          ? const Icon(Icons.link, size: 16, color: ImKit.ok)
                          : Icon(_docKeys.contains(x.key) ? Icons.check_box : Icons.check_box_outline_blank, size: 16, color: ImKit.ink2),
                      onTap: x.isReconciled || sel == null || sel.isReconciled
                          ? null
                          : () => setState(() => _docKeys.contains(x.key) ? _docKeys.remove(x.key) : _docKeys.add(x.key)),
                    ),
                ]),
        ),
      ]),
    );

    return Padding(
      padding: const EdgeInsets.all(14),
      child: LayoutBuilder(builder: (c, cons) {
        if (cons.maxWidth < 900) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(child: lines),
            Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: mid),
            Expanded(child: docBox),
          ]);
        }
        return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: lines),
          SizedBox(width: 150, child: Padding(padding: const EdgeInsets.fromLTRB(10, 40, 10, 0), child: mid)),
          Expanded(child: docBox),
        ]);
      }),
    );
  }

  // ── แท็บงบกระทบยอด ──────────────────────────────────────────────────────────
  Widget _reconTab(bool e, CmReconcileData d) {
    final dit = d.docs.where((x) => !x.isReconciled && x.isReceipt).toList();
    final outs = d.docs.where((x) => !x.isReconciled && !x.isReceipt).toList();
    final unDep = d.lines.where((l) => !l.isReconciled && l.isDeposit).toList();
    final unWd = d.lines.where((l) => !l.isReconciled && !l.isDeposit).toList();
    final asOf = arDmy.format(_asOf);
    final rows = <ArRow>[
      ArRow(ArRowKind.total, [e ? 'Balance per bank statement as of $asOf' : 'ยอดคงเหลือตาม Statement ณ $asOf', null, null, null, d.statementBalance ?? 0]),
      ArRow(ArRowKind.group, [e ? 'Add: deposits in transit (recorded, not yet in bank)' : 'บวก เงินฝากระหว่างทาง (บันทึกแล้ว ธนาคารยังไม่ขึ้น)', null, null, null, d.depositsInTransit]),
      for (final x in dit) ArRow(ArRowKind.detail, [x.partyName ?? '', arDmy.format(x.date), x.docNo ?? '', x.amount, null], indent: 1),
      ArRow(ArRowKind.group, [e ? 'Less: outstanding payments / cheques' : 'หัก เช็คจ่าย/รายการจ่ายที่ยังไม่ขึ้นเงิน', null, null, null, -d.outstandingPayments]),
      for (final x in outs)
        ArRow(ArRowKind.detail, ['${x.partyName ?? ''}${(x.checkNo ?? '').isNotEmpty ? ' (${e ? 'chq' : 'เช็ค'} ${x.checkNo})' : ''}', arDmy.format(x.date), x.docNo ?? '', -x.amount, null],
            indent: 1),
      ArRow(ArRowKind.group, [e ? 'Less: bank deposits not recorded' : 'หัก รายการฝากในธนาคารที่ยังไม่บันทึก', null, null, null, -d.unrecordedDeposits]),
      for (final l in unDep) ArRow(ArRowKind.detail, [l.description ?? '', arDmy.format(l.lineDate), l.reference ?? '', -l.depositAmount, null], indent: 1),
      ArRow(ArRowKind.group, [e ? 'Add: bank withdrawals not recorded (fees, charges)' : 'บวก รายการถอนในธนาคารที่ยังไม่บันทึก (ค่าธรรมเนียม ฯลฯ)', null, null, null, d.unrecordedWithdrawals]),
      for (final l in unWd) ArRow(ArRowKind.detail, [l.description ?? '', arDmy.format(l.lineDate), l.reference ?? '', l.withdrawalAmount, null], indent: 1),
      ArRow(ArRowKind.total, [e ? 'Adjusted balance (explained)' : 'ยอดคงเหลือตามบัญชีที่อธิบายได้', null, null, null, d.explainedBook ?? 0]),
      ArRow(ArRowKind.detail, [e ? 'Balance per books (CM)' : 'ยอดคงเหลือตามบัญชี (CM)', null, null, null, d.bookBalance]),
      ArRow(ArRowKind.total, [e ? 'Unexplained difference' : 'ผลต่างที่อธิบายไม่ได้', null, null, null, d.difference ?? 0],
          color: (d.difference ?? 0).abs() >= 0.005 ? ImKit.red : null),
    ];
    final menu = MenuScope.of(context);
    return ArReportResult(
      key: const ValueKey('cmrecon'),
      kpis: const [],
      cols: [
        ArCol(e ? 'Item' : 'รายการ', 14),
        ArCol(e ? 'Date' : 'วันที่', 3.2),
        ArCol(e ? 'Doc / ref.' : 'เลขที่/อ้างอิง', 4.5),
        ArCol(e ? 'Amount' : 'จำนวนเงิน', 4, fmt: ArFmt.money),
        ArCol(d.currencyCode, 4.4, fmt: ArFmt.money, blankZero: false),
      ],
      rows: rows,
      title: e ? 'Bank Reconciliation Statement' : 'งบกระทบยอดเงินฝากธนาคาร',
      fileTh: 'งบกระทบยอดเงินฝากธนาคาร',
      fileEn: 'BankReconciliation',
      condition: '${d.accountCode} ${e && (d.accountNameEn ?? '').isNotEmpty ? d.accountNameEn : d.accountNameTh}  |  ${e ? 'as of' : 'ณ'} $asOf',
      summary: e
          ? 'Statement ${arMoney.format(d.statementBalance ?? 0)} · books ${arMoney.format(d.bookBalance)} · unexplained ${arMoney.format(d.difference ?? 0)}'
          : 'Statement ${arMoney.format(d.statementBalance ?? 0)} · บัญชี ${arMoney.format(d.bookBalance)} · ผลต่างที่อธิบายไม่ได้ ${arMoney.format(d.difference ?? 0)}',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      landscape: false,
      groupsCollapsible: true,
      canPrint: menu?.canPrint ?? true,
      canExport: menu?.canExport ?? true,
    );
  }
}

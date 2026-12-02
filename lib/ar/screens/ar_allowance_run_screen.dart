// lib/ar/screens/ar_allowance_run_screen.dart — สร้างรายการค่าเผื่อหนี้สงสัยจะสูญ แบบ IM design B (user 2026-12-02, project_ar_redesign_parts ส่วนที่ 2)
//   ซ้าย: รายการ (ค้นหา กรองสถานะ แสดงที่ลบแล้ว) · ขวา: ปุ่มตามสถานะที่แถบหัว + ตัวเลขสรุป (ที่ควรเป็น / ยอดเดิม / ต้องปรับ)
//   อัตรา % ตามช่วงอายุหนี้จากหน้าตั้งค่า (อ่านอย่างเดียว) พร้อมยอดค้างและค่าเผื่อต่อช่วง · แท็บ เอกสาร (จัดกลุ่มลูกค้า) / รายการบัญชี / ประวัติ
//   รายการบัญชี: เดบิตค่าใช้จ่าย / เครดิตค่าเผื่อ (ปรับลดกลับด้าน) — ตอนผ่านรายการระบบแยกตามสาขา; ตรรกะคำนวณ/ลงบัญชีเดิม
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_document_reverse_log.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../../sa/widgets/sa_document_reverse_widgets.dart';
import '../models/ar_year_end.dart';
import '../services/ar_year_end_service.dart';
import '../widgets/ar_report_kit.dart';

class ArAllowanceRunScreen extends StatefulWidget {
  const ArAllowanceRunScreen({super.key});

  @override
  State<ArAllowanceRunScreen> createState() => _ArAllowanceRunScreenState();
}

class _ArAllowanceRunScreenState extends State<ArAllowanceRunScreen> with ImMasterKit {
  final _svc = ArYearEndService();
  bool _isEnglish = false;
  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => false;

  final _search = TextEditingController();
  String _filter = 'all';
  bool _showDeleted = false;
  List<ArAllowanceRunHeader> _rows = [];
  List<ArAllowanceRule> _rules = [];
  ArYearEndSetup? _setup;
  bool _loading = true, _busy = false;

  ArAllowanceRunHeader? _sel;
  List<Map<String, dynamic>> _details = [];
  DocActions _actions = const DocActions();

  bool _creating = false;
  DateTime _date = DateTime(DateTime.now().year, 12, 31);
  final _note = TextEditingController();
  Map<String, dynamic>? _preview;

  int _tab = 0;
  final Set<String> _collapsed = {};

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _search.dispose();
    _note.dispose();
    super.dispose();
  }

  void _err(Object e) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e'.replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
  }

  Future<void> _init() async {
    try {
      _setup = await _svc.fetchSetup();
      _rules = (await _svc.fetchAllowanceRules()).where((r) => r.isActive).toList()..sort((a, b) => a.ageFromDays.compareTo(b.ageFromDays));
    } catch (_) {}
    await _loadAll();
  }

  Future<void> _loadAll() async {
    setState(() => _loading = true);
    try {
      _rows = await _svc.fetchAllowanceRuns(showDeleted: _showDeleted);
    } catch (e) {
      _err(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _select(ArAllowanceRunHeader r) async {
    setState(() {
      _sel = r;
      _creating = false;
      _busy = true;
      _tab = 0;
      _collapsed.clear();
    });
    kScrollTop();
    try {
      final d = await _svc.fetchAllowanceRunDetail(r.id);
      if (!mounted) return;
      setState(() {
        _sel = ArAllowanceRunHeader.fromJson(d['header'] as Map<String, dynamic>);
        _details = [for (final x in (d['details'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        _actions = DocActions.fromJson(d);
      });
    } catch (e) {
      _err(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _runPreview() async {
    setState(() => _busy = true);
    try {
      final d = await _svc.previewAllowanceRun(arYmd.format(_date));
      if (mounted) setState(() => _preview = d);
    } catch (e) {
      _err(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    final e = _isEnglish;
    setState(() => _busy = true);
    try {
      final id = await _svc.createAllowanceRun(runDate: arYmd.format(_date), periodYear: _date.year, note: _note.text.trim().isEmpty ? null : _note.text.trim());
      await _loadAll();
      final r = _rows.where((x) => x.id == id).firstOrNull;
      if (r != null) await _select(r);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'Draft saved' : 'บันทึกร่างแล้ว'), backgroundColor: ImKit.ok));
    } catch (ex) {
      _err(ex);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _act(int id, Future<void> Function() f) async {
    setState(() => _busy = true);
    try {
      await f();
      await _loadAll();
      final r = _rows.where((x) => x.id == id).firstOrNull;
      if (r != null) {
        await _select(r);
      } else if (mounted) {
        setState(() => _sel = null);
      }
    } catch (ex) {
      _err(ex);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _reason(String title, String msg, String label, {Color color = Colors.red}) =>
      showDocReasonDialog(context, isEnglish: _isEnglish, title: title, message: msg, confirmLabel: label, confirmColor: color);

  String _status(String s, bool e) => e ? s : (const {'Draft': 'ร่าง', 'Posted': 'ผ่านรายการ', 'Void': 'ยกเลิก', 'Deleted': 'ลบแล้ว'}[s] ?? s);
  Widget _statusChip(String s, bool e) => switch (s) {
        'Posted' => ImKit.chip(_status(s, e), ImKit.okSoft, ImKit.ok),
        'Draft' => ImKit.chip(_status(s, e), ImKit.goldSoft, ImKit.amber),
        _ => ImKit.chip(_status(s, e), ImKit.redSoft, ImKit.red),
      };
  String _money(double v) => v < 0 ? '(${arMoney.format(-v)})' : arMoney.format(v);
  String _ruleLabel(ArAllowanceRule r, bool e) =>
      r.ageToDays == null ? '${e ? 'over' : 'เกิน'} ${r.ageFromDays} ${e ? 'days' : 'วัน'}' : '${r.ageFromDays}-${r.ageToDays} ${e ? 'days' : 'วัน'}';

  Widget _list(bool e) {
    final q = _search.text.trim().toLowerCase();
    final l = _rows.where((r) {
      if (_filter != 'all' && r.status != _filter) return false;
      return q.isEmpty || '${r.glDocNo ?? ''} ${r.note ?? ''} ${arDmy.format(r.runDate)}'.toLowerCase().contains(q);
    }).toList();
    int n(String s) => _rows.where((r) => r.status == s).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ImMasterListHeader(
        searchCtrl: _search,
        hint: e ? 'Search GL no. / note' : 'ค้นหาเลขที่ / หมายเหตุ',
        onSearch: (_) => setState(() {}),
        filters: [
          ImMasterFilterChip(label: '${e ? 'All' : 'ทั้งหมด'} ${_rows.length}', on: _filter == 'all', onTap: () => setState(() => _filter = 'all')),
          for (final s in const ['Draft', 'Posted', 'Void']) ImMasterFilterChip(label: '${_status(s, e)} ${n(s)}', on: _filter == s, onTap: () => setState(() => _filter = s)),
          ImMasterFilterChip(
              label: e ? 'Deleted' : 'ที่ลบแล้ว',
              on: _showDeleted,
              fg: ImKit.red,
              onTap: () {
                setState(() {
                  _showDeleted = !_showDeleted;
                  _sel = null;
                });
                _loadAll();
              }),
        ],
        countText: e ? '${l.length} entries' : '${l.length} รายการ',
      ),
      Expanded(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(children: [
                if (_creating) ImMasterListCard(code: e ? 'New (not saved)' : 'สร้างใหม่ (ยังไม่บันทึก)', name: arDmy.format(_date), selected: true, onTap: () {}),
                for (final r in l)
                  ImMasterListCard(
                    code: r.glDocNo ?? '#${r.id}',
                    chips: [_statusChip(r.status, e)],
                    name: arDmy.format(r.runDate),
                    meta: TextSpan(text: '${e ? 'allowance' : 'ค่าเผื่อ'} ${arMoney.format(r.totalAllowance)} · ${e ? 'adjust' : 'ปรับ'} ${_money(r.adjustmentAmount)}'),
                    selected: _sel?.id == r.id && !_creating,
                    active: r.status != 'Void' && r.status != 'Deleted',
                    onTap: () => _select(r),
                  ),
              ]),
      ),
    ]);
  }

  int? _ruleIdx(int age) {
    for (var i = 0; i < _rules.length; i++) {
      final r = _rules[i];
      if (age >= r.ageFromDays && (r.ageToDays == null || age <= r.ageToDays!)) return i;
    }
    return null;
  }

  Widget _rulesCard(List<Map<String, dynamic>> docs, bool e) {
    final bal = List<double>.filled(_rules.length, 0), alw = List<double>.filled(_rules.length, 0);
    for (final d in docs) {
      final i = _ruleIdx((d['age_days'] as num?)?.toInt() ?? 0);
      if (i == null) continue;
      bal[i] += arNum(d['balance_amount_lc']);
      alw[i] += arNum(d['allowance_amount']);
    }
    return kCard(
      title: e ? 'Allowance rate by age' : 'อัตราค่าเผื่อตามอายุหนี้',
      count: e ? 'Read-only — from AR year-end settings' : 'อ่านอย่างเดียว — จากหน้าตั้งค่าปิดบัญชีลูกหนี้สิ้นปี',
      trailing: kGhost(e ? 'Settings' : 'ตั้งค่า', Icons.settings_outlined,
          () => ImKit.openMenu(context, 'ArYearEndSetupScreen', 'ตั้งค่าการปิดบัญชีลูกหนี้สิ้นปี', 'AR Year End Configuration', e)),
      padding: EdgeInsets.zero,
      child: kTable([
        KCol(e ? 'Age' : 'อายุหนี้', 4),
        KCol('%', 2, num: true),
        KCol(e ? 'Outstanding' : 'ยอดค้าง', 3, num: true),
        KCol(e ? 'Allowance' : 'ค่าเผื่อ', 3, num: true),
      ], [
        for (var i = 0; i < _rules.length; i++)
          [kCell(_ruleLabel(_rules[i], e), bold: true), kCell('${_rules[i].rate.toStringAsFixed(_rules[i].rate % 1 == 0 ? 0 : 2)}%', mono: true), kCell(docs.isEmpty ? '' : arMoney.format(bal[i]), mono: true), kCell(docs.isEmpty ? '' : arMoney.format(alw[i]), mono: true)],
      ], minWidth: 520, empty: e ? 'No allowance rates set up' : 'ยังไม่ได้ตั้งอัตราค่าเผื่อ'),
    );
  }

  Widget _docTable(List<Map<String, dynamic>> docs, bool e) {
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final d in docs) {
      groups.putIfAbsent('${d['customer_code'] ?? ''}', () => []).add(d);
    }
    final rows = <List<Widget>>[];
    final taps = <VoidCallback?>[];
    final colors = <Color?>[];
    for (final g in groups.entries) {
      final f = g.value.first;
      final col = _collapsed.contains(g.key);
      final name = e && '${f['customer_name_en'] ?? ''}'.trim().isNotEmpty ? '${f['customer_name_en']}' : '${f['customer_name_th'] ?? ''}';
      double s(String k) => g.value.fold(0.0, (a, d) => a + arNum(d[k]));
      rows.add([
        Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(col ? Icons.chevron_right : Icons.expand_more, size: 16, color: ImKit.ink3),
          Flexible(child: kCell('${g.key}  $name  (${g.value.length})', bold: true)),
        ]),
        kCell(''),
        kCell(''),
        kCell(arMoney.format(s('balance_amount_lc')), mono: true, bold: true),
        kCell(''),
        kCell(arMoney.format(s('allowance_amount')), mono: true, bold: true),
      ]);
      taps.add(() => setState(() => col ? _collapsed.remove(g.key) : _collapsed.add(g.key)));
      colors.add(const Color(0xFFF3F5F6));
      if (col) continue;
      for (final d in g.value) {
        rows.add([
          Padding(padding: const EdgeInsets.only(left: 20), child: kCell('${d['doc_no'] ?? ''}${'${d['ref_doc_no'] ?? ''}'.isEmpty ? '' : '  (${d['ref_doc_no']})'}')),
          kCell(arDate(d['due_date'])),
          kCell('${d['age_days'] ?? ''}', mono: true),
          kCell(arMoney.format(arNum(d['balance_amount_lc'])), mono: true),
          kCell('${arNum(d['rate']).toStringAsFixed(arNum(d['rate']) % 1 == 0 ? 0 : 2)}%', mono: true),
          kCell(arMoney.format(arNum(d['allowance_amount'])), mono: true),
        ]);
        taps.add(null);
        colors.add(null);
      }
    }
    return kTable([
      KCol(e ? 'Customer / invoice' : 'ลูกค้า / ใบแจ้งหนี้', 7),
      KCol(e ? 'Due' : 'ครบกำหนด', 3),
      KCol(e ? 'Age (days)' : 'อายุ (วัน)', 2, num: true),
      KCol(e ? 'Outstanding' : 'ยอดค้าง', 3, num: true),
      KCol('%', 2, num: true),
      KCol(e ? 'Allowance' : 'ค่าเผื่อ', 3, num: true),
    ], rows, onTap: taps, rowColors: colors, minWidth: 820, empty: e ? 'No overdue documents need an allowance' : 'ไม่มีเอกสารที่ต้องตั้งค่าเผื่อ');
  }

  /// รายการบัญชีของยอดปรับ (เพิ่ม: Dr ค่าใช้จ่าย / Cr ค่าเผื่อ, ลด: กลับด้าน) — ตอนผ่านรายการระบบแยกตามสาขา
  Widget _journal(double adj, bool e) {
    final s = _setup;
    String acc(String? c, String? n) => c == null ? (e ? '(not set)' : '(ยังไม่ได้ตั้ง)') : '$c  ${n ?? ''}';
    final exp = acc(s?.allowExpCode, s?.allowExpName), con = acc(s?.allowContraCode, s?.allowContraName);
    final up = adj >= 0;
    return kCard(
      title: e ? 'Journal' : 'รายการบัญชี',
      count: e ? 'Split by branch when posted' : 'ตอนผ่านรายการระบบแยกตามสาขา',
      padding: EdgeInsets.zero,
      child: kTable([
        KCol(e ? 'Account' : 'บัญชี', 6),
        KCol(e ? 'Debit' : 'เดบิต', 3, num: true),
        KCol(e ? 'Credit' : 'เครดิต', 3, num: true),
      ], adj.abs() < 0.005
          ? []
          : [
              [kCell(up ? exp : con, bold: true), kCell(arMoney.format(adj.abs()), mono: true), kCell('')],
              [kCell(up ? con : exp, bold: true), kCell(''), kCell(arMoney.format(adj.abs()), mono: true)],
            ], minWidth: 520, empty: e ? 'No adjustment needed' : 'ไม่ต้องปรับปรุง'),
    );
  }

  List<ImKpi> _kpis(double total, double prior, double adj, List<Map<String, dynamic>> docs, bool e) {
    final custs = {for (final d in docs) d['customer_code']}.length;
    return [
      ImKpi(e ? 'Required allowance' : 'ค่าเผื่อที่ควรเป็น', arMoney.format(total), e ? 'by age' : 'ตามอายุหนี้'),
      ImKpi(e ? 'Existing allowance' : 'ยอดค่าเผื่อสะสมเดิม', arMoney.format(prior), _setup?.allowContraCode == null ? '' : '${e ? 'account' : 'บัญชี'} ${_setup!.allowContraCode}'),
      ImKpi(adj >= 0 ? (e ? 'Increase needed' : 'ต้องปรับเพิ่ม') : (e ? 'Decrease needed' : 'ต้องปรับลด'), arMoney.format(adj.abs()),
          _setup?.allowExpCode == null ? '' : '${e ? 'expense' : 'ค่าใช้จ่าย'} ${_setup!.allowExpCode}', warn: adj.abs() > 0.005),
      ImKpi(e ? 'Documents' : 'เอกสารที่ตั้งค่าเผื่อ', '${docs.length}', e ? '$custs customers' : '$custs ลูกค้า'),
    ];
  }

  Widget _tabs(List<String> labels) => Wrap(spacing: 6, runSpacing: 6, children: [
        for (var i = 0; i < labels.length; i++)
          InkWell(
            onTap: () => setState(() => _tab = i),
            borderRadius: BorderRadius.circular(999),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 5),
              decoration: BoxDecoration(
                  color: _tab == i ? kTheme.soft : Colors.white,
                  border: Border.all(color: _tab == i ? Color.lerp(kTheme.soft, kInk, 0.3)! : ImKit.line),
                  borderRadius: BorderRadius.circular(999)),
              child: Text(labels[i], style: TextStyle(fontSize: 12.5, color: _tab == i ? kInk : ImKit.ink2, fontWeight: _tab == i ? FontWeight.w600 : null)),
            ),
          ),
      ]);

  Widget _newPage(bool e) {
    final p = _preview;
    final docs = [for (final x in (p?['details'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
    return kPage(
      header: kHeaderBar(
        title: e ? 'New allowance run' : 'สร้างรายการค่าเผื่อใหม่',
        badges: [Text('${e ? 'as of' : 'ณ'} ${arDmy.format(_date)}', style: const TextStyle(color: Colors.white, fontSize: 12))],
        acts: [
          DocBarAction(e ? 'Cancel' : 'ยกเลิก', () => setState(() => _creating = false), fg: kInk),
          DocBarAction(e ? 'Calculate' : 'คำนวณ', _busy ? null : _runPreview, fg: Colors.white, bg: kInk),
          DocBarAction(e ? 'Save draft' : 'บันทึกร่าง', _busy || p == null ? null : _save, fg: const Color(0xFF0B3A2A), bg: ImKit.gold, primary: true),
        ],
        busy: _busy,
      ),
      top: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        kCard(
          title: e ? 'Allowance run' : 'การคำนวณค่าเผื่อ',
          child: kRow([
            kDate(e ? 'Calculation date *' : 'วันที่คำนวณ *', _date, (d) => setState(() {
                  if (d != null) _date = d;
                  _preview = null;
                })),
            kTxt(e ? 'Note' : 'หมายเหตุ', _note),
          ], [1, 2]),
        ),
        const SizedBox(height: 12),
        if (p != null) ...[
          kKpis(_kpis(arNum(p['total_allowance']), arNum(p['prior_allowance']), arNum(p['adjustment_amount']), docs, e)),
          const SizedBox(height: 12),
        ],
        _rulesCard(docs, e),
      ]),
      sections: p == null
          ? const []
          : [
              (0, '', Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _tabs(['${e ? 'Documents' : 'เอกสาร'} ${docs.length}', e ? 'Journal (preview)' : 'รายการบัญชี (ตัวอย่าง)']),
                const SizedBox(height: 10),
                _tab == 0 ? kCard(title: e ? 'Documents' : 'เอกสาร', padding: EdgeInsets.zero, child: _docTable(docs, e)) : _journal(arNum(p['adjustment_amount']), e),
              ])),
            ],
    );
  }

  Widget _viewPage(bool e, ArAllowanceRunHeader r) {
    final canEdit = MenuScope.of(context)?.canEdit ?? true;
    final canDelete = MenuScope.of(context)?.canDelete ?? true;
    DocBarAction lock(DocBlock? b, String label, VoidCallback f, {Color? fg, Color bg = Colors.white, bool primary = false}) =>
        DocBarAction(label, b == null && !_busy ? f : null, fg: fg ?? kInk, bg: bg, primary: primary, tooltip: b?.text(e));
    final acts = <DocBarAction>[
      if (r.status == 'Draft' && canDelete)
        lock(_actions.deleteBlock, e ? 'Delete draft' : 'ลบร่าง', () async {
          final why = await _reason(e ? 'Delete draft' : 'ลบร่าง', e ? 'Kept as Deleted for audit.' : 'ระบบเก็บไว้ด้วยสถานะ "ลบแล้ว" เพื่อตรวจสอบ', e ? 'Delete' : 'ลบ');
          if (why != null) await _act(r.id, () => _svc.deleteAllowanceRun(r.id, why));
        }, fg: ImKit.red),
      if (r.status == 'Draft' && canEdit)
        lock(null, e ? 'Post' : 'ผ่านรายการ', () async {
          final ok = await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                    title: Text(e ? 'Post allowance' : 'ผ่านรายการค่าเผื่อ'),
                    content: Text(e ? 'Post and create the GL entry?' : 'ผ่านรายการและสร้างรายการบัญชี?'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
                      FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(e ? 'Post' : 'ผ่านรายการ')),
                    ],
                  ));
          if (ok == true) await _act(r.id, () => _svc.postAllowanceRun(r.id));
        }, fg: const Color(0xFF0B3A2A), bg: ImKit.gold, primary: true),
      if (r.status == 'Posted' && canDelete)
        lock(_actions.voidBlock, e ? 'Void' : 'ยกเลิก', () async {
          final why = await _reason(e ? 'Void allowance run' : 'ยกเลิกรายการค่าเผื่อ',
              e ? 'Reversing GL entries are posted today. Use when it cannot be reversed to draft.' : 'ลงรายการบัญชีกลับในวันนี้ ใช้เมื่อถอยเป็นร่างไม่ได้', e ? 'Void' : 'ยืนยันยกเลิก');
          if (why != null) await _act(r.id, () => _svc.voidAllowanceRun(r.id, why));
        }, fg: ImKit.red),
      if (r.status == 'Posted' && canEdit)
        lock(_actions.reverseBlock, e ? 'Reverse to draft' : 'ถอยเป็นร่าง', () async {
          final why = await _reason(e ? 'Reverse to draft' : 'ถอยเป็นร่าง', e ? 'The GL entry is removed; post again to reuse the same number.' : 'รายการบัญชีจะถูกลบ โพสต์ใหม่ได้ด้วยเลขที่เดิม',
              e ? 'Reverse' : 'ถอยเป็นร่าง',
              color: Colors.orange.shade800);
          if (why != null) await _act(r.id, () => _svc.reverseAllowanceRun(r.id, why));
        }, fg: Colors.white, bg: kInk, primary: true),
    ];
    return kPage(
      header: kHeaderBar(code: r.glDocNo ?? '#${r.id}', title: arDmy.format(r.runDate), badges: [_statusChip(r.status, e)], acts: acts, busy: _busy),
      top: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        kKpis(_kpis(r.totalAllowance, r.priorAllowance, r.adjustmentAmount, _details, e)),
        if ((r.note ?? '').isNotEmpty || (r.voidReason ?? '').isNotEmpty) ...[
          const SizedBox(height: 8),
          kNote([if ((r.note ?? '').isNotEmpty) '${e ? 'Note' : 'หมายเหตุ'}: ${r.note}', if ((r.voidReason ?? '').isNotEmpty) '${e ? 'Void reason' : 'เหตุผลการยกเลิก'}: ${r.voidReason}'].join('  ·  ')),
        ],
        const SizedBox(height: 12),
        _rulesCard(_details, e),
        const SizedBox(height: 12),
        _tabs(['${e ? 'Documents' : 'เอกสาร'} ${_details.length}', e ? 'Journal' : 'รายการบัญชี', '${e ? 'History' : 'ประวัติการถอย/ยกเลิก'} ${_actions.history.length}']),
      ]),
      sections: [
        (0, '', switch (_tab) {
          0 => kCard(title: e ? 'Documents' : 'เอกสาร', padding: EdgeInsets.zero, child: _docTable(_details, e)),
          1 => _journal(r.adjustmentAmount, e),
          _ => kCard(
              title: e ? 'Reverse / void history' : 'ประวัติการถอย/ยกเลิก',
              child: DocReverseHistoryPanel(history: _actions.history, isDeleted: r.status == 'Deleted', isEnglish: e, margin: EdgeInsets.zero)),
        }),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    _isEnglish = context.watch<LanguageProvider>().isEnglish;
    final e = _isEnglish;
    final canCreate = MenuScope.of(context)?.canCreate ?? true;
    return ImMasterShell(
      isEnglish: e,
      initialListWidth: 300,
      barActions: [
        IconButton(icon: const Icon(Icons.refresh), tooltip: e ? 'Refresh' : 'รีเฟรช', onPressed: _busy ? null : _loadAll),
        if (canCreate)
          ImKit.barButton(context, e ? 'New' : 'สร้างใหม่', Icons.add, () => setState(() {
                _creating = true;
                _sel = null;
                _preview = null;
                _tab = 0;
              }), primary: true),
      ],
      list: _list(e),
      detail: _creating
          ? _newPage(e)
          : _sel == null
              ? kPlaceholder(Icons.savings_outlined, e ? 'Select an allowance run or press New' : 'เลือกรายการ หรือกด "สร้างใหม่"')
              : _viewPage(e, _sel!),
    );
  }
}

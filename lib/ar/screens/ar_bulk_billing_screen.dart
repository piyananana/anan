// lib/ar/screens/ar_bulk_billing_screen.dart — สร้างข้อมูลวางบิล แบบรายงาน (user 2026-12-02, project_ar_redesign_parts ส่วนที่ 2)
//   ซ้าย: วันวางบิล · ลูกค้า (ตัวกรองมาตรฐาน AR) + ผู้วางบิล · ใบวางบิลที่จะสร้าง (ประเภท วันที่ แยกตามสาขาได้) · เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป + ตารางจัดกลุ่มตาม ลูกค้า + สกุลเงิน (+ สาขา) = ใบวางบิล 1 ใบต่อกลุ่ม; ติ๊กหัวกลุ่ม = เลือกทุกใบ, แก้ยอดที่จะวางบิลได้
//   ปุ่ม "สร้างใบวางบิล N ใบ" ที่แถบหัว ยืนยันในหน้า แล้วแสดงเลขที่ที่สร้าง
//   backend: GET /ar_billing_plan_report (+ branch_id ของใบแจ้งหนี้) · POST /ar_bulk_billing (กลุ่มละ 1 ใบ, branch_id ต่อกลุ่ม)
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../services/ar_bulk_billing_service.dart';
import '../services/ar_collector_service.dart';
import '../widgets/ar_report_kit.dart';

class ArBulkBillingScreen extends StatefulWidget {
  const ArBulkBillingScreen({super.key});

  @override
  State<ArBulkBillingScreen> createState() => _ArBulkBillingScreenState();
}

class _Inv {
  final Map<String, dynamic> j;
  final TextEditingController amt;
  bool sel = false;
  _Inv(this.j) : amt = TextEditingController() {
    amt.text = arMoney.format(bal);
  }
  int get id => (j['txn_id'] as num).toInt();
  int get customerId => (j['customer_id'] as num?)?.toInt() ?? 0;
  bool get isBase => j['is_base_currency'] != false;
  double get bal => isBase ? arNum(j['balance_amount_lc']) : arNum(j['balance_amount_fc']);
  double get amount => double.tryParse(amt.text.replaceAll(',', '')) ?? 0;
  String get cur => '${j['currency_code'] ?? ''}';
}

class _ArBulkBillingScreenState extends State<ArBulkBillingScreen> {
  final _f = ArFilter();
  final _svc = ArBulkBillingService();
  bool _loading = true, _generating = false, _generated = false, _creating = false;
  String? _error;
  bool _isEnglish = false;

  DateTime _from = DateTime.now();
  late DateTime _to = DateTime.now().add(const Duration(days: 7));
  List<ArLookup> _collectors = [];
  int? _collector;
  List<Map<String, dynamic>> _bcTypes = [];
  int? _bcDocId;
  DateTime _bcDate = DateTime.now();
  bool _byBranch = false;

  List<_Inv> _rows = [];
  final Set<String> _collapsed = {};
  bool _confirming = false;
  List<Map<String, dynamic>> _created = [];
  String _runCond = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _f.dispose();
    for (final r in _rows) {
      r.amt.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      await ArFilter.loadLookups();
      final cs = await ArCollectorService().fetchRows();
      _collectors = [for (final c in cs) if (c.id != null && c.isActive) ArLookup(c.id!, c.collectorCode, c.collectorNameThai, c.collectorNameEng ?? '')];
      _bcTypes = await _svc.getBcDocTypes();
      if (_bcTypes.isNotEmpty) _bcDocId = (_bcTypes.first['id'] as num).toInt();
    } catch (ex) {
      _error = ex.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _generate() async {
    setState(() => _generating = true);
    try {
      final j = await arReportGet('ar_billing_plan_report', {
        'date_from': arYmd.format(_from),
        'date_to': arYmd.format(_to),
        ..._f.params(),
        if (_collector != null) 'billing_collector_id': '$_collector',
      }) as List;
      for (final r in _rows) {
        r.amt.dispose();
      }
      final rows = <_Inv>[];
      for (final c in j) {
        for (final i in ((c as Map)['invoices'] as List? ?? const [])) {
          rows.add(_Inv(Map<String, dynamic>.from(i as Map)));
        }
      }
      rows.sort((a, b) => '${a.j['customer_code']}${a.cur}${a.j['doc_date']}${a.j['doc_no']}'.compareTo('${b.j['customer_code']}${b.cur}${b.j['doc_date']}${b.j['doc_no']}'));
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _generated = true;
        _confirming = false;
        _created = [];
        _collapsed.clear();
        _runCond = [
          '${_isEnglish ? 'Billing date' : 'วันวางบิล'} ${arDmy.format(_from)} - ${arDmy.format(_to)}',
          _f.label(_isEnglish),
          if (_collector != null) '${_isEnglish ? 'Collector' : 'ผู้วางบิล'}: ${_collectors.where((c) => c.id == _collector).map((c) => c.code).join()}',
        ].join('  |  ');
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  /// กลุ่ม = ใบวางบิล 1 ใบ: ลูกค้า + สกุลเงิน (+ สาขา)
  String _key(_Inv r) => '${r.customerId}|${r.cur}${_byBranch ? '|${r.j['branch_id'] ?? ''}' : ''}';

  Map<String, List<_Inv>> get _groups {
    final m = <String, List<_Inv>>{};
    for (final r in _rows) {
      m.putIfAbsent(_key(r), () => []).add(r);
    }
    return m;
  }

  List<_Inv> get _selected => _rows.where((r) => r.sel && r.amount > 0.005).toList();
  int get _bcCount => {for (final r in _selected) _key(r)}.length;

  Map<String, double> get _totalsByCur {
    final m = <String, double>{};
    for (final r in _selected) {
      m[r.cur] = (m[r.cur] ?? 0) + r.amount;
    }
    return m;
  }

  String _branchCode(dynamic id) => id == null ? '' : (_f.allowedBranches.where((b) => b.branchId == (id as num).toInt()).map((b) => b.branchCode).firstOrNull ?? '$id');

  Future<void> _create() async {
    final e = _isEnglish;
    if (_bcDocId == null) return;
    final bad = _selected.where((r) => r.amount > r.bal + 0.005).toList();
    if (bad.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(e ? 'Amount exceeds the outstanding balance: ${bad.map((r) => r.j['doc_no']).join(', ')}' : 'ยอดวางบิลเกินยอดคงค้าง: ${bad.map((r) => r.j['doc_no']).join(', ')}'),
          backgroundColor: Colors.red));
      return;
    }
    setState(() => _creating = true);
    try {
      final groups = <String, List<_Inv>>{};
      for (final r in _selected) {
        groups.putIfAbsent(_key(r), () => []).add(r);
      }
      final res = await _svc.createBulkBilling(
        billingDate: arYmd.format(_bcDate),
        bcDocId: _bcDocId!,
        customerGroups: [
          for (final g in groups.values)
            {
              'customer_id': g.first.customerId,
              'customer_code': g.first.j['customer_code'],
              'customer_name_th': g.first.j['customer_name_th'],
              if (_byBranch && g.first.j['branch_id'] != null) 'branch_id': g.first.j['branch_id'],
              'invoices': [for (final r in g) {'txn_id': r.id, 'amount': r.amount}],
            },
        ],
      );
      if (!mounted) return;
      setState(() {
        _created = [for (final x in (res['created'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        _confirming = false;
      });
      await _generate();
      if (mounted) setState(() {});
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  Map<String, dynamic> _presetNow() => {..._f.toPreset(), 'coll': _collector, 'branch': _byBranch, 'bc': _bcDocId};

  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      _f.applyPreset(p);
      _collector = (p['coll'] as num?)?.toInt();
      _byBranch = p['branch'] == true;
      final bc = (p['bc'] as num?)?.toInt();
      if (bc != null && _bcTypes.any((t) => t['id'] == bc)) _bcDocId = bc;
    });
    _generate();
  }

  Widget _drop<T>(T? value, List<(T?, String)> items, ValueChanged<T?> on) => DropdownButtonFormField<T?>(
        value: items.any((x) => x.$1 == value) ? value : null,
        isExpanded: true,
        isDense: true,
        decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 9)),
        items: [for (final x in items) DropdownMenuItem<T?>(value: x.$1, child: Text(x.$2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5)))],
        onChanged: on,
      );

  List<Widget> _filters(bool e) => [
        ArDateRangeCard(
            no: 1,
            isEnglish: e,
            label: e ? 'Billing date (documents due for billing)' : 'วันวางบิล (เอกสารที่ถึงกำหนดวางบิล)',
            from: _from,
            to: _to,
            onChanged: (a, b) => setState(() {
                  _from = a;
                  _to = b;
                })),
        ArFilterCard(filter: _f, no: 2, isEnglish: e, onChanged: () => setState(() {})),
        ReportFilterCard(no: 3, title: e ? 'Billing notes to create' : 'ใบวางบิลที่จะสร้าง', color: ImKit.gFin, children: [
          ReportLabel(e ? 'Billing collector' : 'ผู้วางบิล'),
          _drop<int>(_collector, [(null, e ? 'All' : 'ทุกคน'), for (final c in _collectors) (c.id, c.label(e))], (v) => setState(() => _collector = v)),
          ReportLabel(e ? 'Document type' : 'ประเภทเอกสาร'),
          _drop<int>(_bcDocId, [
            for (final t in _bcTypes) ((t['id'] as num).toInt(), '${t['doc_code']}  ${e && '${t['doc_name_eng'] ?? ''}'.isNotEmpty ? t['doc_name_eng'] : t['doc_name_thai']}'),
          ], (v) => setState(() => _bcDocId = v)),
          ReportLabel(e ? 'Billing note date' : 'วันที่ใบวางบิล'),
          ArDateField('', _bcDate, (d) => setState(() => _bcDate = d ?? _bcDate)),
          ReportLabel(e ? 'One billing note per' : 'แยกใบวางบิลตาม'),
          ReportSeg<bool>(
              options: [(false, e ? 'Customer + currency' : 'ลูกค้า + สกุลเงิน'), (true, e ? '+ branch' : '+ สาขา')],
              value: _byBranch,
              onChanged: (v) => setState(() => _byBranch = v)),
        ]),
        ReportFilterCard(no: 4, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'ar_bulk_billing', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final canCreate = menu?.canCreate ?? true;
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Build Bulk of Billing Collection' : 'สร้างข้อมูลวางบิล'));
    final n = _bcCount;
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
                  actions: [
                    if (canCreate && _generated)
                      FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: ImKit.gold, foregroundColor: const Color(0xFF0B3A2A)),
                        onPressed: n == 0 || _creating || _bcDocId == null ? null : () => setState(() => _confirming = true),
                        icon: const Icon(Icons.receipt_long, size: 16),
                        label: Text(e ? 'Create $n billing notes' : 'สร้างใบวางบิล $n ใบ'),
                      ),
                  ],
                  body: !_generated
                      ? Center(child: Text(e ? 'Choose conditions and press Generate' : 'เลือกเงื่อนไขแล้วกด "ประมวลผล"', style: const TextStyle(color: ImKit.ink2)))
                      : _body(e),
                ),
    );
  }

  Widget _box(Widget child, Color bg, Color border) => Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: bg, border: Border.all(color: border), borderRadius: BorderRadius.circular(9)),
      child: child);

  Widget _body(bool e) {
    final groups = _groups;
    final sel = _selected;
    final partial = sel.where((r) => r.amount < r.bal - 0.005).length;
    final totals = _totalsByCur.entries.map((x) => '${x.key} ${arMoney.format(x.value)}').join(' · ');
    final custs = {for (final r in _rows) r.customerId}.length;
    final selCusts = {for (final r in sel) r.customerId}.length;
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ReportKpiRow([
          ImKpi(e ? 'Due for billing' : 'เอกสารที่ถึงกำหนด', '${_rows.length}', e ? '$custs customers' : '$custs ลูกค้า'),
          ImKpi(e ? 'Selected' : 'เลือกแล้ว', '${sel.length}', e ? '$selCusts customers -> $_bcCount notes' : '$selCusts ลูกค้า -> ใบวางบิล $_bcCount ใบ'),
          ImKpi(e ? 'Amount to bill' : 'ยอดที่จะวางบิล', totals.isEmpty ? '0.00' : totals.split(' · ').first, totals.contains(' · ') ? totals : ''),
          ImKpi(e ? 'Partial billing' : 'วางบิลบางส่วน', '$partial', e ? 'amount below outstanding' : 'ยอดน้อยกว่าคงค้าง', warn: partial > 0),
        ]),
        if (_confirming) ...[
          const SizedBox(height: 10),
          _box(
              Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 10, runSpacing: 8, children: [
                Text(
                    e
                        ? 'Create $_bcCount billing notes dated ${arDmy.format(_bcDate)} for ${sel.length} documents ($totals)?'
                        : 'สร้างใบวางบิล $_bcCount ใบ ลงวันที่ ${arDmy.format(_bcDate)} รวม ${sel.length} เอกสาร ($totals) ใช่หรือไม่?',
                    style: const TextStyle(color: ImKit.amber, fontWeight: FontWeight.w600)),
                TextButton(onPressed: _creating ? null : () => setState(() => _confirming = false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
                ElevatedButton(
                  onPressed: _creating ? null : _create,
                  style: ElevatedButton.styleFrom(backgroundColor: ImKit.ok, foregroundColor: Colors.white),
                  child: Text(_creating ? (e ? 'Creating...' : 'กำลังสร้าง...') : (e ? 'Confirm' : 'ยืนยันสร้าง')),
                ),
              ]),
              ImKit.goldSoft,
              const Color(0xFFF1D58F)),
        ],
        if (_created.isNotEmpty) ...[
          const SizedBox(height: 10),
          _box(
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(e ? 'Created ${_created.length} billing notes' : 'สร้างใบวางบิลแล้ว ${_created.length} ใบ', style: const TextStyle(color: ImKit.ok, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                Wrap(spacing: 12, runSpacing: 4, children: [
                  for (final c in _created)
                    Text('${c['doc_no']}  ${c['customer_code']}  ${c['currency_code']} ${arMoney.format(arNum(c['total_amount']))}${c['branch_id'] != null ? '  ${_branchCode(c['branch_id'])}' : ''}',
                        style: const TextStyle(fontSize: 12.5)),
                ]),
                const SizedBox(height: 6),
                Wrap(spacing: 8, children: [
                  OutlinedButton.icon(
                    onPressed: () => ImKit.openMenu(context, 'ArBillingStatusReportScreen', 'รายงานสถานะวางบิล', 'Billing Status Report', e),
                    icon: const Icon(Icons.open_in_new, size: 16),
                    label: Text(e ? 'Billing status report' : 'รายงานสถานะวางบิล'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => Clipboard.setData(ClipboardData(text: _created.map((c) => c['doc_no']).join('\n'))),
                    icon: const Icon(Icons.copy, size: 16),
                    label: Text(e ? 'Copy document numbers' : 'คัดลอกเลขที่'),
                  ),
                ]),
              ]),
              ImKit.okSoft,
              const Color(0xFFBFE0C9)),
        ],
        const SizedBox(height: 10),
        Expanded(
          child: Container(
            decoration: BoxDecoration(color: Colors.white, border: Border.all(color: ImKit.line), borderRadius: BorderRadius.circular(10)),
            clipBehavior: Clip.antiAlias,
            child: _rows.isEmpty
                ? Center(child: Text(e ? 'No documents due for billing in this period' : 'ไม่มีเอกสารที่ถึงกำหนดวางบิลในช่วงนี้', style: const TextStyle(color: ImKit.ink2)))
                : _table(e, groups),
          ),
        ),
      ]),
    );
  }

  Widget _table(bool e, Map<String, List<_Inv>> groups) {
    final th = ScreenTheme.of(context);
    const w = <double>[36, 300, 96, 96, 56, 120, 140];
    final total = w.fold<double>(0, (s, x) => s + x) + 28;
    Widget cell(int i, Widget c) => SizedBox(width: w[i], child: c);
    Text t(String s, {bool b = false, bool right = false, Color? c}) =>
        Text(s, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: right ? TextAlign.right : TextAlign.left, style: TextStyle(fontSize: 12.5, fontWeight: b ? FontWeight.w600 : null, color: c, fontFeatures: right ? const [FontFeature.tabularFigures()] : null));
    final items = <Object>[];
    for (final g in groups.entries) {
      items.add(g.key);
      if (!_collapsed.contains(g.key)) items.addAll(g.value);
    }
    return ReportScroll2D(
      minWidth: total,
      builder: (v) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          color: const Color(0xFFF6F8FA),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(children: [
            cell(0, Checkbox(
                value: _rows.isNotEmpty && _rows.every((r) => r.sel) ? true : (_rows.any((r) => r.sel) ? null : false),
                tristate: true,
                visualDensity: VisualDensity.compact,
                onChanged: (_) => setState(() {
                      final all = !_rows.every((r) => r.sel);
                      for (final r in _rows) {
                        r.sel = all;
                      }
                    }))),
            cell(1, t(e ? 'Customer / document' : 'ลูกค้า / เอกสาร', b: true)),
            cell(2, t(e ? 'Doc date' : 'วันแจ้งหนี้', b: true)),
            cell(3, t(e ? 'Due' : 'ครบกำหนด', b: true)),
            cell(4, t(e ? 'Cur.' : 'สกุล', b: true)),
            cell(5, t(e ? 'Outstanding' : 'คงค้าง', b: true, right: true)),
            cell(6, t(e ? 'Amount to bill' : 'ยอดที่จะวางบิล', b: true, right: true)),
          ]),
        ),
        const Divider(height: 1, color: Color(0xFFDDE3EA)),
        Expanded(
          child: ListView.builder(
            controller: v,
            itemCount: items.length,
            itemBuilder: (_, i) {
              final it = items[i];
              if (it is String) {
                final g = groups[it]!;
                final f = g.first;
                final on = g.every((r) => r.sel);
                final some = g.any((r) => r.sel);
                final col = _collapsed.contains(it);
                final br = _byBranch ? '  ${e ? 'branch' : 'สาขา'} ${_branchCode(f.j['branch_id'])}' : '';
                return InkWell(
                  onTap: () => setState(() => col ? _collapsed.remove(it) : _collapsed.add(it)),
                  child: Container(
                    color: const Color(0xFFF3F5F6),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                    child: Row(children: [
                      cell(0, Checkbox(
                          value: on ? true : (some ? null : false),
                          tristate: true,
                          visualDensity: VisualDensity.compact,
                          onChanged: (_) => setState(() {
                                for (final r in g) {
                                  r.sel = !on;
                                }
                              }))),
                      cell(1, Row(children: [
                        Icon(col ? Icons.chevron_right : Icons.expand_more, size: 18, color: ImKit.ink2),
                        Flexible(child: t('${f.j['customer_code']}  ${f.j['customer_name_th']}$br', b: true, c: th.ink)),
                        const SizedBox(width: 6),
                        Text(e ? '${g.length} docs -> 1 note' : '${g.length} ใบ -> ใบวางบิล 1 ใบ', style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
                      ])),
                      cell(2, const SizedBox()),
                      cell(3, const SizedBox()),
                      cell(4, t(f.cur, b: true)),
                      cell(5, t(arMoney.format(g.fold(0.0, (s, r) => s + r.bal)), b: true, right: true)),
                      cell(6, t(arMoney.format(g.where((r) => r.sel).fold(0.0, (s, r) => s + r.amount)), b: true, right: true, c: th.ink)),
                    ]),
                  ),
                );
              }
              final r = it as _Inv;
              final part = r.sel && r.amount < r.bal - 0.005;
              final over = r.amount > r.bal + 0.005;
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEEF1F4)))),
                child: Row(children: [
                  cell(0, Checkbox(value: r.sel, visualDensity: VisualDensity.compact, onChanged: (x) => setState(() => r.sel = x == true))),
                  cell(1, Padding(padding: const EdgeInsets.only(left: 22), child: t('${r.j['doc_code'] ?? ''} ${r.j['doc_no']}${'${r.j['ref_no'] ?? ''}'.isEmpty ? '' : '  (${r.j['ref_no']})'}'))),
                  cell(2, t(arDate(r.j['doc_date']))),
                  cell(3, t(arDate(r.j['due_date']))),
                  cell(4, t(r.cur)),
                  cell(5, t(arMoney.format(r.bal), right: true)),
                  cell(6, Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: TextField(
                      controller: r.amt,
                      enabled: r.sel,
                      textAlign: TextAlign.right,
                      style: TextStyle(fontSize: 12.5, color: over ? ImKit.red : (part ? ImKit.amber : null)),
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        isDense: true,
                        border: const OutlineInputBorder(),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
                        errorText: over ? (e ? 'over balance' : 'เกินคงค้าง') : null,
                        errorStyle: const TextStyle(fontSize: 10, height: 0.8),
                      ),
                    ),
                  )),
                ]),
              );
            },
          ),
        ),
      ]),
    );
  }
}

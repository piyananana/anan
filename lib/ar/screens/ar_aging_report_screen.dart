// lib/ar/screens/ar_aging_report_screen.dart — รายงานลูกหนี้คงค้างตามอายุหนี้ บนชุดรายงานกลาง (user 2026-12-01, project_ar_redesign_parts)
//   ซ้าย: ณ วันที่ / ลูกค้า (ตัวกรองมาตรฐาน AR) / ช่วงอายุหนี้ (วัน·สัปดาห์·เดือน, จำนวนช่วง, นับจากวันครบกำหนดหรือวันที่เอกสาร,
//         แสดงรายใบ, เรียงลำดับ) / เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุปต่อช่วง (กดเพื่อกรองลูกค้าที่มียอดในช่วงนั้น) + ตาราง/PDF/Excel; กดลูกค้า = รายการเคลื่อนไหว
//   backend: GET /ar_aging_report (as_of_date + ตัวกรองมาตรฐาน utils/arReportFilter.js) — ยอดคงค้างคือยอดปัจจุบันของเอกสารที่ลงวันที่ถึง ณ วันที่
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_company.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../../utils/date_utils.dart';
import '../widgets/ar_report_kit.dart';

class ArAgingReportScreen extends StatefulWidget {
  const ArAgingReportScreen({super.key});

  @override
  State<ArAgingReportScreen> createState() => _ArAgingReportScreenState();
}

class _Inv {
  final Map<String, dynamic> j;
  _Inv(this.j);
  double get bal => arNum(j['balance_amount_lc']);
  DateTime? get docDate => parseLocalDateNullable(j['doc_date']);
  DateTime? get dueDate => parseLocalDateNullable(j['due_date']) ?? docDate;
}

class _Cust {
  final Map<String, dynamic> j;
  final List<_Inv> inv;
  _Cust(this.j) : inv = [for (final x in (j['invoices'] as List? ?? const [])) _Inv(Map<String, dynamic>.from(x as Map))];
  String get code => '${j['customer_code'] ?? ''}';
  String name(bool e) => e && '${j['customer_name_en'] ?? ''}'.trim().isNotEmpty ? '${j['customer_name_en']}' : '${j['customer_name_th'] ?? ''}';
}

class _ArAgingReportScreenState extends State<ArAgingReportScreen> {
  final _f = ArFilter();
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  DateTime _asOf = DateTime.now();
  String _unit = 'day'; // day / week / month
  int _buckets = 4; // ช่วงเกินกำหนด
  int _len = 30;
  String _basis = 'due'; // due / doc
  bool _detail = false;
  String _sort = 'code'; // code / total / overdue

  List<_Cust> _data = [];
  ({int count, double amount}) _drafts = (count: 0, amount: 0.0);
  String _runCond = '';
  int? _bucketFilter; // null = ทุกช่วง
  int _version = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _f.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      _userName = (await AuthService().getAuthHeader())['UserName'] ?? '';
      _company = await CompanyService().fetchCompany();
      await ArFilter.loadLookups();
    } catch (ex) {
      _error = ex.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _loading = false);
  }

  // ── ช่วงอายุ ──
  int get _step => _unit == 'week' ? _len * 7 : _len;
  String _unitName(bool e) => _unit == 'month' ? (e ? 'mo' : 'เดือน') : (_unit == 'week' ? (e ? 'wk' : 'สัปดาห์') : (e ? 'days' : 'วัน'));
  List<String> _labels(bool e) {
    final out = [e ? 'Not yet due' : 'ยังไม่ครบกำหนด'];
    final len = _unit == 'month' ? _len : (_unit == 'week' ? _len : _len);
    for (var i = 0; i < _buckets - 1; i++) {
      out.add('${i * len + 1}-${(i + 1) * len} ${_unitName(e)}');
    }
    out.add('${e ? 'Over' : 'เกิน'} ${(_buckets - 1) * len} ${_unitName(e)}');
    return out;
  }

  /// 0 = ยังไม่ครบกำหนด, 1.._buckets = ช่วงเกินกำหนด
  int _bucket(_Inv v) {
    final base = _basis == 'doc' ? v.docDate : v.dueDate;
    if (base == null) return 0;
    final asOf = DateTime(_asOf.year, _asOf.month, _asOf.day);
    final b = DateTime(base.year, base.month, base.day);
    if (!asOf.isAfter(b)) return 0;
    if (_unit == 'month') {
      var m = (asOf.year - b.year) * 12 + asOf.month - b.month;
      if (asOf.day > b.day) m++;
      if (m <= 0) m = 1;
      final i = ((m - 1) ~/ _len) + 1;
      return i.clamp(1, _buckets);
    }
    final days = asOf.difference(b).inDays;
    final i = ((days - 1) ~/ _step) + 1;
    return i.clamp(1, _buckets);
  }

  List<double> _amounts(_Cust c) {
    final a = List<double>.filled(_buckets + 1, 0);
    for (final v in c.inv) {
      a[_bucket(v)] += v.bal;
    }
    return a;
  }

  Future<void> _generate() async {
    setState(() => _generating = true);
    try {
      final p = {'as_of_date': arYmd.format(_asOf), ..._f.params()};
      final j = await arReportGet('ar_aging_report', p) as List;
      final d = await arPendingDrafts({'as_of_date': arYmd.format(_asOf), ..._f.params()});
      if (!mounted) return;
      setState(() {
        _data = [for (final x in j) _Cust(Map<String, dynamic>.from(x as Map))];
        _drafts = d;
        _generated = true;
        _bucketFilter = null;
        _runCond = _cond(_isEnglish);
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  String _cond(bool e) => [
        '${e ? 'As of' : 'ณ วันที่'} ${arDmy.format(_asOf)}',
        _f.label(e),
        '${e ? 'Buckets' : 'ช่วง'} $_buckets x $_len ${_unitName(e)} · ${_basis == 'doc' ? (e ? 'from document date' : 'นับจากวันที่เอกสาร') : (e ? 'from due date' : 'นับจากวันครบกำหนด')}',
      ].join('  |  ');

  List<_Cust> get _shown {
    var l = _data.where((c) => c.inv.isNotEmpty).toList();
    if (_bucketFilter != null) l = l.where((c) => _amounts(c)[_bucketFilter!].abs() > 0.005).toList();
    double tot(_Cust c) => c.inv.fold(0.0, (s, v) => s + v.bal);
    double over(_Cust c) => _amounts(c).skip(1).fold(0.0, (s, v) => s + v);
    switch (_sort) {
      case 'total':
        l.sort((a, b) => tot(b).compareTo(tot(a)));
      case 'overdue':
        l.sort((a, b) => over(b).compareTo(over(a)));
      default:
        l.sort((a, b) => a.code.compareTo(b.code));
    }
    return l;
  }

  Map<String, dynamic> _presetNow() => {..._f.toPreset(), 'unit': _unit, 'buckets': _buckets, 'len': _len, 'basis': _basis, 'detail': _detail, 'sort': _sort};

  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      _f.applyPreset(p);
      _unit = '${p['unit'] ?? 'day'}';
      _buckets = (p['buckets'] as num?)?.toInt() ?? 4;
      _len = (p['len'] as num?)?.toInt() ?? 30;
      _basis = '${p['basis'] ?? 'due'}';
      _detail = p['detail'] == true;
      _sort = '${p['sort'] ?? 'code'}';
    });
    _generate();
  }

  List<Widget> _filters(bool e) => [
        ReportFilterCard(no: 1, title: e ? 'As of' : 'ณ วันที่', color: ImKit.gDoc, children: [
          ReportLabel(e ? 'Outstanding as of' : 'ยอดค้าง ณ วันที่'),
          ArDateField('', _asOf, (d) => setState(() => _asOf = d ?? _asOf)),
        ]),
        ArFilterCard(filter: _f, no: 2, isEnglish: e, onChanged: () => setState(() {}), salespersonLabel: e ? 'Salesperson (of the document)' : 'พนักงานขาย (ของเอกสาร)'),
        ReportFilterCard(no: 3, title: e ? 'Aging buckets' : 'ช่วงอายุหนี้', color: ImKit.gFin, children: [
          ReportLabel(e ? 'Unit' : 'หน่วย'),
          ReportSeg<String>(
              options: [('day', e ? 'Days' : 'วัน'), ('week', e ? 'Weeks' : 'สัปดาห์'), ('month', e ? 'Months' : 'เดือน')],
              value: _unit,
              onChanged: (v) => setState(() {
                    _unit = v;
                    _len = v == 'day' ? 30 : 1;
                  })),
          ReportLabel(e ? 'Overdue buckets / length' : 'จำนวนช่วงเกินกำหนด / ความยาวช่วง'),
          Row(children: [
            Expanded(
              child: DropdownButtonFormField<int>(
                value: _buckets,
                isDense: true,
                decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 9)),
                items: [for (var i = 2; i <= 8; i++) DropdownMenuItem(value: i, child: Text('$i ${e ? 'buckets' : 'ช่วง'}', style: const TextStyle(fontSize: 12.5)))],
                onChanged: (v) => setState(() => _buckets = v ?? 4),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: DropdownButtonFormField<int>(
                value: _len,
                isDense: true,
                decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 9)),
                items: [
                  for (final n in {..._unit == 'day' ? const [7, 15, 30, 45, 60, 90] : const [1, 2, 3, 6], _len})
                    DropdownMenuItem(value: n, child: Text('$n ${_unitName(e)}', style: const TextStyle(fontSize: 12.5))),
                ],
                onChanged: (v) => setState(() => _len = v ?? _len),
              ),
            ),
          ]),
          ReportLabel(e ? 'Age counted from' : 'นับอายุจาก'),
          ReportSeg<String>(options: [('due', e ? 'Due date' : 'วันครบกำหนด'), ('doc', e ? 'Document date' : 'วันที่เอกสาร')], value: _basis, onChanged: (v) => setState(() => _basis = v)),
          ReportCheck(e ? 'Show each document' : 'แสดงเอกสารรายใบ', _detail, (v) => setState(() => _detail = v)),
          ReportLabel(e ? 'Sort by' : 'เรียงตาม'),
          ReportSeg<String>(
              options: [('code', e ? 'Code' : 'รหัส'), ('total', e ? 'Total' : 'ยอดรวม'), ('overdue', e ? 'Overdue' : 'เกินกำหนด')],
              value: _sort,
              onChanged: (v) => setState(() => _sort = v)),
        ]),
        ReportFilterCard(no: 4, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'ar_aging', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'AR Aging Report' : 'รายงานลูกหนี้คงค้างตามอายุหนี้'));
    final th = ScreenTheme.of(context);
    return Scaffold(
      appBar: AppBar(title: const MenuTitle(), backgroundColor: th.bar, foregroundColor: Colors.white),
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

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final labels = _labels(e);
    final shown = _shown;
    final tot = List<double>.filled(_buckets + 1, 0);
    final rows = <ArRow>[];
    var docs = 0;
    for (final c in shown) {
      final a = _amounts(c);
      final sum = a.fold(0.0, (s, v) => s + v);
      for (var i = 0; i < a.length; i++) {
        tot[i] += a[i];
      }
      docs += c.inv.length;
      rows.add(ArRow(_detail ? ArRowKind.group : ArRowKind.detail, ['${c.code}  ${c.name(e)}', ...a, sum, null],
          customerCode: c.code, customerName: c.name(e)));
      if (_detail) {
        final inv = [...c.inv]..sort((x, y) => (x.dueDate ?? DateTime(0)).compareTo(y.dueDate ?? DateTime(0)));
        for (final v in inv) {
          final b = _bucket(v);
          final cells = <Object?>[
            '${v.j['doc_no'] ?? ''}  ${arDate(v.j['doc_date'])}  ${e ? 'due' : 'ครบ'} ${arDate(v.j['due_date'])}${'${v.j['currency_code'] ?? ''}'.isNotEmpty && v.j['currency_code'] != ArFilter.baseCurrency ? '  ${v.j['currency_code']}' : ''}',
            for (var i = 0; i <= _buckets; i++) i == b ? v.bal : null,
            v.bal,
            null,
          ];
          rows.add(ArRow(ArRowKind.detail, cells, indent: 1));
        }
      }
    }
    final grand = tot.fold(0.0, (s, v) => s + v);
    // % ของยอดรวม
    for (var i = 0; i < rows.length; i++) {
      final r = rows[i];
      if (r.indent == 0 && grand.abs() > 0.005) {
        final cells = [...r.cells];
        cells[cells.length - 1] = (cells[cells.length - 2] as double) / grand * 100;
        rows[i] = ArRow(r.kind, cells, customerCode: r.customerCode, customerName: r.customerName);
      }
    }
    rows.add(ArRow(ArRowKind.total, [e ? 'Grand total' : 'รวมทั้งสิ้น', ...tot, grand, grand.abs() > 0.005 ? 100.0 : null]));
    final overdue = tot.skip(1).fold(0.0, (s, v) => s + v);
    String pct(double v) => grand.abs() < 0.005 ? '' : '${(v / grand * 100).toStringAsFixed(1)}%';
    final kpis = <ImKpi>[
      ImKpi(e ? 'Total outstanding' : 'ยอดค้างรวม', arMoney.format(grand), e ? '${shown.length} customers · $docs documents' : '${shown.length} ลูกค้า · $docs เอกสาร',
          onTap: _bucketFilter == null ? null : () => setState(() => _bucketFilter = null)),
      for (var i = 0; i <= _buckets; i++)
        ImKpi(labels[i], arMoney.format(tot[i]), '${pct(tot[i])}${_bucketFilter == i ? (e ? ' · filtered' : ' · กำลังกรอง') : (e ? ' · press to filter' : ' · กดเพื่อกรอง')}',
            warn: i == _buckets && tot[i] > 0.005, onTap: () => setState(() => _bucketFilter = _bucketFilter == i ? null : i)),
      ImKpi(e ? 'Draft documents' : 'เอกสารร่างค้าง', '${_drafts.count}', e ? 'not in these figures' : 'ไม่อยู่ในยอด',
          warn: _drafts.count > 0, onTap: _drafts.count > 0 ? () => ImKit.openMenu(context, 'ArTransactionScreen', 'ธุรกรรมลูกหนี้', 'AR Transaction', e) : null),
    ];
    final cols = [
      ArCol(e ? 'Customer / document' : 'ลูกค้า / เอกสาร', _detail ? 13 : 10),
      for (final l in labels) ArCol(l, 4.6, fmt: ArFmt.money),
      ArCol(e ? 'Total' : 'รวม', 4.8, fmt: ArFmt.money),
      ArCol('%', 2.4, fmt: ArFmt.pct),
    ];
    final summary = e
        ? '${shown.length} customers · outstanding ${arMoney.format(grand)} · overdue ${arMoney.format(overdue)} (${pct(overdue)})${_drafts.count > 0 ? ' · ${_drafts.count} draft documents not included' : ''}'
        : '${shown.length} ลูกค้า · ค้างรวม ${arMoney.format(grand)} · เกินกำหนด ${arMoney.format(overdue)} (${pct(overdue)})${_drafts.count > 0 ? ' · เอกสารร่าง ${_drafts.count} ใบไม่รวมในยอด' : ''}';
    return ArReportResult(
      key: const ValueKey('aging'),
      kpis: kpis,
      cols: cols,
      rows: rows,
      title: title,
      fileTh: 'รายงานอายุหนี้',
      fileEn: 'ArAging',
      condition: '$_runCond${_bucketFilter != null ? '  |  ${e ? 'Only' : 'เฉพาะช่วง'} ${labels[_bucketFilter!]}' : ''}',
      summary: summary,
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version * 100 + (_bucketFilter ?? 99) + (_detail ? 1000 : 0) + _sort.hashCode % 7,
      canPrint: canPrint,
      canExport: canExport,
      onCustomer: (code, name) => showArCustomerMovement(context, code: code, name: name, from: DateTime(_asOf.year, 1, 1), to: _asOf, isEnglish: e),
    );
  }
}

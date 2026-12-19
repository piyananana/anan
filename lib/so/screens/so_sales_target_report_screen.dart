// lib/so/screens/so_sales_target_report_screen.dart — ยอดขายเทียบเป้า (user 2026-12-19 รายงานวิเคราะห์การขาย ระยะ 3)
//   คำถาม: ทำได้กี่ % ของเป้า รายเดือน รายพนักงาน รายเขต · คาดว่าสิ้นเดือนจะถึงเป้าหรือไม่
//   ซ้าย: ปี + ณ วันที่ · เทียบเป้าตาม (มิติเดียวกับเมนูตั้งเป้าการขาย)
//   ขวา: การ์ดสรุป + กราฟรายเดือน (แท่ง = ยอดจริง, ขีด = เป้า) ของแถวที่เลือก + ตาราง
//     เดือนนี้: เป้า · ยอดจริงถึงวันที่ · % · คาดการณ์สิ้นเดือน (ยอดจริง ÷ วันที่ผ่านไป × วันในเดือน) · ต้องขายอีกต่อวัน
//     สะสม: เป้าถึงวันที่ (เดือนปัจจุบันคิดตามสัดส่วนวัน) · ยอดจริงสะสม · % · เป้าทั้งปี · % ของเป้าทั้งปี
//     ปีก่อนช่วงเดียวกัน (ถึงวันเดียวกันของปีก่อน) · % เติบโต
//   % ต่ำกว่า 80 ระบายแดงอ่อน ถึง 100 ระบายเขียวอ่อน · กดแถว = กราฟของแถวนั้น
//   ยอดจริง = ยอดขายสุทธิไม่รวม VAT ชุดเดียวกับรายงานวิเคราะห์การขาย · backend: GET /so/sales_target_report
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../ar/widgets/ar_report_kit.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_company.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../widgets/so_report_kit.dart';
import 'so_sales_target_screen.dart' show salesTargetDims, salesTargetDimName;

const _thMonths = ['ม.ค.', 'ก.พ.', 'มี.ค.', 'เม.ย.', 'พ.ค.', 'มิ.ย.', 'ก.ค.', 'ส.ค.', 'ก.ย.', 'ต.ค.', 'พ.ย.', 'ธ.ค.'];
const _enMonths = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _lowBg = ImKit.redSoft, _hitBg = ImKit.okSoft;
const _actColor = Color(0xFF2A78D6), _tgtColor = Color(0xFF1B2420);

String _ymd(DateTime d, bool e) => e ? arDmy.format(d) : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year + 543}';
double _sum(List<double> v, [int to = 12]) {
  var s = 0.0;
  for (var i = 0; i < to && i < v.length; i++) {
    s += v[i];
  }
  return s;
}

double? _pct(double a, double t) => t.abs() < 0.005 ? null : a / t * 100;

class _R {
  final String? rk;
  final String label;
  final bool hasTarget;
  final List<double> target, actual, prevUpto;
  _R(this.rk, this.label, this.hasTarget, this.target, this.actual, this.prevUpto);
}

class _Calc {
  final _R r;
  final int m; // index เดือนของ ณ วันที่
  final int day, daysInMonth;
  _Calc(this.r, this.m, this.day, this.daysInMonth);
  bool get monthDone => day >= daysInMonth;
  double get tMonth => r.target[m];
  double get aMonth => r.actual[m];
  double get forecast => monthDone ? aMonth : aMonth / day * daysInMonth;
  double? get perDay => monthDone || tMonth <= aMonth ? null : (tMonth - aMonth) / (daysInMonth - day);
  double get tYtd => _sum(r.target, m) + tMonth * day / daysInMonth;
  double get aYtd => _sum(r.actual, m + 1);
  double get tYear => _sum(r.target);
  double get prevYtd => _sum(r.prevUpto, m + 1);
  double? get growth => prevYtd.abs() < 0.005 ? null : (aYtd - prevYtd) / prevYtd.abs() * 100;
}

class SoSalesTargetReportScreen extends StatefulWidget {
  const SoSalesTargetReportScreen({super.key});
  @override
  State<SoSalesTargetReportScreen> createState() => _State();
}

class _State extends State<SoSalesTargetReportScreen> {
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;

  int _year = DateTime.now().year;
  DateTime _asOf = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);
  String _dim = 'salesperson', _sort = 'code';

  List<_R> _rows = [];
  int _runYear = DateTime.now().year;
  DateTime _runAsOf = DateTime.now();
  String _runDim = 'salesperson', _runCond = '';
  bool _hasTargets = false, _hier = false, _bySp = false;
  String? _chartRk = '__total';
  int _version = 0;
  List<_Calc?> _shown = [];

  @override
  void initState() {
    super.initState();
    _load();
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

  void _setYear(int y) => setState(() {
        _year = y;
        final n = DateTime.now();
        _asOf = y == n.year ? DateTime(n.year, n.month, n.day) : DateTime(y, 12, 31);
      });

  Future<void> _generate() async {
    final e = _isEnglish;
    setState(() => _generating = true);
    try {
      final j = await soGet('sales_target_report', {'year': '$_year', 'dim': _dim, 'as_of': arYmd.format(_asOf)});
      List<double> l(Object? v) => [for (final x in (v as List? ?? List.filled(12, 0))) arNum(x)];
      final hier = j['hierarchical'] == true;
      final rows = <_R>[];
      for (final x in (j['rows'] as List? ?? const [])) {
        final r = Map<String, dynamic>.from(x as Map);
        rows.add(_R(r['rk']?.toString(), _label(r, hier, e), r['has_target'] == true, l(r['target']), l(r['actual']), l(r['prev_upto'])));
      }
      if (!mounted) return;
      final asOf = DateTime.tryParse('${j['as_of']}') ?? _asOf;
      setState(() {
        _rows = rows;
        _hier = hier;
        _hasTargets = j['has_targets'] == true;
        _bySp = j['by_salesperson'] == true;
        _runYear = _year;
        _runAsOf = asOf;
        _runDim = _dim;
        _chartRk = '__total';
        _generated = true;
        _runCond = [
          '${e ? 'Year' : 'ปี'} ${e ? _year : _year + 543}',
          '${e ? 'as of' : 'ณ วันที่'} ${_ymd(asOf, e)}',
          '${e ? 'Targets by' : 'เป้าตาม'}: ${salesTargetDimName(_dim, e)}',
        ].join('  |  ');
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  bool _isEnglish = false;

  String _label(Map<String, dynamic> r, bool hier, bool e) {
    if (r['rk'] == null) return e ? '(not specified)' : '(ไม่ระบุ)';
    if (r['rk'] == 'all') return e ? 'Whole company' : 'ทั้งบริษัท';
    final code = '${r['code'] ?? ''}'.trim();
    final th = '${r['name'] ?? ''}'.trim(), en = '${r['name_en'] ?? ''}'.trim();
    final name = e && en.isNotEmpty ? en : th;
    final s = code.isEmpty ? name : (name.isEmpty || name == code ? code : '$code  $name');
    final lv = (r['level'] as num?)?.toInt() ?? 0;
    return hier && lv > 0 ? '${'    ' * lv}$s' : s;
  }

  Widget _periodCard(bool e) {
    final n = DateTime.now();
    final presets = <(String, DateTime)>[
      if (_year == n.year) (e ? 'Today' : 'วันนี้', DateTime(n.year, n.month, n.day)),
      if (_year == n.year && n.month > 1) (e ? 'End of last month' : 'สิ้นเดือนก่อน', DateTime(n.year, n.month, 0)),
      (e ? 'Whole year' : 'ทั้งปี', DateTime(_year, 12, 31)),
    ];
    return ReportFilterCard(no: 1, title: e ? 'Year and date' : 'ปีและวันที่', color: ImKit.gDoc, children: [
      Row(children: [
        IconButton(tooltip: e ? 'Previous year' : 'ปีก่อน', onPressed: () => _setYear(_year - 1), icon: const Icon(Icons.chevron_left)),
        Text('${e ? 'Year' : 'ปี'} ${e ? _year : _year + 543}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
        IconButton(tooltip: e ? 'Next year' : 'ปีถัดไป', onPressed: () => _setYear(_year + 1), icon: const Icon(Icons.chevron_right)),
      ]),
      KeyedSubtree(
        key: ValueKey('asof${_asOf.toIso8601String()}'),
        child: ArDateField(e ? 'Sales up to' : 'ยอดขายถึงวันที่', _asOf, (d) {
          if (d == null) return;
          setState(() => _asOf = d.year == _year ? d : (d.year > _year ? DateTime(_year, 12, 31) : DateTime(_year, 1, 1)));
        }),
      ),
      Wrap(spacing: 4, runSpacing: 4, children: [
        for (final p in presets) ReportChip(p.$1, _asOf == p.$2, () => setState(() => _asOf = p.$2)),
      ]),
      Text(e ? 'The month of this date is "this month"; earlier months count in full.' : 'เดือนของวันที่นี้คือ "เดือนนี้" เดือนก่อนหน้านับเต็มเดือน', style: const TextStyle(fontSize: 11.5, color: ImKit.ink2)),
    ]);
  }

  List<Widget> _filters(bool e) => [
        _periodCard(e),
        ReportFilterCard(no: 2, title: e ? 'Compare targets by' : 'เทียบเป้าตาม', color: ImKit.gMore, children: [
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final d in salesTargetDims) ReportChip(salesTargetDimName(d, e), _dim == d, () => setState(() => _dim = d)),
          ]),
          Text(e ? 'Targets are set in the Sales Targets menu. Actual = net sales excluding VAT.' : 'ตั้งเป้าที่เมนูตั้งเป้าการขาย · ยอดจริง = ยอดขายสุทธิไม่รวม VAT', style: const TextStyle(fontSize: 11.5, color: ImKit.ink2)),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Sales vs Target' : 'ยอดขายเทียบเป้า'));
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
                  body: !_generated ? Center(child: Text(e ? 'Choose conditions and press Generate' : 'เลือกเงื่อนไขแล้วกด "ประมวลผล"', style: const TextStyle(color: ImKit.ink2))) : _result(e, title, menu?.canPrint ?? true, menu?.canExport ?? true),
                ),
    );
  }

  void _set(VoidCallback f) => setState(() {
        f();
        _version++;
      });

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final base = ArFilter.baseCurrency;
    final m = _runAsOf.month - 1, day = _runAsOf.day, dim = DateTime(_runAsOf.year, _runAsOf.month + 1, 0).day;
    final calcs = [for (final r in _rows) _Calc(r, m, day, dim)];
    List<double> colSum(List<double> Function(_R) f) {
      final out = List<double>.filled(12, 0);
      for (final r in _rows) {
        final v = f(r);
        for (var i = 0; i < 12; i++) {
          out[i] += v[i];
        }
      }
      return out;
    }

    final totR = _R('__total', e ? 'Grand total' : 'รวมทั้งสิ้น', _hasTargets, colSum((r) => r.target), colSum((r) => r.actual), colSum((r) => r.prevUpto));
    final tot = _Calc(totR, m, day, dim);
    final lines = [...calcs];
    lines.sort((a, b) => switch (_sort) {
          'pct' => (_pct(a.aYtd, a.tYtd) ?? 1e9).compareTo(_pct(b.aYtd, b.tYtd) ?? 1e9),
          'actual' => b.aYtd.compareTo(a.aYtd),
          'growth' => (a.growth ?? 1e9).compareTo(b.growth ?? 1e9),
          _ => 0, // ลำดับจาก backend (ตามรหัส/ลำดับชั้น)
        });
    if (_sort == 'code') lines.setAll(0, calcs);

    final mName = e ? _enMonths[m] : _thMonths[m];
    final py = e ? _runYear - 1 : _runYear + 542;
    final cols = [
      ArCol(salesTargetDimName(_runDim, e), 7),
      ArCol('${e ? 'Target' : 'เป้า'} $mName', 2.6, fmt: ArFmt.money),
      ArCol('${e ? 'Actual' : 'ยอดจริง'} $mName', 2.6, fmt: ArFmt.money),
      ArCol('% $mName', 1.6, fmt: ArFmt.pct),
      ArCol(e ? 'Month-end forecast' : 'คาดการณ์สิ้นเดือน', 2.6, fmt: ArFmt.money),
      ArCol(e ? '% forecast' : '% คาดการณ์', 1.6, fmt: ArFmt.pct),
      ArCol(e ? 'Needed per day' : 'ต้องขายอีก/วัน', 2.2, fmt: ArFmt.money),
      ArCol(e ? 'Target to date' : 'เป้าถึงวันที่', 2.8, fmt: ArFmt.money),
      ArCol(e ? 'Actual to date' : 'ยอดจริงสะสม', 2.8, fmt: ArFmt.money),
      ArCol(e ? '% to date' : '% สะสม', 1.6, fmt: ArFmt.pct),
      ArCol(e ? 'Full-year target' : 'เป้าทั้งปี', 2.8, fmt: ArFmt.money),
      ArCol(e ? '% of year' : '% ของทั้งปี', 1.6, fmt: ArFmt.pct),
      ArCol('${e ? 'Same period' : 'ช่วงเดียวกันปี'} $py', 2.8, fmt: ArFmt.money),
      ArCol(e ? 'Growth %' : '% เติบโต', 1.6, fmt: ArFmt.pct),
    ];
    const pctCols = {3, 5, 9};
    List<Object?> cellsOf(_Calc c) {
      final noT = !c.r.hasTarget && c.r.rk != '__total';
      return [
        c.r.label + (noT ? (e ? '  (no target)' : '  (ไม่มีเป้า)') : ''),
        c.tMonth,
        c.aMonth,
        _pct(c.aMonth, c.tMonth),
        c.forecast,
        _pct(c.forecast, c.tMonth),
        c.perDay,
        c.tYtd,
        c.aYtd,
        _pct(c.aYtd, c.tYtd),
        c.tYear,
        _pct(c.aYtd, c.tYear),
        c.prevYtd,
        c.growth,
      ];
    }

    final rows = <ArRow>[
      for (final c in lines) ArRow(ArRowKind.detail, cellsOf(c), customerCode: 'K:${c.r.rk ?? ''}', customerName: c.r.label, color: !c.r.hasTarget ? ImKit.ink3 : null),
      if (lines.isNotEmpty) ArRow(ArRowKind.total, cellsOf(tot)),
    ];
    _shown = [...lines, if (lines.isNotEmpty) tot];
    final below = calcs.where((c) => c.r.hasTarget && (_pct(c.aYtd, c.tYtd) ?? 100) < 80).length;
    final withT = calcs.where((c) => c.r.hasTarget).length;
    String p0(double? v) => v == null ? '-' : '${v.toStringAsFixed(1)}%';

    final kpis = [
      ImKpi('${e ? 'This month' : 'เดือนนี้'} ($mName)', p0(_pct(tot.aMonth, tot.tMonth)), '${arMoney.format(tot.aMonth)} / ${arMoney.format(tot.tMonth)} $base'),
      ImKpi(e ? 'Month-end forecast' : 'คาดการณ์สิ้นเดือน', p0(_pct(tot.forecast, tot.tMonth)),
          tot.monthDone ? (e ? 'month complete' : 'ครบเดือนแล้ว') : '${arMoney.format(tot.forecast)} · ${e ? 'day' : 'วันที่'} $day/$dim',
          warn: (_pct(tot.forecast, tot.tMonth) ?? 100) < 100),
      ImKpi(e ? 'To date' : 'สะสมถึงวันที่', p0(_pct(tot.aYtd, tot.tYtd)), '${arMoney.format(tot.aYtd)} / ${arMoney.format(tot.tYtd)}'),
      ImKpi(e ? 'Full-year target' : 'เป้าทั้งปี', arMoney.format(tot.tYear), '${e ? 'achieved' : 'ทำได้แล้ว'} ${p0(_pct(tot.aYtd, tot.tYear))}'),
      ImKpi('${e ? 'vs same period' : 'เทียบช่วงเดียวกันปี'} $py', p0(tot.growth), arMoney.format(tot.prevYtd)),
      ImKpi(e ? 'Below 80% to date' : 'ต่ำกว่า 80% (สะสม)', '$below / $withT', e ? 'rows with a target' : 'แถวที่มีเป้า', warn: below > 0),
    ];

    final chartC = _shown.whereType<_Calc>().firstWhere((c) => c.r.rk == _chartRk, orElse: () => tot);
    return ArReportResult(
      key: const ValueKey('sosalestarget'),
      kpis: kpis,
      cols: cols,
      rows: rows,
      title: title,
      fileTh: 'ยอดขายเทียบเป้า',
      fileEn: 'SalesVsTarget',
      condition: _runCond,
      summary: [
        '${e ? 'target to date' : 'เป้าถึงวันที่'} ${arMoney.format(tot.tYtd)}',
        '${e ? 'actual' : 'ยอดจริง'} ${arMoney.format(tot.aYtd)}',
        p0(_pct(tot.aYtd, tot.tYtd)),
        e ? 'net sales excl. VAT' : 'ยอดขายสุทธิไม่รวม VAT',
        if (_bySp) e ? 'split by salesperson share' : 'แบ่งยอดตามสัดส่วนพนักงานขาย',
        if (_hier) e ? 'sub-levels count toward the nearest level with a target' : 'ยอดรหัสย่อยนับเข้ารหัสแม่ที่ใกล้ที่สุดที่มีเป้า',
      ].join(' · '),
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      toolbar: _toolbar(e, chartC),
      emptyText: e ? 'No targets or sales for this year' : 'ไม่มีเป้าหรือยอดขายในปีนี้',
      cellBg: (ri, ci) {
        if (!pctCols.contains(ci) || ri >= _shown.length || _shown[ri] == null) return null;
        final c = _shown[ri]!;
        final v = switch (ci) { 3 => _pct(c.aMonth, c.tMonth), 5 => _pct(c.forecast, c.tMonth), _ => _pct(c.aYtd, c.tYtd) };
        if (v == null) return null;
        return v < 80 ? _lowBg : (v >= 100 ? _hitBg : null);
      },
      onCell: (ri, ci) {
        if (ri < _shown.length && _shown[ri] != null) setState(() => _chartRk = _shown[ri]!.r.rk);
      },
      onCustomer: (code, name) {
        final c = lines.where((x) => 'K:${x.r.rk ?? ''}' == code).firstOrNull;
        if (c != null) setState(() => _chartRk = c.r.rk);
      },
    );
  }

  Widget _toolbar(bool e, _Calc chart) {
    const label = TextStyle(fontSize: 12.5, color: ImKit.ink2);
    Widget legendBox(Color c, String t, {bool line = false}) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 12, height: line ? 3 : 12, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(line ? 1 : 3))),
          const SizedBox(width: 4),
          Text(t, style: const TextStyle(fontSize: 12, color: ImKit.ink2)),
        ]);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (!_hasTargets)
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: ImKit.goldSoft, borderRadius: BorderRadius.circular(8)),
          child: Text(
              e
                  ? 'No targets by ${salesTargetDimName(_runDim, e).toLowerCase()} for $_runYear. Set them in the Sales Targets menu; actual sales are shown below.'
                  : 'ยังไม่ได้ตั้งเป้าตาม${salesTargetDimName(_runDim, e)}ของปี ${_runYear + 543} ตั้งได้ที่เมนูตั้งเป้าการขาย ด้านล่างแสดงยอดจริงอย่างเดียว',
              style: const TextStyle(fontSize: 12.5, color: ImKit.amber)),
        ),
      Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(color: Colors.white, border: Border.all(color: ImKit.line), borderRadius: BorderRadius.circular(8)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(spacing: 14, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(chart.r.label.trim(), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            legendBox(_actColor, e ? 'Actual' : 'ยอดจริง'),
            legendBox(_tgtColor, e ? 'Target' : 'เป้า', line: true),
            Text(e ? 'click a row to chart it' : 'กดแถวในตารางเพื่อดูกราฟของแถวนั้น', style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
          ]),
          const SizedBox(height: 6),
          _TargetBars(c: chart, isEnglish: e, year: _runYear),
        ]),
      ),
      Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text(e ? 'Sort:' : 'เรียง:', style: label),
        for (final s in const ['code', 'pct', 'actual', 'growth'])
          ReportChip(
              switch (s) {
                'pct' => e ? 'Lowest % to date' : '% สะสมน้อยไปมาก',
                'actual' => e ? 'Actual to date' : 'ยอดจริงมากไปน้อย',
                'growth' => e ? 'Lowest growth' : 'เติบโตน้อยไปมาก',
                _ => e ? 'By code' : 'ตามรหัส',
              },
              _sort == s,
              () => _set(() => _sort = s)),
        const SizedBox(width: 12),
        legendBox(_lowBg, e ? 'below 80%' : 'ต่ำกว่า 80%'),
        legendBox(_hitBg, e ? '100% or more' : 'ถึงเป้า 100% ขึ้นไป'),
      ]),
    ]);
  }
}

/// แท่งรายเดือน = ยอดจริง, ขีดแนวนอน = เป้า · เดือนหลังวันที่ประมวลผลแสดงเฉพาะเป้า · ชี้เพื่อดูตัวเลข
class _TargetBars extends StatelessWidget {
  final _Calc c;
  final bool isEnglish;
  final int year;
  const _TargetBars({required this.c, required this.isEnglish, required this.year});

  @override
  Widget build(BuildContext context) {
    final e = isEnglish;
    final t = c.r.target, a = c.r.actual;
    final maxV = [for (var i = 0; i < 12; i++) ...[t[i], a[i]]].fold<double>(0, (x, y) => y > x ? y : x);
    const h = 96.0;
    double hy(double v) => maxV <= 0 || v <= 0 ? 0 : (v / maxV * h).clamp(2.0, h);
    return Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
      for (var i = 0; i < 12; i++)
        Expanded(
          child: Tooltip(
            message: [
              '${e ? _enMonths[i] : _thMonths[i]} ${e ? year : year + 543}',
              '${e ? 'Target' : 'เป้า'}: ${arMoney.format(t[i])}',
              if (i <= c.m) '${e ? 'Actual' : 'ยอดจริง'}: ${arMoney.format(a[i])}${t[i] > 0 ? '  (${(a[i] / t[i] * 100).toStringAsFixed(1)}%)' : ''}',
              if (i == c.m && !c.monthDone) '${e ? 'Forecast' : 'คาดการณ์'}: ${arMoney.format(c.forecast)}',
            ].join('\n'),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                SizedBox(
                  height: h,
                  child: Stack(alignment: Alignment.bottomCenter, clipBehavior: Clip.none, children: [
                    if (i <= c.m)
                      Container(
                        height: hy(a[i]),
                        decoration: const BoxDecoration(color: _actColor, borderRadius: BorderRadius.vertical(top: Radius.circular(4))),
                      ),
                    if (t[i] > 0)
                      Positioned(
                        left: -3,
                        right: -3,
                        bottom: hy(t[i]) - 1.5,
                        child: Container(height: 3, decoration: BoxDecoration(color: _tgtColor, borderRadius: BorderRadius.circular(1.5))),
                      ),
                  ]),
                ),
                Container(height: 1, color: ImKit.ink3),
                const SizedBox(height: 3),
                Text(e ? _enMonths[i] : _thMonths[i],
                    textAlign: TextAlign.center,
                    maxLines: 1, overflow: TextOverflow.clip, style: TextStyle(fontSize: 10.5, color: i == c.m ? ImKit.ink2 : ImKit.ink3, fontWeight: i == c.m ? FontWeight.w700 : null)),
              ]),
            ),
          ),
        ),
    ]);
  }
}

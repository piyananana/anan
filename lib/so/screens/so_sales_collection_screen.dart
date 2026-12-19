// lib/so/screens/so_sales_collection_screen.dart — ยอดขายเทียบการเก็บเงิน บนชุดรายงานกลาง
// (user 2026-12-19 — ข้อเสนอรายงานวิเคราะห์การขาย ระยะ 2 รายงานที่ 7)
//   คำถาม: ขายได้แล้วเก็บเงินได้เร็วแค่ไหน ลูกค้าหรือพนักงานคนใดเก็บช้า
//   ใช้เอกสาร AR ยอดรวม VAT เงินบาท (การเก็บเงินตัดกับใบแจ้งหนี้)
//   ซ้าย: ช่วงเวลา · ลูกค้า/พนักงานขาย · ประเภทธุรกิจ/เขตการขาย · แถวตาม · เงื่อนไขที่บันทึกไว้
//   ขวา: การ์ดสรุป + กราฟแท่งคู่รายเดือน (ยอดขาย / รับชำระ) + ตาราง
//     ยอดขาย = ใบแจ้งหนี้/เพิ่มหนี้ในช่วง · เก็บได้แล้ว = รับชำระถึงวันสิ้นสุดของใบในช่วง (+ มัดจำที่หัก)
//     รับชำระในช่วง = ใบรับชำระในช่วง (ตัดใบแจ้งหนี้วันที่ใดก็ได้) → ระยะเก็บเงินเฉลี่ย / % ตรงเวลา / ช้ากว่ากำหนดเฉลี่ย (ถ่วงยอด)
//     ค้างชำระ / เกินกำหนด / เกิน 90 วัน = ณ วันสิ้นสุด · DSO = ค้างชำระ ÷ ยอดขาย × จำนวนวันของช่วง
//   ระยะเก็บเงินเฉลี่ยและ DSO ระบายสีเมื่อสูงกว่าค่ารวม 1.5 เท่าขึ้นไป · กดแถว = ใบแจ้งหนี้ในช่วงพร้อมยอดรับ/คงเหลือ
//   backend: GET /so/sales_collection (+ /invoices)
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../ar/widgets/ar_report_kit.dart';
import '../../cd/services/cd_business_type_service.dart';
import '../../cd/services/cd_sales_territory_service.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../im/widgets/im_report_kit.dart';
import '../../sa/models/sa_company.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../widgets/so_report_kit.dart';
import '../widgets/so_sales_lines_dialog.dart';

const _rowDims = ['customer', 'salesperson', 'territory', 'customer_group', 'business_type', 'branch', 'month'];
const _thMonths = ['ม.ค.', 'ก.พ.', 'มี.ค.', 'เม.ย.', 'พ.ค.', 'มิ.ย.', 'ก.ค.', 'ส.ค.', 'ก.ย.', 'ต.ค.', 'พ.ย.', 'ธ.ค.'];
const _enMonths = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _highBg = Color(0xFFFFF1D6);
// สีตามลำดับคงที่ (ตรวจด้วย validate_palette แล้ว) — มีคำอธิบายสี + ตัวเลขในตาราง/tooltip เสมอ
const _billColor = Color(0xFF2A78D6), _collColor = Color(0xFFE4A32B);

String _ymd(DateTime d, bool e) => e ? arDmy.format(d) : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year + 543}';

class _R {
  final Map<String, dynamic> r;
  final String label;
  final int periodDays;
  _R(this.r, this.label, this.periodDays);
  String? get rk => r['rk']?.toString();
  double get billed => arNum(r['billed']);
  double get deposit => arNum(r['deposit']);
  double get paidEnd => arNum(r['paid_end']);
  double get collected => arNum(r['collected']);
  double get outstanding => arNum(r['outstanding']);
  double get overdue => arNum(r['overdue']);
  double get over90 => arNum(r['over90']);
  bool get hasOpen => r['outstanding'] != null;
  int get invCount => arNum(r['inv_count']).toInt();
  int get receipts => arNum(r['receipts']).toInt();
  double? get paidPct => billed.abs() < 0.005 ? null : (paidEnd + deposit) / billed * 100;
  double? get avgDays => collected.abs() < 0.005 ? null : arNum(r['days_amt']) / collected;
  double? get avgLate => collected.abs() < 0.005 ? null : arNum(r['late_amt']) / collected;
  double? get ontimePct => collected.abs() < 0.005 ? null : arNum(r['ontime']) / collected * 100;
  double? get dso => !hasOpen || billed.abs() < 0.005 ? null : outstanding / billed * periodDays;
}

class SoSalesCollectionScreen extends StatefulWidget {
  const SoSalesCollectionScreen({super.key});
  @override
  State<SoSalesCollectionScreen> createState() => _State();
}

class _State extends State<SoSalesCollectionScreen> {
  final _ar = ArFilter();
  final Set<int> _bt = {}, _tr = {};
  static List<ArLookup> _btList = [], _trList = [];
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  DateTime _from = DateTime(DateTime.now().year, 1, 1), _to = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);
  String _rowDim = 'customer', _sort = 'overdue', _show = 'all';

  List<Map<String, dynamic>> _rows = [], _months = [];
  DateTime _runFrom = DateTime.now(), _runTo = DateTime.now();
  String _runRow = 'customer', _runCond = '';
  Map<String, String> _runParams = {};
  bool _bySp = false;
  int _version = 0;
  List<_R?> _shown = [];

  int get _periodDays => _runTo.difference(_runFrom).inDays + 1;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _ar.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      _userName = (await AuthService().getAuthHeader())['UserName'] ?? '';
      _company = await CompanyService().fetchCompany();
      await ArFilter.loadLookups();
      if (_btList.isEmpty) {
        try {
          _btList = [
            for (final b in await BusinessTypeService().fetchRows())
              if (b.id != null) ArLookup(b.id!, b.businessTypeCode, b.businessTypeNameThai, b.businessTypeNameEng)
          ];
        } catch (_) {}
      }
      if (_trList.isEmpty) {
        try {
          _trList = [
            for (final t in await SalesTerritoryService().fetchRows())
              if (t.id != null) ArLookup(t.id!, t.territoryCode, t.territoryNameThai, t.territoryNameEng ?? '')
          ];
        } catch (_) {}
      }
    } catch (ex) {
      _error = ex.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _loading = false);
  }

  Map<String, String> _params() => {
        ..._ar.params(),
        if (_bt.isNotEmpty) 'business_type_ids': _bt.join(','),
        if (_tr.isNotEmpty) 'territory_ids': _tr.join(','),
        'date_from': arYmd.format(_from),
        'date_to': arYmd.format(_to),
      };

  String _lookupLabel(String th, String en, List<ArLookup> list, Set<int> sel, bool e) => sel.isEmpty ? '' : '${e ? en : th}: ${list.where((x) => sel.contains(x.id)).map((x) => x.code).join(', ')}';

  Future<void> _generate() async {
    final e = _isEnglish;
    if (_to.isBefore(_from)) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'The start date is after the end date' : 'วันที่เริ่มต้องไม่เกินวันที่สิ้นสุด'), backgroundColor: Colors.red));
      return;
    }
    setState(() => _generating = true);
    try {
      final p = _params();
      List<Map<String, dynamic>> rowsOf(dynamic j) => [for (final x in (j['rows'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
      final res = await Future.wait([
        soGet('sales_collection', {...p, 'row_dim': _rowDim}),
        if (_rowDim != 'month') soGet('sales_collection', {...p, 'row_dim': 'month'}),
      ]);
      if (!mounted) return;
      setState(() {
        _rows = rowsOf(res[0]);
        _months = rowsOf(res.length > 1 ? res[1] : res[0]);
        _bySp = res[0]['by_salesperson'] == true;
        _runFrom = _from;
        _runTo = _to;
        _runRow = _rowDim;
        _runParams = p;
        _generated = true;
        _runCond = [
          '${e ? 'Date' : 'วันที่'} ${_ymd(_from, e)} - ${_ymd(_to, e)}',
          '${e ? 'Rows' : 'แถว'}: ${salesDimName(_rowDim, e)}',
          _ar.label(e, currency: true),
          _lookupLabel('ประเภทธุรกิจ', 'Business type', _btList, _bt, e),
          _lookupLabel('เขตการขาย', 'Territory', _trList, _tr, e),
        ].where((s) => s.isNotEmpty).join('  |  ');
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Map<String, dynamic> _presetNow() => {
        'ar': _ar.toPreset(),
        'bt': _bt.toList(),
        'tr': _tr.toList(),
        'r': _rowDim,
        's': _sort,
      };
  void _applyPreset(Map<String, dynamic> p) {
    Set<int> ints(Object? v) => {...((v as List?) ?? const []).map((x) => (x as num).toInt())};
    setState(() {
      if (p['ar'] is Map) _ar.applyPreset(Map<String, dynamic>.from(p['ar'] as Map));
      _bt
        ..clear()
        ..addAll(ints(p['bt']));
      _tr
        ..clear()
        ..addAll(ints(p['tr']));
      _rowDim = _rowDims.contains(p['r']) ? '${p['r']}' : 'customer';
      _sort = const ['overdue', 'dso', 'days', 'billed', 'code'].contains(p['s']) ? '${p['s']}' : 'overdue';
    });
    _generate();
  }

  Widget _chips(List<ArLookup> list, Set<int> sel, bool e) => list.isEmpty
      ? Text(e ? '(none set up)' : '(ยังไม่ได้ตั้งค่า)', style: const TextStyle(fontSize: 12, color: ImKit.ink3))
      : Wrap(spacing: 6, runSpacing: 6, children: [
          for (final x in list) ReportChip(x.label(e), sel.contains(x.id), () => setState(() => sel.contains(x.id) ? sel.remove(x.id) : sel.add(x.id))),
        ]);

  Widget _periodCard(bool e) {
    final n = DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    final q = ((n.month - 1) ~/ 3) * 3 + 1;
    final presets = <(String, DateTime, DateTime)>[
      (e ? 'Year to date' : 'ต้นปีถึงวันนี้', DateTime(n.year, 1, 1), today),
      (e ? 'Month to date' : 'ต้นเดือนถึงวันนี้', DateTime(n.year, n.month, 1), today),
      (e ? 'Last month' : 'เดือนก่อน', DateTime(n.year, n.month - 1, 1), DateTime(n.year, n.month, 0)),
      (e ? 'This quarter' : 'ไตรมาสนี้', DateTime(n.year, q, 1), DateTime(n.year, q + 3, 0)),
      (e ? 'Last 12 months' : '12 เดือนล่าสุด', DateTime(n.year - 1, n.month, n.day + 1), today),
      (e ? 'Last full year' : 'ทั้งปีก่อน', DateTime(n.year - 1, 1, 1), DateTime(n.year - 1, 12, 31)),
    ];
    return ReportFilterCard(no: 1, title: e ? 'Period' : 'ช่วงเวลา', color: ImKit.gDoc, children: [
      ReportLabel(e ? 'Invoice / receipt date · balances as of the end date' : 'วันที่ใบแจ้งหนี้ / ใบรับชำระ · ยอดค้าง ณ วันสิ้นสุด'),
      Row(children: [
        Expanded(child: ArDateField(e ? 'From' : 'ตั้งแต่', _from, (d) => setState(() => _from = d ?? _from))),
        const SizedBox(width: 6),
        Expanded(child: ArDateField(e ? 'To' : 'ถึง', _to, (d) => setState(() => _to = d ?? _to))),
      ]),
      Wrap(spacing: 4, runSpacing: 4, children: [
        for (final p in presets)
          ReportChip(
              p.$1,
              _from == p.$2 && _to == p.$3,
              () => setState(() {
                    _from = p.$2;
                    _to = p.$3;
                  })),
      ]),
    ]);
  }

  List<Widget> _filters(bool e) => [
        _periodCard(e),
        ArFilterCard(filter: _ar, no: 2, isEnglish: e, onChanged: () => setState(() {}), salespersonLabel: e ? 'Salesperson (by share of the invoice)' : 'พนักงานขาย (ตามสัดส่วนในใบแจ้งหนี้)'),
        ReportFilterCard(no: 3, title: e ? 'Customer classification' : 'จำแนกลูกค้า', color: ImKit.gParty, children: [
          ReportLabel(e ? 'Business type' : 'ประเภทธุรกิจ'),
          _chips(_btList, _bt, e),
          ReportLabel(e ? 'Sales territory (includes sub-territories)' : 'เขตการขาย (รวมเขตย่อย)'),
          _chips(_trList, _tr, e),
        ]),
        ReportFilterCard(no: 4, title: e ? 'Layout' : 'รูปแบบ', color: ImKit.gMore, children: [
          ReportLabel(e ? 'Rows by' : 'แถวตาม'),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final d in _rowDims) ReportChip(salesDimName(d, e), _rowDim == d, () => setState(() => _rowDim = d)),
          ]),
          Text(e ? 'Amounts include VAT, in base currency' : 'ยอดเงินรวม VAT เป็นสกุลเงินหลัก', style: const TextStyle(fontSize: 11.5, color: ImKit.ink2)),
        ]),
        ReportFilterCard(no: 5, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'so_sales_collection', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Sales vs Collections' : 'ยอดขายเทียบการเก็บเงิน'));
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

  String _rowLabel(Map<String, dynamic> r, bool e) {
    if (r['rk'] == null) return e ? '(not specified)' : '(ไม่ระบุ)';
    if (_runRow == 'month') {
      final s = '${r['rk']}';
      final y = int.tryParse(s.substring(0, 4)) ?? 0, m = int.tryParse(s.substring(5, 7)) ?? 1;
      return '${e ? _enMonths[m - 1] : _thMonths[m - 1]} ${e ? y : y + 543}';
    }
    final code = '${r['rcode'] ?? ''}'.trim();
    final th = '${r['rname'] ?? ''}'.trim(), en = '${r['rname_en'] ?? ''}'.trim();
    final name = e && en.isNotEmpty ? en : th;
    return code.isEmpty ? name : (name.isEmpty || name == code ? code : '$code  $name');
  }

  void _set(VoidCallback f) => setState(() {
        f();
        _version++;
      });

  Widget _toolbar(bool e, List<String> mLabels, List<_R?> mRows, int withOpen, int all) {
    const label = TextStyle(fontSize: 12.5, color: ImKit.ink2);
    Widget legend(Color c, String t) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 12, height: 12, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3))),
          const SizedBox(width: 4),
          Text(t, style: const TextStyle(fontSize: 12, color: ImKit.ink2)),
        ]);
    final any = mRows.any((r) => r != null && (r.billed.abs() >= 0.005 || r.collected.abs() >= 0.005));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (mLabels.length > 1 && mLabels.length <= 24 && any)
        Container(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
          margin: const EdgeInsets.only(bottom: 8),
          decoration: BoxDecoration(color: Colors.white, border: Border.all(color: ImKit.line), borderRadius: BorderRadius.circular(8)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Wrap(spacing: 14, runSpacing: 4, children: [
              legend(_billColor, e ? 'Sales (invoices)' : 'ยอดขาย (ใบแจ้งหนี้)'),
              legend(_collColor, e ? 'Collected (receipts)' : 'รับชำระ (ใบรับชำระ)'),
            ]),
            const SizedBox(height: 6),
            _PairBars(labels: mLabels, rows: mRows, isEnglish: e),
          ]),
        ),
      Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text(e ? 'Sort:' : 'เรียง:', style: label),
        for (final s in const ['overdue', 'dso', 'days', 'billed', 'code'])
          ReportChip(
              switch (s) {
                'dso' => e ? 'Highest DSO' : 'DSO มากไปน้อย',
                'days' => e ? 'Slowest to pay' : 'เก็บเงินช้าสุด',
                'billed' => e ? 'Sales' : 'ยอดขายมากไปน้อย',
                'code' => e ? 'By code' : 'ตามรหัส',
                _ => e ? 'Most overdue' : 'เกินกำหนดมากไปน้อย',
              },
              _sort == s,
              () => _set(() => _sort = s)),
        if (_runRow != 'month') ...[
          const SizedBox(width: 12),
          Text(e ? 'Show:' : 'แสดง:', style: label),
          ReportChip('${e ? 'All' : 'ทั้งหมด'} ($all)', _show == 'all', () => _set(() => _show = 'all')),
          ReportChip('${e ? 'With balance due' : 'มียอดค้างชำระ'} ($withOpen)', _show == 'open', () => _set(() => _show = 'open')),
        ],
        const SizedBox(width: 12),
        legend(_highBg, e ? 'days / DSO at least 1.5x the overall figure' : 'วัน / DSO สูงกว่าค่ารวม 1.5 เท่าขึ้นไป'),
      ]),
    ]);
  }

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final base = ArFilter.baseCurrency;
    final pd = _periodDays;
    final all = [
      for (final r in _rows)
        if (r['g_row'] == 0) _R(r, _rowLabel(r, e), pd)
    ];
    final tm = _rows.firstWhere((r) => r['g_row'] == 1, orElse: () => const {});
    final tot = _R(tm, e ? 'Grand total' : 'รวมทั้งสิ้น', pd);
    final withOpen = all.where((r) => r.outstanding > 0.005).length;
    final lines = _show == 'open' && _runRow != 'month' ? all.where((r) => r.outstanding > 0.005).toList() : [...all];
    lines.sort((a, b) => switch (_sort) {
          'dso' => (b.dso ?? -1).compareTo(a.dso ?? -1),
          'days' => (b.avgDays ?? -1).compareTo(a.avgDays ?? -1),
          'billed' => b.billed.compareTo(a.billed),
          'code' => _runRow == 'month' ? (a.rk ?? '').compareTo(b.rk ?? '') : a.label.compareTo(b.label),
          _ => _runRow == 'month' ? (a.rk ?? '').compareTo(b.rk ?? '') : b.overdue.compareTo(a.overdue),
        });

    // รายเดือน
    final months = <DateTime>[];
    for (var d = DateTime(_runFrom.year, _runFrom.month, 1); !d.isAfter(_runTo); d = DateTime(d.year, d.month + 1, 1)) {
      months.add(d);
    }
    String ym(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}';
    final mm = {for (final r in _months) if (r['g_row'] == 0) '${r['rk']}': r};
    final multiYear = _runFrom.year != _runTo.year;
    final mLabels = [for (final d in months) '${e ? _enMonths[d.month - 1] : _thMonths[d.month - 1]}${multiYear ? ' ${(e ? d.year : d.year + 543) % 100}' : ''}'];
    final mRows = [for (var i = 0; i < months.length; i++) mm[ym(months[i])] == null ? null : _R(mm[ym(months[i])]!, mLabels[i], pd)];

    final cols = [
      ArCol(salesDimName(_runRow, e), 8),
      ArCol(e ? 'Sales incl. VAT' : 'ยอดขาย (รวม VAT)', 3, fmt: ArFmt.money),
      ArCol(e ? 'Deposit deducted' : 'หักมัดจำ', 2.4, fmt: ArFmt.money),
      ArCol(e ? 'Collected by end date' : 'เก็บได้แล้ว', 3, fmt: ArFmt.money),
      ArCol(e ? '% collected' : '% เก็บได้', 1.8, fmt: ArFmt.pct),
      ArCol(e ? 'Receipts in period' : 'รับชำระในช่วง', 3, fmt: ArFmt.money),
      ArCol(e ? 'Avg days to collect' : 'เก็บเงินเฉลี่ย (วัน)', 2.2, fmt: ArFmt.qty, blankZero: false),
      ArCol(e ? '% on time' : '% ตรงเวลา', 1.8, fmt: ArFmt.pct),
      ArCol(e ? 'Avg days late' : 'ช้ากว่ากำหนด (วัน)', 2.2, fmt: ArFmt.qty, blankZero: false),
      ArCol(e ? 'Balance at end date' : 'ค้างชำระ ณ วันสิ้นสุด', 3, fmt: ArFmt.money),
      ArCol(e ? 'Overdue' : 'เกินกำหนด', 2.8, fmt: ArFmt.money),
      ArCol(e ? 'Over 90 days' : 'เกิน 90 วัน', 2.6, fmt: ArFmt.money),
      ArCol('DSO (${e ? 'days' : 'วัน'})', 1.8, fmt: ArFmt.qty, blankZero: false),
    ];
    const daysCol = 6, dsoCol = 12;
    double? r1(double? v) => v == null ? null : (v * 10).roundToDouble() / 10;
    List<Object?> cellsOf(_R r) => [
          r.label,
          r.billed,
          r.deposit,
          r.paidEnd,
          r.paidPct,
          r.collected,
          r1(r.avgDays),
          r.ontimePct,
          r1(r.avgLate),
          r.hasOpen ? r.outstanding : null,
          r.hasOpen ? r.overdue : null,
          r.hasOpen ? r.over90 : null,
          r1(r.dso),
        ];
    final rows = <ArRow>[
      for (final r in lines) ArRow(ArRowKind.detail, cellsOf(r), customerCode: 'K:${r.rk ?? ''}', customerName: r.label, color: r.over90 > 0.005 ? ImKit.red : null),
      if (lines.isNotEmpty) ArRow(ArRowKind.total, cellsOf(tot)),
    ];
    _shown = [...lines, if (lines.isNotEmpty) null];
    final avgDays = tot.avgDays, dso = tot.dso;
    String d1(double? v) => v == null ? '-' : v.toStringAsFixed(1);
    final daysTxt = e ? 'days' : 'วัน';

    final kpis = [
      ImKpi(e ? 'Sales incl. VAT' : 'ยอดขาย (รวม VAT)', '${arMoney.format(tot.billed)} $base', '${tot.invCount} ${e ? 'invoices / debit notes' : 'ใบแจ้งหนี้/เพิ่มหนี้'}'),
      ImKpi(e ? 'Receipts in period' : 'รับชำระในช่วง', arMoney.format(tot.collected), '${tot.receipts} ${e ? 'receipts' : 'ใบรับชำระ'}'),
      ImKpi(e ? 'Period sales collected' : 'ยอดขายในช่วงที่เก็บได้แล้ว', tot.paidPct == null ? '-' : '${tot.paidPct!.toStringAsFixed(1)}%',
          '${arMoney.format(tot.paidEnd + tot.deposit)} ${e ? 'incl. deposits' : 'รวมมัดจำ'}'),
      ImKpi(e ? 'Avg days to collect' : 'ระยะเก็บเงินเฉลี่ย', '${d1(avgDays)} $daysTxt',
          tot.ontimePct == null ? '' : '${tot.ontimePct!.toStringAsFixed(0)}% ${e ? 'paid on time' : 'ชำระตรงเวลา'}'),
      ImKpi(e ? 'Balance at end date' : 'ค้างชำระ ณ วันสิ้นสุด', arMoney.format(tot.outstanding),
          '${e ? 'overdue' : 'เกินกำหนด'} ${arMoney.format(tot.overdue)} · ${e ? 'over 90 days' : 'เกิน 90 วัน'} ${arMoney.format(tot.over90)}', warn: tot.overdue > 0.005),
      ImKpi('DSO', '${d1(dso)} $daysTxt', e ? 'balance / sales x $pd days' : 'ค้างชำระ / ยอดขาย x $pd วัน'),
    ];

    return ArReportResult(
      key: const ValueKey('sosalescollection'),
      kpis: kpis,
      cols: cols,
      rows: rows,
      title: title,
      fileTh: 'ยอดขายเทียบการเก็บเงิน',
      fileEn: 'SalesVsCollections',
      condition: _runCond,
      summary: [
        '${e ? 'sales' : 'ยอดขาย'} ${arMoney.format(tot.billed)}',
        '${e ? 'collected' : 'รับชำระ'} ${arMoney.format(tot.collected)}',
        '${e ? 'balance' : 'ค้างชำระ'} ${arMoney.format(tot.outstanding)}',
        'DSO ${d1(dso)} $daysTxt',
        e ? 'amounts incl. VAT' : 'ยอดรวม VAT',
        if (_runRow == 'month') e ? 'balances shown in the total only' : 'ยอดค้างแสดงเฉพาะแถวรวม',
        if (_bySp) e ? 'split by salesperson share' : 'แบ่งยอดตามสัดส่วนพนักงานขาย',
      ].join(' · '),
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      toolbar: _toolbar(e, mLabels, mRows, withOpen, all.length),
      emptyText: e ? 'No invoices, receipts or balances match the conditions' : 'ไม่มีใบแจ้งหนี้ ใบรับชำระ หรือยอดค้างตามเงื่อนไข',
      cellBg: (ri, ci) {
        if ((ci != daysCol && ci != dsoCol) || ri >= _shown.length || _shown[ri] == null) return null;
        final ref = ci == daysCol ? avgDays : dso;
        final v = ci == daysCol ? _shown[ri]!.avgDays : _shown[ri]!.dso;
        if (ref == null || ref <= 0 || v == null) return null;
        return v >= ref * 1.5 ? _highBg : null;
      },
      onCell: (ri, ci) {
        if (ri < _shown.length && _shown[ri] != null) _drill(_shown[ri]!, e);
      },
      onCustomer: (code, name) {
        final r = lines.where((x) => 'K:${x.rk ?? ''}' == code).firstOrNull;
        if (r != null) _drill(r, e);
      },
    );
  }

  void _drill(_R r, bool e) => _showInvoices(
        params: {..._runParams, 'drill_dim': _runRow, 'drill_key': r.rk ?? ''},
        title: '${salesDimName(_runRow, e)}: ${r.label}  ·  ${e ? 'invoices' : 'ใบแจ้งหนี้'} ${_ymd(_runFrom, e)} - ${_ymd(_runTo, e)}',
        e: e,
      );

  /// ใบแจ้งหนี้ในช่วงของแถว พร้อมยอดรับ/คงเหลือ ณ วันสิ้นสุด — สูงสุด 2,000 ใบ
  Future<void> _showInvoices({required Map<String, String> params, required String title, required bool e}) async {
    List<Map<String, dynamic>>? lines;
    String? err;
    try {
      final j = await soGet('sales_collection/invoices', params);
      lines = [for (final x in (j as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
    } catch (ex) {
      err = ex.toString().replaceFirst('Exception: ', '');
    }
    if (!mounted) return;
    final th = ScreenTheme.of(context);
    const w = [80.0, 120.0, 200.0, 80.0, 100.0, 90.0, 100.0, 100.0, 86.0, 70.0, 76.0];
    final heads = [
      e ? 'Date' : 'วันที่',
      e ? 'Document' : 'เอกสาร',
      e ? 'Customer' : 'ลูกค้า',
      e ? 'Due' : 'ครบกำหนด',
      e ? 'Amount' : 'ยอด',
      e ? 'Deposit' : 'มัดจำ',
      e ? 'Collected' : 'รับแล้ว',
      e ? 'Balance' : 'คงเหลือ',
      e ? 'Last receipt' : 'รับล่าสุด',
      e ? 'Days' : 'ใช้เวลา (วัน)',
      e ? 'Overdue' : 'เกิน (วัน)',
    ];
    Widget cell(String s, double width, {bool right = false, bool bold = false, Color? color}) => SizedBox(
        width: width,
        child: Text(s, textAlign: right ? TextAlign.right : TextAlign.left, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: bold ? FontWeight.w600 : null, color: color, fontFeatures: right ? const [FontFeature.tabularFigures()] : null)));
    String money(double d) => d == 0 ? '' : (d < 0 ? '(${arMoney.format(-d)})' : arMoney.format(d));
    final ls = lines ?? const <Map<String, dynamic>>[];
    double sum(String k) => ls.fold<double>(0, (a, r) => a + arNum(r[k]));
    const right = {4, 5, 6, 7, 9, 10};
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        insetPadding: const EdgeInsets.all(16),
        contentPadding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
        titlePadding: EdgeInsets.zero,
        title: Container(
          color: th.bar,
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
          child: Row(children: [
            Expanded(child: Text(title, style: const TextStyle(color: Colors.white, fontSize: 15))),
            IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close, color: Colors.white)),
          ]),
        ),
        content: SizedBox(
          width: (MediaQuery.sizeOf(ctx).width - 56).clamp(280.0, 1200.0),
          height: (MediaQuery.sizeOf(ctx).height - 140).clamp(200.0, 640.0),
          child: err != null
              ? Center(child: Text(err, style: const TextStyle(color: ImKit.red)))
              : ls.isEmpty
                  ? Center(child: Text(e ? 'No invoices in this period (the balance comes from earlier invoices)' : 'ไม่มีใบแจ้งหนี้ในช่วงนี้ (ยอดค้างมาจากใบก่อนช่วง)'))
                  : ReportScroll2D(
                      minWidth: w.fold<double>(0, (a, b) => a + b) + 32,
                      builder: (vc) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Container(
                          color: const Color(0xFFF6F8FA),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          child: Row(children: [for (var i = 0; i < w.length; i++) cell(heads[i], w[i], right: right.contains(i), bold: true)]),
                        ),
                        Expanded(
                          child: ListView.builder(
                            controller: vc,
                            padding: const EdgeInsets.only(right: 12),
                            itemCount: ls.length,
                            itemBuilder: (_, i) {
                              final r = ls[i];
                              final cust = '${r['customer_code'] ?? ''}  ${imName(r, 'customer_name_th', 'customer_name_en', e)}';
                              final od = r['days_overdue'] == null ? 0 : arNum(r['days_overdue']).toInt();
                              return Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: ImKit.line))),
                                child: Row(children: [
                                  cell(arDate(r['doc_date']), w[0]),
                                  Tooltip(message: imName(r, 'doc_name_thai', 'doc_name_eng', e), child: cell('${r['doc_no'] ?? ''}', w[1])),
                                  cell(cust.trim(), w[2]),
                                  cell(r['due_date'] == null ? '' : arDate(r['due_date']), w[3]),
                                  cell(money(arNum(r['total'])), w[4], right: true),
                                  cell(money(arNum(r['deposit'])), w[5], right: true),
                                  cell(money(arNum(r['paid_end'])), w[6], right: true),
                                  cell(money(arNum(r['balance_end'])), w[7], right: true),
                                  cell(r['last_receipt'] == null ? '' : arDate(r['last_receipt']), w[8]),
                                  cell(r['days_to_last'] == null ? '' : '${r['days_to_last']}', w[9], right: true),
                                  cell(od > 0 ? '$od' : '', w[10], right: true, color: od > 90 ? ImKit.red : null),
                                ]),
                              );
                            },
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          decoration: const BoxDecoration(border: Border(top: BorderSide(color: ImKit.ink3))),
                          child: Row(children: [
                            cell('${e ? 'Total' : 'รวม'} ${ls.length} ${e ? 'documents' : 'ใบ'}${ls.length >= 2000 ? (e ? ' (first 2,000)' : ' (แสดง 2,000 ใบแรก)') : ''}', w[0] + w[1] + w[2] + w[3], bold: true),
                            cell(money(sum('total')), w[4], right: true, bold: true),
                            cell(money(sum('deposit')), w[5], right: true, bold: true),
                            cell(money(sum('paid_end')), w[6], right: true, bold: true),
                            cell(money(sum('balance_end')), w[7], right: true, bold: true),
                          ]),
                        ),
                        const SizedBox(height: 12),
                      ]),
                    ),
        ),
      ),
    );
  }
}

/// แท่งคู่รายเดือน ยอดขาย / รับชำระ (เว้นช่อง 2px ระหว่างแท่ง) — ชี้เพื่อดูยอด
class _PairBars extends StatelessWidget {
  final List<String> labels;
  final List<_R?> rows;
  final bool isEnglish;
  const _PairBars({required this.labels, required this.rows, required this.isEnglish});

  @override
  Widget build(BuildContext context) {
    final e = isEnglish;
    double pos(double v) => v > 0 ? v : 0;
    final maxV = rows.fold<double>(0, (a, r) => r == null ? a : [a, pos(r.billed), pos(r.collected)].reduce((x, y) => x > y ? x : y));
    const h = 84.0;
    Widget bar(double v, Color c) => Expanded(
          child: Container(
            height: maxV <= 0 ? 0 : (pos(v) / maxV * h).clamp(v > 0 ? 2.0 : 0.0, h),
            decoration: BoxDecoration(color: c, borderRadius: const BorderRadius.vertical(top: Radius.circular(4))),
          ),
        );
    return Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
      for (var i = 0; i < labels.length; i++)
        Expanded(
          child: Tooltip(
            message: [
              labels[i],
              '${e ? 'Sales' : 'ยอดขาย'}: ${arMoney.format(rows[i]?.billed ?? 0)}',
              '${e ? 'Collected' : 'รับชำระ'}: ${arMoney.format(rows[i]?.collected ?? 0)}',
              if (rows[i]?.avgDays != null) '${e ? 'Avg days to collect' : 'เก็บเงินเฉลี่ย'}: ${rows[i]!.avgDays!.toStringAsFixed(1)} ${e ? 'days' : 'วัน'}',
            ].join('\n'),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                SizedBox(
                  height: h,
                  child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    bar(rows[i]?.billed ?? 0, _billColor),
                    const SizedBox(width: 2),
                    bar(rows[i]?.collected ?? 0, _collColor),
                  ]),
                ),
                Container(height: 1, color: ImKit.ink3),
                const SizedBox(height: 3),
                Text(labels[i], maxLines: 1, overflow: TextOverflow.clip, style: const TextStyle(fontSize: 10.5, color: ImKit.ink2)),
              ]),
            ),
          ),
        ),
    ]);
  }
}

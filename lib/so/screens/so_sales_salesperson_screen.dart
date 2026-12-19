// lib/so/screens/so_sales_salesperson_screen.dart — ผลงานพนักงานขายและค่าคอมมิชชั่น บนชุดรายงานกลาง
// (user 2026-12-19 — ข้อเสนอรายงานวิเคราะห์การขาย ระยะ 1 รายงานที่ 6)
//   ทดแทนรายงานระบบเดิม: วิเคราะห์การขายตามพนักงานขาย (ส่วนค่าคอมมิชชั่นเป็นของใหม่)
//   ซ้าย: ช่วงวันที่ · ลูกค้า/สาขา/พนักงานขาย · ประเภทธุรกิจ/เขตการขาย · แหล่งข้อมูลยอดขาย · เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป + แท่งยอดขาย/เก็บเงินต่อคน + ตาราง พนักงานขาย × ยอดขาย · กำไร · % · ส่วนในยอดขาย · เอกสาร · ลูกค้า ·
//        เก็บเงิน (รวม / ไม่รวม VAT) · ค้างชำระ · เกินกำหนด · อัตรา % · ฐานค่าคอม · ค่าคอมมิชชั่น
//        ฐานค่าคอม เลือกได้: ยอดขายสุทธิ / กำไรขั้นต้น / ยอดเก็บเงินไม่รวม VAT — เปลี่ยนได้โดยไม่ต้องประมวลผลใหม่
//        อัตรา = cd_salesperson.commission_rate; ช่วงมีผลของอัตราไม่ทับช่วงรายงาน = ไม่คิดค่าคอม (ช่องอัตราระบายเหลือง)
//        กดชื่อ = บรรทัดขายของคนนั้น · กดช่องเก็บเงิน = รายการรับชำระที่แบ่งให้คนนั้น
//   ยอดทุกส่วนแบ่งตามสัดส่วนพนักงานขายในเอกสาร (ไม่ระบุใช้พนักงานขายประจำลูกค้า) รวมทุกคนเท่ายอดจริง
//   backend: GET /so/sales_salesperson และ /so/sales_salesperson/receipts · บรรทัดขายใช้ /so/sales_analysis/lines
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

const _bases = ['net', 'gp', 'collected'];
const _rateBg = Color(0xFFFFF1D6), _overdueBg = Color(0xFFFBE3E1);
const _collectColor = Color(0xFF2E7D32);

String _ymd(DateTime d, bool e) => e ? arDmy.format(d) : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year + 543}';

String _baseName(String b, bool e) => switch (b) {
      'gp' => e ? 'Gross profit' : 'กำไรขั้นต้น',
      'collected' => e ? 'Collections excl. VAT' : 'ยอดเก็บเงินไม่รวม VAT',
      _ => e ? 'Net sales' : 'ยอดขายสุทธิ',
    };

class _Sp {
  final Map<String, dynamic> r;
  final String label;
  _Sp(this.r, this.label);
  int? get id => r['salesperson_id'] == null ? null : arNum(r['salesperson_id']).toInt();
  String get key => id?.toString() ?? '';
  double get net => arNum(r['net']);
  double get cost => arNum(r['cost']);
  double get gp => net - cost;
  double? get pct => net.abs() < 0.005 ? null : gp / net.abs() * 100;
  int get docs => arNum(r['docs']).toInt();
  int get customers => arNum(r['customers']).toInt();
  double get collected => arNum(r['collected']);
  double get collectedNet => arNum(r['collected_net']);
  int get receipts => arNum(r['receipts']).toInt();
  double get outstanding => arNum(r['outstanding']);
  double get overdue => arNum(r['overdue']);
  double get rate => arNum(r['commission_rate']);
  bool get rateOk => r['rate_in_effect'] == true;
  int get lossLines => arNum(r['loss_lines']).toInt();
  double basis(String b) => switch (b) { 'gp' => gp, 'collected' => collectedNet, _ => net };
  double commission(String b) => id == null || !rateOk ? 0 : basis(b) * rate / 100;
}

class SoSalesSalespersonScreen extends StatefulWidget {
  const SoSalesSalespersonScreen({super.key});
  @override
  State<SoSalesSalespersonScreen> createState() => _State();
}

class _State extends State<SoSalesSalespersonScreen> {
  final _ar = ArFilter();
  final Set<int> _bt = {}, _tr = {};
  static List<ArLookup> _btList = [], _trList = [];
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  DateTime _from = DateTime(DateTime.now().year, DateTime.now().month - 1, 1), _to = DateTime(DateTime.now().year, DateTime.now().month, 0);
  String _basis = 'net', _sort = 'net';
  bool _srcIm = true, _srcAr = true, _free = true;

  List<_Sp> _rows = [];
  DateTime _runFrom = DateTime.now(), _runTo = DateTime.now();
  String _runCond = '';
  Map<String, String> _runParams = {};
  int _version = 0;
  List<_Sp?> _shown = [];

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
        'sources': [if (_srcIm) 'IM', if (_srcAr) 'AR'].join(','),
        if (!_free) 'include_free': '0',
        'date_from': arYmd.format(_from),
        'date_to': arYmd.format(_to),
      };

  String _lookupLabel(String th, String en, List<ArLookup> list, Set<int> sel, bool e) => sel.isEmpty ? '' : '${e ? en : th}: ${list.where((x) => sel.contains(x.id)).map((x) => x.code).join(', ')}';

  String _spLabel(Map<String, dynamic> r, bool e) {
    if (r['salesperson_id'] == null) return e ? '(no salesperson)' : '(ไม่ระบุพนักงานขาย)';
    final code = '${r['salesperson_code'] ?? ''}', th = '${r['salesperson_name'] ?? ''}', en = '${r['salesperson_name_en'] ?? ''}'.trim();
    final name = e && en.isNotEmpty ? en : th;
    return '$code  $name${r['is_active'] == false ? (e ? ' (inactive)' : ' (เลิกใช้)') : ''}'.trim();
  }

  Future<void> _generate() async {
    final e = _isEnglish;
    if (!_srcIm && !_srcAr) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'Choose at least one data source' : 'เลือกแหล่งข้อมูลอย่างน้อย 1 แหล่ง'), backgroundColor: Colors.red));
      return;
    }
    if (_to.isBefore(_from)) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'The start date is after the end date' : 'วันที่เริ่มต้องไม่เกินวันที่สิ้นสุด'), backgroundColor: Colors.red));
      return;
    }
    setState(() => _generating = true);
    try {
      final p = _params();
      final j = await soGet('sales_salesperson', p);
      if (!mounted) return;
      setState(() {
        _rows = [
          for (final x in (j['rows'] as List? ?? const []))
            () {
              final m = Map<String, dynamic>.from(x as Map);
              return _Sp(m, _spLabel(m, e));
            }()
        ];
        _runFrom = _from;
        _runTo = _to;
        _runParams = p;
        _generated = true;
        _runCond = [
          '${e ? 'Date' : 'วันที่'} ${_ymd(_from, e)} - ${_ymd(_to, e)}',
          _ar.label(e, currency: false),
          _lookupLabel('ประเภทธุรกิจ', 'Business type', _btList, _bt, e),
          _lookupLabel('เขตการขาย', 'Territory', _trList, _tr, e),
          if (!(_srcIm && _srcAr)) '${e ? 'Sales source' : 'แหล่งยอดขาย'}: ${_srcIm ? (e ? 'stock sales' : 'ขายสินค้า') : (e ? 'AR invoices' : 'ใบแจ้งหนี้ AR')}',
          if (!_free) e ? 'excl. free goods' : 'ไม่รวมของแถม',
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
        'b': _basis,
        's': _sort,
        'src': [_srcIm, _srcAr],
        'free': _free,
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
      _basis = _bases.contains(p['b']) ? '${p['b']}' : 'net';
      _sort = const ['net', 'commission', 'collected', 'pct', 'code'].contains(p['s']) ? '${p['s']}' : 'net';
      final src = (p['src'] as List?) ?? const [true, true];
      _srcIm = src.isNotEmpty && src[0] == true;
      _srcAr = src.length > 1 && src[1] == true;
      _free = p['free'] != false;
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
      (e ? 'Last month' : 'เดือนก่อน', DateTime(n.year, n.month - 1, 1), DateTime(n.year, n.month, 0)),
      (e ? 'Month to date' : 'ต้นเดือนถึงวันนี้', DateTime(n.year, n.month, 1), today),
      (e ? 'This quarter' : 'ไตรมาสนี้', DateTime(n.year, q, 1), DateTime(n.year, q + 3, 0)),
      (e ? 'Year to date' : 'ต้นปีถึงวันนี้', DateTime(n.year, 1, 1), today),
      (e ? 'Last full year' : 'ทั้งปีก่อน', DateTime(n.year - 1, 1, 1), DateTime(n.year - 1, 12, 31)),
    ];
    return ReportFilterCard(no: 1, title: e ? 'Period' : 'ช่วงเวลา', color: ImKit.gDoc, children: [
      ReportLabel(e ? 'Sales: invoice date · Collections: receipt date' : 'ยอดขาย: วันที่ใบแจ้งหนี้ · เก็บเงิน: วันที่ใบรับชำระ'),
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
      Text(e ? 'Outstanding / overdue are as of today' : 'ค้างชำระ / เกินกำหนด คิด ณ วันนี้', style: const TextStyle(fontSize: 11.5, color: ImKit.ink2)),
    ]);
  }

  List<Widget> _filters(bool e) => [
        _periodCard(e),
        ArFilterCard(filter: _ar, no: 2, isEnglish: e, onChanged: () => setState(() {}), showCurrency: false, salespersonLabel: e ? 'Salesperson' : 'พนักงานขาย'),
        ReportFilterCard(no: 3, title: e ? 'Customer classification' : 'จำแนกลูกค้า', color: ImKit.gParty, children: [
          ReportLabel(e ? 'Business type' : 'ประเภทธุรกิจ'),
          _chips(_btList, _bt, e),
          ReportLabel(e ? 'Sales territory (includes sub-territories)' : 'เขตการขาย (รวมเขตย่อย)'),
          _chips(_trList, _tr, e),
        ]),
        ReportFilterCard(no: 4, title: e ? 'Sales figures' : 'ยอดขาย', color: ImKit.gMore, children: [
          ReportCheck(e ? 'Stock sales (IM, with cost)' : 'ขายสินค้า (IM มีต้นทุน)', _srcIm, (v) => setState(() => _srcIm = v)),
          ReportCheck(e ? 'AR invoices / notes entered in AR' : 'ใบแจ้งหนี้/เพิ่มหนี้/ลดหนี้ที่บันทึกใน AR', _srcAr, (v) => setState(() => _srcAr = v), hint: e ? 'services and billing of delivery notes — no cost' : 'งานบริการ และวางบิลจากใบส่งของ — ไม่มีต้นทุน'),
          ReportCheck(e ? 'Include free goods (their cost lowers profit)' : 'รวมของแถม (ต้นทุนของแถมลดกำไร)', _free, (v) => setState(() => _free = v)),
          Text(e ? 'Collections and outstanding include every receipt / invoice of the customers' : 'ยอดเก็บเงินและค้างชำระนับทุกใบรับชำระ/ใบแจ้งหนี้ของลูกค้า', style: const TextStyle(fontSize: 11.5, color: ImKit.ink2)),
        ]),
        ReportFilterCard(no: 5, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'so_sales_salesperson', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Salesperson Performance & Commission' : 'ผลงานพนักงานขายและค่าคอมมิชชั่น'));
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

  Widget _toolbar(bool e, List<_Sp> rows, Color bar) {
    const label = TextStyle(fontSize: 12.5, color: ImKit.ink2);
    final top = [...rows.where((r) => r.net.abs() >= 0.005 || r.collectedNet.abs() >= 0.005)]..sort((a, b) => b.net.compareTo(a.net));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (top.isNotEmpty)
        Container(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
          margin: const EdgeInsets.only(bottom: 8),
          decoration: BoxDecoration(color: Colors.white, border: Border.all(color: ImKit.line), borderRadius: BorderRadius.circular(8)),
          child: _SpBars(rows: top.take(10).toList(), color: bar, isEnglish: e),
        ),
      Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text(e ? 'Commission on:' : 'คิดค่าคอมจาก:', style: label),
        for (final b in _bases) ReportChip(_baseName(b, e), _basis == b, () => _set(() => _basis = b)),
        const SizedBox(width: 12),
        Text(e ? 'Sort:' : 'เรียง:', style: label),
        for (final s in const ['net', 'commission', 'collected', 'pct', 'code'])
          ReportChip(
              switch (s) {
                'commission' => e ? 'Commission' : 'ค่าคอมมากไปน้อย',
                'collected' => e ? 'Collections' : 'เก็บเงินมากไปน้อย',
                'pct' => e ? 'Lowest margin %' : '% กำไรน้อยไปมาก',
                'code' => e ? 'By code' : 'ตามรหัส',
                _ => e ? 'Sales' : 'ยอดขายมากไปน้อย',
              },
              _sort == s,
              () => _set(() => _sort = s)),
      ]),
    ]);
  }

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final base = ArFilter.baseCurrency;
    final b = _basis;
    final rows = [..._rows];
    rows.sort((x, y) {
      if ((x.id == null) != (y.id == null)) return x.id == null ? 1 : -1; // ไม่ระบุไว้ท้าย
      return switch (_sort) {
        'commission' => y.commission(b).compareTo(x.commission(b)),
        'collected' => y.collectedNet.compareTo(x.collectedNet),
        'pct' => (x.pct ?? double.infinity).compareTo(y.pct ?? double.infinity),
        'code' => x.label.compareTo(y.label),
        _ => y.net.compareTo(x.net),
      };
    });
    final tNet = rows.fold(0.0, (a, r) => a + r.net), tCost = rows.fold(0.0, (a, r) => a + r.cost);
    final tColl = rows.fold(0.0, (a, r) => a + r.collected), tCollNet = rows.fold(0.0, (a, r) => a + r.collectedNet);
    final tOut = rows.fold(0.0, (a, r) => a + r.outstanding), tOver = rows.fold(0.0, (a, r) => a + r.overdue);
    final tBasis = rows.where((r) => r.id != null).fold(0.0, (a, r) => a + r.basis(b));
    final tComm = rows.fold(0.0, (a, r) => a + r.commission(b));
    final none = rows.where((r) => r.id == null).firstOrNull;

    final cols = [
      ArCol(e ? 'Salesperson' : 'พนักงานขาย', 7),
      ArCol(e ? 'Net sales' : 'ยอดขายสุทธิ', 3, fmt: ArFmt.money),
      ArCol(e ? 'Gross profit' : 'กำไรขั้นต้น', 3, fmt: ArFmt.money),
      ArCol(e ? 'Margin %' : '% กำไร', 1.8, fmt: ArFmt.pct),
      ArCol(e ? 'Share of sales' : 'ส่วนในยอดขาย', 2, fmt: ArFmt.pct),
      ArCol(e ? 'Docs' : 'เอกสาร', 1.6, fmt: ArFmt.int),
      ArCol(e ? 'Customers' : 'ลูกค้า', 1.6, fmt: ArFmt.int),
      ArCol(e ? 'Collected incl. VAT' : 'เก็บเงิน รวม VAT', 3, fmt: ArFmt.money),
      ArCol(e ? 'Collected excl. VAT' : 'เก็บเงิน ไม่รวม VAT', 3, fmt: ArFmt.money),
      ArCol(e ? 'Outstanding' : 'ค้างชำระ', 3, fmt: ArFmt.money),
      ArCol(e ? 'Overdue' : 'เกินกำหนด', 3, fmt: ArFmt.money),
      ArCol(e ? 'Rate %' : 'อัตรา %', 1.6, fmt: ArFmt.pct),
      ArCol('${e ? 'Basis' : 'ฐาน'}: ${_baseName(b, e)}', 3.2, fmt: ArFmt.money),
      ArCol(e ? 'Commission' : 'ค่าคอมมิชชั่น', 3, fmt: ArFmt.money),
    ];
    const collCol = 7, collNetCol = 8, overdueCol = 10, rateCol = 11;
    List<Object?> cellsOf(_Sp r) => [
          r.label,
          r.net,
          r.gp,
          r.pct,
          tNet.abs() < 0.005 ? null : r.net / tNet.abs() * 100,
          r.docs,
          r.customers,
          r.collected,
          r.collectedNet,
          r.outstanding,
          r.overdue,
          r.id == null ? null : r.rate,
          r.id == null ? null : r.basis(b),
          r.commission(b),
        ];
    final tRow = [
      e ? 'Grand total' : 'รวมทั้งสิ้น',
      tNet,
      tNet - tCost,
      tNet.abs() < 0.005 ? null : (tNet - tCost) / tNet.abs() * 100,
      null,
      null,
      null,
      tColl,
      tCollNet,
      tOut,
      tOver,
      null,
      tBasis,
      tComm,
    ];
    final out = <ArRow>[
      for (final r in rows) ArRow(ArRowKind.detail, cellsOf(r), customerCode: 'S:${r.key}', customerName: r.label, color: r.id == null ? ImKit.ink2 : null),
      if (rows.isNotEmpty) ArRow(ArRowKind.total, tRow),
    ];
    _shown = [...rows, if (rows.isNotEmpty) null];

    final people = rows.where((r) => r.id != null).length;
    final noRate = rows.where((r) => r.id != null && (!r.rateOk || r.rate == 0)).length;
    final kpis = [
      ImKpi(e ? 'Net sales' : 'ยอดขายสุทธิ', '${arMoney.format(tNet)} $base', '$people ${e ? 'salespeople' : 'คน'}'),
      ImKpi(e ? 'Collected (excl. VAT)' : 'เก็บเงินได้ (ไม่รวม VAT)', arMoney.format(tCollNet), '${e ? 'incl. VAT' : 'รวม VAT'} ${arMoney.format(tColl)}'),
      ImKpi(e ? 'Commission' : 'ค่าคอมมิชชั่น', arMoney.format(tComm), '${e ? 'on' : 'จาก'} ${_baseName(b, e)}${noRate > 0 ? ' · ${e ? '$noRate without a rate' : 'ไม่มีอัตรา $noRate คน'}' : ''}', warn: noRate > 0),
      ImKpi(e ? 'Outstanding / overdue' : 'ค้างชำระ / เกินกำหนด', arMoney.format(tOut), '${e ? 'overdue' : 'เกินกำหนด'} ${arMoney.format(tOver)}', warn: tOver > 0.005),
      ImKpi(e ? 'Sales without salesperson' : 'ยอดขายไม่ระบุพนักงานขาย', arMoney.format(none?.net ?? 0),
          tNet.abs() < 0.005 || none == null ? '' : '${(none.net / tNet * 100).toStringAsFixed(1)}% ${e ? 'of sales' : 'ของยอดขาย'}',
          warn: (none?.net ?? 0).abs() >= 0.005),
    ];

    return ArReportResult(
      key: const ValueKey('sosalessalesperson'),
      kpis: kpis,
      cols: cols,
      rows: out,
      title: title,
      fileTh: 'ผลงานพนักงานขาย',
      fileEn: 'SalespersonCommission',
      condition: '$_runCond  |  ${e ? 'commission on' : 'คิดค่าคอมจาก'} ${_baseName(b, e)}',
      summary: [
        '${e ? 'net' : 'ยอดขาย'} ${arMoney.format(tNet)}',
        '${e ? 'collected excl. VAT' : 'เก็บเงินไม่รวม VAT'} ${arMoney.format(tCollNet)}',
        '${e ? 'commission' : 'ค่าคอม'} ${arMoney.format(tComm)}',
        e ? 'amounts split by salesperson share' : 'ยอดแบ่งตามสัดส่วนพนักงานขายในเอกสาร',
      ].join(' · '),
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      toolbar: _toolbar(e, rows, ScreenTheme.of(context).bar),
      emptyText: e ? 'No sales or collections in the period' : 'ไม่มียอดขายหรือการเก็บเงินในช่วงนี้',
      cellBg: (ri, ci) {
        if (ri >= _shown.length || _shown[ri] == null) return null;
        final r = _shown[ri]!;
        if (ci == rateCol && r.id != null && (!r.rateOk || r.rate == 0)) return _rateBg;
        if (ci == overdueCol && r.overdue > 0.005) return _overdueBg;
        return null;
      },
      onCell: (ri, ci) {
        if (ri >= _shown.length || _shown[ri] == null) return;
        final r = _shown[ri]!;
        if (ci == collCol || ci == collNetCol) {
          _showReceipts(r, e);
        } else {
          _drill(r, e);
        }
      },
      onCustomer: (code, name) {
        final r = rows.where((x) => 'S:${x.key}' == code).firstOrNull;
        if (r != null) _drill(r, e);
      },
    );
  }

  void _drill(_Sp r, bool e) {
    showSalesLines(context,
        params: {..._runParams, 'drill_dim': 'salesperson', 'drill_key': r.key}, title: '${r.label}  ·  ${_ymd(_runFrom, e)} - ${_ymd(_runTo, e)}', isEnglish: e);
  }

  /// รายการรับชำระที่แบ่งให้พนักงานขายคนนี้
  Future<void> _showReceipts(_Sp sp, bool e) async {
    List<Map<String, dynamic>>? ls;
    String? err;
    try {
      final j = await soGet('sales_salesperson/receipts', {..._runParams, 'salesperson_key': sp.key});
      ls = [for (final x in (j as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
    } catch (ex) {
      err = ex.toString().replaceFirst('Exception: ', '');
    }
    if (!mounted) return;
    final th = ScreenTheme.of(context);
    const w = [84.0, 120.0, 120.0, 84.0, 230.0, 64.0, 110.0, 110.0, 70.0];
    final heads = [
      e ? 'Receipt date' : 'วันที่รับ',
      e ? 'Receipt' : 'ใบรับชำระ',
      e ? 'Invoice' : 'ใบแจ้งหนี้',
      e ? 'Due date' : 'ครบกำหนด',
      e ? 'Customer' : 'ลูกค้า',
      e ? 'Share %' : 'สัดส่วน %',
      e ? 'Incl. VAT' : 'รวม VAT',
      e ? 'Excl. VAT' : 'ไม่รวม VAT',
      e ? 'Days late' : 'ช้า (วัน)',
    ];
    Widget cell(String s, double width, {bool right = false, bool bold = false, Color? color}) => SizedBox(
        width: width,
        child: Text(s,
            textAlign: right ? TextAlign.right : TextAlign.left,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12.5, fontWeight: bold ? FontWeight.w600 : null, color: color, fontFeatures: right ? const [FontFeature.tabularFigures()] : null)));
    final rows = ls ?? const <Map<String, dynamic>>[];
    final sColl = rows.fold(0.0, (a, r) => a + arNum(r['collected'])), sNet = rows.fold(0.0, (a, r) => a + arNum(r['collected_net']));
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
            Expanded(child: Text('${e ? 'Collections' : 'การเก็บเงิน'}: ${sp.label}  ·  ${_ymd(_runFrom, e)} - ${_ymd(_runTo, e)}', style: const TextStyle(color: Colors.white, fontSize: 15))),
            IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close, color: Colors.white)),
          ]),
        ),
        content: SizedBox(
          width: (MediaQuery.sizeOf(ctx).width - 56).clamp(280.0, 1100.0),
          height: (MediaQuery.sizeOf(ctx).height - 140).clamp(200.0, 640.0),
          child: err != null
              ? Center(child: Text(err, style: const TextStyle(color: ImKit.red)))
              : rows.isEmpty
                  ? Center(child: Text(e ? 'No receipts' : 'ไม่มีรายการรับชำระ'))
                  : ReportScroll2D(
                      minWidth: w.fold<double>(0, (a, b) => a + b) + 32,
                      builder: (vc) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Container(
                          color: const Color(0xFFF6F8FA),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          child: Row(children: [for (var i = 0; i < w.length; i++) cell(heads[i], w[i], right: i >= 5, bold: true)]),
                        ),
                        Expanded(
                          child: ListView.builder(
                            controller: vc,
                            padding: const EdgeInsets.only(right: 12),
                            itemCount: rows.length,
                            itemBuilder: (_, i) {
                              final r = rows[i];
                              final late = arNum(r['days_late']).toInt();
                              return Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: ImKit.line))),
                                child: Row(children: [
                                  cell(arDate(r['doc_date']), w[0]),
                                  cell('${r['doc_no'] ?? ''}', w[1]),
                                  cell('${r['invoice_no'] ?? ''}', w[2]),
                                  cell(r['due_date'] == null ? '' : arDate(r['due_date']), w[3]),
                                  cell('${r['customer_code'] ?? ''}  ${imName(r, 'customer_name_th', 'customer_name_en', e)}'.trim(), w[4]),
                                  cell('${arNum(r['share_pct']).toStringAsFixed(0)}%', w[5], right: true),
                                  cell(arMoney.format(arNum(r['collected'])), w[6], right: true),
                                  cell(arMoney.format(arNum(r['collected_net'])), w[7], right: true),
                                  cell(late > 0 ? '$late' : '', w[8], right: true, color: late > 0 ? ImKit.red : null),
                                ]),
                              );
                            },
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          decoration: const BoxDecoration(border: Border(top: BorderSide(color: ImKit.ink3))),
                          child: Row(children: [
                            cell('${e ? 'Total' : 'รวม'} ${rows.length} ${e ? 'rows' : 'รายการ'}${rows.length >= 2000 ? (e ? ' (first 2,000)' : ' (แสดง 2,000 รายการแรก)') : ''}', w.take(6).fold(0.0, (a, b) => a + b), bold: true),
                            cell(arMoney.format(sColl), w[6], right: true, bold: true),
                            cell(arMoney.format(sNet), w[7], right: true, bold: true),
                            cell('', w[8]),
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

/// แท่งแนวนอนต่อพนักงานขาย: ยอดขายสุทธิ (สีธีม) และเก็บเงินไม่รวม VAT (เขียว) — สเกลเดียวกัน
class _SpBars extends StatelessWidget {
  final List<_Sp> rows;
  final Color color;
  final bool isEnglish;
  const _SpBars({required this.rows, required this.color, required this.isEnglish});

  @override
  Widget build(BuildContext context) {
    final e = isEnglish;
    final maxV = rows.fold<double>(0, (a, r) => [a, r.net, r.collectedNet].reduce((x, y) => x > y ? x : y));
    Widget legend(Color c, String t) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 12, height: 12, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3))),
          const SizedBox(width: 4),
          Text(t, style: const TextStyle(fontSize: 12, color: ImKit.ink2)),
        ]);
    Widget bar(double v, Color c, double width) => Container(
          height: 7,
          width: maxV <= 0 || v <= 0 ? 0 : (v / maxV * width).clamp(2.0, width),
          decoration: BoxDecoration(color: c, borderRadius: const BorderRadius.horizontal(right: Radius.circular(4))),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 14, children: [
        legend(color, e ? 'Net sales' : 'ยอดขายสุทธิ'),
        legend(_collectColor, e ? 'Collected excl. VAT' : 'เก็บเงินไม่รวม VAT'),
        if (rows.length >= 10) Text(e ? '(top 10 by sales)' : '(10 อันดับยอดขายสูงสุด)', style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
      ]),
      const SizedBox(height: 6),
      LayoutBuilder(builder: (_, c) {
        final barW = (c.maxWidth - 200 - 110).clamp(60.0, 2000.0);
        return Column(children: [
          for (final r in rows)
            Tooltip(
              message: '${r.label}\n${e ? 'Net sales' : 'ยอดขายสุทธิ'}: ${arMoney.format(r.net)}\n${e ? 'Collected excl. VAT' : 'เก็บเงินไม่รวม VAT'}: ${arMoney.format(r.collectedNet)}',
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(children: [
                  SizedBox(width: 200, child: Text(r.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: ImKit.ink2))),
                  SizedBox(
                    width: barW,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [bar(r.net, color, barW), const SizedBox(height: 2), bar(r.collectedNet, _collectColor, barW)]),
                  ),
                  SizedBox(width: 110, child: Text(arMoney.format(r.net), textAlign: TextAlign.right, style: const TextStyle(fontSize: 12, fontFeatures: [FontFeature.tabularFigures()]))),
                ]),
              ),
            ),
        ]);
      }),
    ]);
  }
}

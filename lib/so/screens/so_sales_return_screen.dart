// lib/so/screens/so_sales_return_screen.dart — การคืนสินค้าและลดหนี้ บนชุดรายงานกลาง
// (user 2026-12-19 — ข้อเสนอรายงานวิเคราะห์การขาย ระยะ 2 รายงานที่ 6)
//   คำถาม: สินค้าหรือลูกค้าใดคืนบ่อย คิดเป็นกี่ % ของยอดขาย
//   ซ้าย: ช่วงเวลา · ลูกค้า/พนักงานขาย · ประเภทธุรกิจ/เขตการขาย · สินค้า · คลัง · รูปแบบ (แถวตาม + แหล่งข้อมูล) · เงื่อนไขที่บันทึกไว้
//   ขวา: การ์ดสรุป + กราฟแท่งซ้อนรายเดือน (รับคืน / ลดหนี้) + ตาราง
//   ประเภท (ตาม sys_doc_type): รับคืนสินค้า = IM '35' · ลดหนี้ = IM '40', AR '50'/'55' · เพิ่มหนี้ = IM '45', AR '30'/'35'
//   % คืน/ลดหนี้ เทียบยอดขาย (ไม่รวมคืน/ลดหนี้/เพิ่มหนี้) — ช่อง % รวมระบายสีเมื่อสูงกว่าค่าเฉลี่ยรวม 1.5 เท่าขึ้นไป
//   กดแถว = บรรทัดคืน/ลดหนี้/เพิ่มหนี้ พร้อมใบขายที่อ้างถึงและจำนวนวันจากวันขาย
//   ยังไม่มีรหัสเหตุผลการคืน (ระยะ 3) — วิเคราะห์ได้แค่ปริมาณ
//   backend: GET /so/sales_returns (+ /lines)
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
import '../widgets/so_return_reason.dart';
import '../widgets/so_sales_lines_dialog.dart';

const _rowDims = ['customer', 'item', 'category', 'brand', 'salesperson', 'customer_group', 'territory', 'branch', 'warehouse', 'doc_type', 'month', 'lot', 'reason', 'reason_cat'];
const _thMonths = ['ม.ค.', 'ก.พ.', 'มี.ค.', 'เม.ย.', 'พ.ค.', 'มิ.ย.', 'ก.ค.', 'ส.ค.', 'ก.ย.', 'ต.ค.', 'พ.ย.', 'ธ.ค.'];
const _enMonths = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _highBg = Color(0xFFFFF1D6);
// สีตามลำดับคงที่ (ตรวจด้วย validate_palette แล้ว) มีคำอธิบายสีกำกับเสมอ
const _retColor = Color(0xFFD9577A), _cnColor = Color(0xFF2A78D6);

String _ymd(DateTime d, bool e) => e ? arDmy.format(d) : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year + 543}';
String _dimName(String d, bool e) => switch (d) {
      'lot' => e ? 'Lot' : 'ล็อต',
      'reason' => e ? 'Return reason' : 'เหตุผลการคืน',
      'reason_cat' => e ? 'Cause group' : 'กลุ่มสาเหตุ',
      _ => salesDimName(d, e),
    };
String _kindName(String k, bool e) => switch (k) {
      'ret' => e ? 'Goods returned' : 'รับคืนสินค้า',
      'cn' => e ? 'Credit notes' : 'ลดหนี้',
      'dn' => e ? 'Debit notes' : 'เพิ่มหนี้',
      _ => e ? 'Sales' : 'ขาย',
    };

class _R {
  final Map<String, dynamic> r;
  final String label;
  _R(this.r, this.label);
  String? get rk => r['rk']?.toString();
  double get sale => arNum(r['sale_net']);
  double get saleQty => arNum(r['sale_qty']);
  double get ret => -arNum(r['ret_net']); // แสดงเป็นบวก
  double get retQty => -arNum(r['ret_qty']);
  double get retCost => -arNum(r['ret_cost']);
  double get cn => -arNum(r['cn_net']);
  double get dn => arNum(r['dn_net']);
  double get net => arNum(r['net']);
  double get both => ret + cn;
  int get retDocs => arNum(r['ret_docs']).toInt();
  int get cnDocs => arNum(r['cn_docs']).toInt();
  int get dnDocs => arNum(r['dn_docs']).toInt();
  double? pct(double v) => sale.abs() < 0.005 ? null : v / sale.abs() * 100;
  double? get retPct => pct(ret);
  double? get cnPct => pct(cn);
  double? get bothPct => pct(both);
  double? get qtyPct => saleQty.abs() < 0.0001 ? null : retQty / saleQty.abs() * 100;
}

class SoSalesReturnScreen extends StatefulWidget {
  const SoSalesReturnScreen({super.key});
  @override
  State<SoSalesReturnScreen> createState() => _State();
}

class _State extends State<SoSalesReturnScreen> {
  final _ar = ArFilter();
  final _im = ImFilter()..types.clear();
  final Set<int> _wh = {}, _bt = {}, _tr = {}, _rs = {};
  static List<ArLookup> _btList = [], _trList = [];
  List<ReturnReason> _reasons = [];
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  DateTime _from = DateTime(DateTime.now().year, 1, 1), _to = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);
  String _rowDim = 'customer', _sort = 'amt', _show = 'ret';
  bool _srcIm = true, _srcAr = true;

  List<Map<String, dynamic>> _rows = [], _months = [];
  DateTime _runFrom = DateTime.now(), _runTo = DateTime.now();
  String _runRow = 'customer', _runCond = '';
  Map<String, String> _runParams = {};
  bool _bySp = false;
  int _version = 0;
  List<_R?> _shown = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _ar.dispose();
    _im.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      _userName = (await AuthService().getAuthHeader())['UserName'] ?? '';
      _company = await CompanyService().fetchCompany();
      await Future.wait([ArFilter.loadLookups(), ImFilter.loadLookups()]);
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
      try {
        _reasons = await ReturnReasonService().fetchAll();
      } catch (_) {}
    } catch (ex) {
      _error = ex.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _loading = false);
  }

  Map<String, String> _params() => {
        ..._ar.params(),
        ..._im.params(branch: false, uom: false, warehouse: false),
        if (_wh.isNotEmpty) 'warehouse_ids': _wh.join(','),
        if (_bt.isNotEmpty) 'business_type_ids': _bt.join(','),
        if (_tr.isNotEmpty) 'territory_ids': _tr.join(','),
        if (_rs.isNotEmpty) 'reason_ids': _rs.join(','),
        'sources': [if (_srcIm) 'IM', if (_srcAr) 'AR'].join(','),
        'date_from': arYmd.format(_from),
        'date_to': arYmd.format(_to),
      };

  String _lookupLabel(String th, String en, List<ArLookup> list, Set<int> sel, bool e) => sel.isEmpty ? '' : '${e ? en : th}: ${list.where((x) => sel.contains(x.id)).map((x) => x.code).join(', ')}';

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
      List<Map<String, dynamic>> rowsOf(dynamic j) => [for (final x in (j['rows'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
      final res = await Future.wait([
        soGet('sales_returns', {...p, 'row_dim': _rowDim}),
        if (_rowDim != 'month') soGet('sales_returns', {...p, 'row_dim': 'month'}),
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
          '${e ? 'Rows' : 'แถว'}: ${_dimName(_rowDim, e)}',
          _ar.label(e, currency: false),
          _lookupLabel('ประเภทธุรกิจ', 'Business type', _btList, _bt, e),
          _lookupLabel('เขตการขาย', 'Territory', _trList, _tr, e),
          if (_rs.isNotEmpty) '${e ? 'Reason' : 'เหตุผล'}: ${_reasons.where((x) => _rs.contains(x.id)).map((x) => x.code).join(', ')}',
          _im.label(e, warehouse: false),
          PoWarehouseCard.label2(_wh, e),
          if (!(_srcIm && _srcAr)) '${e ? 'Source' : 'แหล่งข้อมูล'}: ${_srcIm ? (e ? 'stock sales' : 'ขายสินค้า') : (e ? 'AR invoices' : 'ใบแจ้งหนี้ AR')}',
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
        'im': _im.toPreset(),
        'wh': _wh.toList(),
        'bt': _bt.toList(),
        'tr': _tr.toList(),
        'rs': _rs.toList(),
        'r': _rowDim,
        's': _sort,
        'src': [_srcIm, _srcAr],
      };
  void _applyPreset(Map<String, dynamic> p) {
    Set<int> ints(Object? v) => {...((v as List?) ?? const []).map((x) => (x as num).toInt())};
    setState(() {
      if (p['ar'] is Map) _ar.applyPreset(Map<String, dynamic>.from(p['ar'] as Map));
      if (p['im'] is Map) _im.applyPreset(Map<String, dynamic>.from(p['im'] as Map));
      _wh
        ..clear()
        ..addAll(ints(p['wh']));
      _bt
        ..clear()
        ..addAll(ints(p['bt']));
      _tr
        ..clear()
        ..addAll(ints(p['tr']));
      _rs
        ..clear()
        ..addAll(ints(p['rs']));
      _rowDim = _rowDims.contains(p['r']) ? '${p['r']}' : 'customer';
      _sort = const ['amt', 'pct', 'qty', 'sale', 'code'].contains(p['s']) ? '${p['s']}' : 'amt';
      final src = (p['src'] as List?) ?? const [true, true];
      _srcIm = src.isNotEmpty && src[0] == true;
      _srcAr = src.length > 1 && src[1] == true;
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
      ReportLabel(e ? 'Invoice / return / credit note date' : 'วันที่ใบแจ้งหนี้ / ใบรับคืน / ใบลดหนี้'),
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
        ArFilterCard(filter: _ar, no: 2, isEnglish: e, onChanged: () => setState(() {}), showCurrency: false, salespersonLabel: e ? 'Salesperson (by share of the document)' : 'พนักงานขาย (ตามสัดส่วนในเอกสาร)'),
        ReportFilterCard(no: 3, title: e ? 'Customer classification' : 'จำแนกลูกค้า', color: ImKit.gParty, children: [
          ReportLabel(e ? 'Business type' : 'ประเภทธุรกิจ'),
          _chips(_btList, _bt, e),
          ReportLabel(e ? 'Sales territory (includes sub-territories)' : 'เขตการขาย (รวมเขตย่อย)'),
          _chips(_trList, _tr, e),
        ]),
        ImItemFilterCard(filter: _im, no: 4, isEnglish: e, onChanged: () => setState(() {}), showCosting: false, showBrand: true),
        PoWarehouseCard(no: 5, isEnglish: e, selected: _wh, onChanged: () => setState(() {}), label: e ? 'Warehouse (stock documents only)' : 'คลัง (เฉพาะเอกสารสินค้า)'),
        ReportFilterCard(no: 6, title: e ? 'Layout' : 'รูปแบบ', color: ImKit.gMore, children: [
          ReportLabel(e ? 'Rows by' : 'แถวตาม'),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final d in _rowDims) ReportChip(_dimName(d, e), _rowDim == d, () => setState(() => _rowDim = d)),
          ]),
          ReportLabel(e ? 'Data sources' : 'แหล่งข้อมูล'),
          ReportCheck(e ? 'Stock documents (IM)' : 'เอกสารสินค้า (IM)', _srcIm, (v) => setState(() => _srcIm = v), hint: e ? 'sales, returns, credit / debit notes with cost' : 'ขาย รับคืน ลดหนี้ เพิ่มหนี้ มีต้นทุน'),
          ReportLabel(e ? 'Return reason (returns / credit notes only)' : 'เหตุผลการคืน (เฉพาะคืน/ลดหนี้)'),
          _reasons.isEmpty
              ? Text(e ? '(none set up)' : '(ยังไม่ได้ตั้งค่า)', style: const TextStyle(fontSize: 12, color: ImKit.ink3))
              : Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final x in _reasons)
                    if (x.id != null) ReportChip(x.label(e), _rs.contains(x.id), () => setState(() => _rs.contains(x.id) ? _rs.remove(x.id) : _rs.add(x.id!))),
                ]),
          if (_rs.isNotEmpty) Text(e ? 'Sales are excluded when filtering by reason, so % of sales is blank' : 'เมื่อกรองเหตุผล ยอดขายจะไม่ถูกนับ ช่อง % ของยอดขายจึงว่าง', style: const TextStyle(fontSize: 11.5, color: ImKit.amber)),
          ReportCheck(e ? 'Invoices / notes entered in AR' : 'ใบแจ้งหนี้/เพิ่มหนี้/ลดหนี้ที่บันทึกใน AR', _srcAr, (v) => setState(() => _srcAr = v), hint: e ? 'services — no quantity or cost' : 'งานบริการ — ไม่มีจำนวนและต้นทุน'),
        ]),
        ReportFilterCard(no: 7, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'so_sales_return', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Sales Returns and Credit Notes' : 'การคืนสินค้าและลดหนี้'));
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
    if (r['rk'] == null) {
      return switch (_runRow) {
        'lot' => e ? '(no lot)' : '(ไม่มีล็อต)',
        'reason' || 'reason_cat' => e ? '(no reason given)' : '(ไม่ได้ระบุเหตุผล)',
        _ => e ? '(not specified)' : '(ไม่ระบุ)',
      };
    }
    if ((_runRow == 'reason' || _runRow == 'reason_cat') && r['rk'] == '-') return e ? 'Sales / debit notes (not returns)' : 'ยอดขาย / เพิ่มหนี้ (ไม่ใช่การคืน)';
    if (_runRow == 'reason_cat') return returnReasonCategoryName('${r['rk']}', e);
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

  Widget _toolbar(bool e, List<String> mLabels, List<_R?> mRows, int withRet, int all) {
    const label = TextStyle(fontSize: 12.5, color: ImKit.ink2);
    Widget legend(Color c, String t) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 12, height: 12, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3))),
          const SizedBox(width: 4),
          Text(t, style: const TextStyle(fontSize: 12, color: ImKit.ink2)),
        ]);
    final anyRet = mRows.any((r) => r != null && r.both.abs() >= 0.005);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (mLabels.length > 1 && mLabels.length <= 24 && anyRet)
        Container(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
          margin: const EdgeInsets.only(bottom: 8),
          decoration: BoxDecoration(color: Colors.white, border: Border.all(color: ImKit.line), borderRadius: BorderRadius.circular(8)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Wrap(spacing: 14, runSpacing: 4, children: [legend(_retColor, _kindName('ret', e)), legend(_cnColor, _kindName('cn', e))]),
            const SizedBox(height: 6),
            _StackBars(labels: mLabels, rows: mRows, isEnglish: e),
          ]),
        ),
      Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text(e ? 'Sort:' : 'เรียง:', style: label),
        for (final s in const ['amt', 'pct', 'qty', 'sale', 'code'])
          ReportChip(
              switch (s) {
                'pct' => e ? 'Highest % of sales' : '% ของยอดขายมากไปน้อย',
                'qty' => e ? 'Most qty returned' : 'จำนวนคืนมากไปน้อย',
                'sale' => e ? 'Sales' : 'ยอดขายมากไปน้อย',
                'code' => e ? 'By code' : 'ตามรหัส',
                _ => e ? 'Returns + credit notes' : 'ยอดคืน+ลดหนี้มากไปน้อย',
              },
              _sort == s,
              () => _set(() => _sort = s)),
        const SizedBox(width: 12),
        Text(e ? 'Show:' : 'แสดง:', style: label),
        ReportChip('${e ? 'With returns / notes' : 'มีคืน/ลดหนี้/เพิ่มหนี้'} ($withRet)', _show == 'ret', () => _set(() => _show = 'ret')),
        ReportChip('${e ? 'All' : 'ทั้งหมด'} ($all)', _show == 'all', () => _set(() => _show = 'all')),
        const SizedBox(width: 12),
        legend(_highBg, e ? '% at least 1.5x the overall rate' : '% สูงกว่าค่าเฉลี่ยรวม 1.5 เท่าขึ้นไป'),
      ]),
    ]);
  }

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final base = ArFilter.baseCurrency;
    final all = [
      for (final r in _rows)
        if (r['g_row'] == 0) _R(r, _rowLabel(r, e))
    ];
    final tm = _rows.firstWhere((r) => r['g_row'] == 1, orElse: () => const {});
    final tot = _R(tm, e ? 'Grand total' : 'รวมทั้งสิ้น');
    bool hasRet(_R r) => r.both.abs() >= 0.005 || r.dn.abs() >= 0.005 || r.retQty.abs() >= 0.0001;
    final withRet = all.where(hasRet).length;
    final lines = _show == 'ret' ? all.where(hasRet).toList() : [...all];
    lines.sort((a, b) => switch (_sort) {
          'pct' => (b.bothPct ?? -1).compareTo(a.bothPct ?? -1),
          'qty' => b.retQty.compareTo(a.retQty),
          'sale' => b.sale.compareTo(a.sale),
          'code' => _runRow == 'month' ? (a.rk ?? '').compareTo(b.rk ?? '') : a.label.compareTo(b.label),
          _ => b.both.compareTo(a.both),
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
    final mRows = [for (var i = 0; i < months.length; i++) mm[ym(months[i])] == null ? null : _R(mm[ym(months[i])]!, mLabels[i])];

    final cols = [
      ArCol(_dimName(_runRow, e), 8),
      ArCol(e ? 'Sales' : 'ยอดขาย', 3, fmt: ArFmt.money),
      ArCol(e ? 'Qty sold' : 'จำนวนขาย', 2.2, fmt: ArFmt.qty),
      ArCol(e ? 'Qty returned' : 'จำนวนรับคืน', 2.2, fmt: ArFmt.qty),
      ArCol(e ? '% qty' : '% จำนวน', 1.8, fmt: ArFmt.pct),
      ArCol(_kindName('ret', e), 2.8, fmt: ArFmt.money),
      ArCol(e ? '% returned' : '% คืน', 1.8, fmt: ArFmt.pct),
      ArCol(_kindName('cn', e), 2.8, fmt: ArFmt.money),
      ArCol(e ? '% credit' : '% ลดหนี้', 1.8, fmt: ArFmt.pct),
      ArCol(e ? '% total' : '% รวม', 1.8, fmt: ArFmt.pct),
      ArCol(_kindName('dn', e), 2.6, fmt: ArFmt.money),
      ArCol(e ? 'Net sales' : 'ยอดขายสุทธิ', 3, fmt: ArFmt.money),
      ArCol(e ? 'Cost of returned goods' : 'ต้นทุนของที่รับคืน', 2.8, fmt: ArFmt.money),
      ArCol(e ? 'Docs ret/CN/DN' : 'ใบ คืน/ลด/เพิ่ม', 2.4),
    ];
    const pctCol = 9;
    List<Object?> cellsOf(_R r) => [
          r.label,
          r.sale,
          r.saleQty,
          r.retQty,
          r.qtyPct,
          r.ret,
          r.retPct,
          r.cn,
          r.cnPct,
          r.bothPct,
          r.dn,
          r.net,
          r.retCost,
          r.retDocs + r.cnDocs + r.dnDocs == 0 ? '' : '${r.retDocs} / ${r.cnDocs} / ${r.dnDocs}',
        ];
    final rows = <ArRow>[
      for (final r in lines) ArRow(ArRowKind.detail, cellsOf(r), customerCode: 'K:${r.rk ?? ''}', customerName: r.label),
      if (lines.isNotEmpty) ArRow(ArRowKind.total, cellsOf(tot)),
    ];
    _shown = [...lines, if (lines.isNotEmpty) null];
    final avgPct = tot.bothPct;
    String pctTxt(double? p, String suffix) => p == null ? '' : '${p.toStringAsFixed(2)}% $suffix';
    final ofSales = e ? 'of sales' : 'ของยอดขาย';

    final kpis = [
      ImKpi(e ? 'Sales' : 'ยอดขาย', '${arMoney.format(tot.sale)} $base', '${arNum(tm['sale_docs']).toInt()} ${e ? 'docs' : 'ใบ'}'),
      ImKpi(_kindName('ret', e), arMoney.format(tot.ret), '${pctTxt(tot.retPct, ofSales)} · ${tot.retDocs} ${e ? 'docs' : 'ใบ'}', warn: tot.ret > 0),
      ImKpi(_kindName('cn', e), arMoney.format(tot.cn), '${pctTxt(tot.cnPct, ofSales)} · ${tot.cnDocs} ${e ? 'docs' : 'ใบ'}', warn: tot.cn > 0),
      ImKpi(e ? 'Returns + credit notes' : 'คืน + ลดหนี้ รวม', avgPct == null ? '-' : '${avgPct.toStringAsFixed(2)}%', '${arMoney.format(tot.both)} · ${arNum(tm['ret_customers']).toInt()} ${e ? 'customers' : 'ลูกค้า'}'),
      ImKpi(_kindName('dn', e), arMoney.format(tot.dn), '${tot.dnDocs} ${e ? 'docs' : 'ใบ'}'),
      ImKpi(e ? 'Net sales' : 'ยอดขายสุทธิ', arMoney.format(tot.net), e ? 'sales - returns - credit + debit' : 'ขาย - คืน - ลดหนี้ + เพิ่มหนี้'),
    ];

    return ArReportResult(
      key: const ValueKey('sosalesreturn'),
      kpis: kpis,
      cols: cols,
      rows: rows,
      title: title,
      fileTh: 'การคืนสินค้าและลดหนี้',
      fileEn: 'SalesReturns',
      condition: _runCond,
      summary: [
        '${_kindName('ret', e)} ${arMoney.format(tot.ret)}',
        '${_kindName('cn', e)} ${arMoney.format(tot.cn)}',
        if (avgPct != null) '${e ? 'together' : 'รวม'} ${avgPct.toStringAsFixed(2)}% $ofSales',
        '${_kindName('dn', e)} ${arMoney.format(tot.dn)}',
        if (_bySp) e ? 'split by salesperson share' : 'แบ่งยอดตามสัดส่วนพนักงานขาย',
      ].join(' · '),
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      toolbar: _toolbar(e, mLabels, mRows, withRet, all.length),
      emptyText: _show == 'ret' ? (e ? 'No returns or credit / debit notes match the conditions' : 'ไม่มีการคืนสินค้า ลดหนี้ หรือเพิ่มหนี้ตามเงื่อนไข') : (e ? 'No sales match the conditions' : 'ไม่มียอดขายตามเงื่อนไข'),
      cellBg: (ri, ci) {
        if (ci != pctCol || ri >= _shown.length || _shown[ri] == null || avgPct == null || avgPct <= 0) return null;
        final p = _shown[ri]!.bothPct;
        return p != null && p >= avgPct * 1.5 ? _highBg : null;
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

  void _drill(_R r, bool e) => _showReturnLines(
        params: {..._runParams, 'drill_dim': _runRow, 'drill_key': r.rk ?? ''},
        title: '${_dimName(_runRow, e)}: ${r.label}  ·  ${_ymd(_runFrom, e)} - ${_ymd(_runTo, e)}',
        e: e,
      );

  /// บรรทัดคืน/ลดหนี้/เพิ่มหนี้ + ใบขายที่อ้างถึง — สูงสุด 2,000 บรรทัด
  Future<void> _showReturnLines({required Map<String, String> params, required String title, required bool e}) async {
    List<Map<String, dynamic>>? lines;
    String? err;
    try {
      final j = await soGet('sales_returns/lines', params);
      lines = [for (final x in (j as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
    } catch (ex) {
      err = ex.toString().replaceFirst('Exception: ', '');
    }
    if (!mounted) return;
    final th = ScreenTheme.of(context);
    const w = [80.0, 150.0, 96.0, 170.0, 190.0, 220.0, 80.0, 80.0, 100.0, 110.0, 80.0, 56.0];
    final heads = [
      e ? 'Date' : 'วันที่',
      e ? 'Document' : 'เอกสาร',
      e ? 'Type' : 'ประเภท',
      e ? 'Reason' : 'เหตุผล',
      e ? 'Customer' : 'ลูกค้า',
      e ? 'Item' : 'สินค้า',
      e ? 'Lot' : 'ล็อต',
      e ? 'Qty' : 'จำนวน',
      e ? 'Amount' : 'ยอด',
      e ? 'Sale document' : 'ใบขายที่อ้างถึง',
      e ? 'Sale date' : 'วันที่ขาย',
      e ? 'Days' : 'ห่าง (วัน)',
    ];
    Widget cell(String s, double width, {bool right = false, bool bold = false, Color? color}) => SizedBox(
        width: width,
        child: Text(s, textAlign: right ? TextAlign.right : TextAlign.left, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: bold ? FontWeight.w600 : null, color: color, fontFeatures: right ? const [FontFeature.tabularFigures()] : null)));
    String money(double d) => d < 0 ? '(${arMoney.format(-d)})' : arMoney.format(d);
    final ls = lines ?? const <Map<String, dynamic>>[];
    final sum = ls.fold<double>(0, (a, r) => a + arNum(r['net']));
    final daysList = [for (final r in ls) if (r['days_after_sale'] != null && r['kind'] == 'ret') arNum(r['days_after_sale'])];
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
          width: (MediaQuery.sizeOf(ctx).width - 56).clamp(280.0, 1300.0),
          height: (MediaQuery.sizeOf(ctx).height - 140).clamp(200.0, 640.0),
          child: err != null
              ? Center(child: Text(err, style: const TextStyle(color: ImKit.red)))
              : ls.isEmpty
                  ? Center(child: Text(e ? 'No returns or credit / debit notes' : 'ไม่มีรายการคืน ลดหนี้ หรือเพิ่มหนี้'))
                  : ReportScroll2D(
                      minWidth: w.fold<double>(0, (a, b) => a + b) + 32,
                      builder: (vc) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Container(
                          color: const Color(0xFFF6F8FA),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          child: Row(children: [for (var i = 0; i < w.length; i++) cell(heads[i], w[i], right: i == 7 || i == 8 || i == 11, bold: true)]),
                        ),
                        Expanded(
                          child: ListView.builder(
                            controller: vc,
                            padding: const EdgeInsets.only(right: 12),
                            itemCount: ls.length,
                            itemBuilder: (_, i) {
                              final r = ls[i];
                              final cust = '${r['customer_code'] ?? ''}  ${imName(r, 'customer_name_th', 'customer_name_en', e)}';
                              final item = '${r['item_code'] ?? ''}  ${e && '${r['item_name_en'] ?? ''}'.trim().isNotEmpty ? r['item_name_en'] : r['item_name'] ?? ''}';
                              final doc = '${r['doc_no'] ?? ''}${r['ar_doc_no'] != null && r['ar_doc_no'] != r['doc_no'] ? ' / ${r['ar_doc_no']}' : ''}';
                              final kind = '${r['kind']}';
                              return Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: ImKit.line))),
                                child: Row(children: [
                                  cell(arDate(r['doc_date']), w[0]),
                                  Tooltip(message: imName(r, 'doc_name_thai', 'doc_name_eng', e), child: cell(doc, w[1])),
                                  cell(_kindName(kind, e), w[2], color: kind == 'ret' ? _retColor : (kind == 'cn' ? _cnColor : null)),
                                  Tooltip(
                                      message: imName(r, 'reason_name_thai', 'reason_name_eng', e),
                                      child: cell(r['reason_code'] == null ? '' : '${r['reason_code']}  ${imName(r, 'reason_name_thai', 'reason_name_eng', e)}', w[3])),
                                  cell(cust.trim(), w[4]),
                                  cell(item.trim(), w[5]),
                                  cell('${r['lot_no'] ?? ''}', w[6]),
                                  cell(arNum(r['qty']) == 0 ? '' : arFmt(arNum(r['qty']), const ArCol('', 1, fmt: ArFmt.qty)), w[7], right: true),
                                  cell(money(arNum(r['net'])), w[8], right: true),
                                  cell('${r['ref_doc_no'] ?? ''}', w[9]),
                                  cell(r['ref_doc_date'] == null ? '' : arDate(r['ref_doc_date']), w[10]),
                                  cell(r['days_after_sale'] == null ? '' : '${r['days_after_sale']}', w[11], right: true),
                                ]),
                              );
                            },
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          decoration: const BoxDecoration(border: Border(top: BorderSide(color: ImKit.ink3))),
                          child: Row(children: [
                            cell('${e ? 'Total' : 'รวม'} ${ls.length} ${e ? 'lines' : 'บรรทัด'}${ls.length >= 2000 ? (e ? ' (first 2,000)' : ' (แสดง 2,000 บรรทัดแรก)') : ''}', w.take(8).fold<double>(0, (a, b) => a + b), bold: true),
                            cell(money(sum), w[8], right: true, bold: true),
                            cell(
                                daysList.isEmpty
                                    ? ''
                                    : '${e ? 'avg days sale to return' : 'คืนหลังขายเฉลี่ย'} ${(daysList.fold<double>(0, (a, b) => a + b) / daysList.length).toStringAsFixed(1)} ${e ? 'days' : 'วัน'}',
                                w[9] + w[10] + w[11],
                                bold: true),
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

/// แท่งซ้อนรายเดือน รับคืน / ลดหนี้ (เว้นช่อง 1px ระหว่างชั้น) — ชี้แท่งเพื่อดูยอดและ % ของยอดขาย
class _StackBars extends StatelessWidget {
  final List<String> labels;
  final List<_R?> rows;
  final bool isEnglish;
  const _StackBars({required this.labels, required this.rows, required this.isEnglish});

  @override
  Widget build(BuildContext context) {
    final e = isEnglish;
    double v(_R? r, String k) {
      if (r == null) return 0;
      final x = k == 'ret' ? r.ret : r.cn;
      return x > 0 ? x : 0;
    }

    final maxV = rows.fold<double>(0, (a, r) => v(r, 'ret') + v(r, 'cn') > a ? v(r, 'ret') + v(r, 'cn') : a);
    const h = 84.0;
    return Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
      for (var i = 0; i < labels.length; i++)
        Expanded(
          child: Tooltip(
            message: [
              labels[i],
              '${_kindName('ret', e)}: ${arMoney.format(rows[i]?.ret ?? 0)}',
              '${_kindName('cn', e)}: ${arMoney.format(rows[i]?.cn ?? 0)}',
              '${e ? 'Sales' : 'ยอดขาย'}: ${arMoney.format(rows[i]?.sale ?? 0)}',
              if (rows[i]?.bothPct != null) '${e ? 'Returns + credit' : 'คืน + ลดหนี้'}: ${rows[i]!.bothPct!.toStringAsFixed(2)}%',
            ].join('\n'),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                SizedBox(
                  height: h,
                  child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                    for (final k in const ['cn', 'ret'])
                      if (v(rows[i], k) > 0 && maxV > 0)
                        Container(
                          height: (v(rows[i], k) / maxV * h - 1).clamp(1.0, h),
                          margin: const EdgeInsets.only(top: 1),
                          decoration: BoxDecoration(color: k == 'ret' ? _retColor : _cnColor, borderRadius: BorderRadius.circular(2)),
                        ),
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

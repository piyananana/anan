// lib/po/screens/po_purchase_monthly_screen.dart — ยอดซื้อรายเดือน 12 เดือนและเทียบปีก่อน บนชุดรายงานกลาง
// (user 2026-12-20 — ข้อเสนอรายงานวิเคราะห์การจัดซื้อ ระยะ 1 รายงานที่ 2; ข้อมูลจาก v_purchase_line ชุดเดียวกับตารางไขว้)
//   ซ้าย: เดือนสุดท้าย (12 เดือนย้อนหลังถึงเดือนนี้) · ผู้ขาย · ประเภทธุรกิจ · สินค้า · คลัง · แถวตาม/รายการ/ใบสั่งซื้อ/แหล่งข้อมูล
//   ขวา: ตัวเลขสรุป + กราฟแท่งรายเดือน ปีนี้เทียบ 12 เดือนเดียวกันปีก่อน + ตาราง แถว × 12 เดือน · รวม · ปีก่อน · ผลต่าง ·
//        % เปลี่ยนแปลง · เฉลี่ยต่อเดือน · เดือนที่มียอด · สถานะ (ใหม่ / หยุดซื้อ / เพิ่ม / ลด)
//        กดชื่อแถว = บรรทัดซื้อ 12 เดือน · กดช่องเดือน = เดือนนั้น · กดช่องปีก่อน = บรรทัดซื้อ 12 เดือนของปีก่อน
//   backend: GET /po/purchase_analysis 3 ครั้ง (แถว × เดือน, แถวปีก่อน, เดือนปีก่อน) และ /po/purchase_analysis/lines — ไม่มี API แยก
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../ap/widgets/ap_report_kit.dart';
import '../../cd/services/cd_business_type_service.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../im/widgets/im_report_kit.dart';
import '../../sa/models/sa_company.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../widgets/po_purchase_lines_dialog.dart';
import '../widgets/po_report_kit.dart';

const _rowDims = ['vendor', 'item', 'category', 'brand', 'expense_account', 'vendor_group', 'business_type', 'branch', 'warehouse', 'doc_type', 'po_link'];
const _thMonths = ['ม.ค.', 'ก.พ.', 'มี.ค.', 'เม.ย.', 'พ.ค.', 'มิ.ย.', 'ก.ค.', 'ส.ค.', 'ก.ย.', 'ต.ค.', 'พ.ย.', 'ธ.ค.'];
const _enMonths = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _prevColor = Color(0xFFB8C2CC); // แท่งปีก่อน

String _measureName(String m, bool e) => switch (m) {
      'qty' => e ? 'Quantity (base unit)' : 'จำนวน (หน่วยหลัก)',
      _ => e ? 'Net purchases' : 'ยอดซื้อสุทธิ',
    };

double _v(Map<String, dynamic>? r, String m) {
  if (r == null) return 0;
  return m == 'qty' ? arNum(r['qty']) : arNum(r['net']);
}

/// ชื่อเดือนสั้น: ไทย = พ.ศ. 2 หลัก, อังกฤษ = ค.ศ. 2 หลัก
String _monthLabel(DateTime m, bool e) => '${e ? _enMonths[m.month - 1] : _thMonths[m.month - 1]} ${((e ? m.year : m.year + 543) % 100).toString().padLeft(2, '0')}';

String _statusName(String s, bool e) => switch (s) {
      'new' => e ? 'New' : 'ใหม่',
      'gone' => e ? 'Stopped' : 'หยุดซื้อ',
      'up' => e ? 'Up' : 'เพิ่ม',
      'down' => e ? 'Down' : 'ลด',
      _ => '',
    };

class PoPurchaseMonthlyScreen extends StatefulWidget {
  const PoPurchaseMonthlyScreen({super.key});
  @override
  State<PoPurchaseMonthlyScreen> createState() => _State();
}

class _Line {
  final String? rk;
  final String label;
  final List<double> m;
  final double total, prev, avg;
  final int active; // จำนวนเดือนที่มียอด
  _Line(this.rk, this.label, this.m, this.total, this.prev, this.avg, this.active);
  double get diff => total - prev;
  double? get pct => prev.abs() < 0.005 ? null : diff / prev.abs() * 100;
  String get status => prev.abs() < 0.005 && total.abs() >= 0.005
      ? 'new'
      : total.abs() < 0.005 && prev.abs() >= 0.005
          ? 'gone'
          : diff >= 0.005
              ? 'up'
              : diff <= -0.005
                  ? 'down'
                  : '';
}

class _State extends State<PoPurchaseMonthlyScreen> {
  final _ap = ApFilter();
  final _im = ImFilter()..types.clear();
  final Set<int> _wh = {}, _bt = {};
  static List<ArLookup> _btList = [];
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  DateTime _end = DateTime(DateTime.now().year, DateTime.now().month, 1); // เดือนสุดท้าย (วันที่ 1)
  String _rowDim = 'vendor', _measure = 'net', _sort = 'total', _status = 'all';
  String _kind = 'all', _po = 'all';
  bool _srcIm = true, _srcAp = true, _srcRecv = true, _free = true, _hideZero = true;

  // ผลที่ประมวลผลแล้ว
  List<Map<String, dynamic>> _rows = [], _prevRows = [], _prevMonths = [];
  List<DateTime> _months = [];
  String _runRow = 'vendor', _runCond = '';
  Map<String, String> _runParams = {};
  int _version = 0;

  // แถวในตารางล่าสุด (index ตรงกับ rows ของ ArReportResult) — ใช้กดดูบรรทัด
  List<_Line?> _shown = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _ap.dispose();
    _im.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      _userName = (await AuthService().getAuthHeader())['UserName'] ?? '';
      _company = await CompanyService().fetchCompany();
      await Future.wait([ApFilter.loadLookups(), ImFilter.loadLookups()]);
      if (_btList.isEmpty) {
        try {
          _btList = [
            for (final b in await BusinessTypeService().fetchRows())
              if (b.id != null) ArLookup(b.id!, b.businessTypeCode, b.businessTypeNameThai, b.businessTypeNameEng)
          ];
        } catch (_) {}
      }
    } catch (ex) {
      _error = ex.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _loading = false);
  }

  DateTime get _start => DateTime(_end.year, _end.month - 11, 1);

  // ตัวกรอง (ไม่รวมช่วงวันที่ — ใส่ตอนเรียกแต่ละช่วง)
  Map<String, String> _params() => {
        ..._ap.params(),
        ..._im.params(branch: false, uom: false, warehouse: false),
        if (_wh.isNotEmpty) 'warehouse_ids': _wh.join(','),
        if (_bt.isNotEmpty) 'business_type_ids': _bt.join(','),
        'sources': [if (_srcIm) 'IM', if (_srcAp) 'AP', if (_srcRecv) 'IM_RECV'].join(','),
        if (_kind != 'all') 'line_kind': _kind,
        if (_po != 'all') 'po_link': _po,
        if (!_free) 'include_free': '0',
      };

  String _kindName(String k, bool e) => switch (k) {
        'item' => e ? 'Items only' : 'เฉพาะสินค้า',
        'expense' => e ? 'Expenses only' : 'เฉพาะค่าใช้จ่าย',
        _ => e ? 'Items and expenses' : 'สินค้าและค่าใช้จ่าย',
      };
  String _poName(String k, bool e) => switch (k) {
        'with' => e ? 'With PO' : 'ผ่านใบสั่งซื้อ',
        'without' => e ? 'Without PO' : 'ไม่ผ่านใบสั่งซื้อ',
        _ => e ? 'All' : 'ทั้งหมด',
      };

  Map<String, String> _range(DateTime from, DateTime lastMonth) => {'date_from': arYmd.format(from), 'date_to': arYmd.format(DateTime(lastMonth.year, lastMonth.month + 1, 0))};

  Future<void> _generate() async {
    if (!_srcIm && !_srcAp && !_srcRecv) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_isEnglish ? 'Choose at least one data source' : 'เลือกแหล่งข้อมูลอย่างน้อย 1 แหล่ง'), backgroundColor: Colors.red));
      return;
    }
    setState(() => _generating = true);
    try {
      final p = _params();
      final start = _start, end = _end;
      final cur = _range(start, end);
      final prev = _range(DateTime(start.year - 1, start.month, 1), DateTime(end.year - 1, end.month, 1));
      final res = await Future.wait([
        poGet('purchase_analysis', {...p, ...cur, 'row_dim': _rowDim, 'col_dim': 'month'}),
        poGet('purchase_analysis', {...p, ...prev, 'row_dim': _rowDim, 'col_dim': 'none'}),
        poGet('purchase_analysis', {...p, ...prev, 'row_dim': 'month', 'col_dim': 'none'}),
      ]);
      if (!mounted) return;
      List<Map<String, dynamic>> rowsOf(dynamic j) => [for (final x in (j['rows'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
      final e = _isEnglish;
      setState(() {
        _rows = rowsOf(res[0]);
        _prevRows = rowsOf(res[1]);
        _prevMonths = rowsOf(res[2]);
        _months = [for (var i = 0; i < 12; i++) DateTime(start.year, start.month + i, 1)];
        _runRow = _rowDim;
        _runParams = p;
        _generated = true;
        _runCond = [
          '${_monthLabel(_months.first, e)} - ${_monthLabel(_months.last, e)} ${e ? 'vs' : 'เทียบ'} ${_monthLabel(DateTime(start.year - 1, start.month), e)} - ${_monthLabel(DateTime(end.year - 1, end.month), e)}',
          '${e ? 'Rows' : 'แถว'}: ${purchaseDimName(_rowDim, e)}',
          _ap.label(e),
          _bt.isEmpty ? '' : '${e ? 'Business type' : 'ประเภทธุรกิจ'}: ${_btList.where((x) => _bt.contains(x.id)).map((x) => x.code).join(', ')}',
          _im.label(e, warehouse: false),
          PoWarehouseCard.label2(_wh, e),
          if (_kind != 'all') _kindName(_kind, e),
          if (_po != 'all') _poName(_po, e),
          if (!(_srcIm && _srcAp && _srcRecv))
            '${e ? 'Source' : 'แหล่งข้อมูล'}: ${[
              if (_srcIm) e ? 'stock purchases billed' : 'ซื้อสินค้าที่ตั้งหนี้แล้ว',
              if (_srcAp) e ? 'entered in AP' : 'บันทึกใน AP',
              if (_srcRecv) e ? 'received, not billed' : 'รับของรอใบแจ้งหนี้',
            ].join(', ')}',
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
        'ap': _ap.toPreset(),
        'im': _im.toPreset(),
        'wh': _wh.toList(),
        'bt': _bt.toList(),
        'r': _rowDim,
        'm': _measure,
        's': _sort,
        'k': _kind,
        'po': _po,
        'src': [_srcIm, _srcAp, _srcRecv],
        'free': _free,
        'hz': _hideZero,
      };
  void _applyPreset(Map<String, dynamic> p) {
    Set<int> ints(Object? v) => {...((v as List?) ?? const []).map((x) => (x as num).toInt())};
    setState(() {
      if (p['ap'] is Map) _ap.applyPreset(Map<String, dynamic>.from(p['ap'] as Map));
      if (p['im'] is Map) _im.applyPreset(Map<String, dynamic>.from(p['im'] as Map));
      _wh
        ..clear()
        ..addAll(ints(p['wh']));
      _bt
        ..clear()
        ..addAll(ints(p['bt']));
      _rowDim = _rowDims.contains(p['r']) ? '${p['r']}' : 'vendor';
      _measure = const ['net', 'qty'].contains(p['m']) ? '${p['m']}' : 'net';
      _sort = const ['total', 'up', 'down', 'code'].contains(p['s']) ? '${p['s']}' : 'total';
      _kind = '${p['k'] ?? 'all'}';
      _po = '${p['po'] ?? 'all'}';
      final src = (p['src'] as List?) ?? const [true, true, true];
      _srcIm = src.isNotEmpty && src[0] == true;
      _srcAp = src.length > 1 && src[1] == true;
      _srcRecv = src.length > 2 && src[2] == true;
      _free = p['free'] != false;
      _hideZero = p['hz'] != false;
    });
    _generate();
  }

  Widget _periodCard(bool e) {
    final now = DateTime.now();
    final thisM = DateTime(now.year, now.month, 1);
    final presets = <(String, DateTime)>[
      (e ? 'To this month' : 'ถึงเดือนนี้', thisM),
      (e ? 'To last month' : 'ถึงเดือนก่อน', DateTime(now.year, now.month - 1, 1)),
      (e ? 'This year (Jan-Dec)' : 'ปีนี้ (ม.ค.-ธ.ค.)', DateTime(now.year, 12, 1)),
      (e ? 'Last year (Jan-Dec)' : 'ปีก่อน (ม.ค.-ธ.ค.)', DateTime(now.year - 1, 12, 1)),
    ];
    final years = [for (var y = now.year + 1; y >= now.year - 6; y--) y];
    InputDecoration deco(String l) => InputDecoration(labelText: l, isDense: true, border: const OutlineInputBorder(), contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10));
    final s = _start;
    return ReportFilterCard(no: 1, title: e ? 'Period (12 months)' : 'ช่วงเวลา (12 เดือน)', color: ImKit.gDoc, children: [
      ReportLabel(e ? 'Last month of the 12 (by bill date; receipt date if not billed)' : 'เดือนสุดท้ายของ 12 เดือน (ตามวันที่ตั้งหนี้ ยังไม่ตั้งหนี้ใช้วันที่รับของ)'),
      Row(children: [
        Expanded(
          flex: 3,
          child: DropdownButtonFormField<int>(
            value: _end.month,
            isExpanded: true,
            decoration: deco(e ? 'Month' : 'เดือน'),
            items: [for (var m = 1; m <= 12; m++) DropdownMenuItem(value: m, child: Text(e ? _enMonths[m - 1] : _thMonths[m - 1], style: const TextStyle(fontSize: 13)))],
            onChanged: (m) => setState(() => _end = DateTime(_end.year, m ?? _end.month, 1)),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          flex: 3,
          child: DropdownButtonFormField<int>(
            value: years.contains(_end.year) ? _end.year : null,
            isExpanded: true,
            decoration: deco(e ? 'Year' : 'ปี'),
            items: [for (final y in years) DropdownMenuItem(value: y, child: Text(e ? '$y' : '${y + 543}', style: const TextStyle(fontSize: 13)))],
            onChanged: (y) => setState(() => _end = DateTime(y ?? _end.year, _end.month, 1)),
          ),
        ),
      ]),
      Wrap(spacing: 4, runSpacing: 4, children: [
        for (final p in presets) ReportChip(p.$1, _end == p.$2, () => setState(() => _end = p.$2)),
      ]),
      Text(
          '${e ? 'Covers' : 'ครอบคลุม'} ${_monthLabel(s, e)} - ${_monthLabel(_end, e)} · ${e ? 'compared with' : 'เทียบกับ'} ${_monthLabel(DateTime(s.year - 1, s.month), e)} - ${_monthLabel(DateTime(_end.year - 1, _end.month), e)}',
          style: const TextStyle(fontSize: 11.5, color: ImKit.ink2)),
    ]);
  }

  List<Widget> _filters(bool e) => [
        // key ตามเดือน: DropdownButtonFormField จำค่าแรกไว้ — กดปุ่มลัดแล้วต้องสร้างใหม่
        KeyedSubtree(key: ValueKey('p${_end.year}-${_end.month}'), child: _periodCard(e)),
        ApFilterCard(filter: _ap, no: 2, isEnglish: e, onChanged: () => setState(() {})),
        ReportFilterCard(no: 3, title: e ? 'Vendor classification' : 'จำแนกผู้ขาย', color: ImKit.gParty, children: [
          ReportLabel(e ? 'Business type' : 'ประเภทธุรกิจ'),
          _btList.isEmpty
              ? Text(e ? '(none set up)' : '(ยังไม่ได้ตั้งค่า)', style: const TextStyle(fontSize: 12, color: ImKit.ink3))
              : Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final x in _btList) ReportChip(x.label(e), _bt.contains(x.id), () => setState(() => _bt.contains(x.id) ? _bt.remove(x.id) : _bt.add(x.id))),
                ]),
        ]),
        ImItemFilterCard(filter: _im, no: 4, isEnglish: e, onChanged: () => setState(() {}), showCosting: false, showBrand: true),
        PoWarehouseCard(no: 5, isEnglish: e, selected: _wh, onChanged: () => setState(() {}), label: e ? 'Warehouse (stock purchases only)' : 'คลัง (เฉพาะซื้อสินค้า)'),
        ReportFilterCard(no: 6, title: e ? 'Layout' : 'รูปแบบ', color: ImKit.gMore, children: [
          ReportLabel(e ? 'Rows by' : 'แถวตาม'),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final d in _rowDims) ReportChip(purchaseDimName(d, e), _rowDim == d, () => setState(() => _rowDim = d)),
          ]),
          ReportLabel(e ? 'Lines' : 'รายการ'),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final k in const ['all', 'item', 'expense']) ReportChip(_kindName(k, e), _kind == k, () => setState(() => _kind = k)),
          ]),
          ReportLabel(e ? 'Purchase order' : 'ใบสั่งซื้อ'),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final k in const ['all', 'with', 'without']) ReportChip(_poName(k, e), _po == k, () => setState(() => _po = k)),
          ]),
          ReportLabel(e ? 'Data sources' : 'แหล่งข้อมูล'),
          ReportCheck(e ? 'Stock purchases billed (IM)' : 'ซื้อสินค้าที่ตั้งหนี้แล้ว (IM)', _srcIm, (v) => setState(() => _srcIm = v)),
          ReportCheck(e ? 'Bills entered in AP' : 'ใบตั้งหนี้/ลดหนี้ที่บันทึกใน AP', _srcAp, (v) => setState(() => _srcAp = v), hint: e ? 'expenses, services, consignment settlement' : 'ค่าใช้จ่าย งานบริการ ตัดฝากขาย'),
          ReportCheck(e ? 'Received, not yet billed' : 'รับของแล้วรอใบแจ้งหนี้', _srcRecv, (v) => setState(() => _srcRecv = v), hint: e ? 'valued at the price entered on receipt' : 'มูลค่าตามราคาที่กรอกตอนรับ'),
          ReportCheck(e ? 'Include free goods' : 'รวมของแถม', _free, (v) => setState(() => _free = v)),
        ]),
        ReportFilterCard(no: 7, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'po_purchase_monthly', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Monthly Purchases and Prior Year' : 'ยอดซื้อรายเดือนและเทียบปีก่อน'));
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

  String _rowLabel(Map<String, dynamic> r, bool e) {
    if (r['rk'] == null) return e ? '(not specified)' : '(ไม่ระบุ)';
    final code = '${r['rcode'] ?? ''}'.trim();
    final th = '${r['rname'] ?? ''}'.trim(), en = '${r['rname_en'] ?? ''}'.trim();
    final name = e && en.isNotEmpty ? en : th;
    return code.isEmpty ? name : (name.isEmpty || name == code ? code : '$code  $name');
  }

  String _ym(DateTime m) => '${m.year}-${m.month.toString().padLeft(2, '0')}';

  _Line _line(String? rk, String label, List<double> m, double prev) {
    final total = m.fold<double>(0, (a, b) => a + b);
    return _Line(rk, label, m, total, prev, total / 12, m.where((x) => x.abs() >= 0.005).length);
  }

  Widget _chip(String label, bool on, VoidCallback tap) => ReportChip(
      label,
      on,
      () => setState(() {
            tap();
            _version++;
          }));

  Widget _toolbar(bool e, List<double> cur, List<double> prev, Color bar) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _MonthBars(
          cur: cur,
          prev: prev,
          labels: [for (final m in _months) _monthLabel(m, e)],
          prevLabels: [for (final m in _months) _monthLabel(DateTime(m.year - 1, m.month), e)],
          color: bar,
          fmt: (v) => _measure == 'qty' ? arFmt(v, const ArCol('', 1, fmt: ArFmt.qty)) : arMoney.format(v),
        ),
        const SizedBox(height: 6),
        Row(children: [
          Container(width: 12, height: 12, decoration: BoxDecoration(color: bar, borderRadius: BorderRadius.circular(2))),
          const SizedBox(width: 4),
          Text(e ? 'These 12 months' : '12 เดือนนี้', style: const TextStyle(fontSize: 12, color: ImKit.ink2)),
          const SizedBox(width: 14),
          Container(width: 12, height: 12, decoration: BoxDecoration(color: _prevColor, borderRadius: BorderRadius.circular(2))),
          const SizedBox(width: 4),
          Text(e ? 'Same months last year' : 'เดือนเดียวกันปีก่อน', style: const TextStyle(fontSize: 12, color: ImKit.ink2)),
        ]),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Text(e ? 'Show:' : 'แสดง:', style: const TextStyle(fontSize: 12.5, color: ImKit.ink2)),
          for (final m in const ['net', 'qty']) _chip(_measureName(m, e), _measure == m, () => _measure = m),
          const SizedBox(width: 12),
          Text(e ? 'Sort:' : 'เรียง:', style: const TextStyle(fontSize: 12.5, color: ImKit.ink2)),
          for (final s in const ['total', 'up', 'down', 'code'])
            _chip(
                switch (s) {
                  'up' => e ? 'Biggest increase' : 'เพิ่มมากก่อน',
                  'down' => e ? 'Biggest decrease' : 'ลดมากก่อน',
                  'code' => e ? 'By code' : 'ตามรหัส',
                  _ => e ? 'Highest total' : 'ยอดรวมมากไปน้อย',
                },
                _sort == s,
                () => _sort = s),
          const SizedBox(width: 12),
          Text(e ? 'Status:' : 'สถานะ:', style: const TextStyle(fontSize: 12.5, color: ImKit.ink2)),
          for (final s in const ['all', 'new', 'gone', 'up', 'down']) _chip(s == 'all' ? (e ? 'All' : 'ทั้งหมด') : _statusName(s, e), _status == s, () => _status = s),
          const SizedBox(width: 12),
          _chip(e ? 'Hide rows with no purchases' : 'ซ่อนแถวที่ไม่มียอด', _hideZero, () => _hideZero = !_hideZero),
        ]),
      ]);

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final base = ApFilter.baseCurrency;
    final m = _measure;
    final keys = [for (final d in _months) _ym(d)];
    final cells = <String, Map<String, dynamic>>{
      for (final r in _rows)
        if (r['g_row'] == 0 && r['g_col'] == 0) '${r['rk']}\u0001${r['ck']}': r,
    };
    final colTot = {
      for (final r in _rows)
        if (r['g_row'] == 1 && r['g_col'] == 0) '${r['ck']}': r
    };
    final prevBy = {
      for (final r in _prevRows)
        if (r['g_row'] == 0) '${r['rk']}': r
    };
    final prevTotal = _prevRows.firstWhere((r) => r['g_row'] == 1, orElse: () => const {});
    final prevMonth = {
      for (final r in _prevMonths)
        if (r['g_row'] == 0) '${r['rk']}': r
    };
    // แถวปีนี้ + แถวที่มีแต่ปีก่อน (หยุดซื้อ)
    final curKeys = <String>{};
    final lines = <_Line>[];
    for (final r in _rows) {
      if (r['g_row'] != 0 || r['g_col'] != 1) continue;
      curKeys.add('${r['rk']}');
      lines.add(_line(r['rk'] == null ? null : '${r['rk']}', _rowLabel(r, e), [for (final k in keys) _v(cells['${r['rk']}\u0001$k'], m)], _v(prevBy['${r['rk']}'], m)));
    }
    for (final r in _prevRows) {
      if (r['g_row'] != 0 || curKeys.contains('${r['rk']}')) continue;
      lines.add(_line(r['rk'] == null ? null : '${r['rk']}', _rowLabel(r, e), List.filled(12, 0), _v(r, m)));
    }
    if (_hideZero) lines.removeWhere((l) => l.total.abs() < 0.005 && l.prev.abs() < 0.005);
    if (_status != 'all') lines.removeWhere((l) => l.status != _status);
    lines.sort((a, b) => switch (_sort) {
          'code' => a.label.compareTo(b.label),
          'up' => b.diff.compareTo(a.diff),
          'down' => a.diff.compareTo(b.diff),
          _ => b.total.compareTo(a.total),
        });
    final tot = _line(null, e ? 'Grand total' : 'รวมทั้งสิ้น', [for (final k in keys) _v(colTot[k], m)], _v(prevTotal, m));
    final prevM = [for (final d in _months) _v(prevMonth[_ym(DateTime(d.year - 1, d.month))], m)];

    final fmt = m == 'qty' ? ArFmt.qty : ArFmt.money;
    final cols = [
      ArCol(purchaseDimName(_runRow, e), 8),
      for (final d in _months) ArCol(_monthLabel(d, e), 2.6, fmt: fmt),
      ArCol(e ? 'Total 12 months' : 'รวม 12 เดือน', 3.0, fmt: fmt),
      ArCol(e ? 'Prior year' : 'ปีก่อน', 3.0, fmt: fmt),
      ArCol(e ? 'Change' : 'ผลต่าง', 2.8, fmt: fmt),
      ArCol(e ? '% change' : '% เปลี่ยนแปลง', 2.2, fmt: ArFmt.pct),
      ArCol(e ? 'Avg / month' : 'เฉลี่ย/เดือน', 2.7, fmt: fmt),
      ArCol(e ? 'Months' : 'เดือนที่มียอด', 1.8, fmt: ArFmt.int),
      ArCol(e ? 'Status' : 'สถานะ', 1.9),
    ];
    List<Object?> cellsOf(_Line l, {bool total = false}) => [l.label, ...l.m, l.total, l.prev, l.diff, l.pct, l.avg, l.active, total ? '' : _statusName(l.status, e)];
    final rows = <ArRow>[
      for (final l in lines) ArRow(ArRowKind.detail, cellsOf(l), customerCode: 'K:${l.rk ?? ''}', customerName: l.label, color: l.status == 'gone' ? ImKit.red : null),
      if (lines.isNotEmpty) ArRow(ArRowKind.total, cellsOf(tot, total: true)),
    ];
    _shown = [...lines, if (lines.isNotEmpty) null];

    // ตัวเลขสรุป
    String fv(double v) => m == 'qty' ? arFmt(v, const ArCol('', 1, fmt: ArFmt.qty)) : arMoney.format(v);
    final best = [for (var i = 0; i < 12; i++) (i, tot.m[i])].reduce((a, b) => b.$2 > a.$2 ? b : a);
    final all = [
      ..._rows.where((r) => r['g_row'] == 0 && r['g_col'] == 1).map((r) => _line(null, '', [for (final k in keys) _v(cells['${r['rk']}\u0001$k'], m)], _v(prevBy['${r['rk']}'], m))),
      ..._prevRows.where((r) => r['g_row'] == 0 && !curKeys.contains('${r['rk']}')).map((r) => _line(null, '', List.filled(12, 0), _v(r, m))),
    ];
    final nNew = all.where((l) => l.status == 'new').length, nGone = all.where((l) => l.status == 'gone').length;
    final kpis = [
      ImKpi('${_measureName(m, e)} ${e ? '12 months' : '12 เดือน'}', m == 'qty' ? fv(tot.total) : '${fv(tot.total)} $base', '${e ? 'avg' : 'เฉลี่ย'} ${fv(tot.avg)} ${e ? 'per month' : 'ต่อเดือน'}'),
      ImKpi(e ? 'Same months last year' : '12 เดือนเดียวกันปีก่อน', fv(tot.prev), tot.pct == null ? (e ? 'no purchases last year' : 'ปีก่อนไม่มียอด') : '${tot.diff >= 0 ? '+' : ''}${tot.pct!.toStringAsFixed(1)}% (${tot.diff >= 0 ? '+' : ''}${fv(tot.diff)})'),
      ImKpi(e ? 'Highest month' : 'เดือนที่ซื้อสูงสุด', _monthLabel(_months[best.$1], e), fv(best.$2)),
      ImKpi('${purchaseDimName(_runRow, e)} ${e ? 'new this year' : 'ใหม่ปีนี้'}', '$nNew', e ? 'no purchases in the prior year' : 'ปีก่อนไม่มียอด'),
      ImKpi('${purchaseDimName(_runRow, e)} ${e ? 'stopped' : 'หยุดซื้อ'}', '$nGone', e ? 'bought last year, not in these 12 months' : 'ปีก่อนมียอด 12 เดือนนี้ไม่มี', warn: nGone > 0),
    ];

    return ArReportResult(
      key: const ValueKey('popurchasemonthly'),
      kpis: kpis,
      cols: cols,
      rows: rows,
      title: title,
      fileTh: 'ยอดซื้อรายเดือนเทียบปีก่อน',
      fileEn: 'MonthlyPurchases',
      condition: _runCond,
      summary: [
        '${_measureName(m, e)} ${fv(tot.total)}${m == 'qty' ? '' : ' $base'}',
        '${e ? 'prior year' : 'ปีก่อน'} ${fv(tot.prev)}',
        '${lines.length} ${e ? 'rows' : 'แถว'}',
      ].join(' · '),
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      toolbar: _toolbar(e, tot.m, prevM, ScreenTheme.of(context).bar),
      emptyText: e ? 'No purchases in these periods' : 'ไม่มียอดซื้อในช่วงนี้',
      onCell: (ri, ci) {
        if (ri >= _shown.length || _shown[ri] == null) return;
        final l = _shown[ri]!;
        if (ci >= 1 && ci <= 12) {
          final d = _months[ci - 1];
          _drill(l, e, DateTime(d.year, d.month, 1), DateTime(d.year, d.month + 1, 0), _monthLabel(d, e));
        } else if (ci == 14) {
          final s = _months.first, t = _months.last;
          _drill(l, e, DateTime(s.year - 1, s.month, 1), DateTime(t.year - 1, t.month + 1, 0), e ? 'prior year' : 'ปีก่อน');
        } else {
          _drill(l, e, null, null, null);
        }
      },
      onCustomer: (code, name) {
        final l = lines.firstWhere((x) => 'K:${x.rk ?? ''}' == code, orElse: () => _line(code.replaceFirst('K:', ''), name, List.filled(12, 0), 0));
        _drill(l, e, null, null, null);
      },
    );
  }

  void _drill(_Line l, bool e, DateTime? from, DateTime? to, String? periodLabel) {
    final s = _months.first, t = _months.last;
    showPurchaseLines(context,
        params: {
          ..._runParams,
          'date_from': arYmd.format(from ?? s),
          'date_to': arYmd.format(to ?? DateTime(t.year, t.month + 1, 0)),
          'drill_dim': _runRow,
          'drill_key': l.rk ?? '',
        },
        title: '${purchaseDimName(_runRow, e)}: ${l.label}${periodLabel == null ? '' : '  ·  $periodLabel'}',
        isEnglish: e);
  }
}

/// กราฟแท่งรายเดือน 2 ชุด (12 เดือนนี้ สีของเมนู / เดือนเดียวกันปีก่อน สีเทา) แท่งคู่ต่อเดือน — ชี้แท่งเพื่อดูค่า
class _MonthBars extends StatelessWidget {
  final List<double> cur, prev;
  final List<String> labels, prevLabels;
  final Color color;
  final String Function(double) fmt;
  const _MonthBars({required this.cur, required this.prev, required this.labels, required this.prevLabels, required this.color, required this.fmt});

  @override
  Widget build(BuildContext context) {
    final maxV = [...cur, ...prev].fold<double>(0, (a, b) => b.abs() > a ? b.abs() : a);
    const h = 84.0;
    Widget bar(double v, Color c, String tip) => Expanded(
          child: Tooltip(
            message: '$tip: ${fmt(v)}',
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 1),
                height: maxV <= 0 ? 0 : (v.abs() / maxV * h).clamp(v == 0 ? 0.0 : 2.0, h),
                decoration: BoxDecoration(color: v < 0 ? const Color(0xFFE4A9A3) : c, borderRadius: const BorderRadius.vertical(top: Radius.circular(3))),
              ),
            ),
          ),
        );
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
      decoration: BoxDecoration(color: Colors.white, border: Border.all(color: ImKit.line), borderRadius: BorderRadius.circular(8)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (var i = 0; i < cur.length; i++)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                SizedBox(height: h, child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [bar(prev[i], _prevColor, prevLabels[i]), bar(cur[i], color, labels[i])])),
                Container(height: 1, color: ImKit.ink3),
                const SizedBox(height: 3),
                Text(labels[i], maxLines: 1, overflow: TextOverflow.clip, style: const TextStyle(fontSize: 10.5, color: ImKit.ink2)),
              ]),
            ),
          ),
      ]),
    );
  }
}

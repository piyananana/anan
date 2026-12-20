// lib/po/screens/po_purchase_analysis_screen.dart — วิเคราะห์การซื้อ (ตารางไขว้) บนชุดรายงานกลาง
// (user 2026-12-20 — ข้อเสนอรายงานวิเคราะห์การจัดซื้อ ระยะ 1 รายงานที่ 1; ข้อมูลจาก v_purchase_line ชุดเดียว ไม่นับซ้ำ IM/AP)
//   ซ้าย: ช่วงวันที่ · ผู้ขาย (ตัวกรองมาตรฐาน AP) · ประเภทธุรกิจ · สินค้า · คลัง
//         · รูปแบบ: แถวตาม 12 มิติ × คอลัมน์ (ไม่แยก/เดือน/ไตรมาส/ปี/ประเภทเอกสาร/สาขา) · แหล่งข้อมูล · สินค้า/ค่าใช้จ่าย · PO · ของแถม
//   ขวา: ตัวเลขสรุป (ยอดซื้อสุทธิ ผ่าน PO รอใบแจ้งหนี้ ส่งคืน/ลดหนี้ เอกสาร/ผู้ขาย) + ตาราง/PDF/Excel
//        คอลัมน์ "ไม่แยก" = ตัววัดครบชุด · แยกคอลัมน์ = ตัววัดที่เลือก 1 ตัวต่อช่อง + รวม · กดแถวเพื่อดูบรรทัดซื้อ
//   backend: GET /po/purchase_analysis, /po/purchase_analysis/lines (controllers/po/poPurchaseAnalysisController.js)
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

/// มิติของแถว (ต้องตรงกับ DIMS ใน poPurchaseAnalysisController.js)
const _rowDims = ['vendor', 'vendor_group', 'business_type', 'item', 'category', 'brand', 'expense_account', 'branch', 'warehouse', 'doc_type', 'po_link', 'month'];
String _colName(String d, bool e) => switch (d) {
      'none' => e ? 'None' : 'ไม่แยก',
      'month' => e ? 'Month' : 'เดือน',
      'quarter' => e ? 'Quarter' : 'ไตรมาส',
      'year' => e ? 'Year' : 'ปี',
      'doc_type' => e ? 'Doc type' : 'ประเภทเอกสาร',
      'branch' => e ? 'Branch' : 'สาขา',
      _ => d,
    };
String _measureName(String m, bool e) => switch (m) {
      'net' => e ? 'Net purchases' : 'ยอดซื้อสุทธิ',
      'qty' => e ? 'Quantity' : 'จำนวน',
      'gross' => e ? 'Before discount' : 'ก่อนส่วนลด',
      'po_pct' => e ? '% via PO' : '% ผ่าน PO',
      'docs' => e ? 'Documents' : 'จำนวนเอกสาร',
      _ => m,
    };

double _v(Map<String, dynamic> r, String m) {
  final net = arNum(r['net']);
  return switch (m) {
    'qty' => arNum(r['qty']),
    'gross' => arNum(r['gross']),
    'po_pct' => net.abs() < 0.005 ? 0 : arNum(r['po_net']) / net * 100,
    'docs' => arNum(r['docs']),
    _ => net,
  };
}

class PoPurchaseAnalysisScreen extends StatefulWidget {
  const PoPurchaseAnalysisScreen({super.key});
  @override
  State<PoPurchaseAnalysisScreen> createState() => _State();
}

class _State extends State<PoPurchaseAnalysisScreen> {
  final _ap = ApFilter();
  final _im = ImFilter()..types.clear();
  final Set<int> _wh = {}, _bt = {};
  static List<ArLookup> _btList = [];
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  DateTime _from = DateTime(DateTime.now().year, 1, 1), _to = DateTime.now();
  String _rowDim = 'vendor', _colDim = 'none', _measure = 'net', _sort = 'value';
  String _kind = 'all', _po = 'all'; // all / item / expense · all / with / without
  bool _srcIm = true, _srcAp = true, _srcRecv = true, _free = true;

  // ผลที่ประมวลผลแล้ว (มิติ/คอลัมน์ ณ ตอนกด — เปลี่ยนตัวเลือกแล้วยังไม่กดไม่กระทบตาราง)
  List<Map<String, dynamic>> _rows = [];
  String _runRow = 'vendor', _runCol = 'none', _runCond = '';
  Map<String, String> _runParams = {};
  int _version = 0;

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

  Map<String, String> _params() => {
        'date_from': arYmd.format(_from),
        'date_to': arYmd.format(_to),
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

  Future<void> _generate() async {
    if (!_srcIm && !_srcAp && !_srcRecv) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_isEnglish ? 'Choose at least one data source' : 'เลือกแหล่งข้อมูลอย่างน้อย 1 แหล่ง'), backgroundColor: Colors.red));
      return;
    }
    setState(() => _generating = true);
    try {
      final p = _params();
      final j = await poGet('purchase_analysis', {...p, 'row_dim': _rowDim, 'col_dim': _colDim});
      if (!mounted) return;
      final e = _isEnglish;
      setState(() {
        _rows = [for (final x in (j['rows'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        _runRow = _rowDim;
        _runCol = _colDim;
        _runParams = p;
        _generated = true;
        _runCond = [
          '${e ? 'Date' : 'วันที่'} ${arDmy.format(_from)} - ${arDmy.format(_to)}',
          '${e ? 'Rows' : 'แถว'}: ${purchaseDimName(_rowDim, e)}${_colDim == 'none' ? '' : ' × ${_colName(_colDim, e)}'}',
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
        'c': _colDim,
        'm': _measure,
        'k': _kind,
        'po': _po,
        'src': [_srcIm, _srcAp, _srcRecv],
        'free': _free,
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
      _colDim = '${p['c'] ?? 'none'}';
      _measure = '${p['m'] ?? 'net'}';
      _kind = '${p['k'] ?? 'all'}';
      _po = '${p['po'] ?? 'all'}';
      final src = (p['src'] as List?) ?? const [true, true, true];
      _srcIm = src.isNotEmpty && src[0] == true;
      _srcAp = src.length > 1 && src[1] == true;
      _srcRecv = src.length > 2 && src[2] == true;
      _free = p['free'] != false;
    });
    _generate();
  }

  List<Widget> _filters(bool e) => [
        ArDateRangeCard(
            no: 1,
            isEnglish: e,
            label: e ? 'Purchase date (bill / credit note date; receipt date if not billed)' : 'วันที่ซื้อ (วันที่ตั้งหนี้ / ลดหนี้; ยังไม่ตั้งหนี้ใช้วันที่รับของ)',
            from: _from,
            to: _to,
            onChanged: (a, b) => setState(() {
                  _from = a;
                  _to = b;
                })),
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
          ReportLabel(e ? 'Columns by' : 'คอลัมน์ตาม'),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final d in const ['none', 'month', 'quarter', 'year', 'doc_type', 'branch']) ReportChip(_colName(d, e), _colDim == d, () => setState(() => _colDim = d)),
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
          ReportCheck(e ? 'Stock purchases billed (IM)' : 'ซื้อสินค้าที่ตั้งหนี้แล้ว (IM)', _srcIm, (v) => setState(() => _srcIm = v),
              hint: e ? 'credit/cash purchase, returns, vendor credit/debit notes' : 'รับสินค้าเชื่อ/เงินสด ส่งคืน ส่วนลดรับ เพิ่มหนี้'),
          ReportCheck(e ? 'Bills entered in AP' : 'ใบตั้งหนี้/ลดหนี้ที่บันทึกใน AP', _srcAp, (v) => setState(() => _srcAp = v),
              hint: e ? 'expenses, services, consignment settlement' : 'ค่าใช้จ่าย งานบริการ ตัดฝากขาย'),
          ReportCheck(e ? 'Received, not yet billed' : 'รับของแล้วรอใบแจ้งหนี้', _srcRecv, (v) => setState(() => _srcRecv = v),
              hint: e ? 'valued at the price entered on receipt' : 'มูลค่าตามราคาที่กรอกตอนรับ'),
          ReportCheck(e ? 'Include free goods' : 'รวมของแถม', _free, (v) => setState(() => _free = v)),
        ]),
        ReportFilterCard(no: 7, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'po_purchase_analysis', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Purchase Analysis' : 'วิเคราะห์การซื้อ'));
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
    if (_runRow == 'month') return code;
    return code.isEmpty ? name : (name.isEmpty || name == code ? code : '$code  $name');
  }

  Widget _toolbar(bool e) => Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        if (_runCol != 'none') ...[
          Text(e ? 'Show:' : 'แสดง:', style: const TextStyle(fontSize: 12.5, color: ImKit.ink2)),
          for (final m in const ['net', 'qty', 'gross', 'po_pct', 'docs'])
            ReportChip(
                _measureName(m, e),
                _measure == m,
                () => setState(() {
                      _measure = m;
                      _version++;
                    })),
          const SizedBox(width: 12),
        ],
        Text(e ? 'Sort:' : 'เรียง:', style: const TextStyle(fontSize: 12.5, color: ImKit.ink2)),
        ReportChip(
            e ? 'Highest first' : 'มากไปน้อย',
            _sort == 'value',
            () => setState(() {
                  _sort = 'value';
                  _version++;
                })),
        ReportChip(
            e ? 'By code' : 'ตามรหัส',
            _sort == 'code',
            () => setState(() {
                  _sort = 'code';
                  _version++;
                })),
      ]);

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final base = ApFilter.baseCurrency;
    final total = _rows.firstWhere((r) => r['g_row'] == 1 && r['g_col'] == 1, orElse: () => const {});
    final rowTot = [
      for (final r in _rows)
        if (r['g_row'] == 0 && r['g_col'] == 1) r
    ];
    final cols = _runCol == 'none'
        ? <String>[]
        : ([
            for (final r in _rows)
              if (r['g_row'] == 1 && r['g_col'] == 0) '${r['ck'] ?? ''}'
          ]..sort());
    final cells = <String, Map<String, dynamic>>{
      for (final r in _rows)
        if (r['g_row'] == 0 && r['g_col'] == 0) '${r['rk']}\u0001${r['ck']}': r,
    };
    final colTot = {
      for (final r in _rows)
        if (r['g_row'] == 1 && r['g_col'] == 0) '${r['ck']}': r
    };
    final sortM = _runCol == 'none' ? 'net' : _measure;
    rowTot.sort((a, b) => _sort == 'code' ? _rowLabel(a, e).compareTo(_rowLabel(b, e)) : _v(b, sortM).compareTo(_v(a, sortM)));
    if (_runRow == 'month' && _sort == 'code') rowTot.sort((a, b) => '${a['rk']}'.compareTo('${b['rk']}'));

    final tNet = arNum(total['net']);
    final rows = <ArRow>[];
    final List<ArCol> arCols;
    if (_runCol == 'none') {
      arCols = [
        ArCol(purchaseDimName(_runRow, e), 9),
        ArCol(e ? 'Qty (base unit)' : 'จำนวน (หน่วยหลัก)', 2.8, fmt: ArFmt.qty),
        ArCol(e ? 'Before discount' : 'ก่อนส่วนลด', 3.3, fmt: ArFmt.money),
        ArCol(e ? 'Discount' : 'ส่วนลด', 2.8, fmt: ArFmt.money),
        ArCol('${e ? 'Net purchases' : 'ยอดซื้อสุทธิ'} $base', 3.4, fmt: ArFmt.money),
        ArCol(e ? 'Input VAT' : 'ภาษีซื้อ', 2.8, fmt: ArFmt.money),
        ArCol(e ? '% of total' : '% ของยอดซื้อ', 2.2, fmt: ArFmt.pct),
        ArCol(e ? '% via PO' : '% ผ่าน PO', 2.2, fmt: ArFmt.pct),
        ArCol(e ? 'Not billed' : 'รอใบแจ้งหนี้', 2.8, fmt: ArFmt.money),
        ArCol(e ? 'Docs' : 'เอกสาร', 1.8, fmt: ArFmt.int),
        ArCol(e ? 'Vendors' : 'ผู้ขาย', 1.8, fmt: ArFmt.int),
      ];
      List<Object?> line(String label, Map<String, dynamic> r) {
        final net = arNum(r['net']);
        return [
          label,
          arNum(r['qty']),
          arNum(r['gross']),
          arNum(r['discount']),
          net,
          arNum(r['vat']),
          tNet.abs() < 0.005 ? null : net / tNet * 100,
          net.abs() < 0.005 ? null : arNum(r['po_net']) / net * 100,
          arNum(r['unbilled_net']),
          arNum(r['docs']),
          arNum(r['vendors']),
        ];
      }

      for (final r in rowTot) {
        rows.add(ArRow(ArRowKind.detail, line(_rowLabel(r, e), r), customerCode: 'K:${r['rk'] ?? ''}', customerName: _rowLabel(r, e)));
      }
      rows.add(ArRow(ArRowKind.total, line(e ? 'Grand total' : 'รวมทั้งสิ้น', total)));
    } else {
      final m = _measure;
      final fmt = switch (m) { 'qty' => ArFmt.qty, 'po_pct' => ArFmt.pct, 'docs' => ArFmt.int, _ => ArFmt.money };
      arCols = [
        ArCol(purchaseDimName(_runRow, e), 8),
        for (final c in cols) ArCol(c.isEmpty ? (e ? '(n/a)' : '(ไม่ระบุ)') : c, 2.9, fmt: fmt),
        ArCol(e ? 'Total' : 'รวม', 3.3, fmt: fmt),
      ];
      for (final r in rowTot) {
        rows.add(ArRow(
            ArRowKind.detail,
            [
              _rowLabel(r, e),
              for (final c in cols) cells['${r['rk']}\u0001$c'] == null ? null : _v(cells['${r['rk']}\u0001$c']!, m),
              _v(r, m),
            ],
            customerCode: 'K:${r['rk'] ?? ''}',
            customerName: _rowLabel(r, e)));
      }
      rows.add(ArRow(ArRowKind.total, [
        e ? 'Grand total' : 'รวมทั้งสิ้น',
        for (final c in cols) colTot[c] == null ? null : _v(colTot[c]!, m),
        _v(total, m),
      ]));
    }

    final ret = arNum(total['return_net']), poNet = arNum(total['po_net']), unbilled = arNum(total['unbilled_net']), expense = arNum(total['expense_net']);
    final docs = arNum(total['docs']).toInt(), vendors = arNum(total['vendors']).toInt();
    String pct(double a) => tNet.abs() < 0.005 ? '' : '${(a / tNet * 100).toStringAsFixed(1)}%';
    final kpis = [
      ImKpi(e ? 'Net purchases' : 'ยอดซื้อสุทธิ', '${arMoney.format(tNet)} $base', e ? 'before VAT, after discounts and returns' : 'ก่อน VAT หลังหักส่วนลดและส่งคืน'),
      ImKpi(e ? 'Via purchase order' : 'ผ่านใบสั่งซื้อ', pct(poNet), '${e ? 'without PO' : 'ไม่ผ่าน PO'} ${arMoney.format(tNet - poNet)}', warn: tNet.abs() >= 0.005 && poNet / tNet < 0.8),
      ImKpi(e ? 'Documents / vendors' : 'เอกสาร / ผู้ขาย', '$docs / $vendors', '${e ? 'expenses' : 'ค่าใช้จ่าย'} ${pct(expense)}'),
      ImKpi(e ? 'Returns / credit notes' : 'ส่งคืน / ลดหนี้', arMoney.format(-ret), tNet - ret == 0 ? '' : '${(-ret / (tNet - ret) * 100).toStringAsFixed(1)}% ${e ? 'of purchases' : 'ของยอดซื้อ'}', warn: ret < 0),
      ImKpi(e ? 'Received, not billed' : 'รับของรอใบแจ้งหนี้', arMoney.format(unbilled), e ? 'valued at receipt price' : 'มูลค่าตามราคาตอนรับ'),
    ];
    return ArReportResult(
      key: const ValueKey('popurchaseanalysis'),
      kpis: kpis,
      cols: arCols,
      rows: rows,
      title: title,
      fileTh: 'วิเคราะห์การซื้อ',
      fileEn: 'PurchaseAnalysis',
      condition: _runCond,
      summary: [
        '${e ? 'net' : 'สุทธิ'} ${arMoney.format(tNet)} $base',
        '${e ? 'via PO' : 'ผ่าน PO'} ${pct(poNet)}',
        if (_runCol != 'none') '${e ? 'cells' : 'ในช่อง'}: ${_measureName(_measure, e)}',
      ].where((s) => s.isNotEmpty).join(' · '),
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      toolbar: _toolbar(e),
      emptyText: e ? 'No purchases in this period' : 'ไม่มียอดซื้อในช่วงนี้',
      onCustomer: (code, name) => showPurchaseLines(context, params: {..._runParams, 'drill_dim': _runRow, 'drill_key': code.replaceFirst('K:', '')}, title: '${purchaseDimName(_runRow, e)}: $name', isEnglish: e),
    );
  }
}

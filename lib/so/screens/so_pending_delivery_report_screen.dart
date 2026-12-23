// lib/so/screens/so_pending_delivery_report_screen.dart — รายงานขายสินค้าค้างส่ง บนชุดรายงานกลาง
// (user 2026-12-04, project_so_redesign ข้อ 1-3 — มิเรอร์ po_pending_receipt_report_screen)
//   ซ้าย: ณ วันที่ + ช่วงวันที่ใบสั่งขาย/ครบกำหนด · ลูกค้า (ตัวกรองมาตรฐาน AR รวมพนักงานขาย) · สินค้า · คลัง
//         · จัดกลุ่ม 5 แบบ + เฉพาะเลยกำหนด / เฉพาะของพอส่ง · เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป (ใบค้างส่ง มูลค่า เลยกำหนด ของพอส่ง ติดวงเงิน มีใบส่งร่าง) + ตาราง/PDF/Excel
//        คงเหลือในคลัง: จัดสรรให้บรรทัดที่ครบกำหนดก่อนได้ก่อน บอก "พอส่ง" / "ขาด X" · กดแถวเพื่อเปิดใบสั่งขาย
//   backend: GET /so_pending_delivery_report
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../ar/widgets/ar_report_kit.dart';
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
import '../../im/models/im_uom.dart';

class SoPendingDeliveryReportScreen extends StatefulWidget {
  const SoPendingDeliveryReportScreen({super.key});
  @override
  State<SoPendingDeliveryReportScreen> createState() => _State();
}

class _State extends State<SoPendingDeliveryReportScreen> {
  final _ar = ArFilter();
  final _im = ImFilter()..types.clear();
  final Set<int> _wh = {};
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  DateTime _asOf = DateTime.now();
  DateTime? _soFrom, _soTo, _dueFrom, _dueTo;
  String _groupBy = 'customer'; // customer / so / item / due / sales
  bool _overdueOnly = false, _stockOkOnly = false;

  List<Map<String, dynamic>> _rows = [];
  String _runCond = '';
  int _version = 0;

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
    } catch (ex) {
      _error = ex.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _generate() async {
    setState(() => _generating = true);
    try {
      final j = await soGet('so_pending_delivery_report', {
        'as_of': arYmd.format(_asOf),
        if (_soFrom != null) 'so_date_from': arYmd.format(_soFrom!),
        if (_soTo != null) 'so_date_to': arYmd.format(_soTo!),
        if (_dueFrom != null) 'due_date_from': arYmd.format(_dueFrom!),
        if (_dueTo != null) 'due_date_to': arYmd.format(_dueTo!),
        ..._ar.params(),
        ..._im.params(branch: false, uom: false, warehouse: false),
        if (_wh.isNotEmpty) 'warehouse_ids': _wh.join(','),
        if (_overdueOnly) 'overdue_only': '1',
        if (_stockOkOnly) 'stock_ok_only': '1',
      });
      if (!mounted) return;
      final e = _isEnglish;
      String range(String label, DateTime? a, DateTime? b) => a == null && b == null ? '' : '$label ${a == null ? '...' : arDmy.format(a)} - ${b == null ? '...' : arDmy.format(b)}';
      setState(() {
        _rows = [for (final x in (j as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        _generated = true;
        _runCond = [
          '${e ? 'As of' : 'ณ'} ${arDmy.format(_asOf)}',
          range(e ? 'SO date' : 'วันที่ใบสั่งขาย', _soFrom, _soTo),
          range(e ? 'Due' : 'ครบกำหนด', _dueFrom, _dueTo),
          _ar.label(e),
          _im.label(e, warehouse: false),
          PoWarehouseCard.label2(_wh, e),
          if (_overdueOnly) e ? 'overdue only' : 'เฉพาะเลยกำหนด',
          if (_stockOkOnly) e ? 'in stock only' : 'เฉพาะของพอส่ง',
        ].where((s) => s.isNotEmpty).join('  |  ');
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Map<String, dynamic> _presetNow() => {'ar': _ar.toPreset(), 'im': _im.toPreset(), 'wh': _wh.toList(), 'g': _groupBy, 'od': _overdueOnly, 'ok': _stockOkOnly};
  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      if (p['ar'] is Map) _ar.applyPreset(Map<String, dynamic>.from(p['ar'] as Map));
      if (p['im'] is Map) _im.applyPreset(Map<String, dynamic>.from(p['im'] as Map));
      _wh
        ..clear()
        ..addAll(((p['wh'] as List?) ?? const []).map((x) => (x as num).toInt()));
      _groupBy = '${p['g'] ?? 'customer'}';
      _overdueOnly = p['od'] == true;
      _stockOkOnly = p['ok'] == true;
    });
    _generate();
  }

  Widget _datePair(DateTime? a, DateTime? b, void Function(DateTime?) onA, void Function(DateTime?) onB, bool e) => Row(children: [
        Expanded(child: ArDateField(e ? 'From' : 'ตั้งแต่', a, onA, clearable: true)),
        const SizedBox(width: 6),
        Expanded(child: ArDateField(e ? 'To' : 'ถึง', b, onB, clearable: true)),
      ]);

  List<Widget> _filters(bool e) => [
        ReportFilterCard(no: 1, title: e ? 'Dates' : 'วันที่', color: ImKit.gDoc, children: [
          ReportLabel(e ? 'As of (deliveries and stock up to this date)' : 'ณ วันที่ (นับใบส่งและคงเหลือถึงวันนี้)'),
          ArDateField('', _asOf, (d) => setState(() => _asOf = d ?? _asOf)),
          ReportLabel(e ? 'SO date' : 'วันที่ใบสั่งขาย'),
          _datePair(_soFrom, _soTo, (d) => setState(() => _soFrom = d), (d) => setState(() => _soTo = d), e),
          ReportLabel(e ? 'Due date' : 'วันครบกำหนดส่ง'),
          _datePair(_dueFrom, _dueTo, (d) => setState(() => _dueFrom = d), (d) => setState(() => _dueTo = d), e),
        ]),
        ArFilterCard(filter: _ar, no: 2, isEnglish: e, onChanged: () => setState(() {}), salespersonLabel: e ? 'Salesperson of the SO' : 'พนักงานขายของใบสั่งขาย'),
        ImItemFilterCard(filter: _im, no: 3, isEnglish: e, onChanged: () => setState(() {}), showType: false, showCosting: false),
        PoWarehouseCard(no: 4, isEnglish: e, selected: _wh, onChanged: () => setState(() {})),
        ReportFilterCard(no: 5, title: e ? 'Layout' : 'รูปแบบ', color: ImKit.gMore, children: [
          ReportLabel(e ? 'Group by' : 'จัดกลุ่มตาม'),
          ReportSeg<String>(options: [
            ('customer', e ? 'Customer' : 'ลูกค้า'),
            ('so', e ? 'SO' : 'ใบสั่งขาย'),
            ('item', e ? 'Item' : 'สินค้า'),
            ('due', e ? 'Due' : 'ครบกำหนด'),
            ('sales', e ? 'Salesperson' : 'พนักงานขาย'),
          ], value: _groupBy, onChanged: (v) => setState(() {
                _groupBy = v;
                _version++;
              })),
          ReportCheck(e ? 'Overdue only' : 'เฉพาะเลยกำหนด', _overdueOnly, (v) => setState(() => _overdueOnly = v)),
          ReportCheck(e ? 'Enough stock to deliver only' : 'เฉพาะของพอส่ง', _stockOkOnly, (v) => setState(() => _stockOkOnly = v)),
        ]),
        ReportFilterCard(no: 6, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'so_pending_delivery', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Sales Pending Delivery' : 'รายงานขายสินค้าค้างส่ง'));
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

  String _customer(Map<String, dynamic> r, bool e) => '${r['customer_code'] ?? ''}  ${imName(r, 'customer_name_th', 'customer_name_en', e)}';
  String _item(Map<String, dynamic> r, bool e) => '${r['item_code'] ?? ''}  ${e && '${r['item_name_en'] ?? ''}'.trim().isNotEmpty ? r['item_name_en'] : r['item_name'] ?? ''}';
  String _sales(Map<String, dynamic> r, bool e) {
    final s = '${(e ? r['salesperson_names_en'] : r['salesperson_names']) ?? ''}'.split(', ').first.trim();
    return s.isEmpty ? (e ? '(no salesperson)' : '(ไม่ระบุพนักงานขาย)') : s;
  }

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final base = ArFilter.baseCurrency;
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final r in _rows) {
      final k = switch (_groupBy) {
        'so' => '${r['so_doc_no']}  ·  ${_customer(r, e)}',
        'item' => _item(r, e),
        'due' => r['due_date'] == null ? (e ? '(no due date)' : '(ไม่ระบุวันครบกำหนด)') : arDate(r['due_date']),
        'sales' => _sales(r, e),
        _ => _customer(r, e),
      };
      groups.putIfAbsent(k, () => []).add(r);
    }
    final rows = <ArRow>[];
    double total = 0, overdueV = 0;
    var okLines = 0, shortLines = 0;
    final sos = <dynamic>{}, overdueSos = <dynamic>{}, creditSos = <dynamic>{}, draftSos = <dynamic>{};
    for (final g in groups.entries) {
      double gv = 0;
      final gSos = <dynamic>{};
      final detail = <ArRow>[];
      for (final r in g.value) {
        final lc = arNum(r['outstanding_value_lc']);
        final od = (r['overdue_days'] as num?)?.toInt() ?? int.tryParse('${r['overdue_days'] ?? ''}') ?? 0;
        total += lc;
        gv += lc;
        sos.add(r['so_id']);
        gSos.add(r['so_id']);
        if (od > 0) {
          overdueV += lc;
          overdueSos.add(r['so_id']);
        }
        final st = '${r['stock_status'] ?? ''}';
        st == 'ok' ? okLines++ : shortLines++;
        final credit = r['credit_status'] == 'Pending';
        if (credit) creditSos.add(r['so_id']);
        final draft = '${r['draft_dln_docs'] ?? ''}';
        if (draft.isNotEmpty) draftSos.add(r['so_id']);
        final cur = '${r['currency_code'] ?? ''}';
        final foreign = cur.isNotEmpty && cur != base;
        final stockText = st == 'ok'
            ? (e ? 'in stock' : 'พอส่ง')
            : '${e ? 'short' : 'ขาด'} ${imQty(r['short_qty'])}${arNum(r['allocated_qty']) > 0 ? ' (${e ? 'can send' : 'ส่งได้'} ${imQty(r['allocated_qty'])})' : ''}';
        final notes = [
          if (od > 0) '${e ? 'over' : 'เกิน'} $od ${e ? 'd' : 'วัน'}',
          if (credit) e ? 'credit approval pending' : 'รออนุมัติวงเงิน',
          if (draft.isNotEmpty) '${e ? 'draft delivery' : 'ใบส่งร่าง'} $draft',
        ].join(' · ');
        detail.add(ArRow(ArRowKind.detail, [
          '${r['so_doc_no']}',
          arDate(r['due_date']),
          _groupBy == 'item' ? _customer(r, e) : _item(r, e),
          arNum(r['qty_ordered']),
          arNum(r['qty_delivered']),
          arNum(r['qty_outstanding']),
          uomNameOf(r, e),
          stockText,
          foreign ? '${arMoney.format(arNum(r['outstanding_value_fc']))} $cur' : '',
          lc,
          notes,
        ],
            indent: 1,
            customerCode: 'SO:${r['so_id']}',
            customerName: '${r['so_doc_no']}',
            color: od > 0 ? ImKit.red : (st != 'ok' || credit || draft.isNotEmpty ? ImKit.amber : null)));
      }
      rows.add(ArRow(ArRowKind.group, ['${g.key}  (${e ? '${gSos.length} SOs' : '${gSos.length} ใบ'})', '', '', null, null, null, '', '', '', gv, '']));
      rows.addAll(detail);
    }
    rows.add(ArRow(ArRowKind.total, [e ? 'Grand total' : 'รวมทั้งสิ้น', '', '', null, null, null, '', '', '', total, '']));
    final kpis = [
      ImKpi(e ? 'SOs pending delivery' : 'ใบสั่งขายค้างส่ง', '${sos.length}', e ? '${_rows.length} lines' : '${_rows.length} บรรทัด'),
      ImKpi(e ? 'Pending value' : 'มูลค่าค้างส่ง', '${arMoney.format(total)} $base', e ? 'foreign currency at the SO rate' : 'ต่างประเทศแปลงตามอัตราใบสั่งขาย'),
      ImKpi(e ? 'Overdue' : 'เลยกำหนดส่ง', e ? '${overdueSos.length} SOs' : '${overdueSos.length} ใบ', '${arMoney.format(overdueV)} $base', warn: overdueSos.isNotEmpty),
      ImKpi(e ? 'In stock to deliver' : 'ของพอส่งทันที', e ? '$okLines lines' : '$okLines บรรทัด', e ? 'short $shortLines' : 'ไม่พอ $shortLines', warn: shortLines > 0),
      ImKpi(e ? 'Credit hold' : 'ติดวงเงินเครดิต', e ? '${creditSos.length} SOs' : '${creditSos.length} ใบ',
          draftSos.isEmpty ? (e ? 'waiting credit approval' : 'รออนุมัติเกินวงเงิน') : (e ? '${draftSos.length} with draft delivery' : 'มีใบส่งร่าง ${draftSos.length} ใบ'),
          warn: creditSos.isNotEmpty),
    ];
    return ArReportResult(
      key: const ValueKey('sopending'),
      kpis: kpis,
      cols: [
        ArCol(e ? 'SO' : 'ใบสั่งขาย', 4),
        ArCol(e ? 'Due' : 'ครบกำหนด', 3),
        ArCol(_groupBy == 'item' ? (e ? 'Customer' : 'ลูกค้า') : (e ? 'Item' : 'สินค้า'), 8),
        ArCol(e ? 'Ordered' : 'สั่ง', 2.3, fmt: ArFmt.qty),
        ArCol(e ? 'Delivered' : 'ส่งแล้ว', 2.3, fmt: ArFmt.qty),
        ArCol(e ? 'Pending' : 'ค้าง', 2.3, fmt: ArFmt.qty),
        ArCol(e ? 'Unit' : 'หน่วย', 2),
        ArCol(e ? 'Stock (by due date)' : 'คงเหลือในคลัง (ครบกำหนดก่อนได้ก่อน)', 5),
        ArCol(e ? 'Pending (doc cur.)' : 'ค้าง (สกุลเอกสาร)', 3.6),
        ArCol('${e ? 'Pending value' : 'มูลค่าค้าง'} $base', 3.4, fmt: ArFmt.money),
        ArCol(e ? 'Note' : 'หมายเหตุ', 5),
      ],
      rows: rows,
      title: title,
      fileTh: 'ขายสินค้าค้างส่ง',
      fileEn: 'SoPendingDelivery',
      condition: _runCond,
      summary: e ? 'pending ${arMoney.format(total)} $base · overdue ${arMoney.format(overdueV)}' : 'ค้างส่ง ${arMoney.format(total)} $base · เลยกำหนด ${arMoney.format(overdueV)}',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      emptyText: e ? 'No pending deliveries' : 'ไม่มีรายการค้างส่ง',
      onCustomer: (code, name) {
        final id = int.tryParse(code.replaceFirst('SO:', ''));
        if (id != null) showSoDocView(context, kind: 'SO', id: id, docNo: name, isEnglish: e);
      },
    );
  }

}

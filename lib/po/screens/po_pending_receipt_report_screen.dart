// lib/po/screens/po_pending_receipt_report_screen.dart — รายงานจัดซื้อสินค้าค้างรับ บนชุดรายงานกลาง
// (user 2026-12-04, project_po_redesign ข้อ 7)
//   ซ้าย: ณ วันที่ + ช่วงวันที่ใบสั่งซื้อ/ครบกำหนด · ผู้ขาย (ตัวกรองมาตรฐาน AP) · สินค้า · คลัง · จัดกลุ่ม 4 แบบ + เฉพาะเลยกำหนด
//         · เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป (ใบค้างรับ มูลค่าค้างรับสกุลเงินหลัก เลยกำหนด ครบกำหนดใน 7 วัน มีใบรับร่าง) + ตาราง/PDF/Excel
//        มูลค่าค้างรับ = สกุลเงินเอกสาร + สกุลเงินหลัก (ตามอัตราของใบสั่งซื้อ) · กดแถวเพื่อเปิดใบสั่งซื้อ
//   backend: GET /po_pending_receipt_report
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../ap/widgets/ap_report_kit.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../im/widgets/im_report_kit.dart';
import '../../sa/models/sa_company.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../../utils/date_utils.dart';
import '../widgets/po_report_kit.dart';
import '../../im/models/im_uom.dart';

class PoPendingReceiptReportScreen extends StatefulWidget {
  const PoPendingReceiptReportScreen({super.key});
  @override
  State<PoPendingReceiptReportScreen> createState() => _State();
}

class _State extends State<PoPendingReceiptReportScreen> {
  final _ap = ApFilter();
  final _im = ImFilter()..types.clear();
  final Set<int> _wh = {};
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  DateTime _asOf = DateTime.now();
  DateTime? _poFrom, _poTo, _dueFrom, _dueTo;
  String _groupBy = 'vendor'; // vendor / po / item / due
  bool _overdueOnly = false;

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
    _ap.dispose();
    _im.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      _userName = (await AuthService().getAuthHeader())['UserName'] ?? '';
      _company = await CompanyService().fetchCompany();
      await Future.wait([ApFilter.loadLookups(), ImFilter.loadLookups()]);
    } catch (ex) {
      _error = ex.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _loading = false);
  }

  Map<String, String> _params() => {
        'as_of': arYmd.format(_asOf),
        if (_poFrom != null) 'po_date_from': arYmd.format(_poFrom!),
        if (_poTo != null) 'po_date_to': arYmd.format(_poTo!),
        if (_dueFrom != null) 'due_date_from': arYmd.format(_dueFrom!),
        if (_dueTo != null) 'due_date_to': arYmd.format(_dueTo!),
        ..._ap.params(type: false),
        ..._im.params(branch: false, uom: false, warehouse: false),
        if (_wh.isNotEmpty) 'warehouse_ids': _wh.join(','),
        if (_overdueOnly) 'overdue_only': '1',
      };

  Future<void> _generate() async {
    setState(() => _generating = true);
    try {
      final j = await poGet('po_pending_receipt_report', _params());
      if (!mounted) return;
      final e = _isEnglish;
      String range(String label, DateTime? a, DateTime? b) => a == null && b == null ? '' : '$label ${a == null ? '...' : arDmy.format(a)} - ${b == null ? '...' : arDmy.format(b)}';
      setState(() {
        _rows = [for (final x in (j as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        _generated = true;
        _runCond = [
          '${e ? 'As of' : 'ณ'} ${arDmy.format(_asOf)}',
          range(e ? 'PO date' : 'วันที่ใบสั่งซื้อ', _poFrom, _poTo),
          range(e ? 'Due' : 'ครบกำหนด', _dueFrom, _dueTo),
          _ap.label(e),
          _im.label(e, warehouse: false),
          PoWarehouseCard.label2(_wh, e),
          if (_overdueOnly) e ? 'overdue only' : 'เฉพาะเลยกำหนด',
        ].where((s) => s.isNotEmpty).join('  |  ');
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Map<String, dynamic> _presetNow() => {'ap': _ap.toPreset(), 'im': _im.toPreset(), 'wh': _wh.toList(), 'g': _groupBy, 'od': _overdueOnly};
  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      if (p['ap'] is Map) _ap.applyPreset(Map<String, dynamic>.from(p['ap'] as Map));
      if (p['im'] is Map) _im.applyPreset(Map<String, dynamic>.from(p['im'] as Map));
      _wh
        ..clear()
        ..addAll(((p['wh'] as List?) ?? const []).map((x) => (x as num).toInt()));
      _groupBy = '${p['g'] ?? 'vendor'}';
      _overdueOnly = p['od'] == true;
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
          ReportLabel(e ? 'As of (receipts up to this date, overdue days)' : 'ณ วันที่ (นับใบรับถึงวันนี้ · วันเลยกำหนด)'),
          ArDateField('', _asOf, (d) => setState(() => _asOf = d ?? _asOf)),
          ReportLabel(e ? 'PO date' : 'วันที่ใบสั่งซื้อ'),
          _datePair(_poFrom, _poTo, (d) => setState(() => _poFrom = d), (d) => setState(() => _poTo = d), e),
          ReportLabel(e ? 'Expected date (delivery date, else due date)' : 'กำหนดส่ง (ไม่มีใช้วันครบกำหนด)'),
          _datePair(_dueFrom, _dueTo, (d) => setState(() => _dueFrom = d), (d) => setState(() => _dueTo = d), e),
        ]),
        ApFilterCard(filter: _ap, no: 2, isEnglish: e, onChanged: () => setState(() {}), showType: false),
        ImItemFilterCard(filter: _im, no: 3, isEnglish: e, onChanged: () => setState(() {}), showType: false, showCosting: false),
        PoWarehouseCard(no: 4, isEnglish: e, selected: _wh, onChanged: () => setState(() {})),
        ReportFilterCard(no: 5, title: e ? 'Layout' : 'รูปแบบ', color: ImKit.gMore, children: [
          ReportLabel(e ? 'Group by' : 'จัดกลุ่มตาม'),
          ReportSeg<String>(options: [
            ('vendor', e ? 'Vendor' : 'ผู้ขาย'),
            ('po', e ? 'PO' : 'ใบสั่งซื้อ'),
            ('item', e ? 'Item' : 'สินค้า'),
            ('due', e ? 'Expected date' : 'กำหนดส่ง'),
          ], value: _groupBy, onChanged: (v) => setState(() {
                _groupBy = v;
                _version++;
              })),
          ReportCheck(e ? 'Overdue only' : 'เฉพาะเลยกำหนด', _overdueOnly, (v) => setState(() => _overdueOnly = v)),
        ]),
        ReportFilterCard(no: 6, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'po_pending_receipt', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Purchase Pending Receipt' : 'รายงานจัดซื้อสินค้าค้างรับ'));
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

  String _vendor(Map<String, dynamic> r, bool e) => '${r['vendor_code'] ?? ''}  ${imName(r, 'vendor_name_th', 'vendor_name_en', e)}';
  String _item(Map<String, dynamic> r, bool e) => '${r['item_code'] ?? ''}  ${e && '${r['item_name_en'] ?? ''}'.trim().isNotEmpty ? r['item_name_en'] : r['item_name'] ?? ''}';

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final base = ApFilter.baseCurrency;
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final r in _rows) {
      final k = switch (_groupBy) {
        'po' => '${r['po_doc_no']}  ·  ${_vendor(r, e)}',
        'item' => _item(r, e),
        'due' => r['expected_date'] == null ? (e ? '(no date)' : '(ไม่ระบุกำหนดส่ง)') : arDate(r['expected_date']),
        _ => _vendor(r, e),
      };
      groups.putIfAbsent(k, () => []).add(r);
    }
    final rows = <ArRow>[];
    double total = 0, overdueV = 0, due7V = 0;
    final pos = <dynamic>{}, overduePos = <dynamic>{}, due7Pos = <dynamic>{}, draftPos = <dynamic>{};
    final asOfDay = DateTime(_asOf.year, _asOf.month, _asOf.day);
    for (final g in groups.entries) {
      double gv = 0;
      final gPos = <dynamic>{};
      final detail = <ArRow>[];
      for (final r in g.value) {
        final lc = arNum(r['outstanding_value_lc']);
        final od = (r['overdue_days'] as num?)?.toInt() ?? int.tryParse('${r['overdue_days'] ?? ''}') ?? 0;
        final due = parseLocalDateNullable(r['expected_date']);
        total += lc;
        gv += lc;
        pos.add(r['po_id']);
        gPos.add(r['po_id']);
        if (od > 0) {
          overdueV += lc;
          overduePos.add(r['po_id']);
        } else if (due != null && !due.isBefore(asOfDay) && due.difference(asOfDay).inDays <= 7) {
          due7V += lc;
          due7Pos.add(r['po_id']);
        }
        final draft = '${r['draft_gr_docs'] ?? ''}';
        if (draft.isNotEmpty) draftPos.add(r['po_id']);
        final cur = '${r['currency_code'] ?? ''}';
        final foreign = cur.isNotEmpty && cur != base;
        detail.add(ArRow(ArRowKind.detail, [
          '${r['po_doc_no']}',
          r['expected_date'] == null ? '' : '${arDate(r['expected_date'])}${r['expected_src'] == 'due' ? ' *' : ''}',
          _groupBy == 'item' ? _vendor(r, e) : _item(r, e),
          arNum(r['qty_ordered']),
          arNum(r['qty_received']),
          arNum(r['qty_outstanding']),
          uomNameOf(r, e),
          arNum(r['unit_price_fc']),
          foreign ? '${arMoney.format(arNum(r['outstanding_value_fc']))} $cur' : '',
          lc,
          od > 0 ? od : null,
          draft.isEmpty ? '' : '${e ? 'draft GR' : 'ใบรับร่าง'} $draft',
        ], indent: 1, customerCode: 'PO:${r['po_id']}', customerName: '${r['po_doc_no']}', color: od > 0 ? ImKit.red : (draft.isNotEmpty ? ImKit.amber : null)));
      }
      rows.add(ArRow(ArRowKind.group, ['${g.key}  (${e ? '${gPos.length} POs' : '${gPos.length} ใบ'})', '', '', null, null, null, '', null, '', gv, null, '']));
      rows.addAll(detail);
    }
    rows.add(ArRow(ArRowKind.total, [e ? 'Grand total' : 'รวมทั้งสิ้น', '', '', null, null, null, '', null, '', total, null, '']));
    final kpis = [
      ImKpi(e ? 'POs pending receipt' : 'ใบสั่งซื้อค้างรับ', '${pos.length}', e ? '${_rows.length} lines' : '${_rows.length} บรรทัด'),
      ImKpi(e ? 'Outstanding value' : 'มูลค่าค้างรับ', '${arMoney.format(total)} $base', e ? 'foreign currency at the PO rate' : 'ต่างประเทศแปลงตามอัตราใบสั่งซื้อ'),
      ImKpi(e ? 'Overdue' : 'เลยกำหนด', e ? '${overduePos.length} POs' : '${overduePos.length} ใบ', '${arMoney.format(overdueV)} $base', warn: overduePos.isNotEmpty),
      ImKpi(e ? 'Expected within 7 days' : 'ถึงกำหนดส่งใน 7 วัน', e ? '${due7Pos.length} POs' : '${due7Pos.length} ใบ', '${arMoney.format(due7V)} $base'),
      ImKpi(e ? 'With draft receipt' : 'มีใบรับร่าง', e ? '${draftPos.length} POs' : '${draftPos.length} ใบ', e ? 'not yet counted as received' : 'ยังไม่นับเป็นรับแล้ว', warn: draftPos.isNotEmpty),
    ];
    return ArReportResult(
      key: const ValueKey('popending'),
      kpis: kpis,
      cols: [
        ArCol(e ? 'PO' : 'ใบสั่งซื้อ', 4),
        ArCol(e ? 'Expected' : 'กำหนดส่ง', 3),
        ArCol(_groupBy == 'item' ? (e ? 'Vendor' : 'ผู้ขาย') : (e ? 'Item' : 'สินค้า'), 9),
        ArCol(e ? 'Ordered' : 'สั่ง', 2.4, fmt: ArFmt.qty),
        ArCol(e ? 'Received' : 'รับแล้ว', 2.4, fmt: ArFmt.qty),
        ArCol(e ? 'Pending' : 'ค้าง', 2.4, fmt: ArFmt.qty),
        ArCol(e ? 'Unit' : 'หน่วย', 2),
        ArCol(e ? 'Price' : 'ราคา', 3, fmt: ArFmt.money),
        ArCol(e ? 'Pending (doc cur.)' : 'ค้าง (สกุลเอกสาร)', 4),
        ArCol('${e ? 'Pending value' : 'มูลค่าค้าง'} $base', 3.6, fmt: ArFmt.money),
        ArCol(e ? 'Days over' : 'เกิน (วัน)', 2.2, fmt: ArFmt.int),
        ArCol(e ? 'Note' : 'หมายเหตุ', 4),
      ],
      rows: rows,
      title: title,
      fileTh: 'จัดซื้อสินค้าค้างรับ',
      fileEn: 'PoPendingReceipt',
      condition: _runCond,
      summary: (e ? 'pending ${arMoney.format(total)} $base · overdue ${arMoney.format(overdueV)}' : 'ค้างรับ ${arMoney.format(total)} $base · เลยกำหนด ${arMoney.format(overdueV)}') +
          (_rows.any((r) => r['expected_src'] == 'due') ? (e ? '  ·  * = payment due date (no delivery date on the PO)' : '  ·  * = ใช้วันครบกำหนดจ่าย (PO ยังไม่ระบุกำหนดส่ง)') : ''),
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      emptyText: e ? 'No pending receipts' : 'ไม่มีรายการค้างรับ',
      onCustomer: (code, name) {
        final id = int.tryParse(code.replaceFirst('PO:', ''));
        if (id != null) showPoDocView(context, kind: 'PO', id: id, docNo: name, isEnglish: e);
      },
    );
  }

}

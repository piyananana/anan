// lib/mo/screens/mo_material_availability_screen.dart — ตรวจสอบวัตถุดิบพร้อมผลิต บนชุดรายงานกลาง
// (user 2026-12-04, project_mo_redesign_parts ส่วนที่ 2 ข้อ 7-8)
//   ซ้าย: ดูแบบ ทุกใบที่เปิดอยู่ (จัดสรรคงเหลือให้ใบที่กำหนดเสร็จก่อน) / ทีละใบ (คงเหลือทั้งคลังเป็นของใบนั้น)
//         คลัง · กำหนดเสร็จถึง · รวมใบร่าง · นับของกำลังเข้าจากใบสั่งซื้อที่อนุมัติแล้ว · แสดงตามใบสั่งผลิต/วัตถุดิบ
//   ขวา: ตัวเลขสรุป (ใบพร้อมผลิต วัตถุดิบขาด ของกำลังเข้า) + ตาราง/PDF/Excel
//        ปุ่ม "สร้างใบขอซื้อส่วนที่ขาด" — ขาดหลังหักของกำลังเข้า สร้างใบขอซื้อร่างแยกตามคลัง
//   backend: GET /mo_header/report/availability (controllers/mo/moShopFloorController.js)
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../im/widgets/im_report_kit.dart';
import '../../po/models/po_pr_transaction.dart';
import '../../po/services/po_pr_transaction_service.dart';
import '../../po/widgets/po_report_kit.dart' show PoWarehouseCard;
import '../../sa/models/sa_company.dart';
import '../../sa/models/sa_module_document.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../models/mo_header.dart';
import '../widgets/mo_report_kit.dart';
import '../widgets/mo_shop_floor_kit.dart';

class MoMaterialAvailabilityScreen extends StatefulWidget {
  const MoMaterialAvailabilityScreen({super.key});
  @override
  State<MoMaterialAvailabilityScreen> createState() => _State();
}

class _State extends State<MoMaterialAvailabilityScreen> {
  final Set<int> _wh = {};
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false, _creating = false;
  String? _error;
  bool _isEnglish = false;

  String _view = 'all'; // all / single
  int? _moId;
  String _moLabel = '';
  DateTime? _dueTo;
  bool _incoming = true, _draft = false;
  String _showBy = 'mo'; // mo / item

  Map<String, dynamic> _res = {};
  String _runCond = '';
  int _version = 0;
  List<ModuleDocument> _prTypes = [];
  List<String> _created = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      _userName = (await AuthService().getAuthHeader())['UserName'] ?? '';
      _company = await CompanyService().fetchCompany();
      try {
        _prTypes = (await PrTransactionService().fetchDocTypesByUser()).where((d) => d.isDocType).toList();
      } catch (_) {}
    } catch (ex) {
      _error = ex.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _generate({bool keepCreated = false}) async {
    final e = _isEnglish;
    if (_view == 'single' && _moId == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'Select a manufacturing order' : 'กรุณาเลือกใบสั่งผลิต'), backgroundColor: ImKit.amber));
      return;
    }
    setState(() => _generating = true);
    try {
      final j = await moGet('mo_header/report/availability', {
        if (_view == 'single') 'mo_id': '$_moId',
        if (_view == 'all' && _wh.isNotEmpty) 'warehouse_ids': _wh.join(','),
        if (_view == 'all' && _dueTo != null) 'due_to': arYmd.format(_dueTo!),
        if (_view == 'all' && _draft) 'include_draft': '1',
        'incoming': _incoming ? '1' : '0',
      });
      if (!mounted) return;
      setState(() {
        _res = Map<String, dynamic>.from(j as Map);
        _generated = true;
        if (!keepCreated) _created = [];
        _runCond = [
          _view == 'single' ? '${e ? 'MO' : 'ใบสั่งผลิต'} $_moLabel' : (e ? 'All open MOs, earliest due first' : 'ทุกใบที่เปิดอยู่ ใบที่กำหนดเสร็จก่อนได้ของก่อน'),
          if (_view == 'all') PoWarehouseCard.label2(_wh, e),
          if (_view == 'all' && _dueTo != null) '${e ? 'Due by' : 'กำหนดเสร็จถึง'} ${arDmy.format(_dueTo!)}',
          if (_view == 'all' && _draft) e ? 'incl. drafts' : 'รวมใบร่าง',
          _incoming ? (e ? 'incl. incoming POs' : 'นับของกำลังเข้าจากใบสั่งซื้อ') : '',
        ].where((s) => s.isNotEmpty).join('  |  ');
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Future<void> _pickMo() async {
    final e = _isEnglish;
    List<Map<String, dynamic>> rows = [];
    try {
      rows = scList(await moApi('GET', 'mo_header'))
          .where((r) => !['Closed', 'Cancelled', 'Deleted'].contains(r['status']))
          .toList();
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex'), backgroundColor: Colors.red));
      return;
    }
    if (!mounted) return;
    final ctrl = TextEditingController();
    final picked = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
        final q = ctrl.text.trim().toLowerCase();
        final shown = rows.where((r) => q.isEmpty || '${r['doc_no']} ${r['bom_parent_item_code'] ?? ''} ${r['bom_parent_item_name_th'] ?? ''}'.toLowerCase().contains(q)).toList();
        return AlertDialog(
          title: Text(e ? 'Select manufacturing order' : 'เลือกใบสั่งผลิต'),
          content: SizedBox(
            width: 520,
            height: 460,
            child: Column(children: [
              TextField(
                controller: ctrl,
                autofocus: true,
                decoration: InputDecoration(hintText: e ? 'Search MO no. / item' : 'ค้นหา เลขที่ / สินค้า', prefixIcon: const Icon(Icons.search), isDense: true, border: const OutlineInputBorder()),
                onChanged: (_) => setD(() {}),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: ListView(children: [
                  for (final r in shown)
                    ListTile(
                      dense: true,
                      title: Text('${r['doc_no']}  ${r['bom_parent_item_code'] ?? ''} ${moName(r, 'bom_parent_item_name_th', 'bom_parent_item_name_en', e)}'),
                      subtitle: Text('${moHeaderStatusLabel('${r['status']}', e)} · ${r['warehouse_code'] ?? ''} · ${e ? 'due' : 'เสร็จ'} ${scDmy(r['due_date'])}'),
                      onTap: () => Navigator.pop(ctx, r),
                    ),
                ]),
              ),
            ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(e ? 'Close' : 'ปิด'))],
        );
      }),
    );
    ctrl.dispose();
    if (picked != null) {
      setState(() {
        _moId = picked['id'] as int;
        _moLabel = '${picked['doc_no']}';
      });
    }
  }

  List<Widget> _filters(bool e) => [
        ReportFilterCard(no: 1, title: e ? 'View' : 'ดูแบบ', color: ImKit.gDoc, children: [
          ReportSeg<String>(
              options: [('all', e ? 'All open MOs' : 'ทุกใบที่เปิดอยู่'), ('single', e ? 'One MO' : 'ทีละใบ')],
              value: _view,
              onChanged: (v) => setState(() => _view = v)),
          const SizedBox(height: 6),
          if (_view == 'single')
            OutlinedButton.icon(
              onPressed: _pickMo,
              icon: const Icon(Icons.search, size: 16),
              label: Text(_moId == null ? (e ? 'Select MO' : 'เลือกใบสั่งผลิต') : _moLabel, overflow: TextOverflow.ellipsis),
            )
          else
            ReportLabel(e ? 'Stock goes to the earliest due MO first' : 'จัดสรรคงเหลือให้ใบที่กำหนดเสร็จก่อนได้ก่อน'),
        ]),
        if (_view == 'all') PoWarehouseCard(no: 2, isEnglish: e, selected: _wh, onChanged: () => setState(() {})),
        ReportFilterCard(no: _view == 'all' ? 3 : 2, title: e ? 'Conditions' : 'เงื่อนไข', color: ImKit.gFin, children: [
          if (_view == 'all') ...[
            ReportLabel(e ? 'Due by' : 'กำหนดเสร็จถึง'),
            ArDateField(e ? 'Any' : 'ทั้งหมด', _dueTo, (d) => setState(() => _dueTo = d), clearable: true),
            ReportCheck(e ? 'Include draft MOs' : 'รวมใบร่าง / รออนุมัติ', _draft, (v) => setState(() => _draft = v)),
          ],
          ReportCheck(e ? 'Count incoming approved POs' : 'นับของที่สั่งซื้อไว้แล้ว', _incoming, (v) => setState(() => _incoming = v)),
        ]),
        ReportFilterCard(no: _view == 'all' ? 4 : 3, title: e ? 'Layout' : 'รูปแบบ', color: ImKit.gMore, children: [
          ReportLabel(e ? 'Show by' : 'แสดงตาม'),
          ReportSeg<String>(
              options: [('mo', e ? 'MO' : 'ใบสั่งผลิต'), ('item', e ? 'Material' : 'วัตถุดิบ')],
              value: _showBy,
              onChanged: (v) => setState(() {
                    _showBy = v;
                    _version++;
                  })),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Material Availability' : 'ตรวจสอบวัตถุดิบพร้อมผลิต'));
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

  String _status(Map<String, dynamic> r, bool e) => switch ('${r['status']}') {
        'ok' => e ? 'OK' : 'พอ',
        'wait_po' => e ? 'Wait PO' : 'รอ PO',
        _ => e ? 'Short' : 'ขาด',
      };

  String _poText(List<Map<String, dynamic>> po, bool e) =>
      po.map((p) => '${p['doc_no']}${p['due_date'] == null ? '' : ' ${e ? 'due' : 'ครบ'} ${scDmy(p['due_date'])}'}').join(', ');

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final rows = scList(_res['rows']);
    final items = scList(_res['items']);
    final s = scMap(_res['summary'] ?? {});
    final out = <ArRow>[];
    late List<ArCol> cols;
    if (_showBy == 'item') {
      cols = [
        ArCol(e ? 'Material' : 'วัตถุดิบ', 9),
        ArCol(e ? 'WH' : 'คลัง', 2),
        ArCol(e ? 'In stock' : 'คงเหลือ', 3, fmt: ArFmt.qty),
        ArCol(e ? 'Needed' : 'ต้องใช้', 3, fmt: ArFmt.qty),
        ArCol(e ? 'Short' : 'ขาด', 3, fmt: ArFmt.qty, blankZero: true),
        ArCol(e ? 'Incoming' : 'กำลังเข้า', 3, fmt: ArFmt.qty, blankZero: true),
        ArCol(e ? 'To buy' : 'ต้องขอซื้อ', 3, fmt: ArFmt.qty, blankZero: true),
        ArCol(e ? 'Unit' : 'หน่วย', 2),
        ArCol(e ? 'Incoming POs / MOs affected' : 'ใบสั่งซื้อ / ใบที่กระทบ', 7),
      ];
      for (final it in items) {
        final short = scNum(it['short_base']);
        out.add(ArRow(ArRowKind.detail, [
          '${it['item_code']}  ${moName(it, 'item_name_th', 'item_name_en', e)}',
          '${it['warehouse_code'] ?? ''}',
          scNum(it['on_hand_base']),
          scNum(it['need_base']),
          short,
          scNum(it['incoming_base']),
          scNum(it['to_buy_base']),
          moUom(it, e, prefix: 'base_'),
          [
            _poText(scList(it['po']), e),
            if ((it['short_mo_count'] ?? 0) > 0) e ? '${it['short_mo_count']} MO(s) affected' : 'กระทบ ${it['short_mo_count']} ใบ',
          ].where((x) => x.isNotEmpty).join(' · '),
        ], color: scNum(it['to_buy_base']) > 0 ? ImKit.red : (short > 0 ? ImKit.amber : null)));
      }
    } else {
      cols = [
        ArCol(e ? 'MO / material' : 'ใบสั่งผลิต / วัตถุดิบ', 9),
        ArCol(e ? 'Due' : 'กำหนดเสร็จ', 3),
        ArCol(e ? 'Still to issue' : 'ต้องเบิกอีก', 3, fmt: ArFmt.qty),
        ArCol(e ? 'From stock' : 'ได้จากคงเหลือ', 3, fmt: ArFmt.qty),
        ArCol(e ? 'Short' : 'ขาด', 3, fmt: ArFmt.qty, blankZero: true),
        ArCol(e ? 'Unit' : 'หน่วย', 2),
        ArCol(e ? 'Status' : 'สถานะ', 2.4),
        ArCol(e ? 'Incoming PO' : 'ใบสั่งซื้อที่รอ', 6),
      ];
      final groups = <int, List<Map<String, dynamic>>>{};
      for (final r in rows) {
        groups.putIfAbsent(r['mo_id'] as int, () => []).add(r);
      }
      for (final g in groups.values) {
        final f = g.first;
        final bad = g.where((r) => r['status'] != 'ok').length;
        out.add(ArRow(ArRowKind.group, [
          '${f['doc_no']}  ${f['mo_item_code'] ?? ''} ${moName(f, 'mo_item_name_th', 'mo_item_name_en', e)}  ·  ${f['warehouse_code'] ?? ''}',
          arDate(f['due_date']),
          null,
          null,
          null,
          '',
          bad == 0 ? (e ? 'Ready' : 'พร้อมผลิต') : (e ? '$bad short' : 'ขาด $bad'),
          '',
        ], customerCode: '${f['mo_id']}', customerName: '${f['doc_no']}'));
        for (final r in g) {
          out.add(ArRow(ArRowKind.detail, [
            '${r['item_code']}  ${moName(r, 'item_name_th', 'item_name_en', e)}',
            '',
            scNum(r['need_qty']),
            scNum(r['allocated_qty']),
            scNum(r['short_qty']),
            moUom(r, e),
            _status(r, e),
            _poText(scList(r['po_docs']), e),
          ], indent: 1, color: r['status'] == 'short' ? ImKit.red : (r['status'] == 'wait_po' ? ImKit.amber : null)));
        }
      }
    }
    final moCount = (s['mo_count'] ?? 0) as num;
    final kpis = [
      ImKpi(e ? 'Ready to produce' : 'ใบพร้อมผลิต', '${s['ready_count'] ?? 0} / $moCount',
          e ? '${s['wait_count'] ?? 0} waiting for POs' : 'รอของจากใบสั่งซื้อ ${s['wait_count'] ?? 0} ใบ'),
      ImKpi(e ? 'Short materials' : 'วัตถุดิบขาด', '${s['short_items'] ?? 0}', e ? '${s['short_mo_count'] ?? 0} MO(s) affected' : 'กระทบ ${s['short_mo_count'] ?? 0} ใบ',
          warn: (s['short_items'] ?? 0) > 0),
      ImKpi(e ? 'Incoming' : 'มีของกำลังเข้า', '${s['incoming_items'] ?? 0}', e ? 'short items with approved POs' : 'รายการขาดที่มีใบสั่งซื้ออนุมัติแล้ว'),
      ImKpi(e ? 'To requisition' : 'ต้องขอซื้อ', '${s['to_buy_items'] ?? 0}', e ? 'still short after incoming' : 'ยังขาดหลังหักของกำลังเข้า', warn: (s['to_buy_items'] ?? 0) > 0),
    ];
    final toBuy = items.where((i) => scNum(i['to_buy_base']) > 0).toList();
    return ArReportResult(
      key: ValueKey('moavail$_showBy'),
      kpis: kpis,
      cols: cols,
      rows: out,
      title: title,
      fileTh: 'วัตถุดิบพร้อมผลิต',
      fileEn: 'MoMaterialAvailability',
      condition: _runCond,
      summary: e
          ? '${s['ready_count'] ?? 0} of $moCount MOs ready · ${s['short_items'] ?? 0} short material(s)'
          : 'พร้อมผลิต ${s['ready_count'] ?? 0} จาก $moCount ใบ · วัตถุดิบขาด ${s['short_items'] ?? 0} รายการ',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      emptyText: e ? 'No materials to issue' : 'ไม่มีวัตถุดิบที่ต้องเบิก',
      toolbar: Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        FilledButton.icon(
          onPressed: _creating || toBuy.isEmpty || _prTypes.isEmpty ? null : () => _createPr(toBuy),
          icon: const Icon(Icons.playlist_add, size: 16),
          label: Text(e ? 'Create PR for shortage (${toBuy.length})' : 'สร้างใบขอซื้อส่วนที่ขาด (${toBuy.length})'),
        ),
        if (_created.isNotEmpty)
          Text('${e ? 'Created' : 'สร้างแล้ว'}: ${_created.join(', ')}', style: const TextStyle(fontSize: 12, color: ImKit.ok)),
      ]),
      onCustomer: (code, name) {
        final id = int.tryParse(code);
        if (id != null) showMoDocView(context, id: id, docNo: name, isEnglish: e);
      },
    );
  }

  /// สร้างใบขอซื้อร่าง แยกตามคลัง — จำนวน = ต้องขอซื้อ (หน่วยหลัก แก้ได้), ต้องการภายใน = กำหนดเสร็จของใบแรกที่ขาด
  Future<void> _createPr(List<Map<String, dynamic>> toBuy) async {
    final e = _isEnglish;
    final sel = {for (final i in toBuy) i: true};
    final ctrls = {for (final i in toBuy) i: TextEditingController(text: scQty(i['to_buy_base']).replaceAll(',', ''))};
    int? docId = _prTypes.length == 1 ? _prTypes.first.id : null;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(e ? 'Create purchase requisitions for shortage' : 'สร้างใบขอซื้อส่วนที่ขาด'),
          content: SizedBox(
            width: 640,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                DropdownButtonFormField<int>(
                  value: docId,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: e ? 'PR document type *' : 'ประเภทใบขอซื้อ *', border: const OutlineInputBorder(), isDense: true),
                  items: [
                    for (final d in _prTypes)
                      DropdownMenuItem(value: d.id, child: Text('${d.docCode} ${e && d.docNameEng.isNotEmpty ? d.docNameEng : d.docNameThai}', overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: (v) => setD(() => docId = v),
                ),
                const SizedBox(height: 8),
                Text(e ? 'Draft PRs, one per warehouse. Quantity in base unit, after incoming POs.' : 'ใบขอซื้อร่าง แยกตามคลัง จำนวนเป็นหน่วยหลัก หลังหักของกำลังเข้าแล้ว',
                    style: const TextStyle(fontSize: 12, color: ImKit.ink2)),
                const SizedBox(height: 8),
                for (final i in toBuy)
                  Row(children: [
                    Checkbox(value: sel[i], visualDensity: VisualDensity.compact, onChanged: (v) => setD(() => sel[i] = v ?? false)),
                    Expanded(
                      child: Text('${i['item_code']} ${moName(i, 'item_name_th', 'item_name_en', e)} · ${i['warehouse_code'] ?? ''}'
                          '${i['first_short_due'] == null ? '' : ' · ${e ? 'need by' : 'ต้องการ'} ${scDmy(i['first_short_due'])}'}',
                          style: const TextStyle(fontSize: 12.5), overflow: TextOverflow.ellipsis),
                    ),
                    SizedBox(
                      width: 110,
                      child: TextField(
                        controller: ctrls[i],
                        textAlign: TextAlign.right,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: InputDecoration(isDense: true, border: const OutlineInputBorder(), suffixText: moUom(i, e, prefix: 'base_')),
                      ),
                    ),
                  ]),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(e ? 'Create' : 'สร้าง')),
          ],
        ),
      ),
    );
    final lines = [
      for (final i in toBuy)
        if (sel[i] == true && (double.tryParse(ctrls[i]!.text.trim()) ?? 0) > 0) (i, double.parse(ctrls[i]!.text.trim())),
    ];
    for (final c in ctrls.values) {
      c.dispose();
    }
    if (ok != true || !mounted) return;
    if (docId == null || lines.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(e ? 'Select the PR type and at least one line' : 'เลือกประเภทใบขอซื้อและรายการอย่างน้อย 1 รายการ'), backgroundColor: ImKit.amber));
      return;
    }
    setState(() => _creating = true);
    final byWh = <int, List<(Map<String, dynamic>, double)>>{};
    for (final l in lines) {
      byWh.putIfAbsent(l.$1['warehouse_id'] as int, () => []).add(l);
    }
    final created = <String>[];
    final errors = <String>[];
    for (final g in byWh.entries) {
      try {
        final h = PrTransactionHeader(
          docId: docId!,
          docDate: DateTime.now(),
          warehouseId: g.key,
          description: e ? 'Shortage for manufacturing orders' : 'วัตถุดิบขาดสำหรับใบสั่งผลิต',
        );
        final d = [
          for (final l in g.value)
            PrTransactionDetail(
              lineNo: 0,
              itemId: (l.$1['item_id'] as num).toInt(),
              itemCode: '${l.$1['item_code']}',
              itemName: '${l.$1['item_name_th'] ?? ''}',
              uomId: (l.$1['base_uom_id'] as num?)?.toInt(),
              qtyRequested: l.$2,
              neededByDate: scDate(l.$1['first_short_due']),
            ),
        ];
        created.add((await PrTransactionService().createTransaction(header: h, details: d)).docNo);
      } catch (ex) {
        errors.add('${g.value.first.$1['warehouse_code']}: ${ex.toString().replaceFirst('Exception: ', '')}');
      }
    }
    if (!mounted) return;
    setState(() {
      _creating = false;
      _created = created;
    });
    if (errors.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(errors.join('\n')), backgroundColor: Colors.red, duration: const Duration(seconds: 8)));
    } else if (created.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'Created ${created.join(', ')}' : 'สร้างใบขอซื้อ ${created.join(', ')} แล้ว'), backgroundColor: ImKit.ok));
    }
    await _generate(keepCreated: true);
  }
}

// lib/po/screens/po_replenishment_report_screen.dart — ใบแนะนำสั่งซื้อเพื่อเติมสต็อก บนชุดรายงานกลาง
// (user 2026-12-04, project_po_redesign ข้อ 1-6)
//   ซ้าย: ณ วันที่ + ย้อนหลัง/ให้พอ (วัน) · คลัง (ต้องเลือก) · สินค้า (ช่วงรหัส หมวดรวมหมวดย่อย) · ความต้องการจาก (ขาย/รับคืน/
//         เบิกใช้ 60/เบิกผลิต 90) + หักที่สั่งแล้วยังไม่ยืนยัน (PO ร่าง/รออนุมัติ, PR ยังไม่ออก PO) · เอกสารที่จะสร้าง · เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป + แท็บ "เลือกและสั่งซื้อ" (ตารางจัดกลุ่มตามคลัง ติ๊กเลือก แก้จำนวนหน่วยซื้อ/ผู้ขายได้) / "พิมพ์ / ส่งออก" (PDF/Excel)
//   ปุ่มสร้างใบขอซื้อ / ใบสั่งซื้อ: แยกเอกสารตาม (ผู้ขาย, คลัง, สกุลเงิน) จำนวนเป็นหน่วยซื้อเริ่มต้นของสินค้า ราคาจากใบสั่งซื้อที่อนุมัติล่าสุด
//   เอกสารที่สร้างเป็นร่าง ตรวจ/แก้ต่อที่หน้าเอกสาร · สร้างแล้วกดประมวลผลใหม่ รายการจะถูกหักเป็น "สั่งแล้วยังไม่ยืนยัน"
//   backend: GET /po_replenishment/suggestions (สูตรเต็มดู poReplenishmentController.js)
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../ap/widgets/ap_report_kit.dart';
import '../../ap/widgets/ap_vendor_list_widget.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../im/widgets/im_report_kit.dart';
import '../../sa/models/sa_company.dart';
import '../../sa/models/sa_module_document.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../models/po_pr_transaction.dart';
import '../models/po_transaction.dart';
import '../services/po_pr_transaction_service.dart';
import '../services/po_transaction_service.dart';
import '../widgets/po_report_kit.dart';
import '../../im/models/im_uom.dart';

class PoReplenishmentReportScreen extends StatefulWidget {
  const PoReplenishmentReportScreen({super.key});

  @override
  State<PoReplenishmentReportScreen> createState() => _State();
}

class _Sug {
  final Map<String, dynamic> j;
  final TextEditingController qty;
  bool sel = false;
  int? vendorId;
  String vendorCode, vendorTh, vendorEn;
  bool vendorChanged = false;
  _Sug(this.j)
      : qty = TextEditingController(text: imQty(j['order_qty'])),
        vendorId = (j['vendor_id'] as num?)?.toInt(),
        vendorCode = '${j['vendor_code'] ?? ''}',
        vendorTh = '${j['vendor_name_th'] ?? ''}',
        vendorEn = '${j['vendor_name_en'] ?? ''}';
  int get itemId => (j['item_id'] as num).toInt();
  int get warehouseId => (j['warehouse_id'] as num).toInt();
  int? get uomId => (j['order_uom_id'] as num?)?.toInt();
  double get factor => arNum(j['order_factor']) == 0 ? 1 : arNum(j['order_factor']);
  double get orderQty => double.tryParse(qty.text.replaceAll(',', '')) ?? 0;
  double get price => arNum(j['order_unit_price']);
  String get cur => '${j['currency_code'] ?? ''}';
  double get rate => arNum(j['exchange_rate']) == 0 ? 1 : arNum(j['exchange_rate']);
  double get valueLc => orderQty * price * rate;
  String vendor(bool e) => vendorId == null ? '' : '$vendorCode  ${e && vendorEn.isNotEmpty ? vendorEn : vendorTh}';
}

const _demandKeys = ['sales', 'returns', 'issue', 'mo'];
const _deductKeys = ['po_draft', 'pr_open'];

class _State extends State<PoReplenishmentReportScreen> {
  final _im = ImFilter()..types.clear();
  final Set<int> _wh = {};
  final _lookback = TextEditingController(text: '90');
  final _coverage = TextEditingController(text: '30');
  final Set<String> _demand = {..._demandKeys};
  final Set<String> _deduct = {..._deductKeys};
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false, _creating = false;
  String? _error;
  bool _isEnglish = false;
  DateTime _asOf = DateTime.now();

  List<ModuleDocument> _prTypes = [], _poTypes = [];
  int? _prDocId, _poDocId;

  List<_Sug> _rows = [];
  int _covered = 0;
  int _tab = 0;
  final Set<int> _collapsed = {};
  List<String> _created = [];
  String _createdKind = '';
  String _runCond = '';
  int _version = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _im.dispose();
    _lookback.dispose();
    _coverage.dispose();
    for (final r in _rows) {
      r.qty.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      _userName = (await AuthService().getAuthHeader())['UserName'] ?? '';
      _company = await CompanyService().fetchCompany();
      await Future.wait([ImFilter.loadLookups(), ApFilter.loadLookups()]);
      try {
        _prTypes = (await PrTransactionService().fetchDocTypesByUser()).where((d) => d.isDocType).toList();
        _poTypes = (await PoTransactionService().fetchDocTypesByUser()).where((d) => d.isDocType).toList();
      } catch (_) {}
      if (_prTypes.isNotEmpty) _prDocId = _prTypes.first.id;
      if (_poTypes.isNotEmpty) _poDocId = _poTypes.first.id;
    } catch (ex) {
      _error = ex.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _loading = false);
  }

  String _demandName(String k, bool e) => switch (k) {
        'sales' => e ? 'Sales' : 'ขาย',
        'returns' => e ? '- Customer returns' : '− รับคืน',
        'issue' => e ? 'Issues (60)' : 'เบิกใช้ (60)',
        'mo' => e ? 'MO issues (90)' : 'เบิกผลิต (90)',
        _ => k,
      };
  String _deductName(String k, bool e) => switch (k) {
        'po_draft' => e ? 'Draft / pending POs' : 'PO ร่าง/รออนุมัติ',
        'pr_open' => e ? 'Approved PRs not ordered' : 'PR อนุมัติยังไม่ออก PO',
        _ => k,
      };

  Future<void> _generate({bool keepCreated = false}) async {
    final e = _isEnglish;
    if (_wh.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'Please select at least 1 warehouse' : 'กรุณาเลือกคลังสินค้าอย่างน้อย 1 คลัง'), backgroundColor: ImKit.amber));
      return;
    }
    setState(() => _generating = true);
    try {
      final j = await poGet('po_replenishment/suggestions', {
        'warehouse_ids': _wh.join(','),
        'as_of': arYmd.format(_asOf),
        'lookback_days': '${int.tryParse(_lookback.text) ?? 90}',
        'coverage_days': '${int.tryParse(_coverage.text) ?? 30}',
        'demand': _demand.join(','),
        'deduct': _deduct.join(','),
        ..._im.params(branch: false, uom: false, warehouse: false),
      }) as Map;
      if (!mounted) return;
      for (final r in _rows) {
        r.qty.dispose();
      }
      setState(() {
        _rows = [for (final x in (j['rows'] as List? ?? const [])) _Sug(Map<String, dynamic>.from(x as Map))];
        _covered = (j['covered_by_unconfirmed'] as num?)?.toInt() ?? 0;
        _generated = true;
        _collapsed.clear();
        if (!keepCreated) _created = [];
        _runCond = [
          '${e ? 'As of' : 'ณ'} ${arDmy.format(_asOf)}',
          PoWarehouseCard.label2(_wh, e),
          _im.label(e, warehouse: false),
          '${e ? 'Look back' : 'ย้อนหลัง'} ${_lookback.text} ${e ? 'd, cover' : 'วัน ให้พอ'} ${_coverage.text} ${e ? 'd' : 'วัน'}',
          '${e ? 'Demand' : 'ความต้องการ'}: ${_demand.map((k) => _demandName(k, e)).join(', ')}',
          '${e ? 'Deduct' : 'หัก'}: ${_deduct.isEmpty ? (e ? 'approved POs only' : 'เฉพาะ PO อนุมัติ') : _deduct.map((k) => _deductName(k, e)).join(', ')}',
        ].where((s) => s.isNotEmpty).join('  |  ');
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  List<_Sug> get _selected => _rows.where((r) => r.sel && r.orderQty > 0).toList();

  /// เอกสาร 1 ใบต่อ (ผู้ขาย, คลัง, สกุลเงิน)
  Map<String, List<_Sug>> _docGroups(List<_Sug> rows) {
    final m = <String, List<_Sug>>{};
    for (final r in rows) {
      m.putIfAbsent('${r.vendorId ?? ''}|${r.warehouseId}|${r.vendorChanged ? '' : r.cur}', () => []).add(r);
    }
    return m;
  }

  Future<void> _create(bool po) async {
    final e = _isEnglish;
    final sel = _selected;
    if (sel.isEmpty) return;
    final docId = po ? _poDocId : _prDocId;
    if (docId == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'No document type available' : 'ไม่พบประเภทเอกสารที่มีสิทธิ์'), backgroundColor: Colors.red));
      return;
    }
    if (po) {
      final miss = sel.where((r) => r.vendorId == null).map((r) => r.j['item_code']).toList();
      if (miss.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(e ? 'Choose a vendor first for: ${miss.join(', ')}' : 'กรุณาเลือกผู้ขายก่อนสำหรับ: ${miss.join(', ')}'), backgroundColor: ImKit.amber));
        return;
      }
    }
    final groups = _docGroups(sel);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(po ? (e ? 'Create purchase orders' : 'สร้างใบสั่งซื้อ') : (e ? 'Create purchase requisitions' : 'สร้างใบขอซื้อ')),
        content: Text(e
            ? 'Create ${groups.length} draft ${po ? 'POs' : 'PRs'} for ${sel.length} lines (one per vendor + warehouse + currency)?'
            : 'สร้าง${po ? 'ใบสั่งซื้อ' : 'ใบขอซื้อ'}ร่าง ${groups.length} ใบ จาก ${sel.length} รายการ (แยกตามผู้ขาย + คลัง + สกุลเงิน) ใช่หรือไม่?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: Text(e ? 'Create' : 'สร้าง')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _creating = true);
    final created = <String>[];
    final errors = <String>[];
    final desc = e ? 'Created from the replenishment suggestion' : 'สร้างจากใบแนะนำสั่งซื้อเพื่อเติมสต็อก';
    for (final g in groups.values) {
      final f = g.first;
      final keepCur = !f.vendorChanged && f.cur.isNotEmpty;
      final curId = keepCur ? (f.j['currency_id'] as num?)?.toInt() : null;
      try {
        if (po) {
          final h = PoTransactionHeader(
            docId: docId,
            docDate: DateTime.now(),
            vendorId: f.vendorId!,
            warehouseId: f.warehouseId,
            currencyId: curId,
            currencyCode: keepCur ? f.cur : null,
            exchangeRate: keepCur ? f.rate : 1,
            description: desc,
          );
          final d = [
            for (final r in g)
              PoTransactionDetail(
                  lineNo: 0, itemId: r.itemId, itemCode: '${r.j['item_code']}', itemName: '${r.j['item_name_th']}', uomId: r.uomId, qtyOrdered: r.orderQty, unitPriceFc: r.vendorChanged ? 0 : r.price),
          ];
          created.add((await PoTransactionService().createTransaction(header: h, details: d)).docNo);
        } else {
          final h = PrTransactionHeader(
            docId: docId,
            docDate: DateTime.now(),
            vendorId: f.vendorId,
            warehouseId: f.warehouseId,
            currencyId: curId,
            currencyCode: keepCur ? f.cur : null,
            exchangeRate: keepCur ? f.rate : 1,
            description: desc,
          );
          final d = [
            for (final r in g)
              PrTransactionDetail(
                  lineNo: 0, itemId: r.itemId, itemCode: '${r.j['item_code']}', itemName: '${r.j['item_name_th']}', uomId: r.uomId, qtyRequested: r.orderQty, estimatedUnitCost: r.vendorChanged ? 0 : r.price),
          ];
          created.add((await PrTransactionService().createTransaction(header: h, details: d)).docNo);
        }
      } catch (ex) {
        errors.add('${f.vendorCode.isEmpty ? '-' : f.vendorCode}/${f.j['warehouse_code']}: ${ex.toString().replaceFirst('Exception: ', '')}');
      }
    }
    if (!mounted) return;
    setState(() {
      _creating = false;
      _created = created;
      _createdKind = po ? 'PO' : 'PR';
    });
    if (errors.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(errors.join('\n')), backgroundColor: Colors.red, duration: const Duration(seconds: 8)));
    }
    // ประมวลผลใหม่ — เอกสารที่สร้างจะถูกหักเป็น "สั่งแล้วยังไม่ยืนยัน"
    await _generate(keepCreated: true);
  }

  Future<void> _pickVendor(_Sug r) async {
    await ApVendorListWidget.search(context, onSelected: (v) {
      setState(() {
        final changed = v.id != (r.j['vendor_id'] as num?)?.toInt();
        r.vendorId = v.id;
        r.vendorCode = v.vendorCode;
        r.vendorTh = v.vendorNameTh;
        r.vendorEn = v.vendorNameEn ?? '';
        r.vendorChanged = changed;
        r.sel = true;
      });
    });
  }

  Map<String, dynamic> _presetNow() => {
        'im': _im.toPreset(),
        'wh': _wh.toList(),
        'lb': _lookback.text,
        'cv': _coverage.text,
        'dm': _demand.toList(),
        'dd': _deduct.toList(),
      };
  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      if (p['im'] is Map) _im.applyPreset(Map<String, dynamic>.from(p['im'] as Map));
      _wh
        ..clear()
        ..addAll(((p['wh'] as List?) ?? const []).map((x) => (x as num).toInt()));
      _lookback.text = '${p['lb'] ?? '90'}';
      _coverage.text = '${p['cv'] ?? '30'}';
      if (p['dm'] is List) {
        _demand
          ..clear()
          ..addAll((p['dm'] as List).map((x) => '$x'));
      }
      if (p['dd'] is List) {
        _deduct
          ..clear()
          ..addAll((p['dd'] as List).map((x) => '$x'));
      }
    });
    _generate();
  }

  Widget _num(TextEditingController c) => TextField(
        controller: c,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        style: const TextStyle(fontSize: 12.5),
        decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 9)),
      );

  Widget _toggles(bool e, Set<String> sel, List<String> keys, String Function(String, bool) name) => Wrap(spacing: 4, runSpacing: 4, children: [
        for (final k in keys) ReportChip(name(k, e), sel.contains(k), () => setState(() => sel.contains(k) ? sel.remove(k) : sel.add(k))),
      ]);

  Widget _drop(int? value, List<ModuleDocument> items, bool e, ValueChanged<int?> on) => DropdownButtonFormField<int>(
        value: items.any((x) => x.id == value) ? value : null,
        isExpanded: true,
        isDense: true,
        decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 9)),
        items: [
          for (final d in items)
            DropdownMenuItem(value: d.id, child: Text('${d.docCode}  ${e && d.docNameEng.isNotEmpty ? d.docNameEng : d.docNameThai}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5))),
        ],
        onChanged: on,
      );

  List<Widget> _filters(bool e) => [
        ReportFilterCard(no: 1, title: e ? 'Date and period' : 'วันที่และช่วงคำนวณ', color: ImKit.gDoc, children: [
          ReportLabel(e ? 'As of (stock and open orders on this date)' : 'ณ วันที่ (คงเหลือและใบที่ค้างคิด ณ วันนี้)'),
          ArDateField('', _asOf, (d) => setState(() => _asOf = d ?? _asOf)),
          ReportLabel(e ? 'Look back (days) / cover (days)' : 'ย้อนหลัง (วัน) / ให้พอ (วัน)'),
          Row(children: [Expanded(child: _num(_lookback)), const SizedBox(width: 6), Expanded(child: _num(_coverage))]),
        ]),
        PoWarehouseCard(no: 2, isEnglish: e, selected: _wh, required: true, onChanged: () => setState(() {})),
        ImItemFilterCard(filter: _im, no: 3, isEnglish: e, onChanged: () => setState(() {}), showType: false, showCosting: false),
        ReportFilterCard(no: 4, title: e ? 'Calculation' : 'การคำนวณ', color: ImKit.gParty, children: [
          ReportLabel(e ? 'Demand from' : 'ความต้องการจาก'),
          _toggles(e, _demand, _demandKeys, _demandName),
          ReportLabel(e ? 'Deduct already ordered (not yet confirmed)' : 'หักที่สั่งไปแล้ว (ยังไม่ยืนยัน)'),
          _toggles(e, _deduct, _deductKeys, _deductName),
          Text(e ? 'Approved POs are always counted as incoming.' : 'ใบสั่งซื้อที่อนุมัติแล้วนับเป็น "กำลังเข้า" เสมอ', style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
        ]),
        ReportFilterCard(no: 5, title: e ? 'Documents to create' : 'เอกสารที่จะสร้าง', color: ImKit.gFin, children: [
          ReportLabel(e ? 'Purchase requisition type' : 'ประเภทใบขอซื้อ'),
          _drop(_prDocId, _prTypes, e, (v) => setState(() => _prDocId = v)),
          ReportLabel(e ? 'Purchase order type' : 'ประเภทใบสั่งซื้อ'),
          _drop(_poDocId, _poTypes, e, (v) => setState(() => _poDocId = v)),
        ]),
        ReportFilterCard(no: 6, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'po_replenishment', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final canCreate = menu?.canCreate ?? true;
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Purchase Replenishment Suggestion' : 'ใบแนะนำสั่งซื้อเพื่อเติมสต็อก'));
    final sel = _selected;
    final nDocs = _docGroups(sel).length;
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
                  actions: [
                    if (canCreate && _generated) ...[
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white70)),
                        onPressed: sel.isEmpty || _creating ? null : () => _create(false),
                        icon: const Icon(Icons.playlist_add, size: 16),
                        label: Text(e ? 'Create PR ($nDocs)' : 'สร้างใบขอซื้อ ($nDocs)'),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: ImKit.gold, foregroundColor: const Color(0xFF0B3A2A)),
                        onPressed: sel.isEmpty || _creating ? null : () => _create(true),
                        icon: const Icon(Icons.shopping_cart_checkout, size: 16),
                        label: Text(e ? 'Create PO ($nDocs)' : 'สร้างใบสั่งซื้อ ($nDocs)'),
                      ),
                    ],
                  ],
                  body: !_generated
                      ? Center(child: Text(e ? 'Choose warehouses and press Generate' : 'เลือกคลังแล้วกด "ประมวลผล"', style: const TextStyle(color: ImKit.ink2)))
                      : _body(e, title, menu?.canPrint ?? true, menu?.canExport ?? true),
                ),
    );
  }

  Widget _body(bool e, String title, bool canPrint, bool canExport) {
    final base = ApFilter.baseCurrency;
    final below = _rows.where((r) => r.j['below_reorder'] == true).length;
    final uncRows = _rows.where((r) => arNum(r.j['unconfirmed']) > 0).length;
    final value = _rows.fold(0.0, (s, r) => s + r.valueLc);
    final sel = _selected;
    final selVendors = {for (final r in sel) r.vendorId}.length;
    final selWh = {for (final r in sel) r.warehouseId}.length;
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ReportKpiRow([
          ImKpi(e ? 'To order' : 'ต้องสั่ง', e ? '${_rows.length} lines' : '${_rows.length} รายการ', e ? 'item x warehouse' : 'สินค้า x คลัง'),
          ImKpi(e ? 'Below reorder point' : 'ต่ำกว่าจุดสั่งซื้อ', '$below', e ? 'stock + incoming' : 'คงเหลือ + กำลังเข้า', warn: below > 0),
          ImKpi(e ? 'Ordered, not confirmed' : 'สั่งแล้วยังไม่ยืนยัน', '$uncRows',
              e ? '$_covered more fully covered' : 'อีก $_covered รายการพอแล้วจากที่สั่งไว้'),
          ImKpi(e ? 'Estimated value' : 'มูลค่าประมาณ', '${arMoney.format(value)} $base', e ? 'at the last approved price' : 'ตามราคาล่าสุดที่อนุมัติ'),
          ImKpi(e ? 'Selected' : 'เลือกแล้ว', '${sel.length}', e ? '$selVendors vendors · $selWh whse -> ${_docGroups(sel).length} docs' : '$selVendors ผู้ขาย · $selWh คลัง -> ${_docGroups(sel).length} เอกสาร'),
        ]),
        if (_created.isNotEmpty) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: ImKit.okSoft, border: Border.all(color: const Color(0xFFBFE0C9)), borderRadius: BorderRadius.circular(9)),
            child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 12, runSpacing: 6, children: [
              Text(
                  _createdKind == 'PO'
                      ? (e ? 'Created ${_created.length} draft POs:' : 'สร้างใบสั่งซื้อร่างแล้ว ${_created.length} ใบ:')
                      : (e ? 'Created ${_created.length} draft PRs:' : 'สร้างใบขอซื้อร่างแล้ว ${_created.length} ใบ:'),
                  style: const TextStyle(color: ImKit.ok, fontWeight: FontWeight.w600)),
              Text(_created.join(', '), style: const TextStyle(fontSize: 12.5)),
              OutlinedButton.icon(
                onPressed: () => _createdKind == 'PO'
                    ? ImKit.openMenu(context, 'PoTransactionScreen', 'ใบสั่งซื้อ', 'Purchase Order', e)
                    : ImKit.openMenu(context, 'PrTransactionScreen', 'ใบขอซื้อ', 'Purchase Requisition', e),
                icon: const Icon(Icons.open_in_new, size: 16),
                label: Text(e ? 'Open menu' : 'เปิดเมนู'),
              ),
            ]),
          ),
        ],
        const SizedBox(height: 10),
        Row(children: [
          ReportTabs(labels: [e ? 'Select and order' : 'เลือกและสั่งซื้อ', e ? 'Print / export' : 'พิมพ์ / ส่งออก'], index: _tab, onChanged: (i) => setState(() {
                _tab = i;
                if (i == 1) _version++;
              })),
          const Spacer(),
          if (_tab == 0 && _rows.isNotEmpty)
            Text(e ? 'Tap "not confirmed" to see the documents · created documents are drafts' : 'ชี้ที่ "ยังไม่ยืนยัน" เพื่อดูเลขที่เอกสาร · เอกสารที่สร้างเป็นร่าง',
                style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
        ]),
        const SizedBox(height: 8),
        Expanded(
          child: _tab == 1
              ? _printView(e, title, canPrint, canExport)
              : Container(
                  decoration: BoxDecoration(color: Colors.white, border: Border.all(color: ImKit.line), borderRadius: BorderRadius.circular(10)),
                  clipBehavior: Clip.antiAlias,
                  child: _rows.isEmpty
                      ? Center(child: Text(e ? 'Nothing needs ordering' : 'ไม่มีรายการที่ต้องสั่งซื้อ', style: const TextStyle(color: ImKit.ink2)))
                      : _table(e),
                ),
        ),
      ]),
    );
  }

  String _item(Map<String, dynamic> j, bool e) => '${j['item_code']}  ${imName(j, 'item_name_th', 'item_name_en', e)}';
  String _whName(Map<String, dynamic> j, bool e) => '${j['warehouse_code']}  ${imName(j, 'warehouse_name_th', 'warehouse_name_en', e)}';
  String _unconfirmedTip(Map<String, dynamic> j, bool e) => [
        if (j['po_draft_docs'] != null) '${e ? 'Draft/pending PO' : 'PO ร่าง/รออนุมัติ'}: ${j['po_draft_docs']} (${imQty(j['po_draft_qty'])})',
        if (j['pr_open_docs'] != null) '${e ? 'PR not ordered' : 'PR ยังไม่ออก PO'}: ${j['pr_open_docs']} (${imQty(j['pr_open_qty'])})',
      ].join('\n');

  Widget _table(bool e) {
    final th = ScreenTheme.of(context);
    const w = <double>[36, 250, 80, 80, 92, 70, 72, 80, 150, 220, 150];
    final total = w.fold<double>(0, (s, x) => s + x) + 28;
    Widget cell(int i, Widget c) => SizedBox(width: w[i], child: c);
    Text t(String s, {bool b = false, bool right = false, Color? c, double fs = 12.5}) => Text(s,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: right ? TextAlign.right : TextAlign.left,
        style: TextStyle(fontSize: fs, fontWeight: b ? FontWeight.w600 : null, color: c, fontFeatures: right ? const [FontFeature.tabularFigures()] : null));
    final groups = <int, List<_Sug>>{};
    for (final r in _rows) {
      groups.putIfAbsent(r.warehouseId, () => []).add(r);
    }
    final items = <Object>[];
    for (final g in groups.entries) {
      items.add(g.key);
      if (!_collapsed.contains(g.key)) items.addAll(g.value);
    }
    final all = _rows.every((r) => r.sel);
    return ReportScroll2D(
      minWidth: total,
      builder: (v) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          color: const Color(0xFFF6F8FA),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(children: [
            cell(0, Checkbox(
                value: all ? true : (_rows.any((r) => r.sel) ? null : false),
                tristate: true,
                visualDensity: VisualDensity.compact,
                onChanged: (_) => setState(() {
                      for (final r in _rows) {
                        r.sel = !all;
                      }
                    }))),
            cell(1, t(e ? 'Item' : 'สินค้า', b: true)),
            cell(2, t(e ? 'On hand' : 'คงเหลือ', b: true, right: true)),
            cell(3, t(e ? 'Incoming' : 'กำลังเข้า', b: true, right: true)),
            cell(4, t(e ? 'Not confirmed' : 'ยังไม่ยืนยัน', b: true, right: true)),
            cell(5, t(e ? 'Use/day' : 'ใช้/วัน', b: true, right: true)),
            cell(6, t(e ? 'Reorder' : 'จุดสั่ง', b: true, right: true)),
            cell(7, t(e ? 'Suggested' : 'แนะนำ', b: true, right: true)),
            cell(8, Padding(padding: const EdgeInsets.only(left: 10), child: t(e ? 'Order qty (purchase unit)' : 'สั่ง (หน่วยซื้อ)', b: true))),
            cell(9, t(e ? 'Vendor (editable)' : 'ผู้ขาย (แก้ได้)', b: true)),
            cell(10, t(e ? 'Last price' : 'ราคาล่าสุด', b: true, right: true)),
          ]),
        ),
        const Divider(height: 1, color: Color(0xFFDDE3EA)),
        Expanded(
          child: ListView.builder(
            controller: v,
            itemCount: items.length,
            itemBuilder: (_, i) {
              final it = items[i];
              if (it is int) {
                final g = groups[it]!;
                final on = g.every((r) => r.sel);
                final some = g.any((r) => r.sel);
                final col = _collapsed.contains(it);
                return InkWell(
                  onTap: () => setState(() => col ? _collapsed.remove(it) : _collapsed.add(it)),
                  child: Container(
                    color: const Color(0xFFF3F5F6),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                    child: Row(children: [
                      cell(0, Checkbox(
                          value: on ? true : (some ? null : false),
                          tristate: true,
                          visualDensity: VisualDensity.compact,
                          onChanged: (_) => setState(() {
                                for (final r in g) {
                                  r.sel = !on;
                                }
                              }))),
                      Icon(col ? Icons.chevron_right : Icons.expand_more, size: 18, color: ImKit.ink2),
                      t(_whName(g.first.j, e), b: true, c: th.ink),
                      const SizedBox(width: 8),
                      Text(e ? '${g.length} lines' : '${g.length} รายการ', style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
                    ]),
                  ),
                );
              }
              final r = it as _Sug;
              final j = r.j;
              final unc = arNum(j['unconfirmed']);
              final isPu = j['is_purchase_uom'] == true;
              final baseQty = r.orderQty * r.factor;
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEEF1F4)))),
                child: Row(children: [
                  cell(0, Checkbox(value: r.sel, visualDensity: VisualDensity.compact, onChanged: (x) => setState(() => r.sel = x == true))),
                  cell(1, Tooltip(
                    message: '${e ? 'Demand' : 'ความต้องการ'}: ${e ? 'sold' : 'ขาย'} ${imQty(j['sold'])} - ${e ? 'returned' : 'รับคืน'} ${imQty(j['returned'])} + ${e ? 'issued' : 'เบิกใช้'} ${imQty(j['issued'])} + ${e ? 'MO' : 'เบิกผลิต'} ${imQty(j['mo_issued'])}',
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      t(_item(j, e)),
                      if (j['below_reorder'] == true) t(e ? 'below reorder point' : 'ต่ำกว่าจุดสั่งซื้อ', c: ImKit.red, fs: 11),
                    ]),
                  )),
                  cell(2, t(imQty(j['on_hand']).isEmpty ? '0' : imQty(j['on_hand']), right: true)),
                  cell(3, t(imQty(j['incoming']), right: true)),
                  cell(4, unc > 0
                      ? Tooltip(message: _unconfirmedTip(j, e), child: t(imQty(unc), right: true, c: ImKit.amber, b: true))
                      : t('', right: true)),
                  cell(5, t(arNum(j['avg_daily_sales']).toStringAsFixed(2), right: true)),
                  cell(6, t(imQty(j['reorder_point']), right: true)),
                  cell(7, t('${imQty(j['suggested_base_qty'])} ${uomNameOf(j, e)}', right: true)),
                  cell(8, Padding(
                    padding: const EdgeInsets.only(left: 10),
                    child: Row(children: [
                      SizedBox(
                        width: 62,
                        child: TextField(
                          controller: r.qty,
                          textAlign: TextAlign.right,
                          style: const TextStyle(fontSize: 12.5),
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          onChanged: (_) => setState(() => r.sel = r.orderQty > 0),
                          decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 7)),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Tooltip(
                          message: isPu ? '1 ${uomNameOf(j, e, 'order_uom')} = ${imQty(r.factor)} ${uomNameOf(j, e)}' : (e ? 'No default purchase unit - base unit' : 'ไม่ได้ตั้งหน่วยซื้อ ใช้หน่วยหลัก'),
                          child: t(isPu ? '${uomNameOf(j, e, 'order_uom')} (${imQty(baseQty)})' : uomNameOf(j, e, 'order_uom'), c: isPu ? null : ImKit.ink3),
                        ),
                      ),
                    ]),
                  )),
                  cell(9, InkWell(
                    onTap: () => _pickVendor(r),
                    child: Row(children: [
                      Expanded(
                          child: t(r.vendorId == null ? (e ? 'Never bought - choose vendor' : 'ยังไม่เคยซื้อ - เลือกผู้ขาย') : r.vendor(e),
                              c: r.vendorId == null ? ImKit.amber : (r.vendorChanged ? th.ink : null))),
                      const Icon(Icons.arrow_drop_down, size: 18, color: ImKit.ink2),
                    ]),
                  )),
                  cell(10, Tooltip(
                    message: j['last_po_doc_no'] == null ? '' : '${j['last_po_doc_no']}  ${arDate(j['last_purchase_date'])}',
                    child: t(
                        r.vendorChanged
                            ? (e ? 'new vendor - enter price' : 'ผู้ขายใหม่ - ระบุราคา')
                            : (j['order_unit_price'] == null ? '-' : '${arMoney.format(r.price)} ${r.cur}/${uomNameOf(j, e, 'order_uom')}'),
                        right: true,
                        c: r.vendorChanged ? ImKit.ink3 : null),
                  )),
                ]),
              );
            },
          ),
        ),
      ]),
    );
  }

  Widget _printView(bool e, String title, bool canPrint, bool canExport) {
    final rows = <ArRow>[];
    final groups = <int, List<_Sug>>{};
    for (final r in _rows) {
      groups.putIfAbsent(r.warehouseId, () => []).add(r);
    }
    double total = 0;
    for (final g in groups.values) {
      final gv = g.fold(0.0, (s, r) => s + r.valueLc);
      total += gv;
      rows.add(ArRow(ArRowKind.group, ['${_whName(g.first.j, e)}  (${g.length})', null, null, null, null, null, null, null, '', '', gv]));
      for (final r in g) {
        final j = r.j;
        rows.add(ArRow(ArRowKind.detail, [
          _item(j, e),
          arNum(j['on_hand']),
          arNum(j['incoming']),
          arNum(j['unconfirmed']),
          arNum(j['avg_daily_sales']),
          arNum(j['reorder_point']),
          arNum(j['suggested_base_qty']),
          r.orderQty,
          uomNameOf(j, e, 'order_uom'),
          r.vendor(e),
          r.valueLc,
        ], indent: 1, color: j['below_reorder'] == true ? ImKit.red : null));
      }
    }
    rows.add(ArRow(ArRowKind.total, [e ? 'Grand total' : 'รวมทั้งสิ้น', null, null, null, null, null, null, null, '', '', total]));
    return ArReportResult(
      key: const ValueKey('poreplenish'),
      kpis: const [],
      cols: [
        ArCol(e ? 'Item' : 'สินค้า', 9),
        ArCol(e ? 'On hand' : 'คงเหลือ', 2.4, fmt: ArFmt.qty),
        ArCol(e ? 'Incoming' : 'กำลังเข้า', 2.4, fmt: ArFmt.qty),
        ArCol(e ? 'Not confirmed' : 'ยังไม่ยืนยัน', 2.6, fmt: ArFmt.qty),
        ArCol(e ? 'Use/day' : 'ใช้/วัน', 2.2, fmt: ArFmt.money),
        ArCol(e ? 'Reorder' : 'จุดสั่ง', 2.2, fmt: ArFmt.qty),
        ArCol(e ? 'Suggested (base)' : 'แนะนำ (หน่วยหลัก)', 2.8, fmt: ArFmt.qty),
        ArCol(e ? 'Order' : 'สั่ง', 2.2, fmt: ArFmt.qty),
        ArCol(e ? 'Unit' : 'หน่วย', 2),
        ArCol(e ? 'Vendor' : 'ผู้ขาย', 7),
        ArCol('${e ? 'Value' : 'มูลค่า'} ${ApFilter.baseCurrency}', 3.4, fmt: ArFmt.money),
      ],
      rows: rows,
      title: title,
      fileTh: 'ใบแนะนำสั่งซื้อ',
      fileEn: 'PoReplenishment',
      condition: _runCond,
      summary: e ? '${_rows.length} lines · ${arMoney.format(total)}' : '${_rows.length} รายการ · ${arMoney.format(total)}',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      emptyText: e ? 'Nothing needs ordering' : 'ไม่มีรายการที่ต้องสั่งซื้อ',
    );
  }
}

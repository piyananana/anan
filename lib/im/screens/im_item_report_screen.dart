// lib/im/screens/im_item_report_screen.dart — รายงานข้อมูลสินค้า บนชุดรายงานกลาง (user 2026-12-02, project_im_redesign_parts ส่วนที่ 1)
//   ซ้าย: สินค้า (ตัวกรองมาตรฐาน IM) / คุณสมบัติ (สถานะ ซื้อ ขาย ผลิต ล็อต ซีเรียล) / ยอดคงเหลือ (คลัง สาขา ไม่เคลื่อนไหวเกิน N วัน
//         ต่ำกว่าจุดสั่งซื้อ) / หมวดรายละเอียดที่พิมพ์ (คงหมวดและรูปแบบข้อความเดิม) / เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป + ตารางจัดกลุ่มตามกลุ่มสินค้า (ยอดคงเหลือ เคลื่อนไหวล่าสุด) / PDF / Excel
//   backend: GET /im_report/items (ยอด ณ วันนี้รวมยอดยกมาที่นำเข้า) — โหลดรายละเอียดทีละสินค้าเฉพาะเมื่อเลือกหมวดที่ต้องใช้
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../cd/models/cd_vat_rate.dart';
import '../../cd/services/cd_vat_rate_service.dart';
import '../../sa/models/sa_company.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../models/im_item.dart';
import '../models/im_price_list.dart';
import '../services/im_item_service.dart';
import '../services/im_price_list_service.dart';
import '../widgets/im_master_kit.dart';
import '../widgets/im_report_kit.dart';

enum _Section { generalInfo, uomInfo, warehouseInfo, glAccount, priceList }

String _secLabel(_Section s, bool e) => switch (s) {
      _Section.generalInfo => e ? 'General information' : 'ข้อมูลทั่วไป',
      _Section.uomInfo => e ? 'Units of measure' : 'หน่วยนับ',
      _Section.warehouseInfo => e ? 'Warehouse settings' : 'การตั้งค่าคลังสินค้า',
      _Section.glAccount => e ? 'GL account codes' : 'รหัสบัญชี GL',
      _Section.priceList => e ? 'Price list' : 'ตารางราคา',
    };

class ImItemReportScreen extends StatefulWidget {
  const ImItemReportScreen({super.key});
  @override
  State<ImItemReportScreen> createState() => _State();
}

class _State extends State<ImItemReportScreen> {
  final _f = ImFilter();
  final _idleCtrl = TextEditingController(text: '180');
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  String _status = 'active'; // '' / active / inactive
  final Map<String, bool?> _flags = {'is_purchase_item': null, 'is_sales_item': null, 'is_manufactured': null, 'is_lot_tracked': null, 'is_serial_tracked': null};
  bool _idleOnly = false, _belowReorder = false;
  final List<_Section> _sections = [];
  List<VatRate> _vatRates = [];

  List<Map<String, dynamic>> _rows = [];
  final Map<int, ImItem> _full = {};
  final Map<int, List<ImItemPriceRow>> _prices = {};
  String _runCond = '';
  int _version = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _f.dispose();
    _idleCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      _userName = (await AuthService().getAuthHeader())['UserName'] ?? '';
      _company = await CompanyService().fetchCompany();
      await ImFilter.loadLookups();
      try {
        _vatRates = await VatRateService().fetchRows();
      } catch (_) {}
    } catch (ex) {
      _error = ex.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _loading = false);
  }

  String _flagName(String k, bool e) => switch (k) {
        'is_purchase_item' => e ? 'Purchase' : 'ซื้อได้',
        'is_sales_item' => e ? 'Sales' : 'ขายได้',
        'is_manufactured' => e ? 'Manufactured' : 'ผลิตได้',
        'is_lot_tracked' => e ? 'Lot tracked' : 'ติดตามล็อต',
        _ => e ? 'Serial tracked' : 'ติดตามซีเรียล',
      };

  int get _idleDays => int.tryParse(_idleCtrl.text.trim()) ?? 180;

  Future<void> _generate() async {
    setState(() => _generating = true);
    try {
      final j = await imReportGet('im_report/items', {
        ..._f.params(uom: false),
        if (_status.isNotEmpty) 'status': _status,
        for (final x in _flags.entries)
          if (x.value != null) x.key: '${x.value}',
        if (_idleOnly) 'idle_days': '$_idleDays',
        if (_belowReorder) 'below_reorder': 'true',
      });
      final rows = [for (final x in (j as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
      _full.clear();
      _prices.clear();
      final needFull = _sections.any((s) => s != _Section.priceList);
      if ((needFull || _sections.contains(_Section.priceList)) && rows.isNotEmpty) {
        final ids = [for (final r in rows) r['id'] as int];
        for (var i = 0; i < ids.length; i += 10) {
          final chunk = ids.sublist(i, (i + 10).clamp(0, ids.length));
          await Future.wait([
            for (final id in chunk) _loadDetail(id, needFull, _sections.contains(_Section.priceList)),
          ]);
        }
      }
      if (!mounted) return;
      final e = _isEnglish;
      setState(() {
        _rows = rows;
        _generated = true;
        _runCond = [
          _f.label(e),
          if (_status.isNotEmpty) _status == 'active' ? (e ? 'active' : 'ใช้งาน') : (e ? 'inactive' : 'ไม่ใช้งาน'),
          for (final x in _flags.entries)
            if (x.value != null) '${_flagName(x.key, e)}: ${x.value! ? (e ? 'yes' : 'ใช่') : (e ? 'no' : 'ไม่ใช่')}',
          if (_idleOnly) e ? 'no movement > $_idleDays days' : 'ไม่เคลื่อนไหวเกิน $_idleDays วัน',
          if (_belowReorder) e ? 'below reorder point' : 'ต่ำกว่าจุดสั่งซื้อ',
        ].where((s) => s.isNotEmpty).join('  |  ');
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Future<void> _loadDetail(int id, bool full, bool prices) async {
    if (full) {
      try {
        _full[id] = await ImItemService().fetchRow(id);
      } catch (_) {}
    }
    if (prices) {
      try {
        _prices[id] = await ImPriceListService().fetchByItem(id);
      } catch (_) {}
    }
  }

  Map<String, dynamic> _presetNow() => {
        ..._f.toPreset(),
        'st': _status,
        'flags': {for (final x in _flags.entries) x.key: x.value},
        'idle': _idleOnly,
        'idleDays': _idleCtrl.text,
        'reorder': _belowReorder,
        'sec': [for (final s in _sections) s.name],
      };
  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      _f.applyPreset(p);
      _status = '${p['st'] ?? 'active'}';
      final fl = p['flags'] is Map ? Map<String, dynamic>.from(p['flags'] as Map) : const <String, dynamic>{};
      for (final k in _flags.keys.toList()) {
        _flags[k] = fl[k] as bool?;
      }
      _idleOnly = p['idle'] == true;
      _idleCtrl.text = '${p['idleDays'] ?? '180'}';
      _belowReorder = p['reorder'] == true;
      _sections
        ..clear()
        ..addAll([for (final n in (p['sec'] as List? ?? const [])) ..._Section.values.where((s) => s.name == '$n')]);
    });
    _generate();
  }

  List<Widget> _filters(bool e) => [
        ImItemFilterCard(filter: _f, no: 1, isEnglish: e, onChanged: () => setState(() {})),
        ReportFilterCard(no: 2, title: e ? 'Properties' : 'คุณสมบัติ', color: ImKit.gDoc, children: [
          ReportLabel(e ? 'Status' : 'สถานะ'),
          ReportSeg<String>(options: [('', e ? 'All' : 'ทั้งหมด'), ('active', e ? 'Active' : 'ใช้งาน'), ('inactive', e ? 'Inactive' : 'ไม่ใช้งาน')], value: _status, onChanged: (v) => setState(() => _status = v)),
          for (final k in _flags.keys) ...[
            ReportLabel(_flagName(k, e)),
            ReportSeg<String>(
                options: [('', e ? 'Any' : 'ไม่ระบุ'), ('true', e ? 'Yes' : 'ใช่'), ('false', e ? 'No' : 'ไม่ใช่')],
                value: _flags[k] == null ? '' : '${_flags[k]}',
                onChanged: (v) => setState(() => _flags[k] = v.isEmpty ? null : v == 'true')),
          ],
        ]),
        ImWarehouseFilterCard(filter: _f, no: 3, isEnglish: e, showUom: false, onChanged: () => setState(() {})),
        ReportFilterCard(no: 4, title: e ? 'Stock' : 'ยอดคงเหลือ', color: ImKit.gFin, children: [
          ReportCheck(e ? 'Only items without movement for more than' : 'เฉพาะสินค้าไม่เคลื่อนไหวเกิน', _idleOnly, (v) => setState(() => _idleOnly = v)),
          Row(children: [
            SizedBox(
              width: 90,
              child: TextField(
                controller: _idleCtrl,
                keyboardType: TextInputType.number,
                style: const TextStyle(fontSize: 12.5),
                decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 9)),
              ),
            ),
            const SizedBox(width: 6),
            Text(e ? 'days' : 'วัน', style: const TextStyle(fontSize: 12.5)),
          ]),
          ReportCheck(e ? 'Only items below the reorder point' : 'เฉพาะสินค้าที่ยอดต่ำกว่าจุดสั่งซื้อ', _belowReorder, (v) => setState(() => _belowReorder = v)),
        ]),
        ReportFilterCard(no: 5, title: e ? 'Detail sections' : 'ส่วนรายละเอียด', color: ImKit.gMore, children: [
          Wrap(spacing: 4, runSpacing: 4, children: [
            for (final s in _Section.values)
              ReportChip(_secLabel(s, e), _sections.contains(s), () => setState(() => _sections.contains(s) ? _sections.remove(s) : _sections.add(s))),
          ]),
          Text(e ? 'Details are loaded item by item (slower for many items)' : 'รายละเอียดโหลดทีละสินค้า (ช้าลงเมื่อสินค้ามาก)', style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
        ]),
        ReportFilterCard(no: 6, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'im_item_report', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Item Report' : 'รายงานข้อมูลสินค้า'));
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

  // ── ข้อความรายละเอียด (คงรูปแบบเดิมของรายงานสินค้า) ──
  static String _yn(bool v, bool e) => v ? (e ? 'Yes' : 'ใช่') : (e ? 'No' : 'ไม่ใช่');
  String _vat(String code) {
    final v = _vatRates.where((x) => x.vatCode == code).firstOrNull;
    if (v == null) return code;
    return '${v.vatCode}  ${v.rate == v.rate.roundToDouble() ? v.rate.toStringAsFixed(0) : v.rate}%';
  }

  List<String> _lines(Map<String, dynamic> r, _Section s, bool e) {
    final i = _full[r['id'] as int];
    String acc(String? code, String? name) => (code ?? '').isEmpty ? (e ? '(not set)' : '(ยังไม่ตั้งค่า)') : '$code ${name ?? ''}';
    switch (s) {
      case _Section.generalInfo:
        return [
          [
            if ('${r['old_item_code'] ?? ''}'.isNotEmpty) '${e ? 'Old code' : 'รหัสเก่า'}: ${r['old_item_code']}',
            if ('${r['barcode'] ?? ''}'.isNotEmpty) 'Barcode: ${r['barcode']}',
            if (arNum(r['standard_cost']) > 0) '${e ? 'Standard cost' : 'ต้นทุนมาตรฐาน'}: ${arMoney.format(arNum(r['standard_cost']))}',
            for (final k in _flags.keys) '${_flagName(k, e)}: ${_yn(r[k] == true, e)}',
            if (r['shelf_life_days'] != null) '${e ? 'Shelf life' : 'อายุสินค้า'}: ${r['shelf_life_days']} ${e ? 'days' : 'วัน'}',
            if (arNum(r['min_stock_qty']) > 0) '${e ? 'Min' : 'ขั้นต่ำ'}: ${imQty(r['min_stock_qty'])}',
            if (arNum(r['max_stock_qty']) > 0) '${e ? 'Max' : 'สูงสุด'}: ${imQty(r['max_stock_qty'])}',
            if (arNum(r['reorder_point']) > 0) '${e ? 'Reorder point' : 'จุดสั่งซื้อ'}: ${imQty(r['reorder_point'])}',
            if (i != null) '${e ? 'VAT' : 'ภาษี'}: ${_vat(i.defaultVatType)}',
            if (i != null && (i.description ?? '').isNotEmpty) '${e ? 'Description' : 'คำอธิบาย'}: ${i.description}',
          ].join('  |  ')
        ];
      case _Section.uomInfo:
        if (i == null) return const [];
        final base = '${e ? 'Base unit' : 'หน่วยหลัก'}: ${i.baseUomCode ?? ''} ${e && (i.baseUomNameEn ?? '').isNotEmpty ? i.baseUomNameEn : (i.baseUomNameTh ?? '')}';
        if (i.uomConversions.isEmpty) return ['$base  |  ${e ? '(no alternate units)' : '(ไม่มีหน่วยนับทางเลือก)'}'];
        return [
          base,
          for (final u in i.uomConversions)
            [
              '${u.uomCode ?? ''} ${e && (u.uomNameEn ?? '').isNotEmpty ? u.uomNameEn : (u.uomNameTh ?? '')}',
              '= ${u.conversionFactor} ${e ? 'x base unit' : 'เท่าของหน่วยหลัก'}',
              if ((u.barcode ?? '').isNotEmpty) 'Barcode: ${u.barcode}',
              if (u.isPurchaseDefault) e ? '(purchase default)' : '(หน่วยซื้อตั้งต้น)',
              if (u.isSalesDefault) e ? '(sales default)' : '(หน่วยขายตั้งต้น)',
            ].join('  '),
        ];
      case _Section.warehouseInfo:
        if (i == null) return const [];
        return [
          '${e ? 'Default warehouse' : 'คลังตั้งต้น'}: ${r['default_warehouse_code'] ?? '-'}',
          for (final w in i.itemWarehouses)
            [
              '${w.warehouseCode ?? ''} ${e && (w.warehouseNameEn ?? '').isNotEmpty ? w.warehouseNameEn : (w.warehouseNameTh ?? '')}',
              '${e ? 'Min' : 'ต่ำสุด'} ${w.minStockQty}',
              '${e ? 'Max' : 'สูงสุด'} ${w.maxStockQty}',
              '${e ? 'Reorder' : 'จุดสั่งซื้อ'} ${w.reorderPoint}',
              if ((w.defaultLocationCode ?? '').isNotEmpty) '${e ? 'Bin' : 'ตำแหน่ง'}: ${w.defaultLocationCode}',
            ].join('  '),
        ];
      case _Section.glAccount:
        if (i == null) return const [];
        return [
          [
            '${e ? 'Inventory' : 'สินค้าคงเหลือ'}: ${acc(i.inventoryAccountCode, i.inventoryAccountName)}',
            '${e ? 'COGS' : 'ต้นทุนขาย'}: ${acc(i.cogsAccountCode, i.cogsAccountName)}',
            '${e ? 'Revenue' : 'รายได้'}: ${acc(i.revenueAccountCode, i.revenueAccountName)}',
            '${e ? 'Expense' : 'ค่าใช้จ่าย'}: ${acc(i.expenseAccountCode, i.expenseAccountName)}',
          ].join('  |  ')
        ];
      case _Section.priceList:
        final p = _prices[r['id'] as int] ?? const [];
        if (p.isEmpty) return [e ? '(no price data)' : '(ไม่มีข้อมูลราคา)'];
        final df = DateFormat('dd/MM/yyyy');
        return [
          for (final x in p)
            [
              '${x.priceListCode} ${x.priceListName}${imPriceInclVatSuffix(x.priceIncludesVat, e)}',
              imPriceListTypeLabel(x.listType, e),
              '${x.effectiveFrom != null ? df.format(x.effectiveFrom!) : '-'} - ${x.effectiveTo != null ? df.format(x.effectiveTo!) : '-'}',
              '${e ? 'Price' : 'ราคา'} ${arMoney.format(x.unitPriceFc)} / ${x.uomCode ?? ''}',
              x.isActiveNow ? (e ? 'active' : 'ใช้งาน') : (e ? 'inactive' : 'ไม่ใช้งาน'),
              if (x.isDefault) e ? 'default' : 'ราคาเริ่มต้น',
            ].join('  '),
        ];
    }
  }

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final r in _rows) {
      groups.putIfAbsent(r['category_code'] == null ? (e ? '(no category)' : '(ไม่ระบุกลุ่ม)') : '${r['category_code']}  ${imName(r, 'category_name_th', 'category_name_en', e)}', () => []).add(r);
    }
    final ordered = [..._sections.where((s) => s != _Section.priceList), if (_sections.contains(_Section.priceList)) _Section.priceList];
    final rows = <ArRow>[];
    double value = 0;
    var inactive = 0, idle = 0, below = 0;
    double idleValue = 0;
    for (final g in groups.entries) {
      rows.add(ArRow(ArRowKind.group, ['${g.key}  (${g.value.length})', '', '', '', '', null, null, '', '']));
      for (final r in g.value) {
        final q = arNum(r['qty_on_hand']);
        value += arNum(r['stock_value']);
        if (r['is_active'] != true) inactive++;
        final idleD = (r['idle_days'] as num?)?.toInt();
        final isIdle = q.abs() > 0.0000005 && (idleD == null || idleD > _idleDays);
        if (isIdle) {
          idle++;
          idleValue += arNum(r['stock_value']);
        }
        final isBelow = arNum(r['reorder_point']) > 0 && q < arNum(r['reorder_point']);
        if (isBelow) below++;
        final name = imName(r, 'item_name_th', 'item_name_en', e);
        rows.add(ArRow(ArRowKind.detail, [
          '${r['item_code']}',
          name,
          imItemTypeName('${r['item_type']}', e),
          imCostingName('${r['costing_method']}', e),
          '${r['uom_code'] ?? ''}',
          q,
          arNum(r['stock_value']),
          r['last_movement_date'] == null ? '' : arDate(r['last_movement_date']),
          [if (r['is_active'] != true) e ? 'Inactive' : 'ไม่ใช้งาน', if (isIdle) e ? 'No movement' : 'ไม่เคลื่อนไหว', if (isBelow) e ? 'Below reorder' : 'ต่ำกว่าจุดสั่งซื้อ'].join(', '),
        ], indent: 1, customerCode: '${r['id']}', customerName: '${r['item_code']}  $name', color: isBelow ? ImKit.red : (isIdle ? ImKit.amber : null)));
        for (final s in ordered) {
          final ls = _lines(r, s, e);
          for (var k = 0; k < ls.length; k++) {
            rows.add(ArRow(ArRowKind.detail, [k == 0 ? _secLabel(s, e) : '', ls[k], '', '', '', null, null, '', ''], indent: 2, color: ImKit.ink2));
          }
        }
      }
    }
    rows.add(ArRow(ArRowKind.total, [e ? 'Total' : 'รวม', '${_rows.length} ${e ? 'items' : 'สินค้า'}', '', '', '', null, value, '', '']));
    final stock = _rows.where((r) => r['item_type'] == 'STOCK').length;
    final kpis = [
      ImKpi(e ? 'Items' : 'สินค้า', '${_rows.length}', e ? 'stock $stock · other ${_rows.length - stock}' : 'สต็อก $stock · อื่นๆ ${_rows.length - stock}'),
      ImKpi(e ? 'Inactive' : 'ไม่ใช้งาน', '$inactive', ''),
      ImKpi('${e ? 'No movement >' : 'ไม่เคลื่อนไหว >'} $_idleDays ${e ? 'days' : 'วัน'}', '$idle', '${e ? 'value' : 'มูลค่า'} ${arMoney.format(idleValue)}', warn: idle > 0, onTap: () => setState(() {
            _idleOnly = true;
            _generate();
          })),
      ImKpi(e ? 'Below reorder point' : 'ต่ำกว่าจุดสั่งซื้อ', '$below', '', warn: below > 0, onTap: () => setState(() {
            _belowReorder = true;
            _generate();
          })),
    ];
    return ArReportResult(
      key: const ValueKey('imitem'),
      kpis: kpis,
      cols: [
        ArCol(e ? 'Code' : 'รหัส', 3.6),
        ArCol(e ? 'Item name / details' : 'ชื่อสินค้า / รายละเอียด', 14),
        ArCol(e ? 'Type' : 'ประเภท', 2.6),
        ArCol(e ? 'Costing' : 'ต้นทุน', 2.6),
        ArCol(e ? 'Unit' : 'หน่วย', 2),
        ArCol(e ? 'On hand' : 'คงเหลือ', 3, fmt: ArFmt.qty),
        ArCol(e ? 'Value' : 'มูลค่า', 3.6, fmt: ArFmt.money),
        ArCol(e ? 'Last movement' : 'เคลื่อนไหวล่าสุด', 3.2),
        ArCol(e ? 'Note' : 'หมายเหตุ', 4),
      ],
      rows: rows,
      title: title,
      fileTh: 'รายงานข้อมูลสินค้า',
      fileEn: 'ImItems',
      condition: _runCond,
      summary: e ? '${_rows.length} items · value ${arMoney.format(value)}' : '${_rows.length} สินค้า · มูลค่า ${arMoney.format(value)}',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      emptyText: e ? 'No items match the conditions' : 'ไม่พบสินค้าตามเงื่อนไข',
      onCustomer: (id, name) {
        final i = int.tryParse(id);
        final now = DateTime.now();
        if (i != null) {
          showImStockCard(context, itemId: i, code: name.split('  ').first, name: name.split('  ').skip(1).join(' '), from: DateTime(now.year, 1, 1), to: now, warehouses: _f.warehouses, isEnglish: e);
        }
      },
    );
  }
}

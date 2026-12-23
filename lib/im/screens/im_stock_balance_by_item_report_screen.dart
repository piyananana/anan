// lib/im/screens/im_stock_balance_by_item_report_screen.dart — สินค้าคงเหลือตามตำแหน่งที่เก็บ บนชุดรายงานกลาง (user 2026-12-02, project_im_redesign_parts ส่วนที่ 1)
//   ซ้าย: ณ วันที่ / สินค้า / คลังและสาขา + หน่วย / การแสดงผล (ช่วงตำแหน่ง ยอดคงเหลือ จัดกลุ่มตาม) / เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป (มูลค่า ตำแหน่ง ยอดติดลบ ล็อต/ซีเรียล) + ตารางจัดกลุ่ม (กลุ่มสินค้า / คลัง / ตำแหน่ง) / PDF / Excel
//   backend: GET /im_stock_balance_by_item_report — ยอด ณ วันที่จากรายการเคลื่อนไหว รวมยอดยกมาที่นำเข้า (แก้ 2026-12-02)
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../sa/models/sa_company.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../widgets/im_master_kit.dart';
import '../widgets/im_report_kit.dart';

import '../models/im_uom.dart';
class ImStockBalanceByItemReportScreen extends StatefulWidget {
  const ImStockBalanceByItemReportScreen({super.key});
  @override
  State<ImStockBalanceByItemReportScreen> createState() => _State();
}

class _State extends State<ImStockBalanceByItemReportScreen> {
  final _f = ImFilter();
  final _locFrom = TextEditingController();
  final _locTo = TextEditingController();
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  DateTime _asOf = DateTime.now();
  final Set<String> _balance = {'pos', 'neg'};
  String _group = 'category'; // category / warehouse / location

  List<Map<String, dynamic>> _rows = [];
  int _drafts = 0;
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
    _locFrom.dispose();
    _locTo.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      _userName = (await AuthService().getAuthHeader())['UserName'] ?? '';
      _company = await CompanyService().fetchCompany();
      await ImFilter.loadLookups();
    } catch (ex) {
      _error = ex.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _generate() async {
    final e = _isEnglish;
    if (_balance.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'Choose at least one balance type' : 'กรุณาเลือกยอดคงเหลืออย่างน้อย 1 แบบ'), backgroundColor: Colors.red));
      return;
    }
    setState(() => _generating = true);
    try {
      final j = await imReportGet('im_stock_balance_by_item_report', {
        'as_of_date': arYmd.format(_asOf),
        ..._f.params(),
        'balance': _balance.join(','),
        if (_locFrom.text.trim().isNotEmpty) 'location_code_from': _locFrom.text.trim(),
        if (_locTo.text.trim().isNotEmpty) 'location_code_to': _locTo.text.trim(),
      });
      final d = await imPendingDrafts({'as_of_date': arYmd.format(_asOf), ..._f.params(uom: false, items: false)});
      if (!mounted) return;
      setState(() {
        _rows = [for (final x in (j as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        _drafts = d;
        _generated = true;
        _runCond = [
          '${e ? 'As of' : 'ณ'} ${arDmy.format(_asOf)}',
          _f.label(e),
          if (_locFrom.text.trim().isNotEmpty || _locTo.text.trim().isNotEmpty) '${e ? 'Location' : 'ตำแหน่ง'} ${_locFrom.text.trim()} - ${_locTo.text.trim()}',
        ].where((s) => s.isNotEmpty).join('  |  ');
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Map<String, dynamic> _presetNow() => {..._f.toPreset(), 'bal': _balance.toList(), 'grp': _group, 'lf': _locFrom.text, 'lt': _locTo.text};
  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      _f.applyPreset(p);
      _balance
        ..clear()
        ..addAll(((p['bal'] as List?) ?? const ['pos', 'neg']).map((x) => '$x'));
      _group = '${p['grp'] ?? 'category'}';
      _locFrom.text = '${p['lf'] ?? ''}';
      _locTo.text = '${p['lt'] ?? ''}';
    });
    _generate();
  }

  Widget _txt(TextEditingController c, String hint) => TextField(
        controller: c,
        style: const TextStyle(fontSize: 12.5),
        decoration: InputDecoration(isDense: true, hintText: hint, border: const OutlineInputBorder(), contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9)),
      );

  List<Widget> _filters(bool e) => [
        ReportFilterCard(no: 1, title: e ? 'As of' : 'ณ วันที่', color: ImKit.gDoc, children: [
          ReportLabel(e ? 'Balance as of' : 'ยอดคงเหลือ ณ วันที่'),
          ArDateField('', _asOf, (d) => setState(() => _asOf = d ?? _asOf)),
        ]),
        ImItemFilterCard(filter: _f, no: 2, isEnglish: e, onChanged: () => setState(() {})),
        ImWarehouseFilterCard(filter: _f, no: 3, isEnglish: e, onChanged: () => setState(() {})),
        ReportFilterCard(no: 4, title: e ? 'Display' : 'การแสดงผล', color: ImKit.gMore, children: [
          ReportLabel(e ? 'Location from – to' : 'ตำแหน่ง ตั้งแต่ – ถึง'),
          Row(children: [Expanded(child: _txt(_locFrom, e ? 'From' : 'ตั้งแต่')), const SizedBox(width: 6), Expanded(child: _txt(_locTo, e ? 'To' : 'ถึง'))]),
          ReportLabel(e ? 'Balance' : 'ยอดคงเหลือ'),
          Wrap(spacing: 4, runSpacing: 4, children: [
            for (final (k, l) in [('pos', e ? 'Above 0' : 'มากกว่า 0'), ('neg', e ? 'Negative' : 'ติดลบ'), ('zero', e ? 'Zero' : 'เป็น 0')])
              ReportChip(l, _balance.contains(k), () => setState(() => _balance.contains(k) ? _balance.remove(k) : _balance.add(k))),
          ]),
          ReportLabel(e ? 'Group by' : 'จัดกลุ่มตาม'),
          ReportSeg<String>(
              options: [('category', e ? 'Category' : 'กลุ่มสินค้า'), ('warehouse', e ? 'Warehouse' : 'คลัง'), ('location', e ? 'Location' : 'ตำแหน่ง')],
              value: _group,
              onChanged: (v) => setState(() {
                    _group = v;
                    _version++;
                  })),
        ]),
        ReportFilterCard(no: 5, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'im_stock_balance', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Stock Balance by Location' : 'สินค้าคงเหลือตามตำแหน่งที่เก็บ'));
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

  String _groupKey(Map<String, dynamic> r, bool e) => switch (_group) {
        'warehouse' => '${r['warehouse_code']}  ${imName(r, 'warehouse_name_th', 'warehouse_name_en', e)}',
        'location' => '${r['warehouse_code']} / ${r['location_code'] ?? (e ? '(no location)' : '(ไม่ระบุตำแหน่ง)')}${r['location_name'] != null ? '  ${r['location_name']}' : ''}',
        _ => r['category_code'] == null ? (e ? '(no category)' : '(ไม่ระบุกลุ่ม)') : '${r['category_code']}  ${imName(r, 'category_name_th', 'category_name_en', e)}',
      };

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final r in _rows) {
      groups.putIfAbsent(_groupKey(r, e), () => []).add(r);
    }
    final keys = groups.keys.toList()..sort();
    final rows = <ArRow>[];
    double total = 0;
    var neg = 0;
    final items = <dynamic>{}, locs = <String>{};
    var lots = 0;
    for (final k in keys) {
      final g = groups[k]!;
      final gv = g.fold(0.0, (s, r) => s + arNum(r['value']));
      rows.add(ArRow(ArRowKind.group, ['$k  (${g.length})', '', '', null, '', null, gv]));
      for (final r in g) {
        total += arNum(r['value']);
        items.add(r['item_id']);
        locs.add('${r['warehouse_id']}|${r['location_id']}');
        if (r['lot_no'] != null || r['serial_no'] != null) lots++;
        final q = arNum(r['qty']);
        if (q < 0) neg++;
        final name = imName(r, 'item_name_th', 'item_name_en', e);
        rows.add(ArRow(ArRowKind.detail, [
          '${r['item_code']}  $name',
          '${r['warehouse_code']}${r['location_code'] != null ? ' / ${r['location_code']}' : ''}',
          [if (r['lot_no'] != null) '${r['lot_no']}', if (r['serial_no'] != null) 'S/N ${r['serial_no']}'].join(' '),
          q,
          uomNameOf(r, e),
          q.abs() > 0.0000005 ? arNum(r['value']) / q : null,
          arNum(r['value']),
        ], indent: 1, customerCode: '${r['item_id']}', customerName: '${r['item_code']}  $name', color: q < 0 ? ImKit.red : null));
      }
    }
    rows.add(ArRow(ArRowKind.total, [e ? 'Grand total (${_rows.length} lines)' : 'รวมทั้งสิ้น (${_rows.length} รายการ)', '', '', null, '', null, total]));
    final kpis = [
      ImKpi(e ? 'Stock value' : 'มูลค่าคงเหลือ', arMoney.format(total), e ? '${items.length} items' : '${items.length} สินค้า'),
      ImKpi(e ? 'Locations used' : 'ตำแหน่งที่ใช้', '${locs.length}', e ? '${{for (final r in _rows) r['warehouse_id']}.length} warehouses' : '${{for (final r in _rows) r['warehouse_id']}.length} คลัง'),
      ImKpi(e ? 'Negative balances' : 'ยอดติดลบ', '$neg', e ? 'should be checked' : 'ควรตรวจ', warn: neg > 0, onTap: () => setState(() {
            _balance
              ..clear()
              ..add('neg');
            _generate();
          })),
      ImKpi(e ? 'Lot / serial lines' : 'ล็อต/ซีเรียล', '$lots', ''),
      ImKpi(e ? 'Draft IM documents' : 'เอกสารร่างค้าง', '$_drafts', e ? 'not in these figures' : 'ไม่อยู่ในยอด', warn: _drafts > 0),
    ];
    return ArReportResult(
      key: const ValueKey('imbal'),
      kpis: kpis,
      cols: [
        ArCol(e ? 'Item' : 'สินค้า', 11),
        ArCol(e ? 'Warehouse / location' : 'คลัง / ตำแหน่ง', 5),
        ArCol(e ? 'Lot / serial' : 'ล็อต / ซีเรียล', 4),
        ArCol(e ? 'Quantity' : 'จำนวน', 3, fmt: ArFmt.qty),
        ArCol(e ? 'Unit' : 'หน่วย', 2),
        ArCol(e ? 'Unit cost' : 'ต้นทุน/หน่วย', 3.4, fmt: ArFmt.money),
        ArCol(e ? 'Value' : 'มูลค่า', 4, fmt: ArFmt.money),
      ],
      rows: rows,
      title: title,
      fileTh: 'สินค้าคงเหลือตามตำแหน่ง',
      fileEn: 'ImStockBalance',
      condition: _runCond,
      summary: e ? '${items.length} items · value ${arMoney.format(total)}' : '${items.length} สินค้า · มูลค่า ${arMoney.format(total)}',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      emptyText: e ? 'No stock as of this date' : 'ไม่มียอดคงเหลือ ณ วันที่นี้',
      onCustomer: (id, name) {
        final i = int.tryParse(id);
        if (i != null) {
          showImStockCard(context,
              itemId: i, code: name.split('  ').first, name: name.split('  ').skip(1).join(' '), from: DateTime(_asOf.year, _asOf.month, 1), to: _asOf, warehouses: _f.warehouses, isEnglish: e);
        }
      },
    );
  }
}

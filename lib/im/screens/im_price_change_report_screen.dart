// lib/im/screens/im_price_change_report_screen.dart — ตรวจเช็คการเปลี่ยนแปลงราคา บนชุดรายงานกลาง (user 2026-12-02, project_im_redesign_parts ส่วนที่ 1)
//   ซ้าย: ช่วงวันที่มีผล / สินค้า / ราคา (ตารางราคา ชนิดการเปลี่ยน สถานะเอกสาร สถานะผล) / เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป (รายการ ขึ้นราคา ลดราคา โปรโมชั่นที่ยังมีผล/ใกล้หมด) + ตารางจัดกลุ่มตามตารางราคา / PDF / Excel
//   backend: GET /im_price_change_report (+ ตัวกรองสินค้ามาตรฐาน, change_types — 2026-12-02)
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../sa/models/sa_company.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../../utils/date_utils.dart';
import '../models/im_price_list.dart';
import '../services/im_price_list_service.dart';
import '../widgets/im_master_kit.dart';
import '../widgets/im_report_kit.dart';

import '../models/im_uom.dart';
class ImPriceChangeReportScreen extends StatefulWidget {
  const ImPriceChangeReportScreen({super.key});
  @override
  State<ImPriceChangeReportScreen> createState() => _State();
}

class _State extends State<ImPriceChangeReportScreen> {
  final _f = ImFilter();
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  late DateTime _from = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _to = DateTime(DateTime.now().year, DateTime.now().month + 1, 0);
  List<ImPriceListHeader> _lists = [];
  final Set<int> _listIds = {};
  final Set<String> _types = {};
  final Set<String> _statuses = {'Approved', 'Pending'};
  String _active = 'ALL';

  List<Map<String, dynamic>> _rows = [];
  String _runCond = '';
  int _version = 0;

  @override
  void initState() {
    super.initState();
    _f.types.clear();
    _load();
  }

  @override
  void dispose() {
    _f.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      _userName = (await AuthService().getAuthHeader())['UserName'] ?? '';
      _company = await CompanyService().fetchCompany();
      await ImFilter.loadLookups();
      _lists = (await ImPriceListService().fetchRows())..sort((a, b) => a.priceListCode.compareTo(b.priceListCode));
    } catch (ex) {
      _error = ex.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _loading = false);
  }

  String _typeName(String t, bool e) => t == 'PROMOTION' ? (e ? 'Promotion' : 'โปรโมชั่น') : (e ? 'Permanent' : 'ถาวร');
  String _stName(String s, bool e) => switch (s) {
        'Approved' => e ? 'Approved' : 'อนุมัติแล้ว',
        'Pending' => e ? 'Pending approval' : 'รออนุมัติ',
        'Draft' => e ? 'Draft' : 'ร่าง',
        _ => s,
      };

  Future<void> _generate() async {
    setState(() => _generating = true);
    try {
      final j = await imReportGet('im_price_change_report', {
        'date_from': arYmd.format(_from),
        'date_to': arYmd.format(_to),
        ..._f.params(warehouse: false, branch: false, uom: false),
        if (_listIds.isNotEmpty) 'price_list_ids': _listIds.join(','),
        if (_types.isNotEmpty) 'change_types': _types.join(','),
        if (_statuses.isNotEmpty) 'change_statuses': _statuses.join(','),
        'active_status': _active,
      });
      if (!mounted) return;
      final e = _isEnglish;
      setState(() {
        _rows = [for (final x in (j as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        _generated = true;
        _runCond = [
          '${arDmy.format(_from)} - ${arDmy.format(_to)}',
          if (_listIds.isNotEmpty) _lists.where((l) => _listIds.contains(l.id)).map((l) => l.priceListCode).join(', '),
          if (_types.isNotEmpty) _types.map((t) => _typeName(t, e)).join(', '),
          if (_statuses.isNotEmpty) _statuses.map((s) => _stName(s, e)).join(', '),
          _f.label(e, warehouse: false),
        ].where((s) => s.isNotEmpty).join('  |  ');
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Map<String, dynamic> _presetNow() => {..._f.toPreset(), 'pl': _listIds.toList(), 'ty': _types.toList(), 'st': _statuses.toList(), 'act': _active};
  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      _f.applyPreset(p);
      _listIds
        ..clear()
        ..addAll(((p['pl'] as List?) ?? const []).map((x) => (x as num).toInt()));
      _types
        ..clear()
        ..addAll(((p['ty'] as List?) ?? const []).map((x) => '$x'));
      _statuses
        ..clear()
        ..addAll(((p['st'] as List?) ?? const ['Approved', 'Pending']).map((x) => '$x'));
      _active = '${p['act'] ?? 'ALL'}';
    });
    _generate();
  }

  Widget _chips<T>(bool e, Set<T> sel, List<(T, String)> items) => Wrap(spacing: 4, runSpacing: 4, children: [
        ReportChip(e ? 'All' : 'ทั้งหมด', sel.isEmpty, () => setState(sel.clear)),
        for (final x in items) ReportChip(x.$2, sel.contains(x.$1), () => setState(() => sel.contains(x.$1) ? sel.remove(x.$1) : sel.add(x.$1))),
      ]);

  List<Widget> _filters(bool e) => [
        ArDateRangeCard(no: 1, isEnglish: e, label: e ? 'Effective date' : 'ช่วงวันที่มีผล', from: _from, to: _to, onChanged: (a, b) => setState(() {
              _from = a;
              _to = b;
            })),
        ImItemFilterCard(filter: _f, no: 2, isEnglish: e, onChanged: () => setState(() {})),
        ReportFilterCard(no: 3, title: e ? 'Prices' : 'ราคา', color: ImKit.gFin, children: [
          if (_lists.isNotEmpty) ...[
            ReportLabel(e ? 'Price lists' : 'ตารางราคา'),
            _chips<int>(e, _listIds, [for (final l in _lists.where((l) => l.id != null)) (l.id!, l.priceListCode)]),
          ],
          ReportLabel(e ? 'Change type' : 'ชนิดการเปลี่ยน'),
          _chips<String>(e, _types, [('REVISE', _typeName('REVISE', e)), ('PROMOTION', _typeName('PROMOTION', e))]),
          ReportLabel(e ? 'Document status' : 'สถานะเอกสาร'),
          _chips<String>(e, _statuses, [for (final s in const ['Approved', 'Pending', 'Draft']) (s, _stName(s, e))]),
          ReportLabel(e ? 'Price in effect today' : 'ราคามีผล ณ วันนี้'),
          ReportSeg<String>(options: [('ALL', e ? 'All' : 'ทั้งหมด'), ('ACTIVE', e ? 'In effect' : 'มีผล'), ('INACTIVE', e ? 'Expired' : 'หมดอายุ')], value: _active, onChanged: (v) => setState(() => _active = v)),
        ]),
        ReportFilterCard(no: 4, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'im_price_change', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Price Change Report' : 'รายงานตรวจเช็คการเปลี่ยนแปลงราคา'));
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

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final today = DateTime.now();
    final t0 = DateTime(today.year, today.month, today.day);
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final r in _rows) {
      groups.putIfAbsent('${r['price_list_code'] ?? ''}  ${r['price_list_name'] ?? ''}${r['price_group_code'] != null ? '  (${r['price_group_code']})' : ''}', () => []).add(r);
    }
    final rows = <ArRow>[];
    var up = 0, down = 0, promoLive = 0, promoSoon = 0;
    for (final g in groups.entries) {
      rows.add(ArRow(ArRowKind.group, ['${g.key}  (${g.value.length})', '', '', null, null, null, '', '']));
      for (final r in g.value) {
        final o = arNum(r['old_unit_price_fc']), n = arNum(r['new_unit_price_fc']);
        if (n > o) up++;
        if (n < o) down++;
        final to = parseLocalDateNullable(r['effective_to']);
        final from = parseLocalDateNullable(r['effective_from']);
        final promo = r['change_type'] == 'PROMOTION';
        final live = promo && r['change_status'] == 'Approved' && (from == null || !from.isAfter(t0)) && (to == null || !to.isBefore(t0));
        if (live) {
          promoLive++;
          if (to != null && to.difference(t0).inDays <= 7) promoSoon++;
        }
        final name = imName(r, 'item_name_th', 'item_name_en', e);
        rows.add(ArRow(ArRowKind.detail, [
          '${r['item_code']}  $name',
          '${uomNameOf(r, e)}${arNum(r['min_qty']) > 1 ? ' (>= ${imQty(r['min_qty'])})' : ''}',
          _typeName('${r['change_type']}', e),
          o,
          n,
          o.abs() > 0.005 ? (n - o) / o * 100 : null,
          '${r['change_no'] ?? ''} · ${arDate(r['effective_from'])}${to != null ? ' - ${arDate(r['effective_to'])}' : ''}',
          [
            _stName('${r['change_status']}', e),
            if (r['result_status'] == 'INACTIVE') e ? 'expired' : 'หมดอายุ',
            if (live && to != null && to.difference(t0).inDays <= 7) e ? 'ends soon' : 'ใกล้หมดอายุ',
          ].join(', '),
        ], indent: 1, customerCode: '${r['item_id']}', customerName: '${r['item_code']}  $name', color: n < o ? ImKit.red : null));
      }
    }
    rows.add(ArRow(ArRowKind.total, [e ? 'Total (${_rows.length} changes)' : 'รวม (${_rows.length} รายการ)', '', '', null, null, null, '', '']));
    final kpis = [
      ImKpi(e ? 'Price changes' : 'รายการเปลี่ยนราคา', '${_rows.length}', e ? '${{for (final r in _rows) r['change_no']}.length} documents' : '${{for (final r in _rows) r['change_no']}.length} เอกสาร'),
      ImKpi(e ? 'Increases' : 'ขึ้นราคา', '$up', ''),
      ImKpi(e ? 'Decreases' : 'ลดราคา', '$down', ''),
      ImKpi(e ? 'Promotions in effect' : 'โปรโมชั่นที่ยังมีผล', '$promoLive', e ? '$promoSoon end within 7 days' : 'หมดอายุภายใน 7 วัน $promoSoon', warn: promoSoon > 0),
    ];
    return ArReportResult(
      key: const ValueKey('imprice'),
      kpis: kpis,
      cols: [
        ArCol(e ? 'Price list / item' : 'ตารางราคา / สินค้า', 12),
        ArCol(e ? 'Unit' : 'หน่วย', 3),
        ArCol(e ? 'Type' : 'ชนิด', 2.6),
        ArCol(e ? 'Old price' : 'ราคาเดิม', 3.2, fmt: ArFmt.money),
        ArCol(e ? 'New price' : 'ราคาใหม่', 3.2, fmt: ArFmt.money),
        const ArCol('+/- %', 2.4, fmt: ArFmt.pct),
        ArCol(e ? 'Doc no. · effective' : 'เลขที่ · มีผล', 6),
        ArCol(e ? 'Status' : 'สถานะ', 4),
      ],
      rows: rows,
      title: title,
      fileTh: 'ตรวจเช็คการเปลี่ยนแปลงราคา',
      fileEn: 'ImPriceChanges',
      condition: _runCond,
      summary: e ? '${_rows.length} changes · up $up · down $down' : '${_rows.length} รายการ · ขึ้น $up · ลด $down',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      emptyText: e ? 'No price changes in this period' : 'ไม่มีการเปลี่ยนราคาในช่วงนี้',
      onCustomer: (id, name) {
        final i = int.tryParse(id);
        if (i != null) {
          showImStockCard(context, itemId: i, code: name.split('  ').first, name: name.split('  ').skip(1).join(' '), from: _from, to: _to, isEnglish: e);
        }
      },
    );
  }
}

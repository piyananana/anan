// lib/im/screens/im_stock_aging_report_screen.dart — อายุสินค้าคงคลัง บนชุดรายงานกลาง (user 2026-12-02, project_im_redesign_parts ส่วนที่ 1)
//   ซ้าย: ณ วันที่ / สินค้า / คลังและสาขา + หน่วย / ช่วงอายุ (กำหนดวันได้, แสดงเป็นคอลัมน์) / เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป (มูลค่า เกินช่วงสุดท้าย อายุเฉลี่ยถ่วงมูลค่า ไม่มีวันที่รับเข้า) + ตารางจัดกลุ่มตามกลุ่มสินค้า / PDF / Excel
//   backend: GET /im_stock_aging_report — FIFO/ระบุตัว: อายุจริงของชั้นต้นทุน ณ วันที่ (ใช้ประวัติการตัดชั้นที่การยกเลิกเก็บไว้)
//            ถัวเฉลี่ย/มาตรฐาน: วันที่ไม่เคลื่อนไหว ณ วันที่ (จ่ายออกล่าสุด หรือรับเข้าครั้งแรกรวมวันนำเข้ายอดยกมา)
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

class ImStockAgingReportScreen extends StatefulWidget {
  const ImStockAgingReportScreen({super.key});
  @override
  State<ImStockAgingReportScreen> createState() => _State();
}

class _State extends State<ImStockAgingReportScreen> {
  final _f = ImFilter();
  final _bucketCtrl = TextEditingController(text: '30, 60, 90, 180, 365');
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  DateTime _asOf = DateTime.now();
  bool _bucketCols = true;
  List<int> _buckets = [30, 60, 90, 180, 365];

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
    _f.dispose();
    _bucketCtrl.dispose();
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

  List<int> _parseBuckets() {
    final l = _bucketCtrl.text.split(RegExp(r'[,\s]+')).map((s) => int.tryParse(s.trim())).whereType<int>().where((n) => n > 0).toSet().toList()..sort();
    return l.isEmpty ? [30, 60, 90, 180, 365] : l.take(8).toList();
  }

  Future<void> _generate() async {
    setState(() => _generating = true);
    try {
      final j = await imReportGet('im_stock_aging_report', {'as_of_date': arYmd.format(_asOf), ..._f.params()});
      if (!mounted) return;
      final e = _isEnglish;
      setState(() {
        _rows = [for (final x in (j as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        _buckets = _parseBuckets();
        _bucketCtrl.text = _buckets.join(', ');
        _generated = true;
        _runCond = ['${e ? 'As of' : 'ณ'} ${arDmy.format(_asOf)}', _f.label(e)].where((s) => s.isNotEmpty).join('  |  ');
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Map<String, dynamic> _presetNow() => {..._f.toPreset(), 'bk': _bucketCtrl.text, 'cols': _bucketCols};
  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      _f.applyPreset(p);
      _bucketCtrl.text = '${p['bk'] ?? '30, 60, 90, 180, 365'}';
      _bucketCols = p['cols'] != false;
    });
    _generate();
  }

  List<Widget> _filters(bool e) => [
        ReportFilterCard(no: 1, title: e ? 'As of' : 'ณ วันที่', color: ImKit.gDoc, children: [
          ReportLabel(e ? 'Age as of' : 'อายุ ณ วันที่'),
          ArDateField('', _asOf, (d) => setState(() => _asOf = d ?? _asOf)),
        ]),
        ImItemFilterCard(filter: _f, no: 2, isEnglish: e, onChanged: () => setState(() {})),
        ImWarehouseFilterCard(filter: _f, no: 3, isEnglish: e, onChanged: () => setState(() {})),
        ReportFilterCard(no: 4, title: e ? 'Age bands' : 'ช่วงอายุ', color: ImKit.gMore, children: [
          ReportLabel(e ? 'Band limits in days' : 'ช่วงวัน (คั่นด้วยจุลภาค)'),
          TextField(
            controller: _bucketCtrl,
            style: const TextStyle(fontSize: 12.5),
            decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 9)),
          ),
          ReportCheck(e ? 'Show as columns by age band' : 'แสดงเป็นคอลัมน์ตามช่วงอายุ', _bucketCols, (v) => setState(() {
                _bucketCols = v;
                _version++;
              })),
          Text(
              e
                  ? 'FIFO/specific: real age of each cost layer. Average/standard: days without movement (no cost layers).'
                  : 'FIFO/ระบุตัว: อายุจริงของชั้นต้นทุน · ถัวเฉลี่ย/มาตรฐาน: จำนวนวันที่ไม่เคลื่อนไหว (ไม่มีชั้นต้นทุน)',
              style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
        ]),
        ReportFilterCard(no: 5, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'im_stock_aging', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Stock Aging' : 'อายุสินค้าคงคลัง'));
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

  int _bucketOf(int? age) {
    if (age == null) return -1;
    for (var i = 0; i < _buckets.length; i++) {
      if (age <= _buckets[i]) return i;
    }
    return _buckets.length;
  }

  List<String> _bucketLabels(bool e) => [
        for (var i = 0; i < _buckets.length; i++) '${i == 0 ? 0 : _buckets[i - 1] + 1}-${_buckets[i]}',
        '>${_buckets.last}',
      ];

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final nb = _buckets.length + 1;
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final r in _rows) {
      groups.putIfAbsent(r['category_code'] == null ? (e ? '(no category)' : '(ไม่ระบุกลุ่ม)') : '${r['category_code']}  ${imName(r, 'category_name_th', 'category_name_en', e)}', () => []).add(r);
    }
    final rows = <ArRow>[];
    final totB = List<double>.filled(nb, 0);
    double total = 0, ageW = 0, noDate = 0;
    var noDateN = 0;
    for (final g in groups.entries) {
      final gB = List<double>.filled(nb, 0);
      double gv = 0;
      final detail = <ArRow>[];
      for (final r in g.value) {
        final v = arNum(r['value']);
        final age = (r['age_days'] as num?)?.toInt();
        final b = _bucketOf(age);
        total += v;
        gv += v;
        if (b >= 0) {
          totB[b] += v;
          gB[b] += v;
          ageW += v * age!;
        } else {
          noDate += v;
          noDateN++;
        }
        final name = imName(r, 'item_name_th', 'item_name_en', e);
        detail.add(ArRow(ArRowKind.detail, [
          '${r['item_code']}  $name',
          '${r['warehouse_code']}${r['location_code'] != null ? ' / ${r['location_code']}' : ''}${r['lot_no'] != null ? '  ${e ? 'lot' : 'ล็อต'} ${r['lot_no']}' : ''}${r['serial_no'] != null ? '  S/N ${r['serial_no']}' : ''}',
          arNum(r['qty']),
          age == null ? (e ? 'no date' : 'ไม่มีวันที่') : '$age ${r['basis'] == 'LAYER' ? (e ? 'd' : 'วัน') : (e ? 'd idle' : 'วันไม่เคลื่อนไหว')}',
          if (_bucketCols) for (var i = 0; i < nb; i++) i == b ? v : null else v,
        ], indent: 1, customerCode: '${r['item_id']}', customerName: '${r['item_code']}  $name', color: b == nb - 1 ? ImKit.red : null));
      }
      rows.add(ArRow(ArRowKind.group, ['${g.key}  (${g.value.length})', '', null, '', if (_bucketCols) ...gB else gv]));
      rows.addAll(detail);
    }
    rows.add(ArRow(ArRowKind.total, [e ? 'Grand total' : 'รวมทั้งสิ้น', '', null, '', if (_bucketCols) ...totB else total]));
    final over = totB.last;
    final labels = _bucketLabels(e);
    final kpis = [
      ImKpi(e ? 'Stock value' : 'มูลค่าคงเหลือ', arMoney.format(total), e ? '${_rows.length} lines' : '${_rows.length} รายการ'),
      ImKpi('${e ? 'Older than' : 'อายุเกิน'} ${_buckets.last} ${e ? 'days' : 'วัน'}', arMoney.format(over), total > 0 ? '${(over / total * 100).toStringAsFixed(1)}%' : '', warn: over > 0),
      ImKpi(e ? 'Average age' : 'อายุเฉลี่ย', total - noDate > 0 ? '${(ageW / (total - noDate)).round()} ${e ? 'days' : 'วัน'}' : '-', e ? 'weighted by value' : 'ถ่วงตามมูลค่า'),
      ImKpi(e ? 'No receive date' : 'ไม่มีวันที่รับเข้า', '$noDateN', arMoney.format(noDate), warn: noDateN > 0),
    ];
    return ArReportResult(
      key: const ValueKey('imaging'),
      kpis: kpis,
      cols: [
        ArCol(e ? 'Item' : 'สินค้า', 10),
        ArCol(e ? 'Warehouse / location / lot' : 'คลัง / ตำแหน่ง / ล็อต', 6),
        ArCol(e ? 'Qty' : 'จำนวน', 2.6, fmt: ArFmt.qty),
        ArCol(e ? 'Age' : 'อายุ', 3.4),
        if (_bucketCols) for (final l in labels) ArCol(l, 3.2, fmt: ArFmt.money) else ArCol(e ? 'Value' : 'มูลค่า', 4, fmt: ArFmt.money),
      ],
      rows: rows,
      title: title,
      fileTh: 'อายุสินค้าคงคลัง',
      fileEn: 'ImStockAging',
      condition: _runCond,
      summary: e ? 'value ${arMoney.format(total)} · older than ${_buckets.last} days ${arMoney.format(over)}' : 'มูลค่า ${arMoney.format(total)} · อายุเกิน ${_buckets.last} วัน ${arMoney.format(over)}',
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
              itemId: i, code: name.split('  ').first, name: name.split('  ').skip(1).join(' '), from: DateTime(_asOf.year, 1, 1), to: _asOf, warehouses: _f.warehouses, isEnglish: e);
        }
      },
    );
  }
}

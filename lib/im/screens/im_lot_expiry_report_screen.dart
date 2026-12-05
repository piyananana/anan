// lib/im/screens/im_lot_expiry_report_screen.dart — สินค้าใกล้หมดอายุ / หมดอายุ บนชุดรายงานกลาง
// lot/serial ขั้นที่ 4 (user 2026-12-05 — project_lot_serial_help_design ข้อ 6ข)
//   ซ้าย: ณ วันที่ + จำนวนวันที่นับว่าใกล้หมดอายุ + กลุ่มที่แสดง / สินค้า / คลังและสาขา / สถานะล็อต / เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป (มูลค่าหมดอายุ ใกล้หมดอายุ กักกัน/ระงับ ไม่มีวันหมดอายุ) + ตารางจัดกลุ่ม หมดอายุ > ใกล้หมด > ปกติ > ไม่มีวันหมดอายุ
//   backend: GET /im_lot_expiry_report (ยอดคงเหลือปัจจุบันตามล็อต — นับวันเทียบกับ ณ วันที่)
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
import '../widgets/im_master_kit.dart';
import '../widgets/im_report_kit.dart';

class ImLotExpiryReportScreen extends StatefulWidget {
  const ImLotExpiryReportScreen({super.key});
  @override
  State<ImLotExpiryReportScreen> createState() => _State();
}

const _bandOrder = ['EXPIRED', 'NEAR', 'OK', 'NONE'];

class _State extends State<ImLotExpiryReportScreen> {
  final _f = ImFilter();
  final _nearCtrl = TextEditingController(text: '90');
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  DateTime _asOf = DateTime.now();
  final Set<String> _bands = {'EXPIRED', 'NEAR'};
  String? _lotStatus; // null | NORMAL | QUARANTINE | HOLD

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
    _nearCtrl.dispose();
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

  String _bandName(String b, bool e) => switch (b) {
        'EXPIRED' => e ? 'Expired' : 'หมดอายุแล้ว',
        'NEAR' => e ? 'Near expiry' : 'ใกล้หมดอายุ',
        'OK' => e ? 'Not near expiry' : 'ยังไม่ใกล้หมดอายุ',
        _ => e ? 'No expiry date' : 'ไม่มีวันหมดอายุ',
      };

  String _statusName(String? s, bool e) => switch (s) {
        'QUARANTINE' => e ? 'Quarantine' : 'กักกัน',
        'HOLD' => e ? 'On hold' : 'ระงับใช้',
        _ => e ? 'Normal' : 'ปกติ',
      };

  int get _nearDays => (int.tryParse(_nearCtrl.text.trim()) ?? 90).clamp(1, 3650);

  Future<void> _generate() async {
    if (_bands.isEmpty) _bands.addAll(['EXPIRED', 'NEAR']);
    setState(() => _generating = true);
    try {
      final j = await imReportGet('im_lot_expiry_report', {
        'as_of_date': arYmd.format(_asOf),
        'near_days': '$_nearDays',
        'bands': _bands.join(','),
        if (_lotStatus != null) 'lot_status': _lotStatus!,
        ..._f.params(),
      });
      if (!mounted) return;
      final e = _isEnglish;
      setState(() {
        _rows = [for (final x in (j as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        _generated = true;
        _runCond = [
          '${e ? 'As of' : 'ณ'} ${arDmy.format(_asOf)}',
          '${e ? 'near = within' : 'ใกล้หมด = ภายใน'} $_nearDays ${e ? 'days' : 'วัน'}',
          _bandOrder.where(_bands.contains).map((b) => _bandName(b, e)).join(', '),
          if (_lotStatus != null) _statusName(_lotStatus, e),
          _f.label(e),
        ].where((s) => s.isNotEmpty).join('  |  ');
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Map<String, dynamic> _presetNow() => {..._f.toPreset(), 'near': _nearCtrl.text, 'bands': _bands.join(','), 'ls': _lotStatus};
  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      _f.applyPreset(p);
      _nearCtrl.text = '${p['near'] ?? '90'}';
      _bands
        ..clear()
        ..addAll('${p['bands'] ?? 'EXPIRED,NEAR'}'.split(',').where(_bandOrder.contains));
      _lotStatus = p['ls'] as String?;
    });
    _generate();
  }

  List<Widget> _filters(bool e) => [
        ReportFilterCard(no: 1, title: e ? 'Expiry' : 'วันหมดอายุ', color: ImKit.gDoc, children: [
          ReportLabel(e ? 'Count days from' : 'นับวันเทียบกับวันที่'),
          ArDateField('', _asOf, (d) => setState(() => _asOf = d ?? _asOf)),
          ReportLabel(e ? 'Near expiry = within (days)' : 'ใกล้หมดอายุ = เหลือไม่เกิน (วัน)'),
          TextField(
            controller: _nearCtrl,
            keyboardType: TextInputType.number,
            style: const TextStyle(fontSize: 12.5),
            decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 9)),
          ),
          Text(e ? "An item's own minimum days for customers is used when it is larger." : 'ถ้าสินค้ากำหนดอายุขั้นต่ำส่งลูกค้ามากกว่านี้ ใช้ค่าของสินค้า',
              style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
          ReportLabel(e ? 'Show' : 'แสดง'),
          for (final b in _bandOrder)
            ReportCheck(_bandName(b, e), _bands.contains(b), (v) => setState(() => v ? _bands.add(b) : _bands.remove(b))),
        ]),
        ImItemFilterCard(filter: _f, no: 2, isEnglish: e, onChanged: () => setState(() {})),
        ImWarehouseFilterCard(filter: _f, no: 3, isEnglish: e, onChanged: () => setState(() {})),
        ReportFilterCard(no: 4, title: e ? 'Lot status' : 'สถานะล็อต', color: ImKit.gMore, children: [
          for (final s in [null, 'NORMAL', 'QUARANTINE', 'HOLD'])
            ReportCheck(s == null ? (e ? 'All' : 'ทั้งหมด') : _statusName(s, e), _lotStatus == s, (v) => setState(() => _lotStatus = v ? s : null)),
        ]),
        ReportFilterCard(no: 5, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'im_lot_expiry', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Lot Expiry' : 'สินค้าใกล้หมดอายุ'));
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
    final byBand = <String, List<Map<String, dynamic>>>{};
    for (final r in _rows) {
      byBand.putIfAbsent('${r['band']}', () => []).add(r);
    }
    double sumOf(String b) => (byBand[b] ?? const []).fold<double>(0, (a, r) => a + arNum(r['value']));
    final blocked = _rows.where((r) => r['lot_status'] != 'NORMAL').fold<double>(0, (a, r) => a + arNum(r['value']));
    final rows = <ArRow>[];
    double total = 0;
    for (final b in _bandOrder) {
      final list = byBand[b];
      if (list == null || list.isEmpty) continue;
      final gv = sumOf(b);
      total += gv;
      rows.add(ArRow(ArRowKind.group, ['${_bandName(b, e)}  (${list.length})', '', '', '', '', null, gv]));
      for (final r in list) {
        final left = (r['days_left'] as num?)?.toInt();
        final name = imName(r, 'item_name_th', 'item_name_en', e);
        rows.add(ArRow(ArRowKind.detail, [
          '${r['item_code']}  $name',
          '${r['warehouse_code']}${r['location_code'] != null ? ' / ${r['location_code']}' : ''}',
          '${r['lot_no']}${r['lot_status'] != 'NORMAL' ? '  [${_statusName('${r['lot_status']}', e)}]' : ''}',
          r['expiry_date'] == null ? '-' : arDmy.format(parseLocalDate(r['expiry_date'])),
          left == null ? '-' : (left < 0 ? (e ? '${-left} d ago' : 'เลยมา ${-left} วัน') : (e ? '$left d' : '$left วัน')),
          arNum(r['qty']),
          arNum(r['value']),
        ], indent: 1, customerCode: '${r['item_id']}', customerName: '${r['item_code']}  $name',
            color: b == 'EXPIRED' ? ImKit.red : (b == 'NEAR' ? ImKit.amber : null)));
      }
    }
    rows.add(ArRow(ArRowKind.total, [e ? 'Grand total' : 'รวมทั้งสิ้น', '', '', '', '', null, total]));
    final kpis = [
      ImKpi(e ? 'Expired' : 'หมดอายุแล้ว', arMoney.format(sumOf('EXPIRED')), e ? '${byBand['EXPIRED']?.length ?? 0} lines' : '${byBand['EXPIRED']?.length ?? 0} รายการ',
          warn: sumOf('EXPIRED') > 0),
      ImKpi(e ? 'Near expiry' : 'ใกล้หมดอายุ', arMoney.format(sumOf('NEAR')), e ? 'within $_nearDays days' : 'ภายใน $_nearDays วัน', warn: sumOf('NEAR') > 0),
      ImKpi(e ? 'Quarantine / on hold' : 'กักกัน / ระงับใช้', arMoney.format(blocked), e ? 'in the lines shown' : 'ในรายการที่แสดง', warn: blocked > 0),
      ImKpi(e ? 'No expiry date' : 'ไม่มีวันหมดอายุ', '${byBand['NONE']?.length ?? 0}', arMoney.format(sumOf('NONE'))),
    ];
    return ArReportResult(
      key: const ValueKey('imlotexpiry'),
      kpis: kpis,
      cols: [
        ArCol(e ? 'Item' : 'สินค้า', 9),
        ArCol(e ? 'Warehouse / location' : 'คลัง / ตำแหน่ง', 4.5),
        ArCol(e ? 'Lot' : 'ล็อต', 4),
        ArCol(e ? 'Expiry' : 'วันหมดอายุ', 3),
        ArCol(e ? 'Days left' : 'เหลือ', 2.8),
        ArCol(e ? 'Qty' : 'จำนวน', 2.6, fmt: ArFmt.qty),
        ArCol(e ? 'Value' : 'มูลค่า', 3.4, fmt: ArFmt.money),
      ],
      rows: rows,
      title: title,
      fileTh: 'สินค้าใกล้หมดอายุ',
      fileEn: 'ImLotExpiry',
      condition: _runCond,
      summary: e
          ? 'expired ${arMoney.format(sumOf('EXPIRED'))} · near expiry ${arMoney.format(sumOf('NEAR'))}'
          : 'หมดอายุ ${arMoney.format(sumOf('EXPIRED'))} · ใกล้หมดอายุ ${arMoney.format(sumOf('NEAR'))}',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      emptyText: e ? 'No lot matches these conditions' : 'ไม่มีล็อตตามเงื่อนไข',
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

// lib/mo/screens/mo_status_report_screen.dart — รายงานสถานะใบสั่งผลิต บนชุดรายงานกลาง (user 2026-12-04, project_mo_redesign_parts ส่วนที่ 1 ข้อ 4)
//   ซ้าย: ณ วันที่ + วันที่ใบสั่งผลิต · หลายสถานะ (+ เฉพาะเลยกำหนด) · สินค้าผลิต · คลัง · จัดกลุ่ม · เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป (เปิดอยู่ เลยกำหนด ผลิตเสร็จรอปิด มูลค่า WIP) + ตาราง/PDF/Excel — ความคืบหน้า 3 ด้าน เบิก/ชั่วโมงงาน/รับเข้าคลัง
//   backend: GET /mo_header/report/status (controllers/mo/moReportController.js)
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../im/widgets/im_report_kit.dart';
import '../../po/widgets/po_report_kit.dart' show PoWarehouseCard;
import '../../sa/models/sa_company.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../models/mo_header.dart';
import '../widgets/mo_report_kit.dart';
import '../../im/models/im_uom.dart';

class MoStatusReportScreen extends StatefulWidget {
  const MoStatusReportScreen({super.key});
  @override
  State<MoStatusReportScreen> createState() => _State();
}

const _statuses = ['Draft', 'Submitted', 'Released', 'InProgress', 'Completed', 'Closed', 'Cancelled'];

class _State extends State<MoStatusReportScreen> {
  final _im = ImFilter()..types.clear();
  final Set<int> _wh = {};
  final Set<String> _st = {'Released', 'InProgress', 'Completed'};
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  DateTime _asOf = DateTime.now();
  DateTime? _from, _to;
  bool _overdueOnly = false;
  String _groupBy = 'status'; // status / warehouse / item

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
    _im.dispose();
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
    setState(() => _generating = true);
    try {
      final j = await moGet('mo_header/report/status', {
        'as_of': arYmd.format(_asOf),
        if (_from != null) 'date_from': arYmd.format(_from!),
        if (_to != null) 'date_to': arYmd.format(_to!),
        if (_st.isNotEmpty) 'statuses': _st.join(','),
        if (_wh.isNotEmpty) 'warehouse_ids': _wh.join(','),
        ..._im.params(branch: false, uom: false, warehouse: false),
        if (_overdueOnly) 'overdue_only': '1',
      });
      if (!mounted) return;
      final e = _isEnglish;
      setState(() {
        _rows = [for (final x in (j as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        _generated = true;
        _runCond = [
          '${e ? 'As of' : 'ณ'} ${arDmy.format(_asOf)}',
          if (_from != null || _to != null) '${e ? 'MO date' : 'วันที่ใบสั่งผลิต'} ${_from == null ? '...' : arDmy.format(_from!)} - ${_to == null ? '...' : arDmy.format(_to!)}',
          MoStatusCard.label(_st, e),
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

  Map<String, dynamic> _presetNow() => {'im': _im.toPreset(), 'wh': _wh.toList(), 'st': _st.toList(), 'od': _overdueOnly, 'g': _groupBy};
  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      if (p['im'] is Map) _im.applyPreset(Map<String, dynamic>.from(p['im'] as Map));
      _wh
        ..clear()
        ..addAll(((p['wh'] as List?) ?? const []).map((x) => (x as num).toInt()));
      _st
        ..clear()
        ..addAll(((p['st'] as List?) ?? const []).map((x) => '$x'));
      _overdueOnly = p['od'] == true;
      _groupBy = '${p['g'] ?? 'status'}';
    });
    _generate();
  }

  List<Widget> _filters(bool e) => [
        ReportFilterCard(no: 1, title: e ? 'Dates' : 'วันที่', color: ImKit.gDoc, children: [
          ReportLabel(e ? 'As of (for overdue days)' : 'ณ วันที่ (คิดวันเลยกำหนด)'),
          ArDateField('', _asOf, (d) => setState(() => _asOf = d ?? _asOf)),
          ReportLabel(e ? 'MO date' : 'วันที่ใบสั่งผลิต'),
          Row(children: [
            Expanded(child: ArDateField(e ? 'From' : 'ตั้งแต่', _from, (d) => setState(() => _from = d), clearable: true)),
            const SizedBox(width: 6),
            Expanded(child: ArDateField(e ? 'To' : 'ถึง', _to, (d) => setState(() => _to = d), clearable: true)),
          ]),
        ]),
        MoStatusCard(no: 2, isEnglish: e, selected: _st, statuses: _statuses, onChanged: () => setState(() {}), extra: [
          ReportCheck(e ? 'Overdue only' : 'เฉพาะเลยกำหนดเสร็จ', _overdueOnly, (v) => setState(() => _overdueOnly = v)),
        ]),
        ImItemFilterCard(filter: _im, no: 3, isEnglish: e, onChanged: () => setState(() {}), showType: false, showCosting: false),
        PoWarehouseCard(no: 4, isEnglish: e, selected: _wh, onChanged: () => setState(() {})),
        ReportFilterCard(no: 5, title: e ? 'Layout' : 'รูปแบบ', color: ImKit.gMore, children: [
          ReportLabel(e ? 'Group by' : 'จัดกลุ่มตาม'),
          ReportSeg<String>(options: [('status', e ? 'Status' : 'สถานะ'), ('warehouse', e ? 'Warehouse' : 'คลัง'), ('item', e ? 'Item' : 'สินค้า')], value: _groupBy, onChanged: (v) => setState(() {
                _groupBy = v;
                _version++;
              })),
          const SizedBox(height: 8),
          ReportPresetBar(reportKey: 'mo_status', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'MO Status Report' : 'รายงานสถานะใบสั่งผลิต'));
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

  String _item(Map<String, dynamic> r, bool e) => '${r['item_code'] ?? ''}  ${imName(r, 'item_name_th', 'item_name_en', e)}';
  String _pct(dynamic v) => v == null ? '-' : '${arNum(v).round()}%';

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final r in _rows) {
      final k = switch (_groupBy) {
        'warehouse' => '${r['warehouse_code'] ?? ''}  ${imName(r, 'warehouse_name_th', 'warehouse_name_en', e)}',
        'item' => _item(r, e),
        _ => moHeaderStatusLabel('${r['status']}', e),
      };
      groups.putIfAbsent(k, () => []).add(r);
    }
    final rows = <ArRow>[];
    double wipTotal = 0, completedWip = 0;
    var open = 0, inProg = 0, overdue = 0, oldest = 0, completed = 0;
    for (final g in groups.entries) {
      double gw = 0;
      final detail = <ArRow>[];
      for (final r in g.value) {
        final s = '${r['status']}';
        final wip = ['Released', 'InProgress', 'Completed'].contains(s) ? arNum(r['wip_balance_lc']) : 0.0;
        final od = (r['overdue_days'] as num?)?.toInt() ?? int.tryParse('${r['overdue_days'] ?? ''}') ?? 0;
        wipTotal += wip;
        gw += wip;
        if (['Released', 'InProgress', 'Completed'].contains(s)) open++;
        if (s == 'InProgress') inProg++;
        if (s == 'Completed') {
          completed++;
          completedWip += wip;
        }
        if (od > 0) {
          overdue++;
          if (od > oldest) oldest = od;
        }
        detail.add(ArRow(ArRowKind.detail, [
          '${r['doc_no']}',
          _groupBy == 'item' ? moHeaderStatusLabel(s, e) : _item(r, e),
          arDate(r['due_date']),
          '${imQty(r['order_qty'])} ${uomNameOf(r, e)}',
          _pct(r['issue_pct']),
          _pct(r['hours_pct']),
          '${imQty(r['primary_received'])} · ${_pct(r['receive_pct'])}',
          wip,
          od > 0 ? '${e ? 'over' : 'เกิน'} $od ${e ? 'd' : 'วัน'}' : '',
        ], indent: 1, customerCode: '${r['id']}', customerName: '${r['doc_no']}', color: od > 0 ? ImKit.red : null));
      }
      rows.add(ArRow(ArRowKind.group, ['${g.key}  (${g.value.length})', '', '', '', '', '', '', gw, '']));
      rows.addAll(detail);
    }
    rows.add(ArRow(ArRowKind.total, [e ? 'Grand total' : 'รวมทั้งสิ้น', '', '', '', '', '', '', wipTotal, '']));
    final kpis = [
      ImKpi(e ? 'Open MOs' : 'ใบสั่งผลิตเปิดอยู่', '$open', e ? '$inProg in progress' : 'กำลังผลิต $inProg'),
      ImKpi(e ? 'Past due date' : 'เลยกำหนดเสร็จ', '$overdue', overdue > 0 ? (e ? 'oldest $oldest days' : 'เก่าสุด $oldest วัน') : '', warn: overdue > 0),
      ImKpi(e ? 'Completed, to close' : 'ผลิตเสร็จรอปิด', '$completed', '${e ? 'WIP left' : 'WIP ค้าง'} ${arMoney.format(completedWip)}'),
      ImKpi(e ? 'WIP value' : 'มูลค่า WIP', arMoney.format(wipTotal), e ? 'current' : 'ยอดปัจจุบัน'),
    ];
    return ArReportResult(
      key: const ValueKey('mostatus'),
      kpis: kpis,
      cols: [
        ArCol(e ? 'MO' : 'ใบสั่งผลิต', 4),
        ArCol(_groupBy == 'item' ? (e ? 'Status' : 'สถานะ') : (e ? 'Output item' : 'สินค้าผลิต'), 9),
        ArCol(e ? 'Due' : 'กำหนดเสร็จ', 3),
        ArCol(e ? 'Ordered' : 'สั่งผลิต', 3),
        ArCol(e ? 'Issued' : 'เบิกวัตถุดิบ', 2.6),
        ArCol(e ? 'Hours' : 'ชั่วโมงงาน', 2.6),
        ArCol(e ? 'Received' : 'รับเข้าคลัง', 3.6),
        const ArCol('WIP', 3.4, fmt: ArFmt.money),
        ArCol(e ? 'Note' : 'หมายเหตุ', 3),
      ],
      rows: rows,
      title: title,
      fileTh: 'สถานะใบสั่งผลิต',
      fileEn: 'MoStatus',
      condition: _runCond,
      summary: e ? '$open open · $overdue overdue · WIP ${arMoney.format(wipTotal)}' : 'เปิดอยู่ $open ใบ · เลยกำหนด $overdue ใบ · WIP ${arMoney.format(wipTotal)}',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      emptyText: e ? 'No manufacturing orders' : 'ไม่มีใบสั่งผลิต',
      onCustomer: (code, name) {
        final id = int.tryParse(code);
        if (id != null) showMoDocView(context, id: id, docNo: name, isEnglish: e);
      },
    );
  }
}

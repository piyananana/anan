// lib/mo/screens/mo_work_center_efficiency_report_screen.dart — ประสิทธิภาพศูนย์งาน บนชุดรายงานกลาง
// (user 2026-12-04, project_mo_redesign_parts ส่วนที่ 1 ข้อ 1, 3, 9)
//   ซ้าย: วันที่บันทึกเวลา · ศูนย์งาน (หลายศูนย์) · คลัง · แสดงศูนย์งานที่ไม่มีงาน · เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป (ชั่วโมงแรงงาน/เครื่องจักร แผนเทียบจริง ต้นทุนที่ลงบัญชี) + ตาราง/PDF/Excel
//     ขั้นตอนที่มีบันทึกเวลาในช่วง: ชั่วโมงตามแผนเทียบจริงสะสม + ชั่วโมง/ต้นทุนที่บันทึกในช่วง (ต้นทุนที่ลงบัญชีจริง)
//     กดแถวเพื่อดูรายการบันทึกเวลา (GET /mo_work_center/report/efficiency/logs)
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../im/widgets/im_report_kit.dart';
import '../../po/widgets/po_report_kit.dart' show PoWarehouseCard, PoDocLink;
import '../../sa/models/sa_company.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../models/mo_work_center.dart';
import '../services/mo_work_center_service.dart';
import '../widgets/mo_report_kit.dart';

class MoWorkCenterEfficiencyReportScreen extends StatefulWidget {
  const MoWorkCenterEfficiencyReportScreen({super.key});
  @override
  State<MoWorkCenterEfficiencyReportScreen> createState() => _State();
}

class _State extends State<MoWorkCenterEfficiencyReportScreen> {
  final Set<int> _wh = {};
  final Set<int> _wc = {};
  List<MoWorkCenter> _centers = [];
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  DateTime _from = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _to = DateTime.now();
  bool _idle = false;

  List<Map<String, dynamic>> _rows = [];
  String _runCond = '';
  int _version = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      _userName = (await AuthService().getAuthHeader())['UserName'] ?? '';
      _company = await CompanyService().fetchCompany();
      await ImFilter.loadLookups();
      _centers = (await MoWorkCenterService().fetchRows())..sort((a, b) => a.workCenterCode.compareTo(b.workCenterCode));
    } catch (ex) {
      _error = ex.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _generate() async {
    setState(() => _generating = true);
    try {
      final j = await moGet('mo_work_center/report/efficiency', _params());
      if (!mounted) return;
      final e = _isEnglish;
      setState(() {
        _rows = [for (final x in (j as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        _generated = true;
        _runCond = [
          '${e ? 'Time logged' : 'วันที่บันทึกเวลา'} ${arDmy.format(_from)} - ${arDmy.format(_to)}',
          if (_wc.isNotEmpty) '${e ? 'Work center' : 'ศูนย์งาน'}: ${_centers.where((c) => _wc.contains(c.id)).map((c) => c.workCenterCode).join(', ')}',
          PoWarehouseCard.label2(_wh, e),
        ].where((s) => s.isNotEmpty).join('  |  ');
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Map<String, String> _params() => {
        'date_from': arYmd.format(_from),
        'date_to': arYmd.format(_to),
        if (_wc.isNotEmpty) 'work_center_ids': _wc.join(','),
        if (_wh.isNotEmpty) 'warehouse_ids': _wh.join(','),
        if (_idle) 'include_idle': '1',
      };

  Map<String, dynamic> _presetNow() => {'wh': _wh.toList(), 'wc': _wc.toList(), 'idle': _idle};
  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      _wh
        ..clear()
        ..addAll(((p['wh'] as List?) ?? const []).map((x) => (x as num).toInt()));
      _wc
        ..clear()
        ..addAll(((p['wc'] as List?) ?? const []).map((x) => (x as num).toInt()));
      _idle = p['idle'] == true;
    });
    _generate();
  }

  String _wcName(MoWorkCenter c, bool e) => e && (c.workCenterNameEn ?? '').isNotEmpty ? c.workCenterNameEn! : c.workCenterNameTh;

  List<Widget> _filters(bool e) => [
        ArDateRangeCard(
            no: 1,
            isEnglish: e,
            label: e ? 'Date of time logs (work done in the period)' : 'วันที่บันทึกเวลา (งานที่ทำในช่วงนี้)',
            from: _from,
            to: _to,
            onChanged: (a, b) => setState(() {
                  _from = a;
                  _to = b;
                })),
        ReportFilterCard(no: 2, title: e ? 'Work centers' : 'ศูนย์งาน', color: ImKit.gParty, children: [
          Wrap(spacing: 4, runSpacing: 4, children: [
            ReportChip(e ? 'All' : 'ทั้งหมด', _wc.isEmpty, () => setState(_wc.clear)),
            for (final c in _centers)
              Tooltip(
                message: _wcName(c, e),
                child: ReportChip(c.workCenterCode, _wc.contains(c.id), () => setState(() => _wc.contains(c.id) ? _wc.remove(c.id) : _wc.add(c.id))),
              ),
          ]),
          ReportCheck(e ? 'Show work centers without logs' : 'แสดงศูนย์งานที่ไม่มีบันทึกเวลา', _idle, (v) => setState(() => _idle = v)),
        ]),
        PoWarehouseCard(no: 3, isEnglish: e, selected: _wh, onChanged: () => setState(() {}), label: e ? 'Warehouse of the MO' : 'คลังของใบสั่งผลิต'),
        ReportFilterCard(no: 4, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'mo_wc_efficiency', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Work Center Efficiency Report' : 'รายงานประสิทธิภาพศูนย์งาน'));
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

  String _effText(double? lab, double? mac, bool e) {
    final worst = [lab, mac].whereType<double>().fold<double?>(null, (m, v) => m == null || (v - 100).abs() > (m - 100).abs() ? v : m);
    if (worst == null) return '';
    if (worst > 105) return '${e ? 'over plan' : 'เกินแผน'} ${(worst - 100).round()}%';
    if (worst < 95) return '${e ? 'under plan' : 'ต่ำกว่าแผน'} ${(100 - worst).round()}%';
    return e ? 'on plan' : 'ตามแผน';
  }

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final rows = <ArRow>[];
    double pl = 0, al = 0, pm = 0, am = 0, cost = 0, hl = 0, hm = 0;
    for (final r in _rows) {
      pl += arNum(r['planned_labor_hours']);
      al += arNum(r['actual_labor_hours']);
      pm += arNum(r['planned_machine_hours']);
      am += arNum(r['actual_machine_hours']);
      hl += arNum(r['period_labor_hours']);
      hm += arNum(r['period_machine_hours']);
      cost += arNum(r['period_cost']);
      final lab = r['labor_utilization_pct'] == null ? null : arNum(r['labor_utilization_pct']);
      final mac = r['machine_utilization_pct'] == null ? null : arNum(r['machine_utilization_pct']);
      final eff = _effText(lab, mac, e);
      rows.add(ArRow(ArRowKind.detail, [
        '${r['work_center_code']}  ${imName(r, 'work_center_name_th', 'work_center_name_en', e)}',
        arNum(r['mo_count']),
        '${imQty(r['planned_labor_hours']).isEmpty ? '0' : imQty(r['planned_labor_hours'])} / ${imQty(r['actual_labor_hours']).isEmpty ? '0' : imQty(r['actual_labor_hours'])}',
        '${imQty(r['planned_machine_hours']).isEmpty ? '0' : imQty(r['planned_machine_hours'])} / ${imQty(r['actual_machine_hours']).isEmpty ? '0' : imQty(r['actual_machine_hours'])}',
        eff,
        '${imQty(r['period_labor_hours']).isEmpty ? '0' : imQty(r['period_labor_hours'])} / ${imQty(r['period_machine_hours']).isEmpty ? '0' : imQty(r['period_machine_hours'])}',
        arNum(r['period_cost']),
      ], customerCode: '${r['id']}', customerName: '${r['work_center_code']}', color: eff.startsWith(e ? 'over' : 'เกิน') ? ImKit.red : null));
    }
    rows.add(ArRow(ArRowKind.total, [e ? 'Total' : 'รวม', null, '${imQty(pl)} / ${imQty(al)}', '${imQty(pm)} / ${imQty(am)}', '', '${imQty(hl)} / ${imQty(hm)}', cost]));
    final kpis = [
      ImKpi(e ? 'Labor hours (to date)' : 'ชั่วโมงแรงงาน (สะสม)', imQty(al).isEmpty ? '0' : imQty(al), '${e ? 'plan' : 'แผน'} ${imQty(pl)}${pl > 0 ? ' · ${(al / pl * 100).round()}%' : ''}', warn: pl > 0 && al / pl > 1.05),
      ImKpi(e ? 'Machine hours (to date)' : 'ชั่วโมงเครื่องจักร (สะสม)', imQty(am).isEmpty ? '0' : imQty(am), '${e ? 'plan' : 'แผน'} ${imQty(pm)}${pm > 0 ? ' · ${(am / pm * 100).round()}%' : ''}', warn: pm > 0 && am / pm > 1.05),
      ImKpi(e ? 'Hours logged in period' : 'ชั่วโมงที่บันทึกในช่วง', imQty(hl + hm).isEmpty ? '0' : imQty(hl + hm), e ? 'labor + machine' : 'แรงงาน + เครื่องจักร'),
      ImKpi(e ? 'Posted cost in period' : 'ต้นทุนที่ลงบัญชีในช่วง', arMoney.format(cost), e ? 'from time logs (not reversed)' : 'จากบันทึกเวลา (ไม่นับที่กลับรายการ)'),
    ];
    return ArReportResult(
      key: const ValueKey('mowceff'),
      kpis: kpis,
      cols: [
        ArCol(e ? 'Work center' : 'ศูนย์งาน', 9),
        ArCol(e ? 'MOs' : 'ใบสั่งผลิต', 2, fmt: ArFmt.int),
        ArCol(e ? 'Labor plan / actual' : 'แรงงาน แผน/จริง', 4),
        ArCol(e ? 'Machine plan / actual' : 'เครื่องจักร แผน/จริง', 4),
        ArCol(e ? 'Efficiency' : 'ประสิทธิภาพ', 4),
        ArCol(e ? 'Logged in period (L/M)' : 'บันทึกในช่วง (แรงงาน/เครื่อง)', 4),
        ArCol(e ? 'Posted cost' : 'ต้นทุนลงบัญชี', 3.4, fmt: ArFmt.money),
      ],
      rows: rows,
      title: title,
      fileTh: 'ประสิทธิภาพศูนย์งาน',
      fileEn: 'MoWorkCenterEfficiency',
      condition: _runCond,
      summary: e ? 'labor ${imQty(al)} / plan ${imQty(pl)} · posted ${arMoney.format(cost)}' : 'แรงงาน ${imQty(al)} / แผน ${imQty(pl)} · ลงบัญชี ${arMoney.format(cost)}',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      emptyText: e ? 'No time logged in this period' : 'ไม่มีการบันทึกเวลาในช่วงนี้',
      onCustomer: (code, name) {
        final id = int.tryParse(code);
        if (id != null) _showLogs(id, name, e);
      },
    );
  }

  Future<void> _showLogs(int wcId, String code, bool e) async {
    List<Map<String, dynamic>> logs = [];
    String? err;
    try {
      final j = await moGet('mo_work_center/report/efficiency/logs', {..._params(), 'work_center_id': '$wcId'});
      logs = [for (final x in (j as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
    } catch (ex) {
      err = ex.toString().replaceFirst('Exception: ', '');
    }
    if (!mounted) return;
    final th = ScreenTheme.of(context);
    Widget row(List<Widget> c, {bool head = false}) => Container(
          color: head ? const Color(0xFFF6F8FA) : null,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(children: [
            SizedBox(width: 90, child: c[0]),
            SizedBox(width: 120, child: c[1]),
            Expanded(child: c[2]),
            for (final x in c.sublist(3)) SizedBox(width: 90, child: Align(alignment: Alignment.centerRight, child: x)),
          ]),
        );
    Text t(String s, {bool b = false}) => Text(s, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: b ? FontWeight.w600 : null));
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        titlePadding: EdgeInsets.zero,
        title: Container(
          color: th.strip,
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
          child: Row(children: [
            Expanded(child: Text('$code · ${e ? 'time logs' : 'บันทึกเวลา'} ${arDmy.format(_from)} - ${arDmy.format(_to)}', style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold))),
            IconButton(icon: const Icon(Icons.close, color: Colors.white), onPressed: () => Navigator.pop(ctx)),
          ]),
        ),
        content: SizedBox(
          width: 820,
          height: 440,
          child: err != null
              ? Center(child: Text(err, style: const TextStyle(color: ImKit.red)))
              : Column(children: [
                  row([t(e ? 'Date' : 'วันที่', b: true), t(e ? 'MO' : 'ใบสั่งผลิต', b: true), t(e ? 'Operation / by' : 'ขั้นตอน / ผู้บันทึก', b: true), t(e ? 'Labor h' : 'แรงงาน ชม.', b: true), t(e ? 'Machine h' : 'เครื่อง ชม.', b: true), t(e ? 'Cost' : 'ต้นทุน', b: true)], head: true),
                  Expanded(
                    child: logs.isEmpty
                        ? Center(child: Text(e ? 'No time logs' : 'ไม่มีบันทึกเวลา', style: const TextStyle(color: ImKit.ink3)))
                        : ListView(children: [
                            for (final l in logs)
                              row([
                                t(arDate(l['log_date'])),
                                PoDocLink('${l['mo_doc_no']}', () => showMoDocView(context, id: (l['mo_id'] as num).toInt(), docNo: '${l['mo_doc_no']}', isEnglish: e)),
                                t('${l['line_no'] ?? ''}. ${l['operation_name'] ?? ''} · ${l['created_by_name'] ?? ''}'),
                                t(imQty(l['labor_hours'])),
                                t(imQty(l['machine_hours'])),
                                t(arMoney.format(arNum(l['labor_cost']) + arNum(l['overhead_cost']))),
                              ]),
                          ]),
                  ),
                ]),
        ),
      ),
    );
  }
}

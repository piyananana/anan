// lib/cm/screens/cm_pre_close_check_screen.dart — ตรวจสอบก่อนปิดงวด CM บนชุดรายงานกลาง (user 2026-12-02, project_cm_redesign_parts ส่วนที่ 4)
//   ซ้าย: 1 ปีบัญชีและงวด (ค่าเริ่มต้น = งวด CM แรกที่ยังเปิด) / 2 บัญชี (ทั้งหมด / ธนาคาร / เงินสดย่อย)
//   ขวา: ตัวเลขสรุป + แท็บ รายการตรวจ (ปุ่มเปิดเมนู) / ยอด CM เทียบ GL รายบัญชี (กดดูความเคลื่อนไหว)
//   backend: GET /cm_pre_close_check/periods, GET /cm_pre_close_check?period_id&cm_type
//   แก้: เทียบ GL ภายในปีบัญชี (เดิมรวมทุกปี + ยอดยกมา GL นับซ้ำหลังปิดปี) และรวมเงินสดย่อย
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../ar/widgets/ar_report_kit.dart' show ArFilter;
import '../../im/widgets/im_master_kit.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../../utils/date_utils.dart';
import '../widgets/cm_close_check_kit.dart';
import '../widgets/cm_report_kit.dart';

class CmPreCloseCheckScreen extends StatefulWidget {
  const CmPreCloseCheckScreen({super.key});
  @override
  State<CmPreCloseCheckScreen> createState() => _State();
}

class _State extends State<CmPreCloseCheckScreen> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  bool _isEnglish = false;
  bool _loading = true, _generating = false;

  List<Map<String, dynamic>> _years = [];
  int? _fyId, _periodId;
  String _cmType = '';

  Map<String, dynamic>? _data;
  String _runCond = '';
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    _init();
  }

  void _err(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m.replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
  }

  Future<void> _init() async {
    try {
      await ArFilter.loadLookups();
      _years = cmMaps(await cmCloseApi('GET', 'cm_pre_close_check/periods'));
      // ค่าเริ่มต้น: ปีบัญชีที่ใช้งาน + งวด CM แรกที่ยังเปิด (ไม่นับงวดยอดยกมา)
      final fy = _years.where((y) => y['is_active'] == true).firstOrNull ?? _years.firstOrNull;
      if (fy != null) _pickYear(fy['id'] as int);
    } catch (ex) {
      _err('$ex');
    }
    if (mounted) setState(() => _loading = false);
  }

  Map<String, dynamic>? get _fy => _years.where((y) => y['id'] == _fyId).firstOrNull;
  List<Map<String, dynamic>> get _periods => cmMaps(_fy?['periods']).where((p) => (p['period_number'] ?? 1) != 0).toList();
  Map<String, dynamic>? get _period => _periods.where((p) => p['id'] == _periodId).firstOrNull;

  void _pickYear(int id) {
    _fyId = id;
    final ps = _periods;
    _periodId = (ps.where((p) => p['cm_status'] == 'OPEN').firstOrNull ?? ps.lastOrNull)?['id'] as int?;
  }

  String _cmStatus(String s, bool e) => s == 'OPEN' ? (e ? 'open' : 'เปิด') : (e ? 'closed' : 'ปิดแล้ว');

  Future<void> _generate() async {
    final e = _isEnglish;
    if (_periodId == null) return _err(e ? 'Please select a period' : 'กรุณาเลือกงวด');
    setState(() => _generating = true);
    try {
      final d = await cmCloseApi('GET', 'cm_pre_close_check?period_id=$_periodId${_cmType.isEmpty ? '' : '&cm_type=$_cmType'}');
      if (!mounted) return;
      final p = _period;
      setState(() {
        _data = Map<String, dynamic>.from(d as Map);
        _runCond = [
          '${e ? 'FY' : 'ปีบัญชี'} ${_fy?['fy_code'] ?? ''}',
          '${e ? 'as of' : 'ณ'} ${arDate(p?['period_end_date'])}',
          switch (_cmType) { 'BANK' => e ? 'bank' : 'ธนาคาร', 'PETTY_CASH' => e ? 'petty cash' : 'เงินสดย่อย', _ => e ? 'all accounts' : 'ทุกบัญชี' },
        ].join('  |  ');
      });
    } catch (ex) {
      _err('$ex');
    }
    if (mounted) setState(() => _generating = false);
  }

  List<Widget> _filters(bool e) {
    final p = _period;
    return [
      ReportFilterCard(no: 1, title: e ? 'Fiscal year and period' : 'ปีบัญชีและงวด', color: ImKit.gDoc, children: [
        ReportLabel(e ? 'Fiscal year' : 'ปีบัญชี'),
        DropdownButtonFormField<int>(
          value: _fyId,
          isExpanded: true,
          isDense: true,
          decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true, filled: true, fillColor: Colors.white),
          items: [
            for (final y in _years)
              DropdownMenuItem(
                  value: y['id'] as int,
                  child: Text('${y['fy_code']} (${arDate(y['year_start_date'])} - ${arDate(y['year_end_date'])})', style: const TextStyle(fontSize: 13), overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) => setState(() => v == null ? null : _pickYear(v)),
        ),
        ReportLabel(e ? 'Check as of the end of period' : 'ตรวจ ณ สิ้นงวด'),
        DropdownButtonFormField<int>(
          value: _periodId,
          isExpanded: true,
          isDense: true,
          decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true, filled: true, fillColor: Colors.white),
          items: [
            for (final p in _periods)
              DropdownMenuItem(
                  value: p['id'] as int,
                  child: Text('${p['period_name']} (${arDate(p['period_end_date'])}) · CM ${_cmStatus('${p['cm_status']}', e)}',
                      style: const TextStyle(fontSize: 13), overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) => setState(() => _periodId = v),
        ),
        if (p != null)
          Text(
              e
                  ? 'Default = first CM period still open · this period: ${_cmStatus('${p['cm_status']}', e)}'
                  : 'ค่าเริ่มต้น = งวด CM แรกที่ยังเปิด · งวดนี้ CM: ${_cmStatus('${p['cm_status']}', e)}',
              style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
      ]),
      ReportFilterCard(no: 2, title: e ? 'Accounts' : 'บัญชี', color: ImKit.gParty, children: [
        ReportSeg<String>(
            options: [('', e ? 'All' : 'ทั้งหมด'), ('BANK', e ? 'Bank' : 'ธนาคาร'), ('PETTY_CASH', e ? 'Petty cash' : 'เงินสดย่อย')],
            value: _cmType,
            onChanged: (v) => setState(() => _cmType = v)),
      ]),
    ];
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'CM Pre-close Check' : 'ตรวจสอบก่อนปิดงวด CM'));
    return Scaffold(
      appBar: AppBar(title: const MenuTitle(), backgroundColor: ScreenTheme.of(context).bar, foregroundColor: Colors.white),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ReportShell(
              title: title,
              condition: _data == null ? '' : _runCond,
              generating: _generating,
              onGenerate: _generate,
              filters: _filters(e),
              body: _years.isEmpty
                  ? Center(child: Text(e ? 'No fiscal year set up' : 'ยังไม่มีปีบัญชี', style: const TextStyle(color: ImKit.ink2)))
                  : _data == null
                      ? Center(child: Text(e ? 'Choose the period and press Generate' : 'เลือกงวดแล้วกด "ประมวลผล"', style: const TextStyle(color: ImKit.ink2)))
                      : _result(e, _data!),
            ),
    );
  }

  Widget _result(bool e, Map<String, dynamic> d) {
    final checks = cmMaps(d['checks']);
    final accounts = cmMaps(d['accounts']);
    final mism = accounts.where((a) => a['difference'] != null && arNum(a['difference']).abs() >= 0.01).length;
    final linked = accounts.where((a) => a['gl_balance'] != null).length;
    final passed = checks.where((c) => (c['count'] ?? 0) == 0).length;
    final asOf = parseLocalDate(d['as_of_date']);
    final fyStart = parseLocalDateNullable(_fy?['year_start_date']) ?? DateTime(asOf.year, 1, 1);
    return ListView(padding: const EdgeInsets.all(14), children: [
      ReportKpiRow([
        ImKpi(e ? 'Must fix before closing' : 'ต้องแก้ก่อนปิด', '${d['error_count'] ?? 0}', e ? 'errors' : 'ข้อผิดพลาด', warn: (d['error_count'] ?? 0) > 0),
        ImKpi(e ? 'Should check' : 'ควรตรวจ', '${d['warning_count'] ?? 0}', e ? 'warnings' : 'คำเตือน'),
        ImKpi(e ? 'CM differs from GL' : 'บัญชีที่ CM ≠ GL', '$mism / $linked', e ? 'tap to see the table' : 'กดเพื่อดูตาราง', warn: mism > 0, onTap: () => setState(() => _tab = 1)),
        ImKpi(e ? 'Passed' : 'ผ่านแล้ว', '$passed', e ? 'of ${checks.length} checks' : 'จาก ${checks.length} ข้อ'),
      ]),
      const SizedBox(height: 12),
      ReportTabs(labels: [e ? 'Checks' : 'รายการตรวจ', '${e ? 'CM vs GL by account' : 'ยอด CM เทียบ GL รายบัญชี'} (${accounts.length})'], index: _tab, onChanged: (i) => setState(() => _tab = i)),
      const SizedBox(height: 10),
      Container(
        decoration: BoxDecoration(color: Colors.white, border: Border.all(color: ImKit.line), borderRadius: BorderRadius.circular(10)),
        clipBehavior: Clip.antiAlias,
        child: _tab == 0
            ? CmCheckList(checks: checks, isEnglish: e)
            : CmAccountReconTable(accounts: accounts, isEnglish: e, asOf: asOf, from: fyStart, baseCurrency: ArFilter.baseCurrency),
      ),
      if (_tab == 1)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
              e
                  ? 'GL = posted entries of the fiscal year up to the date (incl. the carry-forward period). Tap a row for its movements.'
                  : 'ยอด GL = รายการที่ผ่านแล้วในปีบัญชีถึงวันที่ (รวมงวดยกยอด) · กดแถวเพื่อดูความเคลื่อนไหว',
              style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
        ),
    ]);
  }
}

// lib/cm/screens/cm_check_report_screen.dart — รายงานทะเบียนเช็ค บนชุดรายงานกลาง (user 2026-12-02, project_cm_redesign_parts ส่วนที่ 1)
//   ซ้าย: ช่วงวันที่ / บัญชี (ตัวกรองมาตรฐาน CM) / เช็ค (รับ/จ่าย, หลายสถานะ, เฉพาะที่ถึงกำหนดแต่ยังไม่เคลียร์, จัดกลุ่ม) / เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป (เช็คจ่าย เช็ครับ รอเคลียร์ ถึงกำหนดแต่ยังไม่เคลียร์) + ตาราง/PDF/Excel; กดบัญชี = รายการเคลื่อนไหว
//   backend: GET /cm_report/check_register (+ ตัวกรองมาตรฐาน, statuses CSV)
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_company.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../../utils/date_utils.dart';
import '../widgets/cm_report_kit.dart';

class CmCheckReportScreen extends StatefulWidget {
  const CmCheckReportScreen({super.key});
  @override
  State<CmCheckReportScreen> createState() => _CmCheckReportScreenState();
}

class _CmCheckReportScreenState extends State<CmCheckReportScreen> {
  final _f = CmFilter();
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  late DateTime _from = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _to = DateTime.now();
  final Set<String> _types = {}; // ISSUED / RECEIVED
  final Set<String> _status = {'Pending', 'Cleared'};
  bool _dueOnly = false;
  String _group = 'account'; // account / type / none

  List<Map<String, dynamic>> _checks = [];
  String _runCond = '';
  int _version = 0;

  static const _statuses = ['Pending', 'Cleared', 'Bounced', 'Voided'];

  @override
  void initState() {
    super.initState();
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
      await CmFilter.loadLookups();
    } catch (ex) {
      _error = ex.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _loading = false);
  }

  String _stName(String s, bool e) => switch (s) {
        'Pending' => e ? 'Pending' : 'รอเคลียร์',
        'Cleared' => e ? 'Cleared' : 'เคลียร์แล้ว',
        'Bounced' => e ? 'Bounced' : 'เช็คคืน',
        'Voided' => e ? 'Voided' : 'ยกเลิก',
        _ => s,
      };

  Future<void> _generate() async {
    setState(() => _generating = true);
    try {
      final j = await cmReportGet('cm_report/check_register', {
        'date_from': arYmd.format(_from),
        'date_to': arYmd.format(_to),
        ..._f.params(),
        if (_types.length == 1) 'check_type': _types.first,
        if (_status.isNotEmpty) 'statuses': _status.join(','),
      });
      if (!mounted) return;
      final e = _isEnglish;
      setState(() {
        _checks = [for (final x in (j['checks'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        _generated = true;
        _runCond = [
          '${arDmy.format(_from)} - ${arDmy.format(_to)}',
          _f.label(e),
          if (_types.length == 1) _types.first == 'ISSUED' ? (e ? 'Issued' : 'เช็คจ่าย') : (e ? 'Received' : 'เช็ครับ'),
          '${e ? 'Status' : 'สถานะ'}: ${_status.isEmpty ? (e ? 'all' : 'ทั้งหมด') : _status.map((s) => _stName(s, e)).join(', ')}',
        ].join('  |  ');
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Map<String, dynamic> _presetNow() => {..._f.toPreset(), 'types': _types.toList(), 'st': _status.toList(), 'due': _dueOnly, 'group': _group};
  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      _f.applyPreset(p);
      _types
        ..clear()
        ..addAll(((p['types'] as List?) ?? const []).map((x) => '$x'));
      _status
        ..clear()
        ..addAll(((p['st'] as List?) ?? const ['Pending', 'Cleared']).map((x) => '$x'));
      _dueOnly = p['due'] == true;
      _group = '${p['group'] ?? 'account'}';
    });
    _generate();
  }

  List<Widget> _filters(bool e) => [
        ArDateRangeCard(no: 1, isEnglish: e, label: e ? 'Date range' : 'ช่วงวันที่', from: _from, to: _to, onChanged: (a, b) => setState(() {
              _from = a;
              _to = b;
            })),
        CmFilterCard(filter: _f, no: 2, isEnglish: e, onChanged: () => setState(() {})),
        ReportFilterCard(no: 3, title: e ? 'Cheques' : 'เช็ค', color: ImKit.gFin, children: [
          ReportLabel(e ? 'Type' : 'ประเภท'),
          Wrap(spacing: 4, runSpacing: 4, children: [
            ReportChip(e ? 'All' : 'ทั้งหมด', _types.isEmpty, () => setState(_types.clear)),
            for (final t in const ['ISSUED', 'RECEIVED'])
              ReportChip(t == 'ISSUED' ? (e ? 'Issued' : 'เช็คจ่าย') : (e ? 'Received' : 'เช็ครับ'), _types.contains(t), () => setState(() {
                    _types.contains(t) ? _types.remove(t) : _types.add(t);
                    if (_types.length == 2) _types.clear();
                  })),
          ]),
          ReportLabel(e ? 'Status' : 'สถานะ'),
          Wrap(spacing: 4, runSpacing: 4, children: [
            for (final s in _statuses) ReportChip(_stName(s, e), _status.contains(s), () => setState(() => _status.contains(s) ? _status.remove(s) : _status.add(s))),
          ]),
          ReportCheck(e ? 'Only due but not cleared' : 'เฉพาะที่ถึงกำหนดแต่ยังไม่เคลียร์', _dueOnly, (v) => setState(() {
                _dueOnly = v;
                _version++;
              }), hint: e ? 'cheque date on or before today' : 'วันที่เช็คไม่เกินวันนี้'),
          ReportLabel(e ? 'Group by' : 'จัดกลุ่มตาม'),
          ReportSeg<String>(options: [('account', e ? 'Account' : 'บัญชี'), ('type', e ? 'Type' : 'ประเภท'), ('none', e ? 'None' : 'ไม่จัดกลุ่ม')], value: _group, onChanged: (v) => setState(() {
                _group = v;
                _version++;
              })),
        ]),
        ReportFilterCard(no: 4, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'cm_cheque', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Cheque Register' : 'รายงานทะเบียนเช็ค'));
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

  bool _due(Map<String, dynamic> c) {
    final d = parseLocalDateNullable(c['check_date']) ?? parseLocalDateNullable(c['record_date']);
    final t = DateTime.now();
    return c['status'] == 'Pending' && d != null && !d.isAfter(DateTime(t.year, t.month, t.day));
  }

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final list = _dueOnly ? _checks.where(_due).toList() : _checks;
    String acc(Map<String, dynamic> c) {
      final n = e && '${c['bank_account_name_en'] ?? ''}'.trim().isNotEmpty ? c['bank_account_name_en'] : c['bank_account_name'];
      return '${c['bank_account_code'] ?? ''}  ${n ?? ''}';
    }

    String typeName(String t) => t == 'ISSUED' ? (e ? 'Issued' : 'เช็คจ่าย') : (e ? 'Received' : 'เช็ครับ');
    String key(Map<String, dynamic> c) => _group == 'account' ? acc(c) : typeName('${c['check_type']}');
    final sorted = [...list]..sort((a, b) => _group == 'none' ? '${a['record_date']}${a['check_no']}'.compareTo('${b['record_date']}${b['check_no']}') : '${key(a)}${a['record_date']}${a['check_no']}'.compareTo('${key(b)}${b['record_date']}${b['check_no']}'));
    final showAcc = _group != 'account'; // จัดกลุ่มตามบัญชีแล้ว ไม่ต้องมีคอลัมน์บัญชีซ้ำ
    final rows = <ArRow>[];
    String? cur;
    for (final c in sorted) {
      if (_group != 'none' && key(c) != cur) {
        cur = key(c);
        final g = sorted.where((x) => key(x) == cur);
        rows.add(ArRow(ArRowKind.group, ['$cur (${g.length})', '', '', if (showAcc) '', '', '', g.fold<double>(0.0, (s, x) => s + arNum(x['amount_lc'])), ''],
            customerCode: _group == 'account' ? '${c['bank_account_code']}' : null, customerName: acc(c)));
      }
      rows.add(ArRow(ArRowKind.detail, [
        '${c['check_no'] ?? ''}',
        typeName('${c['check_type']}'),
        arDate(c['check_date'] ?? c['record_date']),
        if (showAcc) acc(c),
        '${c['party_name'] ?? ''}',
        '${c['doc_no'] ?? ''}',
        arNum(c['amount_lc']),
        _stName('${c['status'] ?? ''}', e),
      ], indent: _group == 'none' ? 0 : 1, color: _due(c) ? ImKit.red : (c['status'] == 'Voided' ? ImKit.ink3 : null)));
    }
    double sumOf(bool Function(Map<String, dynamic>) w) => list.where(w).fold(0.0, (s, c) => s + arNum(c['amount_lc']));
    final issued = list.where((c) => c['check_type'] == 'ISSUED' && c['status'] != 'Voided');
    final received = list.where((c) => c['check_type'] == 'RECEIVED' && c['status'] != 'Voided');
    final pend = list.where((c) => c['status'] == 'Pending');
    final due = _checks.where(_due).toList();
    rows.add(ArRow(ArRowKind.total, [e ? 'Total (${list.length})' : 'รวม (${list.length} ใบ)', '', '', if (showAcc) '', '', '', sumOf((c) => c['status'] != 'Voided'), '']));
    final kpis = [
      ImKpi(e ? 'Issued' : 'เช็คจ่าย', arMoney.format(issued.fold(0.0, (s, c) => s + arNum(c['amount_lc']))), e ? '${issued.length} cheques' : '${issued.length} ใบ'),
      ImKpi(e ? 'Received' : 'เช็ครับ', arMoney.format(received.fold(0.0, (s, c) => s + arNum(c['amount_lc']))), e ? '${received.length} cheques' : '${received.length} ใบ'),
      ImKpi(e ? 'Pending clearing' : 'รอเคลียร์', arMoney.format(pend.fold(0.0, (s, c) => s + arNum(c['amount_lc']))), e ? '${pend.length} cheques' : '${pend.length} ใบ'),
      ImKpi(e ? 'Due, not cleared' : 'ถึงกำหนดแต่ยังไม่เคลียร์', '${due.length}', arMoney.format(due.fold(0.0, (s, c) => s + arNum(c['amount_lc']))), warn: due.isNotEmpty, onTap: () => setState(() {
            _dueOnly = !_dueOnly;
            _version++;
          })),
    ];
    return ArReportResult(
      key: const ValueKey('cmchq'),
      kpis: kpis,
      cols: [
        ArCol(e ? 'Cheque no.' : 'เลขที่เช็ค', _group == 'none' ? 3.4 : 8),
        ArCol(e ? 'Type' : 'ประเภท', 2.6),
        ArCol(e ? 'Cheque date' : 'วันที่เช็ค', 3.2),
        if (showAcc) ArCol(e ? 'Account' : 'บัญชี', 7),
        ArCol(e ? 'Payee / drawer' : 'ผู้รับ / ผู้สั่งจ่าย', 7),
        ArCol(e ? 'Document' : 'เลขที่เอกสาร', 4),
        ArCol(e ? 'Amount' : 'จำนวนเงิน', 4.2, fmt: ArFmt.money),
        ArCol(e ? 'Status' : 'สถานะ', 3),
      ],
      rows: rows,
      title: title,
      fileTh: 'รายงานทะเบียนเช็ค',
      fileEn: 'CmChequeRegister',
      condition: '$_runCond${_dueOnly ? (e ? '  |  Due, not cleared only' : '  |  เฉพาะถึงกำหนดแต่ยังไม่เคลียร์') : ''}',
      summary: e ? '${list.length} cheques · pending ${pend.length}' : '${list.length} ใบ · รอเคลียร์ ${pend.length} ใบ',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      emptyText: e ? 'No cheques found for the selected conditions' : 'ไม่พบเช็คตามเงื่อนไข',
      onCustomer: (code, name) {
        final a = CmFilter.accountList.where((x) => x.accountCode == code).firstOrNull;
        if (a?.id != null) showCmAccountMovement(context, accountId: a!.id!, code: code, name: name, from: _from, to: _to, isEnglish: e);
      },
    );
  }
}

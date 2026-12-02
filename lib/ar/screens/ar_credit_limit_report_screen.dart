// lib/ar/screens/ar_credit_limit_report_screen.dart — รายงานวงเงินลูกหนี้ บนชุดรายงานกลาง (user 2026-12-01, project_ar_redesign_parts)
//   สถานะ: เกินวงเงิน / ใกล้เต็ม (ใช้ไป ≥ x% ตั้งได้) / ปกติ / ไม่ระบุวงเงิน — กรองตามสถานะได้
//   รวมเอกสารรออนุมัติวงเงิน (เอกสารร่าง credit_status = Pending) ในยอดใช้ไปได้; กดลูกค้า = รายการเคลื่อนไหว
//   backend: GET /ar_credit_limit_report (ระดับลูกค้า: กลุ่ม ช่วงรหัส สกุลเงิน พนักงานขายคนหลัก/คนร่วม + pending_approval)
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
import '../widgets/ar_report_kit.dart';

class ArCreditLimitReportScreen extends StatefulWidget {
  const ArCreditLimitReportScreen({super.key});

  @override
  State<ArCreditLimitReportScreen> createState() => _ArCreditLimitReportScreenState();
}

class _ArCreditLimitReportScreenState extends State<ArCreditLimitReportScreen> {
  final _f = ArFilter();
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  final Set<String> _status = {'over', 'near', 'normal'};
  int _near = 80;
  bool _pending = true;
  bool _hideUnused = false;
  String _sort = 'code'; // code / used / remaining

  List<Map<String, dynamic>> _data = [];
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
    super.dispose();
  }

  Future<void> _load() async {
    try {
      _userName = (await AuthService().getAuthHeader())['UserName'] ?? '';
      _company = await CompanyService().fetchCompany();
      await ArFilter.loadLookups();
    } catch (ex) {
      _error = ex.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _generate() async {
    setState(() => _generating = true);
    try {
      final j = await arReportGet('ar_credit_limit_report', {..._f.params(branch: false), 'sort_by': 'customer'}) as List;
      if (!mounted) return;
      setState(() {
        _data = [for (final x in j) Map<String, dynamic>.from(x as Map)];
        _generated = true;
        _runCond = [
          '${_isEnglish ? 'As of' : 'ณ วันที่'} ${arDmy.format(DateTime.now())}',
          _f.label(_isEnglish, branch: false),
        ].join('  |  ');
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  double _used(Map<String, dynamic> c) => arNum(c['outstanding']) + (_pending ? arNum(c['pending_approval']) : 0);

  String _st(Map<String, dynamic> c) {
    final lim = arNum(c['credit_limit']);
    if (lim <= 0) return 'none';
    final u = _used(c);
    if (u > lim + 0.005) return 'over';
    if (u >= lim * _near / 100) return 'near';
    return 'normal';
  }

  String _stName(String s) => switch (s) {
        'over' => _isEnglish ? 'Over limit' : 'เกินวงเงิน',
        'near' => _isEnglish ? 'Near limit' : 'ใกล้เต็ม',
        'none' => _isEnglish ? 'No limit set' : 'ไม่ระบุวงเงิน',
        _ => _isEnglish ? 'Normal' : 'ปกติ',
      };

  Map<String, dynamic> _presetNow() => {..._f.toPreset(), 'status': _status.toList(), 'near': _near, 'pend': _pending, 'unused': _hideUnused, 'sort': _sort};

  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      _f.applyPreset(p);
      _status
        ..clear()
        ..addAll(((p['status'] as List?) ?? const ['over', 'near', 'normal']).map((x) => '$x'));
      _near = (p['near'] as num?)?.toInt() ?? 80;
      _pending = p['pend'] != false;
      _hideUnused = p['unused'] == true;
      _sort = '${p['sort'] ?? 'code'}';
    });
    _generate();
  }

  void _bump(VoidCallback f) => setState(() {
        f();
        _version++;
      });

  List<Widget> _filters(bool e) => [
        ArFilterCard(filter: _f, no: 1, isEnglish: e, onChanged: () => setState(() {}), showBranch: false, salespersonLabel: e ? 'Salesperson (main or co-seller)' : 'พนักงานขาย (คนหลักหรือคนร่วม)'),
        ReportFilterCard(no: 2, title: e ? 'Credit status' : 'สถานะวงเงิน', color: ImKit.gFin, children: [
          Wrap(spacing: 4, runSpacing: 4, children: [
            for (final s in const ['over', 'near', 'normal', 'none'])
              ReportChip(_stName(s), _status.contains(s), () => _bump(() {
                    _status.contains(s) ? _status.remove(s) : _status.add(s);
                    if (_status.isEmpty) _status.add('over');
                  })),
          ]),
          ReportLabel(e ? 'Near limit when used ≥' : 'ใกล้เต็มเมื่อใช้ไป ≥'),
          ReportSeg<int>(options: const [(70, '70%'), (80, '80%'), (90, '90%')], value: _near, onChanged: (v) => _bump(() => _near = v)),
          ReportCheck(e ? 'Count documents awaiting credit approval' : 'นับเอกสารรออนุมัติวงเงินด้วย', _pending, (v) => _bump(() => _pending = v), hint: e ? 'drafts in the approval queue' : 'เอกสารร่างในคิวอนุมัติ'),
          ReportCheck(e ? 'Hide customers with nothing outstanding' : 'ซ่อนลูกค้าที่ไม่มีหนี้คงค้าง', _hideUnused, (v) => _bump(() => _hideUnused = v)),
          ReportLabel(e ? 'Sort by' : 'เรียงตาม'),
          ReportSeg<String>(
              options: [('code', e ? 'Code' : 'รหัส'), ('used', e ? '% used' : '% ใช้ไป'), ('remaining', e ? 'Remaining' : 'คงเหลือน้อย')],
              value: _sort,
              onChanged: (v) => _bump(() => _sort = v)),
        ]),
        ReportFilterCard(no: 3, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'ar_credit', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'AR Credit Limit Report' : 'รายงานวงเงินลูกหนี้'));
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
    double pct(Map<String, dynamic> c) => arNum(c['credit_limit']) <= 0 ? 0 : _used(c) / arNum(c['credit_limit']) * 100;
    final list = _data.where((c) => _status.contains(_st(c))).where((c) => !_hideUnused || _used(c) > 0.005).toList();
    switch (_sort) {
      case 'used':
        list.sort((a, b) => pct(b).compareTo(pct(a)));
      case 'remaining':
        list.sort((a, b) => (arNum(a['credit_limit']) - _used(a)).compareTo(arNum(b['credit_limit']) - _used(b)));
      default:
        list.sort((a, b) => '${a['customer_code']}'.compareTo('${b['customer_code']}'));
    }
    double lim = 0, out = 0, pend = 0;
    final rows = <ArRow>[];
    for (final c in list) {
      final name = e && '${c['customer_name_en'] ?? ''}'.trim().isNotEmpty ? '${c['customer_name_en']}' : '${c['customer_name_th'] ?? ''}';
      final st = _st(c);
      final l = arNum(c['credit_limit']);
      lim += l;
      out += arNum(c['outstanding']);
      pend += arNum(c['pending_approval']);
      rows.add(ArRow(ArRowKind.detail, [
        '${c['customer_code']}  $name',
        l,
        arNum(c['outstanding']),
        arNum(c['pending_approval']),
        st == 'none' ? null : l - _used(c),
        st == 'none' ? null : pct(c),
        _stName(st),
      ], customerCode: '${c['customer_code']}', customerName: name, color: st == 'over' ? ImKit.red : (st == 'near' ? ImKit.amber : null)));
    }
    rows.add(ArRow(ArRowKind.total, [e ? 'Total (${list.length})' : 'รวม (${list.length} ลูกค้า)', lim, out, pend, null, lim <= 0 ? null : (out + (_pending ? pend : 0)) / lim * 100, '']));
    int n(String s) => _data.where((c) => _st(c) == s).length;
    final overAmt = _data.where((c) => _st(c) == 'over').fold(0.0, (s, c) => s + _used(c) - arNum(c['credit_limit']));
    final pendCount = _data.fold(0, (s, c) => s + ((c['pending_count'] as num?)?.toInt() ?? 0));
    final allLim = _data.fold(0.0, (s, c) => s + arNum(c['credit_limit']));
    final allUsed = _data.fold(0.0, (s, c) => s + _used(c));
    final kpis = [
      ImKpi(e ? 'Customers with a limit' : 'ลูกค้ามีวงเงิน', '${_data.length - n('none')}', e ? 'of ${_data.length} active customers' : 'จาก ${_data.length} ลูกค้าที่ใช้งาน'),
      ImKpi(_stName('over'), '${n('over')}', e ? 'over by ${arMoney.format(overAmt)}' : 'เกินรวม ${arMoney.format(overAmt)}', warn: n('over') > 0, onTap: () => _bump(() {
            _status
              ..clear()
              ..add('over');
          })),
      ImKpi(_stName('near'), '${n('near')}', e ? 'used ≥ $_near%' : 'ใช้ไป ≥ $_near%', onTap: () => _bump(() {
            _status
              ..clear()
              ..add('near');
          })),
      ImKpi(e ? 'Total limit / used' : 'วงเงินรวม / ใช้ไป', '${arMoney.format(allLim)} / ${arMoney.format(allUsed)}', allLim <= 0 ? '' : '${(allUsed / allLim * 100).toStringAsFixed(1)}%'),
      ImKpi(e ? 'Awaiting credit approval' : 'รออนุมัติวงเงิน', '$pendCount', e ? 'draft documents' : 'เอกสารร่าง',
          onTap: pendCount > 0 ? () => ImKit.openMenu(context, 'ArTransactionScreen', 'ธุรกรรมลูกหนี้', 'AR Transaction', e) : null),
    ];
    return ArReportResult(
      key: const ValueKey('credit'),
      kpis: kpis,
      cols: [
        ArCol(e ? 'Customer' : 'ลูกค้า', 11),
        ArCol(e ? 'Credit limit' : 'วงเงิน', 4.4, fmt: ArFmt.money),
        ArCol(e ? 'Outstanding' : 'หนี้คงค้าง', 4.4, fmt: ArFmt.money),
        ArCol(e ? 'Awaiting approval' : 'รออนุมัติ', 4, fmt: ArFmt.money),
        ArCol(e ? 'Remaining' : 'คงเหลือ', 4.4, fmt: ArFmt.money),
        ArCol(e ? '% used' : 'ใช้ไป', 2.8, fmt: ArFmt.pct),
        ArCol(e ? 'Status' : 'สถานะ', 3.8),
      ],
      rows: rows,
      title: title,
      fileTh: 'รายงานวงเงินลูกหนี้',
      fileEn: 'ArCreditLimit',
      condition: '$_runCond  |  ${_status.map(_stName).join(', ')}  |  ${e ? 'near' : 'ใกล้เต็ม'} >= $_near%${_pending ? (e ? '  |  incl. awaiting approval' : '  |  รวมรออนุมัติ') : ''}',
      summary: e ? '${list.length} customers · outstanding ${arMoney.format(out)}' : '${list.length} ลูกค้า · หนี้คงค้าง ${arMoney.format(out)}',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      landscape: false,
      canPrint: canPrint,
      canExport: canExport,
      onCustomer: (code, name) => showArCustomerMovement(context, code: code, name: name, from: DateTime(DateTime.now().year, 1, 1), to: DateTime.now(), isEnglish: e),
    );
  }
}

// lib/ar/screens/ar_wht_report_screen.dart — รายงานภาษีถูกหัก ณ ที่จ่าย บนชุดรายงานกลาง (user 2026-12-01, project_ar_redesign_parts)
//   ใบเสร็จรับชำระ AR ที่ลูกค้าหักภาษี + รายรับ CM (เลือกได้) · ตัวกรองลูกค้ามาตรฐาน · ประเภทเงินได้ · เฉพาะที่ยังไม่มีเลขที่หนังสือรับรอง
//   ตัวเลขสรุปตามอัตราภาษี; ค้นหารหัส/ชื่อ/เลขผู้เสียภาษี/เลขที่หนังสือรับรอง
//   backend: GET /ar_wht_report (date_from, date_to, search, include_cm + ตัวกรองมาตรฐาน — กรองกลุ่ม/พนักงานขาย/สกุลเงินแล้วไม่รวม CM)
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

class ArWhtReportScreen extends StatefulWidget {
  const ArWhtReportScreen({super.key});

  @override
  State<ArWhtReportScreen> createState() => _ArWhtReportScreenState();
}

class _ArWhtReportScreenState extends State<ArWhtReportScreen> {
  final _f = ArFilter();
  final _search = TextEditingController();
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  late DateTime _from = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _to = DateTime.now();
  bool _includeCm = true;
  bool _noCert = false;
  final Set<String> _types = {}; // ว่าง = ทุกประเภทเงินได้
  String _group = 'none'; // none / customer / rate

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
    _search.dispose();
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

  bool get _arOnlyFilter => _f.groups.isNotEmpty || _f.salesperson != null || _f.currencies.isNotEmpty;

  Future<void> _generate() async {
    setState(() => _generating = true);
    try {
      final j = await arReportGet('ar_wht_report', {
        'date_from': arYmd.format(_from),
        'date_to': arYmd.format(_to),
        ..._f.params(),
        if (_search.text.trim().isNotEmpty) 'search': _search.text.trim(),
        if (!_includeCm) 'include_cm': 'false',
      }) as List;
      if (!mounted) return;
      setState(() {
        _data = [for (final x in j) Map<String, dynamic>.from(x as Map)];
        _types.removeWhere((t) => !_data.any((d) => _type(d) == t));
        _generated = true;
        _runCond = [
          '${arDmy.format(_from)} - ${arDmy.format(_to)}',
          _f.label(_isEnglish),
          if (_search.text.trim().isNotEmpty) '${_isEnglish ? 'Search' : 'ค้นหา'}: ${_search.text.trim()}',
          _includeCm && !_arOnlyFilter ? (_isEnglish ? 'AR receipts + CM receipts' : 'ใบเสร็จ AR + รายรับ CM') : (_isEnglish ? 'AR receipts only' : 'เฉพาะใบเสร็จ AR'),
        ].join('  |  ');
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  String _type(Map<String, dynamic> d) => _isEnglish && '${d['wht_type_en'] ?? ''}'.trim().isNotEmpty ? '${d['wht_type_en']}' : '${d['wht_type'] ?? d['income_type'] ?? ''}';

  Map<String, dynamic> _presetNow() => {..._f.toPreset(), 'cm': _includeCm, 'nocert': _noCert, 'group': _group};

  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      _f.applyPreset(p);
      _includeCm = p['cm'] != false;
      _noCert = p['nocert'] == true;
      _group = '${p['group'] ?? 'none'}';
    });
    _generate();
  }

  List<Widget> _filters(bool e) {
    final types = {for (final d in _data) _type(d)}.where((t) => t.isNotEmpty).toList()..sort();
    return [
      ArDateRangeCard(
          no: 1,
          isEnglish: e,
          label: e ? 'Receipt date' : 'ช่วงวันที่รับชำระ',
          from: _from,
          to: _to,
          onChanged: (a, b) => setState(() {
                _from = a;
                _to = b;
              })),
      ArFilterCard(filter: _f, no: 2, isEnglish: e, onChanged: () => setState(() {})),
      ReportFilterCard(no: 3, title: e ? 'Withholding tax' : 'ภาษีหัก ณ ที่จ่าย', color: ImKit.gFin, children: [
        ReportLabel(e ? 'Search (code, name, tax ID, certificate no.)' : 'ค้นหา (รหัส ชื่อ เลขผู้เสียภาษี เลขที่หนังสือรับรอง)'),
        TextField(
          controller: _search,
          style: const TextStyle(fontSize: 12.5),
          decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 9)),
        ),
        if (types.isNotEmpty) ...[
          ReportLabel(e ? 'Income type (from the result)' : 'ประเภทเงินได้ (จากผลล่าสุด)'),
          Wrap(spacing: 4, runSpacing: 4, children: [
            ReportChip(e ? 'All' : 'ทั้งหมด', _types.isEmpty, () => setState(() {
                  _types.clear();
                  _version++;
                })),
            for (final t in types)
              ReportChip(t, _types.contains(t), () => setState(() {
                    _types.contains(t) ? _types.remove(t) : _types.add(t);
                    _version++;
                  })),
          ]),
        ],
        ReportCheck(e ? 'Only without a certificate no.' : 'เฉพาะที่ยังไม่มีเลขที่หนังสือรับรอง', _noCert, (v) => setState(() {
              _noCert = v;
              _version++;
            })),
        ReportCheck(e ? 'Include CM receipts' : 'รวมรายรับของ CM', _includeCm, (v) => setState(() => _includeCm = v),
            hint: _arOnlyFilter ? (e ? 'not used with group/salesperson/currency filters' : 'ไม่ใช้เมื่อกรองกลุ่ม/พนักงานขาย/สกุลเงิน') : null),
        ReportLabel(e ? 'Group by' : 'จัดกลุ่ม'),
        ReportSeg<String>(
            options: [('none', e ? 'None' : 'ไม่จัด'), ('customer', e ? 'Customer' : 'ลูกค้า'), ('rate', e ? 'Rate' : 'อัตราภาษี')],
            value: _group,
            onChanged: (v) => setState(() {
                  _group = v;
                  _version++;
                })),
      ]),
      ReportFilterCard(no: 4, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
        ReportPresetBar(reportKey: 'ar_wht', current: _presetNow, onApply: _applyPreset),
      ]),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Withholding Tax Deducted Report' : 'รายงานภาษีถูกหัก ณ ที่จ่าย'));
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
    var list = _data.where((d) => _types.isEmpty || _types.contains(_type(d))).where((d) => !_noCert || '${d['certificate_no'] ?? ''}'.trim().isEmpty).toList();
    String rate(Map<String, dynamic> d) => '${arNum(d['wht_rate']).toStringAsFixed(arNum(d['wht_rate']) % 1 == 0 ? 0 : 2)}%';
    String key(Map<String, dynamic> d) => _group == 'customer' ? '${d['customer_code']}' : (_group == 'rate' ? rate(d).padLeft(8) : '');
    list = [...list]..sort((a, b) {
        final k = key(a).compareTo(key(b));
        return k != 0 ? k : '${a['doc_date']}${a['doc_no']}'.compareTo('${b['doc_date']}${b['doc_no']}');
      });
    final rows = <ArRow>[];
    String? cur;
    double gb = 0, gw = 0, base = 0, wht = 0;
    void close() {
      if (cur != null && _group != 'none') rows.add(ArRow(ArRowKind.sub, [e ? 'Subtotal' : 'รวม', '', '', '', '', '', gb, gw, ''], indent: 1));
    }

    final byRate = <String, (double, double)>{};
    for (final d in list) {
      final name = e && '${d['customer_name_en'] ?? ''}'.trim().isNotEmpty ? '${d['customer_name_en']}' : '${d['customer_name_th'] ?? ''}';
      if (_group != 'none' && key(d) != cur) {
        close();
        cur = key(d);
        gb = gw = 0;
        rows.add(ArRow(ArRowKind.group, [_group == 'customer' ? '${d['customer_code']}  $name' : rate(d), '', '', '', '', '', null, null, ''],
            customerCode: _group == 'customer' && d['source'] == 'AR' ? '${d['customer_code']}' : null, customerName: name));
      }
      final b = arNum(d['base_amount_lc']), w = arNum(d['wht_amount_lc']);
      gb += b;
      gw += w;
      base += b;
      wht += w;
      final r = rate(d);
      byRate[r] = ((byRate[r]?.$1 ?? 0) + b, (byRate[r]?.$2 ?? 0) + w);
      final cert = '${d['certificate_no'] ?? ''}'.trim();
      rows.add(ArRow(ArRowKind.detail, [
        '${arDate(d['doc_date'])}  ${d['doc_no']}${d['source'] == 'CM' ? '  (CM)' : ''}',
        _group == 'customer' ? '' : '${d['customer_code'] ?? ''}  $name',
        '${d['tax_id'] ?? ''}',
        _type(d),
        r,
        '${d['description'] ?? ''}',
        b,
        w,
        cert.isEmpty ? (e ? '(none)' : '(ยังไม่มี)') : cert,
      ], indent: _group == 'none' ? 0 : 1, customerCode: _group != 'customer' && d['source'] == 'AR' ? '${d['customer_code']}' : null, customerName: name,
          color: cert.isEmpty && d['source'] == 'AR' ? ImKit.amber : null));
    }
    close();
    rows.add(ArRow(ArRowKind.total, [e ? 'Grand total (${list.length})' : 'รวมทั้งสิ้น (${list.length} รายการ)', '', '', '', '', '', base, wht, '']));
    final noCert = list.where((d) => d['source'] == 'AR' && '${d['certificate_no'] ?? ''}'.trim().isEmpty).length;
    final rates = byRate.entries.toList()..sort((a, b) => b.value.$2.compareTo(a.value.$2));
    final kpis = [
      ImKpi(e ? 'Tax withheld' : 'ภาษีถูกหักรวม', arMoney.format(wht), e ? '${list.length} items' : '${list.length} รายการ'),
      ImKpi(e ? 'Tax base' : 'ฐานภาษี', arMoney.format(base), ''),
      for (final r in rates.take(2)) ImKpi(r.key, arMoney.format(r.value.$2), '${e ? 'base' : 'ฐาน'} ${arMoney.format(r.value.$1)}'),
      ImKpi(e ? 'No certificate no. yet' : 'ยังไม่มีเลขที่หนังสือรับรอง', '$noCert', e ? 'AR receipts to follow up' : 'ใบเสร็จ AR ที่ต้องติดตาม', warn: noCert > 0, onTap: () => setState(() {
            _noCert = true;
            _version++;
          })),
    ];
    return ArReportResult(
      key: const ValueKey('wht'),
      kpis: kpis,
      cols: [
        ArCol(e ? 'Date / receipt' : 'วันที่ / เลขที่', 7),
        ArCol(e ? 'Customer' : 'ลูกค้า', 8),
        ArCol(e ? 'Tax ID' : 'เลขผู้เสียภาษี', 4.6),
        ArCol(e ? 'Income type' : 'ประเภทเงินได้', 5),
        ArCol(e ? 'Rate' : 'อัตรา', 2),
        ArCol(e ? 'Description' : 'คำอธิบาย', 5),
        ArCol(e ? 'Tax base' : 'ฐานภาษี', 4.2, fmt: ArFmt.money),
        ArCol(e ? 'Tax withheld' : 'ภาษีถูกหัก', 4, fmt: ArFmt.money),
        ArCol(e ? 'Certificate no.' : 'เลขที่หนังสือรับรอง', 4.4),
      ],
      rows: rows,
      title: title,
      fileTh: 'รายงานภาษีถูกหัก ณ ที่จ่าย',
      fileEn: 'ArWhtDeducted',
      condition: '$_runCond${_types.isEmpty ? '' : '  |  ${_types.join(', ')}'}${_noCert ? (e ? '  |  without certificate no.' : '  |  ยังไม่มีเลขที่หนังสือรับรอง') : ''}',
      summary: e ? '${list.length} items · base ${arMoney.format(base)} · withheld ${arMoney.format(wht)}' : '${list.length} รายการ · ฐานภาษี ${arMoney.format(base)} · ภาษีถูกหัก ${arMoney.format(wht)}',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      onCustomer: (code, name) => showArCustomerMovement(context, code: code, name: name, from: _from, to: _to, isEnglish: e),
    );
  }
}

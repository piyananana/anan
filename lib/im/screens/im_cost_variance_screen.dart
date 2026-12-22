// lib/im/screens/im_cost_variance_screen.dart — วิเคราะห์บัญชีผลต่างต้นทุน (วิเคราะห์ต้นทุนสินค้า ระยะ A2)
// (user 2026-12-22, project_inventory_costing_design)
//   คำถาม: ยอดในบัญชีผลต่างต้นทุนมาจากอะไร เอกสาร ผู้ขาย และเดือนใด
//   ที่มา: ราคาใบแจ้งหนี้ต่างจากใบรับ · ส่งคืน/ส่วนลด/เพิ่มหนี้ภายหลัง · ต้นทุนมาตรฐาน · ผลิต · ตรวจนับ · เอกสารอื่น · บันทึก GL เอง
//   ยอด = เดบิต − เครดิต ของบัญชีผลต่าง (บวก = ต้นทุนเพิ่ม, ลบ = ต้นทุนลด)
//   ใช้ดูขนาดของปัญหา "ราคาเปลี่ยนหลังรับของไม่เข้าตัวสินค้า" ก่อนทำข้อเสนอ B3
//   backend: GET /im/im_cost_variance (controllers/im/imCostAnalysisController.js fetchCostVariance)
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../sa/models/sa_company.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../widgets/im_cost_kit.dart';
import '../widgets/im_master_kit.dart';
import '../widgets/im_report_kit.dart';

const _groups = ['source', 'vendor', 'month', 'account'];

class ImCostVarianceScreen extends StatefulWidget {
  const ImCostVarianceScreen({super.key});
  @override
  State<ImCostVarianceScreen> createState() => _State();
}

class _State extends State<ImCostVarianceScreen> {
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  DateTime _from = DateTime(DateTime.now().year, 1, 1), _to = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);
  String _group = 'source', _sort = 'abs';
  bool _lines = false;
  final Set<String> _sources = {};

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
    } catch (ex) {
      _error = ex.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _generate() async {
    final e = _isEnglish;
    if (_to.isBefore(_from)) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'The start date is after the end date' : 'วันที่เริ่มต้องไม่เกินวันที่สิ้นสุด'), backgroundColor: Colors.red));
      return;
    }
    setState(() => _generating = true);
    try {
      final j = await imReportGet('im_cost_variance', {'date_from': arYmd.format(_from), 'date_to': arYmd.format(_to)});
      if (!mounted) return;
      setState(() {
        _rows = [for (final x in (j['rows'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        _generated = true;
        _runCond = '${e ? 'GL date' : 'วันที่ GL'} ${arDmy.format(_from)} - ${arDmy.format(_to)}';
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  List<Widget> _filters(bool e) => [
        ArDateRangeCard(no: 1, isEnglish: e, label: e ? 'GL date' : 'วันที่รายการบัญชี', from: _from, to: _to, onChanged: (a, b) => setState(() {
              _from = a;
              _to = b;
            })),
        ReportFilterCard(no: 2, title: e ? 'Source' : 'ที่มา', color: ImKit.gMore, children: [
          ReportLabel(e ? 'None selected = all' : 'ไม่เลือก = ทั้งหมด'),
          Wrap(spacing: 4, runSpacing: 4, children: [
            for (final s in imCostSources)
              ReportChip(imCostSourceName(s, e), _sources.contains(s), () => setState(() {
                    _sources.contains(s) ? _sources.remove(s) : _sources.add(s);
                    _version++;
                  })),
          ]),
        ]),
        ReportFilterCard(no: 3, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(
              reportKey: 'im_cost_variance',
              current: () => {'g': _group, 'l': _lines, 's': _sort, 'src': _sources.toList()},
              onApply: (p) {
                setState(() {
                  _group = _groups.contains(p['g']) ? '${p['g']}' : 'source';
                  _lines = p['l'] == true;
                  _sort = const ['abs', 'amount', 'code'].contains(p['s']) ? '${p['s']}' : 'abs';
                  _sources
                    ..clear()
                    ..addAll(((p['src'] as List?) ?? const []).map((x) => '$x').where(imCostSources.contains));
                });
                _generate();
              }),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Cost Variance Analysis' : 'วิเคราะห์ผลต่างต้นทุน'));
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

  void _set(VoidCallback f) => setState(() {
        f();
        _version++;
      });

  String _groupName(String g, bool e) => switch (g) {
        'vendor' => e ? 'Vendor' : 'ผู้ขาย',
        'month' => e ? 'Month' : 'เดือน',
        'account' => e ? 'Variance account' : 'บัญชีผลต่าง',
        _ => e ? 'Source' : 'ที่มา',
      };

  Widget _toolbar(bool e) {
    const label = TextStyle(fontSize: 12.5, color: ImKit.ink2);
    return Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
      Text(e ? 'Group by:' : 'จัดกลุ่ม:', style: label),
      for (final g in _groups) ReportChip(_groupName(g, e), _group == g, () => _set(() => _group = g)),
      ReportChip(e ? 'Show entries' : 'แสดงรายการ', _lines, () => _set(() => _lines = !_lines)),
      const SizedBox(width: 12),
      Text(e ? 'Sort:' : 'เรียง:', style: label),
      for (final s in const ['abs', 'amount', 'code'])
        ReportChip(switch (s) { 'amount' => e ? 'Highest amount' : 'ยอดมากก่อน', 'code' => e ? 'By name' : 'ตามชื่อ', _ => e ? 'Largest either way' : 'ขนาดมากก่อน' }, _sort == s,
            () => _set(() => _sort = s)),
    ]);
  }

  String _keyOf(Map<String, dynamic> r) => switch (_group) {
        'vendor' => '${r['vendor_id'] ?? '-'}',
        'month' => '${r['doc_date']}'.substring(0, 7),
        'account' => '${r['account_id']}',
        _ => '${r['source']}',
      };

  String _labelOf(Map<String, dynamic> r, bool e) => switch (_group) {
        'vendor' => r['vendor_id'] == null ? (e ? '(no vendor)' : '(ไม่มีผู้ขาย)') : '${r['vendor_code'] ?? ''}  ${imName(r, 'vendor_name_th', 'vendor_name_en', e)}',
        'month' => '${r['doc_date']}'.substring(0, 7),
        'account' => '${r['account_code'] ?? ''}  ${imName(r, 'account_name_thai', 'account_name_eng', e)}',
        _ => imCostSourceName('${r['source']}', e),
      };

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final rs = _rows.where((r) => _sources.isEmpty || _sources.contains(r['source'])).toList();
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final r in rs) {
      (groups[_keyOf(r)] ??= []).add(r);
    }
    double sum(List<Map<String, dynamic>> l) => l.fold(0.0, (s, r) => s + arNum(r['amount']));
    int docs(List<Map<String, dynamic>> l) => {for (final r in l) r['im_id'] ?? 'G${r['gl_id']}'}.length;
    final keys = groups.keys.toList()
      ..sort((a, b) => switch (_sort) {
            'amount' => sum(groups[b]!).compareTo(sum(groups[a]!)),
            'code' => _group == 'month' ? a.compareTo(b) : _labelOf(groups[a]!.first, e).compareTo(_labelOf(groups[b]!.first, e)),
            _ => sum(groups[b]!).abs().compareTo(sum(groups[a]!).abs()),
          });
    final total = sum(rs);
    final rows = <ArRow>[];
    for (final k in keys) {
      final l = groups[k]!;
      final s = sum(l);
      rows.add(ArRow(_lines ? ArRowKind.group : ArRowKind.detail, [_labelOf(l.first, e), docs(l), l.where((r) => arNum(r['amount']) > 0).fold<double>(0.0, (x, r) => x + arNum(r['amount'])),
        -l.where((r) => arNum(r['amount']) < 0).fold<double>(0.0, (x, r) => x + arNum(r['amount'])), s, total.abs() < 0.005 ? null : s / total * 100]));
      if (!_lines) continue;
      for (final r in l) {
        final a = arNum(r['amount']);
        final other = _group == 'source'
            ? (r['vendor_code'] == null ? '' : '  ·  ${r['vendor_code']}')
            : '  ·  ${imCostSourceName('${r['source']}', e)}';
        final doc = r['im_doc_no'] != null ? '  ·  ${r['im_doc_no']}' : (r['mo_doc_no'] != null ? '  ·  ${r['mo_doc_no']}' : '');
        rows.add(ArRow(ArRowKind.detail, ['${arDate(r['doc_date'])}  ${r['gl_doc_no']}$doc$other', null, a > 0 ? a : null, a < 0 ? -a : null, a, null],
            indent: 1, customerCode: r['im_id'] == null ? '' : 'IM:${r['im_id']}', customerName: '${r['im_doc_no'] ?? ''}'));
      }
    }
    if (rows.isNotEmpty) rows.add(ArRow(ArRowKind.total, [e ? 'Grand total' : 'รวมทั้งสิ้น', docs(rs), null, null, total, null]));
    final cols = [
      ArCol('${_groupName(_group, e)} / ${e ? 'GL entry' : 'รายการ GL'}', 10),
      ArCol(e ? 'Documents' : 'เอกสาร', 1.8, fmt: ArFmt.int),
      ArCol(e ? 'Cost up (Dr)' : 'ต้นทุนเพิ่ม (Dr)', 3, fmt: ArFmt.money),
      ArCol(e ? 'Cost down (Cr)' : 'ต้นทุนลด (Cr)', 3, fmt: ArFmt.money),
      ArCol(e ? 'Net' : 'สุทธิ', 3, fmt: ArFmt.money),
      ArCol(e ? '% of net' : '% ของสุทธิ', 2, fmt: ArFmt.pct),
    ];
    double src(String s) => sum(rs.where((r) => r['source'] == s).toList());
    final manual = src('manual');
    final kpis = [
      ImKpi(e ? 'Net cost variance' : 'ผลต่างต้นทุนสุทธิ', arMoney.format(total), '${rs.length} ${e ? 'entries' : 'รายการ'} · ${docs(rs)} ${e ? 'documents' : 'เอกสาร'}'),
      ImKpi(imCostSourceName('invoice', e), arMoney.format(src('invoice')), e ? 'billed price vs receipt price' : 'ราคาใบแจ้งหนี้เทียบราคาใบรับ', warn: src('invoice').abs() >= 0.005),
      ImKpi(imCostSourceName('cn_dn', e), arMoney.format(src('cn_dn')), e ? 'IM 15 / 20 / 25' : 'IM 15 / 20 / 25'),
      ImKpi(imCostSourceName('standard', e), arMoney.format(src('standard')), e ? 'standard-cost items' : 'สินค้าต้นทุนมาตรฐาน'),
      ImKpi(imCostSourceName('manual', e), arMoney.format(manual), e ? 'not from inventory documents' : 'ไม่ได้มาจากเอกสารสินค้า', warn: manual.abs() >= 0.005),
    ];
    return ArReportResult(
      key: const ValueKey('imcostvariance'),
      kpis: kpis,
      cols: cols,
      rows: rows,
      title: title,
      fileTh: 'วิเคราะห์ผลต่างต้นทุน',
      fileEn: 'CostVariance',
      condition: '$_runCond${_sources.isEmpty ? '' : '  |  ${_sources.map((s) => imCostSourceName(s, e)).join(', ')}'}',
      summary: '${keys.length} ${e ? 'groups' : 'กลุ่ม'} · ${e ? 'net' : 'สุทธิ'} ${arMoney.format(total)}',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      toolbar: _toolbar(e),
      emptyText: e
          ? 'No entries in the cost variance accounts in this period (in Periodic mode purchases post at the invoice price, so there is usually no variance)'
          : 'ไม่มีรายการในบัญชีผลต่างต้นทุนในช่วงนี้ (โหมด Periodic ลงซื้อตามราคาใบแจ้งหนี้ จึงมักไม่มีผลต่าง)',
      onCustomer: (code, name) {
        if (code.startsWith('IM:')) imCostOpenDoc(context, id: int.parse(code.substring(3)), docNo: name, isEnglish: e);
      },
    );
  }
}

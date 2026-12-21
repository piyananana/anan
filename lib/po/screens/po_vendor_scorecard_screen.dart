// lib/po/screens/po_vendor_scorecard_screen.dart — คะแนนผู้ขาย (Vendor scorecard) บนชุดรายงานกลาง
// (user 2026-12-21 — ข้อเสนอรายงานวิเคราะห์การจัดซื้อ ระยะ 3 ขั้นที่ 4)
//   คำถาม: ผู้ขายแต่ละรายได้คะแนนเท่าไรด้านส่งตรงเวลา ส่งครบ คุณภาพ และราคา
//   คะแนนแต่ละด้าน 0-100 (ไม่มีข้อมูล = ว่าง และไม่นับในคะแนนรวม น้ำหนักที่เหลือขยายตามสัดส่วน)
//     ส่งตรงเวลา = บรรทัด PO ที่รับครบภายในกำหนดส่ง ÷ บรรทัดที่วัดได้ (มีกำหนดส่ง และจบแล้วหรือเลยกำหนด)
//     ส่งครบ    = บรรทัด PO ที่รับครบ/รับเกิน ÷ บรรทัดที่จบแล้ว
//     คุณภาพ    = 100 − 10 × % ของเสีย · ของเสีย = มูลค่าตรวจรับไม่ผ่าน + ส่งคืนผู้ขาย (ยกเว้นเหตุผลกลุ่ม "การสั่งซื้อของเรา")
//                 ฐาน = ยอดซื้อสุทธิ + มูลค่าไม่ผ่าน · ของเสีย 1% หัก 10 คะแนน ต่ำสุด 0
//     ราคา      = 100 − 5 × % ที่จ่ายแพงกว่าราคาต่ำสุด · เทียบเฉพาะสินค้าที่ซื้อจากผู้ขายตั้งแต่ 2 รายในช่วงเดียวกัน · แพงกว่า 1% หัก 5 คะแนน
//   คะแนนรวม = ถัวเฉลี่ยตามน้ำหนัก (ค่าของบริษัท แก้ได้ที่การ์ดน้ำหนัก) → เกรด A/B/C/D ตามเกณฑ์
//   ผู้ขายที่มีบรรทัด PO + ใบรับรวมน้อยกว่าเกณฑ์ "ข้อมูลน้อย" ยังแสดงคะแนน แต่ไม่นับในสรุปเกรด
//   จัดกลุ่มตามผู้ขายหรือกลุ่มผู้ขาย (รวมตัวเลขดิบก่อนคิดคะแนน) · แสดงรายไตรมาสได้ · กดแถวดูที่มาของคะแนน
//   backend: GET /po/vendor_scorecard (+ by_quarter=1) · GET/PUT /po/vendor_scorecard/setting
import 'dart:convert';
import 'package:anan/config/api_http.dart' as http;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../ap/widgets/ap_report_kit.dart';
import '../../config/app_config.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../im/widgets/im_report_kit.dart';
import '../../sa/models/sa_company.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../widgets/po_report_kit.dart';

const _warnBg = Color(0xFFFBE3E1);
const _goodBg = Color(0xFFE3F4E8);
const _wKeys = ['w_otd', 'w_full', 'w_quality', 'w_price'];
const _gKeys = ['grade_a', 'grade_b', 'grade_c', 'min_lines'];

String _ymd(DateTime d, bool e) => e ? arDmy.format(d) : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year + 543}';

String _wName(String k, bool e) => switch (k) {
      'w_otd' => e ? 'On time' : 'ส่งตรงเวลา',
      'w_full' => e ? 'In full' : 'ส่งครบ',
      'w_quality' => e ? 'Quality' : 'คุณภาพ',
      'w_price' => e ? 'Price' : 'ราคา',
      'grade_a' => e ? 'Grade A from' : 'เกรด A ตั้งแต่',
      'grade_b' => e ? 'Grade B from' : 'เกรด B ตั้งแต่',
      'grade_c' => e ? 'Grade C from' : 'เกรด C ตั้งแต่',
      _ => e ? 'Min. lines' : 'ข้อมูลขั้นต่ำ (บรรทัด)',
    };

/// ตัวเลขดิบ (รวมข้ามผู้ขาย/ไตรมาสได้) → คะแนน
class _S {
  int poLines = 0, done = 0, complete = 0, otdN = 0, otdOk = 0, lateN = 0, lateSum = 0, receipts = 0, inspected = 0, failed = 0, priceItems = 0;
  double rejVal = 0, recVal = 0, purch = 0, retVendor = 0, retOurs = 0, retNoReason = 0, priceBest = 0, pricePaid = 0;
  void add(Map<String, dynamic> r) {
    int i(String k) => arNum(r[k]).toInt();
    double d(String k) => arNum(r[k]);
    poLines += i('po_lines');
    done += i('done');
    complete += i('complete');
    otdN += i('otd_n');
    otdOk += i('otd_ok');
    lateN += i('late_n');
    lateSum += i('late_sum');
    receipts += i('receipts');
    inspected += i('inspected');
    failed += i('failed');
    priceItems += i('price_items');
    rejVal += d('rej_val');
    recVal += d('rec_val');
    purch += d('purch_net');
    retVendor += d('ret_vendor');
    retOurs += d('ret_ours');
    retNoReason += d('ret_noreason');
    priceBest += d('price_best');
    pricePaid += d('price_paid');
  }

  double? get otd => otdN == 0 ? null : otdOk / otdN * 100;
  double? get full => done == 0 ? null : complete / done * 100;
  double? get defectPct => purch + rejVal <= 0.005 ? null : (rejVal + retVendor) / (purch + rejVal) * 100;
  double? get quality => defectPct == null ? null : (100 - 10 * defectPct!).clamp(0, 100).toDouble();
  double? get premiumPct => priceBest <= 0.005 ? null : (pricePaid / priceBest - 1) * 100;
  double? get price => premiumPct == null ? null : (100 - 5 * premiumPct!).clamp(0, 100).toDouble();
  double? total(Map<String, double> w) {
    var sw = 0.0, s = 0.0;
    for (final (k, v) in [('w_otd', otd), ('w_full', full), ('w_quality', quality), ('w_price', price)]) {
      if (v == null) continue;
      sw += w[k] ?? 0;
      s += (w[k] ?? 0) * v;
    }
    return sw <= 0 ? null : s / sw;
  }

  int get evidence => poLines + receipts;
}

class PoVendorScorecardScreen extends StatefulWidget {
  const PoVendorScorecardScreen({super.key});
  @override
  State<PoVendorScorecardScreen> createState() => _State();
}

class _State extends State<PoVendorScorecardScreen> {
  final _ap = ApFilter();
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false, _savingW = false;
  String? _error;
  bool _isEnglish = false;

  DateTime _from = DateTime(DateTime.now().year - 1, DateTime.now().month, DateTime.now().day + 1), _to = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);
  String _group = 'vendor', _sort = 'score';
  bool _quarters = false;

  // น้ำหนัก/เกณฑ์ที่ใช้คิด (เริ่มจากค่าของบริษัท แก้ในการ์ดได้โดยไม่ต้องประมวลผลใหม่)
  final Map<String, double> _w = {'w_otd': 30, 'w_full': 25, 'w_quality': 30, 'w_price': 15, 'grade_a': 90, 'grade_b': 80, 'grade_c': 70, 'min_lines': 5};
  Map<String, double> _companyW = {};
  String? _wUpdated;
  final Map<String, TextEditingController> _wCtrl = {};

  List<Map<String, dynamic>> _rows = [], _qRows = [];
  bool _truncated = false;
  String _runCond = '';
  int _version = 0;

  @override
  void initState() {
    super.initState();
    for (final k in [..._wKeys, ..._gKeys]) {
      _wCtrl[k] = TextEditingController();
    }
    _load();
  }

  @override
  void dispose() {
    _ap.dispose();
    for (final c in _wCtrl.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _setWeights(Map<String, dynamic> j) {
    for (final k in [..._wKeys, ..._gKeys]) {
      if (j[k] != null) _w[k] = arNum(j[k]);
      final v = _w[k]!;
      _wCtrl[k]!.text = v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v';
    }
    _companyW = Map.of(_w);
    _wUpdated = j['updated_at'] == null ? null : '${j['updated_at']}${j['updated_by'] == null ? '' : ' · ${j['updated_by']}'}';
  }

  Future<void> _load() async {
    try {
      _userName = (await AuthService().getAuthHeader())['UserName'] ?? '';
      _company = await CompanyService().fetchCompany();
      await ApFilter.loadLookups();
      _setWeights(Map<String, dynamic>.from(await poGet('vendor_scorecard/setting', const {}) as Map));
    } catch (ex) {
      _error = ex.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _saveWeights() async {
    final e = _isEnglish;
    setState(() => _savingW = true);
    try {
      final headers = await AuthService().getAuthHeader();
      final res = await http.put(Uri.parse('${AppConfig.apiPo}/vendor_scorecard/setting'),
          headers: {...headers, 'Content-Type': 'application/json'}, body: jsonEncode(_w));
      final j = jsonDecode(res.body);
      if (res.statusCode != 200) throw Exception(j is Map ? (j['message'] ?? res.body) : res.body);
      if (!mounted) return;
      setState(() => _setWeights(Map<String, dynamic>.from(j as Map)));
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'Saved as the company weights' : 'บันทึกเป็นค่าของบริษัทแล้ว'), backgroundColor: Colors.green));
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _savingW = false);
    }
  }

  Map<String, String> _params() => {'date_from': arYmd.format(_from), 'date_to': arYmd.format(_to), ..._ap.params(type: false)};

  Future<void> _generate() async {
    final e = _isEnglish;
    if (_to.isBefore(_from)) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'The start date is after the end date' : 'วันที่เริ่มต้องไม่เกินวันที่สิ้นสุด'), backgroundColor: Colors.red));
      return;
    }
    setState(() => _generating = true);
    try {
      final p = _params();
      final rs = await Future.wait([poGet('vendor_scorecard', p), poGet('vendor_scorecard', {...p, 'by_quarter': '1'})]);
      if (!mounted) return;
      List<Map<String, dynamic>> rows(dynamic j) => [for (final x in (j['rows'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
      setState(() {
        _rows = rows(rs[0]);
        _qRows = rows(rs[1]);
        _truncated = rs[0]['truncated'] == true;
        _generated = true;
        _runCond = ['${e ? 'Period' : 'ช่วงวันที่'} ${_ymd(_from, e)} - ${_ymd(_to, e)}', _ap.label(e)].where((s) => s.isNotEmpty).join('  |  ');
        _version++;
      });
      if (_truncated) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(e ? 'Too many lines — delivery/inspection figures cover the first 20,000 lines only. Narrow the period.' : 'ข้อมูลมาก — การส่งมอบ/ตรวจรับนับเพียง 20,000 บรรทัดแรก กรุณาลดช่วงวันที่'),
            backgroundColor: Colors.orange.shade800));
      }
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Map<String, dynamic> _presetNow() => {'ap': _ap.toPreset(), 'g': _group, 'q': _quarters, 's': _sort};
  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      if (p['ap'] is Map) _ap.applyPreset(Map<String, dynamic>.from(p['ap'] as Map));
      _group = p['g'] == 'group' ? 'group' : 'vendor';
      _quarters = p['q'] == true;
      _sort = const ['score', 'low', 'purch', 'code'].contains(p['s']) ? '${p['s']}' : 'score';
    });
    _generate();
  }

  Widget _periodCard(bool e) {
    final n = DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    final qStart = DateTime(n.year, ((n.month - 1) ~/ 3) * 3 + 1, 1);
    final presets = <(String, DateTime, DateTime)>[
      (e ? 'Last 12 months' : '12 เดือนล่าสุด', DateTime(n.year - 1, n.month, n.day + 1), today),
      (e ? 'Year to date' : 'ต้นปีถึงวันนี้', DateTime(n.year, 1, 1), today),
      (e ? 'Last full year' : 'ทั้งปีก่อน', DateTime(n.year - 1, 1, 1), DateTime(n.year - 1, 12, 31)),
      (e ? 'Last quarter' : 'ไตรมาสก่อน', DateTime(qStart.year, qStart.month - 3, 1), qStart.subtract(const Duration(days: 1))),
    ];
    return ReportFilterCard(no: 1, title: e ? 'Period' : 'ช่วงเวลา', color: ImKit.gDoc, children: [
      ReportLabel(e ? 'PO date (delivery) / receipt date (quality) / document date (price)' : 'วันที่ PO (การส่งมอบ) / วันที่รับ (คุณภาพ) / วันที่เอกสาร (ราคา)'),
      Row(children: [
        Expanded(child: ArDateField(e ? 'From' : 'ตั้งแต่', _from, (d) => setState(() => _from = d ?? _from))),
        const SizedBox(width: 6),
        Expanded(child: ArDateField(e ? 'To' : 'ถึง', _to, (d) => setState(() => _to = d ?? _to))),
      ]),
      Wrap(spacing: 4, runSpacing: 4, children: [
        for (final p in presets)
          ReportChip(
              p.$1,
              _from == p.$2 && _to == p.$3,
              () => setState(() {
                    _from = p.$2;
                    _to = p.$3;
                  })),
      ]),
    ]);
  }

  Widget _weightsCard(bool e, int no) {
    final sum = _wKeys.fold<double>(0, (s, k) => s + (_w[k] ?? 0));
    final changed = [..._wKeys, ..._gKeys].any((k) => _w[k] != _companyW[k]);
    Widget field(String k) => SizedBox(
          width: 118,
          child: TextField(
            controller: _wCtrl[k],
            keyboardType: TextInputType.number,
            textAlign: TextAlign.right,
            style: const TextStyle(fontSize: 13),
            decoration: InputDecoration(labelText: _wName(k, e), isDense: true, border: const OutlineInputBorder()),
            onChanged: (v) {
              final x = double.tryParse(v.trim());
              if (x == null || x < 0) return;
              setState(() {
                _w[k] = x;
                _version++;
              });
            },
          ),
        );
    return ReportFilterCard(no: no, title: e ? 'Weights and grades' : 'น้ำหนักคะแนนและเกรด', color: ImKit.gMore, children: [
      ReportLabel(e ? 'Weight of each score (any scale; total ${sum.toStringAsFixed(0)})' : 'น้ำหนักแต่ละด้าน (รวม ${sum.toStringAsFixed(0)} ใช้สัดส่วน)'),
      Wrap(spacing: 6, runSpacing: 8, children: [for (final k in _wKeys) field(k)]),
      const SizedBox(height: 6),
      ReportLabel(e ? 'Grade thresholds (score 0-100) and minimum data' : 'เกณฑ์เกรด (คะแนน 0-100) และข้อมูลขั้นต่ำ'),
      Wrap(spacing: 6, runSpacing: 8, children: [for (final k in _gKeys) field(k)]),
      const SizedBox(height: 6),
      Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
        OutlinedButton.icon(
          onPressed: _savingW || !changed ? null : _saveWeights,
          icon: _savingW ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.save_outlined, size: 16),
          label: Text(e ? 'Save as company weights' : 'บันทึกเป็นค่าของบริษัท', style: const TextStyle(fontSize: 12.5)),
        ),
        if (changed)
          TextButton(
            onPressed: () => setState(() {
              _setWeights(_companyW);
              _version++;
            }),
            child: Text(e ? 'Back to company weights' : 'คืนค่าของบริษัท', style: const TextStyle(fontSize: 12.5)),
          ),
      ]),
      if (_wUpdated != null) Text('${e ? 'Last saved' : 'บันทึกล่าสุด'} $_wUpdated', style: const TextStyle(fontSize: 11.5, color: ImKit.ink2)),
    ]);
  }

  List<Widget> _filters(bool e) => [
        _periodCard(e),
        ApFilterCard(filter: _ap, no: 2, isEnglish: e, onChanged: () => setState(() {}), showType: false),
        _weightsCard(e, 3),
        ReportFilterCard(no: 4, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'po_vendor_scorecard', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Vendor Scorecard' : 'คะแนนผู้ขาย'));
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

  Widget _toolbar(bool e) {
    const label = TextStyle(fontSize: 12.5, color: ImKit.ink2);
    return Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
      Text(e ? 'Rows:' : 'แถว:', style: label),
      ReportChip(e ? 'Vendor' : 'ผู้ขาย', _group == 'vendor', () => _set(() => _group = 'vendor')),
      ReportChip(e ? 'Vendor group' : 'กลุ่มผู้ขาย', _group == 'group', () => _set(() => _group = 'group')),
      ReportChip(e ? 'Score by quarter' : 'คะแนนรายไตรมาส', _quarters, () => _set(() => _quarters = !_quarters)),
      const SizedBox(width: 12),
      Text(e ? 'Sort:' : 'เรียง:', style: label),
      for (final s in const ['score', 'low', 'purch', 'code'])
        ReportChip(
            switch (s) {
              'low' => e ? 'Lowest score' : 'คะแนนน้อยก่อน',
              'purch' => e ? 'Highest purchases' : 'ยอดซื้อมากก่อน',
              'code' => e ? 'By code' : 'ตามรหัส',
              _ => e ? 'Highest score' : 'คะแนนมากก่อน',
            },
            _sort == s,
            () => _set(() => _sort = s)),
    ]);
  }

  String _grade(double? t, _S s) {
    if (t == null) return '-';
    if (s.evidence < (_w['min_lines'] ?? 0)) return '?';
    return t >= _w['grade_a']! ? 'A' : t >= _w['grade_b']! ? 'B' : t >= _w['grade_c']! ? 'C' : 'D';
  }

  String _keyOf(Map<String, dynamic> r) => _group == 'group' ? 'G:${r['vendor_group_id'] ?? ''}' : 'V:${r['vendor_id']}';
  String _labelOf(Map<String, dynamic> r, bool e) {
    if (_group == 'group') {
      if (r['vendor_group_id'] == null) return e ? '(no vendor group)' : '(ไม่มีกลุ่มผู้ขาย)';
      return [r['group_code'], imName(r, 'group_name_thai', 'group_name_eng', e)].where((s) => '${s ?? ''}'.isNotEmpty).join('  ');
    }
    return [r['vendor_code'], imName(r, 'vendor_name_th', 'vendor_name_en', e)].where((s) => '${s ?? ''}'.isNotEmpty).join('  ');
  }

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final base = ApFilter.baseCurrency;
    final sums = <String, _S>{}, labels = <String, String>{};
    for (final r in _rows) {
      final k = _keyOf(r);
      (sums[k] ??= _S()).add(r);
      labels[k] ??= _labelOf(r, e);
    }
    final quarters = {for (final r in _qRows) '${r['bucket']}'}.where((q) => q.isNotEmpty).toList()..sort();
    final qs = <String, Map<String, _S>>{}, qAll = <String, _S>{};
    if (_quarters) {
      for (final r in _qRows) {
        ((qs[_keyOf(r)] ??= {})['${r['bucket']}'] ??= _S()).add(r);
        (qAll['${r['bucket']}'] ??= _S()).add(r);
      }
    }
    final keys = sums.keys.toList()
      ..sort((a, b) {
        final ta = sums[a]!.total(_w), tb = sums[b]!.total(_w);
        return switch (_sort) {
          'low' => (ta ?? 999).compareTo(tb ?? 999),
          'purch' => sums[b]!.purch.compareTo(sums[a]!.purch),
          'code' => labels[a]!.compareTo(labels[b]!),
          _ => (tb ?? -1).compareTo(ta ?? -1),
        };
      });
    final all = _S();
    for (final r in _rows) {
      all.add(r);
    }

    final cols = [
      ArCol(_group == 'group' ? (e ? 'Vendor group' : 'กลุ่มผู้ขาย') : (e ? 'Vendor' : 'ผู้ขาย'), 8),
      ArCol(e ? 'Grade' : 'เกรด', 1.3),
      ArCol(e ? 'Score' : 'คะแนนรวม', 1.7, fmt: ArFmt.qty),
      if (_quarters)
        for (final q in quarters) ArCol(q, 1.6, fmt: ArFmt.qty)
      else ...[
        ArCol(e ? 'On time' : 'ส่งตรงเวลา', 1.7, fmt: ArFmt.qty),
        ArCol(e ? 'In full' : 'ส่งครบ', 1.6, fmt: ArFmt.qty),
        ArCol(e ? 'Quality' : 'คุณภาพ', 1.6, fmt: ArFmt.qty),
        ArCol(e ? 'Price' : 'ราคา', 1.5, fmt: ArFmt.qty),
        ArCol(e ? 'Defect %' : '% ของเสีย', 1.7, fmt: ArFmt.pct),
        ArCol(e ? 'Over best price %' : '% แพงกว่าต่ำสุด', 2.0, fmt: ArFmt.pct),
        ArCol(e ? 'PO lines' : 'บรรทัด PO', 1.6, fmt: ArFmt.int),
        ArCol(e ? 'Receipts' : 'ใบรับ', 1.4, fmt: ArFmt.int),
      ],
      ArCol('${e ? 'Purchases' : 'ยอดซื้อสุทธิ'} $base', 2.8, fmt: ArFmt.money),
    ];
    List<Object?> cells(String label, _S s, Map<String, _S>? q) {
      final t = s.total(_w);
      return [
        label,
        _grade(t, s),
        t,
        if (_quarters)
          for (final x in quarters) q?[x]?.total(_w)
        else ...[
          s.otd,
          s.full,
          s.quality,
          s.price,
          s.defectPct,
          s.premiumPct,
          s.poLines == 0 ? null : s.poLines,
          s.receipts == 0 ? null : s.receipts,
        ],
        s.purch,
      ];
    }

    final rows = <ArRow>[for (final k in keys) ArRow(ArRowKind.detail, cells(labels[k]!, sums[k]!, qs[k]), customerCode: k, customerName: labels[k]!)];
    if (rows.isNotEmpty) rows.add(ArRow(ArRowKind.total, cells(e ? 'All vendors' : 'ผู้ขายทั้งหมด', all, qAll)));

    // สรุปเกรด (เฉพาะผู้ขายที่ข้อมูลพอ — นับตามผู้ขายเสมอ ไม่ขึ้นกับการจัดกลุ่ม)
    final byVendor = <String, _S>{}, vLabel = <String, String>{};
    for (final r in _rows) {
      final k = '${r['vendor_id']}';
      (byVendor[k] ??= _S()).add(r);
      vLabel[k] ??= [r['vendor_code'], imName(r, 'vendor_name_th', 'vendor_name_en', e)].where((s) => '${s ?? ''}'.isNotEmpty).join('  ');
    }
    final grades = {for (final k in byVendor.keys) k: _grade(byVendor[k]!.total(_w), byVendor[k]!)};
    final scored = grades.entries.where((g) => const ['A', 'B', 'C', 'D'].contains(g.value)).toList();
    int n(String g) => scored.where((x) => x.value == g).length;
    final avg = scored.isEmpty ? null : scored.map((x) => byVendor[x.key]!.total(_w)!).reduce((a, b) => a + b) / scored.length;
    String? lowest;
    double? lowScore;
    for (final x in scored) {
      final t = byVendor[x.key]!.total(_w)!;
      if (lowScore == null || t < lowScore) {
        lowScore = t;
        lowest = vLabel[x.key];
      }
    }
    final noOtd = byVendor.values.where((s) => s.poLines > 0 && s.otdN == 0).length;
    final kpis = [
      ImKpi(e ? 'Vendors scored' : 'ผู้ขายที่มีคะแนน', '${scored.length}',
          '${e ? 'too little data' : 'ข้อมูลน้อย'} ${grades.values.where((g) => g == '?').length} · ${e ? 'min.' : 'ขั้นต่ำ'} ${(_w['min_lines'] ?? 0).toStringAsFixed(0)} ${e ? 'lines' : 'บรรทัด'}'),
      ImKpi(e ? 'Average score' : 'คะแนนเฉลี่ย', avg == null ? '-' : avg.toStringAsFixed(1), 'A ${n('A')} · B ${n('B')} · C ${n('C')} · D ${n('D')}', warn: n('D') > 0),
      ImKpi(e ? 'Lowest score' : 'คะแนนต่ำสุด', lowScore == null ? '-' : lowScore.toStringAsFixed(1), lowest ?? '', warn: lowScore != null && lowScore < _w['grade_c']!),
      ImKpi(e ? 'On time / in full' : 'ส่งตรงเวลา / ส่งครบ', '${all.otd?.toStringAsFixed(1) ?? '-'} / ${all.full?.toStringAsFixed(1) ?? '-'}',
          noOtd > 0 ? '${e ? 'vendors without PO delivery dates' : 'ผู้ขายที่ PO ไม่มีกำหนดส่ง'} $noOtd' : (e ? 'all vendors' : 'ผู้ขายทั้งหมด'), warn: noOtd > 0),
      ImKpi(e ? 'Defects' : 'ของเสีย', '${all.defectPct?.toStringAsFixed(2) ?? '-'}%',
          '${e ? 'rejected' : 'ตรวจไม่ผ่าน'} ${arMoney.format(all.rejVal)} · ${e ? 'returned' : 'ส่งคืน'} ${arMoney.format(all.retVendor)}'),
    ];
    final scoreCols = _quarters ? [2, for (var i = 0; i < quarters.length; i++) 3 + i] : [2, 3, 4, 5, 6];

    return ArReportResult(
      key: const ValueKey('povendorscorecard'),
      kpis: kpis,
      cols: cols,
      rows: rows,
      title: title,
      fileTh: 'คะแนนผู้ขาย',
      fileEn: 'VendorScorecard',
      condition: '$_runCond  |  ${e ? 'weights' : 'น้ำหนัก'} ${_wKeys.map((k) => '${_wName(k, e)} ${_w[k]!.toStringAsFixed(0)}').join(' / ')}'
          '  |  A ${_w['grade_a']!.toStringAsFixed(0)} B ${_w['grade_b']!.toStringAsFixed(0)} C ${_w['grade_c']!.toStringAsFixed(0)}',
      summary: [
        '${keys.length} ${_group == 'group' ? (e ? 'vendor groups' : 'กลุ่มผู้ขาย') : (e ? 'vendors' : 'ผู้ขาย')}',
        '${e ? 'average' : 'เฉลี่ย'} ${avg?.toStringAsFixed(1) ?? '-'}',
        if (_truncated) e ? 'delivery/inspection: first 20,000 lines' : 'การส่งมอบ/ตรวจรับ: 20,000 บรรทัดแรก',
      ].join(' · '),
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      toolbar: _toolbar(e),
      emptyText: e ? 'No vendor activity in this period' : 'ไม่มีข้อมูลผู้ขายในช่วงนี้',
      cellBg: (ri, ci) {
        if (ri >= rows.length) return null;
        final c = rows[ri].cells;
        if (ci == 1) return c[1] == 'A' ? _goodBg : (c[1] == 'D' ? _warnBg : null);
        if (scoreCols.contains(ci) && c[ci] is double && (c[ci] as double) < _w['grade_c']!) return _warnBg;
        return null;
      },
      onCustomer: (code, name) {
        final s = sums[code];
        if (s != null) _showBreakdown(name, s, e, base);
      },
    );
  }

  void _showBreakdown(String name, _S s, bool e, String base) {
    String p(double? v, [int d = 1]) => v == null ? '-' : v.toStringAsFixed(d);
    final t = s.total(_w);
    Widget line(String a, String b, String c) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 120, child: Text(a, style: const TextStyle(fontWeight: FontWeight.w600))),
            SizedBox(width: 70, child: Text(b, textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.bold))),
            const SizedBox(width: 14),
            Expanded(child: Text(c, style: const TextStyle(fontSize: 12.5, color: ImKit.ink2))),
          ]),
        );
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(name),
        content: SizedBox(
          width: 620,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            line(e ? 'Total' : 'คะแนนรวม', p(t), '${e ? 'grade' : 'เกรด'} ${_grade(t, s)} · ${e ? 'evidence' : 'ข้อมูล'} ${s.evidence} ${e ? 'lines/receipts' : 'บรรทัด/ใบรับ'}'),
            const Divider(),
            line(_wName('w_otd', e), p(s.otd),
                s.otdN == 0 ? (e ? 'No PO lines with a delivery date yet' : 'ยังไม่มีบรรทัด PO ที่มีกำหนดส่งให้วัด') : '${s.otdOk} / ${s.otdN} ${e ? 'lines on time in full' : 'บรรทัดรับครบภายในกำหนด'}${s.lateN > 0 ? ' · ${e ? 'late avg' : 'ช้าเฉลี่ย'} ${(s.lateSum / s.lateN).toStringAsFixed(1)} ${e ? 'days' : 'วัน'}' : ''}'),
            line(_wName('w_full', e), p(s.full), '${s.complete} / ${s.done} ${e ? 'finished PO lines received in full' : 'บรรทัด PO ที่จบแล้วรับครบ'} · ${e ? 'open' : 'ยังไม่จบ'} ${s.poLines - s.done}'),
            line(_wName('w_quality', e), p(s.quality),
                s.defectPct == null
                    ? (e ? 'No purchases' : 'ไม่มียอดซื้อ')
                    : '${e ? 'defects' : 'ของเสีย'} ${p(s.defectPct, 2)}% = (${e ? 'rejected' : 'ตรวจไม่ผ่าน'} ${arMoney.format(s.rejVal)} + ${e ? 'returned' : 'ส่งคืน'} ${arMoney.format(s.retVendor)}) / (${e ? 'purchases' : 'ยอดซื้อ'} ${arMoney.format(s.purch)} + ${arMoney.format(s.rejVal)})'
                        '\n${e ? 'inspected' : 'ตรวจแล้ว'} ${s.inspected} / ${s.receipts} ${e ? 'receipts' : 'ใบรับ'}${s.failed > 0 ? ' · ${e ? 'failed' : 'ไม่ผ่าน'} ${s.failed}' : ''}'
                        '${s.retOurs > 0 ? '\n${e ? 'not counted (our ordering)' : 'ไม่นับ (การสั่งซื้อของเรา)'} ${arMoney.format(s.retOurs)}' : ''}'
                        '${s.retNoReason > 0 ? '\n${e ? 'returns without a reason (counted)' : 'ส่งคืนไม่ระบุเหตุผล (นับรวม)'} ${arMoney.format(s.retNoReason)}' : ''}'),
            line(_wName('w_price', e), p(s.price),
                s.premiumPct == null
                    ? (e ? 'No items bought from 2+ vendors in this period' : 'ไม่มีสินค้าที่ซื้อจากผู้ขายตั้งแต่ 2 รายในช่วงนี้')
                    : '${e ? 'paid' : 'จ่ายจริง'} ${arMoney.format(s.pricePaid)} ${e ? 'vs lowest' : 'เทียบราคาต่ำสุด'} ${arMoney.format(s.priceBest)} $base (${p(s.premiumPct, 2)}%) · ${s.priceItems} ${e ? 'items' : 'รายการ'}'),
          ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(e ? 'Close' : 'ปิด'))],
      ),
    );
  }
}

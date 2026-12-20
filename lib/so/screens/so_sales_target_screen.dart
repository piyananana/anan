// lib/so/screens/so_sales_target_screen.dart — ตั้งเป้าการขาย (user 2026-12-19 รายงานวิเคราะห์การขาย ระยะ 3)
//   เป้ายอดขายสุทธิ (ไม่รวม VAT สกุลเงินหลัก) รายเดือน ตามปี × มิติ: ทั้งบริษัท / พนักงานขาย / เขตการขาย / หมวดสินค้า / สาขา / กลุ่มลูกค้า
//   ตาราง: แถว = รหัสในมิติ (มิติที่มีลำดับชั้นย่อหน้าตามชั้น) · คอลัมน์ = 12 เดือน + รวมทั้งปี + ยอดขายปีก่อน
//   ตัวช่วย: คัดลอกยอดขายปีก่อน / เป้าปีก่อน (ปรับ ± %) · ต่อแถว: กระจายยอดทั้งปี (เท่ากัน / ตามสัดส่วนปีก่อน) · ล้าง
//   บันทึก = แทนที่เป้าทั้งชุดของปี × มิติ · backend: GET/PUT /so/sales_target
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:anan/config/api_http.dart' as http;
import '../../ar/widgets/ar_report_kit.dart';
import '../../config/app_config.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../widgets/so_report_kit.dart';

const salesTargetDims = ['company', 'salesperson', 'territory', 'category', 'brand', 'branch', 'customer_group'];
const _thMonths = ['ม.ค.', 'ก.พ.', 'มี.ค.', 'เม.ย.', 'พ.ค.', 'มิ.ย.', 'ก.ค.', 'ส.ค.', 'ก.ย.', 'ต.ค.', 'พ.ย.', 'ธ.ค.'];
const _enMonths = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
final _amt = NumberFormat('#,##0.##');

String salesTargetDimName(String d, bool e) => switch (d) {
      'company' => e ? 'Whole company' : 'ทั้งบริษัท',
      'salesperson' => e ? 'Salesperson' : 'พนักงานขาย',
      'territory' => e ? 'Sales territory' : 'เขตการขาย',
      'category' => e ? 'Item category' : 'หมวดสินค้า',
      'brand' => e ? 'Brand' : 'ยี่ห้อสินค้า',
      'branch' => e ? 'Branch' : 'สาขา',
      'customer_group' => e ? 'Customer group' : 'กลุ่มลูกค้า',
      _ => d,
    };

double _parse(String s) => double.tryParse(s.replaceAll(',', '').trim()) ?? 0;
double _round0(double v) => v.roundToDouble();

class _Node {
  final int? id, parentId;
  final String code, name, nameEn;
  final int level;
  final bool active;
  final List<double>? prevTarget;
  final List<double> prevOwn; // ยอดขายปีก่อนของรหัสเอง (ไม่รวมรหัสลูก)
  final List<TextEditingController> c;
  _Node(Map<String, dynamic> r)
      : id = (r['dim_id'] as num?)?.toInt(),
        parentId = (r['parent_id'] as num?)?.toInt(),
        code = '${r['code'] ?? ''}',
        name = '${r['name'] ?? ''}',
        nameEn = '${r['name_en'] ?? ''}',
        level = (r['level'] as num?)?.toInt() ?? 0,
        active = r['is_active'] != false,
        prevTarget = r['prev_target'] == null ? null : [for (final v in r['prev_target'] as List) arNum(v)],
        prevOwn = [for (final v in (r['prev_actual'] as List? ?? List.filled(12, 0))) arNum(v)],
        c = [
          for (var m = 0; m < 12; m++)
            TextEditingController(text: r['months'] == null || arNum((r['months'] as List)[m]) == 0 ? '' : _amt.format(arNum((r['months'] as List)[m])))
        ];
  List<double> get values => [for (final x in c) _parse(x.text)];
  double get total => values.fold(0, (a, b) => a + b);
  void setAll(List<double> v) {
    for (var m = 0; m < 12; m++) {
      c[m].text = v[m] == 0 ? '' : _amt.format(v[m]);
    }
  }

  String label(bool e) {
    final n = e && nameEn.isNotEmpty ? nameEn : name;
    return code.isEmpty ? n : '$code  $n';
  }

  void dispose() {
    for (final x in c) {
      x.dispose();
    }
  }
}

class SoSalesTargetScreen extends StatefulWidget {
  const SoSalesTargetScreen({super.key});
  @override
  State<SoSalesTargetScreen> createState() => _State();
}

class _State extends State<SoSalesTargetScreen> {
  int _year = DateTime.now().year;
  String _dim = 'salesperson';
  bool _loading = true, _saving = false, _dirty = false, _hier = false;
  String? _error, _updatedBy;
  DateTime? _updatedAt;
  List<_Node> _nodes = [];
  Map<int?, List<_Node>> _children = {};
  final _hScroll = ScrollController(), _vScroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  @override
  void dispose() {
    for (final n in _nodes) {
      n.dispose();
    }
    _hScroll.dispose();
    _vScroll.dispose();
    super.dispose();
  }

  Future<void> _fetch() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final j = await soGet('sales_target', {'year': '$_year', 'dim': _dim});
      for (final n in _nodes) {
        n.dispose();
      }
      _nodes = [for (final r in (j['rows'] as List? ?? const [])) _Node(Map<String, dynamic>.from(r as Map))];
      for (final n in _nodes) {
        for (final c in n.c) {
          // ตัวควบคุมแจ้งเตือนเมื่อเลื่อนเคอร์เซอร์ด้วย — นับเป็นแก้ไขเมื่อข้อความเปลี่ยนเท่านั้น
          var last = c.text;
          c.addListener(() {
            if (c.text == last) return;
            last = c.text;
            _onEdit();
          });
        }
      }
      _hier = j['hierarchical'] == true;
      _children = {};
      for (final n in _nodes) {
        if (n.parentId != null) (_children[n.parentId] ??= []).add(n);
      }
      _updatedBy = j['updated_by']?.toString();
      _updatedAt = j['updated_at'] == null ? null : DateTime.tryParse('${j['updated_at']}')?.toLocal();
      _dirty = false;
    } catch (ex) {
      _error = ex.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _loading = false);
  }

  // ทุกการพิมพ์: ยอดรวมคอลัมน์ และยอดปีก่อนของแถวแม่ (ขึ้นกับว่ารหัสลูกมีเป้าหรือไม่) เปลี่ยนตาม
  void _onEdit() {
    if (mounted) setState(() => _dirty = true);
  }

  /// ยอดขายปีก่อนที่จะนับเข้าแถวนี้ถ้าแถวนี้มีเป้า = ของตัวเอง + รหัสลูกที่ยังไม่มีเป้าเอง (ไล่ลงจนเจอรหัสที่มีเป้า)
  List<double> _prevOf(_Node n) {
    final out = [...n.prevOwn];
    void add(_Node p, Set<int?> seen) {
      for (final c in _children[p.id] ?? const <_Node>[]) {
        if (c.total > 0 || !seen.add(c.id)) continue;
        for (var m = 0; m < 12; m++) {
          out[m] += c.prevOwn[m];
        }
        add(c, seen);
      }
    }

    if (_hier && n.id != null) add(n, {n.id});
    return out;
  }

  double _sum(List<double> v) => v.fold(0, (a, b) => a + b);

  /// เปลี่ยนปี/มิติ — ถามก่อนถ้ายังไม่ได้บันทึก
  Future<void> _switch(VoidCallback change, bool e) async {
    if (_dirty) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(e ? 'Discard changes?' : 'ทิ้งการแก้ไข?'),
          content: Text(e ? 'Targets you changed have not been saved.' : 'เป้าที่แก้ไขยังไม่ได้บันทึก'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(e ? 'Keep editing' : 'แก้ไขต่อ')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(e ? 'Discard' : 'ทิ้งการแก้ไข', style: const TextStyle(color: ImKit.red))),
          ],
        ),
      );
      if (ok != true) return;
    }
    setState(change);
    _fetch();
  }

  Future<void> _save(bool e) async {
    setState(() => _saving = true);
    try {
      final headers = await AuthService().getAuthHeader();
      final res = await http.put(Uri.parse('${AppConfig.apiSo}/sales_target'),
          headers: {...headers, 'Content-Type': 'application/json'},
          body: jsonEncode({
            'year': _year,
            'dim': _dim,
            'rows': [
              for (final n in _nodes)
                if (n.total > 0) {'dim_id': n.id, 'months': n.values}
            ],
          }));
      if (res.statusCode != 200) {
        String msg = res.body;
        try {
          msg = '${jsonDecode(res.body)['message'] ?? res.body}';
        } catch (_) {}
        throw Exception(msg);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'Targets saved' : 'บันทึกเป้าการขายแล้ว'), backgroundColor: ImKit.ok));
      await _fetch();
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// ถาม % ปรับเพิ่ม/ลด — null = ยกเลิก
  Future<double?> _askPct(String title, String hint, bool e) async {
    final c = TextEditingController(text: '0');
    final r = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 360,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(hint, style: const TextStyle(fontSize: 12.5, color: ImKit.ink2)),
            const SizedBox(height: 10),
            TextField(
              controller: c,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
              decoration: InputDecoration(labelText: e ? 'Adjust by (%)' : 'ปรับเพิ่ม/ลด (%)', helperText: e ? 'e.g. 10 = +10%, -5 = -5%' : 'เช่น 10 = เพิ่ม 10%, -5 = ลด 5%', border: const OutlineInputBorder()),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(e ? 'Cancel' : 'ยกเลิก')),
          FilledButton(onPressed: () => Navigator.pop(ctx, double.tryParse(c.text.trim()) ?? 0), child: Text(e ? 'Apply' : 'ใช้')),
        ],
      ),
    );
    c.dispose();
    return r;
  }

  Future<void> _copyFrom(String src, bool e) async {
    final pct = await _askPct(
      src == 'actual' ? (e ? 'Copy last year\'s sales' : 'คัดลอกยอดขายปีก่อน') : (e ? 'Copy last year\'s targets' : 'คัดลอกเป้าปีก่อน'),
      e ? 'Replaces the targets of every row (rounded to whole ${ArFilter.baseCurrency}). Rows without data are cleared.' : 'แทนที่เป้าทุกแถว (ปัดเป็นจำนวนเต็ม) แถวที่ไม่มีข้อมูลจะถูกล้าง',
      e,
    );
    if (pct == null) return;
    setState(() {
      for (final n in _nodes) {
        // ยอดขาย: ของรหัสเอง — ทุกรหัสที่มียอดได้เป้าของตัวเอง ยอดจริงจึงนับที่รหัสนั้นพอดี
        final b = src == 'actual' ? n.prevOwn :(n.prevTarget ?? List.filled(12, 0.0));
        n.setAll([for (final v in b) v > 0 ? _round0(v * (1 + pct / 100)) : 0]);
      }
    });
  }

  Future<void> _spread(_Node n, bool e) async {
    final amt = TextEditingController(text: n.total == 0 ? '' : _amt.format(n.total));
    final prev = _prevOf(n), prevTotal = _sum(prev);
    var byPrev = prevTotal > 0;
    final r = await showDialog<(double, bool)>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text('${e ? 'Spread annual target' : 'กระจายเป้าทั้งปี'}: ${n.label(e)}'),
          content: SizedBox(
            width: 380,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              TextField(
                controller: amt,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                decoration: InputDecoration(labelText: e ? 'Annual target' : 'เป้าทั้งปี', border: const OutlineInputBorder()),
              ),
              const SizedBox(height: 8),
              ReportChip(e ? 'Evenly across 12 months' : 'เท่ากันทุกเดือน', !byPrev, () => set(() => byPrev = false)),
              const SizedBox(height: 6),
              if (prevTotal > 0)
                ReportChip(e ? 'By last year\'s monthly sales pattern' : 'ตามสัดส่วนยอดขายรายเดือนปีก่อน', byPrev, () => set(() => byPrev = true))
              else
                Text(e ? 'No sales last year, so only an even spread is available' : 'ปีก่อนไม่มียอดขาย กระจายได้แบบเท่ากันเท่านั้น', style: const TextStyle(fontSize: 12, color: ImKit.ink3)),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(e ? 'Cancel' : 'ยกเลิก')),
            FilledButton(onPressed: () => Navigator.pop(ctx, (_parse(amt.text), byPrev)), child: Text(e ? 'Spread' : 'กระจาย')),
          ],
        ),
      ),
    );
    amt.dispose();
    if (r == null) return;
    final (total, useP) = r;
    // ปัดเป็นจำนวนเต็ม เศษไปเดือนสุดท้ายที่มียอด — รวมได้เท่ายอดทั้งปีพอดี
    final w = useP && prevTotal > 0 ? [for (final v in prev) v > 0 ? v / prevTotal : 0.0] : List.filled(12, 1 / 12);
    final v = [for (final x in w) _round0(total * x)];
    final last = w.lastIndexWhere((x) => x > 0);
    if (last >= 0) v[last] += total - v.fold<double>(0, (a, b) => a + b);
    setState(() => n.setAll(v));
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    final menu = MenuScope.of(context);
    final canSave = menu?.canEdit ?? true; // PUT /so/sales_target ตรวจสิทธิ์แก้ไข
    return Scaffold(
      appBar: AppBar(title: const MenuTitle(), backgroundColor: ScreenTheme.of(context).bar, foregroundColor: Colors.white),
      backgroundColor: ImKit.pageBg,
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _toolbar(e, canSave),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(child: Text(_error!, style: const TextStyle(color: ImKit.red)))
                  : _grid(e, canSave),
        ),
      ]),
    );
  }

  Widget _toolbar(bool e, bool canSave) {
    final th = ScreenTheme.of(context);
    const label = TextStyle(fontSize: 12.5, color: ImKit.ink2);
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Row(mainAxisSize: MainAxisSize.min, children: [
          Text(e ? 'Year' : 'ปี', style: label),
          IconButton(tooltip: e ? 'Previous year' : 'ปีก่อน', onPressed: _saving ? null : () => _switch(() => _year--, e), icon: const Icon(Icons.chevron_left)),
          Text('${e ? _year : _year + 543}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          IconButton(tooltip: e ? 'Next year' : 'ปีถัดไป', onPressed: _saving ? null : () => _switch(() => _year++, e), icon: const Icon(Icons.chevron_right)),
        ]),
        Text(e ? 'Target by:' : 'ตั้งเป้าตาม:', style: label),
        for (final d in salesTargetDims) ReportChip(salesTargetDimName(d, e), _dim == d, () => d == _dim ? null : _switch(() => _dim = d, e)),
        const SizedBox(width: 6),
        if (canSave) ...[
          OutlinedButton.icon(onPressed: _loading || _saving ? null : () => _copyFrom('actual', e), icon: const Icon(Icons.history, size: 18), label: Text(e ? 'Copy last year\'s sales' : 'คัดลอกยอดขายปีก่อน')),
          OutlinedButton.icon(onPressed: _loading || _saving ? null : () => _copyFrom('target', e), icon: const Icon(Icons.flag_outlined, size: 18), label: Text(e ? 'Copy last year\'s targets' : 'คัดลอกเป้าปีก่อน')),
          OutlinedButton.icon(
              onPressed: _loading || _saving ? null : () => setState(() => [for (final n in _nodes) n.setAll(List.filled(12, 0))]),
              icon: const Icon(Icons.clear_all, size: 18),
              label: Text(e ? 'Clear all' : 'ล้างทั้งหมด')),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: th.bar),
            onPressed: _loading || _saving || !_dirty ? null : () => _save(e),
            icon: _saving ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.save, size: 18),
            label: Text(e ? 'Save' : 'บันทึก'),
          ),
          if (_dirty) Text(e ? 'unsaved changes' : 'ยังไม่ได้บันทึก', style: const TextStyle(fontSize: 12, color: ImKit.amber, fontWeight: FontWeight.w600)),
        ],
        if (_updatedAt != null && !_dirty)
          Text('${e ? 'Last saved' : 'บันทึกล่าสุด'} ${arDmy.format(_updatedAt!)} ${DateFormat('HH:mm').format(_updatedAt!)}${_updatedBy == null ? '' : ' · $_updatedBy'}', style: const TextStyle(fontSize: 12, color: ImKit.ink3)),
      ]),
    );
  }

  Widget _grid(bool e, bool canSave) {
    if (_nodes.isEmpty) return Center(child: Text(e ? 'No ${salesTargetDimName(_dim, e).toLowerCase()} set up' : 'ยังไม่มีข้อมูลหลัก${salesTargetDimName(_dim, e)}', style: const TextStyle(color: ImKit.ink2)));
    const nameW = 260.0, mW = 96.0, totW = 118.0, prevW = 118.0, actW = 40.0;
    const totalWidth = nameW + mW * 12 + totW + prevW + actW + 24;
    const head = TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: ImKit.ink2);
    const num = TextStyle(fontSize: 12.5, fontFeatures: [FontFeature.tabularFigures()]);
    final colTot = List<double>.filled(12, 0);
    for (final n in _nodes) {
      final v = n.values;
      for (var m = 0; m < 12; m++) {
        colTot[m] += v[m];
      }
    }
    final grand = colTot.fold<double>(0, (a, b) => a + b);
    final prevGrand = _nodes.fold<double>(0, (a, n) => a + _sum(n.prevOwn));
    final py = e ? _year - 1 : _year + 542;
    Widget right(String s, double w, {TextStyle style = num, Color? color}) =>
        SizedBox(width: w, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: Text(s, textAlign: TextAlign.right, style: style.copyWith(color: color))));

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
        child: Text(
          [
            e ? 'Net sales targets excluding VAT, in ${ArFilter.baseCurrency}.' : 'เป้ายอดขายสุทธิ ไม่รวม VAT สกุลเงินหลัก',
            if (_dim == 'salesperson') e ? 'Actual sales are split by each salesperson\'s share.' : 'ยอดจริงแบ่งตามสัดส่วนพนักงานขายในเอกสาร',
            if (_hier) e ? 'Sales of a sub-level count toward its nearest level that has a target.' : 'ยอดของรหัสย่อยนับเข้ารหัสแม่ที่ใกล้ที่สุดที่มีเป้า (ถ้ารหัสย่อยมีเป้าเอง นับที่รหัสย่อย)',
            if (!canSave) e ? 'View only.' : 'ดูได้อย่างเดียว',
          ].join('  ·  '),
          style: const TextStyle(fontSize: 12, color: ImKit.ink2),
        ),
      ),
      Expanded(
        child: Scrollbar(
          controller: _hScroll,
          thumbVisibility: true,
          child: SingleChildScrollView(
            controller: _hScroll,
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: totalWidth,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Container(
                  color: const Color(0xFFF6F8FA),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(children: [
                    SizedBox(width: nameW, child: Text(salesTargetDimName(_dim, e), style: head)),
                    for (var m = 0; m < 12; m++) right(e ? _enMonths[m] : _thMonths[m], mW, style: head),
                    right(e ? 'Year total' : 'รวมทั้งปี', totW, style: head),
                    right('${e ? 'Sales' : 'ยอดขาย'} $py', prevW, style: head),
                    const SizedBox(width: actW),
                  ]),
                ),
                Expanded(
                  child: Scrollbar(
                    controller: _vScroll,
                    child: ListView.builder(
                      controller: _vScroll,
                      itemCount: _nodes.length,
                      itemBuilder: (_, i) {
                        final n = _nodes[i];
                        final prev = _prevOf(n), prevTotal = _sum(prev);
                        return Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
                          decoration: const BoxDecoration(color: Colors.white, border: Border(bottom: BorderSide(color: ImKit.line))),
                          child: Row(children: [
                            SizedBox(
                              width: nameW,
                              child: Padding(
                                padding: EdgeInsets.only(left: 16.0 * n.level, right: 6),
                                child: Text(n.label(e) + (n.active ? '' : (e ? ' (inactive)' : ' (เลิกใช้)')),
                                    overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: n.level == 0 && _hier ? FontWeight.w600 : null, color: n.active ? null : ImKit.ink3)),
                              ),
                            ),
                            for (var m = 0; m < 12; m++)
                              SizedBox(
                                width: mW,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 2),
                                  child: TextField(
                                    controller: n.c[m],
                                    readOnly: !canSave,
                                    textAlign: TextAlign.right,
                                    style: num,
                                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                                    decoration: const InputDecoration(isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 8), border: OutlineInputBorder()),
                                    onEditingComplete: () {
                                      final v = _parse(n.c[m].text);
                                      n.c[m].text = v == 0 ? '' : _amt.format(v);
                                      FocusScope.of(context).nextFocus();
                                    },
                                  ),
                                ),
                              ),
                            right(n.total == 0 ? '' : arMoney.format(n.total), totW, style: num.copyWith(fontWeight: FontWeight.w600)),
                            Tooltip(
                              message: [for (var m = 0; m < 12; m++) if (prev[m] != 0) '${e ? _enMonths[m] : _thMonths[m]} ${arMoney.format(prev[m])}'].join('\n'),
                              child: right(prevTotal == 0 ? '' : arMoney.format(prevTotal), prevW, color: ImKit.ink3),
                            ),
                            SizedBox(
                              width: actW,
                              child: !canSave
                                  ? null
                                  : PopupMenuButton<String>(
                                      tooltip: e ? 'Row tools' : 'เครื่องมือแถว',
                                      icon: const Icon(Icons.more_vert, size: 18),
                                      onSelected: (a) => switch (a) {
                                        'spread' => _spread(n, e),
                                        'prev' => setState(() => n.setAll([for (final v in prev) v > 0 ? _round0(v) : 0])),
                                        _ => setState(() => n.setAll(List.filled(12, 0))),
                                      },
                                      itemBuilder: (_) => [
                                        PopupMenuItem(value: 'spread', child: Text(e ? 'Spread an annual target...' : 'กระจายเป้าทั้งปี...')),
                                        PopupMenuItem(value: 'prev', enabled: prevTotal > 0, child: Text(e ? 'Copy last year\'s sales' : 'คัดลอกยอดขายปีก่อน')),
                                        PopupMenuItem(value: 'clear', child: Text(e ? 'Clear row' : 'ล้างแถว')),
                                      ],
                                    ),
                            ),
                          ]),
                        );
                      },
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: const BoxDecoration(color: Color(0xFFF6F8FA), border: Border(top: BorderSide(color: ImKit.ink3))),
                  child: Row(children: [
                    SizedBox(width: nameW, child: Text(_hier ? (e ? 'Total of all rows' : 'รวมทุกแถว') : (e ? 'Total' : 'รวม'), style: head)),
                    for (var m = 0; m < 12; m++) right(colTot[m] == 0 ? '' : _amt.format(colTot[m]), mW, style: num.copyWith(fontWeight: FontWeight.w600)),
                    right(grand == 0 ? '' : arMoney.format(grand), totW, style: num.copyWith(fontWeight: FontWeight.w700)),
                    right(prevGrand == 0 ? '' : arMoney.format(prevGrand), prevW, color: ImKit.ink3),
                    const SizedBox(width: actW),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      ),
    ]);
  }
}

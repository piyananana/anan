// lib/im/screens/im_stock_count_variance_report_screen.dart — รายงานผลต่างการตรวจนับ บนชุดรายงานกลาง
//   (user 2026-12-03, IM ส่วนที่ 2 ข้อ 14) — ใช้ชุดรายงานส่วนที่ 1 (ImFilter + ArReportResult)
//   ซ้าย: ช่วงวันที่ตรวจนับ + หลายใบ + สถานะ / สินค้า / คลังและสาขา / ผลต่าง (ทั้งหมด มีผลต่าง ขาด เกิน, ผลต่างขั้นต่ำ มูลค่า/%,
//         จัดกลุ่มตาม ใบตรวจนับ ตำแหน่ง กลุ่มสินค้า, ยอดนับแยกหน่วย) / เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป (รายการที่นับ ความแม่นยำ เกิน ขาด สุทธิ) + ตาราง / PDF / Excel — กดชื่อสินค้าเปิดบัญชีคุมสินค้า
//   backend: GET /im_stock_count/variance_report
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../sa/models/sa_company.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../widgets/im_master_kit.dart';
import '../widgets/im_report_kit.dart';
import '../widgets/im_stock_count_kit.dart';

class ImStockCountVarianceReportScreen extends StatefulWidget {
  const ImStockCountVarianceReportScreen({super.key});
  @override
  State<ImStockCountVarianceReportScreen> createState() => _State();
}

class _State extends State<ImStockCountVarianceReportScreen> {
  final _f = ImFilter();
  final _minValue = TextEditingController();
  final _minPct = TextEditingController();
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  DateTime _from = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _to = DateTime.now();
  final Set<String> _statuses = {'Posted', 'Submitted', 'Approved', 'Closed'};
  final Set<int> _countIds = {};
  List<Map<String, dynamic>> _counts = [];
  String _variance = 'diff'; // all / diff / short / over
  String _group = 'count'; // count / location / category
  bool _breakdown = true;

  List<Map<String, dynamic>> _rows = [];
  String _runCond = '';
  int _version = 0;

  @override
  void initState() {
    super.initState();
    _f.types.clear();
    _load();
  }

  @override
  void dispose() {
    _f.dispose();
    _minValue.dispose();
    _minPct.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      _userName = (await AuthService().getAuthHeader())['UserName'] ?? '';
      _company = await CompanyService().fetchCompany();
      await ImFilter.loadLookups();
      _counts = (await scFetchCounts(statuses: const ['Posted', 'Submitted', 'Approved', 'Closed']));
    } catch (ex) {
      _error = ex.toString();
    }
    if (mounted) setState(() => _loading = false);
  }

  Map<String, String> _params() => {
        if (_countIds.isNotEmpty) 'count_ids': _countIds.join(',') else ...{'date_from': arYmd.format(_from), 'date_to': arYmd.format(_to)},
        if (_statuses.isNotEmpty) 'statuses': _statuses.join(','),
        'variance': _variance,
        if ((double.tryParse(_minValue.text.trim()) ?? 0) > 0) 'min_value': _minValue.text.trim(),
        if ((double.tryParse(_minPct.text.trim()) ?? 0) > 0) 'min_pct': _minPct.text.trim(),
        ..._f.params(uom: false),
      };

  String _varName(String v, bool e) => switch (v) {
        'all' => e ? 'All lines' : 'ทั้งหมด',
        'short' => e ? 'Short' : 'ขาด',
        'over' => e ? 'Over' : 'เกิน',
        _ => e ? 'With variance' : 'มีผลต่าง',
      };

  Future<void> _generate() async {
    setState(() => _generating = true);
    try {
      final j = await imReportGet('im_stock_count/variance_report', _params());
      if (!mounted) return;
      final e = _isEnglish;
      setState(() {
        _rows = scList(j);
        _generated = true;
        _runCond = [
          if (_countIds.isNotEmpty)
            _counts.where((c) => _countIds.contains(c['id'])).map((c) => '${c['count_no']}').join(', ')
          else
            '${arDmy.format(_from)} - ${arDmy.format(_to)}',
          _varName(_variance, e),
          if (_minValue.text.trim().isNotEmpty) '${e ? 'value' : 'มูลค่า'} >= ${_minValue.text.trim()}',
          if (_minPct.text.trim().isNotEmpty) '% >= ${_minPct.text.trim()}',
          _f.label(e),
        ].where((s) => s.isNotEmpty).join('  |  ');
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex'), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Map<String, dynamic> _presetNow() => {
        ..._f.toPreset(),
        'st': _statuses.toList(),
        'var': _variance,
        'grp': _group,
        'bd': _breakdown,
        'mv': _minValue.text,
        'mp': _minPct.text,
      };

  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      _f.applyPreset(p);
      _statuses
        ..clear()
        ..addAll(((p['st'] as List?) ?? const ['Posted', 'Submitted', 'Approved', 'Closed']).map((x) => '$x'));
      _variance = '${p['var'] ?? 'diff'}';
      _group = '${p['grp'] ?? 'count'}';
      _breakdown = p['bd'] != false;
      _minValue.text = '${p['mv'] ?? ''}';
      _minPct.text = '${p['mp'] ?? ''}';
    });
    _generate();
  }

  Future<void> _pickCounts() async {
    final e = _isEnglish;
    final sel = {..._countIds};
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(e ? 'Count sheets' : 'ใบตรวจนับ'),
          content: SizedBox(
            width: 460,
            height: 420,
            child: ListView(children: [
              for (final c in _counts)
                CheckboxListTile(
                  dense: true,
                  value: sel.contains(c['id']),
                  onChanged: (v) => setD(() => v == true ? sel.add(c['id'] as int) : sel.remove(c['id'])),
                  title: Text('${c['count_no']} · ${scDmy(c['count_date'])} · ${c['warehouse_code']}', style: const TextStyle(fontSize: 13)),
                  subtitle: Text('${scStatusName('${c['status']}', e)} · ${scScopeText(c, e)}', style: const TextStyle(fontSize: 11.5)),
                ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => setD(sel.clear), child: Text(e ? 'Clear' : 'ล้าง')),
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: Text(e ? 'OK' : 'ตกลง')),
          ],
        ),
      ),
    );
    if (ok == true) {
      setState(() {
        _countIds
          ..clear()
          ..addAll(sel);
      });
    }
  }

  List<Widget> _filters(bool e) => [
        ReportFilterCard(no: 1, title: e ? 'Count sheets' : 'ใบตรวจนับ', color: ImKit.gDoc, children: [
          if (_countIds.isEmpty) ...[
            ReportLabel(e ? 'Count date from - to' : 'วันที่ตรวจนับ จาก - ถึง'),
            Row(children: [
              Expanded(child: ArDateField('', _from, (d) => setState(() => _from = d ?? _from))),
              const SizedBox(width: 6),
              Expanded(child: ArDateField('', _to, (d) => setState(() => _to = d ?? _to))),
            ]),
          ],
          ReportLabel(e ? 'Specific sheets' : 'เลือกใบ (หลายใบ)'),
          InkWell(
            onTap: _pickCounts,
            child: InputDecorator(
              decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 9)),
              child: Text(
                  _countIds.isEmpty
                      ? (e ? 'All sheets in the date range' : 'ทุกใบในช่วงวันที่')
                      : _counts.where((c) => _countIds.contains(c['id'])).map((c) => '${c['count_no']}').join(', '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12.5)),
            ),
          ),
          ReportLabel(e ? 'Status' : 'สถานะ'),
          Wrap(spacing: 4, runSpacing: 4, children: [
            for (final s in ['Posted', 'Submitted', 'Approved', 'Closed'])
              ReportChip(scStatusName(s, e), _statuses.contains(s), () => setState(() => _statuses.contains(s) ? _statuses.remove(s) : _statuses.add(s))),
          ]),
        ]),
        ImItemFilterCard(filter: _f, no: 2, isEnglish: e, onChanged: () => setState(() {})),
        ImWarehouseFilterCard(filter: _f, no: 3, isEnglish: e, showUom: false, onChanged: () => setState(() {})),
        ReportFilterCard(no: 4, title: e ? 'Variance' : 'ผลต่าง', color: ImKit.gMore, children: [
          ReportSeg<String>(
            value: _variance,
            options: [for (final v in ['all', 'diff', 'short', 'over']) (v, _varName(v, e))],
            onChanged: (v) => setState(() => _variance = v),
          ),
          ReportLabel(e ? 'Variance at least (value / % of system)' : 'ผลต่างตั้งแต่ (มูลค่า / % ของยอดระบบ)'),
          Row(children: [
            Expanded(child: _numBox(_minValue, e ? 'value' : 'มูลค่า')),
            const SizedBox(width: 6),
            Expanded(child: _numBox(_minPct, '%')),
          ]),
          ReportLabel(e ? 'Group by' : 'จัดกลุ่มตาม'),
          ReportSeg<String>(
            value: _group,
            options: [('count', e ? 'Count sheet' : 'ใบตรวจนับ'), ('location', e ? 'Location' : 'ตำแหน่ง'), ('category', e ? 'Category' : 'กลุ่มสินค้า')],
            onChanged: (v) => setState(() {
              _group = v;
              _version++;
            }),
          ),
          ReportCheck(e ? 'Show counts per unit' : 'แสดงยอดนับแยกหน่วย', _breakdown, (v) => setState(() {
                _breakdown = v;
                _version++;
              })),
        ]),
        ReportFilterCard(no: 5, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'im_stock_count_variance', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  Widget _numBox(TextEditingController c, String hint) => TextField(
        controller: c,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        style: const TextStyle(fontSize: 12.5),
        decoration: InputDecoration(
            hintText: hint, isDense: true, border: const OutlineInputBorder(), contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9)),
      );

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Count Variance Report' : 'รายงานผลต่างการตรวจนับ'));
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
    String key(Map<String, dynamic> r) => switch (_group) {
          'location' => '${r['warehouse_code']} / ${r['location_code'] ?? '-'}  ${scName(r, 'location_name', 'location_name_en', e)}',
          'category' => r['category_code'] == null ? (e ? '(no category)' : '(ไม่ระบุกลุ่ม)') : '${r['category_code']}  ${scName(r, 'category_name_th', 'category_name_en', e)}',
          _ => '${r['count_no']} · ${scDmy(r['count_date'])} · ${scWhName(r, e)}',
        };
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final r in _rows) {
      groups.putIfAbsent(key(r), () => []).add(r);
    }
    final rows = <ArRow>[];
    var counted = 0, matched = 0, overN = 0, shortN = 0;
    double over = 0, short = 0, countedValue = 0;
    for (final g in groups.entries) {
      double gv = 0;
      final detail = <ArRow>[];
      for (final r in g.value) {
        final c = scNumN(r['counted_qty']);
        final sys = scNum(r['system_qty']);
        final v = scNumN(r['variance_qty']);
        final val = scNum(r['variance_value']);
        final cost = scNum(r['unit_cost']);
        if (c != null) {
          counted++;
          countedValue += c * cost;
          if ((v ?? 0).abs() < 0.0000005) {
            matched++;
          } else if (v! > 0) {
            overN++;
            over += val;
          } else {
            shortN++;
            short += val;
          }
        }
        gv += val;
        final name = scItemName(r, e);
        final bd = _breakdown ? scList(r['uom_counts']).map((u) => '${scQty(u['qty'])} ${scUomName(u, e)}').join(' + ') : '';
        final tags = [
          if (r['is_added'] == true) e ? '[found]' : '[พบเพิ่ม]',
          if (r['first_counted_qty'] != null) '${e ? '[1st count' : '[นับครั้งแรก'} ${scQty(r['first_counted_qty'])}]',
        ].join(' ');
        detail.add(ArRow(ArRowKind.detail, [
          '${r['item_code']}  $name${tags.isEmpty ? '' : '  $tags'}',
          _group == 'location' ? '${r['count_no']}' : '${r['location_code'] ?? ''}',
          scLotSerial(r),
          scUomName(r, e),
          sys,
          c == null ? (e ? 'not counted' : 'ยังไม่นับ') : (bd.isEmpty ? c : '${scQty(c)} ($bd)'),
          v,
          v == null || sys == 0 ? null : v / sys * 100,
          r['unit_cost'] == null ? null : cost,
          c == null ? null : val,
        ], indent: 1, customerCode: '${r['item_id']}', customerName: '${r['item_code']}  $name', color: v != null && v < 0 ? ImKit.red : null));
      }
      rows.add(ArRow(ArRowKind.group, ['${g.key}  (${g.value.length})', '', '', '', null, null, null, null, null, gv]));
      rows.addAll(detail);
    }
    rows.add(ArRow(ArRowKind.total, [e ? 'Grand total' : 'รวมทั้งสิ้น', '', '', '', null, null, null, null, null, over + short]));
    final sheets = _rows.map((r) => r['count_id']).toSet().length;
    final net = over + short;
    final kpis = [
      ImKpi(e ? 'Lines counted' : 'รายการที่นับ', '$counted', e ? '$sheets count sheets' : '$sheets ใบตรวจนับ'),
      ImKpi(e ? 'Accuracy' : 'ความแม่นยำ', counted == 0 ? '-' : '${(matched * 100 / counted).toStringAsFixed(1)}%',
          e ? 'matching system $matched lines' : 'ตรงระบบ $matched รายการ'),
      ImKpi(e ? 'Over' : 'เกิน', scSigned(over), e ? '$overN lines' : '$overN รายการ'),
      ImKpi(e ? 'Short' : 'ขาด', scMoney(short), e ? '$shortN lines' : '$shortN รายการ', warn: shortN > 0),
      ImKpi(e ? 'Net variance' : 'ผลต่างสุทธิ', scSigned(net),
          countedValue == 0 ? '' : '${(net.abs() / countedValue * 100).toStringAsFixed(2)}% ${e ? 'of counted value' : 'ของมูลค่าที่นับ'}',
          warn: net < 0),
    ];
    return ArReportResult(
      key: const ValueKey('imcntvar'),
      kpis: kpis,
      cols: [
        ArCol(e ? 'Item' : 'รหัส / ชื่อสินค้า', 10),
        ArCol(_group == 'location' ? (e ? 'Count no.' : 'ใบตรวจนับ') : (e ? 'Location' : 'ตำแหน่ง'), 3),
        ArCol(e ? 'Lot / Serial' : 'ล็อต / Serial', 3.4),
        ArCol(e ? 'Unit' : 'หน่วย', 2.4),
        ArCol(e ? 'System' : 'ยอดระบบ', 2.8, fmt: ArFmt.qty, blankZero: false),
        ArCol(e ? 'Counted' : 'ยอดนับ', 3.4, fmt: ArFmt.qty, blankZero: false),
        ArCol(e ? 'Variance' : 'ผลต่าง', 2.8, fmt: ArFmt.qty),
        const ArCol('%', 2.2, fmt: ArFmt.pct),
        ArCol(e ? 'Unit cost' : 'ต้นทุน/หน่วย', 3, fmt: ArFmt.money),
        ArCol(e ? 'Variance value' : 'มูลค่าผลต่าง', 3.6, fmt: ArFmt.money),
      ],
      rows: rows,
      title: title,
      fileTh: 'รายงานผลต่างการตรวจนับ',
      fileEn: 'ImStockCountVariance',
      condition: _runCond,
      summary: e
          ? 'accuracy ${counted == 0 ? '-' : '${(matched * 100 / counted).toStringAsFixed(1)}%'} · over ${scMoney(over)} · short ${scMoney(short)} · net ${scMoney(net)}'
          : 'ความแม่นยำ ${counted == 0 ? '-' : '${(matched * 100 / counted).toStringAsFixed(1)}%'} · เกิน ${scMoney(over)} · ขาด ${scMoney(short)} · สุทธิ ${scMoney(net)}',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      landscape: true,
      canPrint: canPrint,
      canExport: canExport,
      emptyText: e ? 'No count lines match the conditions' : 'ไม่มีรายการตรวจนับตามเงื่อนไข',
      onCustomer: (id, name) {
        final i = int.tryParse(id);
        if (i != null) {
          showImStockCard(context,
              itemId: i, code: name.split('  ').first, name: name.split('  ').skip(1).join(' '),
              from: DateTime(_to.year, 1, 1), to: _to, warehouses: _f.warehouses, isEnglish: e);
        }
      },
    );
  }
}

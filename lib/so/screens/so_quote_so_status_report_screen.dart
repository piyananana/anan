// lib/so/screens/so_quote_so_status_report_screen.dart — สถานะใบเสนอราคา → ใบสั่งขาย → ส่งของ ระดับบรรทัด บนชุดรายงานกลาง
// (user 2026-12-04, project_so_redesign ข้อ 4-6 — มิเรอร์ po_pr_po_status_report_screen)
//   ซ้าย: ณ วันที่ + ช่วงวันที่ใบเสนอราคา · สถานะ/ความคืบหน้า · ลูกค้า (ตัวกรองมาตรฐาน AR รวมพนักงานขาย) · สินค้า · คลัง
//         (+ ใบสั่งขายที่ไม่มีใบเสนอราคา) · เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป (ใบเสนอราคา+มูลค่า อัตราปิดการขาย หมดอายุยังไม่สั่ง หมดอายุใน 7 วัน รอบเวลาเฉลี่ย) + ตาราง/PDF/Excel
//        จัดกลุ่มตามใบเสนอราคา · กดแถวเพื่อเปิดใบเสนอราคา/ใบสั่งขาย
//   + เหตุผลที่ไม่ได้งาน (ใบที่ปิดก่อนสั่งครบ): ตัวกรอง · แสดงที่หัวใบ · ตัวเลขสรุปมูลค่าที่ไม่ได้งาน + เหตุผลหลัก (user 2026-12-20)
//   backend: GET /quote_so_status_report
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../ar/widgets/ar_report_kit.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../im/widgets/im_report_kit.dart';
import '../../sa/models/sa_company.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../widgets/so_report_kit.dart';
import '../widgets/so_return_reason.dart';
import '../../im/models/im_uom.dart';

class QuoteSoStatusReportScreen extends StatefulWidget {
  const QuoteSoStatusReportScreen({super.key});
  @override
  State<QuoteSoStatusReportScreen> createState() => _State();
}

const _quoteStatuses = ['Draft', 'Submitted', 'Approved', 'PartiallyConverted', 'FullyConverted', 'Rejected', 'Closed', 'Void'];
const _progresses = ['not_ordered', 'expired', 'partial_order', 'waiting', 'partial_delivery', 'delivered', 'closed'];

class _State extends State<QuoteSoStatusReportScreen> {
  final _ar = ArFilter();
  final _im = ImFilter()..types.clear();
  final Set<int> _wh = {};
  final Set<String> _st = {};
  final Set<String> _pg = {};
  final Set<int> _lr = {}; // เหตุผลที่ไม่ได้งาน
  List<ReturnReason> _lost = [];
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  DateTime _asOf = DateTime.now();
  DateTime _from = DateTime(DateTime.now().year, DateTime.now().month - 1, 1);
  DateTime _to = DateTime.now();
  bool _withSo = true;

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
    _ar.dispose();
    _im.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      _userName = (await AuthService().getAuthHeader())['UserName'] ?? '';
      _company = await CompanyService().fetchCompany();
      await Future.wait([ArFilter.loadLookups(), ImFilter.loadLookups()]);
      try {
        _lost = await ReturnReasonService(SoReasonKind.lost).fetchAll();
      } catch (_) {}
    } catch (ex) {
      _error = ex.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _generate() async {
    setState(() => _generating = true);
    try {
      final j = await soGet('quote_so_status_report', {
        'as_of': arYmd.format(_asOf),
        'quote_date_from': arYmd.format(_from),
        'quote_date_to': arYmd.format(_to),
        if (_st.isNotEmpty) 'quote_statuses': _st.join(','),
        if (_pg.isNotEmpty) 'progress': _pg.join(','),
        ..._ar.params(),
        ..._im.params(branch: false, uom: false, warehouse: false),
        if (_wh.isNotEmpty) 'warehouse_ids': _wh.join(','),
        if (_withSo) 'include_so': '1',
        if (_lr.isNotEmpty) 'lost_reason_ids': _lr.join(','),
      });
      if (!mounted) return;
      final e = _isEnglish;
      setState(() {
        _rows = [for (final x in (j as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        _generated = true;
        _runCond = [
          '${e ? 'Quote date' : 'วันที่ใบเสนอราคา'} ${arDmy.format(_from)} - ${arDmy.format(_to)}',
          '${e ? 'as of' : 'ณ'} ${arDmy.format(_asOf)}',
          if (_st.isNotEmpty) '${e ? 'Status' : 'สถานะ'}: ${_st.map((s) => soStatusName(s, e)).join(', ')}',
          if (_pg.isNotEmpty) '${e ? 'Progress' : 'ความคืบหน้า'}: ${_pg.map((s) => soProgressName(s, e)).join(', ')}',
          if (_lr.isNotEmpty) '${e ? 'Lost reason' : 'เหตุผลที่ไม่ได้งาน'}: ${_lost.where((r) => _lr.contains(r.id)).map((r) => r.code).join(', ')}',
          _ar.label(e),
          _im.label(e, warehouse: false),
          PoWarehouseCard.label2(_wh, e),
          if (_withSo && _lr.isEmpty) e ? 'incl. SOs without quote' : 'รวมใบสั่งขายที่ไม่มีใบเสนอราคา',
        ].where((s) => s.isNotEmpty).join('  |  ');
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Map<String, dynamic> _presetNow() => {'ar': _ar.toPreset(), 'im': _im.toPreset(), 'wh': _wh.toList(), 'st': _st.toList(), 'pg': _pg.toList(), 'lr': _lr.toList(), 'so': _withSo};
  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      if (p['ar'] is Map) _ar.applyPreset(Map<String, dynamic>.from(p['ar'] as Map));
      if (p['im'] is Map) _im.applyPreset(Map<String, dynamic>.from(p['im'] as Map));
      _wh
        ..clear()
        ..addAll(((p['wh'] as List?) ?? const []).map((x) => (x as num).toInt()));
      _st
        ..clear()
        ..addAll(((p['st'] as List?) ?? const []).map((x) => '$x'));
      _pg
        ..clear()
        ..addAll(((p['pg'] as List?) ?? const []).map((x) => '$x'));
      _lr
        ..clear()
        ..addAll(((p['lr'] as List?) ?? const []).map((x) => (x as num).toInt()));
      _withSo = p['so'] != false;
    });
    _generate();
  }

  Widget _chips(bool e, Set<String> sel, List<String> keys, String Function(String, bool) name) => Wrap(spacing: 4, runSpacing: 4, children: [
        ReportChip(e ? 'All' : 'ทั้งหมด', sel.isEmpty, () => setState(sel.clear)),
        for (final k in keys)
          ReportChip(name(k, e), sel.contains(k), () => setState(() {
                sel.contains(k) ? sel.remove(k) : sel.add(k);
                if (sel.length == keys.length) sel.clear();
              })),
      ]);

  List<Widget> _filters(bool e) => [
        ArDateRangeCard(
            no: 1,
            isEnglish: e,
            label: e ? 'Quote date' : 'วันที่ใบเสนอราคา',
            from: _from,
            to: _to,
            onChanged: (a, b) => setState(() {
                  _from = a;
                  _to = b;
                })),
        ReportFilterCard(no: 2, title: e ? 'Status and progress' : 'สถานะและความคืบหน้า', color: ImKit.gDoc, children: [
          ReportLabel(e ? 'As of (orders, deliveries and expiry)' : 'ณ วันที่ (นับใบสั่ง/ใบส่ง และวันหมดอายุ)'),
          ArDateField('', _asOf, (d) => setState(() => _asOf = d ?? _asOf)),
          ReportLabel(e ? 'Quote status' : 'สถานะใบเสนอราคา'),
          _chips(e, _st, _quoteStatuses, soStatusName),
          ReportLabel(e ? 'Line progress' : 'ความคืบหน้าของบรรทัด'),
          _chips(e, _pg, _progresses, soProgressName),
          if (_lost.isNotEmpty) ...[
            ReportLabel(e ? 'Lost reason (quotes closed before fully ordered)' : 'เหตุผลที่ไม่ได้งาน (ใบที่ปิดก่อนสั่งครบ)'),
            Wrap(spacing: 4, runSpacing: 4, children: [
              ReportChip(e ? 'All' : 'ทั้งหมด', _lr.isEmpty, () => setState(_lr.clear)),
              for (final r in _lost)
                if (r.isActive || _lr.contains(r.id))
                  ReportChip(r.label(e), _lr.contains(r.id), () => setState(() => _lr.contains(r.id) ? _lr.remove(r.id) : _lr.add(r.id!))),
            ]),
          ],
        ]),
        ArFilterCard(filter: _ar, no: 3, isEnglish: e, onChanged: () => setState(() {}), salespersonLabel: e ? 'Salesperson of the document' : 'พนักงานขายของเอกสาร'),
        ImItemFilterCard(filter: _im, no: 4, isEnglish: e, onChanged: () => setState(() {}), showType: false, showCosting: false),
        PoWarehouseCard(no: 5, isEnglish: e, selected: _wh, onChanged: () => setState(() {}), extra: [
          ReportCheck(e ? 'Include SOs without a quote' : 'รวมใบสั่งขายที่ไม่มีใบเสนอราคา', _withSo, (v) => setState(() => _withSo = v)),
        ]),
        ReportFilterCard(no: 6, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'so_quote_so_status', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Quote / SO Status Report' : 'รายงานสถานะใบเสนอราคา / ใบสั่งขาย'));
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

  String _item(Map<String, dynamic> r, bool e) => '${r['item_code'] ?? ''}  ${e && '${r['item_name_en'] ?? ''}'.trim().isNotEmpty ? r['item_name_en'] : r['item_name'] ?? ''}';
  String _customer(Map<String, dynamic> r, bool e) => '${r['customer_code'] ?? ''} ${imName(r, 'customer_name_th', 'customer_name_en', e)}';

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final base = ArFilter.baseCurrency;
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final r in _rows) {
      groups.putIfAbsent(r['kind'] == 'SO' ? 'SO|${r['so_id']}' : 'Q|${r['quote_id']}', () => []).add(r);
    }
    final rows = <ArRow>[];
    final quotes = <dynamic>{}, expiredQ = <dynamic>{}, soonQ = <dynamic>{};
    double quoteV = 0, orderedV = 0, expiredV = 0, soonV = 0, lostV = 0;
    final lostQ = <dynamic>{};
    final lostBy = <String, double>{}; // เหตุผล -> มูลค่าที่ไม่ได้งาน
    final cycles = <int>[];
    for (final g in groups.entries) {
      final f = g.value.first;
      final isSo = f['kind'] == 'SO';
      if (isSo) {
        rows.add(ArRow(ArRowKind.group, [
          '${e ? 'SO without quote' : 'ใบสั่งขายไม่มีใบเสนอราคา'} ${f['so_docs']} · ${_customer(f, e)} · ${arDate(f['first_so_date'])} · ${soStatusName('${f['status']}', e)}',
          null, null, '', null, '', '', null, '',
        ]));
      } else {
        quotes.add(f['quote_id']);
        final appr = '${f['approver_names'] ?? ''}';
        final exp = g.value.any((r) => r['expired'] == true);
        rows.add(ArRow(ArRowKind.group, [
          [
            '${f['quote_doc_no']}',
            arDate(f['quote_doc_date']),
            _customer(f, e),
            if ('${f['prepared_by_name'] ?? ''}'.isNotEmpty) '${e ? 'by' : 'จัดทำ'} ${f['prepared_by_name']}',
            if ('${f['salesperson_names'] ?? ''}'.isNotEmpty) '${f['salesperson_names']}'.split(', ').first,
            if (f['valid_until_date'] != null) '${e ? 'valid until' : 'ใช้ได้ถึง'} ${arDate(f['valid_until_date'])}${exp ? (e ? ' (expired)' : ' (หมดอายุ)') : ''}',
            soStatusName('${f['status']}', e),
            if (f['lost_reason_code'] != null) '${e ? 'lost' : 'ไม่ได้งาน'}: ${f['lost_reason_code']} ${e && '${f['lost_reason_name_en'] ?? ''}'.isNotEmpty ? f['lost_reason_name_en'] : f['lost_reason_name_th'] ?? ''}',
            if (f['approved_date'] != null) '${e ? 'approved' : 'อนุมัติ'} ${arDate(f['approved_date'])}${appr.isEmpty ? '' : ' ${e ? 'by' : 'โดย'} $appr'}',
          ].join(' · '),
          null, null, '', null, '', '', g.value.fold<double>(0, (s, r) => s + arNum(r['quote_value_lc'])), '',
        ], color: exp ? ImKit.red : null));
      }
      for (final r in g.value) {
        final p = '${r['progress']}';
        final cd = (r['cycle_days'] as num?)?.toInt();
        final ein = (r['expires_in_days'] as num?)?.toInt();
        if (!isSo) {
          final qv = arNum(r['quote_value_lc']);
          if (!['Draft', 'Void', 'Deleted', 'Rejected'].contains(r['status'])) {
            quoteV += qv;
            orderedV += arNum(r['ordered_value_lc']);
          }
          if (cd != null) cycles.add(cd);
          final quoted = arNum(r['qty_quoted']);
          final openShare = quoted > 0 ? ((quoted - arNum(r['qty_ordered'])) / quoted).clamp(0, 1) : 0;
          if (r['expired'] == true && p != 'closed') {
            expiredQ.add(r['quote_id']);
            expiredV += qv * openShare;
          }
          if (p == 'closed' && openShare > 0) {
            lostQ.add(r['quote_id']);
            lostV += qv * openShare;
            final code = '${r['lost_reason_code'] ?? (e ? '(no reason)' : '(ไม่ระบุ)')}';
            lostBy[code] = (lostBy[code] ?? 0) + qv * openShare;
          }
          if (ein != null && ein <= 7) {
            soonQ.add(r['quote_id']);
            soonV += qv * openShare;
          }
        }
        final pct = arNum(r['qty_ordered']) > 0 ? (arNum(r['qty_delivered']) / arNum(r['qty_ordered']) * 100).round() : 0;
        final prog = switch (p) {
          'partial_delivery' => '${soProgressName(p, e)} $pct%',
          'not_ordered' || 'partial_order' => '${soProgressName(p, e)}${ein != null ? ' · ${e ? 'expires in' : 'หมดอายุใน'} $ein ${e ? 'd' : 'วัน'}' : ''}',
          _ => soProgressName(p, e),
        };
        rows.add(ArRow(ArRowKind.detail, [
          _item(r, e),
          r['qty_quoted'] == null ? null : arNum(r['qty_quoted']),
          arNum(r['qty_ordered']),
          isSo ? '' : '${r['so_docs'] ?? ''}',
          arNum(r['qty_delivered']),
          uomNameOf(r, e),
          prog,
          isSo ? arNum(r['ordered_value_lc']) : arNum(r['quote_value_lc']),
          cd == null ? '' : '$cd ${e ? 'd' : 'วัน'}',
        ],
            indent: 1,
            customerCode: isSo ? 'SO:${r['so_id']}' : 'QUOTE:${r['quote_id']}',
            customerName: isSo ? '${r['so_docs']}' : '${r['quote_doc_no']}',
            color: p == 'expired' ? ImKit.red : (p == 'not_ordered' || p == 'partial_order' ? ImKit.amber : (p == 'delivered' ? ImKit.ok : null))));
      }
    }
    final win = quoteV > 0 ? orderedV / quoteV * 100 : null;
    final avgCycle = cycles.isEmpty ? null : cycles.reduce((a, b) => a + b) / cycles.length;
    final top = lostBy.entries.isEmpty ? null : lostBy.entries.reduce((a, b) => b.value > a.value ? b : a);
    final kpis = [
      ImKpi(e ? 'Quotes in range' : 'ใบเสนอราคาในช่วง', '${quotes.length}', '${e ? 'value' : 'มูลค่า'} ${arMoney.format(quoteV)} $base'),
      ImKpi(e ? 'Win rate' : 'อัตราปิดการขาย', win == null ? '-' : '${win.toStringAsFixed(0)}%', e ? 'by value ordered' : 'ตามมูลค่าที่ออกใบสั่งขาย'),
      ImKpi(e ? 'Expired, not ordered' : 'หมดอายุยังไม่สั่ง', e ? '${expiredQ.length} quotes' : '${expiredQ.length} ใบ', '${arMoney.format(expiredV)} $base', warn: expiredQ.isNotEmpty),
      ImKpi(e ? 'Expiring in 7 days' : 'หมดอายุใน 7 วัน', e ? '${soonQ.length} quotes' : '${soonQ.length} ใบ', '${arMoney.format(soonV)} $base · ${e ? 'follow up' : 'ควรติดตามลูกค้า'}', warn: soonQ.isNotEmpty),
      ImKpi(e ? 'Not won (closed)' : 'ไม่ได้งาน (ปิดก่อนสั่งครบ)', e ? '${lostQ.length} quotes' : '${lostQ.length} ใบ',
          '${arMoney.format(lostV)} $base${top == null ? '' : ' · ${e ? 'top' : 'หลัก'} ${top.key} ${lostV > 0 ? (top.value / lostV * 100).toStringAsFixed(0) : 0}%'}',
          warn: lostQ.isNotEmpty),
      ImKpi(e ? 'Average quote -> SO' : 'รอบเวลาเฉลี่ย ใบเสนอ -> สั่งขาย', avgCycle == null ? '-' : '${avgCycle.toStringAsFixed(1)} ${e ? 'days' : 'วัน'}', e ? 'approval to first SO' : 'วันอนุมัติ ถึงใบสั่งขายแรก'),
    ];
    return ArReportResult(
      key: const ValueKey('soquotestatus'),
      kpis: kpis,
      cols: [
        ArCol(e ? 'Item' : 'สินค้า', 9),
        ArCol(e ? 'Quoted' : 'เสนอ', 2.3, fmt: ArFmt.qty),
        ArCol(e ? 'Ordered' : 'สั่งแล้ว', 2.3, fmt: ArFmt.qty),
        ArCol(e ? 'SO' : 'ใบสั่งขาย', 4.5),
        ArCol(e ? 'Delivered' : 'ส่งแล้ว', 2.3, fmt: ArFmt.qty),
        ArCol(e ? 'Unit' : 'หน่วย', 2),
        ArCol(e ? 'Progress' : 'ความคืบหน้า', 5.5),
        ArCol('${e ? 'Value' : 'มูลค่า'} $base', 3.4, fmt: ArFmt.money),
        ArCol(e ? 'Quote -> SO' : 'เสนอ -> สั่ง', 2.4),
      ],
      rows: rows,
      title: title,
      fileTh: 'สถานะใบเสนอราคา_ใบสั่งขาย',
      fileEn: 'QuoteSoStatus',
      condition: _runCond,
      summary: e
          ? '${quotes.length} quotes · win rate ${win == null ? '-' : '${win.toStringAsFixed(0)}%'} · ${expiredQ.length} expired'
          : 'ใบเสนอราคา ${quotes.length} ใบ · ปิดการขาย ${win == null ? '-' : '${win.toStringAsFixed(0)}%'} · หมดอายุ ${expiredQ.length} ใบ',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      emptyText: e ? 'No documents in this range' : 'ไม่มีเอกสารในช่วงนี้',
      onCustomer: (code, name) {
        final kind = code.startsWith('QUOTE:') ? 'QUOTE' : 'SO';
        final id = int.tryParse(code.substring(code.indexOf(':') + 1));
        if (id != null) showSoDocView(context, kind: kind, id: id, docNo: name, isEnglish: e);
      },
    );
  }
}

// lib/im/screens/im_transaction_report_screen.dart — รายงานเอกสาร IM บนชุดรายงานกลาง (user 2026-12-02, project_im_redesign_parts ส่วนที่ 1)
//   ซ้าย: ช่วงวันที่ / เอกสาร (ประเภท สถานะ คู่ค้า) / คลังและสาขาของเอกสาร / การแสดงผล / เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป (เอกสาร มูลค่ารับเข้า มูลค่าจ่ายออก ร่างค้าง) + ตารางจัดกลุ่มตามประเภทเอกสาร (แสดงบรรทัดสินค้าได้) / PDF / Excel
//   backend: GET /im_transaction_report (+ warehouse_ids, branch_ids, party — 2026-12-02)
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../sa/models/sa_company.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../widgets/im_doc_type_filter.dart';
import '../widgets/im_master_kit.dart';
import '../widgets/im_report_kit.dart';

import '../models/im_uom.dart';
class ImTransactionReportScreen extends StatefulWidget {
  const ImTransactionReportScreen({super.key});
  @override
  State<ImTransactionReportScreen> createState() => _State();
}

class _State extends State<ImTransactionReportScreen> {
  final _f = ImFilter();
  final _party = TextEditingController();
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  late DateTime _from = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _to = DateTime.now();
  final Set<String> _groups = {};
  final Set<String> _statuses = {'Posted', 'Received', 'Delivered'};
  bool _showLines = false;

  List<Map<String, dynamic>> _rows = [];
  int _drafts = 0;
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
    _party.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      _userName = (await AuthService().getAuthHeader())['UserName'] ?? '';
      _company = await CompanyService().fetchCompany();
      await ImFilter.loadLookups();
    } catch (ex) {
      _error = ex.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _generate() async {
    final e = _isEnglish;
    if (_statuses.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'Choose at least one status' : 'กรุณาเลือกสถานะอย่างน้อย 1 สถานะ'), backgroundColor: Colors.red));
      return;
    }
    setState(() => _generating = true);
    try {
      final range = {'date_from': arYmd.format(_from), 'date_to': arYmd.format(_to)};
      final j = await imReportGet('im_transaction_report', {
        ...range,
        ..._f.params(items: false, uom: false),
        if (_groups.isNotEmpty) 'sys_doc_types': imDocTypesParam(_groups),
        'statuses': _statuses.join(','),
        if (_party.text.trim().isNotEmpty) 'party': _party.text.trim(),
      });
      final d = await imPendingDrafts({...range, ..._f.params(uom: false, items: false)});
      if (!mounted) return;
      setState(() {
        _rows = [for (final x in (j as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        _drafts = d;
        _generated = true;
        _runCond = [
          '${arDmy.format(_from)} - ${arDmy.format(_to)}',
          if (_groups.isNotEmpty) _groups.map((g) => imDocGroupName(g, e)).join(', '),
          _statuses.map((s) => imStatusName(s, e)).join(', '),
          if (_party.text.trim().isNotEmpty) '${e ? 'Party' : 'คู่ค้า'}: ${_party.text.trim()}',
          _f.label(e, items: false),
        ].where((s) => s.isNotEmpty).join('  |  ');
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Map<String, dynamic> _presetNow() => {..._f.toPreset(), 'g': _groups.toList(), 'st': _statuses.toList(), 'lines': _showLines, 'party': _party.text};
  void _applyPreset(Map<String, dynamic> p) {
    void set(Set<String> s, String k, List<String> d) => s
      ..clear()
      ..addAll(((p[k] as List?) ?? d).map((x) => '$x'));
    setState(() {
      _f.applyPreset(p);
      set(_groups, 'g', const []);
      set(_statuses, 'st', const ['Posted', 'Received', 'Delivered']);
      _showLines = p['lines'] == true;
      _party.text = '${p['party'] ?? ''}';
    });
    _generate();
  }

  List<Widget> _filters(bool e) => [
        ArDateRangeCard(no: 1, isEnglish: e, label: e ? 'Document date' : 'ช่วงวันที่เอกสาร', from: _from, to: _to, onChanged: (a, b) => setState(() {
              _from = a;
              _to = b;
            })),
        ReportFilterCard(no: 2, title: e ? 'Documents' : 'เอกสาร', color: ImKit.gDoc, children: [
          ImDocTypeChips(isEnglish: e, groups: _groups, statuses: _statuses, showOpening: false, statusOptions: const ['Posted', 'Received', 'Delivered', 'Draft', 'Void', 'Deleted'], onChanged: () => setState(() {})),
          ReportLabel(e ? 'Vendor / customer (code or name)' : 'ผู้ขาย / ลูกค้า (รหัสหรือชื่อ)'),
          TextField(
            controller: _party,
            style: const TextStyle(fontSize: 12.5),
            decoration: InputDecoration(isDense: true, hintText: e ? 'All parties' : 'ทุกผู้ขาย/ลูกค้า', border: const OutlineInputBorder(), contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9)),
          ),
        ]),
        ImWarehouseFilterCard(filter: _f, no: 3, isEnglish: e, showUom: false, branchLabel: e ? 'Branch of the document (your branches)' : 'สาขาของเอกสาร (เฉพาะที่มีสิทธิ์)', onChanged: () => setState(() {})),
        ReportFilterCard(no: 4, title: e ? 'Display' : 'การแสดงผล', color: ImKit.gMore, children: [
          ReportCheck(e ? 'Show item lines' : 'แสดงบรรทัดสินค้า', _showLines, (v) => setState(() {
                _showLines = v;
                _version++;
              })),
        ]),
        ReportFilterCard(no: 5, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'im_tx', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'IM Document Report' : 'รายงานเอกสาร IM'));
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
    const order = ['RECEIVE', 'ISSUE', 'WITHDRAW', 'TRANSFER', 'ADJUST', 'OTHER'];
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final r in _rows) {
      groups.putIfAbsent(imDocGroupOf('${r['sys_doc_type']}'), () => []).add(r);
    }
    final rows = <ArRow>[];
    double inV = 0, outV = 0;
    for (final g in order.where(groups.containsKey)) {
      final l = groups[g]!;
      final gv = l.fold(0.0, (s, r) => s + arNum(r['total_value_lc']).abs());
      rows.add(ArRow(ArRowKind.group, ['${g == 'OTHER' ? (e ? 'Other' : 'อื่นๆ') : imDocGroupName(g, e)}  (${l.length})', '', '', '', null, null, gv, '']));
      for (final r in l) {
        final v = arNum(r['total_value_lc']).abs();
        if (g == 'RECEIVE') inV += v;
        if (g == 'ISSUE' || g == 'WITHDRAW') outV += v;
        final lines = [for (final x in (r['lines'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        rows.add(ArRow(ArRowKind.detail, [
          '${arDate(r['doc_date'])}  ${r['doc_no']}',
          imDocName(r, e),
          '${r['warehouse_code'] ?? ''}${r['to_warehouse_code'] != null ? ' > ${r['to_warehouse_code']}' : ''}',
          [r['vendor_code'] ?? r['customer_code'], r['vendor_name_th'] ?? r['customer_name_th']].whereType<Object>().join(' '),
          lines.length,
          arNum(r['total_qty']).abs(),
          v,
          imStatusName('${r['status']}', e),
        ], indent: 1, color: r['status'] == 'Void' ? ImKit.red : (r['status'] == 'Draft' ? ImKit.amber : null)));
        if (_showLines) {
          for (final x in lines) {
            rows.add(ArRow(ArRowKind.detail, [
              '${x['item_code'] ?? ''}  ${imName(x, 'item_name_th', 'item_name_en', e)}',
              x['is_free'] == true ? (e ? 'free' : 'ของแถม') : '',
              '${x['location_code'] ?? ''}${x['to_location_code'] != null ? ' > ${x['to_location_code']}' : ''}',
              [if (x['lot_no'] != null) '${e ? 'lot' : 'ล็อต'} ${x['lot_no']}', if (x['serial_no'] != null) 'S/N ${x['serial_no']}'].join(' '),
              null,
              arNum(x['qty']).abs(),
              arNum(x['total_value_lc']).abs(),
              uomNameOf(x, e),
            ], indent: 2, color: ImKit.ink2));
          }
        }
      }
    }
    rows.add(ArRow(ArRowKind.total, [e ? 'Grand total (${_rows.length} documents)' : 'รวมทั้งสิ้น (${_rows.length} เอกสาร)', '', '', '', null, null, null, '']));
    String cnt(String g) => '${groups[g]?.length ?? 0}';
    final kpis = [
      ImKpi(e ? 'Documents' : 'เอกสาร', '${_rows.length}',
          e ? 'in ${cnt('RECEIVE')} · out ${cnt('ISSUE')} · other ${_rows.length - (groups['RECEIVE']?.length ?? 0) - (groups['ISSUE']?.length ?? 0)}' : 'รับ ${cnt('RECEIVE')} · จ่าย ${cnt('ISSUE')} · อื่นๆ ${_rows.length - (groups['RECEIVE']?.length ?? 0) - (groups['ISSUE']?.length ?? 0)}'),
      ImKpi(e ? 'Receipts value' : 'มูลค่ารับเข้า', arMoney.format(inV), ''),
      ImKpi(e ? 'Issues value (cost)' : 'มูลค่าจ่ายออก (ต้นทุน)', arMoney.format(outV), e ? 'issues + withdrawals' : 'จ่าย + เบิก'),
      ImKpi(e ? 'Draft IM documents' : 'ร่างค้าง', '$_drafts', e ? 'not in these figures' : 'ไม่อยู่ในยอด', warn: _drafts > 0 && !_statuses.contains('Draft'), onTap: () => setState(() {
            _statuses
              ..clear()
              ..add('Draft');
            _generate();
          })),
    ];
    return ArReportResult(
      key: const ValueKey('imtx'),
      kpis: kpis,
      cols: [
        ArCol(e ? 'Date · doc no.' : 'วันที่ · เลขที่', 8),
        ArCol(e ? 'Type' : 'ประเภท', 4.5),
        ArCol(e ? 'Warehouse' : 'คลัง', 3.4),
        ArCol(e ? 'Party / lot' : 'คู่ค้า / ล็อต', 7),
        ArCol(e ? 'Lines' : 'รายการ', 2, fmt: ArFmt.int),
        ArCol(e ? 'Qty' : 'จำนวน', 3, fmt: ArFmt.qty),
        ArCol(e ? 'Value' : 'มูลค่า', 4, fmt: ArFmt.money),
        ArCol(e ? 'Status / unit' : 'สถานะ / หน่วย', 3.4),
      ],
      rows: rows,
      title: title,
      fileTh: 'รายงานเอกสาร IM',
      fileEn: 'ImDocuments',
      condition: _runCond,
      summary: e ? '${_rows.length} documents · in ${arMoney.format(inV)} · out ${arMoney.format(outV)}' : '${_rows.length} เอกสาร · รับ ${arMoney.format(inV)} · จ่าย ${arMoney.format(outV)}',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      emptyText: e ? 'No documents in this period' : 'ไม่มีเอกสารในช่วงนี้',
    );
  }
}

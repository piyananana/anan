// lib/im/screens/im_item_transaction_report_screen.dart — ความเคลื่อนไหวรายสินค้า บนชุดรายงานกลาง (user 2026-12-02, project_im_redesign_parts ส่วนที่ 1)
//   ซ้าย: ช่วงวันที่ / สินค้า / ประเภทเอกสาร + สถานะ + จัดกลุ่ม / คลังและสาขา (สาขาของเอกสาร) + หน่วย / เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป (รายการ จำนวนรับ จำนวนจ่าย ของแถม) + ตารางจัดกลุ่ม / PDF / Excel
//   backend: GET /im_item_transaction_report — รวมยอดยกมาที่นำเข้า (ประเภท OB) เมื่อเลือกผ่านรายการ (แก้ 2026-12-02)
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
class ImItemTransactionReportScreen extends StatefulWidget {
  const ImItemTransactionReportScreen({super.key});
  @override
  State<ImItemTransactionReportScreen> createState() => _State();
}

class _State extends State<ImItemTransactionReportScreen> {
  final _f = ImFilter();
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  late DateTime _from = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _to = DateTime.now();
  final Set<String> _groups = {};
  final Set<String> _statuses = {'Posted', 'Received', 'Delivered', 'Void'};
  String _groupBy = 'item'; // item / doc_type / warehouse / party
  String _uom = 'base'; // base / report / doc

  List<Map<String, dynamic>> _rows = [];
  int _drafts = 0;
  String _runCond = '';
  int _version = 0;

  @override
  void initState() {
    super.initState();
    _f.types.clear(); // รายงานบรรทัดเอกสาร: ทุกประเภทสินค้า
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
      final j = await imReportGet('im_item_transaction_report', {
        ...range,
        ..._f.params(uom: false),
        if (_uom != 'base') 'uom_mode': _uom,
        if (_groups.isNotEmpty) 'sys_doc_types': imDocTypesParam(_groups),
        'statuses': _statuses.join(','),
        'sort': switch (_groupBy) { 'doc_type' => 'doc_type', 'warehouse' => 'warehouse', 'party' => 'party_code', _ => 'item_code' },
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
          _f.label(e),
        ].where((s) => s.isNotEmpty).join('  |  ');
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Map<String, dynamic> _presetNow() => {..._f.toPreset(), 'g': _groups.toList(), 'st': _statuses.toList(), 'by': _groupBy, 'u': _uom};
  void _applyPreset(Map<String, dynamic> p) {
    void set(Set<String> s, String k, List<String> d) => s
      ..clear()
      ..addAll(((p[k] as List?) ?? d).map((x) => '$x'));
    setState(() {
      _f.applyPreset(p);
      set(_groups, 'g', const []);
      set(_statuses, 'st', const ['Posted', 'Received', 'Delivered', 'Void']);
      _groupBy = '${p['by'] ?? 'item'}';
      _uom = '${p['u'] ?? 'base'}';
    });
    _generate();
  }

  List<Widget> _filters(bool e) => [
        ArDateRangeCard(no: 1, isEnglish: e, label: e ? 'Document date' : 'ช่วงวันที่เอกสาร', from: _from, to: _to, onChanged: (a, b) => setState(() {
              _from = a;
              _to = b;
            })),
        ImItemFilterCard(filter: _f, no: 2, isEnglish: e, onChanged: () => setState(() {})),
        ReportFilterCard(no: 3, title: e ? 'Documents' : 'เอกสาร', color: ImKit.gDoc, children: [
          ImDocTypeChips(isEnglish: e, groups: _groups, statuses: _statuses, onChanged: () => setState(() {})),
          ReportLabel(e ? 'Group by' : 'จัดกลุ่มตาม'),
          ReportSeg<String>(
              options: [('item', e ? 'Item' : 'สินค้า'), ('doc_type', e ? 'Doc type' : 'ประเภท'), ('warehouse', e ? 'Warehouse' : 'คลัง'), ('party', e ? 'Party' : 'คู่ค้า')],
              value: _groupBy,
              onChanged: (v) => setState(() => _groupBy = v)),
        ]),
        ImWarehouseFilterCard(filter: _f, no: 4, isEnglish: e, showUom: false, branchLabel: e ? 'Branch of the document (your branches)' : 'สาขาของเอกสาร (เฉพาะที่มีสิทธิ์)', onChanged: () => setState(() {})),
        ReportFilterCard(no: 5, title: e ? 'Unit shown' : 'หน่วยที่แสดง', color: ImKit.gMore, children: [
          ReportSeg<String>(
              options: [('base', e ? 'Base' : 'หน่วยหลัก'), ('report', e ? 'Report' : 'หน่วยรายงาน'), ('doc', e ? 'As entered' : 'ตามเอกสาร')], value: _uom, onChanged: (v) => setState(() => _uom = v)),
        ]),
        ReportFilterCard(no: 6, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'im_item_tx', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Item Movement Report' : 'รายงานความเคลื่อนไหวรายสินค้า'));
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

  String _key(Map<String, dynamic> r, bool e) => switch (_groupBy) {
        'doc_type' => imDocGroupName(imDocGroupOf('${r['sys_doc_type']}'), e),
        'warehouse' => '${r['warehouse_code'] ?? ''}',
        'party' => r['party_code'] == null ? (e ? '(no party)' : '(ไม่มีคู่ค้า)') : '${r['party_code']}  ${r['party_name'] ?? ''}',
        _ => '${r['item_code']}  ${imName(r, 'item_name_th', 'item_name_en', e)}',
      };

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final r in _rows) {
      groups.putIfAbsent(_key(r, e), () => []).add(r);
    }
    final rows = <ArRow>[];
    double inQ = 0, outQ = 0, inV = 0, outV = 0;
    var free = 0;
    for (final g in groups.entries) {
      final f = g.value.first;
      final gq = g.value.fold(0.0, (s, r) => s + arNum(r['qty']));
      final gv = g.value.fold(0.0, (s, r) => s + arNum(r['total_value_lc']));
      rows.add(ArRow(ArRowKind.group, ['${g.key}  (${g.value.length})', '', '', '', _groupBy == 'item' ? gq : null, _groupBy == 'item' ? uomNameOf(f, e) : '', null, gv],
          customerCode: _groupBy == 'item' ? '${f['item_id']}' : null, customerName: _groupBy == 'item' ? g.key : null));
      for (final r in g.value) {
        final q = arNum(r['qty']), v = arNum(r['total_value_lc']);
        if (q > 0) {
          inQ += q;
          inV += v;
        } else {
          outQ += -q;
          outV += -v;
        }
        if (r['is_free'] == true) free++;
        rows.add(ArRow(ArRowKind.detail, [
          [
            '${arDate(r['doc_date'])}  ${r['doc_no']}',
            if (_groupBy != 'item') '${r['item_code']}',
            if (r['is_free'] == true) e ? '(free)' : '(ของแถม)',
          ].join('  '),
          imDocName(r, e),
          '${r['warehouse_code'] ?? ''}${r['to_warehouse_code'] != null ? ' > ${r['to_warehouse_code']}' : ''}${r['location_code'] != null ? ' / ${r['location_code']}' : ''}',
          '${r['party_name'] ?? ''}',
          q,
          uomNameOf(r, e),
          arNum(r['unit_cost']),
          v,
        ], indent: 1, color: r['is_reversal'] == true ? ImKit.red : (r['sys_doc_type'] == 'OB' ? ImKit.blue : (r['status'] == 'Draft' ? ImKit.amber : null))));
      }
    }
    rows.add(ArRow(ArRowKind.total, [e ? 'Grand total (${_rows.length} lines)' : 'รวมทั้งสิ้น (${_rows.length} รายการ)', '', '', '', null, '', null, inV - outV]));
    final kpis = [
      ImKpi(e ? 'Lines' : 'รายการ', '${_rows.length}', e ? 'from ${{for (final r in _rows) r['doc_no']}.length} documents' : 'จาก ${{for (final r in _rows) r['doc_no']}.length} เอกสาร'),
      ImKpi(e ? 'Quantity in' : 'จำนวนรับ', imQty(inQ), '${e ? 'value' : 'มูลค่า'} ${arMoney.format(inV)}'),
      ImKpi(e ? 'Quantity out' : 'จำนวนจ่าย', imQty(outQ), '${e ? 'value' : 'มูลค่า'} ${arMoney.format(outV)}'),
      ImKpi(e ? 'Free goods' : 'ของแถม', '$free', e ? 'lines' : 'บรรทัด'),
      ImKpi(e ? 'Draft IM documents' : 'เอกสารร่างค้าง', '$_drafts', e ? 'in this period' : 'ในช่วงนี้', warn: _drafts > 0 && !_statuses.contains('Draft')),
    ];
    return ArReportResult(
      key: const ValueKey('imitx'),
      kpis: kpis,
      cols: [
        ArCol(e ? 'Group / date · doc no.' : 'กลุ่ม / วันที่ · เลขที่', 10),
        ArCol(e ? 'Type' : 'ประเภท', 4.4),
        ArCol(e ? 'Warehouse / location' : 'คลัง / ตำแหน่ง', 4.4),
        ArCol(e ? 'Party' : 'คู่ค้า', 5),
        ArCol(e ? 'Qty' : 'จำนวน', 3, fmt: ArFmt.qty),
        ArCol(e ? 'Unit' : 'หน่วย', 2),
        ArCol(e ? 'Unit cost' : 'ต้นทุน/หน่วย', 3.2, fmt: ArFmt.money),
        ArCol(e ? 'Value' : 'มูลค่า', 3.8, fmt: ArFmt.money),
      ],
      rows: rows,
      title: title,
      fileTh: 'ความเคลื่อนไหวรายสินค้า',
      fileEn: 'ImItemMovements',
      condition: _runCond,
      summary: e ? '${_rows.length} lines · in ${imQty(inQ)} · out ${imQty(outQ)}' : '${_rows.length} รายการ · รับ ${imQty(inQ)} · จ่าย ${imQty(outQ)}',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      emptyText: e ? 'No lines in this period' : 'ไม่มีรายการในช่วงนี้',
      onCustomer: (id, name) {
        final i = int.tryParse(id);
        if (i != null) {
          showImStockCard(context, itemId: i, code: name.split('  ').first, name: name.split('  ').skip(1).join(' '), from: _from, to: _to, warehouses: _f.warehouses, isEnglish: e);
        }
      },
    );
  }
}

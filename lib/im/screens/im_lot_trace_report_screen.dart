// lib/im/screens/im_lot_trace_report_screen.dart — ติดตามล็อต / ซีเรียล บนชุดรายงานกลาง
// lot/serial ขั้นที่ 4 (user 2026-12-05 — project_lot_serial_help_design ข้อ 6ก)
//   ซ้าย: ค้นหา (ล็อต / ล็อตผู้ขาย / ซีเรียล)
//   ขวา: ต่อล็อต/ซีเรียล — ทุกเอกสารที่เคลื่อนไหว (รับจากผู้ขายใด ส่งให้ลูกค้าใด โอน เบิก) + ยอดสะสม
//        + ผ่านใบสั่งผลิต: ถูกใช้ผลิตเป็นล็อตใด (ไปข้างหน้า) / ผลิตจากวัตถุดิบล็อตใด (ย้อนกลับ) — ใช้ตอนเรียกคืนสินค้า
//   backend: GET /im_lot_trace_report
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../sa/models/sa_company.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../../utils/date_utils.dart';
import '../widgets/im_master_kit.dart';
import '../widgets/im_report_kit.dart';

class ImLotTraceReportScreen extends StatefulWidget {
  const ImLotTraceReportScreen({super.key});
  @override
  State<ImLotTraceReportScreen> createState() => _State();
}

final _qtyFmt = NumberFormat('#,##0.######', 'en_US');
String _q(double v) => _qtyFmt.format(v);

class _State extends State<ImLotTraceReportScreen> {
  final _search = TextEditingController();
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;
  bool _serialMode = false;

  Map<String, dynamic> _data = const {};
  String _runCond = '';
  int _version = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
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
    final q = _search.text.trim();
    if (q.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'Enter a lot or serial number' : 'กรุณาระบุเลขล็อตหรือซีเรียล')));
      return;
    }
    setState(() => _generating = true);
    try {
      final j = await imReportGet('im_lot_trace_report', {_serialMode ? 'serial_no' : 'lot_no': q});
      if (!mounted) return;
      setState(() {
        _data = Map<String, dynamic>.from(j as Map);
        _generated = true;
        _runCond = '${_serialMode ? (e ? 'Serial' : 'ซีเรียล') : (e ? 'Lot' : 'ล็อต')} $q';
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  List<Widget> _filters(bool e) => [
        ReportFilterCard(no: 1, title: e ? 'Find' : 'ค้นหา', color: ImKit.gDoc, children: [
          ReportCheck(e ? 'Lot (our lot or vendor lot)' : 'ล็อต (ล็อตของเรา หรือล็อตผู้ขาย)', !_serialMode, (v) => setState(() => _serialMode = !v)),
          ReportCheck(e ? 'Serial number' : 'ซีเรียล', _serialMode, (v) => setState(() => _serialMode = v)),
          const SizedBox(height: 6),
          TextField(
            controller: _search,
            onSubmitted: (_) => _generate(),
            style: const TextStyle(fontSize: 12.5),
            decoration: InputDecoration(
              isDense: true,
              border: const OutlineInputBorder(),
              contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
              hintText: _serialMode ? (e ? 'Serial number' : 'เลขซีเรียล') : (e ? 'Lot number' : 'เลขล็อต'),
            ),
          ),
          Text(e ? 'Exact match; use % as a wildcard (e.g. L2510%).' : 'ค้นหาแบบตรงตัว ใช้ % แทนตัวอักษรใดก็ได้ (เช่น L2510%)',
              style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Lot / Serial Trace' : 'ติดตามล็อต / ซีเรียล'));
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
                      ? Center(child: Text(e ? 'Enter a lot or serial number and press Generate' : 'ระบุเลขล็อตหรือซีเรียล แล้วกด "ประมวลผล"', style: const TextStyle(color: ImKit.ink2)))
                      : _result(e, title, menu?.canPrint ?? true, menu?.canExport ?? true),
                ),
    );
  }

  String _date(dynamic v) => v == null ? '' : arDmy.format(parseLocalDate(v));
  String _doc(Map<String, dynamic> m, bool e) => e && '${m['doc_name_eng'] ?? ''}'.isNotEmpty ? '${m['doc_name_eng']}' : '${m['doc_name_thai'] ?? ''}';
  String _party(Map<String, dynamic> m, bool e) {
    for (final p in ['customer', 'vendor']) {
      final code = m['${p}_code'];
      if (code != null) return '$code ${imName(m, '${p}_name_th', '${p}_name_en', e)}'.trim();
    }
    return '';
  }

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final results = [for (final x in (_data['results'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
    final serial = _data['mode'] == 'SERIAL';
    final rows = <ArRow>[];
    double totalIn = 0, totalOut = 0, onHand = 0;
    final customers = <String>{};
    for (final r in results) {
      final name = imName(r, 'item_name_th', 'item_name_en', e);
      final head = serial
          ? '${e ? 'Serial' : 'ซีเรียล'} ${r['serial_no']}  ·  ${r['item_code']} $name'
          : '${e ? 'Lot' : 'ล็อต'} ${r['lot_no']}${'${r['vendor_lot_no'] ?? ''}'.isNotEmpty ? ' (${e ? 'vendor' : 'ผู้ขาย'} ${r['vendor_lot_no']})' : ''}  ·  ${r['item_code']} $name'
              '${r['expiry_date'] != null ? '  ·  ${e ? 'exp.' : 'หมดอายุ'} ${_date(r['expiry_date'])}' : ''}';
      rows.add(ArRow(ArRowKind.group, [head, '', '', '', '', null, null, null]));
      double bal = 0;
      for (final m in [for (final x in (r['moves'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)]) {
        double inQ = 0, outQ = 0;
        String wh;
        if (serial) {
          final wasIn = m['from_status'] == 'IN_STOCK', isIn = m['to_status'] == 'IN_STOCK';
          if (!wasIn && isIn) inQ = 1;
          if (wasIn && !isIn) outQ = 1;
          wh = m['from_warehouse_code'] != null && m['to_warehouse_code'] != null && m['from_warehouse_code'] != m['to_warehouse_code']
              ? '${m['from_warehouse_code']} > ${m['to_warehouse_code']}'
              : '${m['to_warehouse_code'] ?? m['from_warehouse_code'] ?? ''}';
        } else {
          final q = arNum(m['qty']);
          if (q > 0) {
            inQ = q;
          } else {
            outQ = -q;
          }
          wh = '${m['warehouse_code'] ?? ''}${m['location_code'] != null ? ' / ${m['location_code']}' : ''}';
        }
        bal += inQ - outQ;
        totalIn += inQ;
        totalOut += outQ;
        final party = _party(m, e);
        if (m['customer_code'] != null) customers.add('${m['customer_code']}');
        final type = m['sys_doc_type'] == '70_IN' ? '${_doc(m, e)} (${e ? 'in' : 'รับโอน'})' : _doc(m, e);
        rows.add(ArRow(ArRowKind.detail, [
          _date(m['doc_date']),
          '${m['doc_no'] ?? ''}${m['mo_no'] != null ? '  (${m['mo_no']})' : ''}',
          type,
          wh,
          party,
          inQ == 0 ? null : inQ,
          outQ == 0 ? null : outQ,
          bal,
        ], indent: 1, color: m['customer_code'] != null ? ImKit.amber : null));
      }
      onHand += bal;
      void link(String label, String key) {
        final list = [for (final x in (r[key] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        if (list.isEmpty) return;
        rows.add(ArRow(ArRowKind.sub, [label, '', '', '', '', null, null, null], indent: 1));
        for (final x in list) {
          rows.add(ArRow(ArRowKind.detail, [
            '',
            '${x['mo_no'] ?? ''}',
            '${x['item_code']} ${imName(x, 'item_name_th', 'item_name_en', e)}',
            '${e ? 'lot' : 'ล็อต'} ${x['lot_no'] ?? '-'}',
            '',
            arNum(x['qty']),
            null,
            null,
          ], indent: 2));
        }
      }

      link(e ? 'Used in production orders, producing:' : 'ถูกใช้ในใบสั่งผลิต ได้ผลผลิต:', 'produced_lots');
      link(e ? 'Produced in production orders from materials:' : 'ผลิตในใบสั่งผลิต จากวัตถุดิบ:', 'component_lots');
    }
    final kpis = [
      ImKpi(serial ? (e ? 'Serials found' : 'ซีเรียลที่พบ') : (e ? 'Lots found' : 'ล็อตที่พบ'), '${results.length}', results.length >= 50 ? (e ? 'first 50 shown' : 'แสดง 50 รายการแรก') : ''),
      ImKpi(e ? 'Received' : 'รับเข้ารวม', _q(totalIn), e ? 'incl. transfers in' : 'รวมรับโอน'),
      ImKpi(e ? 'Customers' : 'ลูกค้าที่ได้รับ', '${customers.length}', e ? 'from delivery documents' : 'จากเอกสารส่งสินค้า', warn: customers.isNotEmpty),
      ImKpi(e ? 'On hand now' : 'คงเหลือตอนนี้', _q(onHand), '${e ? 'out' : 'จ่ายออก'} ${_q(totalOut)}'),
    ];
    return ArReportResult(
      key: const ValueKey('imlottrace'),
      kpis: kpis,
      cols: [
        ArCol(e ? 'Date' : 'วันที่', 2.6),
        ArCol(e ? 'Document' : 'เอกสาร', 4),
        ArCol(e ? 'Type' : 'ประเภท', 5),
        ArCol(e ? 'Warehouse' : 'คลัง', 3.6),
        ArCol(e ? 'Vendor / customer' : 'ผู้ขาย / ลูกค้า', 6),
        ArCol(e ? 'In' : 'เข้า', 2.4, fmt: ArFmt.qty),
        ArCol(e ? 'Out' : 'ออก', 2.4, fmt: ArFmt.qty),
        ArCol(e ? 'Balance' : 'คงเหลือ', 2.6, fmt: ArFmt.qty),
      ],
      rows: rows,
      title: title,
      fileTh: 'ติดตามล็อตซีเรียล',
      fileEn: 'ImLotTrace',
      condition: _runCond,
      summary: e ? '${results.length} found · ${customers.length} customer(s)' : 'พบ ${results.length} รายการ · ลูกค้า ${customers.length} ราย',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      landscape: true,
      emptyText: e ? 'Nothing found' : 'ไม่พบล็อตหรือซีเรียลนี้',
    );
  }
}

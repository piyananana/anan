// lib/vt/screens/vt_vat_report_screen.dart — รายงานภาษีซื้อ / ภาษีขาย / สรุป ภ.พ.30 บนชุดรายงานกลาง
// (user 2026-12-04, project_vt_redesign)
//   ซ้าย: รายงาน (ภาษีขาย / ภาษีซื้อ / สรุป ภ.พ.30) · เดือนภาษี (หรือช่วงวันที่) · สถานประกอบการตาม ภ.พ.20 ·
//         แสดงต่อใบกำกับ / แยกอัตราภาษี · ภาษีชำระเกินยกมา (สรุป)
//   ขวา: ตัวเลขสรุป + ตาราง/PDF/Excel — ยอดขาย 7% / 0% / ยกเว้น แยกกัน, ป้ายตรวจข้อมูล (เลขผู้เสียภาษี, ใบกำกับซื้อเกิน 6 เดือน,
//        เลขซ้ำ — แสดงเตือนแต่ยังรวมในรายงาน), ใบลดหนี้/ยกเลิกข้ามเดือน, กดแถวเปิดเอกสารต้นทาง
//        สรุป: ช่องตามแบบ ภ.พ.30 + เทียบยอดบัญชีภาษีใน GL + รายการบัญชีที่ไม่มีข้อมูลภาษี
//   backend: GET /api/vt/vat_report, /api/vt/vat_report/branches (controllers/vt/vatReportController.js)
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:anan/config/api_http.dart' as http;
import 'package:provider/provider.dart';
import '../../ap/widgets/ap_transaction_detail_widget.dart';
import '../../ar/widgets/ar_transaction_detail_widget.dart';
import '../../cm/widgets/cm_transaction_detail_widget.dart';
import '../../config/app_config.dart';
import '../../gl/widgets/gl_entry_detail_widget.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../im/widgets/im_report_kit.dart';
import '../../sa/models/sa_company.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../utils/vt_vat_form_pdf.dart';

/// GET จาก /api/vt
Future<dynamic> _vtGet(String path, Map<String, String> params) async {
  final headers = await AuthService().getAuthHeader();
  final res = await http.get(Uri.parse('${AppConfig.apiVt}/$path').replace(queryParameters: params.isEmpty ? null : params), headers: headers);
  if (res.statusCode != 200) {
    String msg = res.body;
    try {
      final j = jsonDecode(res.body);
      msg = (j['message'] ?? j['error'] ?? res.body).toString();
    } catch (_) {}
    throw Exception(msg);
  }
  return jsonDecode(res.body);
}

const _thMonths = ['มกราคม', 'กุมภาพันธ์', 'มีนาคม', 'เมษายน', 'พฤษภาคม', 'มิถุนายน', 'กรกฎาคม', 'สิงหาคม', 'กันยายน', 'ตุลาคม', 'พฤศจิกายน', 'ธันวาคม'];
const _enMonths = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
String _monthLabel(DateTime m, bool e) => e ? '${_enMonths[m.month - 1]} ${m.year}' : '${_thMonths[m.month - 1]} ${m.year + 543}';

/// เลขประจำตัวผู้เสียภาษี 13 หลัก → X-XXXX-XXXXX-XX-X
String _fmtTaxId(String? raw) {
  final d = (raw ?? '').replaceAll(RegExp(r'[^0-9]'), '');
  if (d.length == 13) return '${d[0]}-${d.substring(1, 5)}-${d.substring(5, 10)}-${d.substring(10, 12)}-${d[12]}';
  return raw ?? '';
}

String _estab(String? code, bool e) {
  final c = (code ?? '').trim();
  if (c.isEmpty) return '-';
  if (c == '00000') return e ? 'HO' : 'สนญ.';
  return c;
}

class VatReportScreen extends StatefulWidget {
  const VatReportScreen({super.key});
  @override
  State<VatReportScreen> createState() => _State();
}

class _State extends State<VatReportScreen> {
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  String _kind = 'OUTPUT'; // OUTPUT / INPUT / SUMMARY
  bool _custom = false;
  late DateTime _month = DateTime(DateTime.now().year, DateTime.now().month - 1);
  DateTime _from = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _to = DateTime.now();
  String _branch = 'all';
  String _view = 'invoice'; // invoice / rate
  final _carry = TextEditingController();

  String _taxId = '';
  List<Map<String, dynamic>> _branches = [];
  List<String> _unassigned = [];

  Map<String, dynamic> _res = {};
  String _runCond = '';
  String _runKind = 'OUTPUT';
  int _version = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _carry.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      _userName = (await AuthService().getAuthHeader())['UserName'] ?? '';
      _company = await CompanyService().fetchCompany();
      final b = Map<String, dynamic>.from(await _vtGet('vat_report/branches', {}) as Map);
      _taxId = '${b['tax_id'] ?? _company?.taxIdNumber ?? ''}';
      _branches = [for (final x in (b['branches'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
      _unassigned = [for (final x in (b['unassigned'] as List? ?? const [])) '$x'];
      final hq = _branches.where((x) => x['tax_branch_no'] == '00000').firstOrNull;
      if (hq != null) _branch = '${hq['id']}';
    } catch (ex) {
      _error = ex.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _loading = false);
  }

  DateTime get _dFrom => _custom ? _from : DateTime(_month.year, _month.month, 1);
  DateTime get _dTo => _custom ? _to : DateTime(_month.year, _month.month + 1, 0);

  String _branchLabel(bool e) {
    if (_branch == 'all') return _branches.isEmpty ? '' : (e ? 'All establishments' : 'รวมทุกสถานประกอบการ');
    final b = _branches.where((x) => '${x['id']}' == _branch).firstOrNull;
    if (b == null) return '';
    final no = '${b['tax_branch_no']}';
    return no == '00000' ? (e ? 'Head office (00000)' : 'สำนักงานใหญ่ (00000)') : (e ? 'Branch $no' : 'สาขาที่ $no');
  }

  String _kindTitle(String k, bool e) => switch (k) {
        'INPUT' => e ? 'Input VAT report' : 'รายงานภาษีซื้อ',
        'SUMMARY' => e ? 'VAT summary (PP.30)' : 'สรุปภาษีมูลค่าเพิ่ม (ภ.พ.30)',
        _ => e ? 'Output VAT report' : 'รายงานภาษีขาย',
      };

  Future<void> _generate() async {
    final e = _isEnglish;
    setState(() => _generating = true);
    try {
      final j = await _vtGet('vat_report', {
        'kind': _kind,
        'date_from': arYmd.format(_dFrom),
        'date_to': arYmd.format(_dTo),
        if (_branch != 'all') 'tax_branch_id': _branch,
        if (_kind == 'SUMMARY' && _carry.text.trim().isNotEmpty) 'carry_forward': _carry.text.trim(),
      });
      if (!mounted) return;
      setState(() {
        _res = Map<String, dynamic>.from(j as Map);
        _generated = true;
        _runKind = _kind;
        _runCond = [
          _custom ? '${arDmy.format(_from)} - ${arDmy.format(_to)}' : '${e ? 'Tax month' : 'เดือนภาษี'} ${_monthLabel(_month, e)}',
          if (_taxId.isNotEmpty) '${e ? 'Tax ID' : 'เลขประจำตัวผู้เสียภาษี'} ${_fmtTaxId(_taxId)}',
          _branchLabel(e),
        ].where((s) => s.isNotEmpty).join('  |  ');
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  List<Widget> _filters(bool e) {
    final now = DateTime.now();
    final months = [for (var i = 0; i < 24; i++) DateTime(now.year, now.month - i)];
    return [
      ReportFilterCard(no: 1, title: e ? 'Report' : 'รายงาน', color: ImKit.gDoc, children: [
        ReportSeg<String>(
          options: [('OUTPUT', e ? 'Output VAT' : 'ภาษีขาย'), ('INPUT', e ? 'Input VAT' : 'ภาษีซื้อ'), ('SUMMARY', e ? 'PP.30' : 'สรุป ภ.พ.30')],
          value: _kind,
          onChanged: (v) => setState(() => _kind = v),
        ),
      ]),
      ReportFilterCard(no: 2, title: e ? 'Tax period' : 'เดือนภาษี', color: ImKit.gFin, children: [
        if (!_custom)
          DropdownButtonFormField<String>(
            value: '${_month.year}-${_month.month}',
            isExpanded: true,
            isDense: true,
            decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true),
            items: [for (final m in months) DropdownMenuItem(value: '${m.year}-${m.month}', child: Text(_monthLabel(m, e), style: const TextStyle(fontSize: 13)))],
            onChanged: (v) {
              if (v == null) return;
              final p = v.split('-');
              setState(() => _month = DateTime(int.parse(p[0]), int.parse(p[1])));
            },
          )
        else
          Row(children: [
            Expanded(child: ArDateField(e ? 'From' : 'ตั้งแต่', _from, (d) => setState(() => _from = d ?? _from))),
            const SizedBox(width: 6),
            Expanded(child: ArDateField(e ? 'To' : 'ถึง', _to, (d) => setState(() => _to = d ?? _to))),
          ]),
        ReportCheck(e ? 'Custom date range' : 'เลือกช่วงวันที่เอง', _custom, (v) => setState(() => _custom = v)),
        if (_kind == 'INPUT')
          ReportLabel(e ? 'Input VAT counts in the month it is recorded' : 'ภาษีซื้อนับเข้าเดือนที่บันทึก (เดือนที่ใช้สิทธิ์)'),
      ]),
      ReportFilterCard(no: 3, title: e ? 'Establishment (PP.20)' : 'สถานประกอบการ', color: ImKit.gParty, children: [
        if (_branches.isEmpty)
          ReportLabel(e
              ? 'No PP.20 branch numbers yet — all documents are combined. Set them on the Branch screen.'
              : 'ยังไม่ได้ตั้งเลขที่สาขาตาม ภ.พ.20 — รวมทุกเอกสาร ตั้งได้ที่หน้าสาขา')
        else ...[
          Wrap(spacing: 4, runSpacing: 4, children: [
            for (final b in _branches)
              ReportChip(
                b['tax_branch_no'] == '00000' ? (e ? 'HO 00000' : 'สนญ. 00000') : '${e ? 'Branch' : 'สาขา'} ${b['tax_branch_no']}',
                _branch == '${b['id']}',
                () => setState(() => _branch = '${b['id']}'),
              ),
            ReportChip(e ? 'All' : 'รวมทุกสาขา', _branch == 'all', () => setState(() => _branch = 'all')),
          ]),
          if (_unassigned.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: ReportLabel(e ? 'Reported under head office: ${_unassigned.join(', ')}' : 'รวมที่สำนักงานใหญ่: ${_unassigned.join(', ')}'),
            ),
        ],
      ]),
      ReportFilterCard(no: 4, title: e ? 'Layout' : 'รูปแบบ', color: ImKit.gMore, children: [
        if (_kind != 'SUMMARY') ...[
          ReportLabel(e ? 'Show' : 'แสดง'),
          ReportSeg<String>(
            options: [('invoice', e ? 'By invoice' : 'ต่อใบกำกับ'), ('rate', e ? 'By VAT rate' : 'แยกอัตราภาษี')],
            value: _view,
            onChanged: (v) => setState(() {
              _view = v;
              _version++;
            }),
          ),
        ] else ...[
          ReportLabel(e ? 'Overpaid VAT brought forward' : 'ภาษีที่ชำระเกินยกมา'),
          TextField(
            controller: _carry,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
            decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true, hintText: '0.00'),
          ),
        ],
      ]),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    return Scaffold(
      appBar: AppBar(title: const MenuTitle(), backgroundColor: ScreenTheme.of(context).bar, foregroundColor: Colors.white),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text(_error!, style: const TextStyle(color: ImKit.red)))
              : ReportShell(
                  title: _kindTitle(_generated ? _runKind : _kind, e),
                  condition: _generated ? _runCond : '',
                  generating: _generating,
                  onGenerate: _generate,
                  filters: _filters(e),
                  body: !_generated
                      ? Center(child: Text(e ? 'Choose conditions and press Generate' : 'เลือกเงื่อนไขแล้วกด "ประมวลผล"', style: const TextStyle(color: ImKit.ink2)))
                      : _runKind == 'SUMMARY'
                          ? _summary(e, menu?.canPrint ?? true, menu?.canExport ?? true)
                          : _lines(e, menu?.canPrint ?? true, menu?.canExport ?? true),
                ),
    );
  }

  // ── เปิดเอกสารต้นทาง ──
  void _open(String code, String docNo) {
    final p = code.split(':');
    if (p.length != 2) return;
    final id = int.tryParse(p[1]);
    if (id == null) return;
    final e = _isEnglish;
    final th = ScreenTheme.of(context);
    Widget body(BuildContext ctx) => switch (p[0]) {
          'AR' => ArTransactionDetailWidget(transactionId: id, viewOnly: true, onSaveSuccess: () {}, onCancel: () => Navigator.pop(ctx), canDelete: false),
          'AP' => ApTransactionDetailWidget(transactionId: id, viewOnly: true, onSaveSuccess: () {}, onCancel: () => Navigator.pop(ctx), canDelete: false),
          'CM' => CmTransactionDetailWidget(transactionId: id, viewOnly: true, onSaveSuccess: () {}, onCancel: () => Navigator.pop(ctx), canDelete: false),
          _ => GlEntryDetailWidget(entryId: id, viewOnly: true, onSaveSuccess: () {}, onCancel: () => Navigator.pop(ctx), canDelete: false),
        };
    Navigator.of(context).push(MaterialPageRoute(
      builder: (ctx) => Scaffold(
        appBar: AppBar(title: Text('${e ? 'Document' : 'เอกสาร'}  $docNo'), backgroundColor: th.bar, foregroundColor: Colors.white),
        body: body(ctx),
      ),
    ));
  }

  String _flagText(Map<String, dynamic> r, bool e) {
    final f = [for (final x in (r['flags'] as List? ?? const [])) '$x'];
    return [
      for (final x in f)
        switch (x) {
          'NO_TAX_ID' => e ? 'No tax ID' : 'ไม่มีเลขผู้เสียภาษี',
          'BAD_TAX_ID' => e ? 'Tax ID not 13 digits' : 'เลขผู้เสียภาษีไม่ครบ 13 หลัก',
          'NO_INVOICE_NO' => e ? 'No invoice no.' : 'ไม่มีเลขที่ใบกำกับ',
          'OVER_6M' => e ? 'Invoice over 6 months' : 'ใบกำกับเกิน 6 เดือน',
          'DUP_INVOICE' => e ? 'Duplicate invoice no.' : 'เลขใบกำกับซ้ำ',
          'VOID_REVERSAL' => e ? 'Void of ${arDate(r['original_date'])}' : 'ยกเลิกใบวันที่ ${arDate(r['original_date'])}',
          'CREDIT' => '${e ? (r['doc_name_eng'] ?? 'Credit note') : (r['doc_name_thai'] ?? 'ใบลดหนี้')}',
          _ => x,
        },
      if (r['deferred'] == true) e ? 'VAT due on payment' : 'ภาษีถึงกำหนดตอนรับ/จ่ายชำระ',
    ].join(' · ');
  }

  String _rateText(Map<String, dynamic> r, bool e) => switch ('${r['category']}') {
        'ZERO' => '0%',
        'EXEMPT' => e ? 'Exempt' : 'ยกเว้น',
        _ => '${arNum(r['vat_rate']).toStringAsFixed(arNum(r['vat_rate']) % 1 == 0 ? 0 : 2)}%',
      };

  String _catTitle(String c, bool e) => switch (c) {
        'ZERO' => e ? 'Zero-rated (0%)' : 'อัตราร้อยละ 0',
        'EXEMPT' => e ? 'VAT exempt' : 'ได้รับยกเว้นภาษี',
        _ => e ? 'Standard rate' : 'อัตราปกติ',
      };

  Widget _lines(bool e, bool canPrint, bool canExport) {
    final input = _runKind == 'INPUT';
    final rows = [for (final x in (_res['rows'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
    final t = Map<String, dynamic>.from(_res['totals'] as Map? ?? {});
    final ck = Map<String, dynamic>.from(_res['checks'] as Map? ?? {});
    Map<String, dynamic> tot(String k) => Map<String, dynamic>.from(t[k] as Map? ?? {});
    // คอลัมน์ตามแบบฟอร์มรายงานภาษี (ตาราง/Excel ช่องเดียวกับ PDF) + อัตรา และหมายเหตุตรวจข้อมูล
    final cols = [
      ArCol(e ? 'No.' : 'ลำดับ', 1.3),
      ArCol(e ? 'Date' : 'วันที่', 2.6),
      ArCol(e ? 'Type' : 'ประเภท', 1.6),
      ArCol(e ? 'Tax invoice no.' : 'เลขที่ใบกำกับ', 3.4),
      if (input) ...[
        ArCol(e ? 'Voucher date' : 'วันที่ใบสำคัญ', 2.6),
        ArCol(e ? 'Voucher no.' : 'เลขที่ใบสำคัญ', 3),
      ],
      ArCol(e ? 'Tax ID' : 'เลขประจำตัวผู้เสียภาษี', 3.8),
      ArCol(e ? 'Estab.' : 'สนญ./สาขา', 2),
      ArCol(input ? (e ? 'Seller / service provider' : 'ชื่อผู้ขายสินค้า/ผู้ให้บริการ') : (e ? 'Buyer / service recipient' : 'ชื่อผู้ซื้อสินค้า/ผู้รับบริการ'), 7.5),
      ArCol(e ? 'Description' : 'รายละเอียด', 6),
      ArCol(e ? 'Rate' : 'อัตรา', 1.7),
      ArCol(e ? 'Amount' : 'มูลค่าสินค้า/บริการ', 3.4, fmt: ArFmt.money),
      ArCol(e ? 'VAT' : 'จำนวนเงินภาษี', 3, fmt: ArFmt.money),
      ArCol(e ? 'Exempt' : 'มูลค่ายกเว้นภาษี', 3, fmt: ArFmt.money),
      ArCol(e ? 'Total' : 'จำนวนเงินรวม', 3.4, fmt: ArFmt.money),
      ArCol(e ? 'Note' : 'หมายเหตุ', 5),
    ];
    ArRow line(Map<String, dynamic> r, int seq) {
      final f = [for (final x in (r['flags'] as List? ?? const [])) '$x'];
      final warn = f.any((x) => ['NO_TAX_ID', 'BAD_TAX_ID', 'OVER_6M', 'DUP_INVOICE', 'NO_INVOICE_NO'].contains(x));
      final a = vatFormAmounts(r);
      return ArRow(ArRowKind.detail, [
        '$seq',
        arDate(r['tax_invoice_date']),
        '${r['doc_code'] ?? ''}',
        '${r['tax_invoice_no'] ?? ''}',
        if (input) ...[arDate(r['doc_date']), '${r['doc_no'] ?? ''}'],
        _fmtTaxId('${r['entity_tax_id'] ?? ''}'),
        _estab('${r['entity_branch_code'] ?? ''}', e),
        '${r['entity_name'] ?? ''}',
        '${r['description'] ?? ''}',
        _rateText(r, e),
        a.base,
        a.vat,
        a.exempt,
        a.base + a.vat + a.exempt,
        _flagText(r, e),
      ], customerCode: '${r['module_code']}:${r['source_header_id']}', customerName: '${r['doc_no']}',
          color: warn ? ImKit.red : (f.contains('VOID_REVERSAL') || f.contains('CREDIT') ? ImKit.amber : null));
    }

    final out = <ArRow>[];
    // ยอดรวม: ยกเว้นภาษีอยู่ช่อง "มูลค่ายกเว้นภาษี" (exempt = ยอดยกเว้นในชุดนั้น)
    List<Object?> totalCells(String label, Map<String, dynamic> s, double exempt) => [
          label, '', '', '', if (input) ...['', ''], '', '', '', '', '',
          arNum(s['base']) - exempt, arNum(s['vat']), exempt, arNum(s['base']) + arNum(s['vat']), '',
        ];
    final allExempt = arNum(tot('exempt')['base']);
    if (_view == 'rate') {
      var seq = 0;
      for (final c in ['STD', 'ZERO', 'EXEMPT']) {
        final g = rows.where((r) => r['category'] == c).toList();
        if (g.isEmpty) continue;
        final s = tot(c == 'STD' ? 'std' : c == 'ZERO' ? 'zero' : 'exempt');
        out.add(ArRow(ArRowKind.group, totalCells('${_catTitle(c, e)}  (${g.length})', s, c == 'EXEMPT' ? arNum(s['base']) : 0)));
        for (final r in g) {
          out.add(line(r, ++seq));
        }
      }
    } else {
      for (var i = 0; i < rows.length; i++) {
        out.add(line(rows[i], i + 1));
      }
    }
    out.add(ArRow(ArRowKind.total, totalCells(e ? 'Total' : 'รวมทั้งสิ้น', tot('all'), allExempt)));

    final issues = arNum(ck['no_tax_id']) + arNum(ck['bad_tax_id']) + arNum(ck['dup_invoice']) + arNum(ck['over_6m']) + arNum(ck['no_invoice_no']);
    final kpis = input
        ? [
            ImKpi(e ? 'Purchases' : 'ยอดซื้อ', arMoney.format(arNum(tot('all')['base'])), '${e ? 'VAT' : 'ภาษี'} ${arMoney.format(arNum(tot('all')['vat']))}'),
            ImKpi(e ? 'Invoices' : 'ใบกำกับ', '${rows.length}', e ? '${_res['entities'] ?? 0} sellers' : 'ผู้ขาย ${_res['entities'] ?? 0} ราย'),
            ImKpi(e ? 'Invoices over 6 months' : 'ใบกำกับเกิน 6 เดือน', '${ck['over_6m'] ?? 0}',
                '${e ? 'VAT' : 'ภาษี'} ${arMoney.format(arNum(ck['over_6m_vat']))} · ${e ? 'still included' : 'ยังรวมในรายงาน'}',
                warn: arNum(ck['over_6m']) > 0),
            ImKpi(e ? 'Checks' : 'ตรวจข้อมูล', '${issues.toInt()}',
                e
                    ? 'duplicate ${ck['dup_invoice'] ?? 0} · tax ID ${arNum(ck['no_tax_id']) + arNum(ck['bad_tax_id'])}'
                    : 'เลขซ้ำ ${ck['dup_invoice'] ?? 0} · เลขผู้เสียภาษี ${(arNum(ck['no_tax_id']) + arNum(ck['bad_tax_id'])).toInt()}',
                warn: issues > 0),
          ]
        : [
            ImKpi(e ? 'Standard-rate sales' : 'ยอดขายอัตราปกติ', arMoney.format(arNum(tot('std')['base'])), '${e ? 'VAT' : 'ภาษี'} ${arMoney.format(arNum(tot('std')['vat']))}'),
            ImKpi(e ? 'Zero-rated sales' : 'ยอดขายอัตรา 0%', arMoney.format(arNum(tot('zero')['base'])), e ? '${tot('zero')['count'] ?? 0} invoice(s)' : '${tot('zero')['count'] ?? 0} ใบ'),
            ImKpi(e ? 'Exempt sales' : 'ยอดขายยกเว้นภาษี', arMoney.format(arNum(tot('exempt')['base'])), e ? '${tot('exempt')['count'] ?? 0} invoice(s)' : '${tot('exempt')['count'] ?? 0} ใบ'),
            ImKpi(e ? 'Checks' : 'ตรวจข้อมูล', '${issues.toInt()}',
                e ? 'no/invalid tax ID · credit notes ${ck['credit'] ?? 0}' : 'เลขผู้เสียภาษี · ใบลดหนี้ ${ck['credit'] ?? 0} · ยกเลิก ${ck['void_reversal'] ?? 0}',
                warn: issues > 0),
          ];
    final title = _kindTitle(_runKind, e);
    return ArReportResult(
      key: ValueKey('vt$_runKind$_view'),
      kpis: kpis,
      cols: cols,
      rows: out,
      title: title,
      fileTh: input ? 'รายงานภาษีซื้อ' : 'รายงานภาษีขาย',
      fileEn: input ? 'InputVatReport' : 'OutputVatReport',
      condition: _runCond,
      summary: e
          ? '${rows.length} invoice(s) · amount ${arMoney.format(arNum(tot('all')['base']))} · VAT ${arMoney.format(arNum(tot('all')['vat']))}'
          : '${rows.length} ใบ · มูลค่า ${arMoney.format(arNum(tot('all')['base']))} · ภาษี ${arMoney.format(arNum(tot('all')['vat']))}',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      groupsCollapsible: false,
      emptyText: e ? 'No tax invoices in this period' : 'ไม่มีใบกำกับภาษีในช่วงนี้',
      onCustomer: _open,
      // พิมพ์ตามแบบฟอร์มรายงานภาษี: เลเซอร์ = A4 แนวนอน / Dot matrix = กระดาษต่อเนื่อง 15" x 11" (ค่าเริ่มต้น)
      pdfBuilder: (_) => buildVatFormPdf(
        input: input,
        rows: rows,
        company: Map<String, dynamic>.from(_res['company'] as Map? ?? {'name': _company?.displayName(e) ?? ''}),
        period: _formPeriod(e),
        taxId: _taxId,
        establishment: _formEstablishment(e),
        isEnglish: e,
      ),
      dotMatrixPaper: '15x11',
    );
  }

  // หัวแบบฟอร์ม: "เดือน มกราคม ปี 2026" (ปี ค.ศ. ตามแบบรายงานเดิม) หรือช่วงวันที่
  String _formPeriod(bool e) {
    if (_custom) return e ? 'From ${arDmy.format(_from)} to ${arDmy.format(_to)}' : 'ตั้งแต่วันที่ ${arDmy.format(_from)} ถึง ${arDmy.format(_to)}';
    return e ? 'Month ${_enMonths[_month.month - 1]} ${_month.year}' : 'เดือน ${_thMonths[_month.month - 1]} ปี ${_month.year}';
  }

  String _formEstablishment(bool e) {
    final b = _res['branch'] as Map?;
    if (b == null) {
      if (_res['has_tax_branches'] == true) return e ? 'All establishments' : 'รวมทุกสถานประกอบการ';
      return e ? 'Head office' : 'สำนักงานใหญ่';
    }
    final no = '${b['tax_branch_no'] ?? ''}';
    return no == '00000' ? (e ? 'Head office' : 'สำนักงานใหญ่') : (e ? 'Branch $no' : 'สาขาที่ $no');
  }

  Widget _summary(bool e, bool canPrint, bool canExport) {
    final p = Map<String, dynamic>.from(_res['pp30'] as Map? ?? {});
    final gl = Map<String, dynamic>.from(_res['gl'] as Map? ?? {});
    final ck = Map<String, dynamic>.from(_res['checks'] as Map? ?? {});
    final accs = [for (final x in (gl['accounts'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
    final unmatched = [for (final x in (gl['unmatched'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
    double v(String k) => arNum(p[k]);
    final cols = [
      ArCol(e ? 'Box' : 'ช่อง', 1.4),
      ArCol(e ? 'Item' : 'รายการ', 12),
      ArCol(e ? 'Amount' : 'จำนวนเงิน', 3.6, fmt: ArFmt.money),
      ArCol(e ? 'Per GL' : 'ตามบัญชี (GL)', 3.6, fmt: ArFmt.money),
      ArCol(e ? 'Difference' : 'ผลต่าง', 3.4, fmt: ArFmt.money),
    ];
    ArRow box(String no, String th, String en, double amt, {bool bold = false}) =>
        ArRow(bold ? ArRowKind.sub : ArRowKind.detail, [no, e ? en : th, amt, null, null]);
    final rows = <ArRow>[
      ArRow(ArRowKind.group, [e ? 'PP.30' : 'ตามแบบ ภ.พ.30', '', null, null, null]),
      box('1', 'ยอดขายในเดือนนี้', 'Sales this month', v('b1_sales')),
      box('2', 'หัก ยอดขายที่เสียภาษีในอัตราร้อยละ 0', 'Less zero-rated sales', v('b2_zero')),
      box('3', 'หัก ยอดขายที่ได้รับยกเว้น', 'Less exempt sales', v('b3_exempt')),
      box('4', 'ยอดขายที่ต้องเสียภาษี', 'Taxable sales', v('b4_taxable')),
      box('5', 'ภาษีขายเดือนนี้', 'Output VAT this month', v('b5_output_vat'), bold: true),
      box('6', 'ยอดซื้อที่มีสิทธินำภาษีซื้อมาหักในการคำนวณภาษีเดือนนี้', 'Purchases eligible for input VAT', v('b6_purchase')),
      box('7', 'ภาษีซื้อเดือนนี้', 'Input VAT this month', v('b7_input_vat'), bold: true),
      box('8', 'ภาษีที่ต้องชำระเดือนนี้ (5 - 7)', 'VAT payable this month (5 - 7)', v('b8_payable')),
      box('9', 'ภาษีที่ชำระเกินเดือนนี้ (7 - 5)', 'VAT overpaid this month (7 - 5)', v('b9_overpaid')),
      box('10', 'ภาษีที่ชำระเกินยกมา', 'Overpaid VAT brought forward', v('b10_carry_forward')),
      box('11', 'ภาษีสุทธิที่ต้องชำระ', 'Net VAT payable', v('b11_net_payable'), bold: true),
      box('12', 'ภาษีสุทธิที่ชำระเกิน', 'Net VAT overpaid', v('b12_net_overpaid'), bold: true),
    ];
    if (accs.isNotEmpty) {
      rows.add(ArRow(ArRowKind.group, ['', e ? 'Compare with VAT accounts in GL' : 'เทียบยอดบัญชีภาษีใน GL', null, null, null]));
      for (final a in accs) {
        final names = [for (final x in (a['accounts'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)]
            .map((x) => '${x['account_code']} ${e && '${x['account_name_eng'] ?? ''}'.isNotEmpty ? x['account_name_eng'] : x['account_name_thai']}')
            .join(', ');
        final diff = arNum(a['diff']);
        rows.add(ArRow(ArRowKind.detail, [
          a['side'] == 'OUTPUT' ? '5' : '7',
          '${a['side'] == 'OUTPUT' ? (e ? 'Output VAT' : 'ภาษีขาย') : (e ? 'Input VAT' : 'ภาษีซื้อ')}: $names',
          arNum(a['report']),
          arNum(a['gl']),
          diff,
        ], color: diff.abs() >= 0.01 ? ImKit.red : null));
      }
      if (unmatched.isNotEmpty) {
        rows.add(ArRow(ArRowKind.group, ['', e ? 'GL entries on VAT accounts without tax data (${unmatched.length})' : 'รายการบัญชีบนบัญชีภาษีที่ไม่มีข้อมูลภาษี (${unmatched.length})', null, null, null]));
        for (final u in unmatched) {
          rows.add(ArRow(ArRowKind.detail, [
            '',
            '${arDate(u['doc_date'])}  ${u['doc_no']}  ${u['account_code']}  ${u['description'] ?? ''}',
            null,
            arNum(u['amount']),
            null,
          ], indent: 1, customerCode: 'GL:${u['id']}', customerName: '${u['doc_no']}', color: ImKit.amber));
        }
      }
    }
    final diffs = accs.where((a) => arNum(a['diff']).abs() >= 0.01).toList();
    final net = v('b11_net_payable') > 0 ? v('b11_net_payable') : -v('b12_net_overpaid');
    final checks = arNum(ck['output_tax_id']) + arNum(ck['input_tax_id']) + arNum(ck['over_6m']) + arNum(ck['dup_invoice']);
    final kpis = [
      ImKpi(e ? 'Output VAT' : 'ภาษีขาย', arMoney.format(v('b5_output_vat')), e ? '${p['output_count'] ?? 0} invoice(s)' : '${p['output_count'] ?? 0} ใบ'),
      ImKpi(e ? 'Input VAT' : 'ภาษีซื้อ', arMoney.format(v('b7_input_vat')), e ? '${p['input_count'] ?? 0} invoice(s)' : '${p['input_count'] ?? 0} ใบ'),
      ImKpi(net >= 0 ? (e ? 'VAT payable' : 'ภาษีที่ต้องชำระ') : (e ? 'VAT overpaid' : 'ภาษีที่ชำระเกิน'), arMoney.format(net.abs()),
          '${e ? 'File by' : 'ยื่นภายใน'} ${arDate(_res['due_date'])}'),
      ImKpi(e ? 'Differs from GL' : 'ไม่ตรงกับบัญชี', diffs.isEmpty ? (e ? 'None' : 'ไม่มี') : arMoney.format(diffs.fold<double>(0, (s, a) => s + arNum(a['diff']).abs())),
          checks > 0 ? (e ? '${checks.toInt()} data check(s)' : 'ตรวจข้อมูล ${checks.toInt()} รายการ') : (e ? 'per VAT account' : 'เทียบบัญชีภาษี'),
          warn: diffs.isNotEmpty || checks > 0),
    ];
    return ArReportResult(
      key: const ValueKey('vtsum'),
      kpis: kpis,
      cols: cols,
      rows: rows,
      title: _kindTitle('SUMMARY', e),
      fileTh: 'สรุปภาษีมูลค่าเพิ่ม',
      fileEn: 'VatSummary',
      condition: _runCond,
      summary: e ? 'Net ${net >= 0 ? 'payable' : 'overpaid'} ${arMoney.format(net.abs())}' : '${net >= 0 ? 'ภาษีสุทธิที่ต้องชำระ' : 'ภาษีสุทธิที่ชำระเกิน'} ${arMoney.format(net.abs())}',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      landscape: false,
      groupsCollapsible: false,
      onCustomer: _open,
    );
  }
}

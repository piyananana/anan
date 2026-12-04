// lib/ap/screens/ap_remittance_advice_screen.dart — พิมพ์ใบขออนุมัติจ่าย/แจ้งชำระเงิน บนชุดรายงานกลาง (user 2026-12-02, project_ap_redesign_parts ส่วนที่ 2)
//   ซ้าย: ช่วงวันที่จ่าย · ผู้รับเงิน (ช่วงรหัส สกุลเงิน — กรองในผล) · บัญชีธนาคาร/วิธีจ่าย · สถานะรายการจ่าย (เคลียร์แล้ว/รอเคลียร์/ทั้งหมด)
//   ขวา: ตัวเลขสรุป + แท็บ รายการจ่าย (ติ๊กเลือก, พิมพ์รายใบ) / ตัวอย่างพิมพ์ของที่เลือก; ปุ่ม "พิมพ์ที่เลือก" ที่แถบเงื่อนไข
//   ข้อมูลจาก /cm_payment (รายการจ่ายที่มาจากใบจ่ายชำระ AP / CM) — รูปแบบ PDF ใบแจ้งชำระเดิม (/ap_remittance_advice)
//   ระบบยังไม่เก็บประวัติการพิมพ์ จึงไม่มีตัวกรอง "ยังไม่เคยพิมพ์"
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:anan/config/api_http.dart' as http;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:provider/provider.dart';
import '../../cd/services/cd_currency_service.dart';
import '../../config/app_config.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../../utils/date_utils.dart';
import '../../utils/dot_matrix_pdf.dart';
import '../../widgets/zoomable_pdf_preview.dart';
import '../widgets/ap_report_kit.dart';

final _fmt = NumberFormat('#,##0.00', 'en_US');
final _dateFmt = DateFormat('dd/MM/yyyy');

class ApRemittanceAdviceScreen extends StatefulWidget {
  const ApRemittanceAdviceScreen({super.key});
  @override
  State<ApRemittanceAdviceScreen> createState() => _ApRemittanceAdviceScreenState();
}

class _ApRemittanceAdviceScreenState extends State<ApRemittanceAdviceScreen> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  bool _isEnglish = false;

  final _f = ApFilter();
  late DateTime _from = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _to = DateTime.now();
  String _status = 'Cleared'; // Cleared / Pending / ''
  final Set<String> _banks = {}; // รหัสบัญชีธนาคาร (กรองในผล)
  String _method = ''; // payment_method_type ('' = ทั้งหมด)

  List<Map<String, dynamic>> _payments = [];
  final Set<int> _selected = {};
  bool _loading = true, _loaded = false, _generating = false;
  int _tab = 0;
  int _previewVersion = 0;
  List<int> _previewIds = [];

  static const _methodTypes = <(String, String, String)>[
    ('TRANSFER', 'เงินโอน', 'Transfer'),
    ('CHECK', 'เช็ค', 'Cheque'),
    ('CASH', 'เงินสด', 'Cash'),
  ];

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _f.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    try {
      await ApFilter.loadLookups();
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
    await _loadPayments();
  }

  Future<Map<String, String>> _headers() async => AuthService().getAuthHeader();

  String _payeeName(Map<String, dynamic> p) {
    final en = '${p['payee_name_en'] ?? ''}';
    return _isEnglish && en.isNotEmpty ? en : '${p['payee_name_th'] ?? ''}';
  }

  String _bankLabel(Map<String, dynamic> p) {
    final en = '${p['bank_account_name_en'] ?? ''}';
    return '${p['bank_account_code'] ?? ''} ${_isEnglish && en.isNotEmpty ? en : (p['bank_account_name'] ?? '')}'.trim();
  }

  Future<void> _loadPayments() async {
    setState(() => _generating = true);
    try {
      final params = <String, String>{
        'status': _status.isEmpty ? 'All' : _status,
        'date_from': formatLocalDate(_from),
        'date_to': formatLocalDate(_to),
        if (_method.isNotEmpty) 'payment_method_type': _method,
      };
      final r = await http.get(Uri.parse('${AppConfig.apiCm}/cm_payment').replace(queryParameters: params), headers: await _headers());
      if (r.statusCode != 200) throw Exception('${r.statusCode}');
      final d = (json.decode(r.body) as List).cast<Map<String, dynamic>>();
      if (!mounted) return;
      setState(() {
        _payments = d;
        _selected.clear();
        _loaded = true;
        _previewIds = [];
        _tab = 0;
      });
    } catch (e) {
      _showErr('$e');
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  /// กรองในผล: ช่วงรหัสผู้รับเงิน · สกุลเงิน · บัญชีธนาคาร
  List<Map<String, dynamic>> get _shown {
    final from = _f.codeFrom.text.trim(), to = _f.codeTo.text.trim();
    return _payments.where((p) {
      final code = '${p['payee_code'] ?? ''}';
      if (from.isNotEmpty && code.compareTo(from) < 0) return false;
      if (to.isNotEmpty && code.compareTo(to) > 0) return false;
      if (_f.currencies.isNotEmpty && !_f.currencies.contains('${p['currency_code'] ?? ''}')) return false;
      if (_banks.isNotEmpty && !_banks.contains('${p['bank_account_code'] ?? ''}')) return false;
      return true;
    }).toList();
  }

  Future<List<Map<String, dynamic>>> _fetchData(List<int> ids) async {
    final r = await http.get(Uri.parse('${AppConfig.apiAp}/ap_remittance_advice/batch').replace(queryParameters: {'payment_ids': ids.join(',')}),
        headers: await _headers());
    if (r.statusCode != 200) throw Exception(_isEnglish ? 'Failed to load data' : 'โหลดข้อมูลไม่สำเร็จ');
    return (json.decode(r.body) as List).cast<Map<String, dynamic>>();
  }

  Future<Uint8List> _pdfFor(List<int> ids) async {
    final doc = pw.Document();
    for (final d in await _fetchData(ids)) {
      await _addPageToDoc(doc, d);
    }
    return doc.save();
  }

  Future<void> _print(List<int> ids) async {
    final e = _isEnglish;
    if (ids.isEmpty) return _showErr(e ? 'Please select item(s) first' : 'กรุณาเลือกรายการก่อน');
    if (!(MenuScope.of(context)?.canPrint ?? true)) return;
    setState(() => _generating = true);
    try {
      final bytes = await _pdfFor(ids);
      if (!mounted) return;
      await printPdfWithTarget(context, 'ap_remittance_advice', bytes, isEnglish: e);
    } catch (ex) {
      _showErr('$ex');
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  void _showErr(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg.replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
  }

  List<Widget> _filters(bool e) {
    final banks = {for (final p in _payments) '${p['bank_account_code'] ?? ''}'}..remove('');
    return [
      ArDateRangeCard(no: 1, isEnglish: e, label: e ? 'Payment date' : 'ช่วงวันที่จ่าย', from: _from, to: _to, onChanged: (a, b) => setState(() {
            _from = a;
            _to = b;
          })),
      ApFilterCard(filter: _f, no: 2, isEnglish: e, onChanged: () => setState(() {}), showBranch: false, showGroup: false, showType: false),
      ReportFilterCard(no: 3, title: e ? 'Payments' : 'รายการจ่าย', color: ImKit.gFin, children: [
        ReportLabel(e ? 'Status' : 'สถานะ'),
        ReportSeg<String>(options: [('Cleared', e ? 'Cleared' : 'เคลียร์แล้ว'), ('Pending', e ? 'Pending' : 'รอเคลียร์'), ('', e ? 'All' : 'ทั้งหมด')], value: _status, onChanged: (v) => setState(() => _status = v)),
        ReportLabel(e ? 'Payment method' : 'วิธีจ่าย'),
        Wrap(spacing: 4, runSpacing: 4, children: [
          ReportChip(e ? 'All' : 'ทั้งหมด', _method.isEmpty, () => setState(() => _method = '')),
          for (final m in _methodTypes) ReportChip(e ? m.$3 : m.$2, _method == m.$1, () => setState(() => _method = m.$1)),
        ]),
        if (banks.isNotEmpty) ...[
          ReportLabel(e ? 'Paid from bank account' : 'บัญชีธนาคารที่จ่าย'),
          Wrap(spacing: 4, runSpacing: 4, children: [
            ReportChip(e ? 'All' : 'ทั้งหมด', _banks.isEmpty, () => setState(_banks.clear)),
            for (final b in banks) ReportChip(b, _banks.contains(b), () => setState(() => _banks.contains(b) ? _banks.remove(b) : _banks.add(b))),
          ]),
        ],
      ]),
    ];
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Remittance Advice' : 'พิมพ์ใบขออนุมัติจ่าย/แจ้งชำระเงิน'));
    return Scaffold(
      appBar: AppBar(title: const MenuTitle(), backgroundColor: ScreenTheme.of(context).bar, foregroundColor: Colors.white),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ReportShell(
              title: title,
              condition: _loaded ? '${arDmy.format(_from)} - ${arDmy.format(_to)}  |  ${_status.isEmpty ? (e ? 'all' : 'ทั้งหมด') : (_status == 'Cleared' ? (e ? 'cleared' : 'เคลียร์แล้ว') : (e ? 'pending' : 'รอเคลียร์'))}' : '',
              generating: _generating,
              onGenerate: _loadPayments,
              filters: _filters(e),
              body: !_loaded ? const Center(child: CircularProgressIndicator()) : _result(e, menu?.canPrint ?? true),
            ),
    );
  }

  Widget _result(bool e, bool canPrint) {
    final th = ScreenTheme.of(context);
    final list = _shown;
    final sel = list.where((p) => _selected.contains(p['id'])).toList();
    final total = list.fold(0.0, (s, p) => s + arNum(p['amount_lc']));
    final selTotal = sel.fold(0.0, (s, p) => s + arNum(p['amount_lc']));
    final payees = {for (final p in list) '${p['payee_code'] ?? p['payee_name_th']}'}.length;
    final allOn = list.isNotEmpty && sel.length == list.length;
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ReportKpiRow([
          ImKpi(e ? 'Payments' : 'รายการจ่าย', '${list.length}', e ? '$payees payees' : '$payees ผู้รับ'),
          ImKpi(e ? 'Total paid' : 'ยอดจ่ายรวม', arMoney.format(total), CurrencyService.baseCode),
          ImKpi(e ? 'Selected' : 'เลือกแล้ว', '${sel.length}', arMoney.format(selTotal)),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: ReportTabs(
                labels: [e ? 'Payments' : 'รายการจ่าย', e ? 'Print preview (selected)' : 'ตัวอย่างพิมพ์ (ที่เลือก)'],
                index: _tab,
                onChanged: (i) => setState(() {
                      _tab = i;
                      if (i == 1) {
                        _previewIds = [for (final p in sel) p['id'] as int];
                        _previewVersion++;
                      }
                    })),
          ),
          FilledButton.icon(
            onPressed: canPrint && sel.isNotEmpty && !_generating ? () => _print([for (final p in sel) p['id'] as int]) : null,
            icon: const Icon(Icons.print, size: 16),
            label: Text(e ? 'Print selected (${sel.length})' : 'พิมพ์ที่เลือก ${sel.length} ใบ'),
          ),
        ]),
        const SizedBox(height: 10),
        Expanded(
          child: Container(
            decoration: BoxDecoration(color: Colors.white, border: Border.all(color: ImKit.line), borderRadius: BorderRadius.circular(10)),
            clipBehavior: Clip.antiAlias,
            child: _tab == 1
                ? (_previewIds.isEmpty
                    ? Center(child: Text(e ? 'Tick payments on the list first' : 'ติ๊กเลือกรายการจ่ายในแท็บรายการจ่ายก่อน', style: const TextStyle(color: ImKit.ink2)))
                    : ZoomablePdfPreview(
                        documentVersion: _previewVersion,
                        build: (_) => _pdfFor(_previewIds),
                        initialPageFormat: PdfPageFormat.a4,
                        canChangeOrientation: false,
                        canDebug: false,
                        allowPrinting: canPrint,
                        allowSharing: canPrint,
                      ))
                : list.isEmpty
                    ? Center(child: Text(e ? 'No payments match the conditions' : 'ไม่พบรายการจ่ายตามเงื่อนไข', style: const TextStyle(color: ImKit.ink2)))
                    : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Container(
                          color: const Color(0xFFF6F8FA),
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          child: Row(children: [
                            Checkbox(
                                value: allOn,
                                onChanged: (v) => setState(() => v == true ? _selected.addAll(list.map((p) => p['id'] as int)) : _selected.removeAll(list.map((p) => p['id'] as int)))),
                            for (final (t, f) in [
                              (e ? 'Date / reference' : 'วันที่ / เลขที่อ้างอิง', 3),
                              (e ? 'Payee' : 'ผู้รับเงิน', 4),
                              (e ? 'Paid from' : 'บัญชีที่จ่าย', 3),
                              (e ? 'Method' : 'วิธีจ่าย', 2),
                            ])
                              Expanded(flex: f, child: Text(t, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ImKit.ink2))),
                            SizedBox(width: 120, child: Text(e ? 'Amount' : 'ยอด', textAlign: TextAlign.right, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ImKit.ink2))),
                            const SizedBox(width: 70),
                          ]),
                        ),
                        const Divider(height: 1, color: Color(0xFFDDE3EA)),
                        Expanded(
                          child: ListView.separated(
                            itemCount: list.length,
                            separatorBuilder: (_, __) => const Divider(height: 1, color: Color(0xFFEEF1F4)),
                            itemBuilder: (_, i) {
                              final p = list[i];
                              final id = p['id'] as int;
                              final on = _selected.contains(id);
                              final d = parseLocalDateNullable(p['payment_date']);
                              final fc = '${p['currency_code'] ?? ''}'.isNotEmpty && p['currency_code'] != CurrencyService.baseCode;
                              return InkWell(
                                onTap: () => setState(() => on ? _selected.remove(id) : _selected.add(id)),
                                child: Container(
                                  color: on ? th.soft : null,
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  child: Row(children: [
                                    Checkbox(value: on, onChanged: (v) => setState(() => v == true ? _selected.add(id) : _selected.remove(id))),
                                    Expanded(flex: 3, child: Text('${d == null ? '' : _dateFmt.format(d)}  ${p['ap_doc_no'] ?? p['check_no'] ?? ''}', style: const TextStyle(fontSize: 12.5))),
                                    Expanded(flex: 4, child: Text('${p['payee_code'] ?? ''}  ${_payeeName(p)}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5))),
                                    Expanded(flex: 3, child: Text(_bankLabel(p), overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5))),
                                    Expanded(
                                        flex: 2,
                                        child: Text('${(e ? p['payment_method_name_en'] : null) ?? p['payment_method_name'] ?? p['payment_method_type'] ?? ''}',
                                            overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5))),
                                    SizedBox(
                                        width: 120,
                                        child: Text('${_fmt.format(arNum(p['amount_lc']))}${fc ? '\n${p['currency_code']} ${_fmt.format(arNum(p['amount_fc']))}' : ''}',
                                            textAlign: TextAlign.right, style: const TextStyle(fontSize: 12.5, fontFeatures: [FontFeature.tabularFigures()]))),
                                    SizedBox(
                                      width: 70,
                                      child: TextButton(onPressed: canPrint && !_generating ? () => _print([id]) : null, child: Text(e ? 'Print' : 'พิมพ์', style: const TextStyle(fontSize: 12))),
                                    ),
                                  ]),
                                ),
                              );
                            },
                          ),
                        ),
                      ]),
          ),
        ),
      ]),
    );
  }

  // ── หน้า PDF ใบแจ้งชำระ (รูปแบบเดิม) ──
  Future<void> _addPageToDoc(pw.Document doc, Map<String, dynamic> data) async {
    final isEnglish = _isEnglish;
    final font = pw.Font.ttf(await rootBundle.load('assets/fonts/THSarabun.ttf'));
    final fontBold = pw.Font.ttf(await rootBundle.load('assets/fonts/THSarabun Bold.ttf'));

    final company   = (data['company']  as Map<String, dynamic>?) ?? {};
    final payment   = (data['payment']  as Map<String, dynamic>?) ?? {};
    final vendor    = (data['vendor']   as Map<String, dynamic>?) ?? {};
    final invoices  = (data['invoices'] as List?)?.cast<Map<String, dynamic>>() ?? [];

    final companyName = isEnglish && (company['company_name_en'] ?? '').toString().isNotEmpty
        ? company['company_name_en']
        : (company['company_name_th'] ?? '');
    final vendorName = isEnglish && (vendor['vendor_name_en'] ?? '').toString().isNotEmpty
        ? vendor['vendor_name_en']
        : (vendor['vendor_name_th'] ?? '');
    final bankName = isEnglish && (payment['bank_name_en'] ?? '').toString().isNotEmpty
        ? payment['bank_name_en']
        : (payment['bank_name_th'] ?? '');
    final paymentMethodName = isEnglish && (payment['payment_method_name_en'] ?? '').toString().isNotEmpty
        ? payment['payment_method_name_en']
        : (payment['payment_method_name_th'] ?? payment['payment_method_type'] ?? '');

    final payDate = parseLocalDateNullable(payment['payment_date']);

    doc.addPage(pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(24),
      build: (_) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          // Header
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(companyName, style: pw.TextStyle(font: fontBold, fontSize: 14)),
                  if ((company['address'] ?? '').toString().isNotEmpty)
                    pw.Text(company['address'] as String, style: pw.TextStyle(font: font, fontSize: 9)),
                  if ((company['tax_id'] ?? '').toString().isNotEmpty)
                    pw.Text('${isEnglish ? 'Tax ID' : 'เลขที่ผู้เสียภาษี'}: ${company['tax_id']}',
                        style: pw.TextStyle(font: font, fontSize: 9)),
                ],
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text('ใบแจ้งการชำระเงิน', style: pw.TextStyle(font: fontBold, fontSize: 16)),
                  pw.Text('Remittance Advice', style: pw.TextStyle(font: font, fontSize: 10, color: PdfColors.grey700)),
                  pw.Text('${isEnglish ? 'No.' : 'เลขที่'}: ${payment['ap_doc_no'] ?? payment['id'] ?? ''}',
                      style: pw.TextStyle(font: fontBold, fontSize: 10)),
                  if (payDate != null)
                    pw.Text('${isEnglish ? 'Date' : 'วันที่'}: ${_dateFmt.format(payDate)}',
                        style: pw.TextStyle(font: font, fontSize: 10)),
                ],
              ),
            ],
          ),
          pw.SizedBox(height: 12),
          pw.Divider(),
          pw.SizedBox(height: 8),

          // Vendor info
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(isEnglish ? 'To:' : 'เรียน / To:', style: pw.TextStyle(font: fontBold, fontSize: 10)),
                  pw.Text(vendorName, style: pw.TextStyle(font: fontBold, fontSize: 11)),
                  if ((vendor['bank_account_number'] ?? '').toString().isNotEmpty)
                    pw.Text(
                        '${isEnglish ? 'Receiving account' : 'บัญชีรับเงิน'}: '
                        '${vendor['bank_name'] ?? ''} ${vendor['bank_account_number'] ?? ''} '
                        '${vendor['bank_account_name'] ?? ''}',
                        style: pw.TextStyle(font: font, fontSize: 9)),
                ],
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text('${isEnglish ? 'Payment method' : 'วิธีการชำระ'}: $paymentMethodName',
                      style: pw.TextStyle(font: font, fontSize: 10)),
                  pw.Text(
                      '${isEnglish ? 'Paid from' : 'จ่ายจากบัญชี'}: '
                      '$bankName ${payment['bank_account_code'] ?? ''} ${payment['bank_account_number'] ?? ''}',
                      style: pw.TextStyle(font: font, fontSize: 10)),
                ],
              ),
            ],
          ),
          pw.SizedBox(height: 12),

          // Invoice table
          if (invoices.isNotEmpty)
            pw.Table(
              border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
              columnWidths: const {
                0: pw.FlexColumnWidth(2.5),
                1: pw.FlexColumnWidth(1.5),
                2: pw.FlexColumnWidth(1.5),
                3: pw.FlexColumnWidth(2),
                4: pw.FlexColumnWidth(2),
              },
              children: [
                pw.TableRow(
                  decoration: const pw.BoxDecoration(color: PdfColors.grey200),
                  children: [
                    isEnglish ? 'Invoice No.' : 'เลขที่ใบแจ้งหนี้',
                    isEnglish ? 'Invoice Date' : 'วันที่ใบ',
                    isEnglish ? 'Due Date' : 'วันครบกำหนด',
                    isEnglish ? 'Invoice Amount' : 'ยอดใบแจ้งหนี้',
                    isEnglish ? 'This Payment' : 'ชำระครั้งนี้',
                  ]
                      .map((h) => pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                          child: pw.Text(h, style: pw.TextStyle(font: fontBold, fontSize: 9))))
                      .toList(),
                ),
                ...invoices.map((inv) {
                  final invDate = parseLocalDateNullable(inv['invoice_date']);
                  final dueDate = parseLocalDateNullable(inv['due_date']);
                  return pw.TableRow(children: [
                    inv['doc_no'] ?? '',
                    invDate != null ? _dateFmt.format(invDate) : '',
                    dueDate != null ? _dateFmt.format(dueDate) : '',
                    _fmt.format((inv['total_amount'] as num?)?.toDouble() ?? 0),
                    _fmt.format((inv['this_payment'] as num?)?.toDouble() ?? 0),
                  ].map((v) => pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                      child: pw.Text(v.toString(), style: pw.TextStyle(font: font, fontSize: 9)))).toList(),
                  );
                }),
              ],
            ),
          pw.SizedBox(height: 8),

          // Total
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.end,
            children: [
              pw.Container(
                padding: const pw.EdgeInsets.all(8),
                decoration: pw.BoxDecoration(
                    color: PdfColors.blue50,
                    border: pw.Border.all(color: PdfColors.blue200)),
                child: pw.Text(
                  '${isEnglish ? 'Total payment' : 'ยอดชำระทั้งสิ้น'}: '
                  '${_fmt.format((payment['amount_lc'] as num?)?.toDouble() ?? 0)}'
                  ' ${CurrencyService.baseCode}',
                  style: pw.TextStyle(font: fontBold, fontSize: 12),
                ),
              ),
            ],
          ),
        ],
      ),
    ));
  }
}

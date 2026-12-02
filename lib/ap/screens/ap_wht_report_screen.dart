// lib/ap/screens/ap_wht_report_screen.dart — รายงานภาษีหัก ณ ที่จ่าย (ภ.ง.ด.3 / ภ.ง.ด.53) บนชุดรายงานกลาง (user 2026-12-02, project_ap_redesign_parts ส่วนที่ 1)
//   ซ้าย: เดือนภาษี + แบบ (ภ.ง.ด.53 นิติบุคคล / ภ.ง.ด.3 บุคคลธรรมดา) · ผู้ขาย (ตัวกรองมาตรฐาน AP ไม่มีประเภท — มาจากแบบ)
//         · ประเภทเงินได้/อัตรา (กรองในผล) · รวมรายจ่าย CM · เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป (ภาษีรวม ฐานภาษี ต่ออัตรา) + ตาราง / PDF ใบแนบรูปแบบเดิม / Excel
//   backend: GET /ap_wht_report (month, year, pnd_form + ตัวกรองมาตรฐาน, include_cm) — ผู้ขายไม่ระบุประเภทนับเป็นนิติบุคคล
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:provider/provider.dart';

import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_company.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../../utils/date_utils.dart';
import '../../utils/dot_matrix_pdf.dart';
import '../widgets/ap_report_kit.dart';

class _WhtRow {
  final Map<String, dynamic> j;
  _WhtRow(this.j);
  String get docNo => '${j['payment_doc_no'] ?? ''}';
  DateTime? get date => parseLocalDateNullable(j['payment_date']);
  String get code => '${j['vendor_code'] ?? ''}';
  String name(bool e) => e && '${j['vendor_name_en'] ?? ''}'.trim().isNotEmpty ? '${j['vendor_name_en']}' : '${j['vendor_name_th'] ?? ''}';
  String get taxId => '${j['tax_id'] ?? ''}';
  String? get incomeType => '${j['income_type'] ?? ''}'.isEmpty ? null : '${j['income_type']}';
  String whtType(bool e) => e && '${j['wht_type_en'] ?? ''}'.isNotEmpty ? '${j['wht_type_en']}' : '${j['wht_type'] ?? ''}';
  double get rate => arNum(j['wht_rate']);
  double get base => arNum(j['base_amount_lc']);
  double get wht => arNum(j['wht_amount_lc']);
  String get rateKey => rate % 1 == 0 ? '${rate.toInt()}%' : '${rate.toStringAsFixed(2)}%';
  String incomeLabel(bool e) {
    final t = whtType(e);
    return incomeType == null ? t : '$incomeType${t.isEmpty ? '' : ' $t'}';
  }

  /// ที่อยู่ผู้ขาย (คำนำหน้า ซ./ถ. ตามภาษา)
  String? addressLine(bool e) {
    String v(String k) => '${j[k] ?? ''}';
    final parts = <String>[
      if (v('address_no').isNotEmpty) v('address_no'),
      if (v('address_building_village').isNotEmpty) v('address_building_village'),
      if (v('address_alley').isNotEmpty) '${e ? 'Soi ' : 'ซ.'}${v('address_alley')}',
      if (v('address_road').isNotEmpty) '${e ? 'Road ' : 'ถ.'}${v('address_road')}',
      if (v('address_sub_district').isNotEmpty) v('address_sub_district'),
      if (v('address_district').isNotEmpty) v('address_district'),
      if (v('address_province').isNotEmpty) v('address_province'),
      if (v('address_zip_code').isNotEmpty) v('address_zip_code'),
    ];
    return parts.isEmpty ? null : parts.join(' ');
  }
}

class ApWhtReportScreen extends StatefulWidget {
  const ApWhtReportScreen({super.key});

  @override
  State<ApWhtReportScreen> createState() => _ApWhtReportScreenState();
}

class _ApWhtReportScreenState extends State<ApWhtReportScreen> {
  final _f = ApFilter();
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  int _month = DateTime.now().month;
  int _year = DateTime.now().year;
  String _pnd = 'pnd53'; // pnd53 / pnd3
  bool _withCm = true;
  final Set<String> _rates = {}; // อัตราที่กรอง (ว่าง = ทั้งหมด) — กรองในผล

  List<_WhtRow> _data = [];
  String _runCond = '';
  int _version = 0;

  static const _monthTh = ['', 'มกราคม', 'กุมภาพันธ์', 'มีนาคม', 'เมษายน', 'พฤษภาคม', 'มิถุนายน', 'กรกฎาคม', 'สิงหาคม', 'กันยายน', 'ตุลาคม', 'พฤศจิกายน', 'ธันวาคม'];
  static const _monthEn = ['', 'January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

  @override
  void initState() {
    super.initState();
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
      await ApFilter.loadLookups();
    } catch (ex) {
      _error = ex.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _loading = false);
  }

  String _formTitle(bool e) => _pnd == 'pnd3' ? 'ภ.ง.ด.3 ${e ? '(Individual)' : '(บุคคลธรรมดา)'}' : 'ภ.ง.ด.53 ${e ? '(Juristic person)' : '(นิติบุคคล)'}';
  String _period(bool e) => e ? '${_monthEn[_month]} B.E. ${_year + 543}' : '${_monthTh[_month]} พ.ศ. ${_year + 543}';

  Future<void> _generate() async {
    setState(() => _generating = true);
    try {
      final j = await apReportGet('ap_wht_report', {
        'month': '$_month',
        'year': '$_year',
        'pnd_form': _pnd,
        if (!_withCm) 'include_cm': 'false',
        ..._f.params(type: false),
      }) as List;
      if (!mounted) return;
      final e = _isEnglish;
      setState(() {
        _data = [for (final x in j) _WhtRow(Map<String, dynamic>.from(x as Map))];
        _rates.removeWhere((r) => !_data.any((d) => d.rateKey == r));
        _generated = true;
        _runCond = [
          '${e ? 'Month' : 'เดือน'} ${_period(e)}',
          _formTitle(e),
          _f.label(e),
          if (!_withCm) e ? 'Excluding CM payments' : 'ไม่รวมรายจ่าย CM',
        ].join('  |  ');
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  List<_WhtRow> get _shown => _rates.isEmpty ? _data : _data.where((d) => _rates.contains(d.rateKey)).toList();

  Map<String, dynamic> _presetNow() => {..._f.toPreset(), 'pnd': _pnd, 'cm': _withCm};

  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      _f.applyPreset(p);
      _pnd = '${p['pnd'] ?? 'pnd53'}';
      _withCm = p['cm'] != false;
    });
    _generate();
  }

  Widget _drop<T>(T value, List<(T, String)> items, ValueChanged<T> on) => DropdownButtonFormField<T>(
        value: value,
        isDense: true,
        isExpanded: true,
        decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 9)),
        items: [for (final x in items) DropdownMenuItem(value: x.$1, child: Text(x.$2, style: const TextStyle(fontSize: 12.5)))],
        onChanged: (v) => on(v ?? value),
      );

  List<Widget> _filters(bool e) {
    final y = DateTime.now().year;
    return [
      ReportFilterCard(no: 1, title: e ? 'Tax month' : 'เดือนภาษี', color: ImKit.gDoc, children: [
        Row(children: [
          Expanded(child: _drop<int>(_month, [for (var i = 1; i <= 12; i++) (i, e ? _monthEn[i] : _monthTh[i])], (v) => setState(() => _month = v))),
          const SizedBox(width: 6),
          Expanded(child: _drop<int>(_year, [for (var i = y - 3; i <= y + 1; i++) (i, e ? '$i' : '${i + 543}')], (v) => setState(() => _year = v))),
        ]),
        ReportLabel(e ? 'Form' : 'แบบ'),
        ReportSeg<String>(options: [('pnd53', e ? 'PND 53 juristic' : 'ภ.ง.ด.53 นิติบุคคล'), ('pnd3', e ? 'PND 3 individual' : 'ภ.ง.ด.3 บุคคลธรรมดา')], value: _pnd, onChanged: (v) => setState(() => _pnd = v)),
      ]),
      ApFilterCard(filter: _f, no: 2, isEnglish: e, onChanged: () => setState(() {}), showType: false),
      ReportFilterCard(no: 3, title: e ? 'Withholding tax' : 'ภาษีหัก ณ ที่จ่าย', color: ImKit.gFin, children: [
        if (_generated && _data.isNotEmpty) ...[
          ReportLabel(e ? 'Rate (filters the result)' : 'อัตรา (กรองในผล)'),
          Wrap(spacing: 4, runSpacing: 4, children: [
            ReportChip(e ? 'All' : 'ทั้งหมด', _rates.isEmpty, () => setState(() {
                  _rates.clear();
                  _version++;
                })),
            for (final r in {for (final d in _data) d.rateKey})
              ReportChip(r, _rates.contains(r), () => setState(() {
                    _rates.contains(r) ? _rates.remove(r) : _rates.add(r);
                    _version++;
                  })),
          ]),
        ],
        ReportCheck(e ? 'Include CM payments' : 'รวมรายจ่ายจากเงินสด/ธนาคาร (CM)', _withCm, (v) => setState(() => _withCm = v),
            hint: e ? 'not when filtering by group or currency' : 'ไม่รวมเมื่อกรองกลุ่มหรือสกุลเงิน'),
      ]),
      ReportFilterCard(no: 4, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
        ReportPresetBar(reportKey: 'ap_wht', current: _presetNow, onApply: _applyPreset),
      ]),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Withholding Tax Report' : 'รายงานภาษีหัก ณ ที่จ่าย'));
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
    final list = _shown;
    final base = list.fold(0.0, (s, d) => s + d.base), wht = list.fold(0.0, (s, d) => s + d.wht);
    final byRate = <String, (double, double)>{};
    for (final d in list) {
      final x = byRate[d.rateKey] ?? (0.0, 0.0);
      byRate[d.rateKey] = (x.$1 + d.base, x.$2 + d.wht);
    }
    final payees = {for (final d in list) d.code.isEmpty ? d.name(e) : d.code}.length;
    final rows = <ArRow>[
      for (var i = 0; i < list.length; i++)
        ArRow(ArRowKind.detail, [
          '${i + 1}',
          '${list[i].taxId}${'${list[i].j['tax_branch_code'] ?? ''}'.isEmpty ? '' : ' · ${list[i].j['tax_branch_code']}'}',
          '${list[i].code.isEmpty ? '' : '${list[i].code}  '}${list[i].name(e)}',
          list[i].date == null ? '' : arDmy.format(list[i].date!),
          list[i].incomeLabel(e),
          list[i].rate,
          list[i].base,
          list[i].wht,
          list[i].docNo,
        ], customerCode: list[i].code.isEmpty ? null : list[i].code, customerName: list[i].name(e)),
      ArRow(ArRowKind.total, [e ? 'Grand total (${list.length})' : 'รวมทั้งสิ้น (${list.length} รายการ)', '', '', '', '', null, base, wht, '']),
    ];
    final kpis = [
      ImKpi(e ? 'Tax withheld' : 'ภาษีหักรวม', arMoney.format(wht), e ? '${list.length} lines' : '${list.length} รายการ'),
      ImKpi(e ? 'Amount paid (tax base)' : 'เงินที่จ่าย (ฐานภาษี)', arMoney.format(base), e ? '$payees payees' : '$payees ผู้รับ'),
      for (final r in byRate.entries.take(3))
        ImKpi(r.key, arMoney.format(r.value.$2), arMoney.format(r.value.$1), onTap: () => setState(() {
              _rates
                ..clear()
                ..add(r.key);
              _version++;
            })),
    ];
    return ArReportResult(
      key: const ValueKey('wht'),
      kpis: kpis,
      cols: [
        ArCol(e ? 'No.' : 'ลำดับ', 1.6),
        ArCol(e ? 'Tax ID / branch' : 'เลขผู้เสียภาษี / สาขา', 5),
        ArCol(e ? 'Payee' : 'ชื่อผู้มีเงินได้', 9),
        ArCol(e ? 'Paid on' : 'วันที่จ่าย', 3.4),
        ArCol(e ? 'Income type' : 'ประเภทเงินได้', 6),
        ArCol(e ? 'Rate' : 'อัตรา', 2.2, fmt: ArFmt.pct),
        ArCol(e ? 'Amount paid' : 'เงินที่จ่าย', 4.4, fmt: ArFmt.money),
        ArCol(e ? 'Tax withheld' : 'ภาษีที่หัก', 4, fmt: ArFmt.money),
        ArCol(e ? 'Document' : 'เลขที่เอกสาร', 4),
      ],
      rows: rows,
      title: title,
      fileTh: 'รายงานภาษีหัก ณ ที่จ่าย ${_pnd == 'pnd3' ? 'ภงด3' : 'ภงด53'}',
      fileEn: _pnd == 'pnd3' ? 'ApWhtPnd3' : 'ApWhtPnd53',
      condition: '$_runCond${_rates.isEmpty ? '' : '  |  ${e ? 'Rate' : 'อัตรา'}: ${_rates.join(', ')}'}',
      summary: e
          ? '${list.length} lines · paid ${arMoney.format(base)} · tax withheld ${arMoney.format(wht)}'
          : '${list.length} รายการ · เงินที่จ่าย ${arMoney.format(base)} · ภาษีที่หัก ${arMoney.format(wht)}',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      pdfBuilder: _attachmentPdf,
      emptyText: e ? 'No withholding tax in this month' : 'ไม่พบรายการภาษีหัก ณ ที่จ่ายในเดือนที่เลือก',
      onCustomer: (code, name) => showApVendorMovement(context, code: code, name: name, from: DateTime(_year, _month, 1), to: DateTime(_year, _month + 1, 0), isEnglish: e),
    );
  }

  // ── PDF ใบแนบรูปแบบเดิม (ภ.ง.ด.) ──
  Future<Uint8List> _attachmentPdf(PdfPageFormat format) async {
    final e = _isEnglish;
    final data = _shown;
    final doc = pw.Document();
    final font = pw.Font.ttf(await rootBundle.load('assets/fonts/THSarabun.ttf'));
    final fontBold = pw.Font.ttf(await rootBundle.load('assets/fonts/THSarabun Bold.ttf'));
    final companyName = _company?.displayName(e) ?? (e ? '(No company name)' : '(ไม่ระบุชื่อบริษัท)');
    final printDate = DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now());
    final fmt = NumberFormat('#,##0.00');
    pw.TextStyle tN(double fs) => pw.TextStyle(font: font, fontSize: fs);
    pw.TextStyle tB(double fs) => pw.TextStyle(font: fontBold, fontSize: fs);

    const mg = 16.0, hp = 3.0, vp = 2.5;
    const cHdr = PdfColor(0.82, 0.91, 0.96);
    const cStripe = PdfColor(0.97, 0.97, 0.97);
    const cTotal = PdfColor(0.65, 0.81, 0.93);
    const cBorder = PdfColors.grey400;
    final pageW = PdfPageFormat.a4.landscape.width - mg * 2;
    final wNo = pageW * 0.04, wName = pageW * 0.18, wTaxId = pageW * 0.12, wDate = pageW * 0.08, wIncome = pageW * 0.15;
    final wRate = pageW * 0.07, wBase = pageW * 0.16, wWht = pageW * 0.12, wDoc = pageW * 0.08;

    pw.Widget cell(double w, String t, pw.TextStyle s, {pw.TextAlign a = pw.TextAlign.left, PdfColor? bg}) => pw.Container(
          width: w,
          color: bg,
          padding: const pw.EdgeInsets.symmetric(horizontal: hp, vertical: vp),
          child: pw.Text(t, style: s, textAlign: a, softWrap: true, maxLines: 3),
        );

    pw.Widget hdrRow() => pw.Container(
          color: cHdr,
          child: pw.Row(children: [
            cell(wNo, e ? 'No.' : 'ลำดับ', tB(8), a: pw.TextAlign.center),
            cell(wName, e ? 'Name-Address' : 'ชื่อ-ที่อยู่', tB(8)),
            cell(wTaxId, e ? 'Tax ID' : 'เลขผู้เสียภาษี', tB(8), a: pw.TextAlign.center),
            cell(wDate, e ? 'Payment Date' : 'วันที่จ่าย', tB(8), a: pw.TextAlign.center),
            cell(wIncome, e ? 'Income Type' : 'ประเภทเงินได้', tB(8)),
            cell(wRate, e ? 'Tax\nRate (%)' : 'อัตรา\nภาษี (%)', tB(8), a: pw.TextAlign.center),
            cell(wBase, e ? 'Amount Paid' : 'จำนวนเงินที่จ่าย', tB(8), a: pw.TextAlign.right),
            cell(wWht, e ? 'Tax Withheld\n& Remitted' : 'ภาษีที่หัก\nและนำส่ง', tB(8), a: pw.TextAlign.right),
            cell(wDoc, e ? 'Document No.' : 'เลขที่เอกสาร', tB(8)),
          ]),
        );

    double totalBase = 0, totalWht = 0;
    final rows = <pw.Widget>[];
    for (var i = 0; i < data.length; i++) {
      final r = data[i];
      totalBase += r.base;
      totalWht += r.wht;
      final addr = r.addressLine(e);
      rows.add(pw.Container(
        color: i.isOdd ? cStripe : null,
        decoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: cBorder, width: 0.3))),
        child: pw.Row(children: [
          cell(wNo, '${i + 1}', tN(8), a: pw.TextAlign.center),
          cell(wName, addr == null ? r.name(e) : '${r.name(e)}\n$addr', tN(8)),
          // THSarabun ไม่มีขีดยาว — ใช้ '-' แทน (เดิมพิมพ์ออกมาเป็นกล่อง)
          cell(wTaxId, r.taxId.isEmpty ? '-' : r.taxId, tN(8), a: pw.TextAlign.center),
          cell(wDate, r.date == null ? '' : arDmy.format(r.date!), tN(8), a: pw.TextAlign.center),
          cell(wIncome, r.incomeType == null ? r.whtType(e) : '${r.incomeType}${r.whtType(e).isEmpty ? '' : '\n${r.whtType(e)}'}', tN(8)),
          cell(wRate, r.rate > 0 ? r.rateKey : '-', tN(8), a: pw.TextAlign.center),
          cell(wBase, fmt.format(r.base), tN(8), a: pw.TextAlign.right),
          cell(wWht, fmt.format(r.wht), tN(8), a: pw.TextAlign.right),
          cell(wDoc, r.docNo, tN(8)),
        ]),
      ));
    }
    rows.add(pw.Container(
      color: cTotal,
      child: pw.Row(children: [
        cell(wNo + wName + wTaxId + wDate + wIncome + wRate, e ? 'Grand Total  ${data.length} items' : 'รวมทั้งสิ้น  ${data.length} รายการ', tB(8), a: pw.TextAlign.right),
        cell(wBase, fmt.format(totalBase), tB(8), a: pw.TextAlign.right),
        cell(wWht, fmt.format(totalWht), tB(8), a: pw.TextAlign.right),
        cell(wDoc, '', tN(8)),
      ]),
    ));

    doc.addPage(pw.MultiPage(
      pageFormat: dotMatrixPage(PdfPageFormat.a4.landscape),
      theme: pw.ThemeData.withFont(base: font, bold: fontBold),
      margin: const pw.EdgeInsets.all(mg),
      header: (ctx) => pw.Column(children: [
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
          pw.Expanded(flex: 3, child: pw.Text(companyName, style: tN(11))),
          pw.Expanded(
              flex: 6,
              child: pw.Text(
                e
                    ? 'Withholding Tax Certificate  ${_formTitle(e)}\nMonth: ${_period(e)}'
                    : 'หนังสือรับรองการหักภาษี ณ ที่จ่าย  ${_formTitle(e)}\nเดือน: ${_period(e)}',
                textAlign: pw.TextAlign.center,
                style: tB(13),
              )),
          pw.Expanded(
              flex: 3,
              child: pw.Text(e ? 'Page ${ctx.pageNumber}/${ctx.pagesCount}' : 'หน้า ${ctx.pageNumber}/${ctx.pagesCount}', textAlign: pw.TextAlign.right, style: tN(10))),
        ]),
        pw.SizedBox(height: 2),
        pw.Row(children: [
          pw.Expanded(child: pw.Text(_f.label(e), style: tN(9))),
          pw.Text(e ? 'Printed by $_userName  |  Printed $printDate' : 'พิมพ์โดย $_userName  |  พิมพ์เมื่อ $printDate', style: tN(9)),
        ]),
        pw.SizedBox(height: 4),
        hdrRow(),
      ]),
      build: (_) => rows,
    ));
    return doc.save();
  }
}

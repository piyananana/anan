// lib/ap/utils/ap_wht_filing_pdf.dart — PDF สรุปแบบ + ใบแนบ ภ.ง.ด.3 / ภ.ง.ด.53 (user 2026-12-13)
//   ข้อมูลจาก GET /ap_wht_filing/:id (filing + records) · ใบแนบ 6 รายต่อแผ่น รายละไม่เกิน 3 ประเภทเงินได้ ตามแบบของกรมสรรพากร
//   หน้าแรก = สรุปยอดตามแบบ + ผลการยื่น (เลขที่ใบเสร็จของกรมสรรพากร) · ไฟล์นี้ไม่พึ่งบริการอื่น ทดสอบด้วย flutter test ได้
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

final _fmt = NumberFormat('#,##0.00', 'en_US');
const _monthTh = ['', 'มกราคม', 'กุมภาพันธ์', 'มีนาคม', 'เมษายน', 'พฤษภาคม', 'มิถุนายน', 'กรกฎาคม', 'สิงหาคม', 'กันยายน', 'ตุลาคม', 'พฤศจิกายน', 'ธันวาคม'];
const _monthEn = ['', 'January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
double _n(dynamic v) => v is num ? v.toDouble() : (double.tryParse('${v ?? ''}') ?? 0);
DateTime? _d(dynamic v) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch('${v ?? ''}');
  return m == null ? null : DateTime(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
}

String _taxId(String v) {
  final d = v.replaceAll(RegExp(r'\D'), '');
  if (d.length != 13) return v;
  return '${d[0]}-${d.substring(1, 5)}-${d.substring(5, 10)}-${d.substring(10, 12)}-${d[12]}';
}

String _kindOf(bool e, int ft) => ft == 0 ? (e ? 'Normal filing' : 'ยื่นปกติ') : (e ? 'Additional filing no. $ft' : 'ยื่นเพิ่มเติมครั้งที่ $ft');

/// PDF สรุปแบบ + ใบแนบ ภ.ง.ด.3/53 (6 รายต่อแผ่น รายละ 3 ประเภทเงินได้) จากผล GET /ap_wht_filing/:id — แยกออกมาให้ทดสอบได้
Future<Uint8List> whtFilingAttachmentPdf(Map<String, dynamic> f, List<Map<String, dynamic>> recs, {required bool isEnglish, required String company, required String userName}) async {
  final e = isEnglish;
  final font = pw.Font.ttf(await rootBundle.load('assets/fonts/THSarabun.ttf'));
  final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/THSarabun Bold.ttf'));
  pw.TextStyle tN(double s) => pw.TextStyle(font: font, fontSize: s);
  pw.TextStyle tB(double s) => pw.TextStyle(font: bold, fontSize: s);
  final p3 = f['pnd_form'] == 'pnd3';
  final formTh = p3 ? 'ภ.ง.ด.3' : 'ภ.ง.ด.53';
  final formEn = p3 ? 'PND 3' : 'PND 53';
  final ft = (f['form_type'] as num).toInt();
  final m = (f['tax_month'] as num).toInt(), y = (f['tax_year'] as num).toInt();
  final nid = _taxId('${f['nid'] ?? ''}');
  final branch = '${f['branch_no'] ?? '000000'}'.padLeft(6, '0').substring(1); // แบบพิมพ์ใช้สาขา 5 หลัก
  final period = e ? '${_monthEn[m]} $y' : '${_monthTh[m]} พ.ศ. ${y + 543}';
  String dmy(String? s) {
    final d = _d(s);
    return d == null ? '' : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${e ? d.year : d.year + 543}';
  }

  const per = 6;
  final sheets = (recs.length / per).ceil().clamp(1, 9999);
  final totAmt = _n(f['total_amount']), totTax = _n(f['total_tax']), sur = _n(f['surcharge']);
  final doc = pw.Document();
  final secs = p3 ? ['มาตรา 3 เตรส', 'มาตรา 48 ทวิ', 'มาตรา 50 (3) (4) (5)'] : ['มาตรา 3 เตรส', 'มาตรา 65 จัตวา', 'มาตรา 69 ทวิ'];
  final secsEn = p3 ? ['Section 3 ter', 'Section 48 bis', 'Section 50 (3)(4)(5)'] : ['Section 3 ter', 'Section 65 quater', 'Section 69 bis'];
  String box(dynamic v) => v == true ? '[X]' : '[  ]';

  // หน้า 1: สรุปรายการภาษีที่นำส่ง + ผลการยื่น/ใบเสร็จ
  pw.Widget kv(String k, String v, {bool b = false}) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 3),
        child: pw.Row(children: [pw.SizedBox(width: 330, child: pw.Text(k, style: b ? tB(14) : tN(14))), pw.Expanded(child: pw.Text(v, style: b ? tB(14) : tN(14), textAlign: pw.TextAlign.right))]),
      );
  doc.addPage(pw.Page(
    pageFormat: PdfPageFormat.a4.landscape,
    margin: const pw.EdgeInsets.all(28),
    build: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
        pw.Text(e ? 'Summary of withholding tax remitted - $formEn' : 'สรุปรายการภาษีที่นำส่ง - แบบ $formTh', style: tB(20)),
        pw.Text(e ? _kindOf(true, ft) : _kindOf(false, ft), style: tB(16)),
      ]),
      pw.SizedBox(height: 6),
      pw.Text(company, style: tB(15)),
      pw.Text('${e ? 'Tax ID of withholding agent' : 'เลขประจำตัวผู้เสียภาษีอากร (ของผู้มีหน้าที่หักภาษี ณ ที่จ่าย)'}  $nid    ${e ? 'Branch' : 'สาขาที่'} $branch', style: tN(14)),
      pw.Text('${e ? 'Tax month' : 'เดือนที่จ่ายเงินได้'}  $period', style: tN(14)),
      pw.Text(
          '${e ? 'Remitted under' : 'นำส่งภาษีตาม'}  ${box(f['section1'])} ${e ? secsEn[0] : secs[0]}   ${box(f['section2'])} ${e ? secsEn[1] : secs[1]}   ${box(f['section3'])} ${e ? secsEn[2] : secs[2]}',
          style: tN(14)),
      pw.SizedBox(height: 10),
      pw.Container(
        width: 560,
        padding: const pw.EdgeInsets.all(10),
        decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.grey600, width: 0.6)),
        child: pw.Column(children: [
          kv(e ? 'Attachment: payees' : 'ใบแนบ จำนวนราย', '${recs.length} ${e ? 'payees' : 'ราย'}  /  $sheets ${e ? 'sheets' : 'แผ่น'}'),
          kv(e ? '1. Total income paid' : '1. รวมยอดเงินได้ทั้งสิ้น', _fmt.format(totAmt)),
          kv(e ? '2. Total tax remitted' : '2. รวมยอดภาษีที่นำส่งทั้งสิ้น', _fmt.format(totTax)),
          kv(e ? '3. Surcharge (if any)' : '3. เงินเพิ่ม (ถ้ามี)', _fmt.format(sur)),
          kv(e ? '4. Total tax and surcharge (2 + 3)' : '4. รวมยอดภาษีที่นำส่งทั้งสิ้น และเงินเพิ่ม (2. + 3.)', _fmt.format(totTax + sur), b: true),
        ]),
      ),
      pw.SizedBox(height: 12),
      pw.Text(e ? 'Filing result (Revenue Department)' : 'ผลการยื่นแบบ (กรมสรรพากร)', style: tB(15)),
      pw.Container(
        width: 560,
        padding: const pw.EdgeInsets.all(10),
        decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.grey600, width: 0.6)),
        child: f['status'] == 'Filed'
            ? pw.Column(children: [
                kv(e ? 'Filing date / reference no.' : 'วันที่ยื่นแบบ / เลขอ้างอิง', '${dmy(f['filed_date'])}   ${f['rd_ref_no'] ?? ''}'),
                kv(e ? 'RD receipt no. / date' : 'เลขที่ใบเสร็จรับเงิน / วันที่', '${f['rd_receipt_no']}   ${dmy(f['rd_receipt_date'])}', b: true),
                kv(e ? 'Penalty' : 'เบี้ยปรับ', _fmt.format(_n(f['penalty']))),
                kv(e ? 'Amount paid per receipt' : 'ยอดชำระตามใบเสร็จ', _fmt.format(_n(f['paid_amount'])), b: true),
              ])
            : pw.Text(e ? 'Not filed yet - record the RD receipt after filing.' : 'ยังไม่ได้บันทึกการยื่น - บันทึกเลขที่ใบเสร็จของกรมสรรพากรหลังยื่นแบบ', style: tN(14)),
      ),
      pw.Spacer(),
      pw.Text('${e ? 'Printed by' : 'พิมพ์โดย'} $userName  ${e ? 'Printed' : 'พิมพ์เมื่อ'} ${DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now())}', style: tN(11)),
    ]),
  ));

  // ใบแนบ
  const cw = [28.0, 250.0, 40.0, 56.0, 120.0, 40.0, 88.0, 88.0, 40.0];
  const rowH = 12.5;
  pw.Widget c(String t, double w, pw.TextStyle s, {pw.TextAlign a = pw.TextAlign.left, double? h}) =>
      pw.Container(width: w, height: h, padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 1), child: pw.Text(t, style: s, textAlign: a, maxLines: 4));
  final border = pw.BoxDecoration(border: pw.Border.all(color: PdfColors.grey700, width: 0.5));
  final hdr = [
    e ? 'No.' : 'ลำดับที่',
    e ? 'Tax ID / name / address of payee' : 'เลขประจำตัวผู้เสียภาษีอากร / ชื่อ / ที่อยู่ ของผู้มีเงินได้',
    e ? 'Branch' : 'สาขาที่',
    e ? 'Date paid' : 'วัน เดือน ปี ที่จ่าย',
    e ? 'Income type' : 'ประเภทเงินได้',
    e ? 'Rate %' : 'อัตราภาษี ร้อยละ',
    e ? 'Amount paid' : 'จำนวนเงินที่จ่าย แต่ละประเภท',
    e ? 'Tax withheld & remitted' : 'จำนวนเงินภาษีที่หัก และนำส่งในครั้งนี้',
    e ? 'Cond.' : 'เงื่อนไข',
  ];
  for (var sh = 0; sh < sheets; sh++) {
    final part = recs.skip(sh * per).take(per).toList();
    double pAmt = 0, pTax = 0;
    final rows = <pw.Widget>[];
    for (final rec in part) {
      final items = (rec['items'] as List).cast<Map<String, dynamic>>();
      for (final it in items) {
        pAmt += _n(it['amount']);
        pTax += _n(it['tax']);
      }
      final name = [rec['title'] == '-' ? '' : rec['title'], rec['first'], rec['last']].where((x) => '${x ?? ''}'.isNotEmpty).join(' ');
      const h = rowH * 3 + 4;
      pw.Widget col(double w, String Function(Map<String, dynamic>) v, {pw.TextAlign a = pw.TextAlign.left}) => pw.Container(
            width: w,
            height: h,
            decoration: border,
            child: pw.Column(children: [for (var k = 0; k < 3; k++) c(k < items.length ? v(items[k]) : '', w, tN(11), a: a, h: rowH)]),
          );
      rows.add(pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Container(width: cw[0], height: h, decoration: border, child: c('${rec['seq']}', cw[0], tN(11), a: pw.TextAlign.center)),
        pw.Container(
          width: cw[1],
          height: h,
          decoration: border,
          padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 1),
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text(_taxId('${rec['tax_id']}'), style: tB(11)),
            pw.Text(name, style: tN(11), maxLines: 1),
            pw.Text('${rec['address'] ?? ''}', style: tN(10), maxLines: 2),
          ]),
        ),
        pw.Container(width: cw[2], height: h, decoration: border, child: c('${rec['payee_branch'] ?? ''}', cw[2], tN(11), a: pw.TextAlign.center)),
        col(cw[3], (it) => dmy(it['paid_date']), a: pw.TextAlign.center),
        col(cw[4], (it) => '${it['income_type'] ?? ''}'),
        col(cw[5], (it) => _n(it['rate']).toStringAsFixed(2), a: pw.TextAlign.center),
        col(cw[6], (it) => _fmt.format(_n(it['amount'])), a: pw.TextAlign.right),
        col(cw[7], (it) => _fmt.format(_n(it['tax'])), a: pw.TextAlign.right),
        col(cw[8], (it) => '${it['pay_con'] ?? 1}', a: pw.TextAlign.center),
      ]));
    }
    final wLeft = cw.take(6).fold(0.0, (a, b) => a + b);
    doc.addPage(pw.Page(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: const pw.EdgeInsets.all(22),
      build: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Text(e ? 'Attachment $formEn' : 'ใบแนบ $formTh', style: tB(22)),
          pw.SizedBox(width: 16),
          pw.Expanded(
            child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.Text('${e ? 'Tax ID of withholding agent' : 'เลขประจำตัวผู้เสียภาษีอากร (ของผู้มีหน้าที่หักภาษี ณ ที่จ่าย)'}  $nid   ${e ? 'Branch' : 'สาขาที่'} $branch', style: tB(13)),
              pw.Text('$company   ${e ? 'Tax month' : 'เดือนที่จ่ายเงินได้'} $period   (${_kindOf(e, ft)})', style: tN(13)),
            ]),
          ),
          pw.Text(e ? 'Sheet ${sh + 1} of $sheets' : 'แผ่นที่ ${sh + 1} ในจำนวน $sheets แผ่น', style: tB(13)),
        ]),
        pw.SizedBox(height: 6),
        pw.Container(
          width: cw.fold<double>(0, (x, y) => x + y),
          color: PdfColors.grey200,
          child: pw.Row(children: [
            for (var k = 0; k < hdr.length; k++) pw.Container(width: cw[k], height: 30, decoration: border, alignment: pw.Alignment.center, child: c(hdr[k], cw[k], tB(10.5), a: pw.TextAlign.center))
          ]),
        ),
        ...rows,
        pw.Row(children: [
          pw.Container(
              width: wLeft,
              height: 18,
              decoration: border,
              alignment: pw.Alignment.centerRight,
              child: c(e ? 'Sheet total (add to other sheets, if any)' : 'รวมยอดเงินได้และภาษีที่นำส่ง (นำไปรวมกับใบแนบ $formTh แผ่นอื่น (ถ้ามี))', wLeft, tB(11), a: pw.TextAlign.right)),
          pw.Container(width: cw[6], height: 18, decoration: border, child: c(_fmt.format(pAmt), cw[6], tB(11), a: pw.TextAlign.right)),
          pw.Container(width: cw[7], height: 18, decoration: border, child: c(_fmt.format(pTax), cw[7], tB(11), a: pw.TextAlign.right)),
          pw.Container(width: cw[8], height: 18, decoration: border),
        ]),
        pw.Spacer(),
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          pw.Text(
              e
                  ? 'Condition: 1 = withheld at source, 2 = paid by payer every time, 3 = paid by payer once'
                  : 'เงื่อนไขการหักภาษี ให้กรอกดังนี้  หัก ณ ที่จ่าย กรอก 1  ·  ออกให้ตลอดไป กรอก 2  ·  ออกให้ครั้งเดียว กรอก 3',
              style: tN(11)),
          pw.Column(children: [
            pw.Text(e ? 'Signed ..................................................... Payer' : 'ลงชื่อ ..................................................... ผู้จ่ายเงิน', style: tN(12)),
            pw.Text('( ..................................................... )', style: tN(12)),
            pw.Text(e ? 'Position .....................................................' : 'ตำแหน่ง .....................................................', style: tN(12)),
            pw.Text(e ? 'Filed on ...... / ...... / ............' : 'ยื่นวันที่ ...... เดือน .................. พ.ศ. ............', style: tN(12)),
          ]),
        ]),
      ]),
    ));
  }
  return doc.save();
}

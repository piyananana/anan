// lib/vt/utils/vt_vat_form_pdf.dart — รายงานภาษีขาย / ภาษีซื้อ แบบฟอร์มกระดาษ (user 2026-12-11)
//
// ตามรูปแบบรายงานเดิมที่พิมพ์ลงกระดาษต่อเนื่อง 15" x 11":
//   หัว: ชื่อผู้ประกอบการ / ชื่อสถานที่ประกอบการ (ที่อยู่ 2 บรรทัด) · ชื่อรายงานกลางหน้า · เดือน ปี · หน้าที่ · เลขประจำตัวผู้เสียภาษี
//   ตาราง: เลขที่ | ใบกำกับภาษี (วันที่ ประเภท เลขที่เอกสาร) | [ภาษีซื้อ: ใบสำคัญ (วันที่ เลขที่ใบสำคัญ)] |
//          รายละเอียดผู้ซื้อ/ผู้ขาย (เลขประจำตัวผู้เสียภาษี สนญ./สาขา ชื่อ) | รายละเอียด | มูลค่าสินค้าหรือบริการ |
//          จำนวนเงินภาษีมูลค่าเพิ่ม | มูลค่าสินค้ายกเว้นภาษี | จำนวนเงินรวม | หมายเหตุ
//   แถวคงที่ต่อหน้า เส้นแนวตั้งยาวถึงท้ายตาราง · หน้า 2 เป็นต้นไปขึ้นต้นด้วย B/F (ยอดยกมา) · ท้ายทุกหน้า "รวม" = ยอดสะสมถึงหน้านั้น
// ขนาดหน้า: A4 แนวนอน (เลเซอร์) — เลือก Dot matrix 15x11 ในหน้าตัวอย่างพิมพ์ ระบบแบ่งหน้าตามความยาวกระดาษ (dotMatrixPage) แล้วขยายเต็มกว้าง 15"
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../utils/dot_matrix_pdf.dart';

class VatFormCol {
  final String label;
  final double w;
  final bool right;
  final String? group; // หัวกลุ่ม (แถวบน) — null = หัวคอลัมน์สูง 2 แถว
  const VatFormCol(this.label, this.w, {this.right = false, this.group});
}

/// dd/MM/yy จากสตริง 'YYYY-MM-DD' (แยกสตริงตรง ไม่ผ่าน DateTime — กันวันเลื่อนตามเขตเวลา)
String vatFormDate(Object? v) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch('${v ?? ''}');
  return m == null ? '' : '${m[3]}/${m[2]}/${m[1]!.substring(2)}';
}

double _n(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;

/// ยอดต่อแถวตามช่องของแบบฟอร์ม: ยกเว้นภาษี → ช่อง "มูลค่าสินค้ายกเว้นภาษี", อัตราปกติ/0% → "มูลค่าสินค้าหรือบริการ"
({double base, double vat, double exempt}) vatFormAmounts(Map<String, dynamic> r) {
  final exempt = r['category'] == 'EXEMPT';
  final b = _n(r['base_amount']);
  return (base: exempt ? 0 : b, vat: _n(r['vat_amount']), exempt: exempt ? b : 0);
}

/// หมายเหตุบนแบบฟอร์ม: ใบลดหนี้/เพิ่มหนี้, ยกเลิกข้ามเดือน, อัตรา 0% (ป้ายตรวจข้อมูลไม่พิมพ์)
String vatFormNote(Map<String, dynamic> r, bool e) {
  final f = [for (final x in (r['flags'] as List? ?? const [])) '$x'];
  return [
    if (f.contains('VOID_REVERSAL')) e ? 'Void ${vatFormDate(r['original_date'])}' : 'ยกเลิก ${vatFormDate(r['original_date'])}',
    if (f.contains('CREDIT')) '${e ? (r['doc_name_eng'] ?? r['doc_name_thai'] ?? 'Credit note') : (r['doc_name_thai'] ?? 'ใบลดหนี้')}',
    if (r['category'] == 'ZERO') '0%',
  ].join(' ');
}

String vatFormBranch(Object? code, bool e) {
  final c = '${code ?? ''}'.trim();
  return c.isEmpty || c == '00000' ? (e ? 'HO' : 'สนญ.') : c;
}

List<VatFormCol> vatFormCols(bool input, bool e) {
  final inv = e ? 'Tax invoice' : 'ใบกำกับภาษี';
  final vou = e ? 'Voucher' : 'ใบสำคัญ';
  final party = input ? (e ? 'Seller / service provider' : 'รายละเอียดผู้ขาย/ผู้ให้บริการ') : (e ? 'Buyer / service recipient' : 'รายละเอียดผู้ซื้อ/ผู้รับบริการ');
  return [
    VatFormCol(e ? 'No.' : 'เลขที่', 3),
    VatFormCol(e ? 'Date' : 'วันที่', 5, group: inv),
    VatFormCol(e ? 'Type' : 'ประเภท', 3.4, group: inv),
    VatFormCol(e ? 'Document no.' : 'เลขที่เอกสาร', input ? 10 : 8.5, group: inv),
    if (input) ...[
      VatFormCol(e ? 'Date' : 'วันที่', 5, group: vou),
      VatFormCol(e ? 'Voucher no.' : 'เลขที่\nใบสำคัญ', 7, group: vou),
    ],
    VatFormCol(e ? 'Tax ID' : 'เลขประจำตัวผู้\nเสียภาษี', 9, group: party),
    VatFormCol(e ? 'HO/Br.' : 'สนญ.\nสาขา', 3.8, group: party),
    VatFormCol(input ? (e ? 'Seller name' : 'ชื่อผู้ขาย/ผู้ให้บริการ') : (e ? 'Buyer name' : 'ชื่อผู้ซื้อ/ผู้รับบริการ'), input ? 17 : 21, group: party),
    VatFormCol(e ? 'Description' : 'รายละเอียด', input ? 14 : 17),
    VatFormCol(e ? 'Goods/services\nvalue' : 'มูลค่าสินค้า\nหรือบริการ', 8.5, right: true),
    VatFormCol(e ? 'VAT\namount' : 'จำนวนเงิน\nภาษีมูลค่าเพิ่ม', 7.6, right: true),
    VatFormCol(e ? 'Exempt\nvalue' : 'มูลค่าสินค้า\nยกเว้นภาษี', 7.2, right: true),
    VatFormCol(e ? 'Total amount' : 'จำนวนเงินรวม', 8.5, right: true),
    VatFormCol(e ? 'Remark' : 'หมายเหตุ', input ? 6 : 7.5),
  ];
}

/// เซลล์ของแถวรายการตามลำดับคอลัมน์ vatFormCols
List<String> vatFormCells(Map<String, dynamic> r, int seq, bool input, bool e, String Function(double) money) {
  final a = vatFormAmounts(r);
  String m(double v) => v.abs() < 0.005 ? '' : money(v);
  return [
    '$seq',
    vatFormDate(r['tax_invoice_date']),
    '${r['doc_code'] ?? ''}',
    '${r['tax_invoice_no'] ?? ''}',
    if (input) ...[vatFormDate(r['doc_date']), '${r['doc_no'] ?? ''}'],
    '${r['entity_tax_id'] ?? ''}'.replaceAll(RegExp(r'[^0-9]'), ''),
    vatFormBranch(r['entity_branch_code'], e),
    '${r['entity_name'] ?? ''}',
    '${r['description'] ?? ''}',
    m(a.base),
    m(a.vat),
    m(a.exempt),
    m(a.base + a.vat + a.exempt),
    vatFormNote(r, e),
  ];
}

Future<Uint8List> buildVatFormPdf({
  required bool input,
  required List<Map<String, dynamic>> rows,
  required Map<String, dynamic> company,
  required String period, // เช่น "เดือน มกราคม ปี 2026"
  required String taxId,
  required String establishment, // สำนักงานใหญ่ / สาขาที่ 00001 (ว่าง = ไม่พิมพ์)
  required bool isEnglish,
}) async {
  final e = isEnglish;
  final font = pw.Font.ttf(await rootBundle.load('assets/fonts/THSarabun.ttf'));
  final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/THSarabun Bold.ttf'));
  final fmt = NumberFormat('#,##0.00');
  String money(double v) => v < 0 ? '-${fmt.format(-v)}' : fmt.format(v);

  final page = dotMatrixPage(PdfPageFormat.a4.landscape);
  const mg = 8.0 * PdfPageFormat.mm;
  const fs = 9.5, rowH = 13.0, headH = 16.5;
  final cols = vatFormCols(input, e);
  final amt0 = cols.indexWhere((c) => c.right);
  final widthAll = page.width - mg * 2;
  final unit = widthAll / cols.fold<double>(0, (s, c) => s + c.w);
  final w = [for (final c in cols) c.w * unit];
  pw.TextStyle st({bool b = false, double size = fs}) => pw.TextStyle(font: b ? bold : font, fontSize: size);
  const line = pw.BorderSide(width: 0.6);

  pw.Widget txt(String s, double width, {bool right = false, bool center = false, bool b = false, double? h}) => pw.Container(
        width: width,
        height: h,
        padding: const pw.EdgeInsets.symmetric(horizontal: 2),
        alignment: center ? pw.Alignment.center : (right ? pw.Alignment.centerRight : pw.Alignment.centerLeft),
        child: pw.Text(s, style: st(b: b), maxLines: 1, softWrap: false, overflow: pw.TextOverflow.clip,
            textAlign: center ? pw.TextAlign.center : (right ? pw.TextAlign.right : pw.TextAlign.left)),
      );

  // ── หัวตาราง 2 ชั้น: คอลัมน์ในกลุ่มเดียวกันใช้หัวกลุ่มร่วม ──
  pw.Widget tableHead() {
    final parts = <pw.Widget>[];
    var i = 0;
    while (i < cols.length) {
      final g = cols[i].group;
      if (g == null) {
        parts.add(pw.Container(
          width: w[i],
          height: headH * 2,
          decoration: const pw.BoxDecoration(border: pw.Border(right: line, bottom: line)),
          alignment: pw.Alignment.center,
          child: pw.Text(cols[i].label, style: st(b: true, size: 9), textAlign: pw.TextAlign.center, maxLines: 2),
        ));
        i++;
        continue;
      }
      final j0 = i;
      while (i < cols.length && cols[i].group == g) {
        i++;
      }
      final gw = w.sublist(j0, i).fold<double>(0, (s, x) => s + x);
      parts.add(pw.Column(children: [
        pw.Container(
          width: gw,
          height: headH,
          decoration: const pw.BoxDecoration(border: pw.Border(right: line, bottom: line)),
          alignment: pw.Alignment.center,
          child: pw.Text(g, style: st(b: true, size: 9), maxLines: 1),
        ),
        pw.Row(children: [
          for (var k = j0; k < i; k++)
            pw.Container(
              width: w[k],
              height: headH,
              decoration: const pw.BoxDecoration(border: pw.Border(right: line, bottom: line)),
              alignment: pw.Alignment.center,
              child: pw.Text(cols[k].label, style: st(b: true, size: 8.5), textAlign: pw.TextAlign.center, maxLines: 2),
            ),
        ]),
      ]));
    }
    return pw.Container(decoration: const pw.BoxDecoration(border: pw.Border(left: line, top: line)), child: pw.Row(children: parts));
  }

  pw.Widget bodyRow(List<String> cells, {bool b = false}) => pw.Row(children: [
        for (var k = 0; k < cols.length; k++)
          pw.Container(
            decoration: const pw.BoxDecoration(border: pw.Border(right: line)),
            child: txt(k < cells.length ? cells[k] : '', w[k], right: cols[k].right, b: b, h: rowH),
          ),
      ]);

  // ── แบ่งหน้า: แถวคงที่ต่อหน้าตามความสูงกระดาษ ──
  const titleH = 58.0, totalH = 18.0;
  final perPage = ((page.height - mg * 2 - titleH - headH * 2 - totalH - 4) / rowH).floor().clamp(5, 200);
  final firstCap = perPage, nextCap = perPage - 1; // หน้า 2 เป็นต้นไป แถวแรกเป็นยอดยกมา
  final pages = <List<int>>[];
  var idx = 0;
  while (idx < rows.length || pages.isEmpty) {
    final cap = pages.isEmpty ? firstCap : nextCap;
    pages.add([for (var k = idx; k < rows.length && k < idx + cap; k++) k]);
    idx += cap;
  }

  final doc = pw.Document(theme: pw.ThemeData.withFont(base: font, bold: bold));
  var cum = (base: 0.0, vat: 0.0, exempt: 0.0);
  List<String> amountCells(({double base, double vat, double exempt}) a) =>
      [money(a.base), money(a.vat), money(a.exempt), money(a.base + a.vat + a.exempt)];

  final title = input
      ? (e ? 'Value Added Tax Report (Input Tax)' : 'รายงานภาษีมูลค่าเพิ่ม(ภาษีซื้อ)')
      : (e ? 'Value Added Tax Report (Output Tax)' : 'รายงานภาษีมูลค่าเพิ่ม(ภาษีขาย)');
  final name = '${(e ? company['name_en'] : null) ?? company['name'] ?? ''}';

  for (var p = 0; p < pages.length; p++) {
    final bf = cum;
    final body = <pw.Widget>[];
    if (p > 0) {
      body.add(bodyRow([
        for (var k = 0; k < cols.length; k++)
          if (k == amt0 - 1) 'B/F' else if (k >= amt0 && k < amt0 + 4) amountCells(bf)[k - amt0] else '',
      ], b: true));
    }
    for (final k in pages[p]) {
      final r = rows[k];
      final a = vatFormAmounts(r);
      cum = (base: cum.base + a.base, vat: cum.vat + a.vat, exempt: cum.exempt + a.exempt);
      body.add(bodyRow(vatFormCells(r, k + 1, input, e, money)));
    }
    // แถวว่างให้เส้นแนวตั้งยาวถึงท้ายตาราง
    while (body.length < perPage) {
      body.add(bodyRow(const []));
    }
    final tot = amountCells(cum);
    final totLeft = w.sublist(0, amt0).fold<double>(0, (s, x) => s + x);
    final pageNo = p + 1;

    doc.addPage(pw.Page(
      pageFormat: page,
      margin: const pw.EdgeInsets.all(mg),
      build: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.SizedBox(
          height: titleH,
          child: pw.Stack(children: [
            pw.Positioned(
              left: 0,
              top: 14,
              child: pw.Table(columnWidths: const {0: pw.IntrinsicColumnWidth(), 1: pw.IntrinsicColumnWidth()}, children: [
                pw.TableRow(children: [
                  pw.Text(e ? 'Operator name  ' : 'ชื่อผู้ประกอบการ  ', style: st(b: true, size: 11), textAlign: pw.TextAlign.right),
                  pw.Text(name, style: st(size: 11)),
                ]),
                pw.TableRow(children: [
                  pw.Text(e ? 'Establishment  ' : 'ชื่อสถานที่ประกอบการ  ', style: st(b: true, size: 11), textAlign: pw.TextAlign.right),
                  pw.Text('${company['address1'] ?? ''}', style: st(size: 11)),
                ]),
                pw.TableRow(children: [pw.SizedBox(), pw.Text('${company['address2'] ?? ''}', style: st(size: 11))]),
              ]),
            ),
            pw.Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: pw.Column(children: [
                pw.Text(title, style: st(b: true, size: 16)),
                pw.SizedBox(height: 6),
                pw.Text(period, style: st(size: 11)),
              ]),
            ),
            pw.Positioned(
              right: 0,
              top: 0,
              child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
                pw.Text(e ? 'Page  $pageNo' : 'หน้าที่  $pageNo', style: st(b: true, size: 11)),
                pw.SizedBox(height: 10),
                pw.Text('${e ? 'Tax ID' : 'เลขประจำตัวผู้เสียภาษี'} :  ${taxId.replaceAll(RegExp(r'[^0-9]'), '')}', style: st(b: true, size: 11)),
                if (establishment.isNotEmpty) pw.Text(establishment, style: st(size: 11)),
              ]),
            ),
          ]),
        ),
        tableHead(),
        pw.Container(decoration: const pw.BoxDecoration(border: pw.Border(left: line, bottom: line)), child: pw.Column(children: body)),
        pw.Row(children: [
          pw.Container(width: totLeft, height: totalH, alignment: pw.Alignment.centerRight, padding: const pw.EdgeInsets.only(right: 8),
              child: pw.Text(e ? 'Total' : 'รวม', style: st(b: true))),
          pw.Container(
            decoration: const pw.BoxDecoration(border: pw.Border(left: line, bottom: line)),
            child: pw.Row(children: [
              for (var k = 0; k < 4; k++)
                pw.Container(
                  decoration: const pw.BoxDecoration(border: pw.Border(right: line)),
                  child: txt(tot[k], w[amt0 + k], right: true, b: true, h: totalH),
                ),
            ]),
          ),
        ]),
      ]),
    ));
  }
  return doc.save();
}

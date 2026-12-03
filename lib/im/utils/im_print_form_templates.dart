// lib/im/utils/im_print_form_templates.dart — โครงแบบฟอร์มเริ่มต้นเมื่อสร้างฟอร์มใหม่ (ผู้ใช้ปรับต่อในหน้าจอออกแบบ)
import '../models/im_print_form.dart';

// ── โครงตัวอย่างใบส่งสินค้า/ใบกำกับภาษี (A4) ───────────────────────────────
List<PrintElement> starterSalesInvoiceLayout(String Function() newId) {
  PrintElement fld(String key, double x, double y, double w, double h,
          {double fs = 14, bool bold = false, String align = 'L', int maxLines = 1, String fmt = '', String prefix = '', String pages = 'all'}) =>
      PrintElement(
          id: newId(), type: 'field', field: key, x: x, y: y, w: w, h: h, fontSize: fs, bold: bold, align: align,
          maxLines: maxLines, fmt: fmt, prefix: prefix, pages: pages);
  PrintElement txt(String text, double x, double y, double w, double h,
          {double fs = 14, bool bold = false, String align = 'L', int maxLines = 1, String pages = 'all'}) =>
      PrintElement(
          id: newId(), type: 'text', text: text, x: x, y: y, w: w, h: h, fontSize: fs, bold: bold, align: align, maxLines: maxLines, pages: pages);
  PrintElement box(double x, double y, double w, double h, {String pages = 'all'}) =>
      PrintElement(id: newId(), type: 'rect', x: x, y: y, w: w, h: h, strokeWidth: 0.7, pages: pages);
  PrintElement line(double x, double y, double w) => PrintElement(id: newId(), type: 'line', x: x, y: y, w: w, h: 0, pages: 'last');
  return [
    PrintElement(id: newId(), type: 'image', field: 'company_logo', x: 10, y: 10, w: 25, h: 22),
    fld('company_name', 38, 10, 100, 8, fs: 18, bold: true),
    fld('company_address', 38, 18, 100, 11, fs: 13, maxLines: 2),
    txt('เลขประจำตัวผู้เสียภาษี {company_tax_id}  {branch_name}', 38, 29, 100, 6, fs: 13),
    txt('ใบส่งสินค้า/ใบกำกับภาษี', 130, 10, 70, 9, fs: 20, bold: true, align: 'R'),
    fld('copy_name', 130, 19, 70, 7, fs: 16, bold: true, align: 'R'),
    fld('reprint_label', 130, 26, 70, 6, fs: 13, align: 'R'),
    box(10, 37, 120, 33),
    txt('ลูกค้า', 12, 38, 18, 6, bold: true),
    fld('customer_name', 30, 38, 98, 6, bold: true),
    fld('customer_address', 30, 44, 98, 12, maxLines: 2),
    txt('เลขประจำตัวผู้เสียภาษี {customer_tax_id_branch}', 12, 57, 116, 6),
    txt('รหัสลูกค้า {customer_code}', 12, 63, 116, 6),
    box(132, 37, 68, 33),
    txt('เลขที่', 134, 38, 22, 6, bold: true),
    fld('doc_no', 156, 38, 42, 6),
    txt('วันที่', 134, 44, 22, 6, bold: true),
    fld('doc_date', 156, 44, 42, 6, fmt: 'dmy_be'),
    txt('ครบกำหนด', 134, 50, 22, 6, bold: true),
    fld('due_date', 156, 50, 42, 6, fmt: 'dmy_be'),
    txt('เงื่อนไข', 134, 56, 22, 6, bold: true),
    fld('credit_term', 156, 56, 42, 6),
    txt('พนักงานขาย', 134, 62, 22, 6, bold: true),
    fld('salespersons', 156, 62, 42, 6),
    PrintElement(
      id: newId(),
      type: 'table',
      x: 10,
      y: 73,
      w: 190,
      h: 140,
      fontSize: 14,
      rowHeight: 7,
      headerHeight: 8,
      border: 'box',
      strokeWidth: 0.7,
      columns: [
        PrintColumn(field: 'line_no', title: 'ลำดับ', w: 12, align: 'C'),
        PrintColumn(field: 'item_code', title: 'รหัสสินค้า', w: 28),
        PrintColumn(field: 'item_desc', title: 'รายการ', w: 70),
        PrintColumn(field: 'qty', title: 'จำนวน', w: 18, align: 'R'),
        PrintColumn(field: 'unit', title: 'หน่วย', w: 14, align: 'C'),
        PrintColumn(field: 'unit_price', title: 'ราคา/หน่วย', w: 22, align: 'R'),
        PrintColumn(field: 'amount', title: 'จำนวนเงิน', w: 26, align: 'R'),
      ],
    ),
    box(10, 215, 120, 24, pages: 'last'),
    txt('จำนวนเงิน (ตัวอักษร)', 12, 216, 116, 6, bold: true, pages: 'last'),
    txt('({amount_text})', 12, 225, 116, 7, fs: 15, bold: true, align: 'C', pages: 'last'),
    box(132, 215, 68, 24, pages: 'last'),
    txt('รวมเงิน', 134, 216, 36, 6, pages: 'last'),
    fld('subtotal', 170, 216, 28, 6, align: 'R', pages: 'last'),
    txt('ส่วนลด', 134, 222, 36, 6, pages: 'last'),
    fld('discount_amount', 170, 222, 28, 6, align: 'R', pages: 'last'),
    txt('ภาษีมูลค่าเพิ่ม {vat_rate}%', 134, 228, 36, 6, pages: 'last'),
    fld('vat_amount', 170, 228, 28, 6, align: 'R', pages: 'last'),
    txt('รวมทั้งสิ้น', 134, 234, 36, 6, bold: true, pages: 'last'),
    fld('total_amount', 170, 234, 28, 6, bold: true, align: 'R', pages: 'last'),
    fld('description', 10, 241, 190, 6, prefix: 'หมายเหตุ: ', pages: 'last'),
    line(15, 268, 50),
    txt('ผู้รับสินค้า', 15, 269, 50, 6, align: 'C', pages: 'last'),
    txt('วันที่ ______/______/______', 15, 275, 50, 6, align: 'C', pages: 'last'),
    line(80, 268, 50),
    txt('ผู้ส่งสินค้า', 80, 269, 50, 6, align: 'C', pages: 'last'),
    txt('วันที่ ______/______/______', 80, 275, 50, 6, align: 'C', pages: 'last'),
    line(145, 268, 50),
    txt('ผู้มีอำนาจลงนาม', 145, 269, 50, 6, align: 'C', pages: 'last'),
    txt('วันที่ ______/______/______', 145, 275, 50, 6, align: 'C', pages: 'last'),
    fld('page_label', 150, 287, 50, 6, fs: 12, align: 'R'),
  ];
}

// ── โครงตัวอย่างใบสำคัญจ่าย (ซื้อเงินสด IM '14', A4) ─────────────────────────────
List<PrintElement> starterPaymentVoucherLayout(String Function() newId) {
  PrintElement fld(String key, double x, double y, double w, double h,
          {double fs = 14, bool bold = false, String align = 'L', int maxLines = 1, String fmt = '', String prefix = '', String pages = 'all'}) =>
      PrintElement(
          id: newId(), type: 'field', field: key, x: x, y: y, w: w, h: h, fontSize: fs, bold: bold, align: align,
          maxLines: maxLines, fmt: fmt, prefix: prefix, pages: pages);
  PrintElement txt(String text, double x, double y, double w, double h,
          {double fs = 14, bool bold = false, String align = 'L', int maxLines = 1, String pages = 'all'}) =>
      PrintElement(
          id: newId(), type: 'text', text: text, x: x, y: y, w: w, h: h, fontSize: fs, bold: bold, align: align, maxLines: maxLines, pages: pages);
  PrintElement box(double x, double y, double w, double h, {String pages = 'all'}) =>
      PrintElement(id: newId(), type: 'rect', x: x, y: y, w: w, h: h, strokeWidth: 0.7, pages: pages);
  PrintElement line(double x, double y, double w) => PrintElement(id: newId(), type: 'line', x: x, y: y, w: w, h: 0, pages: 'last');
  return [
    PrintElement(id: newId(), type: 'image', field: 'company_logo', x: 10, y: 10, w: 25, h: 22),
    fld('company_name', 38, 10, 100, 8, fs: 18, bold: true),
    fld('company_address', 38, 18, 100, 11, fs: 13, maxLines: 2),
    txt('เลขประจำตัวผู้เสียภาษี {company_tax_id}  {branch_name}', 38, 29, 100, 6, fs: 13),
    txt('ใบสำคัญจ่าย', 130, 10, 70, 9, fs: 20, bold: true, align: 'R'),
    fld('copy_name', 130, 19, 70, 7, fs: 16, bold: true, align: 'R'),
    fld('reprint_label', 130, 26, 70, 6, fs: 13, align: 'R'),
    box(10, 37, 120, 33),
    txt('จ่ายให้', 12, 38, 18, 6, bold: true),
    fld('vendor_name', 30, 38, 98, 6, bold: true),
    fld('vendor_address', 30, 44, 98, 12, maxLines: 2),
    txt('เลขประจำตัวผู้เสียภาษี {vendor_tax_id_branch}', 12, 57, 116, 6),
    txt('{tax_invoice_kind} เลขที่ {tax_invoice_no}', 12, 63, 116, 6),
    box(132, 37, 68, 33),
    txt('เลขที่', 134, 38, 22, 6, bold: true),
    fld('doc_no', 156, 38, 42, 6),
    txt('วันที่', 134, 44, 22, 6, bold: true),
    fld('doc_date', 156, 44, 42, 6, fmt: 'dmy_be'),
    txt('ใบจ่ายชำระ', 134, 50, 22, 6, bold: true),
    fld('payment_no', 156, 50, 42, 6),
    txt('ใบตั้งหนี้', 134, 56, 22, 6, bold: true),
    fld('ap_invoice_no', 156, 56, 42, 6),
    txt('รายการบัญชี', 134, 62, 22, 6, bold: true),
    fld('gl_doc_no', 156, 62, 42, 6),
    PrintElement(
      id: newId(),
      type: 'table',
      x: 10,
      y: 73,
      w: 190,
      h: 110,
      fontSize: 14,
      rowHeight: 7,
      headerHeight: 8,
      border: 'box',
      strokeWidth: 0.7,
      columns: [
        PrintColumn(field: 'line_no', title: 'ลำดับ', w: 12, align: 'C'),
        PrintColumn(field: 'item_code', title: 'รหัสสินค้า', w: 28),
        PrintColumn(field: 'item_desc', title: 'รายการ', w: 70),
        PrintColumn(field: 'qty', title: 'จำนวน', w: 18, align: 'R'),
        PrintColumn(field: 'unit', title: 'หน่วย', w: 14, align: 'C'),
        PrintColumn(field: 'unit_price', title: 'ราคา/หน่วย', w: 22, align: 'R'),
        PrintColumn(field: 'amount', title: 'จำนวนเงิน', w: 26, align: 'R'),
      ],
    ),
    box(10, 185, 120, 44, pages: 'last'),
    txt('วิธีจ่าย', 12, 186, 116, 6, bold: true, pages: 'last'),
    txt('[{cash_mark}] เงินสด {cash_amount}', 12, 192, 116, 6, pages: 'last'),
    txt('[{check_mark}] เช็ค {check_amount}  {check_details}', 12, 198, 116, 6, pages: 'last'),
    txt('[{transfer_mark}] เงินโอน {transfer_amount}  {payment_refs}', 12, 204, 116, 6, pages: 'last'),
    txt('หัก ณ ที่จ่าย {wht_amount}  หนังสือรับรองเลขที่ {wht_certificate_nos}', 12, 210, 116, 6, pages: 'last'),
    txt('จ่ายสุทธิ (ตัวอักษร)', 12, 216, 116, 6, bold: true, pages: 'last'),
    txt('({net_paid_text})', 12, 222, 116, 7, fs: 15, bold: true, align: 'C', pages: 'last'),
    box(132, 185, 68, 44, pages: 'last'),
    txt('รวมเงิน', 134, 186, 36, 6, pages: 'last'),
    fld('before_vat', 170, 186, 28, 6, align: 'R', pages: 'last'),
    txt('ภาษีซื้อ {vat_rate}%', 134, 192, 36, 6, pages: 'last'),
    fld('vat_amount', 170, 192, 28, 6, align: 'R', pages: 'last'),
    txt('รวมทั้งสิ้น', 134, 198, 36, 6, pages: 'last'),
    fld('total_amount', 170, 198, 28, 6, align: 'R', pages: 'last'),
    txt('หักมัดจำ', 134, 204, 36, 6, pages: 'last'),
    fld('deposit_total', 170, 204, 28, 6, align: 'R', pages: 'last'),
    txt('หัก ณ ที่จ่าย', 134, 210, 36, 6, pages: 'last'),
    fld('wht_amount', 170, 210, 28, 6, align: 'R', pages: 'last'),
    txt('จ่ายสุทธิ', 134, 220, 36, 6, bold: true, pages: 'last'),
    fld('net_paid', 170, 220, 28, 6, bold: true, align: 'R', pages: 'last'),
    fld('description', 10, 231, 190, 6, prefix: 'หมายเหตุ: ', pages: 'last'),
    line(12, 262, 42),
    txt('ผู้จัดทำ', 12, 263, 42, 6, align: 'C', pages: 'last'),
    fld('prepared_by', 12, 269, 42, 6, align: 'C', pages: 'last'),
    line(60, 262, 42),
    txt('ผู้อนุมัติ', 60, 263, 42, 6, align: 'C', pages: 'last'),
    fld('approver_name', 60, 269, 42, 6, align: 'C', pages: 'last'),
    line(108, 262, 42),
    txt('ผู้จ่ายเงิน', 108, 263, 42, 6, align: 'C', pages: 'last'),
    txt('วันที่ ______/______/______', 108, 269, 42, 6, align: 'C', pages: 'last'),
    line(156, 262, 42),
    txt('ผู้รับเงิน', 156, 263, 42, 6, align: 'C', pages: 'last'),
    txt('วันที่ ______/______/______', 156, 269, 42, 6, align: 'C', pages: 'last'),
    fld('page_label', 150, 287, 50, 6, fs: 12, align: 'R'),
  ];
}

// ── แม่แบบ A4 ของแหล่งข้อมูลเพิ่มเติม (IM ส่วนที่ 5, 2026-12-03) ─────────────────────
/// แม่แบบตั้งต้นตามแหล่งข้อมูล — แหล่งที่ไม่มีแม่แบบ = ผืนผ้าใบว่าง
List<PrintElement> starterLayoutFor(String source, String Function() newId) => switch (source) {
      'SALES_INVOICE' => starterSalesInvoiceLayout(newId),
      'PAYMENT_VOUCHER' => starterPaymentVoucherLayout(newId),
      'GOODS_RECEIPT' => _starterGoodsReceipt(_T(newId)),
      'PURCHASE_RETURN' => _starterPurchaseReturn(_T(newId)),
      'SALES_CN_DN' => _starterSalesCnDn(_T(newId)),
      'STOCK_MOVEMENT' => _starterStockMovement(_T(newId)),
      _ => <PrintElement>[],
    };

// ตัวช่วยสร้างชิ้นงาน (หน่วย มม.)
class _T {
  final String Function() id;
  _T(this.id);

  PrintElement fld(String key, double x, double y, double w, double h,
          {double fs = 14, bool bold = false, String align = 'L', int maxLines = 1, String fmt = '', String prefix = '', String pages = 'all'}) =>
      PrintElement(id: id(), type: 'field', field: key, x: x, y: y, w: w, h: h, fontSize: fs, bold: bold, align: align,
          maxLines: maxLines, fmt: fmt, prefix: prefix, pages: pages);
  PrintElement txt(String text, double x, double y, double w, double h,
          {double fs = 14, bool bold = false, String align = 'L', int maxLines = 1, String pages = 'all'}) =>
      PrintElement(id: id(), type: 'text', text: text, x: x, y: y, w: w, h: h, fontSize: fs, bold: bold, align: align, maxLines: maxLines, pages: pages);
  PrintElement box(double x, double y, double w, double h, {String pages = 'all'}) =>
      PrintElement(id: id(), type: 'rect', x: x, y: y, w: w, h: h, strokeWidth: 0.7, pages: pages);
  PrintElement line(double x, double y, double w) => PrintElement(id: id(), type: 'line', x: x, y: y, w: w, h: 0, pages: 'last');
  PrintElement table(double y, double h, List<PrintColumn> cols) => PrintElement(
      id: id(), type: 'table', x: 10, y: y, w: 190, h: h, fontSize: 14, rowHeight: 7, headerHeight: 8, border: 'box', strokeWidth: 0.7, columns: cols);

  // หัวกระดาษ: โลโก้ + บริษัท ซ้าย / ชื่อเอกสาร + สำเนา + พิมพ์ซ้ำ ขวา
  List<PrintElement> head(String title) => [
        PrintElement(id: id(), type: 'image', field: 'company_logo', x: 10, y: 10, w: 25, h: 22),
        fld('company_name', 38, 10, 100, 8, fs: 18, bold: true),
        fld('company_address', 38, 18, 100, 11, fs: 13, maxLines: 2),
        txt('เลขประจำตัวผู้เสียภาษี {company_tax_id_branch}', 38, 29, 100, 6, fs: 13),
        txt(title, 120, 10, 80, 9, fs: 20, bold: true, align: 'R'),
        fld('copy_name', 130, 19, 70, 7, fs: 16, bold: true, align: 'R'),
        fld('reprint_label', 130, 26, 70, 6, fs: 13, align: 'R'),
      ];

  // ช่องลงนาม 3-4 ช่องท้ายหน้าสุดท้าย
  List<PrintElement> signs(List<String> names, {double y = 266}) {
    final w = 190 / names.length;
    return [
      for (var i = 0; i < names.length; i++) ...[
        line(10 + i * w + 4, y, w - 8),
        txt(names[i], 10 + i * w + 4, y + 1, w - 8, 6, align: 'C', pages: 'last'),
        txt('วันที่ ____/____/____', 10 + i * w + 4, y + 7, w - 8, 6, align: 'C', pages: 'last'),
      ],
    ];
  }

  PrintElement pageNo() => fld('page_label', 150, 287, 50, 6, fs: 12, align: 'R');
}

// ใบรับสินค้า (IM 10-14): ผู้ขาย + ใบกำกับผู้ขาย + ใบสั่งซื้อ + คลัง, ตารางมีตำแหน่ง/ล็อต
List<PrintElement> _starterGoodsReceipt(_T k) => [
      ...k.head('ใบรับสินค้า'),
      k.box(10, 37, 120, 33),
      k.txt('ผู้ขาย', 12, 38, 18, 6, bold: true),
      k.fld('vendor_name', 30, 38, 98, 6, bold: true),
      k.fld('vendor_address', 30, 44, 98, 12, maxLines: 2),
      k.txt('เลขประจำตัวผู้เสียภาษี {vendor_tax_id_branch}', 12, 57, 116, 6),
      k.txt('ใบกำกับ/ใบส่งของ {vendor_invoice_no}  ลว. {vendor_invoice_date}', 12, 63, 116, 6),
      k.box(132, 37, 68, 33),
      k.txt('เลขที่', 134, 38, 22, 6, bold: true),
      k.fld('doc_no', 156, 38, 42, 6),
      k.txt('วันที่', 134, 44, 22, 6, bold: true),
      k.fld('doc_date', 156, 44, 42, 6, fmt: 'dmy_be'),
      k.txt('ใบสั่งซื้อ', 134, 50, 22, 6, bold: true),
      k.fld('po_doc_no', 156, 50, 42, 6),
      k.txt('คลัง', 134, 56, 22, 6, bold: true),
      k.fld('warehouse_name', 156, 56, 42, 6),
      k.txt('ผู้จัดทำ', 134, 62, 22, 6, bold: true),
      k.fld('prepared_by', 156, 62, 42, 6),
      k.table(73, 140, [
        PrintColumn(field: 'line_no', title: 'ลำดับ', w: 11, align: 'C'),
        PrintColumn(field: 'item_code', title: 'รหัสสินค้า', w: 25),
        PrintColumn(field: 'item_desc', title: 'รายการ', w: 52),
        PrintColumn(field: 'location_code', title: 'ตำแหน่ง', w: 18),
        PrintColumn(field: 'lot_serial', title: 'ล็อต/Serial', w: 20),
        PrintColumn(field: 'qty', title: 'จำนวน', w: 16, align: 'R'),
        PrintColumn(field: 'unit', title: 'หน่วย', w: 12, align: 'C'),
        PrintColumn(field: 'amount', title: 'จำนวนเงิน', w: 36, align: 'R'),
      ]),
      k.box(10, 215, 120, 24, pages: 'last'),
      k.txt('จำนวนเงิน (ตัวอักษร)', 12, 216, 116, 6, bold: true, pages: 'last'),
      k.txt('({amount_text})', 12, 225, 116, 7, fs: 15, bold: true, align: 'C', pages: 'last'),
      k.box(132, 215, 68, 24, pages: 'last'),
      k.txt('มูลค่าก่อนภาษี', 134, 216, 36, 6, pages: 'last'),
      k.fld('before_vat', 170, 216, 28, 6, align: 'R', pages: 'last'),
      k.txt('ภาษีซื้อ {vat_rate}%', 134, 222, 36, 6, pages: 'last'),
      k.fld('vat_amount', 170, 222, 28, 6, align: 'R', pages: 'last'),
      k.txt('รวมทั้งสิ้น', 134, 228, 36, 6, bold: true, pages: 'last'),
      k.fld('total_amount', 170, 228, 28, 6, bold: true, align: 'R', pages: 'last'),
      k.fld('description', 10, 241, 190, 6, prefix: 'หมายเหตุ: ', pages: 'last'),
      ...k.signs(['ผู้ส่งของ', 'ผู้รับของ', 'ผู้ตรวจรับ', 'ผู้อนุมัติ']),
      k.pageNo(),
    ];

// ใบคืนสินค้า/ใบลดหนี้-เพิ่มหนี้ผู้ขาย: อ้างอิงเอกสารรับ + มูลค่าเดิม/ที่ถูกต้อง/ผลต่าง
List<PrintElement> _starterPurchaseReturn(_T k) => [
      ...k.head('{cn_dn_title}'),
      k.box(10, 37, 120, 33),
      k.txt('ผู้ขาย', 12, 38, 18, 6, bold: true),
      k.fld('vendor_name', 30, 38, 98, 6, bold: true),
      k.fld('vendor_address', 30, 44, 98, 12, maxLines: 2),
      k.txt('เลขประจำตัวผู้เสียภาษี {vendor_tax_id_branch}', 12, 57, 116, 6),
      k.txt('อ้างอิงเอกสารรับ {orig_doc_no}  ลว. {orig_doc_date}', 12, 63, 116, 6),
      k.box(132, 37, 68, 33),
      k.txt('เลขที่', 134, 38, 22, 6, bold: true),
      k.fld('doc_no', 156, 38, 42, 6),
      k.txt('วันที่', 134, 44, 22, 6, bold: true),
      k.fld('doc_date', 156, 44, 42, 6, fmt: 'dmy_be'),
      k.txt('คลัง', 134, 50, 22, 6, bold: true),
      k.fld('warehouse_name', 156, 50, 42, 6),
      k.txt('ผู้จัดทำ', 134, 56, 22, 6, bold: true),
      k.fld('prepared_by', 156, 56, 42, 6),
      k.table(73, 125, [
        PrintColumn(field: 'line_no', title: 'ลำดับ', w: 12, align: 'C'),
        PrintColumn(field: 'item_code', title: 'รหัสสินค้า', w: 28),
        PrintColumn(field: 'item_desc', title: 'รายการ', w: 70),
        PrintColumn(field: 'qty', title: 'จำนวน', w: 18, align: 'R'),
        PrintColumn(field: 'unit', title: 'หน่วย', w: 14, align: 'C'),
        PrintColumn(field: 'unit_price', title: 'ราคา/หน่วย', w: 22, align: 'R'),
        PrintColumn(field: 'amount', title: 'จำนวนเงิน', w: 26, align: 'R'),
      ]),
      k.box(10, 200, 120, 39, pages: 'last'),
      k.txt('เหตุผล', 12, 201, 116, 6, bold: true, pages: 'last'),
      k.fld('reason', 12, 207, 116, 12, maxLines: 2, pages: 'last'),
      k.txt('จำนวนเงิน (ตัวอักษร)', 12, 220, 116, 6, bold: true, pages: 'last'),
      k.txt('({amount_text})', 12, 228, 116, 7, fs: 15, bold: true, align: 'C', pages: 'last'),
      k.box(132, 200, 68, 39, pages: 'last'),
      k.txt('มูลค่าตามเอกสารเดิม', 134, 201, 36, 6, pages: 'last'),
      k.fld('orig_amount', 170, 201, 28, 6, align: 'R', pages: 'last'),
      k.txt('มูลค่าที่ถูกต้อง', 134, 207, 36, 6, pages: 'last'),
      k.fld('correct_amount', 170, 207, 28, 6, align: 'R', pages: 'last'),
      k.txt('ผลต่าง', 134, 213, 36, 6, pages: 'last'),
      k.fld('diff_amount', 170, 213, 28, 6, align: 'R', pages: 'last'),
      k.txt('ภาษีมูลค่าเพิ่ม {vat_rate}%', 134, 219, 36, 6, pages: 'last'),
      k.fld('diff_vat', 170, 219, 28, 6, align: 'R', pages: 'last'),
      k.txt('รวมทั้งสิ้น', 134, 227, 36, 6, bold: true, pages: 'last'),
      k.fld('diff_total', 170, 227, 28, 6, bold: true, align: 'R', pages: 'last'),
      k.fld('description', 10, 241, 190, 6, prefix: 'หมายเหตุ: ', pages: 'last'),
      ...k.signs(['ผู้จัดทำ', 'ผู้ส่งคืน', 'ผู้รับคืน (ผู้ขาย)', 'ผู้อนุมัติ']),
      k.pageNo(),
    ];

// ใบลดหนี้/ใบเพิ่มหนี้ลูกค้า: ใบกำกับภาษีตาม ม.86/9-86/10 — อ้างอิงใบกำกับเดิม, มูลค่าเดิม/ที่ถูกต้อง/ผลต่าง, เหตุผล
List<PrintElement> _starterSalesCnDn(_T k) => [
      ...k.head('{cn_dn_title}/ใบกำกับภาษี'),
      k.box(10, 37, 120, 33),
      k.txt('ลูกค้า', 12, 38, 18, 6, bold: true),
      k.fld('customer_name', 30, 38, 98, 6, bold: true),
      k.fld('customer_address', 30, 44, 98, 12, maxLines: 2),
      k.txt('เลขประจำตัวผู้เสียภาษี {customer_tax_id_branch}', 12, 57, 116, 6),
      k.txt('อ้างอิงใบกำกับภาษีเดิม {orig_doc_no}  ลว. {orig_doc_date}', 12, 63, 116, 6),
      k.box(132, 37, 68, 33),
      k.txt('เลขที่', 134, 38, 22, 6, bold: true),
      k.fld('doc_no', 156, 38, 42, 6),
      k.txt('วันที่', 134, 44, 22, 6, bold: true),
      k.fld('doc_date', 156, 44, 42, 6, fmt: 'dmy_be'),
      k.txt('รหัสลูกค้า', 134, 50, 22, 6, bold: true),
      k.fld('customer_code', 156, 50, 42, 6),
      k.txt('พนักงานขาย', 134, 56, 22, 6, bold: true),
      k.fld('salespersons', 156, 56, 42, 6),
      k.table(73, 125, [
        PrintColumn(field: 'line_no', title: 'ลำดับ', w: 12, align: 'C'),
        PrintColumn(field: 'item_code', title: 'รหัสสินค้า', w: 28),
        PrintColumn(field: 'item_desc', title: 'รายการ', w: 70),
        PrintColumn(field: 'qty', title: 'จำนวน', w: 18, align: 'R'),
        PrintColumn(field: 'unit', title: 'หน่วย', w: 14, align: 'C'),
        PrintColumn(field: 'unit_price', title: 'ราคา/หน่วย', w: 22, align: 'R'),
        PrintColumn(field: 'amount', title: 'จำนวนเงิน', w: 26, align: 'R'),
      ]),
      k.box(10, 200, 120, 39, pages: 'last'),
      k.txt('เหตุผลการลดหนี้/เพิ่มหนี้', 12, 201, 116, 6, bold: true, pages: 'last'),
      k.fld('reason', 12, 207, 116, 12, maxLines: 2, pages: 'last'),
      k.txt('จำนวนเงิน (ตัวอักษร)', 12, 220, 116, 6, bold: true, pages: 'last'),
      k.txt('({amount_text})', 12, 228, 116, 7, fs: 15, bold: true, align: 'C', pages: 'last'),
      k.box(132, 200, 68, 39, pages: 'last'),
      k.txt('มูลค่าตามใบกำกับเดิม', 134, 201, 36, 6, pages: 'last'),
      k.fld('orig_amount', 170, 201, 28, 6, align: 'R', pages: 'last'),
      k.txt('มูลค่าที่ถูกต้อง', 134, 207, 36, 6, pages: 'last'),
      k.fld('correct_amount', 170, 207, 28, 6, align: 'R', pages: 'last'),
      k.txt('ผลต่าง', 134, 213, 36, 6, pages: 'last'),
      k.fld('diff_amount', 170, 213, 28, 6, align: 'R', pages: 'last'),
      k.txt('ภาษีมูลค่าเพิ่ม {vat_rate}%', 134, 219, 36, 6, pages: 'last'),
      k.fld('diff_vat', 170, 219, 28, 6, align: 'R', pages: 'last'),
      k.txt('รวมทั้งสิ้น', 134, 227, 36, 6, bold: true, pages: 'last'),
      k.fld('diff_total', 170, 227, 28, 6, bold: true, align: 'R', pages: 'last'),
      k.fld('description', 10, 241, 190, 6, prefix: 'หมายเหตุ: ', pages: 'last'),
      ...k.signs(['ผู้รับเอกสาร', 'ผู้จัดทำ', 'ผู้มีอำนาจลงนาม']),
      k.pageNo(),
    ];

// ใบเบิก/ใบโอน/ใบปรับยอด/เบิก-รับผลิต: คลังต้นทาง -> ปลายทาง, ใบสั่งผลิต, ตำแหน่ง/ล็อต (ไม่แสดงต้นทุน — เพิ่มคอลัมน์ total_cost ได้)
List<PrintElement> _starterStockMovement(_T k) => [
      ...k.head('{doc_type_name}'),
      k.fld('draft_label', 120, 26, 10, 6, fs: 13, bold: true, align: 'R'),
      k.box(10, 37, 190, 27),
      k.txt('เลขที่', 12, 38, 22, 6, bold: true),
      k.fld('doc_no', 34, 38, 60, 6),
      k.txt('วันที่', 100, 38, 22, 6, bold: true),
      k.fld('doc_date', 122, 38, 40, 6, fmt: 'dmy_be'),
      k.txt('จากคลัง', 12, 44, 22, 6, bold: true),
      k.txt('{warehouse_code} {warehouse_name}', 34, 44, 64, 6),
      k.txt('ไปคลัง', 100, 44, 22, 6, bold: true),
      k.txt('{to_warehouse_code} {to_warehouse_name}', 122, 44, 76, 6),
      k.txt('ใบสั่งผลิต', 12, 50, 22, 6, bold: true),
      k.fld('mo_doc_no', 34, 50, 64, 6),
      k.txt('ผู้จัดทำ', 100, 50, 22, 6, bold: true),
      k.fld('prepared_by', 122, 50, 76, 6),
      k.fld('description', 12, 56, 186, 6, prefix: 'หมายเหตุ: '),
      k.table(67, 175, [
        PrintColumn(field: 'line_no', title: 'ลำดับ', w: 12, align: 'C'),
        PrintColumn(field: 'item_code', title: 'รหัสสินค้า', w: 28),
        PrintColumn(field: 'item_desc', title: 'รายการ', w: 62),
        PrintColumn(field: 'location_code', title: 'ตำแหน่ง', w: 20),
        PrintColumn(field: 'to_location_code', title: 'ไปตำแหน่ง', w: 20),
        PrintColumn(field: 'lot_serial', title: 'ล็อต/Serial', w: 20),
        PrintColumn(field: 'signed_qty', title: 'จำนวน', w: 16, align: 'R'),
        PrintColumn(field: 'unit', title: 'หน่วย', w: 12, align: 'C'),
      ]),
      k.txt('จำนวนรวม {total_qty}', 120, 244, 80, 6, bold: true, align: 'R', pages: 'last'),
      ...k.signs(['ผู้ขอเบิก', 'ผู้จ่าย', 'ผู้รับ', 'ผู้อนุมัติ']),
      k.pageNo(),
    ];

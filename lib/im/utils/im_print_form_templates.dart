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
      'WHT_CERT' => _starterWhtCert(_T(newId)),
      'GL_VOUCHER' => _starterGlVoucher(_T(newId)),
      'NETTING_CONFIRM' => _starterNettingConfirm(_T(newId)),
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

// ── หนังสือรับรองการหักภาษี ณ ที่จ่าย (50 ทวิ) A4 — แบบของกรมสรรพากร (WHT_CERT, user 2026-12-13) ─────────────────
// พิมพ์ทั้งแบบฟอร์ม (LASER) — ฟอร์มพิมพ์ทับแบบที่ซื้อมา (PREPRINTED) ให้ลบเส้น/ข้อความคงที่ออก เหลือเฉพาะฟิลด์แล้วเลื่อนตำแหน่ง
// ตารางเงินได้: ประเภท x10-120 | วันที่ 120-142 | จำนวนเงิน 142-171 (สตางค์ 165) | ภาษี 171-200 (สตางค์ 194)
List<PrintElement> _starterWhtCert(_T t) {
  PrintElement vline(double x, double y, double h) => PrintElement(id: t.id(), type: 'line', x: x, y: y, w: 0, h: h, strokeWidth: 0.6);
  PrintElement hline(double x, double y, double w, {double sw = 0.6}) => PrintElement(id: t.id(), type: 'line', x: x, y: y, w: w, h: 0, strokeWidth: sw);
  PrintElement cbox(double x, double y) => PrintElement(id: t.id(), type: 'rect', x: x, y: y, w: 3.8, h: 3.8, strokeWidth: 0.5);
  List<PrintElement> check(String mark, String label, double x, double y, {double lw = 30}) => [
        cbox(x, y + 0.6),
        t.fld(mark, x, y + 0.4, 3.8, 4.2, fs: 12, bold: true, align: 'C'),
        t.txt(label, x + 5, y, lw, 5, fs: 12),
      ];
  List<PrintElement> party(double y, String role, String code, String name, String addr, String citizen, String taxId) => [
        t.box(10, y, 190, 31),
        t.txt(code.isEmpty ? role : '$role   {$code}', 12, y + 1.2, 90, 5, fs: 12),
        t.txt('เลขประจำตัวประชาชน', 104, y + 1.2, 44, 5, fs: 12, align: 'R'),
        PrintElement(id: t.id(), type: 'rect', x: 150, y: y + 1, w: 48, h: 6.5, strokeWidth: 0.6),
        t.fld(citizen, 151, y + 1.6, 46, 5.5, fs: 14, bold: true),
        t.txt('ชื่อ', 12, y + 7.5, 8, 6),
        t.fld(name, 20, y + 7.5, 84, 6),
        t.txt('เลขประจำตัวผู้เสียภาษีอากร', 104, y + 8.3, 44, 5, fs: 12, align: 'R'),
        PrintElement(id: t.id(), type: 'rect', x: 150, y: y + 7.8, w: 48, h: 6.5, strokeWidth: 0.6),
        t.fld(taxId, 151, y + 8.4, 46, 5.5, fs: 14, bold: true),
        t.txt('(ให้ระบุว่าเป็น บุคคล นิติบุคคล บริษัท สมาคม หรือคณะบุคคล)', 30, y + 14, 74, 4.5, fs: 10),
        t.txt('(กรอกเฉพาะกรณีเป็นผู้ไม่มีเลขประจำตัวประชาชน)', 128, y + 14.6, 70, 4.5, fs: 10, align: 'R'),
        t.txt('ที่อยู่', 12, y + 19.5, 10, 6),
        t.fld(addr, 22, y + 19.5, 176, 6, fs: 13),
        t.txt('(ให้ระบุ ชื่ออาคาร/หมู่บ้าน ห้องเลขที่ ชั้นที่ เลขที่ ตรอก/ซอย หมู่ที่ ถนน ตำบล/แขวง อำเภอ/เขต จังหวัด)', 30, y + 25.5, 160, 4.5, fs: 10, align: 'C'),
      ];

  const top = 106.0, rh = 5.2;
  final income = <(String, double, int?)>[
    ('1. เงินเดือน ค่าจ้าง เบี้ยเลี้ยง โบนัส ฯลฯ ตามมาตรา 40 (1)', 0, 1),
    ('2. ค่าธรรมเนียม ค่านายหน้า ฯลฯ ตามมาตรา 40 (2)', 0, 2),
    ('3. ค่าแห่งลิขสิทธิ์ ฯลฯ ตามมาตรา 40 (3)', 0, 3),
    ('4. (ก) ค่าดอกเบี้ย ฯลฯ ตามมาตรา 40 (4) (ก)', 0, 4),
    ('(ข) เงินปันผล เงินส่วนแบ่งกำไร ฯลฯ ตามมาตรา 40 (4) (ข)', 4, null),
    ('(1) กรณีผู้ได้รับเงินปันผลได้รับเครดิตภาษี โดยจ่ายจาก', 7, null),
    ('กำไรสุทธิของกิจการที่ต้องเสียภาษีเงินได้นิติบุคคลในอัตราดังนี้', 11, null),
    ('(1.1) อัตราร้อยละ 30 ของกำไรสุทธิ', 12, null),
    ('(1.2) อัตราร้อยละ 25 ของกำไรสุทธิ', 12, null),
    ('(1.3) อัตราร้อยละ 20 ของกำไรสุทธิ', 12, null),
    ('(1.4) อัตราอื่นๆ (ระบุ)..................ของกำไรสุทธิ', 12, null),
    ('(2) กรณีผู้ได้รับเงินปันผลไม่ได้รับเครดิตภาษี เนื่องจากจ่ายจาก', 7, null),
    ('(2.1) กำไรสุทธิของกิจการที่ได้รับยกเว้นภาษีเงินได้นิติบุคคล', 12, null),
    ('(2.2) เงินปันผลหรือเงินส่วนแบ่งของกำไรที่ได้รับยกเว้นไม่ต้องนำมา', 12, null),
    ('รวมคำนวณเป็นรายได้เพื่อเสียภาษีเงินได้นิติบุคคล', 21, null),
    ('(2.3) กำไรสุทธิส่วนที่ได้หักผลขาดทุนสุทธิยกมาไม่เกิน 5 ปี', 12, null),
    ('ก่อนรอบระยะเวลาบัญชีปีปัจจุบัน', 21, null),
    ('(2.4) กำไรที่รับรู้ทางบัญชีโดยวิธีส่วนได้เสีย (equity method)', 12, null),
    ('(2.5) อื่นๆ (ระบุ)....................................', 12, null),
    ('5. การจ่ายเงินได้ที่ต้องหักภาษี ณ ที่จ่าย ตามคำสั่งกรมสรรพากรที่ออกตาม', 0, null),
    ('มาตรา 3 เตรส (ระบุ) {row5_desc}', 4, 5),
    ('(เช่น รางวัล ส่วนลดหรือประโยชน์ใดๆ เนื่องจากการส่งเสริมการขาย', 4, null),
    ('รางวัลในการประกวด การแข่งขัน การชิงโชค ค่าแสดงของนักแสดงสาธารณะ', 4, null),
    ('ค่าจ้างทำของ ค่าโฆษณา ค่าเช่า ค่าขนส่ง ค่าบริการ ค่าเบี้ยประกันวินาศภัย ฯลฯ)', 4, null),
    ('6. อื่นๆ (ระบุ) {row6_desc}', 0, 6),
  ];
  final totalY = top + income.length * rh + 1; // 237
  final rows = <PrintElement>[];
  for (var i = 0; i < income.length; i++) {
    final (label, indent, row) = income[i];
    final y = top + 0.5 + i * rh;
    rows.add(t.txt(label, 11 + indent, y, 108 - indent, rh, fs: 11));
    if (row != null) {
      rows.addAll([
        t.fld('row${row}_date', 120, y, 22, rh, fs: 12, align: 'C'),
        t.fld('row${row}_amount_baht', 142, y, 22.3, rh, fs: 12, align: 'R'),
        t.fld('row${row}_amount_satang', 165, y, 6, rh, fs: 12, align: 'C'),
        t.fld('row${row}_tax_baht', 171, y, 22.3, rh, fs: 12, align: 'R'),
        t.fld('row${row}_tax_satang', 194, y, 6, rh, fs: 12, align: 'C'),
      ]);
    }
  }

  return [
    t.fld('copy_name', 10, 7, 150, 5, fs: 12, bold: true),
    t.fld('reprint_label', 150, 7, 50, 5, fs: 11, align: 'R'),
    t.txt('หนังสือรับรองการหักภาษี ณ ที่จ่าย', 10, 12.5, 78, 10, fs: 22, bold: true),
    t.txt('ตามมาตรา 50 ทวิ แห่งประมวลรัษฎากร', 88, 15.5, 52, 6, fs: 12),
    t.txt('เลขที่', 138, 15, 11, 7, bold: true),
    t.fld('cert_no', 148, 15, 26, 7, bold: true),
    t.txt('วันที่', 174, 15, 9, 7, bold: true),
    t.fld('cert_date', 182, 15, 18, 7, bold: true),
    ...party(22.5, 'ผู้มีหน้าที่หักภาษี ณ ที่จ่าย :', '', 'company_name', 'company_address', '', 'payer_tax_id_spaced'),
    ...party(53.5, 'ผู้ถูกหักภาษี ณ ที่จ่าย :', 'payee_code', 'payee_name', 'payee_address', 'payee_citizen_id_spaced', 'payee_tax_id_spaced'),
    // ลำดับที่ในแบบ
    t.box(10, 84.5, 190, 11.5),
    t.txt('ลำดับที่', 12, 87.5, 12, 6),
    PrintElement(id: t.id(), type: 'rect', x: 25, y: 86.3, w: 18, h: 8, strokeWidth: 0.6),
    t.txt('ในแบบ', 45, 87.5, 12, 6),
    ...check('pnd1_mark', '(1) ภ.ง.ด.1', 60, 85.5),
    ...check('pnd2_mark', '(2) ภ.ง.ด.1 ก', 95, 85.5),
    ...check('pnd3_mark', '(3) ภ.ง.ด.2', 130, 85.5),
    ...check('pnd4_mark', '(4) ภ.ง.ด.3', 165, 85.5),
    ...check('pnd5_mark', '(5) ภ.ง.ด.2 ก', 60, 90.5),
    ...check('pnd6_mark', '(6) ภ.ง.ด.3 ก', 95, 90.5),
    ...check('pnd7_mark', '(7) ภ.ง.ด.53', 130, 90.5),
    // ตารางเงินได้
    t.box(10, 96, 190, totalY + 6 - 96),
    t.txt('ประเภทเงินได้พึงประเมินที่จ่าย', 10, 98, 110, 7, fs: 16, bold: true, align: 'C'),
    t.txt('วัน เดือน หรือ\nปีภาษี ที่จ่าย', 120, 96.8, 22, 9, fs: 10.5, align: 'C', maxLines: 2),
    t.txt('จำนวนเงินที่จ่าย', 142, 98.5, 29, 6, fs: 11, align: 'C'),
    t.txt('ภาษีที่หัก\nและนำส่งไว้', 171, 96.8, 29, 9, fs: 11, align: 'C', maxLines: 2),
    hline(10, top, 190),
    vline(120, 96, totalY + 6 - 96),
    vline(142, 96, totalY + 6 - 96),
    vline(171, 96, totalY + 6 - 96),
    vline(165, top, totalY + 6 - top),
    vline(194, top, totalY + 6 - top),
    ...rows,
    hline(10, totalY - 0.5, 190),
    t.txt('รวมเงินที่จ่ายและภาษีที่หักนำส่ง', 10, totalY, 108, 6, bold: true, align: 'R'),
    t.fld('total_amount_baht', 142, totalY, 22.3, 6, bold: true, align: 'R'),
    t.fld('total_amount_satang', 165, totalY, 6, 6, bold: true, align: 'C'),
    t.fld('total_tax_baht', 171, totalY, 22.3, 6, bold: true, align: 'R'),
    t.fld('total_tax_satang', 194, totalY, 6, 6, bold: true, align: 'C'),
    // ตัวอักษร
    t.box(10, totalY + 6, 190, 7.5),
    t.txt('รวมเงินภาษีที่หักนำส่ง (ตัวอักษร)', 12, totalY + 6.8, 60, 6, fs: 13, bold: true),
    vline(72, totalY + 6, 7.5),
    t.fld('total_tax_text', 74, totalY + 6.8, 124, 6, bold: true),
    // ผู้จ่ายเงิน + กองทุน
    t.box(10, totalY + 13.5, 190, 19),
    t.txt('ผู้จ่ายเงิน', 12, totalY + 14.5, 15, 5, fs: 12),
    ...check('payer_opt1_mark', '(1) ออกภาษีให้ครั้งเดียว', 28, totalY + 14.5),
    ...check('payer_opt2_mark', '(2) ออกภาษีให้ตลอดไป', 68, totalY + 14.5),
    ...check('payer_opt3_mark', '(3) หักภาษี ณ ที่จ่าย', 108, totalY + 14.5),
    ...check('payer_opt4_mark', '(4) อื่นๆ (ระบุ)..................', 146, totalY + 14.5, lw: 50),
    t.txt('เงินสะสมจ่ายเข้ากองทุนสำรองเลี้ยงชีพ ใบอนุญาตเลขที่ .................................... จำนวนเงิน .................................... บาท', 12, totalY + 19.5, 186, 4.5, fs: 11),
    t.txt('เงินสะสมจ่ายเข้ากองทุนประกันสังคม จำนวนเงิน .................................... บาท  เลขบัญชีนายจ้าง ....................................', 12, totalY + 23.8, 186, 4.5, fs: 11),
    t.txt('เลขบัตรประกันสังคมของผู้ถูกหักภาษี ณ ที่จ่าย ....................................', 12, totalY + 28, 186, 4.5, fs: 11),
    // คำเตือน + ลงชื่อ
    t.box(10, totalY + 32.5, 190, 22),
    vline(70, totalY + 32.5, 22),
    t.txt('คำเตือน  ผู้มีหน้าที่ออกหนังสือรับรองการหักภาษี ณ ที่จ่าย ฝ่าฝืนไม่ปฏิบัติตามมาตรา 50 ทวิ แห่งประมวลรัษฎากร ต้องรับโทษทางอาญาตามมาตรา 35 แห่งประมวลรัษฎากร',
        12, totalY + 33.5, 56, 20, fs: 11, maxLines: 4),
    t.txt('ขอรับรองว่าข้อความและตัวเลขดังกล่าวข้างต้นถูกต้องตรงกับความจริงทุกประการ', 72, totalY + 33.5, 104, 5, fs: 11),
    t.txt('ลงชื่อ ............................................................ ผู้จ่ายเงิน', 72, totalY + 39.5, 104, 5.5, fs: 12),
    t.fld('cert_day', 76, totalY + 46, 12, 5.5, align: 'C'),
    t.txt('/', 88, totalY + 46, 4, 5.5, align: 'C'),
    t.fld('cert_month', 92, totalY + 46, 12, 5.5, align: 'C'),
    t.txt('/', 104, totalY + 46, 4, 5.5, align: 'C'),
    t.fld('cert_year_ce', 108, totalY + 46, 16, 5.5, align: 'C'),
    hline(76, totalY + 51.5, 48, sw: 0.4),
    t.txt('(วัน เดือน ปี ที่ออกหนังสือรับรองฯ)', 126, totalY + 46.5, 50, 5, fs: 10),
    PrintElement(id: t.id(), type: 'rect', x: 178, y: totalY + 35, w: 19, h: 16, strokeWidth: 0.4),
    t.txt('ประทับตรา\nนิติบุคคล\n(ถ้ามี)', 178, totalY + 36, 19, 14, fs: 9, align: 'C', maxLines: 3),
    t.txt('เอกสารจ่าย {payment_doc_no}', 10, totalY + 55, 100, 4.5, fs: 9),
  ];
}

// ── ใบสำคัญ GL ครึ่ง A4 (210 x 148.5 มม.) — แบบเดิมของระบบเก่า (GL_VOUCHER, user 2026-12-13) ─────────────────
// ฟอร์มเดียวทุกประเภทเอกสาร: หัวฟอร์ม = {doc_title} · บรรทัดผู้รับ/จ่ายเงิน และวิธีรับ/จ่าย พิมพ์เฉพาะเอกสารที่มีต้นทาง (ว่าง = ไม่พิมพ์คำนำหน้า)
// กระดาษต่อเนื่องสำเนาในตัว = พิมพ์ 1 ชุด · คอลัมน์ ฝ่าย/แผนก = มิติที่ 1/2 (เปลี่ยนฟิลด์ได้ในหน้าจอออกแบบ)
List<PrintElement> _starterGlVoucher(_T t) {
  const cols = <(String, String, double, String)>[
    ('account_code', 'รหัสบัญชี', 18, 'L'),
    ('account_name', 'รายละเอียด', 54, 'L'),
    ('line_ref_no', 'เลขที่อ้างอิง', 22, 'L'),
    ('line_ref_date', 'วันที่อ้างอิง', 17, 'C'),
    ('line_branch_code', 'สาขา', 11, 'C'),
    ('dim1_code', 'ฝ่าย', 11, 'C'),
    ('dim2_code', 'แผนก', 11, 'C'),
    ('debit', 'เดบิต', 23, 'R'),
    ('credit', 'เครดิต', 23, 'R'),
  ];
  const tableY = 38.0, headH = 8.0, rowH = 6.0, rows = 9;
  const footY = tableY + headH + rows * rowH + 1; // 101
  PrintElement lbl(String s, double x, double y, double w) => t.txt(s, x, y, w, 6, fs: 14);
  return [
    // หัวกระดาษ ซ้าย: บริษัท / ปีบัญชี / งวดบัญชี
    t.fld('company_name', 10, 8, 62, 6, fs: 15),
    lbl('ปีบัญชี', 10, 14, 18),
    t.fld('fiscal_year', 28, 14, 30, 6),
    lbl('งวดบัญชี', 10, 20, 18),
    t.fld('period_name', 28, 20, 40, 6),
    // ชื่อเอกสารตามประเภท
    t.fld('doc_title', 62, 7.5, 86, 9, fs: 20, bold: true, align: 'C'),
    t.fld('reprint_label', 62, 16, 86, 5, fs: 11, align: 'C'),
    // ขวา: เลขที่ / วันที่ / หน้าที่ / วันที่พิมพ์
    lbl('เลขที่', 150, 8, 20),
    t.fld('doc_no', 170, 8, 30, 6),
    lbl('วันที่', 150, 14, 20),
    t.fld('doc_date', 170, 14, 30, 6, fmt: 'dmyy'),
    lbl('หน้าที่', 150, 20, 20),
    t.txt('{page_no}/{page_count}', 170, 20, 30, 6),
    lbl('วันที่พิมพ์', 150, 26, 20),
    t.fld('print_date', 170, 26, 14, 6, fs: 13, fmt: 'dmyy'),
    t.fld('print_time', 184, 26, 16, 6, fs: 13),
    // ผู้รับ/จ่ายเงิน + เอกสารต้นทาง + วิธีรับ/จ่าย (ว่างเมื่อไม่มี)
    t.fld('party_name', 10, 26, 138, 6, prefix: '{party_label}   '),
    t.fld('ref_doc_no', 10, 32, 62, 5.5, fs: 13, prefix: 'อ้างอิง {source_doc_name} '),
    t.fld('ref_doc_date', 72, 32, 24, 5.5, fs: 13, fmt: 'dmyy', prefix: 'วันที่ '),
    t.fld('pay_line', 96, 32, 104, 5.5, fs: 12, prefix: '{pay_kind_label} '),
    // ตารางรายการบัญชี: กรอบเฉพาะหัวตาราง (เหมือนแบบเดิม)
    t.box(10, tableY, 190, headH),
    PrintElement(
      id: t.id(), type: 'table', x: 10, y: tableY, w: 190, h: headH + rows * rowH,
      fontSize: 14, rowHeight: rowH, headerHeight: headH, border: 'none', strokeWidth: 0.6,
      columns: [
        for (final (field, title, w, align) in cols)
          PrintColumn(field: field, title: title, w: w, align: align, fmt: field == 'line_ref_date' ? 'dmyy' : '',
              blankZero: field == 'debit' || field == 'credit'),
      ],
    ),
    // หมายเหตุ + รวม (หน้าสุดท้าย)
    t.box(10, footY, 190, 8, pages: 'last'),
    t.txt('หมายเหตุ', 12, footY + 1, 16, 6, bold: true, pages: 'last'),
    t.fld('description', 28, footY + 1, 100, 6, pages: 'last'),
    t.txt('รวม', 128, footY + 1, 20, 6, bold: true, align: 'R', pages: 'last'),
    t.fld('total_debit', 150, footY + 1, 26.5, 6, fs: 13, bold: true, align: 'R', pages: 'last'),
    t.fld('total_credit', 173.5, footY + 1, 26, 6, fs: 13, bold: true, align: 'R', pages: 'last'),
    // ลงชื่อ 4 ช่อง
    for (final (i, name) in ['ผู้จัดทำ', 'ผู้ตรวจสอบ/การเงิน', 'ผู้ตรวจสอบ/บัญชี', 'ผู้จัดการ'].indexed) ...[
      t.line(10 + i * 47.5 + 5, 128, 37.5),
      t.txt(name, 10 + i * 47.5 + 5, 130, 37.5, 6, align: 'C', pages: 'last'),
    ],
  ];
}

// ── หนังสือยืนยันการหักกลบลบหนี้ A4 (NETTING_CONFIRM, user 2026-12-16) ─────────────────
// จดหมายถึงคู่ค้า: ข้อความยืนยันสำเร็จรูป {body_text} + ตารางเอกสารสองฝั่ง (ยอดฝั่งลูกหนี้/เจ้าหนี้แยกคอลัมน์)
// + ลงนามสองฝ่าย (บริษัท / คู่ค้ายืนยันยอด) — ส่งให้คู่ค้าลงนามได้ตั้งแต่ร่าง
List<PrintElement> _starterNettingConfirm(_T t) => [
      PrintElement(id: t.id(), type: 'image', field: 'company_logo', x: 10, y: 10, w: 25, h: 22),
      t.fld('company_name', 38, 10, 110, 8, fs: 18, bold: true),
      t.fld('company_address', 38, 18, 110, 11, fs: 13, maxLines: 2),
      t.txt('เลขประจำตัวผู้เสียภาษี {company_tax_id_branch}', 38, 29, 110, 6, fs: 13),
      t.fld('reprint_label', 150, 10, 50, 6, fs: 12, align: 'R'),
      t.fld('doc_title', 10, 40, 190, 10, fs: 22, bold: true, align: 'C'),
      t.txt('เลขที่ {doc_no}', 130, 52, 70, 6, align: 'R'),
      t.txt('วันที่ {doc_date_long}', 130, 58, 70, 6, align: 'R'),
      t.txt('เรียน', 10, 66, 14, 6, bold: true),
      t.fld('customer_name', 24, 66, 176, 6, bold: true),
      t.fld('customer_address', 24, 72, 176, 11, fs: 13, maxLines: 2),
      t.txt('เลขประจำตัวผู้เสียภาษี {customer_tax_id_branch}   รหัสลูกค้า {customer_code} / ผู้ขาย {vendor_code}', 24, 83, 176, 6, fs: 13),
      t.fld('body_text', 10, 92, 190, 22, fs: 14, maxLines: 4),
      PrintElement(
        id: t.id(), type: 'table', x: 10, y: 116, w: 190, h: 98,
        fontSize: 13, rowHeight: 7, headerHeight: 8, border: 'box', strokeWidth: 0.6,
        columns: [
          PrintColumn(field: 'line_no', title: 'ลำดับ', w: 11, align: 'C'),
          PrintColumn(field: 'side_label', title: 'ประเภท', w: 50),
          PrintColumn(field: 'ref_doc_no', title: 'เลขที่เอกสาร', w: 30),
          PrintColumn(field: 'ref_doc_date', title: 'ลงวันที่', w: 22, align: 'C', fmt: 'dmy_be'),
          PrintColumn(field: 'due_date', title: 'ครบกำหนด', w: 21, align: 'C', fmt: 'dmy_be'),
          PrintColumn(field: 'ar_amount', title: 'ท่านค้างชำระบริษัท', w: 28, align: 'R', blankZero: true),
          PrintColumn(field: 'ap_amount', title: 'บริษัทค้างชำระท่าน', w: 28, align: 'R', blankZero: true),
        ],
      ),
      t.box(10, 216, 190, 16, pages: 'last'),
      t.txt('รวม', 12, 217, 120, 6, bold: true, align: 'R', pages: 'last'),
      t.fld('ar_total', 144, 217, 26, 6, bold: true, align: 'R', pages: 'last'),
      t.fld('ap_total', 172, 217, 26, 6, bold: true, align: 'R', pages: 'last'),
      t.txt('ยอดหักกลบลบหนี้ {amount} บาท ({amount_text})', 12, 224, 186, 7, fs: 15, bold: true, pages: 'last'),
      t.fld('description', 10, 234, 190, 6, fs: 13, prefix: 'หมายเหตุ: ', pages: 'last'),
      t.txt('ขอแสดงความนับถือ', 14, 244, 80, 6, align: 'C', pages: 'last'),
      t.txt('ในนาม {company_name}', 10, 250, 90, 6, fs: 13, align: 'C', pages: 'last'),
      t.line(20, 268, 70),
      t.txt('ผู้มีอำนาจลงนาม', 20, 269, 70, 6, align: 'C', pages: 'last'),
      t.txt('วันที่ ____/____/____', 20, 275, 70, 6, align: 'C', pages: 'last'),
      t.txt('ยืนยันยอดถูกต้อง', 116, 244, 80, 6, align: 'C', pages: 'last'),
      t.txt('ในนาม {customer_name}', 110, 250, 90, 6, fs: 13, align: 'C', pages: 'last'),
      t.line(120, 268, 70),
      t.txt('ผู้มีอำนาจลงนาม (พร้อมประทับตรา)', 120, 269, 70, 6, align: 'C', pages: 'last'),
      t.txt('วันที่ ____/____/____', 120, 275, 70, 6, align: 'C', pages: 'last'),
      t.pageNo(),
    ];

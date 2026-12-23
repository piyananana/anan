enum Mode {
  none,
  add,
  addHeader, // for document with header and detail
  addDetail, // for document with header and detail
  addRoot, // for tree views
  addChild, // for tree views
  edit,
  view,
  delete,
}

const Map<String, String> sysModules = {
  '': 'ไม่ระบุ (Unspecified)',
  '01': 'บัญชีแยกประเภท - General Ledger (GL)',
  '11': 'บัญชีลูกหนี้ - Accounts Receivable (AR)',
  '21': 'บัญชีเจ้าหนี้ - Accounts Payable (AP)',
  '31': 'สินค้าคงคลัง - Inventory Management (IM)',
  '41': 'สั่งขาย - Sale Order (SO)',
  '51': 'สั่งซื้อ - Purchase Order (PO)',
  '61': 'สั่งผลิต - Manufacturing Order (MO)',
  '81': 'เงินสดและเช็ค - Cash & Cheque Management(CM)',
  // '86': 'เงินมัดจำ - Deposit Management (DS)',
  // '91': 'ภาษีซื้อ - VAT Purchase (VP)',
  // '96': 'ภาษีขาย - VAT Sales (VS)',
};
// '01': 'บัญชีแยกประเภท'
const Map<String, String> glSysDocType = {
  '10': 'ตั้งยอดบัญชียกมา - Opening Balance',
  '20': 'ใบสำคัญรับ - Receive Voucher',
  '30': 'ใบสำคัญจ่าย - Payment Voucher',
  '40': 'ใบสำคัญทั่วไป - Journal Voucher',
  '50': 'ปรับปรุงบัญชี - Adjusting Entry',
  '60': 'ยกเลิกบัญชี - Reversing Entry',
  '70': 'ปิดบัญชี - Closing Entry',
  '81': 'ลูกหนี้ - AR Posting',
  '82': 'เจ้าหนี้ - AP Posting',
  '83': 'เงินสด - CM Posting',
  '84': 'สินค้าคงคลัง - IM Posting',
};
// '11': 'บัญชีลูกหนี้'
const Map<String, String> arSysDocType = {
  '10': 'ตั้งหนี้ - Billing', // sale (+ar +income)
  '30': 'เพิ่มหนี้ - Debit Note to Customer', // dn (+ar +income)
  '35': 'เพิ่มหนี้ใบแจ้งหนี้ - Debit Note to Customer Billing',  // dn (+ar +income)
  '50': 'ลดหนี้ - Credit Note to Customer', // cn (-ar -income)
  '55': 'ลดหนี้ใบแจ้งหนี้ - Credit Note to Customer Billing',  // cn (-ar -income)
  '60': 'รับเงินมัดจำ - Deposit', // deposit (+cash +deposit)
  '65': 'คืนเงินมัดจำ - Return Deposit',  // return deposit (-cash -deposit)
  '70': 'วางบิล - Bill Collection',  // bill collection (no GL)
  '80': 'รับชำระ - Receipt',  // receipt (+cash -ar)
};
// '21': 'บัญชีเจ้าหนี้'
const Map<String, String> apSysDocType = {
  '10': 'ตั้งหนี้ - Billing', // buy (+ap +expense)
  '30': 'ลดหนี้ - Credit Note from Supplier', // cn (-ap -expense)
  '35': 'ลดหนี้ใบแจ้งหนี้ - Credit Note from Supplier Billing',  // cn (-ap -expense)
  '50': 'เพิ่มหนี้ - Debit Note from Supplier', // dn (+ap +expense)
  '55': 'เพิ่มหนี้ใบแจ้งหนี้ - Debit Note from Supplier Billing',  // dn (+ap +expense)
  '60': 'จ่ายเงินมัดจำ - Pay Deposit',  // pay deposit (-cash +deposit)
  '65': 'รับคืนเงินมัดจำ - Return Deposit',  // return deposit (+cash -deposit)
  '70': 'แจ้งชำระ - Remittance Advice', // remittance advice (no GL)
  '80': 'จ่ายชำระ - Payment', // pay (-cash -ap)
};
// '31': 'สินค้าคงคลัง'
const Map<String, String> imSysDocType = {
  '10': 'รับสินค้า - Good Receipt', // receive(buy) (+stock +ap)
  '11': 'รับสินค้าพร้อมใบแจ้งหนี้ - Good Receipt with AP Billing', // receive(buy) (+stock +ap)
  '12': 'รับสินค้ารอใบแจ้งหนี้ - Good Receipt Pending AP Billing', // receive(buy) (+stock only) ตั้งหนี้+GL ทีหลังเมื่อได้ invoice
  '14': 'ซื้อเงินสด - Cash Purchase', // receive(buy) (+stock -cash) ตั้งหนี้ AP + จ่ายชำระ AP อัตโนมัติในครั้งเดียว (ต้องอนุมัติก่อน Post)
  '13': 'รับฝากขาย - Consignment Receipt', // receive (+stock, +consignment payable, ไม่ใช่ AP จริง) FIFO/SPECIFIC เท่านั้น — ตั้งหนี้ AP จริงทีหลังผ่าน Consignment Settlement ตามยอดขายจริง
  '16': 'คืนสินค้าฝากขาย - Consignment Return', // return (-stock -consignment payable) อ้างใบรับฝากขาย ('13') ตัดเฉพาะชั้นของใบนั้น ไม่มีเอกสาร AP — สร้างที่หน้าตั้งหนี้สินค้าฝากขาย
  '15': 'คืนสินค้า - Return to Supplier', // return (-stock -ap)
  '20': 'ลดหนี้เจ้าหนี้ - Credit Note from Supplier', // cn (-stock -ap)
  '25': 'เพิ่มหนี้เจ้าหนี้ - Debit Note from Supplier', // dn (+stock +ap)
  '30': 'ส่งสินค้า - Delivery Note', // delivery(sale) (-stock +ar)
  '31': 'ส่งสินค้าพร้อมใบแจ้งหนี้ - Delivery Note with AR Billing', // delivery(sale) (-stock +ar)
  '32': 'ส่งสินค้ารอใบแจ้งหนี้ - Delivery Note Pending AR Billing', // delivery(sale) (-stock only) ตั้งหนี้+GL ทีหลังเมื่อได้ invoice
  '33': 'ขายเงินสด - Cash Sale', // sale (-stock +cash) ตั้งหนี้ AR + รับชำระ AR อัตโนมัติในครั้งเดียว
  '35': 'รับคืนสินค้า - Return from Customer', // return (+stock -ar)
  '40': 'ลดหนี้ลูกหนี้ - Credit Note to Customer', // cn (+stock -ar)
  '45': 'เพิ่มหนี้ลูกหนี้ - Debit Note to Customer', // dn (-stock +ar)
  '60': 'เบิกสินค้า - Issue Stock', // issue (-stock) for project, ...
  '70': 'โอนสินค้า - Transfer in-out', // transfer between location (=stock)
  '75': 'ปรับมูลค่าสินค้า - Inventory Value Adjustment', // ปรับมูลค่าโดยไม่เปลี่ยนจำนวน (ใบปรับมูลค่าสินค้า imCostAdjController) — สร้างจากเมนูของตัวเองเท่านั้น
  '76': 'ปันต้นทุนแฝง - Landed Cost Allocation', // ปันค่าใช้จ่ายจากใบตั้งหนี้ AP เข้าต้นทุนสินค้าในใบรับ (imLandedCostController) — สร้างจากเมนูของตัวเองเท่านั้น
  '77': 'ทบทวนค่าเผื่อสินค้าลดมูลค่า - Inventory Write-down Review', // ค่าเผื่อ NRV/สินค้าเสื่อมสภาพสิ้นงวด (imNrvController) — ลงบัญชีเท่านั้น ไม่เปลี่ยนสต็อก สร้างจากเมนูของตัวเองเท่านั้น
  '79': 'คำนวณต้นทุนใหม่ - Inventory Recost', // คิดต้นทุนจ่าย AVG ใหม่ตามลำดับวันที่ + ปรับปรุงแยก (imRecostController) — สร้างจากเมนูของตัวเองเท่านั้น
  '78': 'ปรับต้นทุนมาตรฐาน - Standard Cost Revision', // เปลี่ยนต้นทุนมาตรฐาน + ตีมูลค่าคงเหลือทุกคลัง (imStdCostController) — สร้างจากเมนูของตัวเองเท่านั้น
  '80': 'ปรับยอดสินค้า - Adjust quantity', // adjust (+-stock) for Phys.Count, ...
  '85': 'เปลี่ยนแปลงราคา - Price Change', // im_price_change — เปลี่ยนราคาขาย/ซื้อใน im_price_list_detail เท่านั้น
                                          // ไม่กระทบจำนวน/มูลค่าสต็อกเลย อยู่ใต้ IM เพราะใช้ร่วมกันทั้งฝั่งซื้อ
                                          // (PURCHASE) และขาย (SALES) จะแยกไปอยู่ใต้ PO/SO อย่างเดียวไม่ได้
  '90': 'เบิกวัตถุดิบเข้าผลิต - Manufacturing Issue', // issue (-stock +wip) อ้างอิงใบสั่งผลิต (mo_header, sys_module='61')
  '95': 'รับสินค้าเข้าคลังจากการผลิต - Manufacturing Receipt', // receive(produce) (+stock -wip) อ้างอิงใบสั่งผลิตเดียวกัน
};
// '41': 'สั่งขาย'
const Map<String, String> soSysDocType = {
  '05': 'เสนอราคา - Sale Quote', // sale quote (no GL)
  '10': 'สั่งขาย - Sale Order', // sale order (no GL)
};
// '51': 'สั่งซื้อ'
const Map<String, String> poSysDocType = {
  '05': 'ขอซื้อ - Purchase Request', // purchase request (no GL)
  '10': 'สั่งซื้อ - Purchase Order', // purchase order (no GL)
};
// '61': 'สั่งผลิต' — ใบสั่งผลิต (mo_header) เป็นเอกสารแผนงาน ไม่แตะ GL/สต็อกเลย (มิเรอร์ PO/SO) ผลกระทบจริงต่อ
// สต็อก/บัญชีเกิดที่ธุรกรรม IM sys_doc_type '90' (เบิกวัตถุดิบเข้าผลิต) / '95' (รับสินค้าเข้าคลังจากการผลิต)
// แทน (ไม่ใช่ '20'/'30' ใต้ sys_module นี้แบบที่ร่างไว้ตอนแรก) ดูแผนออกแบบโมดูล MO
const Map<String, String> moSysDocType = {
  '10': 'สั่งผลิต - Manufacturing Order', // manufacturing order (no GL)
  // '40': 'ปรับปรุงสูตร - Manufacturing BOM Change', // ยังไม่ทำเฟสนี้ — workflow อนุมัติการแก้ไขสูตรการผลิต
};
// '81': 'เงินสดและเช็ค / Cash & Cheque Management (CM)'
const Map<String, String> cmSysDocType = {
  '10': 'รายรับ - Receipts',
  '15': 'รายรับจาก AR - Receipt from AR', // mirrors cm_receipt (created by AR posting) — read-only
  '20': 'รายจ่าย - Payments',
  '25': 'รายจ่ายจาก AP - Payment from AP', // mirrors cm_payment (created by AP posting) — read-only
  '30': 'เติมเงินสดย่อย - Petty Cash Replenishment',
  '40': 'เบิกเงินสดย่อย - Petty Cash Reimbursement',
  '50': 'โอนเงินระหว่างบัญชี - Inter Bank Transfers',
  '70': 'ค่าธรรมเนียมธนาคาร - Bank Charges',
  '90': 'ดอกเบี้ย - Interest',
};
// // '86': 'เงินมัดจำ'
// const Map<String, String> dsSysDocType = {
//   '': 'ไม่ระบุ',
// };
// // '91': 'ภาษีซื้อ'
// const Map<String, String> vpSysDocType = {
//   '': 'ไม่ระบุ',
// };
// // '96': 'ภาษีขาย'
// const Map<String, String> vsSysDocType = {
//   '': 'ไม่ระบุ',
// };

// const Map<int, String> periodNameThai = {
//   1: 'มกราคม',
//   2: 'กุมภาพันธ์',
//   3: 'มีนาคม',
//   4: 'เมษายน',
//   5: 'พฤษภาคม',
//   6: 'มิถุนายน',
//   7: 'กรกฎาคม',
//   8: 'สิงหาคม',
//   9: 'กันยายน',
//   10: 'ตุลาคม',
//   11: 'พฤศจิกายน',
//   12: 'ธันวาคม',
// };

// const Map<int, String> periodNameEng = {
//   1: 'January',
//   2: 'February',
//   3: 'March',
//   4: 'April',
//   5: 'May',
//   6: 'June',
//   7: 'July',
//   8: 'August',
//   9: 'September',
//   10: 'October',
//   11: 'November',
//   12: 'December',
// };

// const Map<int, String> periodShortNameThai = {
//   1: 'ม.ค.',
//   2: 'ก.พ.',
//   3: 'มี.ค.',
//   4: 'เม.ย.',
//   5: 'พ.ค.',
//   6: 'มิ.ย.',
//   7: 'ก.ค.',
//   8: 'ส.ค.',
//   9: 'ก.ย.',
//   10: 'ต.ค.',
//   11: 'พ.ย.',
//   12: 'ธ.ค.',
// };

// const Map<int, String> periodShortNameEng = {
//   1: 'Jan',
//   2: 'Feb',
//   3: 'Mar',
//   4: 'Apr',
//   5: 'May',
//   6: 'Jun',
//   7: 'Jul',
//   8: 'Aug',
//   9: 'Sep',
//   10: 'Oct',
//   11: 'Nov',
//   12: 'Dec',
// };

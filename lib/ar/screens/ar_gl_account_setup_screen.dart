// lib/ar/screens/ar_gl_account_setup_screen.dart
// ประเภทเอกสาร AR เชื่อมต่อ GL — หน้าตาแบบเดียวกับ IM (sa_gl_setup_kit.dart, user 2026-11-26)
// ช่องบัญชีต่อ sys_doc_type ตรงกับที่ arTransactionController.postGlEntry ใช้จริง (pattern_gl_setup_fields_match_posting)
import 'package:flutter/material.dart';
import '../../config/app_config.dart';
import '../../sa/widgets/sa_gl_setup_kit.dart';

bool _rev(String s) => ['10', '30', '35', '50', '55'].contains(s); // ตั้งหนี้/เพิ่มหนี้/ลดหนี้ (ลดหนี้กลับทิศ)
bool _cash(String s) => ['60', '65', '80'].contains(s); // มัดจำ / คืนมัดจำ / รับชำระ
bool _payMethod(String s) => _cash(s); // มัดจำ / คืนมัดจำ / รับชำระ — ทุกใบเลือกวิธีชำระได้ (บัญชีตามวิธีชำระ)
bool _isReceiptType(String s) => s == '80'; // รับชำระ

const _payFbTh = 'บัญชีเงินสด / ธนาคารด้านบน';
const _payFbEn = 'The Cash / Bank account above';
const _payLvTh = 'วิธีชำระ · บัญชีธนาคาร (CM)';
const _payLvEn = 'Payment method · bank account (CM)';

GlAcct _pay(String key, String th, String en) =>
    GlAcct(key, th, en, show: _payMethod, fbTh: _payFbTh, fbEn: _payFbEn, levelsTh: _payLvTh, levelsEn: _payLvEn);

final arGlSetupSpec = GlSetupSpec(
  module: 'AR',
  guideModule: 'AR',
  baseUrl: '${AppConfig.apiAr}/ar_gl_account_setup',
  placeholderTh: 'เลือกประเภทเอกสาร AR ด้านซ้าย',
  placeholderEn: 'Select an AR document type on the left',
  noGl: (s) => s == '70', // วางบิล ไม่ลงบัญชี
  groupOf: (s) => _cash(s) ? 'CASH' : 'BILL',
  groups: const [('BILL', 'ตั้งหนี้ / เพิ่มหนี้ / ลดหนี้', 'Invoices / notes'), ('CASH', 'มัดจำ / รับชำระ', 'Deposits / receipts')],
  // หลักการ (user 2026-12-27): ระบบเดิมแยกประเภทเอกสารตามวิธีชำระ (RCH เงินสด / RCQ เช็ค) — ANAN เลือกวิธีชำระในเอกสารได้
  // บัญชีเงินจึงมาจากวิธีชำระ / บัญชีธนาคาร และบัญชีมัดจำมาจากใบมัดจำ ช่องในหน้านี้เป็นค่าสำรอง
  banner: (s, e) => _cash(s) ? cashDocBanner(s, e, pay: false) : null,
  accounts: [
    GlAcct('ar_account_id', 'ลูกหนี้การค้า', 'Accounts receivable',
        show: (s) => _rev(s) || s == '80',
        fbTh: 'บัญชีของลูกค้า / กลุ่มลูกค้า (ใช้ก่อนบัญชีนี้เสมอ)',
        fbEn: 'The customer / customer group account (always checked before this one)',
        levelsTh: 'ลูกค้า · กลุ่มลูกค้า',
        levelsEn: 'Customer · customer group'),
    GlAcct('revenue_account_id', 'รายได้ขาย', 'Sales revenue',
        show: _rev,
        fbTh: 'บัญชีที่เลือกในแต่ละบรรทัดเอกสาร (ค่านี้เป็นค่าเริ่มต้นของบรรทัด)',
        fbEn: 'The account chosen on each document line (this is the line default)',
        levelsTh: 'บรรทัดเอกสาร',
        levelsEn: 'Document line'),
    GlAcct('vat_output_account_id', 'ภาษีขาย', 'Output VAT',
        show: (s) => _rev(s) || _cash(s),
        fbTh: 'บัญชีของรหัสอัตราภาษีที่เลือกในเอกสาร',
        fbEn: 'The account of the VAT rate chosen on the document',
        levelsTh: 'อัตราภาษี',
        levelsEn: 'VAT rate'),
    GlAcct('vat_pending_output_account_id', 'ภาษีขายรอตัดบัญชี', 'Deferred output VAT',
        show: (s) => _rev(s) || ['60', '80'].contains(s),
        optTh: 'ต้องตั้งเมื่อมีรายการ VAT รอตัด (ค่าบริการ / มัดจำ)',
        optEn: 'Needed only for deferred-VAT lines (services / deposits)'),
    GlAcct('discount_account_id', 'ส่วนลดจ่าย', 'Discount given',
        show: _rev, fbTh: 'ลงรายได้สุทธิหลังหักส่วนลด', fbEn: 'Revenue is posted net of discount'),
    GlAcct('advance_account_id', 'เงินมัดจำรับ', 'Advance received',
        show: _cash,
        requiredFor: (s) => s == '60', // ใบหัก / คืนมัดจำใช้บัญชีของใบมัดจำ ช่องนี้เป็นค่าสำรอง
        optTh: kDepositAcctFbTh,
        optEn: kDepositAcctFbEn),
    const GlAcct('cash_account_id', 'เงินสด / ธนาคาร', 'Cash / bank',
        show: _cash,
        fbTh: kCashAcctFbTh,
        fbEn: kCashAcctFbEn,
        levelsTh: _payLvTh,
        levelsEn: _payLvEn),
    _pay('check_account_id', 'เช็ค', 'Cheque'),
    _pay('transfer_account_id', 'โอนเงิน', 'Transfer'),
    _pay('credit_card_account_id', 'บัตรเครดิต', 'Credit card'),
    _pay('debit_card_account_id', 'บัตรเดบิต', 'Debit card'),
    _pay('qr_code_account_id', 'QR Code / พร้อมเพย์', 'QR code / PromptPay'),
    _pay('mobile_banking_account_id', 'Mobile / Internet Banking', 'Mobile / internet banking'),
    _pay('bill_of_exchange_account_id', 'ตั๋วแลกเงิน', 'Bill of exchange'),
    GlAcct('wht_account_id', 'ภาษีถูกหัก ณ ที่จ่าย', 'Withholding tax deducted',
        show: (s) => s == '80', optTh: 'ต้องตั้งเมื่อลูกค้าหักภาษี ณ ที่จ่าย', optEn: 'Needed only when the customer withholds tax'),
    GlAcct('receipt_fee_account_id', 'ค่าธรรมเนียม/ส่วนขาดรับชำระ', 'Receipt fee / short payment',
        show: (s) => s == '80',
        optTh: 'ต้องตั้งเมื่อยอมรับเงินโอนขาด (ค่าธรรมเนียมโอน) — ตั้งวงเงินด้านล่างด้วย',
        optEn: 'Needed only to accept short transfers (bank fees) — also set the limit below'),
    GlAcct('fx_gain_account_id', 'กำไรจากอัตราแลกเปลี่ยน', 'FX gain',
        show: (s) => ['10', '80'].contains(s), optTh: 'ต้องตั้งเมื่ออัตราแลกเปลี่ยนต่างกัน', optEn: 'Needed only when exchange rates differ'),
    GlAcct('fx_loss_account_id', 'ขาดทุนจากอัตราแลกเปลี่ยน', 'FX loss',
        show: (s) => ['10', '80'].contains(s), optTh: 'ต้องตั้งเมื่ออัตราแลกเปลี่ยนต่างกัน', optEn: 'Needed only when exchange rates differ'),
  ],
  numbers: const [
    GlNum('receipt_fee_limit', 'วงเงินค่าธรรมเนียม/ส่วนขาดต่อใบ (บาท)', 'Fee / short-payment limit per receipt (THB)',
        show: _isReceiptType,
        hintTh: 'ใบรับชำระบันทึกยอดที่ลูกค้าโอนขาดเป็นค่าธรรมเนียมได้ไม่เกินยอดนี้ — 0 = ไม่อนุญาต',
        hintEn: 'A receipt can book a short payment as a fee up to this amount — 0 = not allowed'),
  ],
  journal: (s) => switch (s) {
    '10' || '30' || '35' => [
        const GlJSection([
          GlJ('Dr', 'ar_account_id'),
          GlJ('Dr', 'discount_account_id', 'ถ้ามีส่วนลด', 'if a discount applies'),
          GlJ('  Cr', 'revenue_account_id', 'ต่อบรรทัด', 'per line'),
          GlJ('  Cr', 'vat_output_account_id'),
          GlJ('  Cr', 'vat_pending_output_account_id', 'บรรทัด VAT รอตัด', 'deferred-VAT lines'),
        ]),
        if (s == '10')
          const GlJSection([
            GlJ('Dr', 'fx_loss_account_id', 'ขาดทุน', 'loss'),
            GlJ('  Cr', 'fx_gain_account_id', 'กำไร', 'gain'),
          ], th: 'หักมัดจำที่อัตราแลกเปลี่ยนต่างกัน', en: 'Deposit deducted at a different exchange rate'),
      ],
    '50' || '55' => const [
        GlJSection([
          GlJ('Dr', 'revenue_account_id', 'ต่อบรรทัด', 'per line'),
          GlJ('Dr', 'vat_output_account_id'),
          GlJ('Dr', 'vat_pending_output_account_id', 'บรรทัด VAT รอตัด', 'deferred-VAT lines'),
          GlJ('  Cr', 'discount_account_id', 'ถ้ามีส่วนลด', 'if a discount applies'),
          GlJ('  Cr', 'ar_account_id'),
        ]),
      ],
    '60' => const [
        GlJSection([
          GlJ('Dr', 'cash_account_id', 'หรือบัญชีตามวิธีชำระ', 'or the per-method account'),
          GlJ('  Cr', 'advance_account_id'),
          GlJ('  Cr', 'vat_output_account_id', 'ถ้ามี VAT', 'if VAT applies'),
        ]),
      ],
    '65' => const [
        GlJSection([
          GlJ('Dr', 'advance_account_id', 'บัญชีของใบมัดจำ', "the deposit's account"),
          GlJ('Dr', 'vat_output_account_id', 'กลับรายการ VAT มัดจำ', 'reverse the deposit VAT'),
          GlJ('  Cr', 'cash_account_id', 'หรือบัญชีตามวิธีชำระ', 'or the per-method account'),
        ]),
      ],
    '80' => const [
        GlJSection([
          GlJ('Dr', 'cash_account_id', 'หรือบัญชีตามวิธีชำระ', 'or the per-method account'),
          GlJ('Dr', 'advance_account_id', 'ตัดมัดจำ — บัญชีของใบมัดจำ', "deposit applied — the deposit's account"),
          GlJ('Dr', 'wht_account_id', 'ถ้าลูกค้าหักภาษี', 'if tax is withheld'),
          GlJ('Dr', 'receipt_fee_account_id', 'ถ้าลูกค้าโอนขาด (ค่าธรรมเนียม)', 'if the customer paid short (fee)'),
          GlJ('Dr', 'fx_loss_account_id', 'ขาดทุน FX', 'FX loss'),
          GlJ('  Cr', 'ar_account_id', 'บัญชีที่ใบแจ้งหนี้ลงไว้ / รับเกินเป็นเครดิตลูกค้า', 'the account each invoice was posted to / overpayment as customer credit'),
          GlJ('  Cr', 'fx_gain_account_id', 'กำไร FX', 'FX gain'),
        ]),
        GlJSection([
          GlJ('Dr', 'vat_pending_output_account_id'),
          GlJ('  Cr', 'vat_output_account_id'),
        ], th: 'รับรู้ภาษีขายรอตัด (รายการ VAT รอตัด)', en: 'Recognise deferred output VAT (deferred-VAT lines)'),
      ],
    _ => const <GlJSection>[],
  },
);

class ArGlAccountSetupScreen extends StatelessWidget {
  const ArGlAccountSetupScreen({super.key});

  @override
  Widget build(BuildContext context) => GlSetupScreen(spec: arGlSetupSpec);
}

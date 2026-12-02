import 'package:flutter/material.dart';
import '../../config/app_config.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/widgets/sa_master_reset_view.dart';

// ส่วนที่ 3 (user 2026-12-02): ตัวเลขสรุป + ผลกระทบ; backend ล้างช่องอ้างอิงลูกค้า/ผู้วางบิลก่อนลบ (เดิมลบล้มเมื่อมีการอ้างอิง)
// ล้างข้อมูลหลัก/การตั้งค่าของ AR — ธุรกรรมล้างที่หน้าจอ "ล้างธุรกรรมทุกโมดูล" (SaSystemResetScreen)
class ArResetScreen extends StatelessWidget {
  const ArResetScreen({super.key});

  static String _rows(Map<String, dynamic>? c, String key, bool en) =>
      '$key (${c?[key] ?? '-'} ${en ? 'rows' : 'รายการ'})';

  static int _n(Map<String, dynamic>? c, String key) => (c?[key] as num?)?.toInt() ?? 0;

  /// รหัสลูกค้าถัดไปตามรูปแบบที่ตั้งไว้ (ไม่รวมส่วนวันที่)
  static String _nextCode(Map<String, dynamic>? c) {
    final r = c?['ar_customer_running'] as Map?;
    if (r == null) return '-';
    final len = (r['running_length'] as num?)?.toInt() ?? 4;
    final no = '${r['next_running_number'] ?? 1}'.padLeft(len, '0');
    return '${r['format_prefix'] ?? ''}${r['format_separator'] ?? ''}$no';
  }

  @override
  Widget build(BuildContext context) {
    return MasterResetView(
      countsUrl: '${AppConfig.apiAr}/ar_reset_master/counts',
      resetUrl: '${AppConfig.apiAr}/ar_reset_master',
      descriptionTh: 'ฟังก์ชันนี้จะลบข้อมูลหลักของ AR (ลูกค้า, กลุ่มลูกค้า, ผู้วางบิล/รับชำระ) '
          'และ/หรือคืนค่าการตั้งค่าตามที่เลือกไว้ด้านล่างอย่างถาวร',
      descriptionEn: 'Permanently deletes AR master data (customers, customer groups, billing/collection staff) '
          'and/or resets the settings selected below.',
      kpis: (c, en) => [
        ImKpi(en ? 'Customers' : 'ลูกค้า', '${c?['ar_customer'] ?? '-'}',
            en ? 'active ${_n(c, 'ar_customer_active')} · inactive ${_n(c, 'ar_customer') - _n(c, 'ar_customer_active')}'
                : 'ใช้งาน ${_n(c, 'ar_customer_active')} · ปิดใช้ ${_n(c, 'ar_customer') - _n(c, 'ar_customer_active')}'),
        ImKpi(en ? 'Groups / staff' : 'กลุ่ม / ผู้วางบิล', '${c?['ar_customer_group'] ?? '-'} / ${c?['ar_collector'] ?? '-'}',
            en ? 'customers referencing ${_n(c, 'ar_customer_with_group')} / ${_n(c, 'ar_customer_with_collector')}'
                : 'ลูกค้าที่อ้างอิง ${_n(c, 'ar_customer_with_group')} / ${_n(c, 'ar_customer_with_collector')}'),
        ImKpi(en ? 'Settings' : 'การตั้งค่า', '${_n(c, 'ar_gl_account_setup')}',
            en ? 'GL links · ${_n(c, 'ar_allowance_rule')} allowance bands' : 'เชื่อม GL · กฎค่าเผื่อ ${_n(c, 'ar_allowance_rule')} ช่วง'),
        ImKpi(en ? 'Next customer code' : 'รหัสลูกค้าถัดไป', _nextCode(c),
            (c?['ar_customer_running'] as Map?)?['is_auto_numbering'] == true
                ? (en ? 'auto-numbering on' : 'ออกรหัสอัตโนมัติ: เปิด')
                : (en ? 'auto-numbering off' : 'ออกรหัสอัตโนมัติ: ปิด')),
      ],
      options: [
        MasterResetOption(
          bodyKey: 'resetCustomerRunning',
          icon: Icons.tag,
          color: Colors.indigo[700]!,
          titleTh: 'ตั้งค่ารหัสลูกค้าอัตโนมัติ',
          titleEn: 'Customer code auto-numbering',
          subtitle: (c, en) {
            final r = c?['ar_customer_running'];
            final on = r?['is_auto_numbering'] == true;
            return en
                ? 'ar_customer_running — enabled: ${on ? 'yes' : 'no'}, next number: ${r?['next_running_number'] ?? '-'}'
                : 'ar_customer_running — เปิดใช้งาน: ${on ? 'ใช่' : 'ไม่ใช่'}, เลขที่ถัดไป: ${r?['next_running_number'] ?? '-'}';
          },
          details: const [
            ('คืนค่าเป็นค่าเริ่มต้น: ปิดใช้งาน, รูปแบบ CUST-0001, เลขที่ถัดไป = 1',
             'Back to defaults: disabled, format CUST-0001, next number = 1'),
          ],
        ),
        MasterResetOption(
          bodyKey: 'resetCustomers',
          icon: Icons.people,
          color: Colors.red[700]!,
          titleTh: 'ลูกค้า',
          titleEn: 'Customers',
          subtitle: (c, en) => en
              ? 'ar_customer (${c?['ar_customer'] ?? '-'} rows) · ${c?['ar_customer_child_rows'] ?? '-'} detail rows'
              : 'ar_customer (${c?['ar_customer'] ?? '-'} ราย) · ข้อมูลย่อย ${c?['ar_customer_child_rows'] ?? '-'} แถว',
          impact: (c, en) => _n(c, 'im_default_customer') == 0
              ? null
              : (en ? 'The default cash-sale customer in the IM GL setup becomes empty' : 'ลูกค้าเริ่มต้นของขายเงินสด (ตั้งค่า GL ของ IM) จะว่าง'),
          details: const [
            ('ลบลูกค้าทั้งหมด รวมที่อยู่/ผู้ติดต่อ/บัญชีธนาคาร/เงื่อนไขวางบิล-รับชำระ/พนักงานขาย',
             'Deletes all customers incl. addresses, contacts, bank accounts, billing/payment conditions and salespersons'),
          ],
        ),
        MasterResetOption(
          bodyKey: 'resetCustomerGroups',
          icon: Icons.groups,
          color: Colors.blue[700]!,
          titleTh: 'กลุ่มลูกค้า',
          titleEn: 'Customer groups',
          subtitle: (c, en) => _rows(c, 'ar_customer_group', en),
          impact: (c, en) => _n(c, 'ar_customer_with_group') == 0
              ? null
              : (en ? '${_n(c, 'ar_customer_with_group')} customers will have no group' : 'ลูกค้า ${_n(c, 'ar_customer_with_group')} รายจะไม่มีกลุ่ม'),
          details: const [
            ('ลบกลุ่มลูกค้าทั้งหมด รวมเงื่อนไขวางบิล/รับชำระของกลุ่ม',
             'Deletes all customer groups incl. group billing/payment conditions'),
            ('ลูกค้าที่อยู่ในกลุ่มจะไม่มีกลุ่ม (บัญชีลูกหนี้/เงื่อนไขที่ได้จากกลุ่มหายไปด้วย)',
             'Customers in these groups are left without a group (accounts/conditions taken from the group are lost)'),
          ],
        ),
        MasterResetOption(
          bodyKey: 'resetCollectors',
          icon: Icons.badge,
          color: Colors.brown[600]!,
          titleTh: 'ผู้วางบิล/รับชำระ',
          titleEn: 'Billing/collection staff',
          subtitle: (c, en) => _rows(c, 'ar_collector', en),
          impact: (c, en) => _n(c, 'ar_customer_with_collector') == 0
              ? null
              : (en
                  ? '${_n(c, 'ar_customer_with_collector')} customers reference them — their billing/collection staff becomes empty'
                  : 'ลูกค้า ${_n(c, 'ar_customer_with_collector')} รายอ้างอิงอยู่ — ช่องผู้วางบิล/รับชำระของลูกค้าจะว่าง'),
          details: const [
            ('ล้างช่องผู้วางบิล/รับชำระของลูกค้าให้ว่างก่อนลบ', 'Clears the billing/collection staff on customers before deleting'),
          ],
        ),
        MasterResetOption(
          bodyKey: 'resetGlAccountSetup',
          icon: Icons.account_balance,
          color: Colors.teal[700]!,
          titleTh: 'ตั้งค่าเชื่อมต่อ GL',
          titleEn: 'GL account setup',
          subtitle: (c, en) => _rows(c, 'ar_gl_account_setup', en),
          details: const [
            ('ลบการตั้งค่าบัญชีเชื่อมต่อ GL ตามประเภทเอกสาร/วิธีรับชำระเงินทั้งหมด',
             'Deletes all GL account mappings by document type / payment method'),
          ],
        ),
        MasterResetOption(
          bodyKey: 'resetYearEndSetup',
          icon: Icons.event_note,
          color: Colors.deepPurple[600]!,
          titleTh: 'ตั้งค่าปิดสิ้นปี',
          titleEn: 'Year-end setup',
          subtitle: (c, en) {
            final set = c?['ar_year_end_setup_configured'] == true;
            return en
                ? 'FX/allowance accounts: ${set ? 'configured' : 'not configured'}  |  allowance rules (${c?['ar_allowance_rule'] ?? '-'})'
                : 'บัญชี FX/Allowance: ${set ? 'ตั้งค่าแล้ว' : 'ยังไม่ตั้งค่า'}  |  กฎ % สำรอง (${c?['ar_allowance_rule'] ?? '-'})';
          },
          details: const [
            ('คืนค่าบัญชี FX Gain/Loss และ Allowance เป็นค่าว่าง', 'Clears the FX gain/loss and allowance accounts'),
            ('คืนค่ากฎ % สำรองหนี้สูญเป็นค่าเริ่มต้น 4 ช่วงอายุหนี้', 'Resets allowance rules to the default 4 aging bands'),
          ],
        ),
      ],
    );
  }
}

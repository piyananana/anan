import 'package:flutter/material.dart';
import '../../config/app_config.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/widgets/sa_master_reset_view.dart';

// ส่วนที่ 3 (user 2026-12-02): ตัวเลขสรุป + ผลกระทบ; backend ล้างช่องอ้างอิงผู้ขายก่อนลบ (เดิมลบล้มเมื่อ IM ตั้งผู้ขายเริ่มต้นซื้อเงินสดไว้)
// ล้างข้อมูลหลัก/การตั้งค่าของ AP — ธุรกรรมล้างที่หน้าจอ "ล้างธุรกรรมทุกโมดูล" (SaSystemResetScreen)
class ApResetScreen extends StatelessWidget {
  const ApResetScreen({super.key});

  static String _rows(Map<String, dynamic>? c, String key, bool en) =>
      '$key (${c?[key] ?? '-'} ${en ? 'rows' : 'รายการ'})';

  static int _n(Map<String, dynamic>? c, String key) => (c?[key] as num?)?.toInt() ?? 0;

  /// รหัสผู้ขายถัดไปตามรูปแบบที่ตั้งไว้ (ไม่รวมส่วนวันที่)
  static String _nextCode(Map<String, dynamic>? c) {
    final r = c?['ap_vendor_running'] as Map?;
    if (r == null) return '-';
    final len = (r['running_length'] as num?)?.toInt() ?? 4;
    return '${r['format_prefix'] ?? ''}${r['format_separator'] ?? ''}${'${r['next_running_number'] ?? 1}'.padLeft(len, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return MasterResetView(
      countsUrl: '${AppConfig.apiAp}/ap_reset_master/counts',
      resetUrl: '${AppConfig.apiAp}/ap_reset_master',
      descriptionTh: 'ฟังก์ชันนี้จะลบข้อมูลหลักของ AP (เจ้าหนี้, กลุ่มเจ้าหนี้) '
          'และ/หรือคืนค่าการตั้งค่าตามที่เลือกไว้ด้านล่างอย่างถาวร',
      descriptionEn: 'Permanently deletes AP master data (vendors, vendor groups) '
          'and/or resets the settings selected below.',
      kpis: (c, en) => [
        ImKpi(en ? 'Vendors' : 'ผู้ขาย', '${c?['ap_vendor'] ?? '-'}',
            en ? 'juristic ${_n(c, 'ap_vendor') - _n(c, 'ap_vendor_individual')} · individual ${_n(c, 'ap_vendor_individual')}'
                : 'นิติบุคคล ${_n(c, 'ap_vendor') - _n(c, 'ap_vendor_individual')} · บุคคลธรรมดา ${_n(c, 'ap_vendor_individual')}'),
        ImKpi(en ? 'Vendor groups' : 'กลุ่มผู้ขาย', '${c?['ap_vendor_group'] ?? '-'}',
            en ? '${_n(c, 'ap_vendor_with_group')} vendors reference them' : 'ผู้ขายที่อ้างอิง ${_n(c, 'ap_vendor_with_group')}'),
        ImKpi(en ? 'Settings' : 'การตั้งค่า', '${_n(c, 'ap_gl_account_setup')}',
            en ? 'GL links · year-end ${c?['ap_year_end_setup_configured'] == true ? 'set' : 'not set'}' : 'เชื่อม GL · ปิดสิ้นปี${c?['ap_year_end_setup_configured'] == true ? 'ตั้งแล้ว' : 'ยังไม่ตั้ง'}'),
        ImKpi(en ? 'Next vendor code' : 'รหัสผู้ขายถัดไป', _nextCode(c),
            (c?['ap_vendor_running'] as Map?)?['is_auto_numbering'] == true ? (en ? 'auto-numbering on' : 'ออกรหัสอัตโนมัติ: เปิด') : (en ? 'auto-numbering off' : 'ออกรหัสอัตโนมัติ: ปิด')),
      ],
      options: [
        MasterResetOption(
          bodyKey: 'resetVendorRunning',
          icon: Icons.tag,
          color: Colors.indigo[700]!,
          titleTh: 'ตั้งค่ารหัสเจ้าหนี้อัตโนมัติ',
          titleEn: 'Vendor code auto-numbering',
          subtitle: (c, en) {
            final r = c?['ap_vendor_running'];
            final on = r?['is_auto_numbering'] == true;
            return en
                ? 'ap_vendor_running — enabled: ${on ? 'yes' : 'no'}, next number: ${r?['next_running_number'] ?? '-'}'
                : 'ap_vendor_running — เปิดใช้งาน: ${on ? 'ใช่' : 'ไม่ใช่'}, เลขที่ถัดไป: ${r?['next_running_number'] ?? '-'}';
          },
          details: const [
            ('คืนค่าเป็นค่าเริ่มต้น: ปิดใช้งาน, รูปแบบ VENDOR-0001, เลขที่ถัดไป = 1',
             'Back to defaults: disabled, format VENDOR-0001, next number = 1'),
          ],
        ),
        MasterResetOption(
          bodyKey: 'resetVendors',
          icon: Icons.store,
          color: Colors.red[700]!,
          titleTh: 'เจ้าหนี้',
          titleEn: 'Vendors',
          subtitle: (c, en) => en
              ? 'ap_vendor (${c?['ap_vendor'] ?? '-'} rows) · ${c?['ap_vendor_child_rows'] ?? '-'} detail rows'
              : 'ap_vendor (${c?['ap_vendor'] ?? '-'} ราย) · ข้อมูลย่อย ${c?['ap_vendor_child_rows'] ?? '-'} แถว',
          impact: (c, en) => _n(c, 'im_default_vendor') == 0
              ? null
              : (en ? 'The default cash-purchase vendor in the IM GL setup becomes empty' : 'ผู้ขายเริ่มต้นของซื้อเงินสด (ตั้งค่า GL ของ IM) จะว่าง'),
          details: const [
            ('ลบเจ้าหนี้ทั้งหมด รวมที่อยู่/ผู้ติดต่อ/บัญชีธนาคาร',
             'Deletes all vendors incl. addresses, contacts and bank accounts'),
          ],
        ),
        MasterResetOption(
          bodyKey: 'resetVendorGroups',
          icon: Icons.groups,
          color: Colors.blue[700]!,
          titleTh: 'กลุ่มเจ้าหนี้',
          titleEn: 'Vendor groups',
          subtitle: (c, en) => _rows(c, 'ap_vendor_group', en),
          impact: (c, en) => _n(c, 'ap_vendor_with_group') == 0
              ? null
              : (en ? '${_n(c, 'ap_vendor_with_group')} vendors will have no group' : 'ผู้ขาย ${_n(c, 'ap_vendor_with_group')} รายจะไม่มีกลุ่ม'),
          details: const [
            ('ผู้ขายที่อยู่ในกลุ่มจะไม่มีกลุ่ม (บัญชีเจ้าหนี้ที่ได้จากกลุ่มหายไปด้วย)',
             'Vendors in these groups are left without a group (the AP account taken from the group is lost)'),
          ],
        ),
        MasterResetOption(
          bodyKey: 'resetGlAccountSetup',
          icon: Icons.account_balance,
          color: Colors.teal[700]!,
          titleTh: 'ตั้งค่าเชื่อมต่อ GL',
          titleEn: 'GL account setup',
          subtitle: (c, en) => _rows(c, 'ap_gl_account_setup', en),
          details: const [
            ('ลบการตั้งค่าบัญชีเชื่อมต่อ GL ตามประเภทเอกสาร/วิธีชำระเงินทั้งหมด',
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
            final set = c?['ap_year_end_setup_configured'] == true;
            return en
                ? 'FX accounts: ${set ? 'configured' : 'not configured'}'
                : 'บัญชี FX: ${set ? 'ตั้งค่าแล้ว' : 'ยังไม่ตั้งค่า'}';
          },
          details: const [
            ('คืนค่าบัญชี FX Gain/Loss และประเภทเอกสาร GL ของการตีราคาเป็นค่าว่าง',
             'Clears the FX gain/loss accounts and the revaluation GL document type'),
          ],
        ),
      ],
    );
  }
}

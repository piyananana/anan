// lib/ap/screens/ap_wht_filing_screen.dart — ยื่นแบบ ภ.ง.ด.3 / ภ.ง.ด.53 ต่อกรมสรรพากร + เลขที่ใบเสร็จของสรรพากร (user 2026-12-13)
//   ซ้าย: เดือนภาษี · แบบ (ภ.ง.ด.53 / ภ.ง.ด.3) · รวมรายจ่าย CM
//   ขวา: ตัวเลขสรุป + แท็บ แบบที่ยื่น / รายการรอยื่น / ใบแนบ (ตัวอย่างพิมพ์)
//   ขั้นตอน: สร้างแบบยื่น (ปกติ / เพิ่มเติมครั้งที่ n จากรายการที่ยังไม่ได้ยื่น) → ส่งออกแฟ้ม .txt ตาม Format กลาง V2.0 ของกรมสรรพากร
//            (นำเข้า e-Filing / RD Prep) + พิมพ์ใบแนบ → ยื่นแล้วบันทึกเลขที่/วันที่ใบเสร็จรับเงินของกรมสรรพากร
//   รายการที่ยื่นแล้วแต่เอกสารถูกแก้/ถอยเป็นร่างภายหลัง แสดงเตือนให้ตรวจและยื่นเพิ่มเติม
//   backend: /ap_wht_filing (controllers/ap/apWhtFilingController.js)
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:anan/config/api_http.dart' as http;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:provider/provider.dart';
import '../../config/app_config.dart';
import '../../ar/widgets/ar_report_kit.dart' show arNum;
import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_company.dart';
import '../../sa/models/sa_menu.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_app_l10n.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../../utils/date_utils.dart';
import '../../utils/file_download.dart';
import '../utils/ap_wht_filing_pdf.dart';
import '../../widgets/zoomable_pdf_preview.dart';

final _fmt = NumberFormat('#,##0.00', 'en_US');
final _dateFmt = DateFormat('dd/MM/yyyy');

class ApWhtFilingScreen extends StatefulWidget {
  const ApWhtFilingScreen({super.key});
  @override
  State<ApWhtFilingScreen> createState() => _ApWhtFilingScreenState();
}

class _ApWhtFilingScreenState extends State<ApWhtFilingScreen> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  bool _isEnglish = false;

  int _month = DateTime.now().month;
  int _year = DateTime.now().year;
  String _pnd = 'pnd53';
  bool _withCm = true;

  List<Map<String, dynamic>> _filings = [];
  List<Map<String, dynamic>> _pending = [];
  List<Map<String, dynamic>> _changed = [];
  Map<String, dynamic> _defaults = {};
  int _nextFormType = 0;
  String _companyNid = '';
  Company? _company;
  String _userName = '';

  bool _loaded = false, _busy = false;
  int _tab = 0, _previewVersion = 0;
  int? _previewId;
  String _runCond = '';

  static const _monthTh = ['', 'มกราคม', 'กุมภาพันธ์', 'มีนาคม', 'เมษายน', 'พฤษภาคม', 'มิถุนายน', 'กรกฎาคม', 'สิงหาคม', 'กันยายน', 'ตุลาคม', 'พฤศจิกายน', 'ธันวาคม'];
  static const _monthEn = ['', 'January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      _userName = (await AuthService().getAuthHeader())['UserName'] ?? '';
      _company = await CompanyService().fetchCompany();
    } catch (_) {}
    await _load();
  }

  Future<Map<String, String>> _headers() async => {...await AuthService().getAuthHeader(), 'Content-Type': 'application/json'};

  String _errOf(http.Response r) {
    try {
      final j = json.decode(r.body);
      return '${(_isEnglish ? j['message_en'] : null) ?? j['message'] ?? r.statusCode}';
    } catch (_) {
      return '${r.statusCode}';
    }
  }

  void _showErr(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg.replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
  }

  void _showOk(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg), backgroundColor: Colors.green[700]));
  }

  String _period(bool e) => e ? '${_monthEn[_month]} $_year' : '${_monthTh[_month]} พ.ศ. ${_year + 543}';
  String _formName(bool e, [String? f]) => (f ?? _pnd) == 'pnd3' ? (e ? 'PND 3' : 'ภ.ง.ด.3') : (e ? 'PND 53' : 'ภ.ง.ด.53');
  String _kind(bool e, int ft) => ft == 0 ? (e ? 'Normal filing' : 'ยื่นปกติ') : (e ? 'Additional filing no. $ft' : 'ยื่นเพิ่มเติมครั้งที่ $ft');
  static String _taxId(String v) {
    final d = v.replaceAll(RegExp(r'\D'), '');
    if (d.length != 13) return v;
    return '${d[0]}-${d.substring(1, 5)}-${d.substring(5, 10)}-${d.substring(10, 12)}-${d[12]}';
  }

  Future<void> _load() async {
    setState(() => _busy = true);
    try {
      final r = await http.get(
          Uri.parse('${AppConfig.apiAp}/ap_wht_filing').replace(queryParameters: {
            'month': '$_month',
            'year': '$_year',
            'pnd_form': _pnd,
            if (!_withCm) 'include_cm': 'false',
          }),
          headers: await _headers());
      if (r.statusCode != 200) throw Exception(_errOf(r));
      final j = json.decode(r.body) as Map<String, dynamic>;
      if (!mounted) return;
      final e = _isEnglish;
      setState(() {
        _filings = (j['filings'] as List).cast<Map<String, dynamic>>();
        _pending = (j['pending'] as List).cast<Map<String, dynamic>>();
        _changed = (j['changed'] as List).cast<Map<String, dynamic>>();
        _defaults = (j['defaults'] as Map?)?.cast<String, dynamic>() ?? {};
        _nextFormType = (j['next_form_type'] as num?)?.toInt() ?? 0;
        _companyNid = '${j['company_nid'] ?? ''}';
        _loaded = true;
        if (_previewId != null && !_filings.any((f) => f['id'] == _previewId)) _previewId = null;
        _previewVersion++;
        _runCond = [
          '${e ? 'Tax month' : 'เดือนภาษี'} ${_period(e)}',
          _formName(e),
          if (!_withCm) e ? 'Excluding CM payments' : 'ไม่รวมรายจ่าย CM',
        ].join('  |  ');
      });
    } catch (ex) {
      _showErr('$ex');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ── สร้างแบบยื่น ──
  Future<void> _create() async {
    final e = _isEnglish;
    final l = AppL10n(e);
    final d = _defaults;
    final branch = TextEditingController(text: '${d['branch_no'] ?? '000000'}');
    final dept = TextEditingController(text: '${d['dept_name'] ?? ''}');
    final sender = TextEditingController(text: '${d['sender_id'] ?? '0000'}');
    final user = TextEditingController(text: '${d['rd_user_id'] ?? ''}');
    final sur = TextEditingController(text: '0.00');
    bool s1 = d['section1'] != false, s2 = d['section2'] == true, s3 = d['section3'] == true, lto = d['lto'] == true;
    String bt = '${d['branch_type'] ?? ''}';
    int role = (d['sender_role'] as num?)?.toInt() ?? 1, flag = (d['form_flag'] as num?)?.toInt() ?? 2;
    final p3 = _pnd == 'pnd3';
    final secNames = p3
        ? [e ? 'Section 3 ter' : 'มาตรา 3 เตรส', e ? 'Section 48 bis' : 'มาตรา 48 ทวิ', e ? 'Section 50 (3)(4)(5)' : 'มาตรา 50 (3) (4) (5)']
        : [e ? 'Section 3 ter' : 'มาตรา 3 เตรส', e ? 'Section 65 quater' : 'มาตรา 65 จัตวา', e ? 'Section 69 bis' : 'มาตรา 69 ทวิ'];
    final tax = _pending.fold(0.0, (s, r) => s + arNum(r['tax_amount']));
    InputDecoration dec(String label, [String? hint]) => InputDecoration(labelText: label, hintText: hint, isDense: true, border: const OutlineInputBorder());
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text('${e ? 'Create' : 'สร้างแบบยื่น'} ${_formName(e)} - ${_kind(e, _nextFormType)}'),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                    e
                        ? '${_period(e)}: ${_pending.length} unfiled tax lines, tax ${_fmt.format(tax)}. The lines are frozen into this filing; lines posted later go into an additional filing.'
                        : '${_period(e)}: รายการที่ยังไม่ได้ยื่น ${_pending.length} รายการ ภาษี ${_fmt.format(tax)} บาท ระบบเก็บรายการ ณ วันนี้ไว้กับแบบนี้ เอกสารที่ผ่านรายการภายหลังจะเข้าแบบยื่นเพิ่มเติม',
                    style: const TextStyle(fontSize: 12.5, color: ImKit.ink2)),
                if (_companyNid.length != 13) ...[
                  const SizedBox(height: 8),
                  Text(e ? 'Company tax ID is not 13 digits - fix it in Company before sending the file.' : 'เลขประจำตัวผู้เสียภาษีของบริษัทไม่ครบ 13 หลัก - แก้ที่ข้อมูลบริษัทก่อนส่งแฟ้ม',
                      style: const TextStyle(fontSize: 12.5, color: ImKit.red)),
                ],
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(child: TextField(controller: branch, maxLength: 6, keyboardType: TextInputType.number, decoration: dec(e ? 'Payer branch no. (6 digits)' : 'สาขาผู้หักภาษี (6 หลัก)', '000000'))),
                  const SizedBox(width: 8),
                  Expanded(child: TextField(controller: dept, maxLength: 80, decoration: dec(e ? 'Department / head office' : 'ชื่อแผนก/สำนักงานใหญ่'))),
                ]),
                Row(children: [
                  Expanded(child: TextField(controller: user, maxLength: 20, decoration: dec(e ? 'RD registration / e-Filing user ID' : 'รหัสลงทะเบียน / รหัสผู้ใช้ e-Filing'))),
                  const SizedBox(width: 8),
                  SizedBox(width: 130, child: TextField(controller: sender, maxLength: 4, decoration: dec(e ? 'Sender code' : 'รหัสผู้นำส่ง', '0000'))),
                ]),
                Text(e ? 'Remit under' : 'นำส่งภาษีตาม', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                Wrap(spacing: 4, children: [
                  FilterChip(label: Text(secNames[0]), selected: s1, onSelected: (v) => set(() => s1 = v)),
                  FilterChip(label: Text(secNames[1]), selected: s2, onSelected: (v) => set(() => s2 = v)),
                  FilterChip(label: Text(secNames[2]), selected: s3, onSelected: (v) => set(() => s3 = v)),
                ]),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      value: role,
                      isExpanded: true,
                      decoration: dec(e ? 'Filing as' : 'ยื่นในฐานะ'),
                      items: [
                        DropdownMenuItem(value: 1, child: Text(e ? '1 Withholding agent' : '1 ผู้หักภาษี ณ ที่จ่าย', style: const TextStyle(fontSize: 13))),
                        DropdownMenuItem(value: 2, child: Text(e ? '2 Acting on behalf' : '2 ผู้กระทำการแทน', style: const TextStyle(fontSize: 13))),
                        DropdownMenuItem(value: 3, child: Text(e ? '3 Intermediary' : '3 ตัวกลาง', style: const TextStyle(fontSize: 13))),
                        DropdownMenuItem(value: 4, child: Text(e ? '4 Combined filing' : '4 ยื่นรวม', style: const TextStyle(fontSize: 13))),
                      ],
                      onChanged: (v) => set(() => role = v ?? 1),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      value: flag,
                      isExpanded: true,
                      decoration: dec(e ? 'Channel' : 'ช่องทางการยื่น'),
                      items: [
                        DropdownMenuItem(value: 2, child: Text(e ? 'Internet (e-Filing)' : 'ยื่นผ่านอินเทอร์เน็ต', style: const TextStyle(fontSize: 13))),
                        DropdownMenuItem(value: 1, child: Text(e ? 'File upload (media)' : 'ยื่นสื่อฝากไฟล์', style: const TextStyle(fontSize: 13))),
                      ],
                      onChanged: (v) => set(() => flag = v ?? 2),
                    ),
                  ),
                ]),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: bt,
                      isExpanded: true,
                      decoration: dec(e ? 'Branch type' : 'ประเภทสาขา'),
                      items: [
                        DropdownMenuItem(value: '', child: Text(e ? '(none)' : '(ไม่ระบุ)', style: const TextStyle(fontSize: 13))),
                        DropdownMenuItem(value: 'V', child: Text(e ? 'V - VAT branch' : 'V - สาขาภาษีมูลค่าเพิ่ม', style: const TextStyle(fontSize: 13))),
                        DropdownMenuItem(value: 'S', child: Text(e ? 'S - SBT branch' : 'S - สาขาภาษีธุรกิจเฉพาะ', style: const TextStyle(fontSize: 13))),
                      ],
                      onChanged: (v) => set(() => bt = v ?? ''),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                        controller: sur,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: dec(e ? 'Surcharge (late filing)' : 'เงินเพิ่ม (ยื่นเกินกำหนด)')),
                  ),
                ]),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  value: lto,
                  onChanged: (v) => set(() => lto = v ?? false),
                  title: Text(e ? 'Large taxpayer (LTO)' : 'ผู้ประกอบการรายใหญ่ (LTO)'),
                ),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l.cancel)),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(e ? 'Create filing' : 'สร้างแบบยื่น')),
          ],
        ),
      ),
    );
    final body = {
      'month': _month,
      'year': _year,
      'pnd_form': _pnd,
      'include_cm': _withCm,
      'branch_no': branch.text.trim(),
      'dept_name': dept.text.trim(),
      'sender_id': sender.text.trim(),
      'rd_user_id': user.text.trim(),
      'sender_role': role,
      'form_flag': flag,
      'branch_type': bt,
      'section1': s1,
      'section2': s2,
      'section3': s3,
      'lto': lto,
      'surcharge': double.tryParse(sur.text.replaceAll(',', '')) ?? 0,
    };
    for (final c in [branch, dept, sender, user, sur]) {
      c.dispose();
    }
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      final r = await http.post(Uri.parse('${AppConfig.apiAp}/ap_wht_filing'), headers: await _headers(), body: json.encode(body));
      if (r.statusCode != 200) throw Exception(_errOf(r));
      final j = json.decode(r.body);
      _showOk(e ? 'Created ${_kind(e, (j['form_type'] as num).toInt())}: ${j['line_count']} lines' : 'สร้าง${j['title']} ${j['line_count']} รายการแล้ว');
      _previewId = (j['id'] as num).toInt();
      _tab = 0;
      await _load();
    } catch (ex) {
      _showErr('$ex');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ── ส่งออกแฟ้มข้อความ ──
  Future<void> _download(Map<String, dynamic> f) async {
    final id = f['id'];
    if (!(MenuScope.of(context)?.canExport ?? true)) return;
    final e = _isEnglish;
    setState(() => _busy = true);
    try {
      final r = await http.get(Uri.parse('${AppConfig.apiAp}/ap_wht_filing/$id/file'), headers: await _headers());
      if (r.statusCode != 200) throw Exception(_errOf(r));
      final j = json.decode(r.body) as Map<String, dynamic>;
      final warns = ((j['warnings'] as List?) ?? const []).cast<Map<String, dynamic>>();
      if (warns.isNotEmpty && mounted) {
        final go = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(e ? 'Check before sending' : 'ตรวจสอบก่อนส่งแฟ้ม'),
            content: SizedBox(
              width: 520,
              child: SingleChildScrollView(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(e ? 'The RD system may reject these lines:' : 'ระบบของกรมสรรพากรอาจไม่รับรายการต่อไปนี้:', style: const TextStyle(fontSize: 13)),
                  const SizedBox(height: 6),
                  for (final w in warns) Text('- ${e ? w['en'] : w['th']}', style: const TextStyle(fontSize: 12.5, color: ImKit.amber)),
                ]),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppL10n(e).cancel)),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(e ? 'Save file anyway' : 'บันทึกแฟ้มต่อ')),
            ],
          ),
        );
        if (go != true) return;
      }
      final name = '${j['file_name']}';
      final path = await downloadFile(utf8.encode('${j['content']}'), name);
      _showOk(e ? 'Saved $name${path == null ? '' : ' ($path)'}' : 'บันทึกแฟ้ม $name แล้ว${path == null ? '' : ' ($path)'}');
      await _load();
    } catch (ex) {
      _showErr('$ex');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ── บันทึกใบเสร็จของกรมสรรพากร ──
  Future<void> _receipt(Map<String, dynamic> f) async {
    final id = f['id'];
    final e = _isEnglish;
    final l = AppL10n(e);
    final total = arNum(f['total_tax']);
    final rNo = TextEditingController(text: '${f['rd_receipt_no'] ?? ''}');
    final ref = TextEditingController(text: '${f['rd_ref_no'] ?? ''}');
    final sur = TextEditingController(text: arNum(f['surcharge']).toStringAsFixed(2));
    final pen = TextEditingController(text: arNum(f['penalty']).toStringAsFixed(2));
    final paid = TextEditingController(text: f['paid_amount'] == null ? '' : arNum(f['paid_amount']).toStringAsFixed(2));
    final note = TextEditingController(text: '${f['note'] ?? ''}');
    DateTime? rDate = parseLocalDateNullable(f['rd_receipt_date']);
    DateTime? fDate = parseLocalDateNullable(f['filed_date']);
    double n(TextEditingController c) => double.tryParse(c.text.replaceAll(',', '')) ?? 0;
    InputDecoration dec(String label) => InputDecoration(labelText: label, isDense: true, border: const OutlineInputBorder());
    Widget dateBox(StateSetter set, String label, DateTime? v, ValueChanged<DateTime> on) => InkWell(
          onTap: () async {
            final d = await showDatePicker(context: context, initialDate: v ?? DateTime.now(), firstDate: DateTime(2000), lastDate: DateTime(2100));
            if (d != null) set(() => on(d));
          },
          child: InputDecorator(decoration: dec(label).copyWith(suffixIcon: const Icon(Icons.event, size: 18)), child: Text(v == null ? '' : _dateFmt.format(v))),
        );
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
        final expect = total + n(sur) + n(pen);
        final diff = paid.text.trim().isEmpty ? 0.0 : n(paid) - expect;
        return AlertDialog(
          title: Text(e ? 'RD receipt - ${_formName(e, f['pnd_form'])} ${_kind(e, (f['form_type'] as num).toInt())}' : 'ใบเสร็จกรมสรรพากร - ${_formName(e, f['pnd_form'])} ${_kind(e, (f['form_type'] as num).toInt())}'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(e ? 'Tax per filing: ${_fmt.format(total)} (${f['line_count']} lines)' : 'ภาษีตามแบบ ${_fmt.format(total)} บาท (${f['line_count']} รายการ)',
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(child: TextField(controller: rNo, autofocus: true, maxLength: 60, onChanged: (_) => set(() {}), decoration: dec(e ? 'RD receipt no. *' : 'เลขที่ใบเสร็จรับเงิน *'))),
                  const SizedBox(width: 8),
                  Expanded(child: Padding(padding: const EdgeInsets.only(bottom: 22), child: dateBox(set, e ? 'Receipt date *' : 'วันที่ใบเสร็จ *', rDate, (d) => rDate = d))),
                ]),
                Row(children: [
                  Expanded(child: TextField(controller: ref, maxLength: 60, decoration: dec(e ? 'Filing reference no.' : 'เลขอ้างอิงการยื่นแบบ'))),
                  const SizedBox(width: 8),
                  Expanded(child: Padding(padding: const EdgeInsets.only(bottom: 22), child: dateBox(set, e ? 'Filing date' : 'วันที่ยื่นแบบ', fDate, (d) => fDate = d))),
                ]),
                Row(children: [
                  Expanded(child: TextField(controller: sur, onChanged: (_) => set(() {}), keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: dec(e ? 'Surcharge' : 'เงินเพิ่ม'))),
                  const SizedBox(width: 8),
                  Expanded(child: TextField(controller: pen, onChanged: (_) => set(() {}), keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: dec(e ? 'Penalty' : 'เบี้ยปรับ'))),
                  const SizedBox(width: 8),
                  Expanded(
                      child: TextField(
                          controller: paid,
                          onChanged: (_) => set(() {}),
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: dec(e ? 'Amount paid' : 'ยอดชำระตามใบเสร็จ').copyWith(hintText: _fmt.format(expect)))),
                ]),
                if (diff.abs() >= 0.005) ...[
                  const SizedBox(height: 6),
                  Text(
                      e
                          ? 'Paid amount differs from tax + surcharge + penalty by ${_fmt.format(diff)} - check the receipt.'
                          : 'ยอดชำระต่างจาก ภาษี + เงินเพิ่ม + เบี้ยปรับ ${_fmt.format(diff)} บาท - ตรวจสอบใบเสร็จ',
                      style: const TextStyle(fontSize: 12.5, color: ImKit.red)),
                ],
                const SizedBox(height: 10),
                TextField(controller: note, maxLines: 2, decoration: dec(e ? 'Note' : 'หมายเหตุ')),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l.cancel)),
            FilledButton(onPressed: rNo.text.trim().isEmpty || rDate == null ? null : () => Navigator.pop(ctx, true), child: Text(l.save)),
          ],
        );
      }),
    );
    final body = {
      'rd_receipt_no': rNo.text.trim(),
      'rd_receipt_date': rDate == null ? null : DateFormat('yyyy-MM-dd').format(rDate!),
      'filed_date': fDate == null ? null : DateFormat('yyyy-MM-dd').format(fDate!),
      'rd_ref_no': ref.text.trim(),
      'surcharge': n(sur),
      'penalty': n(pen),
      'paid_amount': paid.text.trim().isEmpty ? null : n(paid),
      'note': note.text.trim(),
    };
    for (final c in [rNo, ref, sur, pen, paid, note]) {
      c.dispose();
    }
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      final r = await http.post(Uri.parse('${AppConfig.apiAp}/ap_wht_filing/$id/receipt'), headers: await _headers(), body: json.encode(body));
      if (r.statusCode != 200) throw Exception(_errOf(r));
      _showOk(e ? 'RD receipt ${body['rd_receipt_no']} saved' : 'บันทึกใบเสร็จ ${body['rd_receipt_no']} แล้ว');
      await _load();
    } catch (ex) {
      _showErr('$ex');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ── ยกเลิกแบบ (ยังไม่บันทึกใบเสร็จ) ──
  Future<void> _cancel(Map<String, dynamic> f) async {
    final id = f['id'];
    final e = _isEnglish;
    final ctrl = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(e ? 'Cancel ${_kind(e, (f['form_type'] as num).toInt())}' : 'ยกเลิก${_kind(e, (f['form_type'] as num).toInt())}'),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(e ? 'Its tax lines go back to unfiled and can be included in a new filing.' : 'รายการภาษีในแบบนี้จะกลับไปเป็นรอยื่น สร้างแบบใหม่ได้',
                style: const TextStyle(fontSize: 13, color: ImKit.ink2)),
            const SizedBox(height: 10),
            TextField(controller: ctrl, autofocus: true, decoration: InputDecoration(labelText: e ? 'Reason *' : 'เหตุผล *', border: const OutlineInputBorder())),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(AppL10n(e).close)),
          FilledButton(
              style: FilledButton.styleFrom(backgroundColor: ImKit.red),
              onPressed: () => ctrl.text.trim().isEmpty ? null : Navigator.pop(ctx, ctrl.text.trim()),
              child: Text(e ? 'Cancel filing' : 'ยกเลิกแบบ')),
        ],
      ),
    );
    ctrl.dispose();
    if (reason == null || reason.isEmpty) return;
    setState(() => _busy = true);
    try {
      final r = await http.post(Uri.parse('${AppConfig.apiAp}/ap_wht_filing/$id/cancel'), headers: await _headers(), body: json.encode({'reason': reason}));
      if (r.statusCode != 200) throw Exception(_errOf(r));
      _showOk(e ? 'Filing cancelled' : 'ยกเลิกแบบแล้ว');
      await _load();
    } catch (ex) {
      _showErr('$ex');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _drop<T>(T value, List<(T, String)> items, ValueChanged<T> on) => DropdownButtonFormField<T>(
        value: value,
        isDense: true,
        isExpanded: true,
        decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 9)),
        items: [for (final x in items) DropdownMenuItem(value: x.$1, child: Text(x.$2, style: const TextStyle(fontSize: 12.5), overflow: TextOverflow.ellipsis))],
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
        ReportSeg<String>(
            options: [('pnd53', e ? 'PND 53 juristic' : 'ภ.ง.ด.53 นิติบุคคล'), ('pnd3', e ? 'PND 3 individual' : 'ภ.ง.ด.3 บุคคลธรรมดา')],
            value: _pnd,
            onChanged: (v) => setState(() => _pnd = v)),
      ]),
      ReportFilterCard(no: 2, title: e ? 'Data' : 'ข้อมูล', color: ImKit.gFin, children: [
        ReportCheck(e ? 'Include CM payments' : 'รวมรายจ่ายจากเงินสด/ธนาคาร (CM)', _withCm, (v) => setState(() => _withCm = v)),
        const SizedBox(height: 6),
        Text(
            e
                ? 'The text file follows the RD "central format" V2.0 (16/06/2025): UTF-8, pipe-delimited, for e-Filing upload or RD Prep.'
                : 'แฟ้มข้อความตาม "รูปแบบข้อมูล (Format กลาง)" V2.0 ของกรมสรรพากร (16/06/2568) UTF-8 คั่นด้วย | ใช้ยื่นผ่าน e-Filing หรือนำเข้า RD Prep',
            style: const TextStyle(fontSize: 11.5, color: ImKit.ink2)),
      ]),
    ];
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'PND 3/53 Filing & RD Receipts' : 'ยื่นแบบ ภ.ง.ด.3/53 และใบเสร็จสรรพากร'));
    return Scaffold(
      appBar: AppBar(title: const MenuTitle(), backgroundColor: ScreenTheme.of(context).bar, foregroundColor: Colors.white),
      body: ReportShell(
        title: title,
        condition: _loaded ? _runCond : '',
        generating: _busy,
        onGenerate: _load,
        filters: _filters(e),
        body: !_loaded ? const Center(child: CircularProgressIndicator()) : _result(e, menu),
      ),
    );
  }

  Widget _result(bool e, Menu? menu) {
    final canCreate = menu?.canCreate ?? true, canEdit = menu?.canEdit ?? true, canDelete = menu?.canDelete ?? true;
    final active = _filings.where((f) => f['status'] != 'Cancelled').toList();
    final filed = active.where((f) => f['status'] == 'Filed').toList();
    final pendTax = _pending.fold(0.0, (s, r) => s + arNum(r['tax_amount']));
    final actTax = active.fold(0.0, (s, f) => s + arNum(f['total_tax']));
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ReportKpiRow([
          ImKpi(e ? 'Unfiled tax lines' : 'รายการรอยื่น', '${_pending.length}', e ? 'tax ${_fmt.format(pendTax)}' : 'ภาษี ${_fmt.format(pendTax)}', warn: _pending.isNotEmpty),
          ImKpi(e ? 'Filings this month' : 'แบบที่ยื่นเดือนนี้', '${active.length}', e ? 'tax ${_fmt.format(actTax)}' : 'ภาษี ${_fmt.format(actTax)}'),
          ImKpi(e ? 'With RD receipt' : 'มีใบเสร็จสรรพากรแล้ว', '${filed.length}/${active.length}',
              filed.isEmpty ? (e ? 'none yet' : 'ยังไม่มี') : '${filed.last['rd_receipt_no']}', warn: active.length > filed.length),
          ImKpi(e ? 'Changed after filing' : 'เปลี่ยนแปลงหลังยื่น', '${_changed.length}', e ? 'check and file additional' : 'ตรวจสอบ/ยื่นเพิ่มเติม', warn: _changed.isNotEmpty),
        ]),
        if (_changed.isNotEmpty) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: ImKit.redSoft, borderRadius: BorderRadius.circular(8), border: Border.all(color: ImKit.red)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                  e
                      ? 'Filed tax lines that no longer match the documents (reversed to draft, cancelled or amount changed) - the RD data differs from the books:'
                      : 'รายการที่ยื่นแล้วแต่ไม่ตรงกับเอกสารปัจจุบัน (ถอยเป็นร่าง/ยกเลิก/แก้ยอด) - ข้อมูลที่สรรพากรไม่ตรงกับบัญชี:',
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              for (final c in _changed.take(8))
                Text(
                    '- ${c['doc_no']}  ${c['payee_name'] ?? ''}  ${_kind(e, (c['form_type'] as num).toInt())}: '
                    '${c['reason'] == 'missing' ? (e ? 'document no longer posted' : 'เอกสารไม่ได้ Posted แล้ว') : '${e ? 'tax' : 'ภาษี'} ${_fmt.format(arNum(c['tax_amount']))} -> ${_fmt.format(arNum(c['tax_now']))}'}',
                    style: const TextStyle(fontSize: 12.5)),
              if (_changed.length > 8) Text('... ${_changed.length - 8}', style: const TextStyle(fontSize: 12.5)),
            ]),
          ),
        ],
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: ReportTabs(
                labels: [
                  e ? 'Filings (${active.length})' : 'แบบที่ยื่น (${active.length})',
                  e ? 'Unfiled (${_pending.length})' : 'รายการรอยื่น (${_pending.length})',
                  e ? 'Attachment preview' : 'ใบแนบ (ตัวอย่างพิมพ์)',
                ],
                index: _tab,
                onChanged: (i) => setState(() {
                      _tab = i;
                      if (i == 2 && _previewId == null && active.isNotEmpty) _previewId = (active.last['id'] as num).toInt();
                      _previewVersion++;
                    })),
          ),
          FilledButton.icon(
            onPressed: canCreate && _pending.isNotEmpty && !_busy ? _create : null,
            icon: const Icon(Icons.post_add, size: 16),
            label: Text(e ? 'Create ${_kind(e, _nextFormType).toLowerCase()}' : 'สร้างแบบ${_kind(e, _nextFormType)}'),
          ),
        ]),
        const SizedBox(height: 10),
        Expanded(
          child: Container(
            decoration: BoxDecoration(color: Colors.white, border: Border.all(color: ImKit.line), borderRadius: BorderRadius.circular(10)),
            clipBehavior: Clip.antiAlias,
            child: switch (_tab) {
              1 => _pendingTab(e),
              2 => _previewTab(e),
              _ => _filingsTab(e, canEdit, canDelete),
            },
          ),
        ),
      ]),
    );
  }

  Widget _empty(String t) => Center(child: Padding(padding: const EdgeInsets.all(20), child: Text(t, textAlign: TextAlign.center, style: const TextStyle(color: ImKit.ink2))));

  Widget _filingsTab(bool e, bool canEdit, bool canDelete) {
    if (_filings.isEmpty) {
      return _empty(_pending.isEmpty
          ? (e ? 'No withholding tax in this month' : 'ไม่มีภาษีหัก ณ ที่จ่ายในเดือนนี้')
          : (e ? 'No filing yet - press Create to prepare the RD file' : 'ยังไม่ได้สร้างแบบยื่น - กดปุ่มสร้างแบบยื่นเพื่อเตรียมแฟ้มส่งสรรพากร'));
    }
    const hs = TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ImKit.ink2);
    const cs = TextStyle(fontSize: 12.5);
    final canExport = MenuScope.of(context)?.canExport ?? true;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        color: const Color(0xFFF6F8FA),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(children: [
          Expanded(flex: 3, child: Text(e ? 'Filing' : 'แบบที่ยื่น', style: hs)),
          SizedBox(width: 90, child: Text(e ? 'Payees / lines' : 'ราย / รายการ', textAlign: TextAlign.right, style: hs)),
          SizedBox(width: 120, child: Text(e ? 'Amount paid' : 'เงินได้', textAlign: TextAlign.right, style: hs)),
          SizedBox(width: 110, child: Text(e ? 'Tax' : 'ภาษี', textAlign: TextAlign.right, style: hs)),
          const SizedBox(width: 16),
          Expanded(flex: 4, child: Text(e ? 'RD receipt' : 'ใบเสร็จกรมสรรพากร', style: hs)),
          const SizedBox(width: 160),
        ]),
      ),
      const Divider(height: 1, color: Color(0xFFDDE3EA)),
      Expanded(
        child: ListView.separated(
          itemCount: _filings.length,
          separatorBuilder: (_, __) => const Divider(height: 1, color: Color(0xFFEEF1F4)),
          itemBuilder: (_, i) {
            final f = _filings[i];
            final st = '${f['status']}';
            final ft = (f['form_type'] as num).toInt();
            final cancelled = st == 'Cancelled';
            final rd = parseLocalDateNullable(f['rd_receipt_date']);
            final fd = parseLocalDateNullable(f['filed_date']);
            final gen = f['file_generated_at'] == null ? null : DateTime.tryParse('${f['file_generated_at']}')?.toLocal();
            final chip = switch (st) {
              'Filed' => ImKit.chip(e ? 'Filed' : 'ยื่นแล้ว', ImKit.okSoft, ImKit.ok),
              'Cancelled' => ImKit.chip(e ? 'Cancelled' : 'ยกเลิก', ImKit.redSoft, ImKit.red),
              _ => ImKit.chip(e ? 'Prepared - awaiting receipt' : 'เตรียมแล้ว - รอใบเสร็จ', ImKit.goldSoft, ImKit.amber),
            };
            return Opacity(
              opacity: cancelled ? 0.55 : 1,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: Row(children: [
                  Expanded(
                    flex: 3,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [Flexible(child: Text('${_formName(e, f['pnd_form'])} ${_kind(e, ft)}', style: cs.copyWith(fontWeight: FontWeight.w600))), const SizedBox(width: 6), chip]),
                      Text(
                          cancelled
                              ? '${e ? 'Reason' : 'เหตุผล'}: ${f['cancel_reason'] ?? ''}'
                              : '${e ? 'Branch' : 'สาขา'} ${f['branch_no']}  ·  ${gen == null ? (e ? 'file not saved yet' : 'ยังไม่ได้บันทึกแฟ้ม') : '${e ? 'file saved' : 'บันทึกแฟ้ม'} ${DateFormat('dd/MM/yyyy HH:mm').format(gen)}'}',
                          style: const TextStyle(fontSize: 11.5, color: ImKit.ink2)),
                    ]),
                  ),
                  SizedBox(width: 90, child: Text('${f['total_count']} / ${f['line_count']}', textAlign: TextAlign.right, style: cs)),
                  SizedBox(width: 120, child: Text(_fmt.format(arNum(f['total_amount'])), textAlign: TextAlign.right, style: cs)),
                  SizedBox(width: 110, child: Text(_fmt.format(arNum(f['total_tax'])), textAlign: TextAlign.right, style: cs.copyWith(fontWeight: FontWeight.w600))),
                  const SizedBox(width: 16),
                  Expanded(
                    flex: 4,
                    child: st == 'Filed'
                        ? Text(
                            '${f['rd_receipt_no']}  ${rd == null ? '' : _dateFmt.format(rd)}\n'
                            '${e ? 'paid' : 'ชำระ'} ${_fmt.format(arNum(f['paid_amount']))}'
                            '${arNum(f['surcharge']) + arNum(f['penalty']) > 0 ? (e ? ' (incl. surcharge/penalty ${_fmt.format(arNum(f['surcharge']) + arNum(f['penalty']))})' : ' (รวมเงินเพิ่ม/เบี้ยปรับ ${_fmt.format(arNum(f['surcharge']) + arNum(f['penalty']))})') : ''}'
                            '${fd == null ? '' : '  ·  ${e ? 'filed' : 'ยื่น'} ${_dateFmt.format(fd)}'}${'${f['rd_ref_no'] ?? ''}'.isEmpty ? '' : '  ·  ref ${f['rd_ref_no']}'}',
                            style: cs)
                        : Text(cancelled ? '' : (e ? '-' : '- ยังไม่บันทึก'), style: const TextStyle(fontSize: 12.5, color: ImKit.ink2)),
                  ),
                  SizedBox(
                    width: 160,
                    child: cancelled
                        ? const SizedBox()
                        : Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                            IconButton(
                                tooltip: e ? 'Save RD text file' : 'บันทึกแฟ้มส่งสรรพากร (.txt)',
                                icon: const Icon(Icons.file_download_outlined, size: 18),
                                onPressed: canExport && !_busy ? () => _download(f) : null),
                            IconButton(
                                tooltip: e ? 'Attachment preview / print' : 'ดู/พิมพ์ใบแนบ',
                                icon: const Icon(Icons.print_outlined, size: 18),
                                onPressed: () => setState(() {
                                      _previewId = (f['id'] as num).toInt();
                                      _tab = 2;
                                      _previewVersion++;
                                    })),
                            IconButton(
                                tooltip: st == 'Filed' ? (e ? 'Edit RD receipt' : 'แก้ไขใบเสร็จ') : (e ? 'Record RD receipt' : 'บันทึกใบเสร็จกรมสรรพากร'),
                                icon: Icon(Icons.receipt_long_outlined, size: 18, color: st == 'Filed' ? ImKit.ok : null),
                                onPressed: canEdit && !_busy ? () => _receipt(f) : null),
                            if (st != 'Filed')
                              IconButton(
                                  tooltip: e ? 'Cancel filing' : 'ยกเลิกแบบ',
                                  icon: const Icon(Icons.block, size: 17, color: ImKit.red),
                                  onPressed: canDelete && !_busy ? () => _cancel(f) : null),
                          ]),
                  ),
                ]),
              ),
            );
          },
        ),
      ),
    ]);
  }

  Widget _pendingTab(bool e) {
    if (_pending.isEmpty) return _empty(e ? 'Every tax line of this month has been filed' : 'รายการภาษีของเดือนนี้ยื่นครบแล้ว');
    const hs = TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ImKit.ink2);
    const cs = TextStyle(fontSize: 12.5);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        color: const Color(0xFFF6F8FA),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(children: [
          Expanded(flex: 3, child: Text(e ? 'Date / document' : 'วันที่ / เลขที่เอกสาร', style: hs)),
          Expanded(flex: 5, child: Text(e ? 'Payee' : 'ผู้มีเงินได้', style: hs)),
          Expanded(flex: 2, child: Text(e ? 'Income type' : 'ประเภทเงินได้', style: hs)),
          SizedBox(width: 60, child: Text(e ? 'Rate' : 'อัตรา', textAlign: TextAlign.right, style: hs)),
          SizedBox(width: 120, child: Text(e ? 'Amount paid' : 'เงินที่จ่าย', textAlign: TextAlign.right, style: hs)),
          SizedBox(width: 110, child: Text(e ? 'Tax' : 'ภาษี', textAlign: TextAlign.right, style: hs)),
        ]),
      ),
      const Divider(height: 1, color: Color(0xFFDDE3EA)),
      Expanded(
        child: ListView.separated(
          itemCount: _pending.length,
          separatorBuilder: (_, __) => const Divider(height: 1, color: Color(0xFFEEF1F4)),
          itemBuilder: (_, i) {
            final r = _pending[i];
            final d = parseLocalDateNullable(r['paid_date']);
            final tid = '${r['tax_id'] ?? ''}'.replaceAll(RegExp(r'\D'), '');
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(children: [
                Expanded(flex: 3, child: Text('${d == null ? '' : _dateFmt.format(d)}  ${r['doc_no'] ?? ''}${r['source'] == 'CM' ? '  (CM)' : ''}', style: cs)),
                Expanded(
                  flex: 5,
                  child: Text.rich(TextSpan(children: [
                    TextSpan(text: '${r['payee_code'] ?? ''}  ${r['payee_name'] ?? ''}\n'),
                    TextSpan(
                        text: tid.length == 13 ? _taxId(tid) : (e ? 'tax ID missing / not 13 digits' : 'ไม่มีเลขผู้เสียภาษี / ไม่ครบ 13 หลัก'),
                        style: TextStyle(color: tid.length == 13 ? ImKit.ink2 : ImKit.red, fontSize: 11.5)),
                  ]), style: cs, maxLines: 2, overflow: TextOverflow.ellipsis),
                ),
                Expanded(flex: 2, child: Text('${r['income_type'] ?? ''}', style: cs, overflow: TextOverflow.ellipsis)),
                SizedBox(width: 60, child: Text('${arNum(r['wht_rate']).toStringAsFixed(2)}%', textAlign: TextAlign.right, style: cs)),
                SizedBox(width: 120, child: Text(_fmt.format(arNum(r['base_amount'])), textAlign: TextAlign.right, style: cs)),
                SizedBox(width: 110, child: Text(_fmt.format(arNum(r['tax_amount'])), textAlign: TextAlign.right, style: cs)),
              ]),
            );
          },
        ),
      ),
    ]);
  }

  Widget _previewTab(bool e) {
    final active = _filings.where((f) => f['status'] != 'Cancelled').toList();
    if (active.isEmpty) return _empty(e ? 'Create a filing first' : 'สร้างแบบยื่นก่อน');
    final id = _previewId ?? (active.last['id'] as num).toInt();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        child: Row(children: [
          Text(e ? 'Filing: ' : 'แบบ: ', style: const TextStyle(fontSize: 12.5)),
          SizedBox(
            width: 320,
            child: _drop<int>(id, [for (final f in active) ((f['id'] as num).toInt(), '${_formName(e, f['pnd_form'])} ${_kind(e, (f['form_type'] as num).toInt())}')],
                (v) => setState(() {
                      _previewId = v;
                      _previewVersion++;
                    })),
          ),
        ]),
      ),
      Expanded(
        child: ZoomablePdfPreview(
          documentVersion: _previewVersion,
          build: (_) => _attachmentPdf(id),
          initialPageFormat: PdfPageFormat.a4.landscape,
          canChangeOrientation: false,
          canDebug: false,
          allowPrinting: MenuScope.of(context)?.canPrint ?? true,
          allowSharing: MenuScope.of(context)?.canExport ?? true,
          pdfFileName: '${_pnd == 'pnd3' ? 'PND3' : 'PND53'}_${_year + 543}_${_month.toString().padLeft(2, '0')}.pdf',
        ),
      ),
    ]);
  }

  // ── PDF: สรุปแบบ + ใบแนบ ภ.ง.ด. (6 รายต่อแผ่น รายละ 3 ประเภทเงินได้ ตามแบบของกรมสรรพากร) ──
  Future<Uint8List> _attachmentPdf(int id) async {
    final e = _isEnglish;
    final r = await http.get(Uri.parse('${AppConfig.apiAp}/ap_wht_filing/$id'), headers: await _headers());
    if (r.statusCode != 200) throw Exception(_errOf(r));
    final j = json.decode(r.body) as Map<String, dynamic>;
    final f = (j['filing'] as Map).cast<String, dynamic>();
    final recs = (j['records'] as List).cast<Map<String, dynamic>>();
    return whtFilingAttachmentPdf(f, recs, isEnglish: e, company: _company?.displayName(e) ?? '', userName: _userName);
  }
}


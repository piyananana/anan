// lib/cm/screens/cm_bank_file_export_screen.dart — สร้างไฟล์โอนจ่าย บนชุดรายงานกลาง (user 2026-12-02, project_cm_redesign_parts ส่วนที่ 2)
//   ซ้าย: บัญชีที่จ่ายออก + รูปแบบไฟล์ (เลือกรูปแบบของธนาคารเดียวกันให้อัตโนมัติ) / ช่วงวันที่จ่าย / วิธีจ่าย + การส่งออก / เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป + แท็บ รายการจ่าย (ติ๊กเลือก) / เนื้อไฟล์ / ประวัติไฟล์ (ดาวน์โหลดไฟล์เดิมซ้ำได้)
//   รายการที่ไม่มีเลขบัญชีผู้รับเลือกไม่ได้ (user 2026-12-02) — backend ปฏิเสธด้วย; รายการที่ยกเลิกไม่แสดง (แก้ 2026-12-02)
//   backend: GET /cm_bank_file_export/payments, POST /generate (บันทึก cm_bank_file_export_log/_line), GET /logs, /logs/:id
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:anan/config/api_http.dart' as http;
import 'package:provider/provider.dart';
import '../../cd/services/cd_currency_service.dart';
import '../../config/app_config.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../../utils/file_download.dart';
import '../models/cm_bank_account.dart';
import '../models/cm_bank_file_format.dart';
import '../services/cm_bank_account_service.dart';
import '../services/cm_bank_file_format_service.dart';
import '../widgets/cm_report_kit.dart';

class CmBankFileExportScreen extends StatefulWidget {
  const CmBankFileExportScreen({super.key});
  @override
  State<CmBankFileExportScreen> createState() => _State();
}

class _State extends State<CmBankFileExportScreen> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  bool _isEnglish = false;
  bool _loading = true, _generating = false, _loaded = false;

  List<CmBankAccount> _accounts = [];
  List<CmBankFileFormat> _formats = [];
  int? _accId;
  int? _fmtId;
  DateTime _from = DateTime.now();
  DateTime _to = DateTime.now().add(const Duration(days: 7));
  final Set<String> _methods = {'TRANSFER'};
  String _exported = 'no'; // no / yes / ''

  List<Map<String, dynamic>> _rows = [];
  List<Map<String, dynamic>> _logs = [];
  final Set<int> _selected = {};
  int _tab = 0;
  String _content = '';
  String _contentTitle = '';
  String _runCond = '';

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<Map<String, String>> _h() async => {...await AuthService().getAuthHeader(), 'Content-Type': 'application/json'};

  Future<dynamic> _call(String method, String path, {Map<String, String>? q, Map<String, dynamic>? body}) async {
    final uri = Uri.parse('${AppConfig.apiCm}/$path').replace(queryParameters: q);
    final r = method == 'POST'
        ? await http.post(uri, headers: await _h(), body: json.encode(body))
        : method == 'PUT'
            ? await http.put(uri, headers: await _h(), body: json.encode(body))
            : await http.get(uri, headers: await _h());
    final d = r.body.isEmpty ? null : json.decode(r.body);
    if (r.statusCode != 200) throw (d is Map ? d['error']?.toString() : null) ?? r.body;
    return d;
  }

  Future<void> _init() async {
    try {
      final a = await CmBankAccountService().fetchRows();
      final f = await CmBankFileFormatService().fetchRows();
      _accounts = a.where((x) => x.cmType == 'BANK' && x.isActive).toList()..sort((x, y) => x.accountCode.compareTo(y.accountCode));
      _formats = f.where((x) => x.isActive).toList();
      if (_accounts.isNotEmpty) _pickAccount(_accounts.first.id);
    } catch (ex) {
      _err('$ex');
    }
    if (mounted) setState(() => _loading = false);
  }

  CmBankAccount? get _acc => _accounts.where((a) => a.id == _accId).firstOrNull;
  CmBankFileFormat? get _fmt => _formats.where((f) => f.id == _fmtId).firstOrNull;

  // รูปแบบไฟล์ของธนาคารเดียวกับบัญชีที่จ่าย (ไม่มี = คงที่เลือกไว้)
  void _pickAccount(int? id) {
    _accId = id;
    final code = (_acc?.bankCode ?? '').toUpperCase();
    final same = _formats.where((f) => (f.bankCode ?? '').toUpperCase() == code && code.isNotEmpty).firstOrNull;
    if (same != null) {
      _fmtId = same.id;
    } else {
      _fmtId ??= _formats.firstOrNull?.id;
    }
  }

  void _err(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m.replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
  }

  bool _hasAcct(Map<String, dynamic> r) => '${r['payee_account_number'] ?? ''}'.trim().isNotEmpty;

  String _methodName(String m, bool e) => switch (m) {
        'TRANSFER' => e ? 'Transfer' : 'โอน',
        'CHECK' => e ? 'Cheque' : 'เช็ค',
        'OTHER' => e ? 'Other' : 'อื่น ๆ',
        'CASH' => e ? 'Cash' : 'เงินสด',
        _ => m,
      };

  Future<void> _generate() async {
    final e = _isEnglish;
    if (_accId == null) return _err(e ? 'Please select a bank account' : 'กรุณาเลือกบัญชีธนาคาร');
    setState(() => _generating = true);
    try {
      final rows = await _call('GET', 'cm_bank_file_export/payments', q: {
        'bank_account_id': '$_accId',
        'date_from': arYmd.format(_from),
        'date_to': arYmd.format(_to),
        if (_methods.isNotEmpty) 'methods': _methods.join(','),
        if (_exported.isNotEmpty) 'exported': _exported,
      });
      final logs = await _call('GET', 'cm_bank_file_export/logs', q: {'bank_account_id': '$_accId'});
      if (!mounted) return;
      setState(() {
        _rows = [for (final x in (rows as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        _logs = [for (final x in (logs as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        _selected
          ..clear()
          ..addAll(_rows.where((r) => _hasAcct(r) && r['export_count'] == 0).map((r) => r['id'] as int));
        _loaded = true;
        _runCond = [
          _acc?.accountCode ?? '',
          _fmt?.formatName ?? '',
          '${arDmy.format(_from)} - ${arDmy.format(_to)}',
          [
            if (_methods.isNotEmpty) _methods.map((m) => _methodName(m, e)).join('/'),
            _exported == 'no' ? (e ? 'not exported' : 'ยังไม่ส่งออก') : (_exported == 'yes' ? (e ? 'exported' : 'ส่งออกแล้ว') : (e ? 'all' : 'ทั้งหมด')),
          ].join(' · '),
        ].join('  |  ');
      });
    } catch (ex) {
      _err('$ex');
    }
    if (mounted) setState(() => _generating = false);
  }

  Future<void> _create() async {
    final e = _isEnglish;
    final sel = _rows.where((r) => _selected.contains(r['id'])).toList();
    if (_fmtId == null) return _err(e ? 'Please select a file format' : 'กรุณาเลือกรูปแบบไฟล์');
    if (sel.isEmpty) return _err(e ? 'Please tick payments first' : 'กรุณาติ๊กเลือกรายการจ่ายก่อน');
    // ไฟล์โอนถูกล็อก (เฟส 3 การจ่ายชำระใหม่): รายการที่อยู่ในไฟล์ที่ยังใช้งาน ส่งออกซ้ำไม่ได้ — ยกเลิกไฟล์เดิมที่แท็บประวัติก่อน
    final again = sel.where((r) => (r['export_count'] as int? ?? 0) > 0).toList();
    if (again.isNotEmpty) {
      return _err(e
          ? '${again.length} payment(s) are already in a bank file. Cancel that file in the History tab first if it must be recreated.'
          : 'มี ${again.length} รายการอยู่ในไฟล์โอนที่สร้างแล้ว ถ้าต้องสร้างใหม่ ให้ยกเลิกไฟล์เดิมที่แท็บประวัติก่อน');
    }
    setState(() => _generating = true);
    try {
      final d = await _call('POST', 'cm_bank_file_export/generate',
          body: {'format_id': _fmtId, 'payment_ids': [for (final r in sel) r['id']], 'bank_account_id': _accId}) as Map;
      await downloadFile(utf8.encode('${d['content'] ?? ''}'), '${d['filename']}');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(e ? 'Created ${d['filename']} (${d['row_count']} items)' : 'สร้างไฟล์ ${d['filename']} แล้ว (${d['row_count']} รายการ)'),
            backgroundColor: Colors.green.shade700));
      }
      _content = '${d['content'] ?? ''}';
      _contentTitle = '${d['filename']}';
      await _generate();
      if (mounted) setState(() => _tab = 1);
    } catch (ex) {
      _err('$ex');
    }
    if (mounted) setState(() => _generating = false);
  }

  // ยกเลิกไฟล์ (ปลดล็อก) — ใช้เมื่อธนาคารยังไม่ได้ดำเนินการ
  Future<void> _cancelLog(Map<String, dynamic> l) async {
    final e = _isEnglish;
    final ctrl = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(e ? 'Cancel bank file' : 'ยกเลิกไฟล์โอน'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(e
              ? 'Cancel ${l['file_name']} only when the bank has not processed it. Its payments can then be exported again.'
              : 'ยกเลิก ${l['file_name']} เฉพาะเมื่อธนาคารยังไม่ได้ดำเนินการ รายการในไฟล์จะส่งออกใหม่ได้'),
          const SizedBox(height: 8),
          TextField(controller: ctrl, autofocus: true, decoration: InputDecoration(labelText: e ? 'Reason' : 'เหตุผล', border: const OutlineInputBorder())),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(e ? 'Back' : 'กลับ')),
          FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              onPressed: () => ctrl.text.trim().isEmpty ? null : Navigator.pop(ctx, ctrl.text.trim()),
              child: Text(e ? 'Cancel file' : 'ยกเลิกไฟล์')),
        ],
      ),
    );
    ctrl.dispose();
    if (reason == null) return;
    try {
      await _call('PUT', 'cm_bank_file_export/logs/${l['id']}/cancel', body: {'reason': reason});
      await _generate();
    } catch (ex) {
      _err('$ex');
    }
  }

  Future<void> _openLog(Map<String, dynamic> l, {bool download = false}) async {
    try {
      final d = await _call('GET', 'cm_bank_file_export/logs/${l['id']}') as Map;
      if (download) await downloadFile(utf8.encode('${d['content'] ?? ''}'), '${d['file_name']}');
      if (!mounted) return;
      setState(() {
        _content = '${d['content'] ?? ''}';
        _contentTitle = '${d['file_name']}';
        if (!download) _tab = 1;
      });
    } catch (ex) {
      _err('$ex');
    }
  }

  Map<String, dynamic> _presetNow() => {'acc': _accId, 'fmt': _fmtId, 'm': _methods.toList(), 'ex': _exported};
  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      if (_accounts.any((a) => a.id == p['acc'])) _pickAccount(p['acc'] as int?);
      if (_formats.any((f) => f.id == p['fmt'])) _fmtId = p['fmt'] as int?;
      _methods
        ..clear()
        ..addAll(((p['m'] as List?) ?? const ['TRANSFER']).map((x) => '$x'));
      _exported = '${p['ex'] ?? 'no'}';
    });
    _generate();
  }

  List<Widget> _filters(bool e) => [
        ReportFilterCard(no: 1, title: e ? 'Account and file format' : 'บัญชีและรูปแบบไฟล์', color: ImKit.gDoc, children: [
          ReportLabel(e ? 'Paid from' : 'บัญชีที่จ่ายออก'),
          DropdownButtonFormField<int>(
            value: _accId,
            isExpanded: true,
            isDense: true,
            decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true, filled: true, fillColor: Colors.white),
            items: [for (final a in _accounts) DropdownMenuItem(value: a.id, child: Text('${a.accountCode} ${a.name(e)}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)))],
            onChanged: (v) => setState(() => _pickAccount(v)),
          ),
          ReportLabel(e ? 'File format' : 'รูปแบบไฟล์'),
          DropdownButtonFormField<int>(
            value: _fmtId,
            isExpanded: true,
            isDense: true,
            decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true, filled: true, fillColor: Colors.white),
            items: [
              for (final f in _formats)
                DropdownMenuItem(value: f.id, child: Text('${f.formatName} (${f.fileExtension.toUpperCase()})', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))),
            ],
            onChanged: (v) => setState(() => _fmtId = v),
          ),
          Text(e ? 'The format of the same bank is picked automatically' : 'เลือกรูปแบบของธนาคารเดียวกันให้อัตโนมัติ', style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
        ]),
        ArDateRangeCard(no: 2, isEnglish: e, label: e ? 'Payment date' : 'ช่วงวันที่จ่าย', from: _from, to: _to, onChanged: (a, b) => setState(() {
              _from = a;
              _to = b;
            })),
        ReportFilterCard(no: 3, title: e ? 'Payments' : 'รายการจ่าย', color: ImKit.gFin, children: [
          ReportLabel(e ? 'Payment method' : 'วิธีจ่าย'),
          Wrap(spacing: 4, runSpacing: 4, children: [
            for (final m in const ['TRANSFER', 'CHECK', 'OTHER'])
              ReportChip(_methodName(m, e), _methods.contains(m), () => setState(() => _methods.contains(m) ? _methods.remove(m) : _methods.add(m))),
          ]),
          ReportLabel(e ? 'Export' : 'การส่งออก'),
          ReportSeg<String>(
              options: [('no', e ? 'Not exported' : 'ยังไม่ส่งออก'), ('yes', e ? 'Exported' : 'ส่งออกแล้ว'), ('', e ? 'All' : 'ทั้งหมด')],
              value: _exported,
              onChanged: (v) => setState(() => _exported = v)),
          Text(e ? 'Voided payments are never listed' : 'รายการที่ยกเลิกแล้วไม่แสดง', style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
        ]),
        ReportFilterCard(no: 4, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'cm_bank_file', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Bank File Export' : 'สร้างไฟล์โอนจ่าย'));
    return Scaffold(
      appBar: AppBar(title: const MenuTitle(), backgroundColor: ScreenTheme.of(context).bar, foregroundColor: Colors.white),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ReportShell(
              title: title,
              condition: _loaded ? _runCond : '',
              generating: _generating,
              onGenerate: _generate,
              filters: _filters(e),
              body: !_loaded
                  ? Center(child: Text(e ? 'Choose conditions and press Generate' : 'เลือกเงื่อนไขแล้วกด "ประมวลผล"', style: const TextStyle(color: ImKit.ink2)))
                  : _result(e, menu?.canExport ?? true),
            ),
    );
  }

  Widget _head(List<(String, int)> cols, {Widget? lead}) => Container(
        color: const Color(0xFFF6F8FA),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(children: [
          if (lead != null) lead,
          for (final (t, f) in cols) Expanded(flex: f, child: Text(t, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ImKit.ink2))),
        ]),
      );

  Widget _result(bool e, bool canExport) {
    final th = ScreenTheme.of(context);
    const ts = TextStyle(fontSize: 12.5);
    final sel = _rows.where((r) => _selected.contains(r['id'])).toList();
    final selectable = _rows.where(_hasAcct).toList();
    double sum(Iterable<Map<String, dynamic>> x) => x.fold(0.0, (s, r) => s + arNum(r['amount_lc']));
    final waiting = _rows.where((r) => r['export_count'] == 0);
    final missing = _rows.where((r) => !_hasAcct(r)).toList();
    final last = _logs.firstOrNull;
    final lastAt = DateTime.tryParse('${last?['created_at'] ?? ''}')?.toLocal();
    String hm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    final allOn = selectable.isNotEmpty && sel.length == selectable.length;
    Widget body;
    if (_tab == 1) {
      body = _content.isEmpty
          ? Center(child: Text(e ? 'Create a file, or open one from the file history' : 'สร้างไฟล์ หรือเปิดไฟล์จากแท็บประวัติไฟล์', style: const TextStyle(color: ImKit.ink2)))
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Container(
                  color: const Color(0xFFF6F8FA),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  child: Text('$_contentTitle · ${const LineSplitter().convert(_content).length} ${e ? 'lines' : 'บรรทัด'}', style: const TextStyle(fontWeight: FontWeight.w600))),
              Expanded(
                child: Container(
                  color: const Color(0xFF1F2933),
                  padding: const EdgeInsets.all(12),
                  child: SingleChildScrollView(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SelectableText(_content, style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5, color: Color(0xFFE6EDF3), height: 1.5)),
                    ),
                  ),
                ),
              ),
            ]);
    } else if (_tab == 2) {
      body = _logs.isEmpty
          ? Center(child: Text(e ? 'No files created for this account yet' : 'ยังไม่เคยสร้างไฟล์ของบัญชีนี้', style: const TextStyle(color: ImKit.ink2)))
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _head([(e ? 'Created at' : 'วันเวลา', 3), (e ? 'Format' : 'รูปแบบ', 3), (e ? 'File' : 'ไฟล์', 4), (e ? 'Items' : 'รายการ', 1), (e ? 'Total' : 'ยอด', 2), (e ? 'By' : 'โดย', 2), (e ? 'Status' : 'สถานะ', 2), ('', 4)]),
              const Divider(height: 1),
              Expanded(
                child: ListView.separated(
                  itemCount: _logs.length,
                  separatorBuilder: (_, __) => const Divider(height: 1, color: Color(0xFFEEF1F4)),
                  itemBuilder: (_, i) {
                    final l = _logs[i];
                    final at = DateTime.tryParse('${l['created_at'] ?? ''}')?.toLocal();
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      child: Row(children: [
                        Expanded(flex: 3, child: Text(at == null ? '' : '${arDmy.format(at)} ${hm(at)}', style: ts)),
                        Expanded(flex: 3, child: Text('${l['format_name'] ?? ''}', overflow: TextOverflow.ellipsis, style: ts)),
                        Expanded(flex: 4, child: Text('${l['file_name'] ?? ''}', overflow: TextOverflow.ellipsis, style: ts)),
                        Expanded(flex: 1, child: Text('${l['row_count'] ?? 0}', style: ts)),
                        Expanded(flex: 2, child: Text(arMoney.format(arNum(l['total_amount'])), style: ts)),
                        Expanded(flex: 2, child: Text('${l['created_by'] ?? ''}', style: ts)),
                        Expanded(
                          flex: 2,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: l['status'] == 'Cancelled'
                                ? Tooltip(
                                    message: '${l['cancel_reason'] ?? ''} (${l['cancelled_by'] ?? ''})',
                                    child: ImKit.chip(e ? 'Cancelled' : 'ยกเลิกแล้ว', ImKit.redSoft, ImKit.red))
                                : ImKit.chip(e ? 'Locked' : 'ล็อก', ImKit.blueSoft, ImKit.blue),
                          ),
                        ),
                        Expanded(
                          flex: 4,
                          child: Wrap(children: [
                            TextButton(onPressed: () => _openLog(l), child: Text(e ? 'View' : 'ดู', style: const TextStyle(fontSize: 12))),
                            TextButton(
                                onPressed: canExport && l['status'] != 'Cancelled' ? () => _openLog(l, download: true) : null,
                                child: Text(e ? 'Download' : 'ดาวน์โหลด', style: const TextStyle(fontSize: 12))),
                            if (l['status'] != 'Cancelled')
                              TextButton(
                                  onPressed: canExport ? () => _cancelLog(l) : null,
                                  child: Text(e ? 'Cancel file' : 'ยกเลิกไฟล์', style: const TextStyle(fontSize: 12, color: Colors.red))),
                          ]),
                        ),
                      ]),
                    );
                  },
                ),
              ),
            ]);
    } else {
      body = _rows.isEmpty
          ? Center(child: Text(e ? 'No payments match the conditions' : 'ไม่พบรายการจ่ายตามเงื่อนไข', style: const TextStyle(color: ImKit.ink2)))
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _head(
                [(e ? 'Document' : 'เลขที่เอกสาร', 3), (e ? 'Date' : 'วันที่', 2), (e ? 'Payee' : 'ผู้รับเงิน', 5), (e ? 'Payee bank / account' : 'ธนาคาร / เลขบัญชีผู้รับ', 4), (e ? 'Amount' : 'จำนวนเงิน', 2), (e ? 'Exported' : 'ส่งออก', 2)],
                lead: Checkbox(value: allOn, onChanged: (v) => setState(() => v == true ? _selected.addAll(selectable.map((r) => r['id'] as int)) : _selected.clear())),
              ),
              const Divider(height: 1, color: Color(0xFFDDE3EA)),
              Expanded(
                child: ListView.separated(
                  itemCount: _rows.length,
                  separatorBuilder: (_, __) => const Divider(height: 1, color: Color(0xFFEEF1F4)),
                  itemBuilder: (_, i) {
                    final r = _rows[i];
                    final id = r['id'] as int;
                    final ok = _hasAcct(r);
                    final on = _selected.contains(id);
                    final cnt = r['export_count'] as int? ?? 0;
                    final at = DateTime.tryParse('${r['last_exported_at'] ?? ''}')?.toLocal();
                    void toggle() => setState(() => on ? _selected.remove(id) : _selected.add(id));
                    final fc = '${r['currency_code'] ?? ''}'.isNotEmpty && r['currency_code'] != CurrencyService.baseCode;
                    return InkWell(
                      onTap: ok ? toggle : null,
                      child: Container(
                        color: on ? th.soft : null,
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        child: Row(children: [
                          Tooltip(
                            message: ok ? '' : (e ? 'No payee bank account — set it on the vendor' : 'ไม่มีเลขบัญชีผู้รับ — แก้ที่ข้อมูลผู้ขาย'),
                            child: Checkbox(value: on, onChanged: ok ? (_) => toggle() : null),
                          ),
                          Expanded(flex: 3, child: Text('${r['ap_doc_no'] ?? ''}', style: ts.copyWith(fontWeight: FontWeight.w600, color: ok ? null : ImKit.ink3))),
                          Expanded(flex: 2, child: Text(arDate(r['payment_date']), style: ts)),
                          Expanded(flex: 5, child: Text('${r['payee_code'] ?? ''}  ${r['payee_name_th'] ?? ''}', overflow: TextOverflow.ellipsis, style: ts)),
                          Expanded(
                              flex: 4,
                              child: ok
                                  ? Text('${r['payee_bank_code'] != '' ? r['payee_bank_code'] : r['payee_bank_name'] ?? ''} ${r['payee_account_number']}', overflow: TextOverflow.ellipsis, style: ts)
                                  : Align(alignment: Alignment.centerLeft, child: ImKit.chip(e ? 'No account number' : 'ไม่มีเลขบัญชี', ImKit.redSoft, ImKit.red))),
                          Expanded(
                              flex: 2,
                              child: Text('${arMoney.format(arNum(r['amount_lc']))}${fc ? '\n${r['currency_code']} ${arMoney.format(arNum(r['amount_fc']))}' : ''}',
                                  style: ts.copyWith(fontFeatures: const [FontFeature.tabularFigures()]))),
                          Expanded(
                              flex: 2,
                              child: cnt > 0
                                  ? Align(alignment: Alignment.centerLeft, child: ImKit.chip('${e ? 'Exported' : 'ส่งออกแล้ว'}${at == null ? '' : ' ${arDmy.format(at)}'}', ImKit.okSoft, ImKit.ok))
                                  : Text('-', style: ts.copyWith(color: ImKit.ink3))),
                        ]),
                      ),
                    );
                  },
                ),
              ),
              Container(
                color: const Color(0xFFF6F8FA),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: Text(e ? 'Selected ${sel.length} of ${_rows.length} · ${arMoney.format(sum(sel))}' : 'เลือก ${sel.length} จาก ${_rows.length} รายการ · ${arMoney.format(sum(sel))}',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
            ]);
    }
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ReportKpiRow([
          ImKpi(e ? 'Waiting to export' : 'รอส่งออก', '${waiting.length}', arMoney.format(sum(waiting))),
          ImKpi(e ? 'Selected' : 'เลือกแล้ว', '${sel.length}', arMoney.format(sum(sel))),
          ImKpi(e ? 'No payee account number' : 'ไม่มีเลขบัญชีผู้รับ', '${missing.length}', e ? 'cannot be selected · fix on the vendor' : 'เลือกไม่ได้ · แก้ที่ผู้ขาย', warn: missing.isNotEmpty),
          ImKpi(e ? 'Last file' : 'ไฟล์ล่าสุด', lastAt == null ? '-' : '${arDmy.format(lastAt)} ${hm(lastAt)}',
              last == null ? '' : (e ? '${last['row_count']} items · by ${last['created_by'] ?? ''}' : '${last['row_count']} รายการ · โดย ${last['created_by'] ?? ''}'),
              onTap: () => setState(() => _tab = 2)),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: ReportTabs(
                labels: [e ? 'Payments' : 'รายการจ่าย', e ? 'File content' : 'เนื้อไฟล์', e ? 'File history' : 'ประวัติไฟล์'], index: _tab, onChanged: (i) => setState(() => _tab = i)),
          ),
          FilledButton.icon(
            onPressed: canExport && sel.isNotEmpty && !_generating ? _create : null,
            icon: const Icon(Icons.file_download_outlined, size: 16),
            label: Text(e ? 'Create file (${sel.length})' : 'สร้างไฟล์ (${sel.length})'),
          ),
        ]),
        const SizedBox(height: 10),
        Expanded(
          child: Container(
            decoration: BoxDecoration(color: Colors.white, border: Border.all(color: ImKit.line), borderRadius: BorderRadius.circular(10)),
            clipBehavior: Clip.antiAlias,
            child: body,
          ),
        ),
      ]),
    );
  }
}

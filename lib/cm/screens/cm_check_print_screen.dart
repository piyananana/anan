// lib/cm/screens/cm_check_print_screen.dart — พิมพ์เช็คจ่าย บนชุดรายงานกลาง (user 2026-12-02, project_cm_redesign_parts ส่วนที่ 2)
//   ซ้าย: บัญชี (เฉพาะที่มีแบบพิมพ์เช็ค) + แบบพิมพ์ / ช่วงวันที่จ่าย / ยังไม่พิมพ์-พิมพ์แล้ว + สถานะเอกสาร / เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป + แท็บ รายการเช็ค (ติ๊กเลือก) / ตัวอย่างพิมพ์ / ประวัติการพิมพ์
//   backend: GET /cm_check_print/checks (ไม่รวมเช็คที่ยกเลิกเสมอ — แก้ 2026-12-02), POST /cm_check_print/log (พิมพ์ซ้ำต้องมีเหตุผล),
//            GET /cm_check_print/log; in_checkbook = เลขเช็คอยู่ในช่วงสมุดเช็คของบัญชี
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:anan/config/api_http.dart' as http;
import 'package:pdf/pdf.dart';
import 'package:provider/provider.dart';
import '../../config/app_config.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_document_reverse_widgets.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../../utils/dot_matrix_pdf.dart';
import '../../widgets/zoomable_pdf_preview.dart';
import '../models/cm_bank_account.dart';
import '../services/cm_bank_account_service.dart';
import '../utils/cm_check_pdf.dart';
import '../widgets/cm_report_kit.dart';

class CmCheckPrintScreen extends StatefulWidget {
  const CmCheckPrintScreen({super.key});
  @override
  State<CmCheckPrintScreen> createState() => _State();
}

class _State extends State<CmCheckPrintScreen> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  bool _isEnglish = false;
  bool _loading = true, _generating = false, _loaded = false;

  List<CmBankAccount> _accounts = [];
  List<Map<String, dynamic>> _allConfigs = [];
  int? _accId;
  int? _cfgId;
  DateTime _from = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _to = DateTime(DateTime.now().year, DateTime.now().month + 1, 0);
  String _printed = 'no'; // no / yes / ''
  final Set<String> _status = {'Pending'};

  List<Map<String, dynamic>> _rows = [];
  List<Map<String, dynamic>> _log = [];
  final Set<int> _selected = {};
  int _tab = 0;
  int _previewVersion = 0;
  String _runCond = '';

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<Map<String, String>> _h() async => {...await AuthService().getAuthHeader(), 'Content-Type': 'application/json'};

  Future<dynamic> _get(String path, [Map<String, String>? q]) async {
    final r = await http.get(Uri.parse('${AppConfig.apiCm}/$path').replace(queryParameters: q), headers: await _h());
    final d = r.body.isEmpty ? null : json.decode(r.body);
    if (r.statusCode != 200) throw (d is Map ? d['error']?.toString() : null) ?? r.body;
    return d;
  }

  Future<void> _init() async {
    try {
      final acc = await CmBankAccountService().fetchRows();
      final cfg = await _get('cm_check_print_config');
      _allConfigs = [for (final x in (cfg as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
      final withCfg = {for (final c in _allConfigs) c['bank_account_id']};
      _accounts = acc.where((a) => a.cmType == 'BANK' && a.isActive && withCfg.contains(a.id)).toList()..sort((a, b) => a.accountCode.compareTo(b.accountCode));
      if (_accounts.isNotEmpty) _pickAccount(_accounts.first.id);
    } catch (ex) {
      _err('$ex');
    }
    if (mounted) setState(() => _loading = false);
  }

  List<Map<String, dynamic>> get _configs => _allConfigs.where((c) => c['bank_account_id'] == _accId).toList()
    ..sort((a, b) => (b['is_default'] == true ? 1 : 0) - (a['is_default'] == true ? 1 : 0));
  Map<String, dynamic>? get _cfg => _configs.where((c) => c['id'] == _cfgId).firstOrNull;
  CmBankAccount? get _acc => _accounts.where((a) => a.id == _accId).firstOrNull;

  void _pickAccount(int? id) {
    _accId = id;
    _cfgId = _configs.firstOrNull?['id'] as int?;
  }

  void _err(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m.replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
  }

  String _stName(String s, bool e) => switch (s) {
        'Pending' => e ? 'Pending' : 'รอเคลียร์',
        'Cleared' => e ? 'Cleared' : 'เคลียร์แล้ว',
        _ => s,
      };

  Future<void> _generate() async {
    final e = _isEnglish;
    if (_accId == null) return _err(e ? 'Please select a bank account' : 'กรุณาเลือกบัญชีธนาคาร');
    setState(() => _generating = true);
    try {
      final q = {
        'bank_account_id': '$_accId',
        'date_from': arYmd.format(_from),
        'date_to': arYmd.format(_to),
        if (_status.isNotEmpty) 'statuses': _status.join(','),
        if (_printed.isNotEmpty) 'printed': _printed,
      };
      final rows = await _get('cm_check_print/checks', q);
      final log = await _get('cm_check_print/log', {'bank_account_id': '$_accId', 'date_from': arYmd.format(_from)});
      if (!mounted) return;
      setState(() {
        _rows = [for (final x in (rows as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        _log = [for (final x in (log as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        _selected
          ..clear()
          ..addAll(_rows.where((r) => r['print_count'] == 0 && r['in_checkbook'] != false).map((r) => r['id'] as int));
        _loaded = true;
        _runCond = [
          _acc?.accountCode ?? '',
          '${arDmy.format(_from)} - ${arDmy.format(_to)}',
          _printed == 'no' ? (e ? 'not printed' : 'ยังไม่พิมพ์') : (_printed == 'yes' ? (e ? 'printed' : 'พิมพ์แล้ว') : (e ? 'all' : 'ทั้งหมด')),
          if (_status.isNotEmpty) _status.map((s) => _stName(s, e)).join(', '),
        ].join('  |  ');
        _previewVersion++;
      });
    } catch (ex) {
      _err('$ex');
    }
    if (mounted) setState(() => _generating = false);
  }

  List<Map<String, dynamic>> get _sel => _rows.where((r) => _selected.contains(r['id'])).toList();

  Future<Uint8List> _pdf() => buildCheckPdf(_sel, _cfg ?? const {});

  Future<void> _print() async {
    final e = _isEnglish;
    final sel = _sel;
    if (sel.isEmpty) return _err(e ? 'Please tick cheques first' : 'กรุณาติ๊กเลือกเช็คก่อน');
    if (_cfg == null) return _err(e ? 'This account has no cheque layout' : 'บัญชีนี้ยังไม่มีแบบพิมพ์เช็ค');
    if (!(MenuScope.of(context)?.canPrint ?? true)) return;
    final again = sel.where((r) => (r['print_count'] as int? ?? 0) > 0).toList();
    String? reason;
    if (again.isNotEmpty) {
      reason = await showDocReasonDialog(context,
          isEnglish: e,
          title: e ? 'Reprint cheques' : 'พิมพ์เช็คซ้ำ',
          message: e
              ? '${again.length} cheque(s) were printed before (${again.map((r) => r['check_no']).join(', ')}). Enter the reason for reprinting.'
              : 'มีเช็คที่เคยพิมพ์แล้ว ${again.length} ใบ (${again.map((r) => r['check_no']).join(', ')}) กรุณาระบุเหตุผลที่พิมพ์ซ้ำ',
          confirmLabel: e ? 'Reprint' : 'พิมพ์ซ้ำ',
          confirmColor: Colors.orange);
      if (reason == null) return;
    }
    setState(() => _generating = true);
    try {
      final bytes = await _pdf();
      if (!mounted) return;
      // เช็คพิมพ์ตามตำแหน่งจริง — dot matrix เริ่มต้น "ตามเอกสาร" (ไม่ย่อ)
      await printPdfWithTarget(context, 'cm_check_print', bytes, isEnglish: e, name: 'checks', defaultPaper: 'DOC');
      final r = await http.post(Uri.parse('${AppConfig.apiCm}/cm_check_print/log'),
          headers: await _h(), body: json.encode({'payment_ids': [for (final x in sel) x['id']], if (reason != null) 'reason': reason}));
      if (r.statusCode != 200) throw (json.decode(r.body) as Map)['error'] ?? r.body;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(e ? 'Recorded ${sel.length} printed cheque(s)' : 'บันทึกการพิมพ์ ${sel.length} ใบแล้ว'), backgroundColor: Colors.green.shade700));
      }
      await _generate();
    } catch (ex) {
      _err('$ex');
    }
    if (mounted) setState(() => _generating = false);
  }

  Map<String, dynamic> _presetNow() => {'acc': _accId, 'cfg': _cfgId, 'printed': _printed, 'st': _status.toList()};
  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      if (_accounts.any((a) => a.id == p['acc'])) _pickAccount(p['acc'] as int?);
      if (_configs.any((c) => c['id'] == p['cfg'])) _cfgId = p['cfg'] as int?;
      _printed = '${p['printed'] ?? 'no'}';
      _status
        ..clear()
        ..addAll(((p['st'] as List?) ?? const ['Pending']).map((x) => '$x'));
    });
    _generate();
  }

  List<Widget> _filters(bool e) => [
        ReportFilterCard(no: 1, title: e ? 'Account and layout' : 'บัญชีและแบบพิมพ์', color: ImKit.gDoc, children: [
          ReportLabel(e ? 'Bank account' : 'บัญชีธนาคาร'),
          DropdownButtonFormField<int>(
            value: _accId,
            isExpanded: true,
            isDense: true,
            decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true, filled: true, fillColor: Colors.white),
            items: [for (final a in _accounts) DropdownMenuItem(value: a.id, child: Text('${a.accountCode} ${a.name(e)}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)))],
            onChanged: (v) => setState(() => _pickAccount(v)),
          ),
          ReportLabel(e ? 'Cheque layout' : 'แบบพิมพ์เช็ค'),
          DropdownButtonFormField<int>(
            value: _cfgId,
            isExpanded: true,
            isDense: true,
            decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true, filled: true, fillColor: Colors.white),
            items: [
              for (final c in _configs)
                DropdownMenuItem(
                    value: c['id'] as int,
                    child: Text('${c['config_name'] ?? ''}${c['is_default'] == true ? (e ? ' (default)' : ' (ค่าเริ่มต้น)') : ''}', style: const TextStyle(fontSize: 13))),
            ],
            onChanged: (v) => setState(() {
              _cfgId = v;
              _previewVersion++;
            }),
          ),
          Text(e ? 'Only accounts with a cheque layout are listed' : 'แสดงเฉพาะบัญชีที่มีแบบพิมพ์เช็ค', style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
        ]),
        ArDateRangeCard(no: 2, isEnglish: e, label: e ? 'Payment date' : 'ช่วงวันที่จ่าย', from: _from, to: _to, onChanged: (a, b) => setState(() {
              _from = a;
              _to = b;
            })),
        ReportFilterCard(no: 3, title: e ? 'Cheques' : 'เช็ค', color: ImKit.gFin, children: [
          ReportLabel(e ? 'Printing' : 'การพิมพ์'),
          ReportSeg<String>(
              options: [('no', e ? 'Not printed' : 'ยังไม่พิมพ์'), ('yes', e ? 'Printed' : 'พิมพ์แล้ว'), ('', e ? 'All' : 'ทั้งหมด')],
              value: _printed,
              onChanged: (v) => setState(() => _printed = v)),
          ReportLabel(e ? 'Document status' : 'สถานะเอกสาร'),
          Wrap(spacing: 4, runSpacing: 4, children: [
            for (final s in const ['Pending', 'Cleared']) ReportChip(_stName(s, e), _status.contains(s), () => setState(() => _status.contains(s) ? _status.remove(s) : _status.add(s))),
          ]),
          Text(e ? 'Voided cheques are never listed' : 'เช็คที่ยกเลิกแล้วไม่แสดงเสมอ', style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
        ]),
        ReportFilterCard(no: 4, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'cm_cheque_print', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Print Cheques' : 'พิมพ์เช็ค'));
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
              body: _accounts.isEmpty
                  ? Center(
                      child: Text(e ? 'No bank account has a cheque layout yet — create one on the cheque layout screen' : 'ยังไม่มีบัญชีที่มีแบบพิมพ์เช็ค — สร้างที่หน้าสร้างแบบพิมพ์เช็ค',
                          style: const TextStyle(color: ImKit.ink2)))
                  : !_loaded
                      ? Center(child: Text(e ? 'Choose conditions and press Generate' : 'เลือกเงื่อนไขแล้วกด "ประมวลผล"', style: const TextStyle(color: ImKit.ink2)))
                      : _result(e, menu?.canPrint ?? true),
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

  Widget _result(bool e, bool canPrint) {
    final th = ScreenTheme.of(context);
    final sel = _sel;
    double sum(Iterable<Map<String, dynamic>> x) => x.fold(0.0, (s, r) => s + arNum(r['amount_lc']));
    final notPrinted = _rows.where((r) => r['print_count'] == 0);
    final outBook = _rows.where((r) => r['in_checkbook'] == false).toList();
    final reprints = _log.where((l) => l['is_reprint'] == true).length;
    final allOn = _rows.isNotEmpty && sel.length == _rows.length;
    const ts = TextStyle(fontSize: 12.5);
    Widget body;
    if (_tab == 1) {
      body = sel.isEmpty || _cfg == null
          ? Center(child: Text(e ? 'Tick cheques on the list first' : 'ติ๊กเลือกเช็คในแท็บรายการเช็คก่อน', style: const TextStyle(color: ImKit.ink2)))
          : ZoomablePdfPreview(
              documentVersion: _previewVersion,
              build: (_) => _pdf(),
              initialPageFormat: PdfPageFormat.a4,
              canChangeOrientation: false,
              canDebug: false,
              allowPrinting: false,
              allowSharing: false,
            );
    } else if (_tab == 2) {
      body = _log.isEmpty
          ? Center(child: Text(e ? 'No printing recorded yet' : 'ยังไม่มีประวัติการพิมพ์', style: const TextStyle(color: ImKit.ink2)))
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _head([(e ? 'Printed at' : 'วันเวลาพิมพ์', 3), (e ? 'Cheque no.' : 'เลขที่เช็ค', 2), (e ? 'Payee' : 'ผู้รับเงิน', 4), (e ? 'Amount' : 'จำนวนเงิน', 2), (e ? 'By' : 'โดย', 2), (e ? 'Reprint reason' : 'เหตุผลพิมพ์ซ้ำ', 4)]),
              const Divider(height: 1),
              Expanded(
                child: ListView.separated(
                  itemCount: _log.length,
                  separatorBuilder: (_, __) => const Divider(height: 1, color: Color(0xFFEEF1F4)),
                  itemBuilder: (_, i) {
                    final l = _log[i];
                    final at = DateTime.tryParse('${l['printed_at'] ?? ''}')?.toLocal();
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                      child: Row(children: [
                        Expanded(flex: 3, child: Text(at == null ? '' : '${arDmy.format(at)} ${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}', style: ts)),
                        Expanded(flex: 2, child: Text('${l['check_no'] ?? ''}', style: ts)),
                        Expanded(flex: 4, child: Text('${l['payee_name_th'] ?? ''}', overflow: TextOverflow.ellipsis, style: ts)),
                        Expanded(flex: 2, child: Text(arMoney.format(arNum(l['amount_lc'])), style: ts)),
                        Expanded(flex: 2, child: Text('${l['printed_by'] ?? ''}', style: ts)),
                        Expanded(
                            flex: 4,
                            child: l['is_reprint'] == true
                                ? Text('${e ? 'Reprint' : 'พิมพ์ซ้ำ'}: ${l['reason'] ?? ''}', style: ts.copyWith(color: ImKit.amber))
                                : Text(e ? 'First print' : 'พิมพ์ครั้งแรก', style: ts.copyWith(color: ImKit.ink3))),
                      ]),
                    );
                  },
                ),
              ),
            ]);
    } else {
      body = _rows.isEmpty
          ? Center(child: Text(e ? 'No cheques match the conditions' : 'ไม่พบเช็คตามเงื่อนไข', style: const TextStyle(color: ImKit.ink2)))
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _head(
                [(e ? 'Cheque no.' : 'เลขที่เช็ค', 2), (e ? 'Cheque date' : 'วันที่เช็ค', 2), (e ? 'Payee' : 'ผู้รับเงิน', 5), (e ? 'Document' : 'เอกสาร', 3), (e ? 'Amount' : 'จำนวนเงิน', 2), (e ? 'Printed' : 'พิมพ์', 3)],
                lead: Checkbox(
                    value: allOn,
                    onChanged: (v) => setState(() {
                          v == true ? _selected.addAll(_rows.map((r) => r['id'] as int)) : _selected.clear();
                          _previewVersion++;
                        })),
              ),
              const Divider(height: 1, color: Color(0xFFDDE3EA)),
              Expanded(
                child: ListView.separated(
                  itemCount: _rows.length,
                  separatorBuilder: (_, __) => const Divider(height: 1, color: Color(0xFFEEF1F4)),
                  itemBuilder: (_, i) {
                    final r = _rows[i];
                    final id = r['id'] as int;
                    final on = _selected.contains(id);
                    final cnt = r['print_count'] as int? ?? 0;
                    final at = DateTime.tryParse('${r['last_printed_at'] ?? ''}')?.toLocal();
                    void toggle() => setState(() {
                          on ? _selected.remove(id) : _selected.add(id);
                          _previewVersion++;
                        });
                    return InkWell(
                      onTap: toggle,
                      child: Container(
                        color: on ? th.soft : null,
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        child: Row(children: [
                          Checkbox(value: on, onChanged: (_) => toggle()),
                          Expanded(flex: 2, child: Text('${r['check_no']}', style: ts.copyWith(fontWeight: FontWeight.w600, color: r['in_checkbook'] == false ? ImKit.red : null))),
                          Expanded(flex: 2, child: Text(arDate(r['check_date'] ?? r['payment_date']), style: ts)),
                          Expanded(flex: 5, child: Text('${r['payee_name_th'] ?? ''}', overflow: TextOverflow.ellipsis, style: ts)),
                          Expanded(flex: 3, child: Text('${r['ap_doc_no'] ?? ''}', overflow: TextOverflow.ellipsis, style: ts)),
                          Expanded(flex: 2, child: Text(arMoney.format(arNum(r['amount_lc'])), style: ts.copyWith(fontFeatures: const [FontFeature.tabularFigures()]))),
                          Expanded(
                            flex: 3,
                            child: Wrap(spacing: 4, runSpacing: 2, children: [
                              if (r['in_checkbook'] == false) ImKit.chip(e ? 'Not in chequebook' : 'ไม่อยู่ในสมุดเช็ค', ImKit.redSoft, ImKit.red),
                              if (cnt > 0)
                                ImKit.chip('${e ? 'Printed' : 'พิมพ์แล้ว'} $cnt${at == null ? '' : ' · ${arDmy.format(at)}'}', ImKit.okSoft, ImKit.ok)
                              else
                                Text('-', style: ts.copyWith(color: ImKit.ink3)),
                            ]),
                          ),
                        ]),
                      ),
                    );
                  },
                ),
              ),
              Container(
                color: const Color(0xFFF6F8FA),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: Text(e ? 'Selected ${sel.length} of ${_rows.length} · ${arMoney.format(sum(sel))}' : 'เลือก ${sel.length} จาก ${_rows.length} ฉบับ · ${arMoney.format(sum(sel))}',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
            ]);
    }
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ReportKpiRow([
          ImKpi(e ? 'Waiting to print' : 'รอพิมพ์', '${notPrinted.length}', arMoney.format(sum(notPrinted))),
          ImKpi(e ? 'Selected' : 'เลือกแล้ว', '${sel.length}', arMoney.format(sum(sel))),
          ImKpi(e ? 'Printed since ${arDmy.format(_from)}' : 'พิมพ์ตั้งแต่ ${arDmy.format(_from)}', '${_log.length}', e ? 'reprinted $reprints time(s)' : 'พิมพ์ซ้ำ $reprints ครั้ง',
              onTap: () => setState(() => _tab = 2)),
          ImKpi(e ? 'Not in a chequebook' : 'เลขเช็คไม่อยู่ในสมุดเช็ค', '${outBook.length}', e ? 'check the number before printing' : 'ตรวจเลขก่อนพิมพ์', warn: outBook.isNotEmpty),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: ReportTabs(
                labels: [e ? 'Cheques' : 'รายการเช็ค', e ? 'Print preview' : 'ตัวอย่างพิมพ์', e ? 'Print history' : 'ประวัติการพิมพ์'],
                index: _tab,
                onChanged: (i) => setState(() => _tab = i)),
          ),
          FilledButton.icon(
            onPressed: canPrint && sel.isNotEmpty && !_generating ? _print : null,
            icon: const Icon(Icons.print, size: 16),
            label: Text(e ? 'Print ${sel.length}' : 'พิมพ์ ${sel.length} ฉบับ'),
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

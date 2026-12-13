// lib/ap/screens/ap_wht_certificate_screen.dart — พิมพ์หนังสือรับรองการหักภาษี ณ ที่จ่าย (50 ทวิ) (user 2026-12-13)
//   ซ้าย: เดือนภาษี · แบบ (ทั้งหมด/ภ.ง.ด.53/ภ.ง.ด.3) · สถานะ (ยังไม่ออกเลข/ออกแล้ว/ทั้งหมด) · ช่วงรหัสผู้รับเงิน · แบบฟอร์ม + สำเนา · รวมรายจ่าย CM
//   ขวา: ตัวเลขสรุป + แท็บ เอกสารจ่าย (ติ๊กเลือก ออกเลขที่ พิมพ์ ยกเลิก) / ตัวอย่างพิมพ์ (ที่เลือก)
//   1 ใบต่อ 1 เอกสารจ่าย (ใบจ่ายชำระ AP / รายจ่าย CM ที่ Posted) — backend: /ap_wht_certificate (controllers/ap/apWhtCertificateController.js)
//   เลขที่: ผู้ใช้กด "ออกเลขที่" เอง รูปแบบตามหน้าจอ "เลขที่อัตโนมัติหนังสือรับรองหัก ณ ที่จ่าย" (ApWhtCertRunningScreen)
//     ยกเลิกต้องระบุเหตุผล เลขเดิมไม่นำกลับมาใช้
//   พิมพ์ผ่านระบบแบบฟอร์มพิมพ์กลาง (แหล่งข้อมูล WHT_CERT, ออกแบบฟอร์มที่ "ออกแบบฟอร์มพิมพ์ AP"): LASER / PREPRINTED,
//     ประวัติการพิมพ์ + เหตุผลพิมพ์ซ้ำ; ใบที่ยังไม่ออกเลขพิมพ์ได้เป็น "ร่าง" (ลายน้ำ ไม่นับครั้ง)
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:anan/config/api_http.dart' as http;
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../config/app_config.dart';
import '../../im/models/im_print_form.dart';
import '../../im/services/im_print_form_service.dart';
import '../../im/utils/im_print_form_pdf.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../im/widgets/im_print_form_runner.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_app_l10n.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../../utils/date_utils.dart';
import '../../widgets/zoomable_pdf_preview.dart';
import '../widgets/ap_report_kit.dart';

final _fmt = NumberFormat('#,##0.00', 'en_US');
final _dateFmt = DateFormat('dd/MM/yyyy');

String _key(Map<String, dynamic> r) => '${r['print_key']}';

class ApWhtCertificateScreen extends StatefulWidget {
  const ApWhtCertificateScreen({super.key});
  @override
  State<ApWhtCertificateScreen> createState() => _ApWhtCertificateScreenState();
}

class _ApWhtCertificateScreenState extends State<ApWhtCertificateScreen> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  bool _isEnglish = false;

  static const _source = 'WHT_CERT';
  final _pf = ImPrintFormService();
  final _f = ApFilter();
  int _month = DateTime.now().month;
  int _year = DateTime.now().year;
  String _pnd = ''; // '' / pnd53 / pnd3
  String _status = ''; // '' / pending / issued
  bool _withCm = true;

  // แบบฟอร์มพิมพ์
  PrintDataSource? _src;
  List<PrintForm> _forms = [];
  PrintForm? _form;
  final Set<int> _copyNos = {};

  List<Map<String, dynamic>> _rows = [];
  List<Map<String, dynamic>> _orphans = [];
  String _nextSample = '';
  bool _auto = true, _noDocRights = false;
  final Set<String> _selected = {};
  bool _loading = true, _loaded = false, _busy = false;
  int _tab = 0, _previewVersion = 0;
  List<String> _previewKeys = [];
  String _runCond = '';

  static const _monthTh = ['', 'มกราคม', 'กุมภาพันธ์', 'มีนาคม', 'เมษายน', 'พฤษภาคม', 'มิถุนายน', 'กรกฎาคม', 'สิงหาคม', 'กันยายน', 'ตุลาคม', 'พฤศจิกายน', 'ธันวาคม'];
  static const _monthEn = ['', 'January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _f.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    try {
      await ApFilter.loadLookups();
    } catch (_) {}
    try {
      _src = (await _pf.fetchSources()).where((s) => s.key == _source).firstOrNull;
      _forms = await _pf.fetchForms(dataSource: _source, activeOnly: true);
      final def = _forms.where((f) => f.isDefault).firstOrNull ?? _forms.firstOrNull;
      if (def != null) await _selectForm(def.id!);
    } catch (ex) {
      _showErr('$ex');
    }
    if (mounted) setState(() => _loading = false);
    await _load();
  }

  Future<void> _selectForm(int id) async {
    try {
      final f = await _pf.fetchForm(id);
      if (!mounted) return;
      setState(() {
        _form = f;
        _copyNos
          ..clear()
          ..addAll([for (var i = 1; i <= f.copies.length; i++) i]);
        _previewVersion++;
      });
    } catch (ex) {
      _showErr('$ex');
    }
  }

  List<int> get _copies => _copyNos.toList()..sort();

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

  Future<void> _load() async {
    setState(() => _busy = true);
    try {
      final r = await http.get(
          Uri.parse('${AppConfig.apiAp}/ap_wht_certificate').replace(queryParameters: {
            'month': '$_month',
            'year': '$_year',
            if (_pnd.isNotEmpty) 'pnd_form': _pnd,
            if (_status.isNotEmpty) 'status': _status,
            if (_f.codeFrom.text.trim().isNotEmpty) 'code_from': _f.codeFrom.text.trim(),
            if (_f.codeTo.text.trim().isNotEmpty) 'code_to': _f.codeTo.text.trim(),
            if (!_withCm) 'include_cm': 'false',
          }),
          headers: await _headers());
      if (r.statusCode != 200) throw Exception(_errOf(r));
      final j = json.decode(r.body) as Map<String, dynamic>;
      if (!mounted) return;
      final e = _isEnglish;
      setState(() {
        _rows = (j['rows'] as List).cast<Map<String, dynamic>>();
        _orphans = ((j['orphans'] as List?) ?? const []).cast<Map<String, dynamic>>();
        _nextSample = '${j['next_sample'] ?? ''}';
        _auto = j['auto_numbering'] != false;
        _noDocRights = j['no_doc_rights'] == true;
        _selected.clear();
        _loaded = true;
        _previewKeys = [];
        _tab = 0;
        _runCond = [
          '${e ? 'Month' : 'เดือน'} ${_period(e)}',
          _pnd == 'pnd3' ? (e ? 'PND 3' : 'ภ.ง.ด.3') : _pnd == 'pnd53' ? (e ? 'PND 53' : 'ภ.ง.ด.53') : (e ? 'All forms' : 'ทุกแบบ'),
          _status == 'pending' ? (e ? 'Not yet numbered' : 'ยังไม่ออกเลขที่') : _status == 'issued' ? (e ? 'Numbered' : 'ออกเลขที่แล้ว') : (e ? 'All statuses' : 'ทุกสถานะ'),
          if (_f.codeFrom.text.trim().isNotEmpty || _f.codeTo.text.trim().isNotEmpty) '${e ? 'Payee' : 'ผู้รับเงิน'} ${_f.codeFrom.text.trim()} - ${_f.codeTo.text.trim()}',
          if (!_withCm) e ? 'Excluding CM payments' : 'ไม่รวมรายจ่าย CM',
        ].join('  |  ');
      });
    } catch (ex) {
      _showErr('$ex');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ── ออกเลขที่ (ผู้ใช้กดเอง) ──
  Future<void> _issue(List<Map<String, dynamic>> rows) async {
    final e = _isEnglish;
    final todo = rows.where((r) => r['certificate_id'] == null).toList();
    if (todo.isEmpty) return _showErr(e ? 'The selected documents already have certificate numbers' : 'เอกสารที่เลือกออกเลขที่แล้วทั้งหมด');
    if (!_auto && todo.length != 1) {
      return _showErr(e ? 'Auto numbering is off - issue one certificate at a time' : 'ปิดเลขที่อัตโนมัติอยู่ - ออกเลขที่ได้ครั้งละ 1 ใบ');
    }
    final l = AppL10n(e);
    final noCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text(e ? 'Issue certificate numbers' : 'ออกเลขที่หนังสือรับรอง'),
          content: SizedBox(
            width: 440,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_auto
                  ? (e
                      ? 'Issue ${todo.length} certificate number(s) in order of payment date, format like $_nextSample.\nIssued numbers cannot be reused (cancelling keeps the number).'
                      : 'ออกเลขที่ ${todo.length} ใบ เรียงตามวันที่เอกสารจ่าย รูปแบบเช่น $_nextSample\nเลขที่ที่ออกแล้วนำกลับมาใช้ไม่ได้ (ยกเลิกแล้วเลขเดิมยังคงอยู่)')
                  : (e
                      ? 'Auto numbering is off. Enter the certificate number for ${todo.first['doc_no']}.'
                      : 'ปิดเลขที่อัตโนมัติอยู่ ระบุเลขที่หนังสือรับรองของ ${todo.first['doc_no']}')),
              if (!_auto) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: noCtrl,
                  autofocus: true,
                  maxLength: 40,
                  decoration: InputDecoration(labelText: e ? 'Certificate no. *' : 'เลขที่หนังสือรับรอง *', border: const OutlineInputBorder(), isDense: true),
                  onChanged: (_) => set(() {}),
                ),
              ],
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l.cancel)),
            FilledButton(onPressed: !_auto && noCtrl.text.trim().isEmpty ? null : () => Navigator.pop(ctx, true), child: Text(l.confirm)),
          ],
        ),
      ),
    );
    final manual = noCtrl.text.trim();
    noCtrl.dispose();
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      final r = await http.post(Uri.parse('${AppConfig.apiAp}/ap_wht_certificate/issue'),
          headers: await _headers(),
          body: json.encode({
            'items': [for (final x in todo) {'source': x['source'], 'header_id': x['header_id']}],
            if (!_auto) 'certificate_no': manual,
          }));
      if (r.statusCode != 200) throw Exception(_errOf(r));
      final issued = (json.decode(r.body)['issued'] as List);
      _showOk(e
          ? 'Issued ${issued.length}: ${issued.map((x) => x['certificate_no']).join(', ')}'
          : 'ออกเลขที่ ${issued.length} ใบ: ${issued.map((x) => x['certificate_no']).join(', ')}');
      await _load();
    } catch (ex) {
      _showErr('$ex');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ── ยกเลิก ──
  Future<void> _cancel(int certId, String no) async {
    final e = _isEnglish;
    final l = AppL10n(e);
    final ctrl = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(e ? 'Cancel certificate $no' : 'ยกเลิกหนังสือรับรอง $no'),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(e ? 'The number is not reused. Issue a new certificate afterwards if needed.' : 'เลขที่นี้จะไม่นำกลับมาใช้ ออกใบใหม่ได้ภายหลัง (ได้เลขที่ถัดไป)',
                style: const TextStyle(fontSize: 13, color: ImKit.ink2)),
            const SizedBox(height: 10),
            TextField(controller: ctrl, autofocus: true, decoration: InputDecoration(labelText: e ? 'Reason *' : 'เหตุผล *', border: const OutlineInputBorder())),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l.close)),
          FilledButton(
              style: FilledButton.styleFrom(backgroundColor: ImKit.red),
              onPressed: () => ctrl.text.trim().isEmpty ? null : Navigator.pop(ctx, ctrl.text.trim()),
              child: Text(e ? 'Cancel certificate' : 'ยกเลิกหนังสือ')),
        ],
      ),
    );
    ctrl.dispose();
    if (reason == null || reason.isEmpty) return;
    setState(() => _busy = true);
    try {
      final r = await http.post(Uri.parse('${AppConfig.apiAp}/ap_wht_certificate/$certId/cancel'), headers: await _headers(), body: json.encode({'reason': reason}));
      if (r.statusCode != 200) throw Exception(_errOf(r));
      _showOk(e ? 'Certificate $no cancelled' : 'ยกเลิกหนังสือรับรอง $no แล้ว');
      await _load();
    } catch (ex) {
      _showErr('$ex');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ── พิมพ์ (แบบฟอร์มพิมพ์กลาง) ──
  bool _readyToPrint(List<String> keys) {
    final e = _isEnglish;
    if (_form == null || _src == null) {
      _showErr(e ? 'No print form - create one in AP Print Form Designer' : 'ยังไม่มีแบบฟอร์ม - สร้างที่เมนูออกแบบฟอร์มพิมพ์ AP');
      return false;
    }
    if (keys.isEmpty) {
      _showErr(e ? 'Please select documents' : 'กรุณาเลือกเอกสาร');
      return false;
    }
    if (!_form!.isPreprinted && _copyNos.isEmpty) {
      _showErr(e ? 'Please select copies to print' : 'กรุณาเลือกสำเนาที่จะพิมพ์');
      return false;
    }
    return true;
  }

  Future<void> _print(List<Map<String, dynamic>> rows) async {
    final keys = [for (final r in rows) _key(r)];
    if (!_readyToPrint(keys)) return;
    if (!(MenuScope.of(context)?.canPrint ?? true)) return;
    final f = _form!;
    final c = await confirmPrintForm(
      context,
      form: f,
      docCount: rows.length,
      copyNos: _copies,
      reprintDocNos: [for (final r in rows) if (r['certificate_id'] != null && ((r['print_count'] as num?) ?? 0) > 0) '${r['certificate_no']}'],
      draftCount: rows.where((r) => r['certificate_id'] == null).length,
    );
    if (c == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final ok = await runPrintForm(context, source: _src!, form: f, keys: keys, copyNos: _copies, confirm: c);
      if (ok) await _load();
    } catch (ex) {
      _showErr('$ex');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<Uint8List> _previewPdf() async {
    final f = _form!;
    final data = await _pf.fetchPrintData(_source, _previewKeys, formId: f.id);
    final user = await printFormUserName();
    return PrintFormPdf.build(form: f, source: _src!, data: data, printedBy: user, copyNos: f.isPreprinted ? null : _copies);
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
    final f = _form;
    return [
      ReportFilterCard(no: 1, title: e ? 'Tax month' : 'เดือนภาษี', color: ImKit.gDoc, children: [
        Row(children: [
          Expanded(child: _drop<int>(_month, [for (var i = 1; i <= 12; i++) (i, e ? _monthEn[i] : _monthTh[i])], (v) => setState(() => _month = v))),
          const SizedBox(width: 6),
          Expanded(child: _drop<int>(_year, [for (var i = y - 3; i <= y + 1; i++) (i, e ? '$i' : '${i + 543}')], (v) => setState(() => _year = v))),
        ]),
        ReportLabel(e ? 'Form' : 'แบบ'),
        ReportSeg<String>(
            options: [('', e ? 'All' : 'ทั้งหมด'), ('pnd53', e ? 'PND 53' : 'ภ.ง.ด.53'), ('pnd3', e ? 'PND 3' : 'ภ.ง.ด.3')], value: _pnd, onChanged: (v) => setState(() => _pnd = v)),
        ReportLabel(e ? 'Certificate status' : 'สถานะหนังสือรับรอง'),
        ReportSeg<String>(
            options: [('', e ? 'All' : 'ทั้งหมด'), ('pending', e ? 'Not numbered' : 'ยังไม่ออกเลข'), ('issued', e ? 'Numbered' : 'ออกเลขแล้ว')],
            value: _status,
            onChanged: (v) => setState(() => _status = v)),
      ]),
      ApFilterCard(filter: _f, no: 2, isEnglish: e, onChanged: () => setState(() {}), showBranch: false, showGroup: false, showType: false, showCurrency: false),
      ReportFilterCard(no: 3, title: e ? 'Print form' : 'แบบฟอร์มพิมพ์', color: ImKit.gFin, children: [
        if (_forms.isEmpty)
          Text(e ? 'No form yet - create one in AP Print Form Designer (data source: Withholding Tax Certificate)' : 'ยังไม่มีแบบฟอร์ม - สร้างที่เมนูออกแบบฟอร์มพิมพ์ AP (แหล่งข้อมูล หนังสือรับรองการหักภาษี ณ ที่จ่าย)',
              style: const TextStyle(fontSize: 12, color: ImKit.amber))
        else ...[
          _drop<int>(f?.id ?? _forms.first.id!, [for (final x in _forms) (x.id!, '${x.code}  ${x.name(e)}${x.isPreprinted ? (e ? ' (pre-printed)' : ' (พิมพ์ทับฟอร์ม)') : ''}')],
              (v) => _selectForm(v)),
          if (f != null && !f.isPreprinted && f.copies.isNotEmpty) ...[
            ReportLabel(e ? 'Copies' : 'สำเนาที่พิมพ์'),
            Wrap(spacing: 4, runSpacing: 4, children: [
              for (var i = 1; i <= f.copies.length; i++)
                ReportChip(f.copies[i - 1].name(e).isEmpty ? '${e ? 'Copy' : 'ฉบับที่'} $i' : f.copies[i - 1].name(e), _copyNos.contains(i), () => setState(() {
                      _copyNos.contains(i) ? _copyNos.remove(i) : _copyNos.add(i);
                      _previewVersion++;
                    })),
            ]),
          ],
        ],
        ReportCheck(e ? 'Include CM payments' : 'รวมรายจ่ายจากเงินสด/ธนาคาร (CM)', _withCm, (v) => setState(() => _withCm = v)),
      ]),
    ];
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Withholding Tax Certificate' : 'หนังสือรับรองการหักภาษี ณ ที่จ่าย'));
    return Scaffold(
      appBar: AppBar(title: const MenuTitle(), backgroundColor: ScreenTheme.of(context).bar, foregroundColor: Colors.white),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ReportShell(
              title: title,
              condition: _loaded ? _runCond : '',
              generating: _busy,
              onGenerate: _load,
              filters: _filters(e),
              body: !_loaded ? const Center(child: CircularProgressIndicator()) : _result(e, menu?.canPrint ?? true, menu?.canCreate ?? true, menu?.canDelete ?? true),
            ),
    );
  }

  Widget _result(bool e, bool canPrint, bool canIssue, bool canCancel) {
    final th = ScreenTheme.of(context);
    final list = _rows;
    final sel = list.where((r) => _selected.contains(_key(r))).toList();
    final selPending = sel.where((r) => r['certificate_id'] == null).length;
    final issued = list.where((r) => r['certificate_id'] != null).length;
    final wht = list.fold(0.0, (s, r) => s + arNum(r['wht_amount']));
    final allOn = list.isNotEmpty && sel.length == list.length;
    const hs = TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ImKit.ink2);
    const cs = TextStyle(fontSize: 12.5);
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ReportKpiRow([
          ImKpi(e ? 'Payment documents' : 'เอกสารจ่าย', '${list.length}', arMoney.format(list.fold(0.0, (s, r) => s + arNum(r['base_amount'])))),
          ImKpi(e ? 'Tax withheld' : 'ภาษีหักรวม', arMoney.format(wht), _period(e)),
          ImKpi(e ? 'Numbered' : 'ออกเลขที่แล้ว', '$issued', _auto ? (e ? 'format like $_nextSample' : 'รูปแบบเช่น $_nextSample') : (e ? 'auto numbering off' : 'ปิดเลขที่อัตโนมัติ')),
          ImKpi(e ? 'Not numbered (draft)' : 'ยังไม่ออกเลขที่ (ร่าง)', '${list.length - issued}', e ? 'tick and press Issue numbers' : 'ติ๊กแล้วกดออกเลขที่', warn: list.length > issued),
        ]),
        if (_noDocRights) ...[
          const SizedBox(height: 10),
          _warnBox(e ? 'You have no rights to the payment document types (AP payment / CM payment) - grant them in user document rights.' : 'ยังไม่มีสิทธิ์ประเภทเอกสารจ่าย (ใบจ่ายชำระ AP / รายจ่าย CM) - ให้สิทธิ์ที่หน้าสิทธิ์ประเภทเอกสารของผู้ใช้'),
        ],
        if (_orphans.isNotEmpty) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: ImKit.goldSoft, borderRadius: BorderRadius.circular(8), border: Border.all(color: ImKit.amber)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                  e
                      ? 'Certificates whose payment document is no longer posted (reversed to draft or cancelled) - cancel them:'
                      : 'หนังสือรับรองที่เอกสารจ่ายไม่ได้ Posted แล้ว (ถอยเป็นร่าง/ยกเลิก) ควรยกเลิกหนังสือ:',
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Wrap(spacing: 8, runSpacing: 4, children: [
                for (final o in _orphans)
                  InputChip(
                    label: Text('${o['certificate_no']}  (${o['doc_no'] ?? '-'} ${o['status'] ?? ''})', style: const TextStyle(fontSize: 12)),
                    onDeleted: canCancel && !_busy ? () => _cancel((o['certificate_id'] as num).toInt(), '${o['certificate_no']}') : null,
                    deleteButtonTooltipMessage: e ? 'Cancel certificate' : 'ยกเลิกหนังสือ',
                  ),
              ]),
            ]),
          ),
        ],
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: ReportTabs(
                labels: [e ? 'Payment documents' : 'เอกสารจ่าย', e ? 'Print preview (selected)' : 'ตัวอย่างพิมพ์ (ที่เลือก)'],
                index: _tab,
                onChanged: (i) => setState(() {
                      _tab = i;
                      if (i == 1) {
                        _previewKeys = [for (final r in sel) _key(r)];
                        _previewVersion++;
                      }
                    })),
          ),
          OutlinedButton.icon(
            onPressed: canIssue && selPending > 0 && !_busy ? () => _issue(sel) : null,
            icon: const Icon(Icons.confirmation_number_outlined, size: 16),
            label: Text(e ? 'Issue numbers ($selPending)' : 'ออกเลขที่ $selPending ใบ'),
          ),
          const SizedBox(width: 8),
          FilledButton.icon(
            onPressed: canPrint && sel.isNotEmpty && _form != null && !_busy ? () => _print(sel) : null,
            icon: const Icon(Icons.print, size: 16),
            label: Text(e ? 'Print selected (${sel.length})' : 'พิมพ์ที่เลือก ${sel.length} ใบ'),
          ),
        ]),
        const SizedBox(height: 10),
        Expanded(
          child: Container(
            decoration: BoxDecoration(color: Colors.white, border: Border.all(color: ImKit.line), borderRadius: BorderRadius.circular(10)),
            clipBehavior: Clip.antiAlias,
            child: _tab == 1 ? _previewTab(e) : _listTab(e, list, allOn, th, hs, cs, canPrint, canIssue, canCancel),
          ),
        ),
      ]),
    );
  }

  Widget _warnBox(String text) => Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: ImKit.goldSoft, borderRadius: BorderRadius.circular(8), border: Border.all(color: ImKit.amber)),
        child: Text(text, style: const TextStyle(fontSize: 12.5)),
      );

  Widget _previewTab(bool e) {
    if (_form == null) {
      return Center(
          child: Text(e ? 'No print form - create one in AP Print Form Designer' : 'ยังไม่มีแบบฟอร์ม - สร้างที่เมนูออกแบบฟอร์มพิมพ์ AP', style: const TextStyle(color: ImKit.ink2)));
    }
    if (_previewKeys.isEmpty) {
      return Center(child: Text(e ? 'Tick documents on the list first' : 'ติ๊กเลือกเอกสารในแท็บเอกสารจ่ายก่อน', style: const TextStyle(color: ImKit.ink2)));
    }
    return ZoomablePdfPreview(
      documentVersion: _previewVersion,
      build: (_) => _previewPdf(),
      initialPageFormat: printFormPageFormat(_form!),
      canChangeOrientation: false,
      canDebug: false,
      allowPrinting: false,
      allowSharing: false,
    );
  }

  Widget _listTab(bool e, List<Map<String, dynamic>> list, bool allOn, ScreenThemeColors th, TextStyle hs, TextStyle cs, bool canPrint, bool canIssue, bool canCancel) {
    if (list.isEmpty) {
      return Center(child: Text(e ? 'No payments with withholding tax in this month' : 'ไม่พบเอกสารจ่ายที่มีภาษีหัก ณ ที่จ่ายในเดือนที่เลือก', style: const TextStyle(color: ImKit.ink2)));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        color: const Color(0xFFF6F8FA),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(children: [
          Checkbox(value: allOn, onChanged: (v) => setState(() => v == true ? _selected.addAll(list.map(_key)) : _selected.removeAll(list.map(_key)))),
          Expanded(flex: 3, child: Text(e ? 'Date / document' : 'วันที่ / เลขที่เอกสาร', style: hs)),
          Expanded(flex: 5, child: Text(e ? 'Payee' : 'ผู้ถูกหักภาษี', style: hs)),
          SizedBox(width: 70, child: Text(e ? 'Form' : 'แบบ', style: hs)),
          SizedBox(width: 110, child: Text(e ? 'Amount paid' : 'เงินที่จ่าย', textAlign: TextAlign.right, style: hs)),
          SizedBox(width: 100, child: Text(e ? 'Tax withheld' : 'ภาษีที่หัก', textAlign: TextAlign.right, style: hs)),
          const SizedBox(width: 12),
          SizedBox(width: 130, child: Text(e ? 'Certificate no.' : 'เลขที่หนังสือ', style: hs)),
          const SizedBox(width: 120),
        ]),
      ),
      const Divider(height: 1, color: Color(0xFFDDE3EA)),
      Expanded(
        child: ListView.separated(
          itemCount: list.length,
          separatorBuilder: (_, __) => const Divider(height: 1, color: Color(0xFFEEF1F4)),
          itemBuilder: (_, i) {
            final r = list[i];
            final k = _key(r);
            final on = _selected.contains(k);
            final d = parseLocalDateNullable(r['doc_date']);
            final certId = (r['certificate_id'] as num?)?.toInt();
            final name = e && '${r['payee_name_en'] ?? ''}'.trim().isNotEmpty ? '${r['payee_name_en']}' : '${r['payee_name_th'] ?? ''}';
            final printed = arNum(r['print_count']).toInt();
            return InkWell(
              onTap: () => setState(() => on ? _selected.remove(k) : _selected.add(k)),
              child: Container(
                color: on ? th.soft : null,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                child: Row(children: [
                  Checkbox(value: on, onChanged: (v) => setState(() => v == true ? _selected.add(k) : _selected.remove(k))),
                  Expanded(flex: 3, child: Text('${d == null ? '' : _dateFmt.format(d)}  ${r['doc_no'] ?? ''}${r['source'] == 'CM' ? '  (CM)' : ''}', style: cs)),
                  Expanded(
                      flex: 5,
                      child: Text('${r['payee_code'] ?? ''}  $name${'${r['tax_id'] ?? ''}'.isEmpty ? '' : '\n${r['tax_id']}'}', overflow: TextOverflow.ellipsis, maxLines: 2, style: cs)),
                  SizedBox(width: 70, child: Text(r['payee_type'] == 'individual' ? (e ? 'PND 3' : 'ภ.ง.ด.3') : (e ? 'PND 53' : 'ภ.ง.ด.53'), style: cs)),
                  SizedBox(width: 110, child: Text(_fmt.format(arNum(r['base_amount'])), textAlign: TextAlign.right, style: cs)),
                  SizedBox(width: 100, child: Text(_fmt.format(arNum(r['wht_amount'])), textAlign: TextAlign.right, style: cs)),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 130,
                    child: certId == null
                        ? Align(alignment: Alignment.centerLeft, child: ImKit.chip(e ? 'Draft - not numbered' : 'ร่าง - ยังไม่ออกเลข', ImKit.goldSoft, ImKit.amber))
                        : Text('${r['certificate_no']}${printed > 0 ? (e ? '\nprinted $printed' : '\nพิมพ์แล้ว $printed ครั้ง') : ''}',
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                  ),
                  SizedBox(
                    width: 120,
                    child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                      if (certId == null)
                        IconButton(
                          tooltip: e ? 'Issue number' : 'ออกเลขที่',
                          icon: const Icon(Icons.confirmation_number_outlined, size: 17),
                          onPressed: canIssue && !_busy ? () => _issue([r]) : null,
                        ),
                      IconButton(
                        tooltip: certId == null ? (e ? 'Print draft' : 'พิมพ์ร่าง') : (e ? 'Print' : 'พิมพ์'),
                        icon: const Icon(Icons.print_outlined, size: 17),
                        onPressed: canPrint && _form != null && !_busy ? () => _print([r]) : null,
                      ),
                      if (certId != null)
                        IconButton(
                          tooltip: e ? 'Cancel certificate' : 'ยกเลิกหนังสือ',
                          icon: const Icon(Icons.block, size: 16, color: ImKit.red),
                          onPressed: canCancel && !_busy ? () => _cancel(certId, '${r['certificate_no']}') : null,
                        ),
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
}

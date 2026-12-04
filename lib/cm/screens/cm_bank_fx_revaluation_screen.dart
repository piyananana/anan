// lib/cm/screens/cm_bank_fx_revaluation_screen.dart — ปรับมูลค่าอัตราแลกเปลี่ยนเงินฝาก แบบ IM design B (user 2026-12-02, project_cm_redesign_parts ส่วนที่ 4)
//   ซ้าย: รายการปรับมูลค่า (ค้นหา กรองสถานะ ที่ลบแล้ว) · ขวา: ตัวเลขสรุป + อัตราแยกสกุลเงิน + แท็บ รายบัญชี / รายการบัญชี / ประวัติ
//   วิธี: ยกยอดต่อ (CARRY) หรือ กลับรายการอัตโนมัติ ณ วันที่กลับรายการ (REVERSING — user 2026-12-02 ข้อ 9)
//   อัตราเริ่มต้น = อัตราในข้อมูลสกุลเงิน (แสดงอัตราครั้งก่อนเทียบ) · บัญชีที่ปรับไม่ได้ (ไม่ผูก GL / ไม่มีอัตรา) แสดงพร้อมเหตุผล
//   ถอยเป็นร่าง → แก้แล้วโพสต์ใหม่ด้วยเลขที่เดิม / ลบร่าง / ยกเลิกเมื่อถอยไม่ได้ — ทุกการกระทำต้องมีเหตุผล
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:anan/config/api_http.dart' as http;
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../config/app_config.dart';
import '../../gl/models/gl_account.dart';
import '../../gl/models/gl_dimension.dart';
import '../../gl/services/gl_account_service.dart';
import '../../gl/widgets/gl_journal_preview.dart';
import '../../gl/widgets/gl_line_account_dims.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_document_reverse_log.dart';
import '../../sa/models/sa_module_document.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/services/sa_module_document_service.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../../sa/widgets/sa_document_reverse_widgets.dart';
import '../../ar/widgets/ar_report_kit.dart' show ArFilter;
import '../../utils/date_utils.dart';
import '../widgets/cm_report_kit.dart';

class CmBankFxRevaluationScreen extends StatefulWidget {
  const CmBankFxRevaluationScreen({super.key});
  @override
  State<CmBankFxRevaluationScreen> createState() => _State();
}

class _State extends State<CmBankFxRevaluationScreen> with AutomaticKeepAliveClientMixin, ImMasterKit {
  @override
  bool get wantKeepAlive => true;
  static final _rate = NumberFormat('#,##0.0000##', 'en_US');
  bool _isEnglish = false;
  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => false;

  // รายการ
  final _search = TextEditingController();
  String _filter = 'all';
  bool _showDeleted = false;
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true, _busy = false;

  // ข้อมูลอ้างอิง
  List<Account> _accounts = [];
  List<ModuleDocument> _glDocs = [];
  List<GlDimensionType> _dimTypes = [];
  Map<String, List<GlDimensionValue>> _dimValues = {};

  // รายละเอียด
  Map<String, dynamic>? _sel;
  int _tab = 0;

  // สร้าง/แก้ไข
  bool _editing = false;
  int? _editId;
  DateTime _date = DateTime(DateTime.now().year, DateTime.now().month, 0);
  String _method = 'CARRY';
  DateTime? _revDate;
  int? _docId, _gainId, _lossId;
  final _desc = TextEditingController();
  final Map<int, int?> _dims = {};
  List<Map<String, dynamic>> _curs = [];
  final Map<String, TextEditingController> _rateCtrl = {};
  Map<String, dynamic>? _preview; // {lines, skipped, journal}

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _search.dispose();
    _desc.dispose();
    for (final c in _rateCtrl.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<dynamic> _api(String method, String path, [Map<String, dynamic>? body]) async {
    final h = {...await AuthService().getAuthHeader(), 'Content-Type': 'application/json'};
    final uri = Uri.parse('${AppConfig.apiCm}/$path');
    final b = body == null ? null : json.encode(body);
    final r = switch (method) {
      'POST' => await http.post(uri, headers: h, body: b),
      'PUT' => await http.put(uri, headers: h, body: b),
      'DELETE' => await http.delete(uri, headers: h, body: b),
      _ => await http.get(uri, headers: h),
    };
    final d = r.body.isEmpty ? null : json.decode(r.body);
    if (r.statusCode >= 200 && r.statusCode < 300) return d;
    throw (d is Map ? (d['error'] ?? d['message'])?.toString() : null) ?? r.body;
  }

  void _err(Object e) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e'.replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
  }

  void _ok(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m), backgroundColor: ImKit.ok));
  }

  Future<void> _init() async {
    try {
      final res = await Future.wait([ModuleDocumentService().fetchRows(), AccountService().fetchRows(), loadActiveDimensions(), ArFilter.loadLookups()]);
      _glDocs = (res[0] as List<ModuleDocument>).where((d) => d.isDocType && d.sysModule == '01' && d.isActive).toList();
      _accounts = (res[1] as List<Account>).where((a) => a.isNormalAccount && a.isActive).toList();
      final dims = res[2] as (List<GlDimensionType>, Map<String, List<GlDimensionValue>>);
      _dimTypes = dims.$1;
      _dimValues = dims.$2;
    } catch (e) {
      _err(e);
    }
    await _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final q = _showDeleted ? '?status=Deleted' : '';
      final rows = await _api('GET', 'cm_bank_fx_revaluation$q');
      _rows = [for (final x in (rows as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
    } catch (e) {
      _err(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _open(int id) async {
    setState(() {
      _busy = true;
      _editing = false;
      _tab = 0;
    });
    kScrollTop();
    try {
      final d = await _api('GET', 'cm_bank_fx_revaluation/$id');
      if (mounted) setState(() => _sel = Map<String, dynamic>.from(d as Map));
    } catch (e) {
      _err(e);
    }
    if (mounted) setState(() => _busy = false);
  }

  // ── สร้าง / แก้ไข ──────────────────────────────────────────────────────────
  Future<void> _startEdit([Map<String, dynamic>? r]) async {
    final last = _rows.where((x) => x['status'] == 'Posted').firstOrNull ?? _rows.firstOrNull;
    final src = r ?? last;
    setState(() {
      _editing = true;
      _editId = r?['id'] as int?;
      _tab = 0;
      _preview = null;
      _date = r == null ? DateTime(DateTime.now().year, DateTime.now().month, 0) : parseLocalDate(r['revaluation_date']);
      _method = r == null ? (src?['method'] == 'REVERSING' ? 'REVERSING' : 'CARRY') : '${r['method'] ?? 'CARRY'}';
      _revDate = r?['reversal_date'] == null ? _date.add(const Duration(days: 1)) : parseLocalDate(r!['reversal_date']);
      _docId = src?['gl_doc_id'] as int?;
      _gainId = src?['fx_gain_account_id'] as int?;
      _lossId = src?['fx_loss_account_id'] as int?;
      _desc.text = r == null ? '' : '${r['description'] ?? ''}';
      for (var i = 1; i <= 5; i++) {
        _dims[i] = r?['dim${i}_id'] as int?;
      }
      for (final c in _rateCtrl.values) {
        c.dispose();
      }
      _rateCtrl.clear();
      if (r != null) {
        for (final l in (r['lines'] as List? ?? const [])) {
          _rateCtrl['${l['currency_code']}'] = TextEditingController(text: _rate.format(arNum(l['new_rate'])));
        }
      }
    });
    await _loadCurrencies();
  }

  Future<void> _loadCurrencies() async {
    setState(() => _busy = true);
    try {
      final l = await _api('GET', 'cm_bank_fx_revaluation/outstanding_currencies?as_of_date=${arYmd.format(_date)}');
      final list = [for (final x in (l as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
      for (final c in list) {
        final code = '${c['currency_code']}';
        _rateCtrl[code] ??= TextEditingController(text: arNum(c['default_rate']) > 0 ? _rate.format(arNum(c['default_rate'])) : '');
      }
      if (mounted) {
        setState(() {
          _curs = list;
          _preview = null;
        });
      }
    } catch (e) {
      _err(e);
    }
    if (mounted) setState(() => _busy = false);
  }

  Map<String, double> get _rates => {
        for (final c in _curs)
          if ((double.tryParse(_rateCtrl['${c['currency_code']}']?.text.replaceAll(',', '') ?? '') ?? 0) > 0)
            '${c['currency_code']}': double.parse(_rateCtrl['${c['currency_code']}']!.text.replaceAll(',', '')),
      };

  Future<void> _calc() async {
    final e = _isEnglish;
    if (_rates.isEmpty) return _err(e ? 'Enter the new rate for at least one currency' : 'กรุณาใส่อัตราใหม่อย่างน้อย 1 สกุล');
    setState(() => _busy = true);
    try {
      final d = await _api('POST', 'cm_bank_fx_revaluation/preview', {
        'revaluation_date': arYmd.format(_date),
        'rates': _rates,
        'fx_gain_account_id': _gainId,
        'fx_loss_account_id': _lossId,
        if (_editId != null) 'exclude_id': _editId,
      });
      if (mounted) setState(() => _preview = Map<String, dynamic>.from(d as Map));
    } catch (ex) {
      _err(ex);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _save() async {
    final e = _isEnglish;
    String? m;
    if (_docId == null) m = e ? 'Please select the GL document type' : 'กรุณาเลือกประเภทเอกสาร GL';
    if (_gainId == null || _lossId == null) m ??= e ? 'Please select the FX gain and loss accounts' : 'กรุณาเลือกบัญชีกำไรและขาดทุนจากอัตราแลกเปลี่ยน';
    if (_method == 'REVERSING' && (_revDate == null || !_revDate!.isAfter(_date))) {
      m ??= e ? 'The reversal date must be after the revaluation date' : 'วันที่กลับรายการต้องอยู่หลังวันที่ปรับมูลค่า';
    }
    if (m != null) return _err(m);
    setState(() => _busy = true);
    try {
      final body = {
        'revaluation_date': arYmd.format(_date),
        'method': _method,
        if (_method == 'REVERSING') 'reversal_date': arYmd.format(_revDate!),
        'gl_doc_id': _docId,
        'fx_gain_account_id': _gainId,
        'fx_loss_account_id': _lossId,
        'description': _desc.text.trim().isEmpty ? null : _desc.text.trim(),
        'rates': _rates,
        for (var i = 1; i <= 5; i++) 'dim${i}_id': _dims[i],
      };
      final d = _editId == null ? await _api('POST', 'cm_bank_fx_revaluation', body) : await _api('PUT', 'cm_bank_fx_revaluation/$_editId', body);
      _ok(e ? 'Draft saved' : 'บันทึกร่างแล้ว');
      await _load();
      await _open((d as Map)['id'] as int);
    } catch (ex) {
      _err(ex);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _act(int id, String method, String path, [Map<String, dynamic>? body, String? okMsg]) async {
    setState(() => _busy = true);
    try {
      final d = await _api(method, path, body);
      _ok(okMsg ?? (d is Map && d['message'] != null ? '${d['message']}' : (_isEnglish ? 'Done' : 'เรียบร้อย')));
      await _load();
      if (_rows.any((x) => x['id'] == id)) {
        await _open(id);
      } else if (mounted) {
        setState(() => _sel = null);
      }
    } catch (ex) {
      _err(ex);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<String?> _reason(String title, String msg, String label, {Color color = Colors.red}) =>
      showDocReasonDialog(context, isEnglish: _isEnglish, title: title, message: msg, confirmLabel: label, confirmColor: color);

  Future<void> _post(Map<String, dynamic> r) async {
    final e = _isEnglish;
    final rev = r['method'] == 'REVERSING';
    final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
              title: Text(e ? 'Post revaluation' : 'ผ่านรายการปรับมูลค่า'),
              content: Text(rev
                  ? (e
                      ? 'Post the GL entry on ${arDate(r['revaluation_date'])} and its automatic reversal on ${arDate(r['reversal_date'])}?'
                      : 'ผ่านรายการบัญชีวันที่ ${arDate(r['revaluation_date'])} และรายการกลับอัตโนมัติวันที่ ${arDate(r['reversal_date'])}?')
                  : (e ? 'Post this revaluation and create the GL entry?' : 'ผ่านรายการนี้และสร้างรายการบัญชี?')),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
                FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(e ? 'Post' : 'ผ่านรายการ')),
              ],
            ));
    if (ok == true) await _act(r['id'] as int, 'PUT', 'cm_bank_fx_revaluation/${r['id']}/post');
  }

  // ── ชื่อ / สถานะ ────────────────────────────────────────────────────────────
  String _status(String s, bool e) => e ? s : (const {'Draft': 'ร่าง', 'Posted': 'ผ่านรายการ', 'Voided': 'ยกเลิก', 'Deleted': 'ลบแล้ว'}[s] ?? s);
  Widget _statusChip(String s, bool e) => switch (s) {
        'Posted' => ImKit.chip(_status(s, e), ImKit.okSoft, ImKit.ok),
        'Draft' => ImKit.chip(_status(s, e), ImKit.goldSoft, ImKit.amber),
        _ => ImKit.chip(_status(s, e), ImKit.redSoft, ImKit.red),
      };
  String _methodName(String? m, bool e) => m == 'REVERSING' ? (e ? 'Auto-reversing' : 'กลับรายการอัตโนมัติ') : (e ? 'Carry forward' : 'ยกยอดต่อ');
  String _money(double v) => v < 0 ? '(${arMoney.format(-v)})' : arMoney.format(v);
  String _accName(Map<String, dynamic> l, bool e) =>
      '${l['bank_account_code'] ?? ''} ${e && '${l['bank_account_name_en'] ?? ''}'.isNotEmpty ? l['bank_account_name_en'] : (l['bank_account_name'] ?? '')}'.trim();

  // ── รายการซ้าย ──
  Widget _list(bool e) {
    final q = _search.text.trim().toLowerCase();
    final l = _rows.where((r) {
      if (_filter != 'all' && r['status'] != _filter) return false;
      return q.isEmpty || '${r['gl_doc_no'] ?? ''} ${r['description'] ?? ''} ${arDate(r['revaluation_date'])}'.toLowerCase().contains(q);
    }).toList();
    int n(String s) => _rows.where((r) => r['status'] == s).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ImMasterListHeader(
        searchCtrl: _search,
        hint: e ? 'Search GL no. / date / note' : 'ค้นหาเลขที่ / วันที่ / หมายเหตุ',
        onSearch: (_) => setState(() {}),
        filters: [
          ImMasterFilterChip(label: '${e ? 'All' : 'ทั้งหมด'} ${_rows.length}', on: _filter == 'all', onTap: () => setState(() => _filter = 'all')),
          for (final s in const ['Draft', 'Posted', 'Voided']) ImMasterFilterChip(label: '${_status(s, e)} ${n(s)}', on: _filter == s, onTap: () => setState(() => _filter = s)),
          ImMasterFilterChip(
              label: e ? 'Deleted' : 'ที่ลบแล้ว',
              on: _showDeleted,
              fg: ImKit.red,
              onTap: () {
                setState(() {
                  _showDeleted = !_showDeleted;
                  _sel = null;
                });
                _load();
              }),
        ],
        countText: e ? '${l.length} entries' : '${l.length} รายการ',
      ),
      Expanded(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(children: [
                if (_editing && _editId == null)
                  ImMasterListCard(code: e ? 'New (not saved)' : 'สร้างใหม่ (ยังไม่บันทึก)', name: arDmy.format(_date), selected: true, onTap: () {}),
                for (final r in l)
                  ImMasterListCard(
                    code: arDate(r['revaluation_date']),
                    chips: [_statusChip('${r['status']}', e)],
                    name: '${r['gl_doc_no'] ?? (e ? 'not posted' : 'ยังไม่ผ่านรายการ')} · ${_methodName('${r['method']}', e)}',
                    meta: TextSpan(
                        text:
                            '${r['line_count'] ?? 0} ${e ? 'acc.' : 'บัญชี'}${(r['currencies'] ?? '') == '' ? '' : ' · ${r['currencies']}'} · ${arNum(r['total_gain_loss']) >= 0 ? (e ? 'gain' : 'กำไร') : (e ? 'loss' : 'ขาดทุน')} ${_money(arNum(r['total_gain_loss']))}'),
                    selected: !(_editing && _editId == null) && _sel?['id'] == r['id'],
                    active: r['status'] != 'Voided' && r['status'] != 'Deleted',
                    onTap: () => _open(r['id'] as int),
                  ),
              ]),
      ),
    ]);
  }

  // ── ส่วนประกอบ ──
  List<ImKpi> _kpis(List<Map<String, dynamic>> lines, List<Map<String, dynamic>> skipped, bool e, {String? reverses}) {
    double sum(bool gain) => lines.fold(0.0, (s, l) => s + (gain == (arNum(l['fx_gain_loss']) > 0) ? arNum(l['fx_gain_loss']) : 0));
    final curs = <String, int>{};
    for (final l in lines) {
      curs['${l['currency_code']}'] = (curs['${l['currency_code']}'] ?? 0) + 1;
    }
    return [
      ImKpi(e ? 'Accounts revalued' : 'บัญชีที่ปรับมูลค่า', '${lines.length}', curs.entries.map((x) => '${x.key} ${x.value}').join(' · ')),
      ImKpi(e ? 'FX gain' : 'กำไรจากอัตราแลกเปลี่ยน', arMoney.format(sum(true)), reverses == null ? (e ? 'unrealised' : 'ยังไม่เกิดขึ้นจริง') : '${e ? 'reverses' : 'กลับรายการ'} $reverses'),
      ImKpi(e ? 'FX loss' : 'ขาดทุนจากอัตราแลกเปลี่ยน', _money(sum(false)), e ? 'unrealised' : 'ยังไม่เกิดขึ้นจริง', warn: sum(false) < 0),
      ImKpi(e ? 'Cannot revalue' : 'บัญชีที่ปรับไม่ได้', '${skipped.length}',
          skipped.isEmpty ? (e ? 'none' : 'ไม่มี') : (e ? 'no GL account / no rate' : 'ไม่ผูกบัญชี GL / ไม่มีอัตรา'),
          warn: skipped.isNotEmpty),
    ];
  }

  Widget _tabs(List<String> labels) => Wrap(spacing: 6, runSpacing: 6, children: [
        for (var i = 0; i < labels.length; i++)
          InkWell(
            onTap: () => setState(() => _tab = i),
            borderRadius: BorderRadius.circular(999),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 5),
              decoration: BoxDecoration(
                  color: _tab == i ? kTheme.soft : Colors.white,
                  border: Border.all(color: _tab == i ? Color.lerp(kTheme.soft, kInk, 0.3)! : ImKit.line),
                  borderRadius: BorderRadius.circular(999)),
              child: Text(labels[i], style: TextStyle(fontSize: 12.5, color: _tab == i ? kInk : ImKit.ink2, fontWeight: _tab == i ? FontWeight.w600 : null)),
            ),
          ),
      ]);

  Widget _linesTable(List<Map<String, dynamic>> lines, List<Map<String, dynamic>> skipped, bool e) {
    final base = ArFilter.baseCurrency;
    return kTable([
      KCol(e ? 'Account' : 'บัญชี', 7),
      KCol(e ? 'Cur.' : 'สกุล', 2),
      KCol(e ? 'Balance (FC)' : 'ยอดคงเหลือ (FC)', 3, num: true),
      KCol('${e ? 'Book' : 'ยอดตามบัญชี'} ($base)', 3, num: true),
      KCol(e ? 'New rate' : 'อัตราใหม่', 3, num: true),
      KCol('${e ? 'New' : 'ยอดใหม่'} ($base)', 3, num: true),
      KCol(e ? 'Gain/(loss)' : 'กำไร/(ขาดทุน)', 3, num: true),
    ], [
      for (final l in lines)
        [
          kCell(_accName(l, e), bold: true),
          kCell('${l['currency_code']}'),
          kCell(arMoney.format(arNum(l['balance_fc'])), mono: true),
          kCell(arMoney.format(arNum(l['balance_lc_book'])), mono: true),
          kCell(_rate.format(arNum(l['new_rate'])), mono: true),
          kCell(arMoney.format(arNum(l['balance_lc_new'])), mono: true),
          kCell(_money(arNum(l['fx_gain_loss'])), mono: true, color: arNum(l['fx_gain_loss']) < 0 ? ImKit.red : ImKit.ok),
        ],
      for (final s in skipped)
        [
          kCell(_accName(s, e), color: ImKit.ink3),
          kCell('${s['currency_code']}', color: ImKit.ink3),
          kCell(arMoney.format(arNum(s['balance_fc'])), mono: true, color: ImKit.ink3),
          kCell(arMoney.format(arNum(s['balance_lc_book'])), mono: true, color: ImKit.ink3),
          kCell(''),
          kCell(''),
          kCell(s['reason'] == 'NO_GL' ? (e ? 'No GL account - skipped' : 'ไม่ผูกบัญชี GL - ไม่ปรับ') : (e ? 'No rate - skipped' : 'ไม่มีอัตรา - ไม่ปรับ'), color: ImKit.red),
        ],
    ], rowColors: [for (final _ in lines) null, for (final _ in skipped) const Color(0xFFFAFAFA)], minWidth: 900, empty: e ? 'No accounts' : 'ไม่มีบัญชี');
  }

  Widget _rateCard(bool e) => kCard(
        title: e ? 'Rates as of the revaluation date' : 'อัตราแลกเปลี่ยน ณ วันที่ปรับมูลค่า',
        count: e ? 'Default from currency master, editable' : 'ค่าเริ่มต้นจากข้อมูลสกุลเงิน แก้ได้',
        child: _curs.isEmpty
            ? kNote(e ? 'No foreign currency balances as of this date' : 'ไม่มียอดคงเหลือสกุลเงินต่างประเทศ ณ วันที่นี้')
            : Wrap(spacing: 10, runSpacing: 10, children: [
                for (final c in _curs)
                  SizedBox(
                    width: 200,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${c['currency_code']}  ${e ? (c['currency_name_en'] ?? '') : (c['currency_name_th'] ?? '')}', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                      const SizedBox(height: 4),
                      TextField(
                        controller: _rateCtrl['${c['currency_code']}'],
                        textAlign: TextAlign.right,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        style: const TextStyle(fontSize: 13),
                        onChanged: (_) => setState(() => _preview = null),
                        decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 9)),
                      ),
                      Text(
                          c['last_rate'] == null
                              ? (e ? 'no previous revaluation' : 'ยังไม่เคยปรับมูลค่า')
                              : '${e ? 'previous' : 'ครั้งก่อน'} ${_rate.format(arNum(c['last_rate']))} (${arDate(c['last_date'])})',
                          style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
                    ]),
                  ),
              ]),
      );

  Widget _accField(String label, int? id, ValueChanged<int?> onPick) {
    final a = _accounts.where((x) => x.id == id).firstOrNull;
    final e = _isEnglish;
    return InkWell(
      onTap: () async {
        final p = await showGlLineAccountPicker(context, _accounts);
        if (p != null) onPick(p.id);
      },
      child: InputDecorator(
        decoration: kDec(label, suffixIcon: const Icon(Icons.search, size: 18)),
        child: Text(a == null ? '' : '${a.accountCode} ${e && a.accountNameEng.isNotEmpty ? a.accountNameEng : a.accountNameThai}',
            overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
      ),
    );
  }

  Widget _editPage(bool e) {
    final p = _preview;
    final lines = [for (final x in (p?['lines'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
    final skipped = [for (final x in (p?['skipped'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
    return kPage(
      header: kHeaderBar(
        code: _editId == null ? null : '#$_editId',
        title: _editId == null ? (e ? 'New revaluation' : 'สร้างรายการปรับมูลค่าใหม่') : (e ? 'Edit revaluation' : 'แก้ไขรายการปรับมูลค่า'),
        badges: [kEditingBadge()],
        acts: [
          DocBarAction(e ? 'Cancel' : 'ยกเลิก', () {
            setState(() => _editing = false);
            if (_editId != null) _open(_editId!);
          }, fg: kInk),
          DocBarAction(e ? 'Calculate' : 'คำนวณ', _busy ? null : _calc, fg: Colors.white, bg: kInk),
          DocBarAction(e ? 'Save draft' : 'บันทึกร่าง', _busy || p == null || lines.isEmpty ? null : _save,
              fg: const Color(0xFF0B3A2A), bg: ImKit.gold, primary: true, tooltip: p == null ? (e ? 'Calculate first' : 'กดคำนวณก่อน') : null),
        ],
        busy: _busy,
      ),
      top: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        kCard(
          title: e ? 'Revaluation' : 'การปรับมูลค่า',
          child: kGroups([
            kGroup(1, e ? 'Date and method' : 'วันที่และวิธี', ImKit.gDoc, [
              kRow([
                kDate(e ? 'Revaluation date *' : 'วันที่ปรับมูลค่า *', _date, (d) {
                  if (d == null) return;
                  setState(() {
                    _date = d;
                    if (_revDate == null || !_revDate!.isAfter(d)) _revDate = d.add(const Duration(days: 1));
                  });
                  _loadCurrencies();
                }),
                kDd<String>(e ? 'Method' : 'วิธี', _method, [
                  DropdownMenuItem(value: 'CARRY', child: Text(_methodName('CARRY', e))),
                  DropdownMenuItem(value: 'REVERSING', child: Text(_methodName('REVERSING', e))),
                ], (v) => setState(() => _method = v ?? _method), auto: false),
              ]),
              if (_method == 'REVERSING') kDate(e ? 'Reversal date *' : 'วันที่กลับรายการ *', _revDate, (d) => setState(() => _revDate = d)),
              kNote(_method == 'REVERSING'
                  ? (e ? 'The GL entry is reversed automatically on the reversal date; the next revaluation starts from the book amount again.' : 'ระบบลงรายการกลับให้อัตโนมัติในวันที่กลับรายการ ครั้งถัดไปคิดจากยอดตามบัญชีเดิม')
                  : (e ? 'The next revaluation starts from the amount after this one.' : 'ครั้งถัดไปเริ่มคิดจากยอดหลังปรับครั้งนี้')),
              kTxt(e ? 'Description' : 'คำอธิบาย', _desc),
            ]),
            kGroup(2, e ? 'Posting' : 'การผ่านรายการ', ImKit.gFin, [
              kDd<int?>(e ? 'GL document type *' : 'ประเภทเอกสาร GL *', _docId, [
                for (final d in _glDocs) DropdownMenuItem<int?>(value: d.id, child: Text('${d.docCode} ${e && d.docNameEng.isNotEmpty ? d.docNameEng : d.docNameThai}', overflow: TextOverflow.ellipsis)),
              ], (v) => setState(() => _docId = v), auto: false),
              _accField(e ? 'FX gain account *' : 'บัญชีกำไรจากอัตราแลกเปลี่ยน *', _gainId, (v) => setState(() {
                    _gainId = v;
                    _preview = null;
                  })),
              _accField(e ? 'FX loss account *' : 'บัญชีขาดทุนจากอัตราแลกเปลี่ยน *', _lossId, (v) => setState(() {
                    _lossId = v;
                    _preview = null;
                  })),
              if (_dimTypes.isNotEmpty)
                GlHeaderDimsRow(dimTypes: _dimTypes, dimValues: _dimValues, selections: _dims, onChanged: (slot, id) => setState(() => _dims[slot] = id)),
            ]),
          ]),
        ),
        const SizedBox(height: 12),
        _rateCard(e),
        if (p != null) ...[
          const SizedBox(height: 12),
          kKpis(_kpis(lines, skipped, e, reverses: _method == 'REVERSING' && _revDate != null ? arDmy.format(_revDate!) : null)),
        ],
      ]),
      sections: p == null
          ? const []
          : [
              (0, '', Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _tabs(['${e ? 'Accounts' : 'รายบัญชี'} ${lines.length}', e ? 'Journal (preview)' : 'รายการบัญชี (ตัวอย่าง)']),
                const SizedBox(height: 10),
                _tab == 0
                    ? kCard(title: e ? 'Accounts' : 'รายบัญชี', padding: EdgeInsets.zero, child: _linesTable(lines, skipped, e))
                    : kCard(
                        title: e ? 'Journal' : 'รายการบัญชี',
                        child: GlJournalPreview(
                            lines: GlJournalLine.listFromJson(p['journal']),
                            isEnglish: e,
                            note: e ? 'The JV number is issued when posting' : 'เลขที่ JV จะออกตอนผ่านรายการ')),
              ])),
            ],
    );
  }

  Widget _viewPage(bool e, Map<String, dynamic> r) {
    final perm = MenuScope.of(context);
    final canEdit = perm?.canEdit ?? true;
    final canDelete = perm?.canDelete ?? true;
    final actions = DocActions.fromJson(r);
    final st = '${r['status']}';
    final id = r['id'] as int;
    DocBarAction lock(DocBlock? b, String label, VoidCallback f, {Color? fg, Color bg = Colors.white, bool primary = false}) =>
        DocBarAction(label, b == null && !_busy ? f : null, fg: fg ?? kInk, bg: bg, primary: primary, tooltip: b?.text(e));
    final acts = <DocBarAction>[
      if (st == 'Draft' && canDelete)
        lock(actions.deleteBlock, e ? 'Delete draft' : 'ลบร่าง', () async {
          final why = await _reason(e ? 'Delete draft' : 'ลบร่าง', e ? 'Kept as Deleted for audit.' : 'ระบบเก็บไว้ด้วยสถานะ "ลบแล้ว" เพื่อตรวจสอบ', e ? 'Delete' : 'ลบ');
          if (why != null) await _act(id, 'DELETE', 'cm_bank_fx_revaluation/$id', {'reason': why});
        }, fg: ImKit.red),
      if (st == 'Posted' && canDelete)
        lock(actions.voidBlock, e ? 'Void' : 'ยกเลิก', () async {
          final why = await _reason(e ? 'Void revaluation' : 'ยกเลิกรายการปรับมูลค่า',
              e ? 'Reversing GL entries are posted today. Use when it cannot be reversed to draft.' : 'ลงรายการบัญชีกลับในวันนี้ ใช้เมื่อถอยเป็นร่างไม่ได้', e ? 'Void' : 'ยืนยันยกเลิก');
          if (why != null) await _act(id, 'PUT', 'cm_bank_fx_revaluation/$id/void', {'reason': why});
        }, fg: ImKit.red),
      DocBarAction(e ? 'Close' : 'ปิด', () => setState(() => _sel = null), fg: kInk),
      if (st == 'Draft' && canEdit) lock(null, e ? 'Edit' : 'แก้ไข', () => _startEdit(r)),
      if (st == 'Draft' && canEdit) lock(null, e ? 'Post GL' : 'ผ่านรายการ GL', () => _post(r), fg: const Color(0xFF0B3A2A), bg: ImKit.gold, primary: true),
      if (st == 'Posted' && canEdit)
        lock(actions.reverseBlock, e ? 'Reverse to draft' : 'ถอยเป็นร่าง', () async {
          final why = await _reason(e ? 'Reverse to draft' : 'ถอยเป็นร่าง',
              e ? 'GL entries are removed; post again to reuse the same GL numbers.' : 'รายการบัญชีจะถูกลบ โพสต์ใหม่ได้ด้วยเลขที่เดิม', e ? 'Reverse' : 'ถอยเป็นร่าง',
              color: Colors.orange.shade800);
          if (why != null) await _act(id, 'PUT', 'cm_bank_fx_revaluation/$id/reverse', {'reason': why});
        }, fg: Colors.white, bg: kInk, primary: true),
    ];
    final lines = [for (final x in (r['lines'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
    final skipped = [for (final x in (r['skipped'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
    final rev = r['method'] == 'REVERSING';
    final gain = '${r['fx_gain_account_code'] ?? ''} ${r['fx_gain_account_name'] ?? ''}'.trim();
    final loss = '${r['fx_loss_account_code'] ?? ''} ${r['fx_loss_account_name'] ?? ''}'.trim();
    return kPage(
      header: kHeaderBar(
        code: '${r['gl_doc_no'] ?? '#$id'}',
        title: '${e ? 'Revaluation as of' : 'ปรับมูลค่า ณ'} ${arDate(r['revaluation_date'])} · ${_methodName('${r['method']}', e)}',
        badges: [
          _statusChip(st, e),
          if (r['auto_reversal_doc_no'] != null)
            Text('${e ? 'reversal' : 'รายการกลับ'} ${r['auto_reversal_doc_no']}', style: const TextStyle(color: Colors.white, fontSize: 12)),
        ],
        acts: acts,
        busy: _busy,
      ),
      top: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        kKpis(_kpis(lines, skipped, e, reverses: rev ? arDate(r['reversal_date']) : null)),
        const SizedBox(height: 8),
        kNote([
          '${e ? 'GL doc' : 'เอกสาร GL'}: ${r['gl_doc_code'] ?? '-'}',
          '${e ? 'Gain' : 'บัญชีกำไร'}: ${gain.isEmpty ? '-' : gain}',
          '${e ? 'Loss' : 'บัญชีขาดทุน'}: ${loss.isEmpty ? '-' : loss}',
          if ('${r['description'] ?? ''}'.isNotEmpty) '${r['description']}',
          if ('${r['void_reason'] ?? ''}'.isNotEmpty) '${e ? 'Void reason' : 'เหตุผลการยกเลิก'}: ${r['void_reason']}',
        ].join('  ·  ')),
        const SizedBox(height: 12),
        _tabs(['${e ? 'Accounts' : 'รายบัญชี'} ${lines.length}', e ? 'Journal' : 'รายการบัญชี', '${e ? 'History' : 'ประวัติ'} ${actions.history.length}']),
      ]),
      sections: [
        (0, '', switch (_tab) {
          0 => kCard(title: e ? 'Accounts' : 'รายบัญชี', padding: EdgeInsets.zero, child: _linesTable(lines, skipped, e)),
          1 => kCard(
              title: e ? 'Journal' : 'รายการบัญชี',
              child: GlJournalPreview(
                  lines: GlJournalLine.listFromJson(r['journal']),
                  isEnglish: e,
                  posted: r['gl_entry_id'] != null,
                  note: rev ? (e ? 'Reversed automatically on ${arDate(r['reversal_date'])}' : 'กลับรายการอัตโนมัติวันที่ ${arDate(r['reversal_date'])}') : null)),
          _ => kCard(
              title: e ? 'Reverse / void history' : 'ประวัติการถอย/ยกเลิก',
              child: DocReverseHistoryPanel(history: actions.history, isDeleted: st == 'Deleted', isEnglish: e, margin: EdgeInsets.zero)),
        }),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    _isEnglish = context.watch<LanguageProvider>().isEnglish;
    final e = _isEnglish;
    final canCreate = MenuScope.of(context)?.canCreate ?? true;
    return ImMasterShell(
      isEnglish: e,
      initialListWidth: 300,
      barActions: [
        IconButton(icon: const Icon(Icons.refresh), tooltip: e ? 'Refresh' : 'รีเฟรช', onPressed: _busy ? null : _load),
        if (canCreate) ImKit.barButton(context, e ? 'New revaluation' : 'ปรับมูลค่าใหม่', Icons.add, () => _startEdit(), primary: true),
      ],
      list: _list(e),
      detail: _editing
          ? _editPage(e)
          : _sel == null
              ? kPlaceholder(Icons.currency_exchange, e ? 'Select a revaluation or press "New revaluation"' : 'เลือกรายการ หรือกด "ปรับมูลค่าใหม่"')
              : _viewPage(e, _sel!),
    );
  }
}

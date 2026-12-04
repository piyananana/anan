// lib/cm/screens/cm_bank_opening_balance_screen.dart — ยอดยกมาธนาคาร แบบ B ของ IM (user 2026-12-02, project_cm_redesign_parts ส่วนที่ 3)
//   ซ้าย: ทุกบัญชี (ธนาคาร + เงินสดย่อย) กรอง มียอดยกมา / ยังไม่มี / ไม่ตรง GL
//   ขวา: ตัวเลขสรุป (ยอดยกมา, ยอด GL ณ วันเดียวกัน, ผลต่าง, รายการก่อนวันยกมา) + ฟอร์ม + รายการที่ลงวันที่ก่อน/ตรงวันยกมา + ประวัติ
//   ยอดยกมา = ยอดคงเหลือ ณ สิ้นวันที่ (รวมรายการของวันนั้นแล้ว) — ยอดคงเหลือฝั่ง CM นับเฉพาะรายการหลังวันยกมา (utils/cmBankBalance.js)
//   แก้/ลบต้องมีเหตุผล เก็บประวัติที่ cm_bank_opening_balance_log (ไม่มีนำเข้าจาก Excel — user 2026-12-02 ข้อ 15)
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:anan/config/api_http.dart' as http;
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../cd/services/cd_currency_service.dart';
import '../../config/app_config.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../../sa/widgets/sa_document_reverse_widgets.dart';
import '../../utils/date_utils.dart';

final _money = NumberFormat('#,##0.00', 'en_US');
final _dmy = DateFormat('dd/MM/yyyy');
final _dmyHm = DateFormat('dd/MM/yyyy HH:mm');
double _num(dynamic v) => v is num ? v.toDouble() : (double.tryParse(v?.toString().replaceAll(',', '') ?? '') ?? 0);

class CmBankOpeningBalanceScreen extends StatefulWidget {
  const CmBankOpeningBalanceScreen({super.key});
  @override
  State<CmBankOpeningBalanceScreen> createState() => _State();
}

enum _Mode { none, view, edit }

class _State extends State<CmBankOpeningBalanceScreen> with AutomaticKeepAliveClientMixin, ImMasterKit {
  @override
  bool get wantKeepAlive => true;
  bool _isEnglish = false;
  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => _mode != _Mode.edit;

  final _search = TextEditingController();
  String _filter = ''; // '' / HAS / NONE / GL
  List<Map<String, dynamic>> _all = [];
  bool _loading = false;

  _Mode _mode = _Mode.none;
  Map<String, dynamic>? _sel;
  List<Map<String, dynamic>> _before = [];
  List<Map<String, dynamic>> _history = [];
  bool _busy = false;
  DateTime? _fDate;
  final _balCtrl = TextEditingController();
  final _fcCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  String _snapshot = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_search, _balCtrl, _fcCtrl, _notesCtrl]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<dynamic> _api(String method, String path, [Map<String, dynamic>? body]) async {
    final h = {...await AuthService().getAuthHeader(), 'Content-Type': 'application/json'};
    final uri = Uri.parse('${AppConfig.apiCm}/$path');
    final b = body == null ? null : json.encode(body);
    final r = switch (method) {
      'PUT' => await http.put(uri, headers: h, body: b),
      'DELETE' => await http.delete(uri, headers: h, body: b),
      _ => await http.get(uri, headers: h),
    };
    final d = r.body.isEmpty ? null : json.decode(r.body);
    if (r.statusCode >= 200 && r.statusCode < 300) return d;
    throw (d is Map ? d['error']?.toString() : null) ?? r.body;
  }

  void _err(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m.replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
  }

  void _ok(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m), backgroundColor: Colors.green.shade700));
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final rows = await _api('GET', 'cm_bank_opening_balance');
      if (mounted) setState(() => _all = [for (final x in (rows as List? ?? const [])) Map<String, dynamic>.from(x as Map)]);
    } catch (ex) {
      _err('$ex');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _open(int accountId) async {
    final r = _all.where((x) => x['bank_account_id'] == accountId).firstOrNull;
    if (r == null) return;
    setState(() {
      _sel = r;
      _mode = r['has_opening'] == true ? _Mode.view : _Mode.edit;
      _before = [];
      _history = [];
    });
    _apply(r);
    try {
      final d = await _api('GET', 'cm_bank_opening_balance/$accountId/detail');
      if (!mounted || _sel?['bank_account_id'] != accountId) return;
      setState(() {
        _before = [for (final x in ((d as Map)['items_before'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        _history = [for (final x in (d['history'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
      });
    } catch (ex) {
      _err('$ex');
    }
  }

  bool _isBase(Map<String, dynamic>? r) => (r?['currency_code'] ?? CurrencyService.baseCode) == CurrencyService.baseCode;
  bool _glMismatch(Map<String, dynamic> r) => r['has_opening'] == true && r['gl_difference'] != null && _num(r['gl_difference']).abs() >= 0.005;

  void _apply(Map<String, dynamic>? r) {
    final has = r?['has_opening'] == true;
    _fDate = has ? parseLocalDateNullable(r!['as_of_date']) : null;
    _balCtrl.text = has ? _money.format(_num(r!['opening_balance'])) : '';
    _fcCtrl.text = has ? _money.format(_num(r!['opening_balance_fc'] ?? r['opening_balance'])) : '';
    _notesCtrl.text = has ? '${r!['notes'] ?? ''}' : '';
    _snapshot = _fp();
  }

  String _fp() => [_fDate, _balCtrl.text, _fcCtrl.text, _notesCtrl.text].join('|');
  bool get _dirty => _mode == _Mode.edit && _fp() != _snapshot;
  Future<bool> _leave() async => !_dirty || await confirmDiscardChanges(context, _isEnglish);

  Future<void> _onTap(Map<String, dynamic> r) async {
    if (_sel?['bank_account_id'] == r['bank_account_id'] && _mode == _Mode.view) return;
    if (!await _leave()) return;
    _open(r['bank_account_id'] as int);
  }

  Future<void> _onCancel() async {
    if (!await _leave()) return;
    if (_sel?['has_opening'] == true) {
      setState(() => _mode = _Mode.view);
      _apply(_sel);
    } else {
      setState(() {
        _sel = null;
        _mode = _Mode.none;
      });
    }
  }

  Future<void> _onClose() async {
    if (!await _leave()) return;
    setState(() {
      _sel = null;
      _mode = _Mode.none;
    });
  }

  Future<void> _save() async {
    final e = _isEnglish;
    final r = _sel;
    if (r == null) return;
    if (_fDate == null) return _err(e ? 'Please enter the opening date' : 'กรุณาระบุวันที่ยอดยกมา');
    if (_balCtrl.text.trim().isEmpty) return _err(e ? 'Please enter the balance' : 'กรุณาระบุยอดยกมา');
    if (!_isBase(r) && _fcCtrl.text.trim().isEmpty) {
      return _err(e ? 'Please enter the balance in ${r['currency_code']}' : 'กรุณาระบุยอดเป็นสกุลเงิน ${r['currency_code']}');
    }
    String? reason;
    if (r['has_opening'] == true) {
      reason = await showDocReasonDialog(context,
          isEnglish: e,
          title: e ? 'Edit opening balance' : 'แก้ไขยอดยกมา',
          message: e
              ? 'Changing the opening balance changes every CM balance of ${r['bank_account_code']}. Enter the reason.'
              : 'การแก้ยอดยกมามีผลกับยอดคงเหลือ CM ทุกรายงานของ ${r['bank_account_code']} กรุณาระบุเหตุผล',
          confirmLabel: e ? 'Save' : 'บันทึก',
          confirmColor: Colors.orange);
      if (reason == null) return;
    }
    setState(() => _busy = true);
    try {
      await _api('PUT', 'cm_bank_opening_balance', {
        'bank_account_id': r['bank_account_id'],
        'as_of_date': formatLocalDate(_fDate!),
        'opening_balance': _num(_balCtrl.text),
        'opening_balance_fc': _isBase(r) ? _num(_balCtrl.text) : _num(_fcCtrl.text),
        'notes': _notesCtrl.text.trim().isEmpty ? null : _notesCtrl.text.trim(),
        if (reason != null) 'reason': reason,
      });
      _ok(e ? 'Opening balance saved' : 'บันทึกยอดยกมาแล้ว');
      _snapshot = _fp();
      await _load();
      await _open(r['bank_account_id'] as int);
    } catch (ex) {
      _err('$ex');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _delete() async {
    final e = _isEnglish;
    final r = _sel;
    if (r == null) return;
    final reason = await showDocReasonDialog(context,
        isEnglish: e,
        title: e ? 'Delete opening balance' : 'ลบยอดยกมา',
        message: e
            ? 'Delete the opening balance of ${r['bank_account_code']}? CM balances will be computed from all transactions.'
            : 'ลบยอดยกมาของ ${r['bank_account_code']}? ยอดคงเหลือ CM จะคิดจากรายการทั้งหมดแทน',
        confirmLabel: e ? 'Delete' : 'ลบ',
        confirmColor: Colors.red);
    if (reason == null) return;
    setState(() => _busy = true);
    try {
      await _api('DELETE', 'cm_bank_opening_balance/${r['bank_account_id']}', {'reason': reason});
      _ok(e ? 'Deleted' : 'ลบแล้ว');
      await _load();
      await _open(r['bank_account_id'] as int);
    } catch (ex) {
      _err('$ex');
    }
    if (mounted) setState(() => _busy = false);
  }

  // ─── รายการซ้าย ─────────────────────────────────────────────────────────────
  String _name(Map<String, dynamic> r, bool e) =>
      e && '${r['bank_account_name_en'] ?? ''}'.isNotEmpty ? '${r['bank_account_name_en']}' : '${r['bank_account_name'] ?? ''}';

  bool _match(Map<String, dynamic> r) {
    switch (_filter) {
      case 'HAS':
        if (r['has_opening'] != true) return false;
      case 'NONE':
        if (r['has_opening'] == true) return false;
      case 'GL':
        if (!_glMismatch(r)) return false;
    }
    final q = _search.text.trim().toLowerCase();
    return q.isEmpty || '${r['bank_account_code']} ${r['bank_account_name']} ${r['bank_account_name_en'] ?? ''} ${r['bank_short_name'] ?? ''}'.toLowerCase().contains(q);
  }

  Widget _stateChip(Map<String, dynamic> r, bool e) {
    if (r['has_opening'] != true) return ImKit.chip(e ? 'None' : 'ยังไม่มี', ImKit.ro, ImKit.ink2);
    if (r['gl_balance'] == null) return ImKit.chip(e ? 'No GL account' : 'ไม่ผูก GL', ImKit.ro, ImKit.ink2);
    return _glMismatch(r) ? ImKit.chip(e ? 'Differs from GL' : 'ไม่ตรง GL', ImKit.redSoft, ImKit.red) : ImKit.chip(e ? 'Matches GL' : 'ตรง GL', ImKit.okSoft, ImKit.ok);
  }

  Widget _list(bool e) {
    final shown = _all.where(_match).toList();
    final has = _all.where((r) => r['has_opening'] == true).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ImMasterListHeader(
        searchCtrl: _search,
        hint: e ? 'Search account' : 'ค้นหาบัญชี',
        onSearch: (_) => setState(() {}),
        countText: _loading ? (e ? 'Loading...' : 'กำลังโหลด...') : (e ? '${shown.length} account(s)' : '${shown.length} บัญชี'),
        filters: [
          ImMasterFilterChip(label: '${e ? 'All' : 'ทั้งหมด'} ${_all.length}', on: _filter.isEmpty, onTap: () => setState(() => _filter = '')),
          ImMasterFilterChip(label: '${e ? 'Has opening' : 'มียอดยกมา'} $has', on: _filter == 'HAS', onTap: () => setState(() => _filter = _filter == 'HAS' ? '' : 'HAS')),
          ImMasterFilterChip(label: '${e ? 'None yet' : 'ยังไม่มี'} ${_all.length - has}', on: _filter == 'NONE', onTap: () => setState(() => _filter = _filter == 'NONE' ? '' : 'NONE')),
          ImMasterFilterChip(label: '${e ? 'Differs from GL' : 'ไม่ตรง GL'} ${_all.where(_glMismatch).length}', on: _filter == 'GL', onTap: () => setState(() => _filter = _filter == 'GL' ? '' : 'GL')),
        ],
      ),
      Expanded(
        child: _loading && _all.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : shown.isEmpty
                ? Padding(padding: const EdgeInsets.all(16), child: Center(child: Text(e ? 'No accounts' : 'ไม่มีบัญชี', style: const TextStyle(color: ImKit.ink2))))
                : ListView.builder(
                    padding: const EdgeInsets.only(top: 2, bottom: 12),
                    itemCount: shown.length,
                    itemBuilder: (_, i) {
                      final r = shown[i];
                      final has = r['has_opening'] == true;
                      return ImMasterListCard(
                        code: '${r['bank_account_code'] ?? ''}',
                        chips: [
                          _stateChip(r, e),
                          if (r['cm_type'] == 'PETTY_CASH') ImKit.chip(e ? 'Petty cash' : 'เงินสดย่อย', ImKit.purSoft, ImKit.pur),
                        ],
                        name: '${r['bank_short_name'] ?? ''} ${_name(r, e)}'.trim(),
                        meta: TextSpan(
                            text: has
                                ? '${_dmy.format(parseLocalDate(r['as_of_date']))} · ${_money.format(_num(r['opening_balance']))}${_isBase(r) ? '' : ' (${_money.format(_num(r['opening_balance_fc']))} ${r['currency_code']})'}'
                                : (e ? 'No opening balance' : 'ยังไม่มียอดยกมา')),
                        selected: _sel?['bank_account_id'] == r['bank_account_id'],
                        active: r['is_active'] != false,
                        onTap: () => _onTap(r),
                      );
                    },
                  ),
      ),
    ]);
  }

  // ─── รายละเอียด ─────────────────────────────────────────────────────────────
  Widget _kpis(bool e) {
    final r = _sel!;
    if (r['has_opening'] != true) return const SizedBox.shrink();
    final diff = r['gl_difference'] == null ? null : _num(r['gl_difference']);
    final glName = e && '${r['gl_account_name_en'] ?? ''}'.isNotEmpty ? r['gl_account_name_en'] : r['gl_account_name'];
    final date = _dmy.format(parseLocalDate(r['as_of_date']));
    final nBefore = (r['items_before_count'] as num?)?.toInt() ?? 0;
    return kKpis([
      ImKpi(e ? 'Opening (CM)' : 'ยอดยกมา (CM)', _money.format(_num(r['opening_balance'])), '${e ? 'as of' : 'ณ'} $date'),
      ImKpi(e ? 'GL on the same date' : 'ยอด GL ณ วันเดียวกัน', r['gl_balance'] == null ? '-' : _money.format(_num(r['gl_balance'])),
          r['gl_account_code'] == null ? (e ? 'no GL account linked' : 'ยังไม่ผูกบัญชี GL') : '${r['gl_account_code']} ${glName ?? ''}'),
      ImKpi(e ? 'Difference' : 'ผลต่าง', diff == null ? '-' : _money.format(diff.abs()),
          diff == null || diff.abs() < 0.005 ? (e ? 'matches GL' : 'ตรงกับ GL') : (diff < 0 ? (e ? 'CM lower than GL' : 'CM น้อยกว่า GL') : (e ? 'CM higher than GL' : 'CM มากกว่า GL')),
          warn: diff != null && diff.abs() >= 0.005),
      ImKpi(e ? 'Items before opening' : 'รายการก่อนวันยกมา', '$nBefore', e ? 'not counted in CM balance' : 'ไม่ถูกนับในยอด CM', warn: nBefore > 0),
    ]);
  }

  Widget _form(bool e) {
    final r = _sel!;
    final ro = kitReadOnly;
    final base = _isBase(r);
    return kCard(
      title: e ? 'Opening balance' : 'ยอดยกมา',
      count: e ? 'Balance at the end of the date (that day\'s items included)' : 'ยอดคงเหลือ ณ สิ้นวันที่ (รวมรายการของวันนั้นแล้ว)',
      child: kGroups([
        kGroup(1, e ? 'Balance' : 'ยอดเงิน', ImKit.gFin, [
          kRow([
            kDate(e ? 'As of date *' : 'ณ วันที่ *', _fDate, ro ? null : (d) => setState(() => _fDate = d)),
            kTxt('${e ? 'Amount' : 'ยอด'} (${CurrencyService.baseCode}) *', _balCtrl, numeric: true),
          ]),
          if (!base) kTxt('${e ? 'Amount' : 'ยอด'} (${r['currency_code']}) *', _fcCtrl, numeric: true),
          kTxt(e ? 'Note' : 'หมายเหตุ', _notesCtrl),
          if (!base)
            kNote(e ? 'Foreign currency revaluation starts from the ${r['currency_code']} amount' : 'การปรับมูลค่าอัตราแลกเปลี่ยนเริ่มจากยอด ${r['currency_code']}'),
        ]),
      ]),
    );
  }

  Widget _beforeCard(bool e) => kCard(
        title: e ? 'Items dated on or before the opening date' : 'รายการที่ลงวันที่ก่อนหรือตรงวันยกมา',
        count: e ? 'CM balance = opening + items after the opening date only' : 'ยอดคงเหลือคิดจากยอดยกมา + รายการหลังวันยกมาเท่านั้น',
        padding: EdgeInsets.zero,
        child: kTable(
          [
            KCol(e ? 'Date' : 'วันที่', 10),
            KCol(e ? 'Doc no.' : 'เลขที่', 16),
            KCol(e ? 'Source' : 'ที่มา', 7),
            KCol(e ? 'Name' : 'ชื่อ', 18),
            KCol(e ? 'In' : 'รับ', 11, num: true),
            KCol(e ? 'Out' : 'จ่าย', 11, num: true),
          ],
          [
            for (final x in _before)
              [
                kCell(_dmy.format(parseLocalDate(x['date']))),
                kCell('${x['doc_no'] ?? ''}${'${x['check_no'] ?? ''}'.isNotEmpty ? ' / ${x['check_no']}' : ''}'),
                kCell('${x['source_type'] ?? ''}'.isEmpty ? '' : '${x['source_type']}'.substring(0, 2)),
                kCell('${x['party_name'] ?? ''}'),
                kCell(_num(x['amount']) > 0 ? _money.format(_num(x['amount'])) : ''),
                kCell(_num(x['amount']) < 0 ? _money.format(-_num(x['amount'])) : ''),
              ],
          ],
          minWidth: 720,
          empty: e ? 'None — good' : 'ไม่มี',
        ),
      );

  String _actName(String a, bool e) => switch (a) {
        'CREATE' => e ? 'Created' : 'สร้าง',
        'EDIT' => e ? 'Edited' : 'แก้ไข',
        'DELETE' => e ? 'Deleted' : 'ลบ',
        _ => a,
      };

  Widget _historyCard(bool e) => kCard(
        title: e ? 'Change history' : 'ประวัติการแก้ไข',
        count: e ? 'Edit/delete needs a reason' : 'แก้/ลบต้องมีเหตุผล',
        padding: EdgeInsets.zero,
        child: kTable(
          [
            KCol(e ? 'When' : 'เมื่อ', 12),
            KCol(e ? 'By' : 'โดย', 9),
            KCol(e ? 'Action' : 'การกระทำ', 7),
            KCol(e ? 'Change' : 'รายการ', 26),
            KCol(e ? 'Reason' : 'เหตุผล', 16),
          ],
          [
            for (final h in _history)
              [
                kCell(DateTime.tryParse('${h['created_at'] ?? ''}') == null ? '' : _dmyHm.format(DateTime.parse('${h['created_at']}').toLocal())),
                kCell('${h['user_name'] ?? ''}'),
                kCell(_actName('${h['action']}', e)),
                kCell([
                  if (h['old_as_of_date'] != null) '${_dmy.format(parseLocalDate(h['old_as_of_date']))} ${_money.format(_num(h['old_balance']))}',
                  if (h['new_as_of_date'] != null) '${_dmy.format(parseLocalDate(h['new_as_of_date']))} ${_money.format(_num(h['new_balance']))}',
                ].join('  ->  ')),
                kCell('${h['reason'] ?? ''}'),
              ],
          ],
          minWidth: 760,
          empty: e ? 'No changes yet' : 'ยังไม่มีการแก้ไข',
        ),
      );

  List<DocBarAction> _acts(bool e) {
    final perm = MenuScope.of(context);
    final r = _sel;
    if (r == null) return const [];
    if (_mode == _Mode.edit) return kStdActs(saving: _busy, onClose: _onClose, onCancel: _onCancel, onSave: _save);
    return [
      if ((perm?.canDelete ?? true) && r['has_opening'] == true) DocBarAction(e ? 'Delete' : 'ลบ', _delete, fg: ImKit.red),
      DocBarAction(e ? 'Close' : 'ปิด', _onClose, fg: kInk),
      if (perm?.canEdit ?? true)
        DocBarAction(e ? 'Edit' : 'แก้ไข', () => setState(() => _mode = _Mode.edit), fg: const Color(0xFF0B3A2A), bg: ImKit.gold, primary: true),
    ];
  }

  Widget _detail(bool e) {
    final r = _sel;
    if (r == null) {
      return kPlaceholder(Icons.account_balance_wallet_outlined, e ? 'Select an account on the left' : 'เลือกบัญชีจากรายการด้านซ้าย');
    }
    return kPage(
      header: kHeaderBar(
        code: '${r['bank_account_code'] ?? ''}',
        title: '${r['bank_short_name'] ?? ''} ${_name(r, e)}'.trim(),
        badges: [_stateChip(r, e), if (_mode == _Mode.edit) kEditingBadge()],
        busy: _busy,
        acts: _acts(e),
      ),
      top: _kpis(e),
      sections: [
        (0, e ? 'Opening balance' : 'ยอดยกมา', _form(e)),
        if (r['has_opening'] == true) (1, e ? 'Items before' : 'รายการก่อนวันยกมา', _beforeCard(e)),
        (2, e ? 'History' : 'ประวัติ', _historyCard(e)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    return ImMasterShell(
      isEnglish: e,
      initialListWidth: 320,
      barActions: [
        IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: e ? 'Refresh' : 'รีเฟรช',
          onPressed: () async {
            if (!await _leave()) return;
            await _load();
            if (_sel != null) await _open(_sel!['bank_account_id'] as int);
          },
        ),
      ],
      list: _list(e),
      detail: _detail(e),
    );
  }
}

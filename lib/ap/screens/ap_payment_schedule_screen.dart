import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../services/ap_payment_plan_service.dart';

/// ปฏิทินรอบการจ่าย — เฟส 4 การจ่ายชำระใหม่ (2026-12-26)
///   ตั้งรอบประจำ (ทุกวันศุกร์ / ทุกวันที่ 10, 25) → ระบบเสนอใบตั้งหนี้ที่ครบกำหนดของแต่ละวันจ่าย
///   เทียบกับยอดเงินในบัญชีที่จ่าย แล้วสร้างใบขออนุมัติจ่ายฉบับร่างให้ (ใส่ภาษีหัก ณ ที่จ่าย/มัดจำ แล้วส่งอนุมัติตามปกติ)
class ApPaymentScheduleScreen extends StatefulWidget {
  const ApPaymentScheduleScreen({super.key});

  @override
  State<ApPaymentScheduleScreen> createState() => _ApPaymentScheduleScreenState();
}

const _runStatusTh = {'Draft': 'ร่าง', 'Submitted': 'รออนุมัติ', 'Approved': 'อนุมัติแล้ว', 'Completed': 'จ่ายแล้ว'};

Widget _runChip(Map<String, dynamic> r, bool e) {
  final s = '${r['status'] ?? ''}';
  final (bg, fg) = switch (s) {
    'Completed' => (ImKit.okSoft, ImKit.ok),
    'Approved' => (ImKit.blueSoft, ImKit.blue),
    'Submitted' => (ImKit.goldSoft, ImKit.amber),
    _ => (const Color(0xFFF0F2F4), ImKit.ink2),
  };
  return ImKit.chip('${r['run_number']} ${e ? s : (_runStatusTh[s] ?? s)}', bg, fg);
}

class _ApPaymentScheduleScreenState extends State<ApPaymentScheduleScreen> with ImMasterKit {
  final _svc = ApPaymentPlanService();
  static final _money = NumberFormat('#,##0.00');
  static final _dFmt = DateFormat('dd/MM/yyyy');
  static final _dowTh = ['', 'จ.', 'อ.', 'พ.', 'พฤ.', 'ศ.', 'ส.', 'อา.'];
  static final _dowEn = ['', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  bool _isEnglish = false;
  bool _loading = true;
  bool _busy = false;
  bool _canEdit = true;
  List<Map<String, dynamic>> _rows = [];
  Map<String, dynamic>? _options;

  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  double _n(dynamic v) => double.tryParse('${v ?? 0}') ?? 0;
  String _d(String? ymd) {
    final t = ymd == null ? null : DateTime.tryParse(ymd);
    if (t == null) return '';
    return '${(_isEnglish ? _dowEn : _dowTh)[t.weekday]} ${_dFmt.format(t)}';
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final rows = await _svc.fetchSchedules(count: 6);
      if (mounted) setState(() => _rows = rows);
    } catch (err) {
      _snack('$err', error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _snack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(msg.replaceFirst('Exception: ', '')), backgroundColor: error ? Colors.red : null, duration: Duration(seconds: error ? 6 : 4)));
  }

  Future<void> _edit(Map<String, dynamic>? s) async {
    try {
      _options ??= await _svc.fetchOptions();
    } catch (err) {
      _snack('$err', error: true);
      return;
    }
    if (!mounted) return;
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ScheduleDialog(schedule: s, options: _options!, isEnglish: _isEnglish, svc: _svc),
    );
    if (saved == true) await _load();
  }

  Future<void> _delete(Map<String, dynamic> s) async {
    final e = _isEnglish;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(e ? 'Delete schedule' : 'ลบรอบการจ่าย'),
        content: Text(e
            ? 'Delete "${s['schedule_name']}"? A schedule already used by a payment run cannot be deleted - deactivate it instead.'
            : 'ลบ "${s['schedule_name']}" หรือไม่ รอบที่มีใบขออนุมัติจ่ายอ้างอิงแล้วลบไม่ได้ ให้ปิดใช้งานแทน'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(e ? 'Back' : 'กลับ')),
          ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(e ? 'Delete' : 'ลบ', style: const TextStyle(color: Colors.white))),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await _svc.deleteSchedule(s['id'] as int);
      _snack(e ? 'Deleted' : 'ลบแล้ว');
      await _load();
    } catch (err) {
      _snack('$err', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _propose(Map<String, dynamic> s, String payDate) async {
    final created = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ProposalDialog(schedule: s, payDate: payDate, isEnglish: _isEnglish, canEdit: _canEdit, svc: _svc),
    );
    if (created == true) {
      await _load();
      _openRuns(); // ขั้นต่อไป: ใส่ภาษีหัก ณ ที่จ่าย/มัดจำในใบร่าง แล้วส่งอนุมัติ
    }
  }

  void _openRuns() => ImKit.openMenu(context, 'ApPaymentRunScreen', 'ข้อมูลขออนุมัติจ่าย', 'Payment Approval Information', _isEnglish);

  Widget _btn(String label, IconData icon, VoidCallback? onTap, {Color? color}) => TextButton.icon(
        onPressed: _busy ? null : onTap,
        icon: Icon(icon, size: 16, color: onTap == null ? null : color),
        label: Text(label, style: TextStyle(fontSize: 12.5, color: onTap == null ? null : color)),
        style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 6)),
      );

  String _methodText(Map<String, dynamic> s) {
    final m = _isEnglish && '${s['payment_method_name_en'] ?? ''}'.isNotEmpty ? s['payment_method_name_en'] : s['payment_method_name'];
    return [m, s['bank_account_code']].where((x) => '${x ?? ''}'.isNotEmpty).join(' · ');
  }

  Widget _schedulesCard(bool e) => kCard(
        title: e ? 'Payment schedules' : 'รอบการจ่าย',
        count: e ? '${_rows.where((s) => s['is_active'] == true).length} active' : 'ใช้งาน ${_rows.where((s) => s['is_active'] == true).length} รอบ',
        trailing: kGhost(e ? 'Add schedule' : 'เพิ่มรอบการจ่าย', Icons.add, _canEdit && !_busy ? () => _edit(null) : null),
        child: kTable(
          [
            KCol(e ? 'Schedule' : 'ชื่อรอบ', 4),
            KCol(e ? 'Recurs' : 'รอบ', 4),
            KCol(e ? 'Method / pay from' : 'วิธีจ่าย / จ่ายจากบัญชี', 4),
            KCol(e ? 'Bills due up to' : 'รวมใบครบกำหนดถึง', 3),
            KCol(e ? 'Next pay date' : 'วันจ่ายถัดไป', 3),
            const KCol('', 3),
          ],
          [
            for (final s in _rows)
              [
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Flexible(child: kCell('${s['schedule_name'] ?? ''}', bold: true)),
                  if (s['is_active'] != true) ...[
                    const SizedBox(width: 6),
                    ImKit.chip(e ? 'inactive' : 'ปิดใช้งาน', const Color(0xFFF0F2F4), ImKit.ink3),
                  ],
                ]),
                kCell('${e ? s['description_en'] : s['description_th']}'),
                kCell(_methodText(s)),
                kCell((s['lead_days'] ?? 0) == 0
                    ? (e ? 'pay date' : 'วันจ่าย')
                    : (e ? 'pay date + ${s['lead_days']} days' : 'วันจ่าย + ${s['lead_days']} วัน')),
                kCell(_d((s['upcoming'] as List?)?.isNotEmpty == true ? (s['upcoming'] as List).first['pay_date'] as String : null)),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  _btn(e ? 'Edit' : 'แก้ไข', Icons.edit_outlined, _canEdit ? () => _edit(s) : null),
                  _btn(e ? 'Delete' : 'ลบ', Icons.delete_outline, _canEdit ? () => _delete(s) : null, color: ImKit.red),
                ]),
              ],
          ],
          minWidth: 1000,
          empty: e ? 'No schedules yet - add one, e.g. every Friday' : 'ยังไม่มีรอบการจ่าย เพิ่มรอบ เช่น ทุกวันศุกร์',
        ),
      );

  List<({Map<String, dynamic> s, String date, List<Map<String, dynamic>> runs})> get _upcoming {
    final out = <({Map<String, dynamic> s, String date, List<Map<String, dynamic>> runs})>[];
    for (final s in _rows.where((s) => s['is_active'] == true)) {
      for (final u in (s['upcoming'] as List? ?? const [])) {
        out.add((s: s, date: '${u['pay_date']}', runs: [for (final r in (u['runs'] as List? ?? const [])) r as Map<String, dynamic>]));
      }
    }
    out.sort((a, b) => a.date.compareTo(b.date));
    return out;
  }

  Widget _upcomingCard(bool e) {
    final up = _upcoming;
    final late = [
      for (final s in _rows)
        for (final r in (s['open_runs'] as List? ?? const [])) (s: s, r: r as Map<String, dynamic>)
    ];
    return kCard(
      title: e ? 'Upcoming pay dates' : 'วันจ่ายที่จะถึง',
      count: e ? 'propose bills for a date, then send the draft run for approval' : 'กดดูข้อเสนอจ่ายของวันนั้น แล้วสร้างใบขออนุมัติจ่ายฉบับร่าง',
      trailing: kGhost(e ? 'Open payment runs' : 'ไปหน้าข้อมูลขออนุมัติจ่าย', Icons.open_in_new, _openRuns),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (late.isNotEmpty) ...[
          kNote(
              e
                  ? 'Past pay dates whose run is not paid yet: ${late.map((x) => '${x.r['run_number']} (${_d(x.r['payment_date'] as String?)})').join(', ')}'
                  : 'วันจ่ายที่ผ่านมาแล้วแต่ใบยังไม่จ่าย: ${late.map((x) => '${x.r['run_number']} (${_d(x.r['payment_date'] as String?)})').join(', ')}',
              color: ImKit.amber),
          const SizedBox(height: 8),
        ],
        kTable(
          [
            KCol(e ? 'Pay date' : 'วันจ่าย', 3),
            KCol(e ? 'Schedule' : 'รอบ', 4),
            KCol(e ? 'Method / pay from' : 'วิธีจ่าย / บัญชี', 4),
            KCol(e ? 'Payment run' : 'ใบขออนุมัติจ่าย', 4),
            KCol(e ? 'Amount' : 'ยอดเงิน', 3, num: true),
            const KCol('', 3),
          ],
          [
            for (final u in up)
              [
                kCell(_d(u.date), bold: true),
                kCell('${u.s['schedule_name'] ?? ''}'),
                kCell(_methodText(u.s)),
                u.runs.isEmpty
                    ? ImKit.chip(e ? 'not created' : 'ยังไม่สร้าง', ImKit.goldSoft, ImKit.amber)
                    : Wrap(spacing: 4, children: [for (final r in u.runs) _runChip(r, e)]),
                kCell(u.runs.isEmpty ? '' : _money.format(u.runs.fold(0.0, (t, r) => t + _n(r['total_amount_lc']))), mono: true),
                u.runs.isEmpty
                    ? _btn(e ? 'Propose' : 'ดูข้อเสนอจ่าย', Icons.auto_awesome_outlined, () => _propose(u.s, u.date), color: ImKit.blue)
                    : _btn(e ? 'Open' : 'เปิดใบ', Icons.open_in_new, _openRuns),
              ],
          ],
          minWidth: 1000,
          empty: e ? 'No upcoming pay dates' : 'ไม่มีวันจ่ายที่จะถึง',
        ),
      ]),
    );
  }

  Widget _kpis(bool e) {
    final up = _upcoming;
    final now = DateTime.now();
    final in7 = up.where((u) => u.runs.isEmpty && (DateTime.tryParse(u.date)?.difference(DateTime(now.year, now.month, now.day)).inDays ?? 99) <= 7).length;
    final drafts = up.expand((u) => u.runs).where((r) => r['status'] == 'Draft').length;
    return kKpis([
      ImKpi(e ? 'Active schedules' : 'รอบที่ใช้งาน', '${_rows.where((s) => s['is_active'] == true).length}', e ? 'recurring pay dates' : 'รอบจ่ายประจำ',
          onTap: () => kJumpTo(0)),
      ImKpi(e ? 'Next pay date' : 'วันจ่ายถัดไป', up.isEmpty ? '-' : _d(up.first.date), up.isEmpty ? '' : '${up.first.s['schedule_name']}',
          onTap: () => kJumpTo(1)),
      ImKpi(e ? 'Due within 7 days, no run' : 'อีก 7 วัน ยังไม่สร้างใบ', '$in7', e ? 'pay dates to propose' : 'วันจ่ายที่ควรเสนอจ่าย', warn: in7 > 0,
          onTap: () => kJumpTo(1)),
      ImKpi(e ? 'Draft runs' : 'ใบร่างจากรอบ', '$drafts', e ? 'add WHT, then submit' : 'ใส่ ณ ที่จ่ายแล้วส่งอนุมัติ', onTap: () => kJumpTo(1)),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    _canEdit = MenuScope.of(context)?.canEdit ?? true;
    final body = _loading && _rows.isEmpty
        ? const Center(child: CircularProgressIndicator())
        : kPage(
            header: kHeaderBar(
              title: e ? 'Payment calendar' : 'ปฏิทินรอบการจ่าย',
              badges: [if (!_canEdit) ImKit.chip(e ? 'View only' : 'ดูอย่างเดียว', const Color(0xFFF0F2F4), ImKit.ink2)],
              acts: [
                if (_canEdit) DocBarAction.secondary(e ? 'Add schedule' : 'เพิ่มรอบการจ่าย', _busy ? null : () => _edit(null), ScreenTheme.of(context).ink),
              ],
              busy: _busy || _loading,
            ),
            top: _kpis(e),
            sections: [
              (0, e ? 'Schedules' : 'รอบการจ่าย', _schedulesCard(e)),
              (1, e ? 'Upcoming' : 'วันจ่ายที่จะถึง', _upcomingCard(e)),
            ],
          );
    return Scaffold(
      appBar: AppBar(
        title: const MenuTitle(),
        backgroundColor: ScreenTheme.of(context).bar,
        foregroundColor: Colors.white,
        actions: [
          IconButton(icon: const Icon(Icons.refresh), tooltip: e ? 'Refresh' : 'รีเฟรช', onPressed: _busy ? null : _load),
          const SizedBox(width: 4),
        ],
      ),
      body: body,
    );
  }
}

// ── ตั้งค่ารอบการจ่าย ─────────────────────────────────────────────────────────
class _ScheduleDialog extends StatefulWidget {
  final Map<String, dynamic>? schedule;
  final Map<String, dynamic> options;
  final bool isEnglish;
  final ApPaymentPlanService svc;
  const _ScheduleDialog({required this.schedule, required this.options, required this.isEnglish, required this.svc});

  @override
  State<_ScheduleDialog> createState() => _ScheduleDialogState();
}

class _ScheduleDialogState extends State<_ScheduleDialog> {
  late final _nameCtrl = TextEditingController(text: '${widget.schedule?['schedule_name'] ?? ''}');
  late String _freq = '${widget.schedule?['frequency'] ?? 'WEEKLY'}';
  late final Set<int> _weekDays = _freq == 'WEEKLY' ? _parse(widget.schedule?['days'] ?? '5') : {5};
  late final _monthCtrl = TextEditingController(text: _freq == 'MONTHLY' ? '${widget.schedule?['days'] ?? ''}' : '25');
  late String _weekend = '${widget.schedule?['weekend_rule'] ?? 'BEFORE'}';
  late final _leadCtrl = TextEditingController(text: '${widget.schedule?['lead_days'] ?? 0}');
  late int? _method = widget.schedule?['payment_method_id'] as int?;
  late int? _bank = widget.schedule?['cm_bank_account_id'] as int?;
  late int? _format = widget.schedule?['bank_file_format_id'] as int?;
  late int? _check = widget.schedule?['check_print_config_id'] as int?;
  late bool _vendorMethodOnly = widget.schedule?['vendor_method_only'] != false;
  late bool _active = widget.schedule?['is_active'] != false;
  bool _saving = false;

  static Set<int> _parse(dynamic s) => '${s ?? ''}'.split(',').map((x) => int.tryParse(x.trim())).whereType<int>().toSet();

  bool get _e => widget.isEnglish;
  List<Map<String, dynamic>> _opt(String k) => [for (final x in (widget.options[k] as List? ?? const [])) x as Map<String, dynamic>];
  String get _methodType =>
      '${_opt('methods').where((m) => m['id'] == _method).map((m) => m['method_type']).firstOrNull ?? ''}'.toUpperCase();

  @override
  void dispose() {
    _nameCtrl.dispose();
    _monthCtrl.dispose();
    _leadCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final days = _freq == 'WEEKLY' ? (_weekDays.toList()..sort()).join(',') : _monthCtrl.text.trim();
      final transfer = ['TRANSFER', 'MOBILE_BANKING'].contains(_methodType);
      await widget.svc.saveSchedule(widget.schedule?['id'] as int?, {
        'schedule_name': _nameCtrl.text.trim(),
        'frequency': _freq,
        'days': days,
        'weekend_rule': _weekend,
        'lead_days': int.tryParse(_leadCtrl.text.trim()) ?? 0,
        'payment_method_id': _method,
        'cm_bank_account_id': _bank,
        'bank_file_format_id': transfer ? _format : null,
        'check_print_config_id': _methodType == 'CHECK' ? _check : null,
        'vendor_method_only': _vendorMethodOnly,
        'is_active': _active,
      });
      if (mounted) Navigator.pop(context, true);
    } catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$err'.replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _label(String t) => Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 2),
        child: Text(t, style: const TextStyle(fontSize: 12.5, color: ImKit.ink2)),
      );

  Widget _drop(String k, int? value, String Function(Map<String, dynamic>) label, ValueChanged<int?> onChanged, {bool allowNone = true}) {
    final list = _opt(k);
    return DropdownButton<int?>(
      isExpanded: true,
      value: list.any((x) => x['id'] == value) ? value : null,
      items: [
        if (allowNone) DropdownMenuItem<int?>(value: null, child: Text(_e ? '(none)' : '(ไม่ระบุ)', style: const TextStyle(fontSize: 13.5))),
        for (final x in list)
          DropdownMenuItem<int?>(value: x['id'] as int, child: Text(label(x), style: const TextStyle(fontSize: 13.5), overflow: TextOverflow.ellipsis)),
      ],
      onChanged: onChanged,
    );
  }

  @override
  Widget build(BuildContext context) {
    final e = _e;
    final dows = e ? ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'] : ['จันทร์', 'อังคาร', 'พุธ', 'พฤหัสฯ', 'ศุกร์', 'เสาร์', 'อาทิตย์'];
    final mt = _methodType;
    return AlertDialog(
      title: Text(widget.schedule == null ? (e ? 'New payment schedule' : 'เพิ่มรอบการจ่าย') : (e ? 'Edit payment schedule' : 'แก้ไขรอบการจ่าย')),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(
              controller: _nameCtrl,
              decoration: InputDecoration(labelText: e ? 'Schedule name' : 'ชื่อรอบ', hintText: e ? 'e.g. Weekly transfers' : 'เช่น โอนประจำสัปดาห์'),
            ),
            _label(e ? 'Recurs' : 'ความถี่'),
            SegmentedButton<String>(
              segments: [
                ButtonSegment(value: 'WEEKLY', label: Text(e ? 'Weekly' : 'รายสัปดาห์')),
                ButtonSegment(value: 'MONTHLY', label: Text(e ? 'Monthly' : 'รายเดือน')),
              ],
              selected: {_freq},
              onSelectionChanged: (v) => setState(() => _freq = v.first),
            ),
            const SizedBox(height: 8),
            if (_freq == 'WEEKLY')
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (var i = 1; i <= 7; i++)
                  FilterChip(
                    label: Text(dows[i - 1]),
                    selected: _weekDays.contains(i),
                    onSelected: (v) => setState(() => v ? _weekDays.add(i) : _weekDays.remove(i)),
                  ),
              ])
            else ...[
              TextField(
                controller: _monthCtrl,
                decoration: InputDecoration(
                  labelText: e ? 'Days of month (comma separated)' : 'วันที่ของเดือน (คั่นด้วยจุลภาค)',
                  hintText: e ? 'e.g. 10, 25 - 31 means the last day' : 'เช่น 10, 25 · ใส่ 31 = วันสุดท้ายของเดือน',
                ),
              ),
              _label(e ? 'When the date falls on a weekend' : 'ถ้าตรงวันเสาร์-อาทิตย์'),
              DropdownButton<String>(
                isExpanded: true,
                value: _weekend,
                items: [
                  DropdownMenuItem(value: 'BEFORE', child: Text(e ? 'Pay on the Friday before' : 'เลื่อนเป็นวันศุกร์ก่อนหน้า', style: const TextStyle(fontSize: 13.5))),
                  DropdownMenuItem(value: 'AFTER', child: Text(e ? 'Pay on the Monday after' : 'เลื่อนเป็นวันจันทร์ถัดไป', style: const TextStyle(fontSize: 13.5))),
                  DropdownMenuItem(value: 'NONE', child: Text(e ? 'Do not move' : 'ไม่เลื่อน', style: const TextStyle(fontSize: 13.5))),
                ],
                onChanged: (v) => setState(() => _weekend = v ?? _weekend),
              ),
            ],
            const SizedBox(height: 8),
            TextField(
              controller: _leadCtrl,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: e ? 'Include bills due up to N days after the pay date' : 'รวมใบที่ครบกำหนดหลังวันจ่ายไม่เกิน (วัน)',
                helperText: e
                    ? '0 = bills due on or before the pay date. Overdue bills are always included.'
                    : '0 = เฉพาะใบที่ครบกำหนดไม่เกินวันจ่าย · ใบที่เกินกำหนดแล้วรวมเสมอ',
              ),
            ),
            _label(e ? 'Payment method' : 'ประเภทการชำระ'),
            _drop('methods', _method, (m) => '${m['method_code']}  ${e && '${m['method_name_en'] ?? ''}'.isNotEmpty ? m['method_name_en'] : m['method_name_th']}',
                (v) => setState(() => _method = v)),
            _label(e ? 'Pay from bank account' : 'จ่ายจากบัญชีธนาคาร'),
            _drop('bank_accounts', _bank,
                (b) => [b['account_code'], e ? (b['bank_name_en'] ?? b['bank_name_th']) : b['bank_name_th'], b['account_number']].where((x) => '${x ?? ''}'.isNotEmpty).join('  '),
                (v) => setState(() => _bank = v)),
            if (mt == 'TRANSFER' || mt == 'MOBILE_BANKING') ...[
              _label(e ? 'Bank file format' : 'รูปแบบไฟล์โอน'),
              _drop('formats', _format, (f) => '${f['format_code']}  ${f['format_name']}', (v) => setState(() => _format = v)),
            ],
            if (mt == 'CHECK') ...[
              _label(e ? 'Cheque print format' : 'รูปแบบพิมพ์เช็ค'),
              _drop('check_configs', _check, (c) => '${c['config_name']}', (v) => setState(() => _check = v)),
            ],
            const SizedBox(height: 6),
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: _vendorMethodOnly,
              onChanged: (v) => setState(() => _vendorMethodOnly = v),
              title: Text(e ? 'Skip vendors whose main payment method is a different one' : 'ไม่รวมผู้ขายที่ตั้งประเภทการชำระหลักเป็นแบบอื่น',
                  style: const TextStyle(fontSize: 13.5)),
            ),
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: _active,
              onChanged: (v) => setState(() => _active = v),
              title: Text(e ? 'Active' : 'ใช้งาน', style: const TextStyle(fontSize: 13.5)),
            ),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: _saving ? null : () => Navigator.pop(context, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
        ElevatedButton(onPressed: _saving ? null : _save, child: Text(_saving ? (e ? 'Saving...' : 'กำลังบันทึก...') : (e ? 'Save' : 'บันทึก'))),
      ],
    );
  }
}

// ── ข้อเสนอจ่ายของวันจ่ายหนึ่งวัน ───────────────────────────────────────────────
class _ProposalDialog extends StatefulWidget {
  final Map<String, dynamic> schedule;
  final String payDate;
  final bool isEnglish;
  final bool canEdit;
  final ApPaymentPlanService svc;
  const _ProposalDialog({required this.schedule, required this.payDate, required this.isEnglish, required this.canEdit, required this.svc});

  @override
  State<_ProposalDialog> createState() => _ProposalDialogState();
}

class _ProposalDialogState extends State<_ProposalDialog> with ImMasterKit {
  static final _money = NumberFormat('#,##0.00');
  static final _dFmt = DateFormat('dd/MM/yyyy');
  bool _loading = true;
  bool _busy = false;
  bool _showExcluded = false;
  bool _useCn = true; // หักใบลดหนี้อัตโนมัติ
  Map<String, dynamic> _p = const {};
  final Set<int> _picked = {};

  bool get _e => widget.isEnglish;
  @override
  bool get kitEnglish => widget.isEnglish;
  @override
  bool get kitReadOnly => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  double _n(dynamic v) => double.tryParse('${v ?? 0}') ?? 0;
  String _d(dynamic v) {
    final t = v == null ? null : DateTime.tryParse('$v');
    return t == null ? '' : _dFmt.format(t);
  }

  List<Map<String, dynamic>> _list(String k) => [for (final x in (_p[k] as List? ?? const [])) x as Map<String, dynamic>];

  Future<void> _load() async {
    try {
      final p = await widget.svc.fetchProposal(widget.schedule['id'] as int, widget.payDate);
      if (!mounted) return;
      setState(() {
        _p = p;
        _picked
          ..clear()
          ..addAll(_list('items').map((i) => i['txn_id'] as int));
      });
    } catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$err'.replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _create() async {
    setState(() => _busy = true);
    try {
      final r = await widget.svc.createFromProposal(widget.schedule['id'] as int, widget.payDate, _picked.toList(), useCreditNotes: _useCn);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${r['message'] ?? ''}'), duration: const Duration(seconds: 6)));
      Navigator.pop(context, true);
    } catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$err'.replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // หักใบลดหนี้ของผู้ขาย: ใบเก่าก่อน รวมไม่เกินยอดที่เลือกจ่าย (เหมือน backend creditNoteDeductions) → [(doc_no, amount)]
  List<(String, double)> _cnFor(int vendorId, double gross) {
    if (!_useCn) return const [];
    final out = <(String, double)>[];
    var room = gross;
    for (final c in _list('credit_notes').where((c) => c['vendor_id'] == vendorId)) {
      if (room <= 0.005) break;
      final avail = _n(c['available_lc']);
      final amt = ((avail < room ? avail : room) * 100).round() / 100;
      if (amt <= 0) continue;
      out.add(('${c['doc_no']}', amt));
      room -= amt;
    }
    return out;
  }

  String _vName(Map<String, dynamic> r) =>
      _e && '${r['vendor_name_en'] ?? ''}'.trim().isNotEmpty ? '${r['vendor_name_en']}' : '${r['vendor_name_th'] ?? ''}';

  Widget _bankBox(double selected) {
    final b = _p['bank'] as Map<String, dynamic>?;
    Widget cell(String label, String value, {Color? color, bool bold = false}) => Padding(
          padding: const EdgeInsets.only(right: 22),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
            Text(value, style: TextStyle(fontSize: 14.5, fontWeight: bold ? FontWeight.bold : FontWeight.w500, color: color, fontFamily: 'monospace')),
          ]),
        );
    final avail = b == null ? null : _n(b['available']);
    final short = avail != null && selected > avail + 0.005;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
          color: short ? ImKit.redSoft : const Color(0xFFF7F9FB), border: Border.all(color: short ? ImKit.red : ImKit.line), borderRadius: BorderRadius.circular(8)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(runSpacing: 6, children: [
          cell(_e ? 'Selected to pay (net)' : 'ยอดที่เลือกจ่าย (สุทธิ)', _money.format(selected), bold: true),
          if (b != null) ...[
            cell(_e ? 'Book balance today' : 'ยอดเงินในบัญชีวันนี้', _money.format(_n(b['balance']))),
            cell(_e ? 'Other unpaid runs' : 'ใบขออนุมัติจ่ายอื่นที่ยังไม่จ่าย', _money.format(_n(b['committed']))),
            cell(_e ? 'Available' : 'คงเหลือใช้ได้', _money.format(avail), color: (avail ?? 0) < 0 ? ImKit.red : null, bold: true),
          ],
        ]),
        if (short)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
                _e
                    ? 'Selected amount is more than the available balance by ${_money.format(selected - avail)} - untick some bills or arrange funds before the pay date.'
                    : 'ยอดที่เลือกเกินยอดคงเหลือ ${_money.format(selected - avail)} — ตัดบางใบออก หรือเตรียมเงินก่อนวันจ่าย',
                style: const TextStyle(fontSize: 12.5, color: ImKit.red, fontWeight: FontWeight.w600)),
          ),
        if (b == null)
          Text(_e ? 'No pay-from account on this schedule - balance not checked.' : 'รอบนี้ไม่ได้ระบุบัญชีที่จ่าย จึงไม่ได้ตรวจยอดเงิน',
              style: const TextStyle(fontSize: 12, color: ImKit.ink3)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final e = _e;
    final s = widget.schedule;
    final items = _list('items');
    final excluded = _list('excluded');
    final existing = _p['existing'] as Map<String, dynamic>?;
    final gross = items.where((i) => _picked.contains(i['txn_id'])).fold(0.0, (t, i) => t + _n(i['balance_amount_lc']));
    // จัดกลุ่มตามผู้ขาย
    final byVendor = <int, List<Map<String, dynamic>>>{};
    for (final i in items) {
      byVendor.putIfAbsent(i['vendor_id'] as int, () => []).add(i);
    }
    var cnTotal = 0.0;
    for (final g in byVendor.values) {
      final vSum = g.where((i) => _picked.contains(i['txn_id'])).fold(0.0, (t, i) => t + _n(i['balance_amount_lc']));
      cnTotal += _cnFor(g.first['vendor_id'] as int, vSum).fold(0.0, (t, c) => t + c.$2);
    }
    final selected = ((gross - cnTotal) * 100).round() / 100;
    final hasCn = _list('credit_notes').isNotEmpty;
    final rows = <List<Widget>>[];
    final colors = <Color?>[];
    for (final g in byVendor.values) {
      final ids = g.map((i) => i['txn_id'] as int).toList();
      final all = ids.every(_picked.contains);
      final none = !ids.any(_picked.contains);
      final vSum = g.where((i) => _picked.contains(i['txn_id'])).fold(0.0, (t, i) => t + _n(i['balance_amount_lc']));
      rows.add([
        Checkbox(
          tristate: true,
          value: all ? true : (none ? false : null),
          onChanged: existing != null
              ? null
              : (_) => setState(() => all ? _picked.removeAll(ids) : _picked.addAll(ids)),
        ),
        Row(mainAxisSize: MainAxisSize.min, children: [
          Flexible(child: kCell('${g.first['vendor_code']} ${_vName(g.first)}', bold: true)),
          if (_n(g.first['open_advance_count']) > 0) ...[
            const SizedBox(width: 6),
            Tooltip(
              message: e ? 'Vendor has unused deposits - deduct them in the run' : 'ผู้ขายมีเงินมัดจำคงเหลือ ให้หักในใบขออนุมัติจ่าย',
              child: ImKit.chip(e ? 'has deposit' : 'มีมัดจำ', ImKit.blueSoft, ImKit.blue),
            ),
          ],
        ]),
        kCell('${g.first['bank_name'] ?? ''} ${g.first['account_number'] ?? ''}'.trim()),
        kCell(''),
        kCell('${g.length} ${e ? 'bills' : 'ใบ'}'),
        kCell(_money.format(vSum), mono: true, bold: true),
      ]);
      colors.add(const Color(0xFFF4F7FA));
      for (final i in g) {
        rows.add([
          Checkbox(
            value: _picked.contains(i['txn_id']),
            onChanged: existing != null
                ? null
                : (v) => setState(() => v == true ? _picked.add(i['txn_id'] as int) : _picked.remove(i['txn_id'])),
          ),
          Padding(padding: const EdgeInsets.only(left: 16), child: kCell('${i['doc_no']}${'${i['ref_no'] ?? ''}'.isEmpty ? '' : '  (${i['ref_no']})'}')),
          kCell(''),
          Row(mainAxisSize: MainAxisSize.min, children: [
            kCell(_d(i['due_date'] ?? i['doc_date'])),
            if (i['overdue'] == true) ...[const SizedBox(width: 4), ImKit.chip(e ? 'overdue' : 'เกินกำหนด', ImKit.redSoft, ImKit.red)],
          ]),
          kCell(''),
          kCell(_money.format(_n(i['balance_amount_lc'])), mono: true),
        ]);
        colors.add(null);
      }
      for (final c in _cnFor(g.first['vendor_id'] as int, vSum)) {
        rows.add([
          const SizedBox(),
          Padding(padding: const EdgeInsets.only(left: 16), child: kCell('${e ? 'Less credit note' : 'หักใบลดหนี้'} ${c.$1}', color: ImKit.ok)),
          kCell(''),
          kCell(''),
          kCell(''),
          kCell('-${_money.format(c.$2)}', mono: true, color: ImKit.ok),
        ]);
        colors.add(null);
      }
    }

    return AlertDialog(
      title: Text('${e ? 'Payment proposal' : 'ข้อเสนอจ่าย'} · ${s['schedule_name']} · ${_d(widget.payDate)}', style: const TextStyle(fontSize: 17)),
      content: SizedBox(
        width: 1100,
        height: 620,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : SingleChildScrollView(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(
                      e
                          ? 'Bills due up to ${_d(_p['cutoff'])} (overdue included), not on hold, not in another run.'
                          : 'ใบตั้งหนี้ที่ครบกำหนดไม่เกิน ${_d(_p['cutoff'])} (รวมใบที่เกินกำหนด) ไม่ถูกระงับจ่าย และยังไม่อยู่ในใบขออนุมัติจ่ายอื่น',
                      style: const TextStyle(fontSize: 13)),
                  const SizedBox(height: 8),
                  if (existing != null) ...[
                    kNote(
                        e
                            ? 'A payment run was already created for this date: ${existing['run_number']} (${existing['status']}).'
                            : 'วันจ่ายนี้สร้างใบขออนุมัติจ่ายแล้ว: ${existing['run_number']} (${_runStatusTh[existing['status']] ?? existing['status']})',
                        color: ImKit.amber),
                    const SizedBox(height: 8),
                  ],
                  _bankBox(selected),
                  if (hasCn)
                    SwitchListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: _useCn,
                      onChanged: existing != null ? null : (v) => setState(() => _useCn = v),
                      title: Text(
                          e
                              ? 'Deduct open credit notes automatically (${_money.format(cnTotal)})'
                              : 'หักใบลดหนี้ที่ค้างอยู่ให้อัตโนมัติ (${_money.format(cnTotal)})',
                          style: const TextStyle(fontSize: 13)),
                      subtitle: Text(
                          e ? 'Oldest first, never more than the amount paid to that vendor' : 'หักใบเก่าก่อน ไม่เกินยอดที่จ่ายให้ผู้ขายรายนั้น',
                          style: const TextStyle(fontSize: 12)),
                    ),
                  const SizedBox(height: 10),
                  kTable(
                    [
                      const KCol('', 1),
                      KCol(e ? 'Vendor / bill' : 'ผู้ขาย / ใบตั้งหนี้', 7),
                      KCol(e ? 'Pay to account' : 'บัญชีรับเงิน', 5),
                      KCol(e ? 'Due' : 'ครบกำหนด', 3),
                      KCol(e ? 'Bills' : 'จำนวน', 2),
                      KCol(e ? 'Amount' : 'ยอดเงิน', 3, num: true),
                    ],
                    rows,
                    rowColors: colors,
                    minWidth: 980,
                    empty: e ? 'No bills qualify for this pay date' : 'ไม่มีใบตั้งหนี้ที่เข้าเกณฑ์ของวันจ่ายนี้',
                  ),
                  if (excluded.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    InkWell(
                      onTap: () => setState(() => _showExcluded = !_showExcluded),
                      child: Row(children: [
                        Icon(_showExcluded ? Icons.expand_less : Icons.expand_more, size: 18, color: ImKit.ink2),
                        Text(e ? 'Not included: ${excluded.length} bills' : 'ไม่ได้รวม ${excluded.length} ใบ',
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: ImKit.ink2)),
                      ]),
                    ),
                    if (_showExcluded)
                      kTable(
                        [
                          KCol(e ? 'Bill' : 'ใบตั้งหนี้', 3),
                          KCol(e ? 'Vendor' : 'ผู้ขาย', 5),
                          KCol(e ? 'Due' : 'ครบกำหนด', 2),
                          KCol(e ? 'Balance' : 'คงค้าง', 3, num: true),
                          KCol(e ? 'Reason' : 'เหตุผล', 6),
                        ],
                        [
                          for (final x in excluded)
                            [
                              kCell('${x['doc_no']}'),
                              kCell('${x['vendor_code']} ${_vName(x)}'),
                              kCell(_d(x['due_date'] ?? x['doc_date'])),
                              kCell(_money.format(_n(x['balance_amount_lc'])), mono: true),
                              kCell('${x['reason'] ?? ''}', color: ImKit.amber),
                            ],
                        ],
                        minWidth: 900,
                      ),
                  ],
                  const SizedBox(height: 8),
                  kNote(e
                      ? 'The run is created as a draft. Add withholding tax and deposit deductions per vendor in the payment run (credit notes can be changed there too), then submit it for approval.'
                      : 'ระบบสร้างใบขออนุมัติจ่ายเป็นร่าง ให้ใส่ภาษีหัก ณ ที่จ่ายและหักมัดจำต่อผู้ขายในหน้าข้อมูลขออนุมัติจ่าย (แก้ยอดหักใบลดหนี้ได้ที่นั่นด้วย) แล้วส่งอนุมัติตามปกติ'),
                ]),
              ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context, false), child: Text(e ? 'Close' : 'ปิด')),
        ElevatedButton.icon(
          onPressed: _busy || _loading || existing != null || _picked.isEmpty || !widget.canEdit ? null : _create,
          icon: const Icon(Icons.playlist_add_check, size: 18),
          label: Text(e
              ? 'Create draft run (${_picked.length} bills)'
              : 'สร้างใบขออนุมัติจ่าย (ร่าง) ${_picked.length} ใบ'),
        ),
      ],
    );
  }
}

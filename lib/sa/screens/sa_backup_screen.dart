// lib/sa/screens/sa_backup_screen.dart — สำรอง/เรียกคืนข้อมูล แบบ B ของ IM (user 2026-11-29)
//   ซ้าย: การ์ดตารางเวลา (รายวัน/รายเดือน/รายปี/สำรองทันที) สถานะ ครั้งล่าสุด ครั้งถัดไป
//   ขวา: ตั้งเวลา + จำนวนไฟล์ที่เก็บ + ตารางไฟล์ของฐานข้อมูลที่ใช้อยู่เท่านั้น (ดาวน์โหลด / Restore / ลบ)
//   ใช้ได้เฉพาะผู้ดูแลระบบและผู้พัฒนาระบบ (backend ตรวจทุก route) — restore จากไฟล์ไปฐานอื่นได้เฉพาะผู้พัฒนาระบบ
//   ตรรกะสำรอง/restore เหมือนเดิม
import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../utils/file_download.dart';
import '../models/sa_backup_schedule.dart';
import '../services/sa_auth_service.dart';
import '../services/sa_backup_service.dart';
import '../services/sa_language_provider.dart';
import '../utils/sa_app_l10n.dart';
import '../utils/sa_menu_theme.dart';
import '../widgets/sa_doc_appbar_actions.dart';

class _BkFile {
  final String name;
  final int size;
  final DateTime? mtime;
  const _BkFile(this.name, this.size, this.mtime);
}

class _BkType {
  final int? scheduleId;
  final int keep;
  final int keepDefault;
  final List<_BkFile> files;
  final int size;
  final DateTime? nextRun;
  const _BkType({this.scheduleId, this.keep = 0, this.keepDefault = 0, this.files = const [], this.size = 0, this.nextRun});
  factory _BkType.fromJson(Map<String, dynamic> j) => _BkType(
        scheduleId: (j['schedule_id'] as num?)?.toInt(),
        keep: (j['keep'] as num?)?.toInt() ?? 0,
        keepDefault: (j['keep_default'] as num?)?.toInt() ?? 0,
        files: [
          for (final f in (j['files'] as List? ?? []))
            _BkFile('${f['name']}', (f['size'] as num?)?.toInt() ?? 0, f['mtime'] == null ? null : DateTime.tryParse('${f['mtime']}')?.toLocal())
        ],
        size: (j['size'] as num?)?.toInt() ?? 0,
        nextRun: j['next_run'] == null ? null : DateTime.tryParse('${j['next_run']}')?.toLocal(),
      );
}

String _mb(int bytes) => bytes >= 1024 * 1024 ? '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB' : '${(bytes / 1024).toStringAsFixed(0)} KB';
String _dt(DateTime? d) => d == null ? '' : DateFormat('dd/MM/yyyy HH:mm').format(d);
const _types = ['daily', 'monthly', 'yearly', 'instant'];

class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key});

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> with AutomaticKeepAliveClientMixin {
  final _svc = BackupService();
  Map<String, _BkType> _ov = {};
  List<BackupSchedule> _schedules = [];
  String _db = '';
  String _sel = 'daily';
  bool _loading = true;
  String? _error;
  // สำรองทันที
  bool _instantRunning = false;
  String? _instantStatus;
  Timer? _poll;
  bool _isEnglish = false;
  final GlobalKey<_TypeDetailState> _detailKey = GlobalKey();

  String get _userType => AuthService().currentUser?.userType ?? 'guest';
  bool get _allowed => _userType == 'administrator' || _userType == 'developer';

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    if (_allowed) {
      _load();
      _pollInstant();
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final j = await _svc.fetchOverview();
      final types = (j['types'] as Map?) ?? {};
      if (!mounted) return;
      setState(() {
        _db = '${j['database'] ?? ''}';
        _ov = {for (final t in _types) t: _BkType.fromJson(Map<String, dynamic>.from(types[t] ?? {}))};
        _schedules = [for (final s in (j['schedules'] as List? ?? [])) BackupSchedule.fromJson(Map<String, dynamic>.from(s))];
      });
    } catch (ex) {
      if (mounted) setState(() => _error = ex.toString().replaceFirst('Exception: ', ''));
    }
    if (mounted) setState(() => _loading = false);
  }

  void _pollInstant() {
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 4), (_) => _checkInstant());
    _checkInstant();
  }

  Future<void> _checkInstant() async {
    try {
      final s = await _svc.checkInstantBackupStatus();
      final was = _instantRunning;
      final now = s['isRunning'] == true;
      if (!mounted) return;
      setState(() {
        _instantRunning = now;
        _instantStatus = s['status']?.toString();
      });
      if (was && !now) _load();
    } catch (_) {}
  }

  Future<bool> _confirmLeave() async {
    final d = _detailKey.currentState;
    if (d != null && d.isDirty) return confirmDiscardChanges(context, _isEnglish);
    return true;
  }

  Future<void> _instantBackup() async {
    final e = _isEnglish;
    final fmt = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(e ? 'Back up now' : 'สำรองทันที'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 'custom'),
            child: ListTile(
                title: const Text('.backup (pg_dump custom)'),
                subtitle: Text(e ? 'Smaller, restore with this screen' : 'ไฟล์เล็ก ใช้ restore ด้วยหน้าจอนี้')),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 'plain'),
            child: ListTile(title: const Text('.sql (plain)'), subtitle: Text(e ? 'Text file, readable / any PostgreSQL version' : 'ไฟล์ข้อความ อ่านได้ / ใช้ได้ทุกเวอร์ชัน PostgreSQL')),
          ),
        ],
      ),
    );
    if (fmt == null) return;
    try {
      await _svc.startInstantBackup(format: fmt);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'Backup started' : 'เริ่มสำรองข้อมูลแล้ว')));
      _checkInstant();
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    }
  }

  Future<void> _uploadRestore() async {
    final r = await showDialog<RestoreResult>(context: context, builder: (_) => _UploadRestoreDialog(currentDb: _db, isDeveloper: _userType == 'developer'));
    if (r != null && mounted) showRestoreResult(context, r, _isEnglish ? 'Restore completed' : 'Restore สำเร็จ');
  }

  String _typeLabel(String t, bool e) => switch (t) {
        'daily' => e ? 'Daily' : 'รายวัน',
        'monthly' => e ? 'Monthly' : 'รายเดือน',
        'yearly' => e ? 'Yearly' : 'รายปี',
        _ => e ? 'Back up now' : 'สำรองทันที',
      };

  String _when(BackupSchedule? s, bool e) {
    if (s == null) return '';
    String hm(TimeOfDay? t) => t == null ? '' : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    const thDays = ['อา', 'จ', 'อ', 'พ', 'พฤ', 'ศ', 'ส'];
    const enDays = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
    switch (s.scheduleType) {
      case 'daily':
        final d = s.dailyDaysOfWeek ?? const [];
        final days = d.length == 7
            ? (e ? 'every day' : 'ทุกวัน')
            : (d.join(',') == '1,2,3,4,5' ? (e ? 'Mon–Fri' : 'จ.–ศ.') : d.map((i) => (e ? enDays : thDays)[i % 7]).join(' '));
        return '$days ${hm(s.dailyTime)}'.trim();
      case 'monthly':
        return '${e ? 'day' : 'วันที่'} ${s.monthlyDayOfMonth ?? '-'} · ${hm(s.monthlyTime)}';
      case 'yearly':
        return s.yearlyDate == null ? '' : '${DateFormat('dd/MM').format(s.yearlyDate!)} · ${hm(s.yearlyTime)}';
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    if (!_allowed) {
      return Center(
        child: Text(e ? 'Backup and restore are for administrators and developers only.' : 'สำรอง/เรียกคืนข้อมูล ใช้ได้เฉพาะผู้ดูแลระบบและผู้พัฒนาระบบ',
            style: const TextStyle(color: ImKit.ink2)),
      );
    }
    final total = _ov.values.fold<int>(0, (a, t) => a + t.size);
    final count = _ov.values.fold<int>(0, (a, t) => a + t.files.length);
    BackupSchedule? sched(String t) => _schedules.where((s) => s.scheduleType == t).firstOrNull;
    return ImMasterShell(
      isEnglish: e,
      initialListWidth: 320,
      barActions: [
        ImKit.barButton(context, _instantRunning ? (e ? 'Backing up...' : 'กำลังสำรอง...') : (e ? 'Back up now' : 'สำรองทันที'), Icons.backup_outlined,
            _instantRunning ? () {} : _instantBackup,
            primary: true),
        ImKit.barButton(context, e ? 'Restore from file' : 'Restore จากไฟล์', Icons.upload_file, _uploadRestore),
        IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: e ? 'Refresh' : 'รีเฟรช',
          onPressed: () async {
            if (!await _confirmLeave()) return;
            await _load();
          },
        ),
      ],
      list: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
          child: Row(children: [
            Expanded(child: Text(_db, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14))),
            Text('${e ? 'files' : 'ไฟล์'} $count · ${_mb(total)}', style: const TextStyle(fontSize: 12, color: ImKit.ink2)),
          ]),
        ),
        Expanded(
          child: _loading && _ov.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : ListView(padding: const EdgeInsets.only(bottom: 12), children: [
                  for (final t in _types)
                    () {
                      final s = sched(t);
                      final o = _ov[t] ?? const _BkType();
                      final last = o.files.isEmpty ? null : o.files.first;
                      final on = t == 'instant' ? _instantRunning : (s?.isRunning ?? false);
                      return ImMasterListCard(
                        code: _typeLabel(t, e),
                        chips: [
                          if (t == 'instant')
                            (_instantRunning ? ImKit.chip(e ? 'Running' : 'กำลังทำงาน', ImKit.goldSoft, ImKit.amber) : ImKit.chip(e ? 'On demand' : 'กดเมื่อต้องการ', ImKit.ro, ImKit.ink2))
                          else
                            (on ? ImKit.chip(e ? 'Scheduled' : 'ตั้งเวลาแล้ว', ImKit.okSoft, ImKit.ok) : ImKit.chip(e ? 'Off' : 'ปิด', ImKit.ro, ImKit.ink2)),
                          if ((s?.message ?? '').startsWith('ล้มเหลว')) ImKit.chip(e ? 'Last run failed' : 'ครั้งล่าสุดล้มเหลว', ImKit.redSoft, ImKit.red),
                        ],
                        name: t == 'instant' ? (e ? 'Press "Back up now" when needed' : 'กดสำรองเมื่อต้องการ') : (_when(s, e).isEmpty ? (e ? 'not set' : 'ยังไม่ได้ตั้ง') : _when(s, e)),
                        meta: TextSpan(
                            text: [
                          last == null ? (e ? 'never ran' : 'ยังไม่เคยทำงาน') : '${e ? 'last' : 'ล่าสุด'} ${_dt(last.mtime)}',
                          if (o.nextRun != null) '${e ? 'next' : 'ถัดไป'} ${_dt(o.nextRun)}',
                          '${o.files.length} ${e ? 'files' : 'ไฟล์'} · ${_mb(o.size)}',
                        ].join(' · ')),
                        selected: _sel == t,
                        active: true,
                        onTap: () async {
                          if (_sel == t) return;
                          if (!await _confirmLeave()) return;
                          setState(() => _sel = t);
                        },
                      );
                    }(),
                ]),
        ),
      ]),
      detail: _error != null
          ? Center(child: Text(_error!, style: const TextStyle(color: ImKit.red)))
          : _ov.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : _TypeDetail(
                  key: _detailKey,
                  type: _sel,
                  title: _typeLabel(_sel, e),
                  db: _db,
                  info: _ov[_sel] ?? const _BkType(),
                  schedule: sched(_sel),
                  instantRunning: _instantRunning,
                  instantStatus: _instantStatus,
                  onInstant: _instantBackup,
                  onChanged: _load,
                ),
    );
  }
}

/// แสดงผล restore: ไม่มีคำเตือน → snackbar, มีคำเตือน/ผิดพลาด → dialog (เหมือนเดิม)
void showRestoreResult(BuildContext context, RestoreResult result, String successText) {
  ScaffoldMessenger.of(context).hideCurrentSnackBar();
  if (result.warnings.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(successText), backgroundColor: Colors.green));
    return;
  }
  final e = context.read<LanguageProvider>().isEnglish;
  _restoreDialog(context, const Icon(Icons.warning_amber, color: Colors.orange), e ? 'Restore completed with warnings' : 'Restore สำเร็จพร้อมคำเตือน', result.message, result.warnings.join('\n'));
}

void showRestoreError(BuildContext context, Object ex) {
  ScaffoldMessenger.of(context).hideCurrentSnackBar();
  final e = context.read<LanguageProvider>().isEnglish;
  final text = ex.toString().replaceFirst('Exception: ', '');
  final nl = text.indexOf('\n');
  _restoreDialog(context, const Icon(Icons.error_outline, color: Colors.red), e ? 'Restore failed' : 'Restore ไม่สำเร็จ', nl < 0 ? text : text.substring(0, nl), nl < 0 ? '' : text.substring(nl + 1));
}

void _restoreDialog(BuildContext context, Widget icon, String title, String message, String details) {
  final l = AppL10n(context.read<LanguageProvider>().isEnglish);
  showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Row(children: [icon, const SizedBox(width: 8), Expanded(child: Text(title))]),
      content: SizedBox(
        width: 640,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          SelectableText(message),
          if (details.isNotEmpty) ...[
            const SizedBox(height: 8),
            Flexible(
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(color: Colors.grey.shade100, border: Border.all(color: Colors.grey.shade300), borderRadius: BorderRadius.circular(4)),
                child: SingleChildScrollView(child: SelectableText(details, style: const TextStyle(fontFamily: 'monospace', fontSize: 12))),
              ),
            ),
          ],
        ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l.close))],
    ),
  );
}

class _TypeDetail extends StatefulWidget {
  final String type;
  final String title;
  final String db;
  final _BkType info;
  final BackupSchedule? schedule;
  final bool instantRunning;
  final String? instantStatus;
  final VoidCallback onInstant;
  final Future<void> Function() onChanged;
  const _TypeDetail(
      {super.key,
      required this.type,
      required this.title,
      required this.db,
      required this.info,
      required this.schedule,
      required this.instantRunning,
      required this.instantStatus,
      required this.onInstant,
      required this.onChanged});

  @override
  State<_TypeDetail> createState() => _TypeDetailState();
}

class _TypeDetailState extends State<_TypeDetail> with ImMasterKit {
  final _svc = BackupService();
  final _keep = TextEditingController();
  List<bool> _days = List.filled(7, false);
  TimeOfDay _time = const TimeOfDay(hour: 20, minute: 30);
  List<bool> _months = List.filled(12, false);
  int _dom = 1;
  DateTime _yearly = DateTime.now();
  bool _editing = false;
  bool _saving = false;
  bool _busy = false;
  bool _isEnglish = false;

  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => !_editing;

  bool get _running => widget.schedule?.isRunning ?? false;

  @override
  void initState() {
    super.initState();
    _fill();
  }

  @override
  void didUpdateWidget(covariant _TypeDetail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.type != widget.type) {
      _editing = false;
      kScrollTop();
    }
    if (!_editing) _fill();
  }

  @override
  void dispose() {
    _keep.dispose();
    super.dispose();
  }

  void _fill() {
    final s = widget.schedule;
    _keep.text = '${widget.info.keep}';
    _days = List.filled(7, false);
    for (final d in s?.dailyDaysOfWeek ?? const <int>[]) {
      if (d >= 0 && d < 7) _days[d] = true;
    }
    _months = List.filled(12, false);
    for (final m in s?.monthlyMonths ?? const <int>[]) {
      if (m >= 1 && m <= 12) _months[m - 1] = true;
    }
    _dom = s?.monthlyDayOfMonth ?? 1;
    _time = (widget.type == 'daily' ? s?.dailyTime : (widget.type == 'monthly' ? s?.monthlyTime : s?.yearlyTime)) ?? const TimeOfDay(hour: 20, minute: 30);
    _yearly = s?.yearlyDate ?? DateTime(DateTime.now().year, 12, 31);
  }

  String _fp() => [_keep.text, _days, _months, _dom, _time.hour, _time.minute, _yearly.month, _yearly.day].join('|');
  String _fpSaved = '';
  bool get isDirty => _editing && _fp() != _fpSaved;

  void _startEdit() => setState(() {
        _editing = true;
        _fpSaved = _fp();
      });

  void _snack(String m, {bool err = false}) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m), backgroundColor: err ? Colors.red : null));
  }

  Future<void> _save() async {
    final e = _isEnglish;
    final keep = int.tryParse(_keep.text.trim()) ?? 0;
    if (keep < 1) {
      _snack(e ? 'Keep at least 1 file' : 'ต้องเก็บอย่างน้อย 1 ไฟล์', err: true);
      return;
    }
    final drop = (widget.info.files.length - keep).clamp(0, 9999);
    if (drop > 0) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(e ? 'Delete old backup files?' : 'ลบไฟล์สำรองเก่า?'),
          content: Text(e
              ? 'Keeping the latest $keep file(s) deletes $drop older ${widget.title.toLowerCase()} file(s) of $_dbName right away.'
              : 'เก็บไฟล์ล่าสุด $keep ไฟล์ จะลบไฟล์${widget.title}ที่เก่ากว่าของ $_dbName ทันที $drop ไฟล์'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppL10n(e).cancel)),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(e ? 'Save and delete' : 'บันทึกและลบ', style: const TextStyle(color: Colors.red))),
          ],
        ),
      );
      if (ok != true) return;
    }
    setState(() => _saving = true);
    try {
      final s = widget.schedule;
      if (s != null && widget.type != 'instant' && !_running) {
        if (widget.type == 'daily') {
          s.dailyDaysOfWeek = [for (var i = 0; i < 7; i++) if (_days[i]) i];
          s.dailyTime = _time;
        } else if (widget.type == 'monthly') {
          s.monthlyMonths = [for (var i = 0; i < 12; i++) if (_months[i]) i + 1];
          s.monthlyDayOfMonth = _dom;
          s.monthlyTime = _time;
        } else {
          s.yearlyDate = _yearly;
          s.yearlyTime = _time;
        }
        await _svc.saveSchedule(s.id, s);
      }
      if (keep != widget.info.keep) {
        final removed = await _svc.setKeep(widget.type, keep);
        if (removed > 0) _snack(e ? '$removed old file(s) deleted' : 'ลบไฟล์เก่าแล้ว $removed ไฟล์');
      }
      _snack(e ? 'Saved' : 'บันทึกแล้ว');
      setState(() {
        _saving = false;
        _editing = false;
      });
      await widget.onChanged();
    } catch (ex) {
      if (!mounted) return;
      setState(() => _saving = false);
      _snack(ex.toString().replaceFirst('Exception: ', ''), err: true);
    }
  }

  String get _dbName => widget.db;

  Future<void> _toggleRun() async {
    final s = widget.schedule;
    if (s == null) return;
    final e = _isEnglish;
    if (!_running) {
      final empty = (widget.type == 'daily' && !_days.contains(true)) || (widget.type == 'monthly' && !_months.contains(true));
      if (empty) {
        _snack(e ? 'Pick the days/months first (Edit)' : 'เลือกวัน/เดือนก่อน (กดแก้ไข)', err: true);
        return;
      }
    }
    setState(() => _busy = true);
    try {
      _running ? await _svc.stopSchedule(s.id) : await _svc.startSchedule(s.id);
      _snack(_running ? (e ? 'Schedule stopped' : 'หยุดตารางเวลาแล้ว') : (e ? 'Schedule started' : 'เริ่มตารางเวลาแล้ว'));
      await widget.onChanged();
    } catch (ex) {
      _snack(ex.toString().replaceFirst('Exception: ', ''), err: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _download(_BkFile f) async {
    final e = _isEnglish;
    try {
      _snack(e ? 'Downloading...' : 'กำลังดาวน์โหลด...');
      final r = await _svc.downloadBackupFile(f.name);
      final saved = await downloadFile(r.bodyBytes, f.name);
      if (!kIsWeb && saved != null) _snack('${e ? 'Saved' : 'บันทึกแล้ว'}: $saved');
    } catch (ex) {
      _snack(ex.toString().replaceFirst('Exception: ', ''), err: true);
    }
  }

  Future<void> _restore(_BkFile f) async {
    final e = _isEnglish;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => _TypeConfirmDialog(
        title: e ? 'Restore $_dbName' : 'Restore $_dbName',
        message: e
            ? 'All data in "$_dbName" will be replaced by ${f.name}. Back up the current data first if you may need it.'
            : 'ข้อมูลทั้งหมดใน "$_dbName" จะถูกแทนที่ด้วย ${f.name} ควรสำรองข้อมูลปัจจุบันไว้ก่อน',
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      _snack(e ? 'Restoring...' : 'กำลัง Restore...');
      final r = widget.type == 'instant' ? await _svc.restoreInstantBackup(f.name) : await _svc.restoreBackup(f.name);
      if (mounted) showRestoreResult(context, r, e ? 'Restore completed' : 'Restore สำเร็จ');
    } catch (ex) {
      if (mounted) showRestoreError(context, ex);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _delete(_BkFile f) async {
    final e = _isEnglish;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(e ? 'Delete backup file' : 'ลบไฟล์สำรอง'),
        content: Text(f.name),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppL10n(e).cancel)),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(AppL10n(e).delete, style: const TextStyle(color: Colors.red))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _svc.deleteBackupFile(f.name);
      _snack(e ? 'File deleted' : 'ลบไฟล์แล้ว');
      await widget.onChanged();
    } catch (ex) {
      _snack(ex.toString().replaceFirst('Exception: ', ''), err: true);
    }
  }

  Widget _chips(List<String> labels, List<bool> on, bool enabled) => Wrap(spacing: 6, runSpacing: 6, children: [
        for (var i = 0; i < labels.length; i++)
          FilterChip(
            label: Text(labels[i], style: const TextStyle(fontSize: 12)),
            selected: on[i],
            visualDensity: VisualDensity.compact,
            onSelected: enabled ? (v) => setState(() => on[i] = v) : null,
          ),
      ]);

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final o = widget.info;
    final s = widget.schedule;
    final inst = widget.type == 'instant';
    final last = o.files.isEmpty ? null : o.files.first;
    final canSched = _editing && !_running && !inst;
    final ink = ScreenTheme.of(context).ink;
    final acts = _editing
        ? kStdActs(saving: _saving, onClose: () {}, onCancel: () async {
            if (isDirty && !await confirmDiscardChanges(context, e)) return;
            setState(() {
              _editing = false;
              _fill();
            });
          }, onSave: _save)
        : <DocBarAction>[
            if (inst) DocBarAction(widget.instantRunning ? (e ? 'Backing up...' : 'กำลังสำรอง...') : (e ? 'Back up now' : 'สำรองทันที'), widget.instantRunning ? null : widget.onInstant, fg: ink),
            if (!inst && s != null)
              _running
                  ? DocBarAction(e ? 'Stop' : 'หยุด', _busy ? null : _toggleRun, fg: ImKit.red)
                  : DocBarAction(e ? 'Start' : 'เริ่มตั้งเวลา', _busy ? null : _toggleRun, fg: ink),
            DocBarAction(e ? 'Edit' : 'แก้ไข', _startEdit, fg: Colors.white, bg: ink, primary: true),
          ];
    final thDays = ['อาทิตย์', 'จันทร์', 'อังคาร', 'พุธ', 'พฤหัสบดี', 'ศุกร์', 'เสาร์'];
    final enDays = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
    final thMonths = ['ม.ค.', 'ก.พ.', 'มี.ค.', 'เม.ย.', 'พ.ค.', 'มิ.ย.', 'ก.ค.', 'ส.ค.', 'ก.ย.', 'ต.ค.', 'พ.ย.', 'ธ.ค.'];
    final enMonths = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    Widget timeBtn() => OutlinedButton.icon(
          onPressed: canSched
              ? () async {
                  final t = await showTimePicker(context: context, initialTime: _time);
                  if (t != null) setState(() => _time = t);
                }
              : null,
          icon: const Icon(Icons.schedule, size: 16),
          label: Text('${e ? 'Time' : 'เวลา'} ${_time.hour.toString().padLeft(2, '0')}:${_time.minute.toString().padLeft(2, '0')}'),
        );
    final failed = (s?.message ?? '').startsWith('ล้มเหลว');
    return kPage(
      header: kHeaderBar(
        title: '${e ? 'Backup' : 'สำรอง'}${widget.title}',
        badges: [
          if (inst)
            (widget.instantRunning ? ImKit.chip(e ? 'Running' : 'กำลังทำงาน', ImKit.goldSoft, ImKit.amber) : const SizedBox.shrink())
          else
            (_running ? ImKit.chip(e ? 'Scheduled' : 'ตั้งเวลาแล้ว', ImKit.okSoft, ImKit.ok) : ImKit.chip(e ? 'Off' : 'ปิด', ImKit.ro, ImKit.ink2)),
          if (_editing) kEditingBadge(),
        ],
        acts: acts,
        busy: _saving || _busy,
      ),
      top: kKpis([
        ImKpi(e ? 'Last run' : 'ครั้งล่าสุด', last == null ? '—' : _dt(last.mtime),
            inst ? (widget.instantStatus ?? '') : (failed ? (s?.message ?? '') : (last == null ? (e ? 'never ran' : 'ยังไม่เคยทำงาน') : (e ? 'file created' : 'สร้างไฟล์แล้ว'))),
            warn: failed),
        if (!inst) ImKpi(e ? 'Next run' : 'ครั้งถัดไป', o.nextRun == null ? '—' : _dt(o.nextRun), _running ? (e ? 'by the backend schedule' : 'ตามตารางเวลาของ backend') : (e ? 'schedule is off' : 'ตารางเวลาปิดอยู่')),
        ImKpi(e ? 'Files kept' : 'เก็บไฟล์ล่าสุด', '${o.keep}', e ? 'older ones deleted after each backup' : 'เก่ากว่านั้นลบอัตโนมัติหลังสำรอง', warn: o.files.length > o.keep),
        ImKpi(e ? 'Space used' : 'พื้นที่ที่ใช้', _mb(o.size), '${o.files.length} ${e ? 'file(s)' : 'ไฟล์'}'),
      ]),
      sections: [
        (
          0,
          e ? 'Settings' : 'ตั้งค่า',
          kCard(
            title: e ? 'Settings' : 'ตั้งค่า',
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (widget.type == 'daily') ...[
                kNote(e ? 'Days' : 'วัน'),
                const SizedBox(height: 4),
                _chips(e ? enDays : thDays, _days, canSched),
                const SizedBox(height: 10),
                Align(alignment: Alignment.centerLeft, child: timeBtn()),
              ],
              if (widget.type == 'monthly') ...[
                kNote(e ? 'Months' : 'เดือน'),
                const SizedBox(height: 4),
                _chips(e ? enMonths : thMonths, _months, canSched),
                const SizedBox(height: 10),
                Wrap(spacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  SizedBox(
                    width: 150,
                    child: kDd<int>(e ? 'Day of month' : 'วันที่', _dom, [for (var i = 1; i <= 31; i++) DropdownMenuItem(value: i, child: Text('$i'))],
                        canSched ? (v) => setState(() => _dom = v ?? 1) : null, auto: false),
                  ),
                  timeBtn(),
                ]),
              ],
              if (widget.type == 'yearly')
                Wrap(spacing: 10, children: [
                  OutlinedButton.icon(
                    onPressed: canSched
                        ? () async {
                            final d = await showDatePicker(context: context, initialDate: _yearly, firstDate: DateTime(DateTime.now().year - 1), lastDate: DateTime(DateTime.now().year + 5));
                            if (d != null) setState(() => _yearly = d);
                          }
                        : null,
                    icon: const Icon(Icons.event, size: 16),
                    label: Text('${e ? 'Every year on' : 'ทุกปี วันที่'} ${DateFormat('dd/MM').format(_yearly)}'),
                  ),
                  timeBtn(),
                ]),
              if (inst) kNote(e ? 'Runs only when "Back up now" is pressed; pick .backup or .sql each time.' : 'ทำงานเมื่อกด "สำรองทันที" เท่านั้น เลือกไฟล์ .backup หรือ .sql ได้ทุกครั้ง'),
              const SizedBox(height: 12),
              SizedBox(
                width: 260,
                child: TextField(
                  controller: _keep,
                  enabled: _editing,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  onChanged: (_) => setState(() {}),
                  style: const TextStyle(fontSize: ImKit.font),
                  decoration: kDec(e ? 'Keep the latest (files)' : 'เก็บไฟล์ล่าสุด (ไฟล์)', editable: _editing),
                ),
              ),
              const SizedBox(height: 6),
              kNote(e
                  ? 'Default ${o.keepDefault}. Older files of $_dbName are deleted after each successful backup.'
                  : 'ค่าตั้งต้น ${o.keepDefault} ไฟล์ ไฟล์ของ $_dbName ที่เก่ากว่านั้นจะถูกลบหลังสำรองสำเร็จทุกครั้ง'),
              if (_editing && _running && !inst)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: kNote(e ? 'Stop the schedule first to change days/time.' : 'หยุดตารางเวลาก่อนจึงแก้วัน/เวลาได้', color: ImKit.amber),
                ),
            ]),
          ),
        ),
        (
          1,
          e ? 'Files' : 'ไฟล์',
          kCard(
            title: '${e ? 'Backup files' : 'ไฟล์สำรอง'}${widget.title} (${o.files.length})',
            count: e ? 'only files of $_dbName' : 'เฉพาะไฟล์ของ $_dbName',
            padding: EdgeInsets.zero,
            child: kTable(
              [KCol(e ? 'File' : 'ไฟล์', 6), KCol(e ? 'Date' : 'วันที่', 3), KCol(e ? 'Size' : 'ขนาด', 2, num: true), KCol('', 4)],
              [
                for (final f in o.files)
                  [
                    kCell(f.name, mono: true),
                    kCell(_dt(f.mtime)),
                    kCell(_mb(f.size), mono: true),
                    Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                      TextButton(onPressed: () => _download(f), child: Text(e ? 'Download' : 'ดาวน์โหลด', style: const TextStyle(fontSize: 12.5))),
                      TextButton(onPressed: _busy ? null : () => _restore(f), child: Text('Restore', style: TextStyle(fontSize: 12.5, color: _busy ? null : ImKit.amber))),
                      TextButton(onPressed: () => _delete(f), child: Text(AppL10n(e).delete, style: const TextStyle(fontSize: 12.5, color: ImKit.red))),
                    ]),
                  ],
              ],
              minWidth: 700,
              empty: e ? 'No backup files yet' : 'ยังไม่มีไฟล์สำรอง',
            ),
          ),
        ),
      ],
    );
  }
}

/// ยืนยันการแทนที่ข้อมูล — ต้องพิมพ์ "ยืนยัน" / "CONFIRM"
class _TypeConfirmDialog extends StatefulWidget {
  final String title;
  final String message;
  const _TypeConfirmDialog({required this.title, required this.message});

  @override
  State<_TypeConfirmDialog> createState() => _TypeConfirmDialogState();
}

class _TypeConfirmDialogState extends State<_TypeConfirmDialog> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    final word = e ? 'CONFIRM' : 'ยืนยัน';
    final ok = _c.text.trim() == word;
    return AlertDialog(
      title: Row(children: [const Icon(Icons.warning_amber_rounded, color: Colors.red), const SizedBox(width: 8), Expanded(child: Text(widget.title))]),
      content: SizedBox(
        width: 460,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(widget.message, style: const TextStyle(color: ImKit.red)),
          const SizedBox(height: 12),
          TextField(
            controller: _c,
            autofocus: true,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: e ? 'Type $word to continue' : 'พิมพ์ "$word" เพื่อดำเนินการ', border: const OutlineInputBorder(), isDense: true),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(AppL10n(e).cancel)),
        FilledButton(style: FilledButton.styleFrom(backgroundColor: Colors.red), onPressed: ok ? () => Navigator.pop(context, true) : null, child: const Text('Restore')),
      ],
    );
  }
}

/// Restore จากไฟล์ที่อัปโหลด — ปลายทาง = ฐานที่ใช้อยู่ (ผู้พัฒนาระบบเลือกฐานอื่นได้)
class _UploadRestoreDialog extends StatefulWidget {
  final String currentDb;
  final bool isDeveloper;
  const _UploadRestoreDialog({required this.currentDb, required this.isDeveloper});

  @override
  State<_UploadRestoreDialog> createState() => _UploadRestoreDialogState();
}

class _UploadRestoreDialogState extends State<_UploadRestoreDialog> {
  PlatformFile? _file;
  late String _target = widget.currentDb;
  List<String> _dbs = [];
  bool _busy = false;
  final _c = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (widget.isDeveloper) {
      AuthService().fetchDatabases().then((d) {
        if (mounted) setState(() => _dbs = d);
      }).catchError((_) {});
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    setState(() => _busy = true);
    try {
      final r = await BackupService().restoreFromUpload(_file!, _target);
      if (mounted) Navigator.pop(context, r);
    } catch (ex) {
      if (mounted) {
        setState(() => _busy = false);
        showRestoreError(context, ex);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    final word = e ? 'CONFIRM' : 'ยืนยัน';
    final ready = _file != null && _c.text.trim() == word && !_busy;
    return AlertDialog(
      title: Text(e ? 'Restore from a file' : 'Restore จากไฟล์'),
      content: SizedBox(
        width: 480,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text(_file?.name ?? (e ? 'No file selected (.backup or .sql)' : 'ยังไม่ได้เลือกไฟล์ (.backup หรือ .sql)'),
                  overflow: TextOverflow.ellipsis, style: TextStyle(color: _file == null ? ImKit.ink3 : null)),
            ),
            OutlinedButton.icon(
              onPressed: _busy
                  ? null
                  : () async {
                      final r = await FilePicker.platform.pickFiles(type: FileType.any, withData: kIsWeb);
                      if (r != null && r.files.isNotEmpty) setState(() => _file = r.files.first);
                    },
              icon: const Icon(Icons.folder_open, size: 16),
              label: Text(e ? 'Browse' : 'เลือกไฟล์'),
            ),
          ]),
          const SizedBox(height: 12),
          if (widget.isDeveloper)
            DropdownButtonFormField<String>(
              isExpanded: true,
              value: _dbs.contains(_target) || _dbs.isEmpty ? _target : null,
              decoration: InputDecoration(labelText: e ? 'Target database' : 'ฐานข้อมูลปลายทาง', border: const OutlineInputBorder(), isDense: true),
              items: [for (final d in (_dbs.isEmpty ? [_target] : _dbs)) DropdownMenuItem(value: d, child: Text(d == widget.currentDb ? '$d (${e ? 'current' : 'ที่ใช้อยู่'})' : d))],
              onChanged: _busy ? null : (v) => setState(() => _target = v ?? widget.currentDb),
            )
          else
            Text('${e ? 'Target database' : 'ฐานข้อมูลปลายทาง'}: ${widget.currentDb}', style: const TextStyle(fontWeight: FontWeight.w600)),
          if (!widget.isDeveloper)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(e ? 'Restoring into another database is for developers only.' : 'restore ไปฐานข้อมูลอื่นได้เฉพาะผู้พัฒนาระบบ', style: const TextStyle(fontSize: 12, color: ImKit.ink3)),
            ),
          const SizedBox(height: 12),
          Text(e ? 'All data in "$_target" will be replaced.' : 'ข้อมูลทั้งหมดใน "$_target" จะถูกแทนที่', style: const TextStyle(color: ImKit.red, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          TextField(
            controller: _c,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: e ? 'Type $word to continue' : 'พิมพ์ "$word" เพื่อดำเนินการ', border: const OutlineInputBorder(), isDense: true),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: Text(AppL10n(e).cancel)),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Colors.red),
          onPressed: ready ? _go : null,
          child: Text(_busy ? (e ? 'Restoring...' : 'กำลัง Restore...') : 'Restore'),
        ),
      ],
    );
  }
}

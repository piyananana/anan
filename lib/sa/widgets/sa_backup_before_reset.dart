// lib/sa/widgets/sa_backup_before_reset.dart — "สำรองล่าสุด" + ปุ่ม "สำรองก่อนล้าง" ของหน้าล้างข้อมูล (user 2026-11-29)
// ใช้สำรองทันทีแบบเดิม (/backup/instant) แล้วรอจนเสร็จ — ไฟล์อยู่ในหน้าสำรอง/เรียกคืนข้อมูล
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../services/sa_backup_service.dart';
import '../services/sa_language_provider.dart';
import '../utils/sa_menu_theme.dart';

class SaBackupBeforeReset extends StatefulWidget {
  const SaBackupBeforeReset({super.key});

  @override
  State<SaBackupBeforeReset> createState() => SaBackupBeforeResetState();
}

class SaBackupBeforeResetState extends State<SaBackupBeforeReset> {
  final _svc = BackupService();
  DateTime? _last;
  bool _running = false;
  bool _loaded = false;
  String? _err;
  Timer? _poll;

  /// สำรองล่าสุดภายในวันนี้หรือไม่ (ใช้เตือนก่อนล้าง)
  bool get backedUpToday {
    final l = _last;
    if (l == null) return false;
    final n = DateTime.now();
    return l.year == n.year && l.month == n.month && l.day == n.day;
  }

  DateTime? get lastBackup => _last;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final j = await _svc.fetchOverview();
      DateTime? last;
      for (final t in ((j['types'] as Map?) ?? {}).values) {
        for (final f in ((t as Map)['files'] as List? ?? [])) {
          final d = DateTime.tryParse('${f['mtime']}')?.toLocal();
          if (d != null && (last == null || d.isAfter(last))) last = d;
        }
      }
      if (mounted) {
        setState(() {
          _last = last;
          _loaded = true;
          _err = null;
        });
      }
    } catch (ex) {
      if (mounted) {
        setState(() {
          _loaded = true;
          _err = ex.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  bool get running => _running;

  /// สำรองทันทีแล้วรอจนเสร็จ — true = สำเร็จ (ใช้กับ "สำรองข้อมูลก่อนล้าง" ของหน้าล้างข้อมูลหลัก 2026-12-01)
  Future<bool> backupAndWait() => _backup();

  Future<bool> _backup() async {
    final e = context.read<LanguageProvider>().isEnglish;
    final done = Completer<bool>();
    setState(() => _running = true);
    try {
      await _svc.startInstantBackup();
      _poll?.cancel();
      _poll = Timer.periodic(const Duration(seconds: 3), (_) async {
        try {
          final s = await _svc.checkInstantBackupStatus();
          if (s['isRunning'] == true) return;
          _poll?.cancel();
          await _load();
          final ok = '${s['status']}' == 'สำเร็จ';
          if (!done.isCompleted) done.complete(ok);
          if (!mounted) return;
          setState(() => _running = false);
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(ok ? (e ? 'Backup completed' : 'สำรองข้อมูลเรียบร้อย') : (e ? 'Backup failed: ${s['status']}' : 'สำรองไม่สำเร็จ: ${s['status']}')),
            backgroundColor: ok ? Colors.green : Colors.red,
          ));
        } catch (_) {}
      });
    } catch (ex) {
      if (!done.isCompleted) done.complete(false);
      if (mounted) {
        setState(() => _running = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
      }
    }
    return done.future;
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    final ink = ScreenTheme.of(context).ink;
    final today = backedUpToday;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: today ? ScreenTheme.of(context).soft : const Color(0xFFFFF8F7),
        border: Border.all(color: today ? Colors.transparent : const Color(0xFFF3C0BB)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(e ? 'Latest backup' : 'สำรองล่าสุด', style: const TextStyle(fontSize: 12, color: ImKit.ink2)),
            Text(
              !_loaded ? '…' : (_last == null ? (e ? 'none' : 'ยังไม่มี') : DateFormat('dd/MM/yyyy HH:mm').format(_last!)),
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: today ? ink : ImKit.red),
            ),
            Text(_err ?? (today ? (e ? 'backed up today' : 'สำรองแล้ววันนี้') : (e ? 'back up before clearing' : 'ควรสำรองก่อนล้าง')),
                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
          ]),
        ),
        const SizedBox(width: 8),
        OutlinedButton.icon(
          onPressed: _running ? null : _backup,
          icon: _running ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.backup_outlined, size: 16),
          label: Text(_running ? (e ? 'Backing up...' : 'กำลังสำรอง...') : (e ? 'Back up first' : 'สำรองก่อนล้าง')),
        ),
      ]),
    );
  }
}

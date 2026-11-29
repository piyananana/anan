// lib/sa/screens/sa_password_policy_screen.dart — ความปลอดภัยรหัสผ่าน แบบ B ของ IM (user 2026-11-29)
//   ค่าเดียวของระบบ ไม่มีแผงซ้าย เปิดมาเป็นโหมดดู กดแก้ไขแล้วบันทึกที่แถบหัว (แบบหน้าบริษัท)
//   ตัวเลขสรุป: รหัสผ่านหมดอายุแล้ว / ใกล้หมดอายุ + ตัวอย่างรหัสที่ผ่าน + บอกผลกระทบก่อนบันทึกเมื่อลดอายุรหัสผ่าน
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../models/sa_master_summary.dart';
import '../models/sa_password_policy.dart';
import '../models/sa_user.dart';
import '../services/sa_inactivity_service.dart';
import '../services/sa_language_provider.dart';
import '../services/sa_password_policy_service.dart';
import '../services/sa_user_service.dart';
import '../utils/sa_app_l10n.dart';
import '../utils/sa_menu_scope.dart';
import '../utils/sa_menu_theme.dart';
import '../widgets/sa_doc_appbar_actions.dart';

class PasswordPolicyScreen extends StatefulWidget {
  const PasswordPolicyScreen({super.key});

  @override
  State<PasswordPolicyScreen> createState() => _PasswordPolicyScreenState();
}

class _PasswordPolicyScreenState extends State<PasswordPolicyScreen> with AutomaticKeepAliveClientMixin, ImMasterKit {
  final _minLen = TextEditingController();
  final _history = TextEditingController();
  final _expiry = TextEditingController();
  final _notify = TextEditingController();
  final _timeout = TextEditingController();
  bool _upper = false, _lower = false, _digits = false, _special = false, _force = false;
  String _session = 'dialog';
  PasswordPolicy? _saved;
  List<User> _users = [];
  SaUserUsageSet? _usage;
  bool _loading = true;
  bool _editing = false;
  bool _saving = false;
  String? _error;
  bool _isEnglish = false;

  @override
  bool get wantKeepAlive => true;
  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => !_editing;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_minLen, _history, _expiry, _notify, _timeout]) {
      c.dispose();
    }
    super.dispose();
  }

  void _fill(PasswordPolicy p) {
    _minLen.text = '${p.minLength}';
    _history.text = '${p.passwordHistoryCount}';
    _expiry.text = '${p.passwordExpiryDays}';
    _notify.text = '${p.passwordNotificationDays}';
    _timeout.text = '${p.sessionTimeoutMinutes}';
    _upper = p.requireUppercase;
    _lower = p.requireLowercase;
    _digits = p.requireDigits;
    _special = p.requireSpecialChars;
    _force = p.forcePasswordChangeOnExpiry;
    _session = p.singleSessionMode;
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final p = await PasswordPolicyService().getPasswordPolicy();
      if (!mounted) return;
      setState(() {
        _saved = p;
        _fill(p);
      });
    } catch (ex) {
      if (mounted) setState(() => _error = ex.toString().replaceFirst('Exception: ', ''));
    }
    try {
      final svc = UserService();
      final u = await svc.fetchUsers();
      final s = await svc.fetchUsage();
      if (mounted) {
        setState(() {
          _users = u.where((x) => x.status == 'active').toList();
          _usage = s;
        });
      }
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  int _n(TextEditingController c, int def) => int.tryParse(c.text.trim()) ?? def;

  PasswordPolicy _current() => PasswordPolicy(
        minLength: _n(_minLen, 8),
        requireUppercase: _upper,
        requireLowercase: _lower,
        requireDigits: _digits,
        requireSpecialChars: _special,
        passwordHistoryCount: _n(_history, 0),
        passwordExpiryDays: _n(_expiry, 90),
        passwordNotificationDays: _n(_notify, 7),
        forcePasswordChangeOnExpiry: _force,
        sessionTimeoutMinutes: _n(_timeout, 5),
        singleSessionMode: _session,
      );

  String _fp(PasswordPolicy p) => jsonEncode([
        p.minLength, p.requireUppercase, p.requireLowercase, p.requireDigits, p.requireSpecialChars, p.passwordHistoryCount, //
        p.passwordExpiryDays, p.passwordNotificationDays, p.forcePasswordChangeOnExpiry, p.sessionTimeoutMinutes, p.singleSessionMode,
      ]);

  bool get isDirty => _editing && _saved != null && _fp(_current()) != _fp(_saved!);

  /// (หมดอายุแล้ว, ใกล้หมดอายุ) ของผู้ใช้ที่ใช้งานอยู่ ตามอายุรหัสผ่าน/วันแจ้งเตือนที่ให้มา
  (int, int) _expiryCounts(int days, int notify) {
    var expired = 0, soon = 0;
    final now = DateTime.now();
    for (final u in _users) {
      final exp = saPasswordExpiry(_usage?.users[u.id]?.passwordChangedAt, days);
      if (exp == null) continue;
      final left = exp.difference(now).inDays;
      if (exp.isBefore(now)) {
        expired++;
      } else if (left <= notify) {
        soon++;
      }
    }
    return (expired, soon);
  }

  String _sample() {
    final len = _n(_minLen, 8).clamp(1, 32);
    var s = '${_upper || !_lower ? 'A' : 'a'}nan${_special ? '@' : ''}${_digits ? '2569' : ''}';
    while (s.length < len) {
      s += _upper && !_lower ? 'X' : 'x';
    }
    return s;
  }

  String? _validate(bool e) {
    final min = int.tryParse(_minLen.text.trim());
    final exp = int.tryParse(_expiry.text.trim());
    final noti = int.tryParse(_notify.text.trim());
    final hist = int.tryParse(_history.text.trim());
    final to = int.tryParse(_timeout.text.trim());
    if (min == null || min < 1 || min > 128) return e ? 'Minimum length must be 1–128' : 'ความยาวขั้นต่ำต้องอยู่ระหว่าง 1–128';
    if (hist == null || hist < 0 || hist > 24) return e ? 'Password history must be 0–24' : 'ห้ามใช้ซ้ำย้อนหลังต้องอยู่ระหว่าง 0–24 ครั้ง';
    if (exp == null || exp < 1 || exp > 3650) return e ? 'Password age must be 1–3650 days' : 'อายุรหัสผ่านต้องอยู่ระหว่าง 1–3650 วัน';
    if (noti == null || noti < 0 || noti >= exp) return e ? 'Warn-before days must be less than the password age' : 'แจ้งเตือนก่อน (วัน) ต้องน้อยกว่าอายุรหัสผ่าน';
    if (to == null || to < 1 || to > 600) return e ? 'Idle timeout must be 1–600 minutes' : 'หมดเวลาเมื่อไม่ใช้งานต้องอยู่ระหว่าง 1–600 นาที';
    return null;
  }

  Future<void> _save() async {
    final e = _isEnglish;
    final err = _validate(e);
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err), backgroundColor: Colors.red));
      return;
    }
    final p = _current();
    final old = _saved!;
    if (p.passwordExpiryDays < old.passwordExpiryDays) {
      final before = _expiryCounts(old.passwordExpiryDays, old.passwordNotificationDays).$1;
      final after = _expiryCounts(p.passwordExpiryDays, p.passwordNotificationDays).$1;
      if (after > before) {
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(e ? 'Shorter password age' : 'ลดอายุรหัสผ่าน'),
            content: Text(e
                ? 'With ${p.passwordExpiryDays} days, ${after - before} more active user(s) have an expired password right away${p.forcePasswordChangeOnExpiry ? ' and must change it at next login' : ''}.'
                : 'ถ้าใช้อายุ ${p.passwordExpiryDays} วัน จะมีผู้ใช้หมดอายุทันทีเพิ่ม ${after - before} คน${p.forcePasswordChangeOnExpiry ? ' และต้องเปลี่ยนรหัสผ่านตอนเข้าใช้ครั้งถัดไป' : ''}'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppL10n(e).cancel)),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(AppL10n(e).save)),
            ],
          ),
        );
        if (ok != true) return;
      }
    }
    setState(() => _saving = true);
    try {
      await PasswordPolicyService().updatePasswordPolicy(p);
      InactivityService().configure(p.sessionTimeoutMinutes);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'Password policy saved' : 'บันทึกการตั้งค่ารหัสผ่านสำเร็จ')));
      setState(() {
        _saving = false;
        _editing = false;
      });
      await _load();
    } catch (ex) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    }
  }

  Future<void> _cancel() async {
    if (isDirty && !await confirmDiscardChanges(context, _isEnglish)) return;
    setState(() {
      _editing = false;
      if (_saved != null) _fill(_saved!);
    });
  }

  Widget _num(String label, TextEditingController c) => TextField(
        controller: c,
        enabled: _editing,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        onChanged: (_) => setState(() {}),
        style: const TextStyle(fontSize: ImKit.font),
        decoration: kDec(label, editable: _editing),
      );

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final canEdit = MenuScope.of(context)?.canEdit ?? true;
    final ink = ScreenTheme.of(context).ink;
    Widget body;
    if (_loading && _saved == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_error != null && _saved == null) {
      body = Center(child: Text(_error!, style: const TextStyle(color: ImKit.red)));
    } else {
      final p = _current();
      final (expired, soon) = _expiryCounts(_saved!.passwordExpiryDays, _saved!.passwordNotificationDays);
      final (expNew, _) = _expiryCounts(p.passwordExpiryDays, p.passwordNotificationDays);
      final rules = [
        if (p.requireUppercase) e ? 'upper' : 'ใหญ่',
        if (p.requireLowercase) e ? 'lower' : 'เล็ก',
        if (p.requireDigits) e ? 'digit' : 'ตัวเลข',
        if (p.requireSpecialChars) e ? 'special' : 'พิเศษ',
      ];
      final acts = _editing
          ? kStdActs(saving: _saving, onClose: () {}, onCancel: _cancel, onSave: _save)
          : [if (canEdit) DocBarAction(e ? 'Edit' : 'แก้ไข', () => setState(() => _editing = true), fg: Colors.white, bg: ink, primary: true)];
      body = kPage(
        header: kHeaderBar(
          title: e ? 'Password and login policy' : 'นโยบายรหัสผ่านและการเข้าใช้',
          badges: [Text(e ? 'applies to every user' : 'ใช้กับผู้ใช้ทุกคน', style: const TextStyle(color: Colors.white70, fontSize: 12)), if (_editing) kEditingBadge()],
          acts: acts,
          busy: _saving,
        ),
        top: kKpis([
          ImKpi(e ? 'Password age' : 'อายุรหัสผ่าน', '${_saved!.passwordExpiryDays} ${e ? 'days' : 'วัน'}', e ? 'warn ${_saved!.passwordNotificationDays} days before' : 'แจ้งเตือนก่อน ${_saved!.passwordNotificationDays} วัน'),
          ImKpi(e ? 'Expired passwords' : 'รหัสผ่านหมดอายุแล้ว', '$expired ${e ? '' : 'คน'}'.trim(), e ? '$soon expiring soon' : 'ใกล้หมดอายุ $soon คน', warn: expired > 0),
          ImKpi(e ? 'Idle timeout' : 'หมดเวลาเมื่อไม่ใช้งาน', '${_saved!.sessionTimeoutMinutes} ${e ? 'min' : 'นาที'}',
              _saved!.singleSessionMode == 'force' ? (e ? '1 device (log out the old one)' : 'Login ได้ 1 เครื่อง (ให้เครื่องเก่าออก)') : (e ? '1 device (ask first)' : 'Login ได้ 1 เครื่อง (ถามก่อน)')),
          ImKpi(e ? 'Complexity' : 'ความซับซ้อน', '${_saved!.minLength} ${e ? 'chars' : 'ตัว'}', rules.isEmpty ? (e ? 'no character rules' : 'ไม่บังคับชนิดตัวอักษร') : rules.join(' · ')),
        ], loading: _loading && _users.isEmpty),
        sections: [
          (
            0,
            e ? 'Settings' : 'ตั้งค่า',
            kCard(
              title: e ? 'Settings' : 'ตั้งค่า',
              child: kGroups([
                kGroup(1, e ? 'Password' : 'รหัสผ่าน', ImKit.gDoc, [
                  kRow([_num(e ? 'Minimum length' : 'ความยาวขั้นต่ำ', _minLen), _num(e ? 'No reuse of last (times)' : 'ห้ามใช้ซ้ำย้อนหลัง (ครั้ง)', _history)]),
                  const SizedBox(height: 10),
                  kRow([_num(e ? 'Password age (days)' : 'อายุรหัสผ่าน (วัน)', _expiry), _num(e ? 'Warn before (days)' : 'แจ้งเตือนก่อน (วัน)', _notify)]),
                  const SizedBox(height: 10),
                  kChecks([
                    kCk(e ? 'Uppercase' : 'ตัวพิมพ์ใหญ่', _upper, _editing ? (v) => setState(() => _upper = v) : null),
                    kCk(e ? 'Lowercase' : 'ตัวพิมพ์เล็ก', _lower, _editing ? (v) => setState(() => _lower = v) : null),
                    kCk(e ? 'Digits' : 'ตัวเลข', _digits, _editing ? (v) => setState(() => _digits = v) : null),
                    kCk(e ? 'Special characters' : 'อักขระพิเศษ', _special, _editing ? (v) => setState(() => _special = v) : null),
                    kCk(e ? 'Force change when expired' : 'บังคับเปลี่ยนเมื่อหมดอายุ', _force, _editing ? (v) => setState(() => _force = v) : null),
                  ]),
                  const SizedBox(height: 8),
                  kNote(
                      [
                        '${e ? 'Example that passes' : 'ตัวอย่างรหัสที่ผ่าน'}: ${_sample()}',
                        if (_editing && p.passwordExpiryDays < _saved!.passwordExpiryDays && expNew > expired)
                          e ? 'with ${p.passwordExpiryDays} days, ${expNew - expired} more user(s) expire right away' : 'ถ้าลดอายุเป็น ${p.passwordExpiryDays} วัน จะมีผู้ใช้หมดอายุทันทีเพิ่ม ${expNew - expired} คน',
                      ].join(' · '),
                      color: _editing && p.passwordExpiryDays < _saved!.passwordExpiryDays && expNew > expired ? ImKit.amber : ImKit.ink3),
                ]),
                kGroup(2, e ? 'Login (session)' : 'การเข้าใช้ (Session)', ImKit.gParty, [
                  kRow([
                    _num(e ? 'Idle timeout (minutes)' : 'หมดเวลาเมื่อไม่ใช้งาน (นาที)', _timeout),
                    kDd<String>(e ? 'Concurrent login' : 'Login พร้อมกัน', _session, [
                      DropdownMenuItem(value: 'dialog', child: Text(e ? 'Ask before logging out the old device' : 'ถามก่อน Logout เครื่องเก่า')),
                      DropdownMenuItem(value: 'force', child: Text(e ? 'Log out the old device right away' : 'ให้เครื่องเก่าออกทันที')),
                    ], _editing ? (v) => setState(() => _session = v ?? 'dialog') : null, auto: false),
                  ]),
                  const SizedBox(height: 8),
                  kNote(e ? 'Each user can be logged in on one device at a time.' : 'ผู้ใช้แต่ละคน Login ได้ครั้งละ 1 เครื่อง'),
                ]),
              ]),
            ),
          ),
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const MenuTitle(),
        backgroundColor: ScreenTheme.of(context).bar,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: e ? 'Refresh' : 'รีเฟรช',
            onPressed: _saving
                ? null
                : () async {
                    if (isDirty && !await confirmDiscardChanges(context, e)) return;
                    _editing = false;
                    _load();
                  },
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: body,
    );
  }
}

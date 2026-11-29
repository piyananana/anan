// lib/sa/screens/sa_smtp_config_screen.dart — ตั้งค่าอีเมล (SMTP) แบบ B ของ IM (user 2026-11-29)
//   ค่าเดียวของระบบ เปิดมาเป็นโหมดดู กดแก้ไขแล้วบันทึกที่แถบหัว
//   ยังไม่มีส่วนไหนของระบบส่งอีเมลด้วยค่านี้ (backend ไม่มีโค้ดส่งเมล) — จึงยังไม่มีปุ่มทดสอบส่ง
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../models/sa_smtp_config.dart';
import '../services/sa_language_provider.dart';
import '../services/sa_smtp_config_service.dart';
import '../utils/sa_menu_scope.dart';
import '../utils/sa_menu_theme.dart';
import '../widgets/sa_doc_appbar_actions.dart';

class SaSmtpConfigScreen extends StatefulWidget {
  const SaSmtpConfigScreen({super.key});

  @override
  State<SaSmtpConfigScreen> createState() => _SaSmtpConfigScreenState();
}

class _SaSmtpConfigScreenState extends State<SaSmtpConfigScreen> with AutomaticKeepAliveClientMixin, ImMasterKit {
  final _svc = SaSmtpConfigService();
  final _host = TextEditingController();
  final _port = TextEditingController(text: '587');
  final _user = TextEditingController();
  final _pass = TextEditingController();
  final _fromEmail = TextEditingController();
  final _fromName = TextEditingController();
  bool _tls = true;
  bool _active = true;
  bool _obscure = true;
  SaSmtpConfig? _config;
  bool _loading = true;
  bool _editing = false;
  bool _saving = false;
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
    for (final c in [_host, _port, _user, _pass, _fromEmail, _fromName]) {
      c.dispose();
    }
    super.dispose();
  }

  void _fill(SaSmtpConfig? c) {
    _host.text = c?.host ?? '';
    _port.text = '${c?.port ?? 587}';
    _user.text = c?.username ?? '';
    _fromEmail.text = c?.fromEmail ?? '';
    _fromName.text = c?.fromName ?? '';
    _pass.clear();
    _tls = c?.useTls ?? true;
    _active = c?.isActive ?? true;
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final c = await _svc.getConfig();
      if (mounted) {
        setState(() {
          _config = c;
          _fill(c);
        });
      }
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex'), backgroundColor: Colors.red));
    }
    if (mounted) setState(() => _loading = false);
  }

  String _fp() => jsonEncode([_host.text.trim(), _port.text.trim(), _user.text.trim(), _fromEmail.text.trim(), _fromName.text.trim(), _tls, _active, _pass.text.isNotEmpty]);
  String _fpSaved() => jsonEncode([_config?.host ?? '', '${_config?.port ?? 587}', _config?.username ?? '', _config?.fromEmail ?? '', _config?.fromName ?? '', _config?.useTls ?? true, _config?.isActive ?? true, false]);
  bool get isDirty => _editing && _fp() != _fpSaved();

  bool _isEmail(String s) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(s);

  Future<void> _save() async {
    final e = _isEnglish;
    final port = int.tryParse(_port.text.trim());
    String? err;
    if (_host.text.trim().isEmpty) err = e ? 'Host is required' : 'กรุณาระบุ Host';
    if (err == null && (port == null || port < 1 || port > 65535)) err = e ? 'Port must be 1–65535' : 'Port ต้องอยู่ระหว่าง 1–65535';
    if (err == null && _fromEmail.text.trim().isNotEmpty && !_isEmail(_fromEmail.text.trim())) err = e ? 'Sender email is not valid' : 'อีเมลผู้ส่งไม่ถูกต้อง';
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err), backgroundColor: Colors.red));
      return;
    }
    setState(() => _saving = true);
    try {
      String? opt(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
      final saved = await _svc.upsertConfig(
        SaSmtpConfig(id: _config?.id, host: _host.text.trim(), port: port!, username: opt(_user), fromEmail: opt(_fromEmail), fromName: opt(_fromName), useTls: _tls, isActive: _active),
        newPassword: _pass.text.isNotEmpty ? _pass.text : null,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'SMTP settings saved' : 'บันทึกการตั้งค่า SMTP สำเร็จ')));
      setState(() {
        _config = saved;
        _fill(saved);
        _saving = false;
        _editing = false;
      });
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
      _fill(_config);
    });
  }

  Widget _txt(String label, TextEditingController c, {bool digits = false}) => TextField(
        controller: c,
        enabled: _editing,
        keyboardType: digits ? TextInputType.number : TextInputType.text,
        inputFormatters: digits ? [FilteringTextInputFormatter.digitsOnly] : null,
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
    final set = (_config?.host ?? '').isNotEmpty;
    Widget body;
    if (_loading && _config == null && !_editing) {
      body = const Center(child: CircularProgressIndicator());
    } else {
      body = kPage(
        header: kHeaderBar(
          title: e ? 'Mail server' : 'เซิร์ฟเวอร์อีเมล',
          badges: [
            !set
                ? ImKit.chip(e ? 'Not set' : 'ยังไม่ได้ตั้ง', ImKit.goldSoft, ImKit.amber)
                : (_config!.isActive ? ImKit.chip(e ? 'Active' : 'ใช้งาน', ImKit.okSoft, ImKit.ok) : ImKit.chip(e ? 'Inactive' : 'หยุดใช้', ImKit.ro, ImKit.ink2)),
            if (_editing) kEditingBadge(),
          ],
          acts: _editing
              ? kStdActs(saving: _saving, onClose: () {}, onCancel: _cancel, onSave: _save)
              : [if (canEdit) DocBarAction(e ? 'Edit' : 'แก้ไข', () => setState(() => _editing = true), fg: Colors.white, bg: ink, primary: true)],
          busy: _saving,
        ),
        top: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: ImKit.blueSoft, borderRadius: BorderRadius.circular(8)),
          child: Text(
            e
                ? 'Nothing in the system sends email with these settings yet. They will be used when email sending is added (e.g. sending invoices, forgotten password).'
                : 'ยังไม่มีส่วนไหนในระบบส่งอีเมลด้วยค่านี้ ค่าที่บันทึกจะใช้เมื่อเพิ่มการส่งอีเมล (เช่น ส่งใบแจ้งหนี้ ลืมรหัสผ่าน) ในอนาคต',
            style: const TextStyle(fontSize: 12.5, color: ImKit.blue),
          ),
        ),
        sections: [
          (
            0,
            e ? 'Settings' : 'ตั้งค่า',
            kCard(
              title: e ? 'Settings' : 'ตั้งค่า',
              child: kGroups([
                kGroup(1, e ? 'Server' : 'เซิร์ฟเวอร์', ImKit.gDoc, [
                  kRow([_txt('Host *', _host), _txt('Port *', _port, digits: true)], [3, 1]),
                  const SizedBox(height: 10),
                  kRow([
                    _txt(e ? 'Username' : 'ผู้ใช้', _user),
                    TextField(
                      controller: _pass,
                      enabled: _editing,
                      obscureText: _obscure,
                      onChanged: (_) => setState(() {}),
                      style: const TextStyle(fontSize: ImKit.font),
                      decoration: kDec(e ? 'Password' : 'รหัสผ่าน', editable: _editing).copyWith(
                        hintText: _config != null ? (e ? 'blank = keep the saved password' : 'เว้นว่างเพื่อคงรหัสผ่านเดิม') : null,
                        suffixIcon: _editing ? IconButton(icon: Icon(_obscure ? Icons.visibility_off : Icons.visibility, size: 16), onPressed: () => setState(() => _obscure = !_obscure)) : null,
                      ),
                    ),
                  ]),
                  const SizedBox(height: 10),
                  kChecks([
                    kCk(e ? 'Use TLS' : 'ใช้ TLS', _tls, _editing ? (v) => setState(() => _tls = v) : null),
                    kCk(e ? 'Active' : 'ใช้งาน', _active, _editing ? (v) => setState(() => _active = v) : null),
                  ]),
                ]),
                kGroup(2, e ? 'Sender' : 'ผู้ส่ง', ImKit.gParty, [
                  kRow([_txt(e ? 'Sender email' : 'อีเมลผู้ส่ง', _fromEmail), _txt(e ? 'Sender name' : 'ชื่อผู้ส่ง', _fromName)]),
                  const SizedBox(height: 8),
                  kNote(e ? 'Port 587 = STARTTLS, 465 = SSL.' : 'Port 587 = STARTTLS, 465 = SSL'),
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

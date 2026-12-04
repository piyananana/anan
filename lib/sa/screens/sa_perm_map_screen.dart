// lib/sa/screens/sa_perm_map_screen.dart — ตรวจตารางจับคู่สิทธิ์ API (ผู้พัฒนาระบบเท่านั้น) แบบ B ของ IM
// user 2026-12-04 (project_system_review_2026_12 ข้อ 3, mock https://claude.ai/artifact/XzTvfhamAvbCxtb5jPeXkb)
//   - โหมดของฐานข้อมูลนี้: บันทึกอย่างเดียว (log) / บังคับ (enforce)
//   - สรุปต่อโมดูล: เส้นเขียนข้อมูล จับคู่แล้ว ยกเว้น ไม่ใช้แล้ว ยังไม่จับคู่ + ปฏิเสธ 7 วันล่าสุด
//   - ทุกเส้นที่ตรวจ (เขียนข้อมูล + GET อ่อนไหว) พร้อมสิทธิ์ที่ต้องมีและเมนูที่จับคู่
//   - การปฏิเสธล่าสุด (sa_perm_denial_log)
//   backend: GET /perm/overview, GET /perm/denials, PUT /perm/setting
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:anan/config/api_http.dart' as http;
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../config/app_config.dart';
import '../../im/widgets/im_master_kit.dart';
import '../services/sa_auth_service.dart';
import '../services/sa_language_provider.dart';
import '../utils/sa_menu_scope.dart';
import '../utils/sa_menu_theme.dart';

class SaPermMapScreen extends StatefulWidget {
  const SaPermMapScreen({super.key});

  @override
  State<SaPermMapScreen> createState() => _SaPermMapScreenState();
}

class _SaPermMapScreenState extends State<SaPermMapScreen> with ImMasterKit {
  static const String _base = '${AppConfig.apiSa}/perm';
  bool _isEnglish = false;
  bool _loading = false;
  bool _saving = false;
  String? _error;
  String _mode = 'log';
  List<Map<String, dynamic>> _modules = [];
  List<Map<String, dynamic>> _routes = [];
  List<Map<String, dynamic>> _denials = [];
  String _status = 'all'; // all / unmapped / unused / exempt / sensitive
  String? _module;
  final _search = TextEditingController();
  final _fmt = DateFormat('dd/MM/yyyy HH:mm');

  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => false;

  bool get _isDev => AuthService().currentUser?.userType == 'developer';

  @override
  void initState() {
    super.initState();
    if (_isDev) _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final h = await AuthService().getAuthHeader();
      final r1 = await http.get(Uri.parse('$_base/overview'), headers: h);
      final r2 = await http.get(Uri.parse('$_base/denials').replace(queryParameters: {'days': '7', 'limit': '300'}), headers: h);
      if (r1.statusCode != 200) throw Exception(json.decode(r1.body)['message'] ?? r1.statusCode);
      if (r2.statusCode != 200) throw Exception(json.decode(r2.body)['message'] ?? r2.statusCode);
      final o = json.decode(r1.body) as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _mode = '${o['mode']}';
        _modules = (o['modules'] as List).cast<Map<String, dynamic>>();
        _routes = (o['routes'] as List).cast<Map<String, dynamic>>();
        _denials = (json.decode(r2.body) as List).cast<Map<String, dynamic>>();
      });
    } catch (ex) {
      if (mounted) setState(() => _error = '$ex');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _setMode(String mode) async {
    final e = _isEnglish;
    if (mode == _mode) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(mode == 'enforce' ? (e ? 'Enforce permissions?' : 'เปลี่ยนเป็นบังคับใช้?') : (e ? 'Log only?' : 'เปลี่ยนเป็นบันทึกอย่างเดียว?')),
        content: Text(mode == 'enforce'
            ? (e
                ? 'Requests without the menu permission will be rejected (403) for every user except developers. Check the denial log first.'
                : 'คำขอที่ไม่มีสิทธิ์ตามเมนูจะถูกปฏิเสธ (403) สำหรับผู้ใช้ทุกคนยกเว้นผู้พัฒนาระบบ — ควรตรวจรายการปฏิเสธก่อน')
            : (e ? 'Requests are allowed and only logged.' : 'คำขอจะผ่านทั้งหมด และบันทึกรายการที่ไม่มีสิทธิ์ไว้อย่างเดียว')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(e ? 'Confirm' : 'ยืนยัน')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _saving = true);
    try {
      final r = await http.put(Uri.parse('$_base/setting'), headers: await AuthService().getAuthHeader(), body: json.encode({'mode': mode}));
      if (r.statusCode != 200) throw Exception(json.decode(r.body)['message'] ?? r.statusCode);
      if (mounted) setState(() => _mode = mode);
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex'), backgroundColor: ImKit.red));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // ── ป้าย ───────────────────────────────────────────────────────────────────
  Widget _statusChip(String s, bool e) => switch (s) {
        'mapped' => ImKit.chip(e ? 'Mapped' : 'จับคู่แล้ว', ImKit.okSoft, ImKit.ok),
        'exempt' => ImKit.chip(e ? 'Exempt' : 'ยกเว้น', ImKit.blueSoft, ImKit.blue),
        'unused' => ImKit.chip(e ? 'Unused' : 'ไม่ใช้แล้ว', ImKit.ro, ImKit.ink2),
        _ => ImKit.chip(e ? 'Unmapped' : 'ยังไม่จับคู่', ImKit.redSoft, ImKit.red),
      };

  String _actionLabel(String a, bool e) => switch (a) {
        'view' => e ? 'View' : 'ดู',
        'create' => e ? 'Create' : 'เพิ่ม',
        'edit' => e ? 'Edit' : 'แก้ไข',
        'delete' => e ? 'Delete' : 'ลบ',
        'approve' => e ? 'Approve' : 'อนุมัติ',
        _ => a,
      };

  String _screens(Map<String, dynamic> r, bool e) => (r['screens'] as List)
      .map((s) => (e ? s['name_en'] : s['name']) ?? s['target'])
      .toSet()
      .join(', ');

  List<Map<String, dynamic>> get _filtered {
    final q = _search.text.trim().toLowerCase();
    return _routes.where((r) {
      if (_module != null && r['module'] != _module) return false;
      if (_status == 'sensitive' && r['sensitive'] != true) return false;
      if (_status != 'all' && _status != 'sensitive' && r['status'] != _status) return false;
      if (q.isEmpty) return true;
      return '${r['key']} ${_screens(r, false)} ${_screens(r, true)}'.toLowerCase().contains(q);
    }).toList();
  }

  int _sum(String k) => _modules.fold(0, (a, m) => a + ((m[k] as num?)?.toInt() ?? 0));

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final canEdit = MenuScope.of(context)?.canEdit ?? true;
    Widget body;
    if (!_isDev) {
      body = Center(child: Text(e ? 'For system developers only.' : 'ใช้ได้เฉพาะผู้พัฒนาระบบ', style: const TextStyle(color: ImKit.ink2)));
    } else {
      final rows = _filtered;
      Widget chip(String label, String s) => Padding(
          padding: const EdgeInsets.only(right: 6, bottom: 6),
          child: ImMasterFilterChip(label: label, on: _status == s, onTap: () => setState(() => _status = s)));
      final enforce = _mode == 'enforce';
      body = kPage(
        header: kHeaderBar(
          title: e ? 'API permission map' : 'ตารางจับคู่สิทธิ์ API',
          badges: [
            ImKit.chip(e ? 'Developers only' : 'ผู้พัฒนาระบบเท่านั้น', ImKit.redSoft, ImKit.red),
            enforce
                ? ImKit.chip(e ? 'Enforcing' : 'บังคับใช้', ImKit.okSoft, ImKit.ok)
                : ImKit.chip(e ? 'Log only' : 'บันทึกอย่างเดียว', ImKit.goldSoft, ImKit.amber),
          ],
          acts: [],
          busy: _loading || _saving,
        ),
        top: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          kKpis([
            ImKpi(e ? 'Write APIs' : 'API เขียนข้อมูล', '${_sum('writes')}', e ? 'POST / PUT / DELETE' : 'POST / PUT / DELETE'),
            ImKpi(e ? 'Mapped' : 'จับคู่แล้ว', '${_sum('mapped')}', e ? '+ ${_sum('exempt')} exempt' : '+ ยกเว้น ${_sum('exempt')}',
                onTap: () => setState(() => _status = 'all')),
            ImKpi(e ? 'Unused' : 'ไม่ใช้แล้ว', '${_sum('unused')}', e ? 'no screen calls (denied)' : 'ไม่มีหน้าจอเรียก (ปฏิเสธ)',
                onTap: () => setState(() => _status = 'unused')),
            ImKpi(e ? 'Unmapped' : 'ยังไม่จับคู่', '${_sum('unmapped')}', e ? 'run npm run gen:perm' : 'รัน npm run gen:perm',
                warn: _sum('unmapped') > 0, onTap: () => setState(() => _status = 'unmapped')),
            ImKpi(e ? 'Denied (7 days)' : 'ปฏิเสธ 7 วัน', '${_denials.length}', e ? 'see list below' : 'ดูรายการด้านล่าง', warn: _denials.isNotEmpty),
          ], loading: _loading),
        ]),
        sections: [
          (
            0,
            e ? 'Mode' : 'โหมด',
            kCard(
              title: e ? 'Permission check mode (this database)' : 'โหมดตรวจสิทธิ์ (ฐานข้อมูลนี้)',
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: SegmentedButton<String>(
                    segments: [
                      ButtonSegment(value: 'log', icon: const Icon(Icons.edit_note, size: 16), label: Text(e ? 'Log only' : 'บันทึกอย่างเดียว')),
                      ButtonSegment(value: 'enforce', icon: const Icon(Icons.lock_outline, size: 16), label: Text(e ? 'Enforce' : 'บังคับใช้')),
                    ],
                    selected: {_mode},
                    onSelectionChanged: !canEdit || _saving || _loading ? null : (s) => _setMode(s.first),
                  ),
                ),
                const SizedBox(height: 8),
                kNote(e
                    ? 'Log only: every request passes; requests without the menu permission are recorded below. Enforce: they are rejected with 403. Developers are never checked; administrators follow their menus like other users. Printing/export is checked on screen only.'
                    : 'บันทึกอย่างเดียว: คำขอผ่านทั้งหมด รายการที่ไม่มีสิทธิ์ตามเมนูถูกบันทึกไว้ด้านล่าง · บังคับใช้: ปฏิเสธด้วย 403 · ผู้พัฒนาระบบไม่ถูกตรวจ ผู้ดูแลระบบตรวจตามเมนูเหมือนผู้ใช้อื่น · การพิมพ์/ส่งออกตรวจที่หน้าจออย่างเดียว'),
                if (_error != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_error!, style: const TextStyle(color: ImKit.red))),
              ]),
            ),
          ),
          (
            1,
            e ? 'Modules' : 'โมดูล',
            kCard(
              title: e ? 'Summary by module' : 'สรุปต่อโมดูล',
              count: _module == null ? null : (e ? 'filter: ${_module!.toUpperCase()}' : 'กรอง: ${_module!.toUpperCase()}'),
              trailing: _module == null ? null : kGhost(e ? 'Clear filter' : 'ล้างตัวกรอง', Icons.close, () => setState(() => _module = null)),
              padding: EdgeInsets.zero,
              child: kTable(
                [
                  KCol(e ? 'Module' : 'โมดูล', 2),
                  KCol(e ? 'Write APIs' : 'API เขียนข้อมูล', 2, num: true),
                  KCol(e ? 'Mapped' : 'จับคู่แล้ว', 2, num: true),
                  KCol(e ? 'Exempt' : 'ยกเว้น', 2, num: true),
                  KCol(e ? 'Unused' : 'ไม่ใช้แล้ว', 2, num: true),
                  KCol(e ? 'Unmapped' : 'ยังไม่จับคู่', 2, num: true),
                  KCol(e ? 'Sensitive GET' : 'GET อ่อนไหว', 2, num: true),
                  KCol(e ? 'Denied 7d' : 'ปฏิเสธ 7 วัน', 2, num: true),
                ],
                [
                  for (final m in _modules)
                    [
                      kCell('${m['module']}'.toUpperCase(), bold: true),
                      kCell('${m['writes']}'),
                      kCell('${m['mapped']}'),
                      kCell('${m['exempt']}'),
                      kCell('${m['unused']}'),
                      kCell('${m['unmapped']}', bold: (m['unmapped'] as num) > 0, color: (m['unmapped'] as num) > 0 ? ImKit.red : null),
                      kCell('${m['sensitive']}'),
                      kCell('${m['denials7']}', color: (m['denials7'] as num) > 0 ? ImKit.amber : null),
                    ],
                ],
                onTap: [for (final m in _modules) () => setState(() => _module = '${m['module']}')],
                rowColors: [for (final m in _modules) m['module'] == _module ? ImKit.imSoft : null],
                minWidth: 760,
              ),
            ),
          ),
          (
            2,
            e ? 'APIs' : 'เส้นทาง API',
            kCard(
              title: e ? 'Checked APIs' : 'เส้นทางที่ตรวจสิทธิ์',
              count: '${rows.length}',
              padding: EdgeInsets.zero,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
                  child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
                    chip(e ? 'All' : 'ทั้งหมด', 'all'),
                    chip(e ? 'Unmapped' : 'ยังไม่จับคู่', 'unmapped'),
                    chip(e ? 'Unused' : 'ไม่ใช้แล้ว', 'unused'),
                    chip(e ? 'Exempt' : 'ยกเว้น', 'exempt'),
                    chip(e ? 'Sensitive GET' : 'GET อ่อนไหว', 'sensitive'),
                    SizedBox(
                      width: 260,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: TextField(
                          controller: _search,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            isDense: true,
                            prefixIcon: const Icon(Icons.search, size: 18),
                            hintText: e ? 'Search path / menu' : 'ค้นหาเส้นทาง / เมนู',
                            border: const OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ),
                  ]),
                ),
                kTable(
                  [
                    KCol(e ? 'Method' : 'Method', 2),
                    KCol(e ? 'Path' : 'เส้นทาง', 7),
                    KCol(e ? 'Needs' : 'ต้องมีสิทธิ์', 2),
                    KCol(e ? 'Status' : 'สถานะ', 3),
                    KCol(e ? 'Menus' : 'เมนูที่จับคู่', 8),
                  ],
                  [
                    for (final r in rows.take(400))
                      [
                        kCell('${r['method']}', bold: true, mono: true),
                        kCell('/api/${r['module']}${r['path']}', mono: true),
                        kCell(_actionLabel('${r['action']}', e)),
                        _statusChip('${r['status']}', e),
                        kCell(_screens(r, e), color: ImKit.ink2),
                      ],
                  ],
                  empty: e ? 'No API in this filter' : 'ไม่มีเส้นทางตามตัวกรองนี้',
                  minWidth: 980,
                ),
                if (rows.length > 400)
                  Padding(
                    padding: const EdgeInsets.all(10),
                    child: kNote(e ? 'Showing 400 of ${rows.length} — narrow the filter' : 'แสดง 400 จาก ${rows.length} รายการ — กรองให้แคบลง'),
                  ),
              ]),
            ),
          ),
          (
            3,
            e ? 'Denials' : 'การปฏิเสธ',
            kCard(
              title: e ? 'Denied requests (last 7 days)' : 'คำขอที่ไม่มีสิทธิ์ (7 วันล่าสุด)',
              count: '${_denials.length}',
              padding: EdgeInsets.zero,
              child: kTable(
                [
                  KCol(e ? 'Time' : 'เวลา', 3),
                  KCol(e ? 'User' : 'ผู้ใช้', 2),
                  KCol(e ? 'Request' : 'คำขอ', 7),
                  KCol(e ? 'Needs' : 'ต้องมีสิทธิ์', 2),
                  KCol(e ? 'Reason' : 'สาเหตุ', 3),
                  KCol(e ? 'Result' : 'ผล', 2),
                ],
                [
                  for (final d in _denials)
                    [
                      kCell(_fmt.format(DateTime.parse('${d['created_at']}').toLocal())),
                      kCell('${d['username'] ?? d['user_id']}'),
                      kCell('${d['method']} ${d['path']}', mono: true),
                      kCell(_actionLabel('${d['action']}', e)),
                      d['reason'] == 'UNMAPPED'
                          ? ImKit.chip(e ? 'Unmapped API' : 'API ไม่ได้จับคู่', ImKit.redSoft, ImKit.red)
                          : ImKit.chip(e ? 'No menu permission' : 'ไม่มีสิทธิ์ในเมนู', ImKit.goldSoft, ImKit.amber),
                      kCell(d['mode'] == 'enforce' ? (e ? 'Rejected' : 'ปฏิเสธ') : (e ? 'Logged' : 'บันทึก'),
                          color: d['mode'] == 'enforce' ? ImKit.red : ImKit.ink2),
                    ],
                ],
                empty: e ? 'No denied requests' : 'ไม่มีคำขอที่ถูกปฏิเสธ',
                minWidth: 900,
              ),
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
        actions: [IconButton(icon: const Icon(Icons.refresh), tooltip: e ? 'Refresh' : 'รีเฟรช', onPressed: _isDev ? _load : null), const SizedBox(width: 4)],
      ),
      body: body,
    );
  }
}

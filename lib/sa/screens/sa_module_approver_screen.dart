// lib/sa/screens/sa_module_approver_screen.dart — สิทธิ์การอนุมัติและลายเซ็น แบบ B ของ IM (user 2026-11-29)
//   ซ้าย: เมนูต้นไม้ (2026-12-20) — หัวเมนูย่อ/ขยายได้ + การ์ดเมนูที่เปิดการอนุมัติ (รูปแบบ ระดับ ผู้อนุมัติ ประเภทเอกสาร คำเตือน)
//         แสดงเฉพาะเมนูที่มีการอนุมัติและหัวเมนูที่อยู่เหนือมัน
//   ขวา: เปิดมาเป็นโหมดดู → แก้ไข (รูปแบบ/ข้อความอธิบาย/ใช้ประเภทเอกสาร + ลำดับ งด วงเงิน ลายเซ็น) → บันทึกที่แถบหัว
//   ตรรกะเดิมทั้งหมด: ผู้อนุมัติมาจากสิทธิ์ "อนุมัติ" (can_approve) ในหน้าสิทธิ์เมนูผู้ใช้ — คิว sync ตอนเปิดเมนู
//   (ผู้ที่ไม่มีสิทธิ์แล้วถูกเอาออก ผู้ที่ได้สิทธิ์ใหม่ถูกเพิ่มท้ายคิว) ที่นี่ปรับได้แค่ลำดับ งด วงเงิน และลายเซ็น
import 'dart:convert';
// ignore: avoid_web_libraries_in_flutter
import 'dart:html' as html;
import 'dart:typed_data' show Uint8List;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:anan/config/api_http.dart' as http;
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../config/app_config.dart';
import '../../im/widgets/im_master_kit.dart';
import '../models/sa_anan_module.dart' show sysModules;
import '../models/sa_menu.dart';
import '../models/sa_menu_doc_type.dart';
import '../models/sa_module_approver.dart';
import '../models/sa_module_document.dart';
import '../services/sa_auth_service.dart';
import '../services/sa_language_provider.dart';
import '../services/sa_menu_service.dart';
import '../services/sa_module_approver_service.dart';
import '../services/sa_module_document_service.dart';
import '../utils/sa_app_l10n.dart';
import '../utils/sa_menu_scope.dart';
import '../widgets/sa_doc_appbar_actions.dart';

class _ApOv {
  final int eligible, approvers, active, signatures, docTypes, stale, inactiveUsers;
  const _ApOv({this.eligible = 0, this.approvers = 0, this.active = 0, this.signatures = 0, this.docTypes = 0, this.stale = 0, this.inactiveUsers = 0});
  int get warnings => (eligible == 0 ? 1 : 0) + stale + inactiveUsers;
  factory _ApOv.fromJson(Map<String, dynamic> j) {
    int i(String k) => (j[k] as num?)?.toInt() ?? 0;
    return _ApOv(
        eligible: i('eligible'), approvers: i('approvers'), active: i('active'), signatures: i('signatures'), docTypes: i('doc_types'), stale: i('stale'), inactiveUsers: i('inactive_users'));
  }
}

class SaModuleApproverScreen extends StatefulWidget {
  const SaModuleApproverScreen({super.key});

  @override
  State<SaModuleApproverScreen> createState() => _SaModuleApproverScreenState();
}

class _SaModuleApproverScreenState extends State<SaModuleApproverScreen> with AutomaticKeepAliveClientMixin {
  final _search = TextEditingController();
  final GlobalKey<_ApproverDetailState> _detailKey = GlobalKey();
  List<Menu> _allMenus = [];
  Map<int, _ApOv> _ov = {};
  int _legacy = 0;
  bool _loading = true;
  Menu? _selected;
  int? _flag; // 0 = ยังไม่มีผู้อนุมัติ, 1 = มีคำเตือน
  bool _isEnglish = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final m = await MenuService().fetchMenus();
      if (mounted) setState(() => _allMenus = m);
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex'), backgroundColor: Colors.red));
    }
    await _loadOverview();
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadOverview() async {
    try {
      final headers = await AuthService().getAuthHeader();
      final res = await http.get(Uri.parse('${AppConfig.apiSa}/sa_module_approver/overview'), headers: headers);
      if (res.statusCode != 200) return;
      final j = jsonDecode(res.body);
      if (mounted) {
        setState(() {
          _ov = {for (final m in (j['menus'] as List? ?? [])) (m['menu_id'] as num).toInt(): _ApOv.fromJson(m)};
          _legacy = (j['legacy_rows'] as num?)?.toInt() ?? 0;
        });
      }
    } catch (_) {}
  }

  // เมนูที่ "ไม่มีลูก" และเปิดใช้การอนุมัติไว้ (ตั้งค่าจากหน้าจอจัดการเมนู)
  List<Menu> get _approvable {
    final parentIds = _allMenus.map((m) => m.parentId).whereType<int>().toSet();
    return _allMenus.where((m) => m.requiresApproval && !parentIds.contains(m.id)).toList();
  }

  // แผงซ้ายแบบเมนูต้นไม้ (user 2026-12-20): แสดงเฉพาะเมนูที่มีการอนุมัติ + หัวเมนู (folder) ที่อยู่เหนือเมนูเหล่านั้น
  // หัวเมนูที่ไม่มีเมนูอนุมัติอยู่ข้างใต้ไม่แสดง · กดหัวเมนูเพื่อย่อ/ขยาย · ค้นหาอยู่ = ขยายทั้งหมด
  final Set<int> _collapsed = {};

  /// แถวของต้นไม้ตามลำดับเมนู: (เมนู, ระดับ, เป็นหัวเมนู) — เฉพาะเมนูใน [shown] และหัวเมนูบรรพบุรุษของมัน
  List<(Menu, int, bool)> _treeRows(List<Menu> shown, bool expandAll) {
    final byId = {for (final x in _allMenus) x.id: x};
    final kids = <int?, List<Menu>>{};
    for (final m in _allMenus) {
      kids.putIfAbsent(byId.containsKey(m.parentId) ? m.parentId : null, () => []).add(m);
    }
    for (final l in kids.values) {
      l.sort((a, b) => a.sortOrder != b.sortOrder ? a.sortOrder.compareTo(b.sortOrder) : a.id.compareTo(b.id));
    }
    final leafIds = shown.map((m) => m.id).toSet();
    final keep = <int>{...leafIds};
    for (final m in shown) {
      var p = m.parentId;
      while (p != null && byId.containsKey(p) && keep.add(p)) {
        p = byId[p]!.parentId;
      }
    }
    final out = <(Menu, int, bool)>[];
    void walk(int? parent, int lv) {
      for (final c in kids[parent] ?? const <Menu>[]) {
        if (!keep.contains(c.id)) continue;
        final isLeaf = leafIds.contains(c.id);
        out.add((c, lv, !isLeaf));
        if (!isLeaf && (expandAll || !_collapsed.contains(c.id))) walk(c.id, lv + 1);
      }
    }
    walk(null, 0);
    return out;
  }

  /// จำนวนเมนูอนุมัติใต้หัวเมนู (ใน [shown]) และจำนวนที่ยังไม่มีผู้อนุมัติ/มีคำเตือน
  (int, int) _folderCounts(Menu f, List<Menu> shown) {
    final byId = {for (final x in _allMenus) x.id: x};
    var n = 0, warn = 0;
    for (final m in shown) {
      var p = m.parentId;
      while (p != null && byId.containsKey(p)) {
        if (p == f.id) {
          n++;
          final o = _ov[m.id] ?? const _ApOv();
          if (o.eligible == 0 || o.warnings > 0) warn++;
          break;
        }
        p = byId[p]!.parentId;
      }
    }
    return (n, warn);
  }

  Future<bool> _confirmLeave() async {
    final d = _detailKey.currentState;
    if (d != null && d.isDirty) return confirmDiscardChanges(context, _isEnglish);
    return true;
  }

  String _modeLabel(String mode, bool e) => mode == 'ANY' ? (e ? 'Any one' : 'คนใดคนหนึ่ง') : (e ? 'All in order' : 'ครบทุกคนตามลำดับ');

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final q = _search.text.trim().toLowerCase();
    bool test(Menu m, int? f) {
      final o = _ov[m.id] ?? const _ApOv();
      return switch (f) { 0 => o.eligible == 0, 1 => o.warnings > 0, _ => true };
    }

    final base = _approvable.where((m) => q.isEmpty || m.localName(e).toLowerCase().contains(q) || m.localName(!e).toLowerCase().contains(q)).toList();
    final shown = base.where((m) => test(m, _flag)).toList();
    final tree = _treeRows(shown, q.isNotEmpty || _flag != null);
    final sel = _selected;
    return ImMasterShell(
      isEnglish: e,
      initialListWidth: 340,
      barActions: [
        IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: e ? 'Refresh' : 'รีเฟรช',
          onPressed: () async {
            if (!await _confirmLeave()) return;
            await _load();
            await _detailKey.currentState?.reload();
          },
        ),
      ],
      list: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ImMasterListHeader(
          searchCtrl: _search,
          hint: e ? 'Search menu' : 'ค้นหา เมนู',
          onSearch: (_) => setState(() {}),
          countText: _loading ? (e ? 'Loading...' : 'กำลังโหลด...') : (e ? '${shown.length} menu(s)' : 'ทั้งหมด ${shown.length} เมนู'),
          filters: [
            ImMasterFilterChip(label: e ? 'All' : 'ทั้งหมด', on: _flag == null, onTap: () => setState(() => _flag = null)),
            ImMasterFilterChip(label: '${e ? 'No approver' : 'ยังไม่มีผู้อนุมัติ'} ${base.where((m) => test(m, 0)).length}', on: _flag == 0, onTap: () => setState(() => _flag = _flag == 0 ? null : 0)),
            ImMasterFilterChip(label: '${e ? 'With warnings' : 'มีคำเตือน'} ${base.where((m) => test(m, 1)).length}', on: _flag == 1, onTap: () => setState(() => _flag = _flag == 1 ? null : 1)),
          ],
        ),
        Expanded(
          child: _loading && _allMenus.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : shown.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(16),
                      child: Center(
                        child: Text(
                            _approvable.isEmpty
                                ? (e ? 'No menu has approval enabled.\nTurn on "Can have an approver" on the menu screen.' : 'ยังไม่มีเมนูใดเปิดใช้การอนุมัติ\nไปที่จัดการเมนู แล้วเปิดสวิตช์ "มีผู้อนุมัติได้"')
                                : (e ? 'No menus found' : 'ไม่พบเมนู'),
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: ImKit.ink2)),
                      ))
                  : ListView.builder(
                      padding: const EdgeInsets.only(top: 2, bottom: 12),
                      itemCount: tree.length,
                      itemBuilder: (_, i) {
                        final (m, lv, isFolder) = tree[i];
                        if (isFolder) {
                          final open = q.isNotEmpty || _flag != null || !_collapsed.contains(m.id);
                          final (n, warn) = _folderCounts(m, shown);
                          return InkWell(
                            onTap: q.isNotEmpty || _flag != null
                                ? null
                                : () => setState(() => _collapsed.contains(m.id) ? _collapsed.remove(m.id) : _collapsed.add(m.id)),
                            child: Padding(
                              padding: EdgeInsets.fromLTRB(6 + lv * 16.0, 7, 10, 7),
                              child: Row(children: [
                                Icon(open ? Icons.expand_more : Icons.chevron_right, size: 18, color: ImKit.ink2),
                                const SizedBox(width: 2),
                                Icon(open ? Icons.folder_open_outlined : Icons.folder_outlined, size: 17, color: ImKit.ink2),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(m.localName(e),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: lv == 0 ? 13 : 12.5, fontWeight: FontWeight.w600, color: lv == 0 ? Colors.black87 : ImKit.ink2)),
                                ),
                                if (warn > 0) ...[ImKit.chip('$warn', ImKit.goldSoft, ImKit.amber), const SizedBox(width: 4)],
                                Text('$n', style: const TextStyle(fontSize: 12, color: ImKit.ink3)),
                              ]),
                            ),
                          );
                        }
                        final o = _ov[m.id] ?? const _ApOv();
                        return Padding(
                          padding: EdgeInsets.only(left: lv * 16.0),
                          child: ImMasterListCard(
                          code: m.localName(e),
                          chips: [
                            if (o.eligible == 0)
                              ImKit.chip(e ? 'No approver' : 'ไม่มีผู้อนุมัติ', ImKit.redSoft, ImKit.red)
                            else if (o.warnings > 0)
                              ImKit.chip(e ? 'Warning ${o.warnings}' : 'เตือน ${o.warnings}', ImKit.goldSoft, ImKit.amber),
                          ],
                          name: o.eligible == 0
                              ? (m.noApproverAction == 'BLOCK'
                                  ? (e ? 'Documents wait for approval (no approver)' : 'เอกสารจะค้างรออนุมัติ (ไม่มีผู้อนุมัติ)')
                                  : (e ? 'Passes automatically (no approver)' : 'ผ่านอัตโนมัติ (ไม่มีผู้อนุมัติ)'))
                              : _modeLabel(m.approvalMode, e),
                          meta: TextSpan(
                              text: [
                            '${e ? 'approvers' : 'ผู้อนุมัติ'} ${o.approvers} ${e ? '' : 'คน'}'.trim(),
                            if (m.usesDocType) '${o.docTypes} ${e ? 'document type(s)' : 'ประเภทเอกสาร'}',
                          ].join(' · ')),
                          selected: sel?.id == m.id,
                          active: true,
                          onTap: () async {
                            if (sel?.id == m.id) return;
                            if (!await _confirmLeave()) return;
                            setState(() => _selected = m);
                          },
                          ),
                        );
                      },
                    ),
        ),
        if (_legacy > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            child: Text(
                e
                    ? '$_legacy approver row(s) in the old format (module code, no menu) are not used by any screen.'
                    : 'มีแถวผู้อนุมัติแบบเดิม (รหัสโมดูล ไม่ผูกเมนู) $_legacy แถว ที่ไม่มีส่วนไหนใช้แล้ว',
                style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
          ),
      ]),
      detail: sel == null
          ? ImListToggle.placeholder(context, Icons.verified_user_outlined, e ? 'Select a menu to see its approvers' : 'เลือกเมนูเพื่อดูผู้อนุมัติ')
          : _ApproverDetail(
              key: _detailKey,
              menu: sel,
              ov: _ov[sel.id] ?? const _ApOv(),
              canEdit: MenuScope.of(context)?.canEdit ?? true,
              onClose: () async {
                if (!await _confirmLeave()) return;
                setState(() => _selected = null);
              },
              onMenuUpdated: (m) => setState(() {
                final i = _allMenus.indexWhere((x) => x.id == m.id);
                if (i >= 0) _allMenus[i] = m;
                _selected = m;
              }),
              onChanged: _loadOverview,
            ),
    );
  }
}

class _ApproverDetail extends StatefulWidget {
  final Menu menu;
  final _ApOv ov;
  final bool canEdit;
  final VoidCallback onClose;
  final ValueChanged<Menu> onMenuUpdated;
  final Future<void> Function() onChanged;
  const _ApproverDetail(
      {super.key, required this.menu, required this.ov, required this.canEdit, required this.onClose, required this.onMenuUpdated, required this.onChanged});

  @override
  State<_ApproverDetail> createState() => _ApproverDetailState();
}

class _ApproverDetailState extends State<_ApproverDetail> with ImMasterKit {
  final _menuSvc = MenuService();
  final _approverSvc = SaModuleApproverService();
  final _descTh = TextEditingController();
  final _descEn = TextEditingController();
  String _mode = 'ALL';
  String _noApprover = 'ALLOW';
  bool _usesDocType = false;
  List<SaMenuDocType> _cards = [];
  String? _card;
  List<SaModuleApprover> _approvers = [];
  String _approverSnap = '';
  bool _editing = false;
  bool _saving = false;
  bool _loading = false;
  bool _isEnglish = false;
  int _seq = 0;

  static const _creditLimitMenus = {'ArTransactionScreen', 'ImTransactionScreen', 'SoTransactionScreen'};
  static const _paymentLimitMenus = {'ApTransactionScreen', 'ApPaymentRunScreen', 'ApBulkPaymentScreen', 'CmTransactionScreen',
      'ArApNettingScreen', 'ApArNettingScreen'}; // หักกลบลบหนี้: วงเงินอนุมัติจ่ายเทียบยอดหักกลบ
  bool get _showCredit => _creditLimitMenus.contains(widget.menu.targetPath);
  bool get _showPayment => _paymentLimitMenus.contains(widget.menu.targetPath);

  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => !_editing;

  String _settingsFp() => jsonEncode([_mode, _noApprover, _usesDocType, _descTh.text.trim(), _descEn.text.trim()]);
  String _menuFp() => jsonEncode([widget.menu.approvalMode, widget.menu.noApproverAction, widget.menu.usesDocType, (widget.menu.approvalDescription ?? '').trim(), (widget.menu.approvalDescriptionEn ?? '').trim()]);
  String _approversFp() => jsonEncode([for (final a in _approvers) [a.approverUserId, a.isActive, a.approvalLimit, a.paymentLimit, (a.signatureImage ?? '').length]]);
  bool get _settingsDirty => _settingsFp() != _menuFp();
  bool get _orderDirty => _approversFp() != _approverSnap;
  bool get isDirty => _editing && (_settingsDirty || _orderDirty);

  @override
  void initState() {
    super.initState();
    _fromMenu();
    reload();
  }

  @override
  void didUpdateWidget(covariant _ApproverDetail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.menu.id != widget.menu.id) {
      _editing = false;
      _card = null;
      _fromMenu();
      reload();
      kScrollTop();
    }
  }

  @override
  void dispose() {
    _descTh.dispose();
    _descEn.dispose();
    super.dispose();
  }

  void _fromMenu() {
    final m = widget.menu;
    _mode = m.approvalMode;
    _noApprover = m.noApproverAction;
    _usesDocType = m.usesDocType;
    _descTh.text = m.approvalDescription ?? '';
    _descEn.text = m.approvalDescriptionEn ?? '';
  }

  Future<void> reload() async {
    final seq = ++_seq;
    setState(() => _loading = true);
    try {
      if (_usesDocType) {
        final cards = await _menuSvc.fetchDocTypesForMenu(widget.menu.id);
        if (!mounted || seq != _seq) return;
        _cards = cards;
        if (_card != null && !cards.any((c) => c.docType == _card)) _card = null;
        _card ??= cards.isEmpty ? null : cards.first.docType;
      } else {
        _cards = [];
        _card = null;
      }
      final rows = (_usesDocType && _card == null) ? <SaModuleApprover>[] : await _approverSvc.fetchByMenu(widget.menu.id, docType: _card);
      if (!mounted || seq != _seq) return;
      setState(() {
        _approvers = rows;
        _approverSnap = _approversFp();
        _loading = false;
      });
      widget.onChanged(); // คิวถูก sync ตอนโหลด → ตัวเลขคำเตือนเปลี่ยนได้
    } catch (ex) {
      if (!mounted || seq != _seq) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex'), backgroundColor: Colors.red));
    }
  }

  Future<void> _pickCard(String docType) async {
    if (_card == docType) return;
    if (_editing && _orderDirty && !await confirmDiscardChanges(context, _isEnglish)) return;
    setState(() => _card = docType);
    await reload();
  }

  Future<void> _addCard() async {
    final picked = await showDialog<ModuleDocument>(context: context, builder: (_) => const _DocTypeSearchDialog());
    if (picked == null || !mounted) return;
    try {
      await _menuSvc.addDocTypeToMenu(widget.menu.id, docType: picked.docCode, docNameThai: picked.docNameThai, docNameEng: picked.docNameEng, sysModule: picked.sysModule);
      _card = picked.docCode;
      await reload();
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex'), backgroundColor: Colors.red));
    }
  }

  Future<void> _removeCard(SaMenuDocType c) async {
    final e = _isEnglish;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(e ? 'Remove document type' : 'ลบประเภทเอกสาร'),
        content: Text(e ? 'Remove "${c.localName(true)}" and its approval queue from this menu?' : 'ลบประเภทเอกสาร "${c.localName(false)}" และคิวผู้อนุมัติของประเภทนี้ออกจากเมนู?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppL10n(e).cancel)),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(e ? 'Remove' : 'ลบ', style: const TextStyle(color: Colors.red))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _menuSvc.removeDocTypeFromMenu(widget.menu.id, c.docType);
      if (_card == c.docType) _card = null;
      await reload();
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex'), backgroundColor: Colors.red));
    }
  }

  Future<void> _cancel() async {
    if (isDirty && !await confirmDiscardChanges(context, _isEnglish)) return;
    final docTypeChanged = _usesDocType != widget.menu.usesDocType;
    setState(() {
      _editing = false;
      _fromMenu();
    });
    await reload();
    if (docTypeChanged) kScrollTop();
  }

  Future<void> _save() async {
    final e = _isEnglish;
    setState(() => _saving = true);
    try {
      if (_settingsDirty) {
        final updated = await _menuSvc.updateApprovalConfig(
          widget.menu.id,
          approvalMode: _mode,
          approvalDescription: _descTh.text.trim().isEmpty ? null : _descTh.text.trim(),
          approvalDescriptionEn: _descEn.text.trim().isEmpty ? null : _descEn.text.trim(),
          usesDocType: _usesDocType,
          noApproverAction: _noApprover,
        );
        widget.onMenuUpdated(updated);
      }
      if (_orderDirty && _approvers.isNotEmpty) {
        await _approverSvc.reorder(widget.menu.id, _approvers, docType: _card);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'Approval settings saved' : 'บันทึกการตั้งค่าการอนุมัติสำเร็จ')));
      setState(() {
        _saving = false;
        _editing = false;
      });
      await reload();
    } catch (ex) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    }
  }

  void _move(int i, int d) => setState(() {
        final a = _approvers.removeAt(i);
        _approvers.insert(i + d, a);
      });

  Future<void> _pickSignature(int i) async {
    if (!kIsWeb) return;
    final input = html.FileUploadInputElement()..accept = 'image/*';
    input.click();
    input.onChange.listen((_) {
      final file = input.files?.first;
      if (file == null) return;
      final reader = html.FileReader();
      reader.readAsDataUrl(file);
      reader.onLoad.listen((_) {
        if (mounted) setState(() => _approvers[i] = _approvers[i].copyWith(signatureImage: reader.result as String));
      });
    });
  }

  Uint8List _sig(String dataUrl) => base64Decode(dataUrl.contains(',') ? dataUrl.split(',').last : dataUrl);

  Widget _limit(String key, double v, ValueChanged<double> onChanged, String hint) => _editing
      ? SizedBox(
          height: 30,
          child: TextFormField(
            key: ValueKey(key),
            initialValue: v == 0 ? '' : v.toStringAsFixed(0),
            textAlign: TextAlign.right,
            keyboardType: TextInputType.number,
            style: const TextStyle(fontSize: 12.5),
            decoration: InputDecoration(hintText: hint, isDense: true, border: const OutlineInputBorder(), contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7)),
            onChanged: (s) => onChanged(double.tryParse(s.replaceAll(',', '')) ?? 0),
          ),
        )
      : kCell(v == 0 ? hint : NumberFormat('#,##0.00').format(v), mono: true, color: v == 0 ? ImKit.ink3 : null);

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final o = widget.ov;
    final active = _approvers.where((a) => a.isActive).length;
    final sigs = _approvers.where((a) => (a.signatureImage ?? '').isNotEmpty).length;
    final warnings = <String>[
      if (o.eligible == 0)
        e
            ? 'Nobody has the "Approve" right on this menu — grant it on the user menu permission screen (${_noApprover == 'BLOCK' ? 'documents wait' : 'documents pass automatically'})'
            : 'ยังไม่มีใครมีสิทธิ์ "อนุมัติ" ของเมนูนี้ — ให้สิทธิ์ที่หน้าสิทธิ์เมนูของผู้ใช้ (${_noApprover == 'BLOCK' ? 'เอกสารจะค้างรออนุมัติ' : 'เอกสารผ่านอัตโนมัติ'})',
      if (o.stale > 0)
        e ? '${o.stale} approver(s) no longer have the "Approve" right — removed from the queue when this menu was opened' : 'ผู้อนุมัติ ${o.stale} คนไม่มีสิทธิ์ "อนุมัติ" แล้ว — ถูกเอาออกจากคิวเมื่อเปิดเมนูนี้',
      if (o.inactiveUsers > 0) e ? '${o.inactiveUsers} approver(s) are inactive users' : 'ผู้อนุมัติ ${o.inactiveUsers} คนเป็นผู้ใช้ที่หยุดใช้',
      if (_approvers.isNotEmpty && active == 0) e ? 'Every approver in this queue is suspended' : 'ผู้อนุมัติในคิวนี้ถูกงดทุกคน',
      if (_showPayment && _approvers.any((a) => a.isActive && a.paymentLimit == 0))
        e ? 'Approvers with payment limit 0 cannot approve payments' : 'ผู้อนุมัติที่วงเงินอนุมัติจ่ายเป็น 0 อนุมัติจ่ายไม่ได้',
    ];
    final acts = _editing
        ? kStdActs(saving: _saving, onClose: widget.onClose, onCancel: _cancel, onSave: _save)
        : <DocBarAction>[
            if (widget.canEdit && _usesDocType) DocBarAction(e ? '+ Document type' : '＋ ประเภทเอกสาร', _addCard, fg: kInk),
            DocBarAction(e ? 'Close' : 'ปิด', widget.onClose, fg: kInk),
            if (widget.canEdit) DocBarAction(e ? 'Edit' : 'แก้ไข', () => setState(() => _editing = true), fg: Colors.white, bg: kInk, primary: true),
          ];
    final cols = <KCol>[
      KCol(e ? 'Level' : 'ระดับ', 1),
      KCol(e ? 'Approver' : 'ผู้อนุมัติ', 4),
      if (_showCredit) KCol(e ? 'Over-credit limit' : 'วงเงินเกินเครดิต', 2, num: true),
      if (_showPayment) KCol(e ? 'Payment limit' : 'วงเงินอนุมัติจ่าย', 2, num: true),
      KCol(e ? 'Signature' : 'ลายเซ็น', 2),
      KCol(e ? 'Status' : 'สถานะ', 2),
      if (_editing) KCol('', 2),
    ];
    final rows = <List<Widget>>[
      for (var i = 0; i < _approvers.length; i++)
        () {
          final a = _approvers[i];
          return <Widget>[
            Container(
              width: 24,
              height: 24,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: a.isActive ? kInk : ImKit.ink3, shape: BoxShape.circle),
              child: Text('${i + 1}', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
            ),
            Text.rich(
              TextSpan(children: [
                TextSpan(text: a.approverUsername ?? '', style: const TextStyle(fontWeight: FontWeight.w600)),
                TextSpan(text: '  ${a.approverFullName}', style: TextStyle(color: a.isActive ? ImKit.ink2 : ImKit.ink3)),
              ]),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.5, decoration: a.isActive ? null : TextDecoration.lineThrough),
            ),
            if (_showCredit) _limit('c${a.approverUserId}', a.approvalLimit, (v) => setState(() => _approvers[i] = a.copyWith(approvalLimit: v)), e ? 'unlimited' : 'ไม่จำกัด'),
            if (_showPayment) _limit('p${a.approverUserId}', a.paymentLimit, (v) => setState(() => _approvers[i] = a.copyWith(paymentLimit: v)), e ? 'cannot' : 'จ่ายไม่ได้'),
            InkWell(
              onTap: _editing ? () => _pickSignature(i) : null,
              child: (a.signatureImage ?? '').isNotEmpty
                  ? SizedBox(
                      height: 28,
                      width: 70,
                      child: Image.memory(_sig(a.signatureImage!), fit: BoxFit.contain, errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_outlined, size: 16)))
                  : (_editing
                      ? Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.upload_outlined, size: 15, color: kInk), Text(e ? ' Upload' : ' อัปโหลด', style: TextStyle(fontSize: 12, color: kInk))])
                      : ImKit.chip(e ? 'None' : 'ยังไม่มี', ImKit.ro, ImKit.ink2)),
            ),
            _editing
                ? Row(mainAxisSize: MainAxisSize.min, children: [
                    Switch(value: a.isActive, onChanged: (v) => setState(() => _approvers[i] = a.copyWith(isActive: v))),
                    Text(a.isActive ? (e ? 'Active' : 'ใช้งาน') : (e ? 'Suspended' : 'งด'), style: const TextStyle(fontSize: 12)),
                  ])
                : (a.isActive ? ImKit.chip(e ? 'Active' : 'ใช้งาน', ImKit.okSoft, ImKit.ok) : ImKit.chip(e ? 'Suspended' : 'งดอนุมัติ', ImKit.ro, ImKit.ink2)),
            if (_editing)
              Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(icon: const Icon(Icons.arrow_upward, size: 16), tooltip: e ? 'Move up' : 'เลื่อนขึ้น', visualDensity: VisualDensity.compact, onPressed: i == 0 ? null : () => _move(i, -1)),
                IconButton(
                    icon: const Icon(Icons.arrow_downward, size: 16),
                    tooltip: e ? 'Move down' : 'เลื่อนลง',
                    visualDensity: VisualDensity.compact,
                    onPressed: i == _approvers.length - 1 ? null : () => _move(i, 1)),
              ]),
          ];
        }(),
    ];
    final cardName = _cards.where((c) => c.docType == _card).map((c) => '${c.docType} ${c.localName(e)}').firstOrNull;
    return kPage(
      header: kHeaderBar(title: widget.menu.localName(e), badges: [if (_editing) kEditingBadge()], acts: acts, busy: _saving),
      top: kKpis([
        ImKpi(e ? 'Approval levels' : 'ระดับการอนุมัติ', _mode == 'ANY' ? '1' : '$active', _mode == 'ANY' ? (e ? 'any one of $active' : 'คนใดคนหนึ่งจาก $active คน') : (e ? 'all in order' : 'ครบทุกคนตามลำดับ')),
        ImKpi(e ? 'Approvers' : 'ผู้อนุมัติ', '${_approvers.length}', e ? '$active active' : 'ใช้งานอยู่ $active'),
        ImKpi(e ? 'Signatures' : 'ลายเซ็น', '$sigs / ${_approvers.length}', e ? 'used on printed forms' : 'ใช้ในแบบฟอร์มพิมพ์', warn: _approvers.isNotEmpty && sigs < _approvers.length),
        ImKpi(e ? 'Warnings' : 'คำเตือน', '${warnings.length}', warnings.isEmpty ? (e ? 'none' : 'ไม่มี') : warnings.first, warn: warnings.isNotEmpty),
      ], loading: _loading && _approvers.isEmpty),
      sections: [
        if (warnings.isNotEmpty)
          (
            9,
            e ? 'Warnings' : 'คำเตือน',
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: ImKit.goldSoft, borderRadius: BorderRadius.circular(8)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (final w in warnings) Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Text('• $w', style: const TextStyle(fontSize: 12.5, color: ImKit.amber))),
              ]),
            ),
          ),
        (
          0,
          e ? 'Settings' : 'การตั้งค่า',
          kCard(
            title: e ? 'Approval settings' : 'การตั้งค่าการอนุมัติ',
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              kRow([
                kDd<String>(e ? 'Approval mode' : 'รูปแบบการอนุมัติ', _mode, [
                  DropdownMenuItem(value: 'ALL', child: Text(e ? 'All approvers, in order' : 'ต้องอนุมัติครบทุกคนตามลำดับ')),
                  DropdownMenuItem(value: 'ANY', child: Text(e ? 'Any one approver is enough' : 'คนใดคนหนึ่งอนุมัติก็พอ')),
                ], _editing ? (v) => setState(() => _mode = v ?? 'ALL') : null, auto: false),
                kDd<String>(e ? 'When no approver is set' : 'ถ้าไม่ได้ตั้งผู้อนุมัติ', _noApprover, [
                  DropdownMenuItem(value: 'ALLOW', child: Text(e ? 'Allow (auto-approve)' : 'ให้ผ่าน (อนุมัติอัตโนมัติ)')),
                  DropdownMenuItem(value: 'BLOCK', child: Text(e ? 'Do not allow' : 'ไม่ให้ผ่าน')),
                ], _editing ? (v) => setState(() => _noApprover = v ?? 'ALLOW') : null, auto: false),
              ]),
              const SizedBox(height: 10),
              kRow([kTxt(e ? 'Description (Thai)' : 'ข้อความอธิบาย (ไทย)', _descTh), kTxt(e ? 'Description (English)' : 'ข้อความอธิบาย (อังกฤษ)', _descEn)]),
              const SizedBox(height: 8),
              kChecks([
                kCk(e ? 'Separate queue per document type' : 'ใช้ประเภทเอกสาร (คิวแยกต่อประเภท)', _usesDocType,
                    _editing
                        ? (v) {
                            setState(() {
                              _usesDocType = v;
                              _card = null;
                            });
                            reload();
                          }
                        : null),
              ]),
              const SizedBox(height: 6),
              if (_showCredit)
                kNote(e
                    ? 'Over-credit limit: caps the amount over the customer credit limit an approver can approve (blank = unlimited); approvers whose limit is too low are left out of the queue.'
                    : 'วงเงินเกินเครดิต: จำกัดยอดส่วนที่เกินวงเงินเครดิตลูกค้าที่ผู้อนุมัติอนุมัติได้ (ว่าง = ไม่จำกัด) — คนที่วงเงินไม่พอจะไม่ถูกใส่ในคิว'),
              if (_showPayment)
                kNote(e
                    ? 'Payment limit (base currency, blank = cannot approve payments): "all in order" goes up the queue and stops at the first approver whose limit covers the amount; "any one" uses only approvers whose limit covers it. Remittance advice does not use the limit.'
                    : 'วงเงินอนุมัติจ่าย (สกุลเงินหลัก, ว่าง = อนุมัติจ่ายไม่ได้): แบบ "ครบทุกคนตามลำดับ" ไล่ขั้นและหยุดที่คนแรกที่วงเงินพอ; แบบ "คนใดคนหนึ่ง" ใช้เฉพาะคนที่วงเงินพอ — ถ้าไม่มีใครวงเงินพอจะส่งขออนุมัติไม่ได้ (แจ้งชำระไม่ใช้วงเงิน)'),
              if (_editing && _usesDocType != widget.menu.usesDocType)
                kNote(e ? 'The document-type switch takes effect after Save.' : 'การเปิด/ปิดประเภทเอกสารมีผลหลังกดบันทึก', color: ImKit.amber),
            ]),
          ),
        ),
        if (_usesDocType)
          (
            1,
            e ? 'Document types' : 'ประเภทเอกสาร',
            kCard(
              title: '${e ? 'Document types' : 'ประเภทเอกสาร'} (${_cards.length})',
              count: e ? 'each has its own approval queue' : 'แต่ละประเภทมีคิวผู้อนุมัติของตัวเอง',
              child: _cards.isEmpty
                  ? kNote(_usesDocType != widget.menu.usesDocType
                      ? (e ? 'Save first, then add document types.' : 'บันทึกก่อน แล้วจึงเพิ่มประเภทเอกสาร')
                      : (e ? 'No document type yet — press "+ Document type".' : 'ยังไม่มีประเภทเอกสาร — กด "＋ ประเภทเอกสาร"'))
                  : Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final c in _cards)
                        InkWell(
                          onTap: () => _pickCard(c.docType),
                          borderRadius: BorderRadius.circular(6),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: _card == c.docType ? kTheme.soft : Colors.white,
                              border: Border.all(color: _card == c.docType ? kInk : ImKit.line),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              Text(c.docType, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5, color: kInk)),
                              const SizedBox(width: 6),
                              Text(c.localName(e), style: const TextStyle(fontSize: 12.5)),
                              if (widget.canEdit && !_editing) ...[
                                const SizedBox(width: 4),
                                InkWell(onTap: () => _removeCard(c), child: const Icon(Icons.close, size: 14, color: ImKit.ink3)),
                              ],
                            ]),
                          ),
                        ),
                    ]),
            ),
          ),
        (
          2,
          e ? 'Approval queue' : 'คิวผู้อนุมัติ',
          kCard(
            title: '${e ? 'Approval queue' : 'คิวผู้อนุมัติ'}${cardName != null ? ' · $cardName' : ''}',
            count: _editing ? (e ? 'move up/down to reorder' : 'กดเลื่อนเพื่อเรียงลำดับ') : (e ? 'approvers = users with the "Approve" right on this menu' : 'ผู้อนุมัติ = ผู้ใช้ที่มีสิทธิ์ "อนุมัติ" ของเมนูนี้'),
            padding: EdgeInsets.zero,
            child: kTable(cols, rows,
                minWidth: 640,
                rowMinHeight: 44,
                empty: _loading
                    ? (e ? 'Loading...' : 'กำลังโหลด...')
                    : (_usesDocType && _card == null)
                        ? (e ? 'Select a document type above' : 'เลือกประเภทเอกสารด้านบน')
                        : (e ? 'Nobody has the "Approve" right on this menu yet — grant it on the user menu permission screen.' : 'ยังไม่มีผู้ใช้ได้รับสิทธิ์ "อนุมัติ" ของเมนูนี้ — ให้สิทธิ์ที่หน้าสิทธิ์เมนูของผู้ใช้')),
          ),
        ),
      ],
    );
  }
}

// ── ค้นหาประเภทเอกสาร (จากตาราง sa_module_document) ─────────────────────────────
class _DocTypeSearchDialog extends StatefulWidget {
  const _DocTypeSearchDialog();

  @override
  State<_DocTypeSearchDialog> createState() => _DocTypeSearchDialogState();
}

class _DocTypeSearchDialogState extends State<_DocTypeSearchDialog> {
  List<ModuleDocument> _all = [];
  bool _loading = true;
  String _q = '';

  @override
  void initState() {
    super.initState();
    () async {
      try {
        final rows = await ModuleDocumentService().fetchRows();
        if (mounted) {
          setState(() {
            _all = rows.where((d) => d.isDocType).toList();
            _loading = false;
          });
        }
      } catch (_) {
        if (mounted) setState(() => _loading = false);
      }
    }();
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    final q = _q.toLowerCase();
    final rows = _all.where((d) => q.isEmpty || d.docCode.toLowerCase().contains(q) || d.docNameThai.toLowerCase().contains(q) || d.docNameEng.toLowerCase().contains(q)).toList();
    return AlertDialog(
      title: Text(e ? 'Search document type' : 'ค้นหาประเภทเอกสาร'),
      content: SizedBox(
        width: 460,
        height: 440,
        child: Column(children: [
          TextField(
            autofocus: true,
            decoration: InputDecoration(hintText: e ? 'Search by code or name' : 'ค้นหาด้วยรหัสหรือชื่อ', prefixIcon: const Icon(Icons.search), border: const OutlineInputBorder(), isDense: true),
            onChanged: (v) => setState(() => _q = v),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : rows.isEmpty
                    ? Center(child: Text(e ? 'No document type found' : 'ไม่พบประเภทเอกสาร', style: const TextStyle(color: ImKit.ink3)))
                    : ListView.builder(
                        itemCount: rows.length,
                        itemBuilder: (_, i) {
                          final d = rows[i];
                          return ListTile(
                            dense: true,
                            title: Text(e && d.docNameEng.isNotEmpty ? d.docNameEng : d.docNameThai),
                            subtitle: Text('${d.docCode}${d.sysModule.isNotEmpty ? ' · ${sysModules[d.sysModule] ?? d.sysModule}' : ''}'),
                            onTap: () => Navigator.pop(context, d),
                          );
                        },
                      ),
          ),
        ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(AppL10n(e).cancel))],
    );
  }
}

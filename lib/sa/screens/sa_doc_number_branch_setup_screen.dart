// lib/sa/screens/sa_doc_number_branch_setup_screen.dart — เลขที่เอกสารของสาขา แบบ B ของ IM (user 2026-11-29)
//   ซ้าย: การ์ดสาขา (แยกเลขกี่ประเภท / เลขซ้ำ) + ตัวกรอง
//   ขวา: ตารางทุกประเภทเอกสารเลขอัตโนมัติของสาขา (ใช้เลขบริษัท/แยกเลข รูปแบบ เลขถัดไป สถานะเลขซ้ำ)
//   กดแถว → หน้าต่างตั้งเลขของสาขา (ช่องว่าง = ใช้ของบริษัท) พร้อมตัวอย่างสี · ใช้เลขว่างถัดไปเมื่อเลขซ้ำ
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../models/sa_master_summary.dart';
import '../services/sa_doc_number_branch_service.dart';
import '../services/sa_language_provider.dart';
import '../services/sa_module_document_service.dart';
import '../utils/sa_app_l10n.dart';
import '../utils/sa_menu_scope.dart';
import '../widgets/sa_user_master_detail_widget.dart' show saModuleName;
import 'sa_module_document_screen.dart' show saColoredDocNo, saDocDateSuffixes;

class DocNumberBranchSetupScreen extends StatefulWidget {
  const DocNumberBranchSetupScreen({super.key});

  @override
  State<DocNumberBranchSetupScreen> createState() => _DocNumberBranchSetupScreenState();
}

enum _BFlag { own, collision, inactive }

class _DocNumberBranchSetupScreenState extends State<DocNumberBranchSetupScreen> with AutomaticKeepAliveClientMixin {
  final _search = TextEditingController();
  SaDocNoOverview? _data;
  bool _loading = false;
  int? _branchId;
  _BFlag? _flag;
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
      final d = await ModuleDocumentService().fetchBranchOverview();
      if (mounted) setState(() => _data = d);
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    }
    if (mounted) setState(() => _loading = false);
  }

  List<SaDocNoOverviewRow> _rowsOf(int branchId) => _data?.rows.where((r) => r.branchId == branchId).toList() ?? const [];

  bool _ok(SaModDocBranch b, _BFlag? f) {
    final rows = _rowsOf(b.branchId);
    return switch (f) {
      null => true,
      _BFlag.own => rows.any((r) => r.separate),
      _BFlag.collision => rows.any((r) => r.collision),
      _BFlag.inactive => !b.isActive,
    };
  }

  Widget _list(bool e) {
    final q = _search.text.trim().toLowerCase();
    final all = _data?.branches ?? const <SaModDocBranch>[];
    final base = all.where((b) => q.isEmpty || b.branchCode.toLowerCase().contains(q) || b.branchNameThai.toLowerCase().contains(q) || (b.branchNameEng ?? '').toLowerCase().contains(q)).toList();
    final shown = base.where((b) => _ok(b, _flag)).toList();
    int n(_BFlag f) => base.where((b) => _ok(b, f)).length;
    void flag(_BFlag f) => setState(() => _flag = _flag == f ? null : f);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ImMasterListHeader(
        searchCtrl: _search,
        hint: e ? 'Search branch' : 'ค้นหา สาขา',
        onSearch: (_) => setState(() {}),
        countText: _loading ? (e ? 'Loading...' : 'กำลังโหลด...') : (e ? '${shown.length} branch(es)' : 'สาขา ${shown.length} สาขา'),
        filters: [
          ImMasterFilterChip(label: e ? 'All' : 'ทั้งหมด', on: _flag == null, onTap: () => setState(() => _flag = null)),
          ImMasterFilterChip(label: '${e ? 'Own numbering' : 'แยกเลข'} ${n(_BFlag.own)}', on: _flag == _BFlag.own, onTap: () => flag(_BFlag.own)),
          ImMasterFilterChip(label: '${e ? 'Used numbers' : 'มีเลขซ้ำ'} ${n(_BFlag.collision)}', on: _flag == _BFlag.collision, onTap: () => flag(_BFlag.collision)),
          ImMasterFilterChip(label: '${e ? 'Inactive' : 'หยุดใช้'} ${n(_BFlag.inactive)}', on: _flag == _BFlag.inactive, onTap: () => flag(_BFlag.inactive)),
        ],
      ),
      Expanded(
        child: _loading && _data == null
            ? const Center(child: CircularProgressIndicator())
            : shown.isEmpty
                ? Center(child: Text(e ? 'No branches found' : 'ไม่พบสาขา', style: const TextStyle(color: ImKit.ink2)))
                : ListView.builder(
                    padding: const EdgeInsets.only(top: 2, bottom: 12),
                    itemCount: shown.length,
                    itemBuilder: (_, i) {
                      final b = shown[i];
                      final rows = _rowsOf(b.branchId);
                      final own = rows.where((r) => r.separate).length;
                      final col = rows.where((r) => r.collision).length;
                      return ImMasterListCard(
                        code: b.branchCode,
                        chips: [
                          if (own > 0) ImKit.chip(e ? 'Own $own' : 'แยกเลข $own', ImKit.blueSoft, ImKit.blue),
                          if (col > 0) ImKit.chip(e ? 'Used $col' : 'เลขซ้ำ $col', ImKit.redSoft, ImKit.red),
                          if (!b.isActive) ImKit.chip(e ? 'Inactive' : 'หยุดใช้', ImKit.ro, ImKit.ink2),
                        ],
                        name: b.name(e),
                        meta: TextSpan(text: own == 0 ? (e ? 'all types use company numbering' : 'ทุกประเภทใช้เลขของบริษัท') : (e ? '${rows.length - own} use company numbering' : 'ใช้เลขบริษัท ${rows.length - own} ประเภท')),
                        selected: _branchId == b.branchId,
                        active: b.isActive,
                        onTap: () => setState(() => _branchId = b.branchId),
                      );
                    },
                  ),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final branch = _data?.branches.where((b) => b.branchId == _branchId).firstOrNull;
    return ImMasterShell(
      isEnglish: e,
      initialListWidth: 300,
      barActions: [
        IconButton(icon: const Icon(Icons.refresh), tooltip: e ? 'Refresh' : 'รีเฟรชรายการ', onPressed: _load),
      ],
      list: _list(e),
      detail: _BranchNumbers(
        key: ValueKey(branch?.branchId),
        branch: branch,
        docs: _data?.docs ?? const [],
        rows: branch == null ? const [] : _rowsOf(branch.branchId),
        canEdit: MenuScope.of(context)?.canEdit ?? true,
        isEnglish: _isEnglish,
        onChanged: _load,
      ),
    );
  }
}

class _BranchNumbers extends StatefulWidget {
  final SaModDocBranch? branch;
  final List<SaDocNoOverviewDoc> docs;
  final List<SaDocNoOverviewRow> rows;
  final bool canEdit;
  final bool isEnglish;
  final Future<void> Function() onChanged;
  const _BranchNumbers({super.key, this.branch, required this.docs, required this.rows, required this.canEdit, required this.isEnglish, required this.onChanged});

  @override
  State<_BranchNumbers> createState() => _BranchNumbersState();
}

class _BranchNumbersState extends State<_BranchNumbers> with ImMasterKit {
  @override
  bool get kitEnglish => widget.isEnglish;
  @override
  bool get kitReadOnly => true;
  String? _module;

  Future<void> _edit(SaDocNoOverviewDoc d, SaDocNoOverviewRow r) async {
    final e = widget.isEnglish;
    final b = widget.branch!;
    final res = await showDialog<bool>(context: context, builder: (_) => _BranchNumberDialog(branch: b, doc: d, row: r, isEnglish: e, canEdit: widget.canEdit));
    if (res == true) await widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.isEnglish;
    final b = widget.branch;
    if (b == null) return kPlaceholder(Icons.account_tree_outlined, e ? 'Select a branch on the left' : 'เลือกสาขาจากรายการด้านซ้าย');
    final byId = {for (final r in widget.rows) r.docId: r};
    final modules = {for (final d in widget.docs) d.sysModule}.toList()..sort();
    final docs = widget.docs.where((d) => _module == null || d.sysModule == _module).toList();
    final own = widget.rows.where((r) => r.separate).length;
    final col = widget.rows.where((r) => r.collision).length;
    return kPage(
      header: kHeaderBar(
        code: b.branchCode,
        title: b.name(e),
        badges: [
          ImKit.activeChip(b.isActive, e),
          if (col > 0) ImKit.chip(e ? '$col with used numbers' : 'เลขซ้ำ $col ประเภท', ImKit.redSoft, ImKit.red),
        ],
        acts: const [],
      ),
      top: kKpis([
        ImKpi(e ? 'Auto-numbered types' : 'ประเภทเลขอัตโนมัติ', '${widget.rows.length}', e ? 'active document types' : 'ประเภทเอกสารที่ใช้งาน'),
        ImKpi(e ? 'Own numbering' : 'แยกเลขของสาขา', '$own', e ? '${widget.rows.length - own} use company numbering' : 'ใช้เลขบริษัท ${widget.rows.length - own}'),
        ImKpi(e ? 'Used next numbers' : 'เลขถัดไปที่ใช้แล้ว', '$col', col == 0 ? (e ? 'none' : 'ไม่มี') : (e ? 'skipped automatically' : 'ระบบข้ามให้อัตโนมัติ'), warn: col > 0),
      ]),
      sections: [
        (
          0,
          e ? 'Numbers' : 'เลขที่',
          kCard(
            title: e ? 'Document numbers of this branch' : 'เลขที่เอกสารของสาขานี้',
            count: e ? 'Tap a row to set the branch numbering' : 'กดที่แถวเพื่อตั้งเลขของสาขา',
            trailing: PopupMenuButton<String?>(
              tooltip: e ? 'Module' : 'โมดูล',
              onSelected: (v) => setState(() => _module = v == '' ? null : v),
              itemBuilder: (_) => [
                PopupMenuItem(value: '', child: Text(e ? 'All modules' : 'ทุกโมดูล')),
                for (final m in modules) PopupMenuItem(value: m, child: Text(saModuleName(m))),
              ],
              child: ImKit.chip('${e ? 'Module' : 'โมดูล'}: ${_module == null ? (e ? 'all' : 'ทั้งหมด') : saModuleName(_module!)}  ▾', ImKit.blueSoft, ImKit.blue),
            ),
            padding: EdgeInsets.zero,
            child: kTable(
              [KCol(e ? 'Module' : 'โมดูล', 2), KCol(e ? 'Document type' : 'ประเภทเอกสาร', 7), KCol(e ? 'Numbering' : 'การออกเลข', 3), KCol(e ? 'Format' : 'รูปแบบ', 4), KCol(e ? 'Next number' : 'เลขถัดไป', 4), KCol(e ? 'Status' : 'สถานะ', 3)],
              [
                for (final d in docs)
                  () {
                    final r = byId[d.id];
                    final f = r?.format;
                    return [
                      kCell(saModuleName(d.sysModule)),
                      kCell('${d.docCode}  ${d.name(e)}'),
                      r?.separate ?? false ? ImKit.chip(e ? 'Own' : 'แยกเลข', ImKit.blueSoft, ImKit.blue) : kCell(e ? 'Company' : 'เลขบริษัท', color: ImKit.ink2),
                      kCell(f == null ? '' : '${f.prefix}${f.suffixDate.isEmpty ? '' : '[${f.suffixDate}]'}${f.separator}${'#' * (f.runningLength <= 0 ? 4 : f.runningLength)}', mono: true),
                      kCell(r?.nextDocNo ?? '', mono: true),
                      r?.collision ?? false ? ImKit.chip(e ? 'Used' : 'เลขซ้ำ', ImKit.redSoft, ImKit.red) : ImKit.chip(e ? 'OK' : 'ปกติ', ImKit.okSoft, ImKit.ok),
                    ];
                  }(),
              ],
              onTap: [
                for (final d in docs)
                  () {
                    final r = byId[d.id];
                    if (r != null) _edit(d, r);
                  }
              ],
              minWidth: 860,
              empty: e ? 'No auto-numbered document types' : 'ไม่มีประเภทเอกสารที่ใช้เลขอัตโนมัติ',
            ),
          ),
        ),
      ],
    );
  }
}

class _BranchNumberDialog extends StatefulWidget {
  final SaModDocBranch branch;
  final SaDocNoOverviewDoc doc;
  final SaDocNoOverviewRow row;
  final bool isEnglish;
  final bool canEdit;
  const _BranchNumberDialog({required this.branch, required this.doc, required this.row, required this.isEnglish, required this.canEdit});

  @override
  State<_BranchNumberDialog> createState() => _BranchNumberDialogState();
}

class _BranchNumberDialogState extends State<_BranchNumberDialog> {
  late bool _own = widget.row.separate;
  late final _prefix = TextEditingController(text: widget.row.format?.prefix ?? '');
  late final _sep = TextEditingController(text: widget.row.format?.separator ?? '');
  late final _next = TextEditingController(text: '${widget.row.separate ? (widget.row.next ?? 1) : 1}');
  late String _suffix = saDocDateSuffixes.contains(widget.row.format?.suffixDate) ? widget.row.format!.suffixDate : '';
  late int _len = (widget.row.format?.runningLength ?? 4) <= 0 ? 4 : widget.row.format!.runningLength;
  bool _busy = false;

  @override
  void dispose() {
    _prefix.dispose();
    _sep.dispose();
    _next.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final e = widget.isEnglish;
    setState(() => _busy = true);
    try {
      final svc = DocNumberBranchService();
      if (_own) {
        await svc.upsertSingle(
          branchId: widget.branch.branchId,
          docId: widget.doc.id,
          formatPrefix: _prefix.text,
          formatSeparator: _sep.text,
          formatSuffixDate: _suffix,
          runningLength: _len,
          nextRunningNumber: (int.tryParse(_next.text) ?? 1).clamp(1, 1 << 30),
        );
      } else if (widget.row.separate) {
        await svc.deleteSingle(branchId: widget.branch.branchId, docId: widget.doc.id);
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'Saved successfully' : 'บันทึกสำเร็จ')));
        Navigator.pop(context, true);
      }
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _nextFree() async {
    final e = widget.isEnglish;
    setState(() => _busy = true);
    try {
      final n = await ModuleDocumentService().useNextFree(widget.doc.id, branchId: widget.row.separate ? widget.branch.branchId : null);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'Next number is now $n' : 'ตั้งเลขที่ถัดไปเป็น $n แล้ว')));
        Navigator.pop(context, true);
      }
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  InputDecoration _dec(String l) => InputDecoration(labelText: l, isDense: true, border: const OutlineInputBorder());

  @override
  Widget build(BuildContext context) {
    final e = widget.isEnglish;
    final l = AppL10n(e);
    final ro = !widget.canEdit;
    final n = int.tryParse(_next.text) ?? 1;
    final r = widget.row;
    return AlertDialog(
      title: Text('${widget.doc.docCode}  ${widget.doc.name(e)} · ${widget.branch.branchCode}'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _own,
              onChanged: ro ? null : (v) => setState(() => _own = v),
              title: Text(e ? 'Own numbering for this branch' : 'แยกเลขของสาขานี้'),
              subtitle: Text(_own
                  ? (e ? 'This branch runs its own counter' : 'สาขานี้มีตัวนับของตัวเอง')
                  : (e ? 'Uses the company counter (shared with other branches)' : 'ใช้ตัวนับของบริษัท (ร่วมกับสาขาอื่น)')),
            ),
            if (_own) ...[
              const SizedBox(height: 6),
              Row(children: [
                Expanded(child: TextField(controller: _prefix, enabled: !ro, decoration: _dec(e ? 'Prefix' : 'คำนำหน้า'), onChanged: (_) => setState(() {}))),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: _suffix,
                    isDense: true,
                    decoration: _dec(e ? 'Date part' : 'ส่วนวันที่'),
                    items: [for (final s in saDocDateSuffixes) DropdownMenuItem(value: s, child: Text(s.isEmpty ? (e ? '(none)' : '(ไม่มี)') : s))],
                    onChanged: ro ? null : (v) => setState(() => _suffix = v ?? ''),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(width: 80, child: TextField(controller: _sep, enabled: !ro, decoration: _dec(e ? 'Separator' : 'อักษรคั่น'), onChanged: (_) => setState(() {}))),
              ]),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                  child: DropdownButtonFormField<int>(
                    value: _len,
                    isDense: true,
                    decoration: _dec(e ? 'Number length' : 'ความยาวเลขลำดับ'),
                    items: [for (var i = 1; i <= 10; i++) DropdownMenuItem(value: i, child: Text('$i'))],
                    onChanged: ro ? null : (v) => setState(() => _len = v ?? 4),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _next,
                    enabled: !ro,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: _dec(e ? 'Next number' : 'เลขลำดับถัดไป'),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ]),
              const SizedBox(height: 14),
              Text(e ? 'Preview' : 'ตัวอย่าง', style: const TextStyle(fontSize: 12, color: ImKit.ink3)),
              const SizedBox(height: 4),
              saColoredDocNo(_prefix.text, _suffix, _sep.text, _len, n, size: 22),
            ] else ...[
              const SizedBox(height: 6),
              Text(e ? 'Next company number' : 'เลขถัดไปของบริษัท', style: const TextStyle(fontSize: 12, color: ImKit.ink3)),
              const SizedBox(height: 4),
              Text(r.separate ? '—' : (r.nextDocNo ?? ''), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, fontFamily: 'monospace')),
            ],
            if (r.collision) ...[
              const SizedBox(height: 12),
              Text(
                  e
                      ? 'The saved next number is already used. New documents skip it automatically${r.nextFree != null ? ' (next free: ${r.nextFree})' : ''}.'
                      : 'เลขถัดไปที่บันทึกไว้ถูกใช้แล้ว ระบบจะข้ามให้อัตโนมัติ${r.nextFree != null ? ' (เลขว่างถัดไป ${r.nextFree})' : ''}',
                  style: const TextStyle(fontSize: 12.5, color: ImKit.red)),
            ],
          ]),
        ),
      ),
      actions: [
        if (r.collision && widget.canEdit) TextButton.icon(onPressed: _busy ? null : _nextFree, icon: const Icon(Icons.skip_next), label: Text(e ? 'Use next free' : 'ใช้เลขว่างถัดไป')),
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context, false), child: Text(ro ? l.close : l.cancel)),
        if (!ro) FilledButton(onPressed: _busy ? null : _save, child: Text(e ? 'Save' : 'บันทึก')),
      ],
    );
  }
}

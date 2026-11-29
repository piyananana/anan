// lib/cd/screens/cd_zipcode_screen.dart — ตำบล อำเภอ จังหวัด รหัสไปรษณีย์ แบบ B ของ IM (user 2026-11-29)
//   ซ้าย: การ์ดพื้นที่ + ตัวกรองจังหวัด/อำเภอ + ค้นหา / ขวา: โหมดดู → แก้ไข / ลบ ที่แถบหัว
//   แถบบน: นำเข้า / ส่งออก Excel / ลบทั้งหมด (คงจากหน้าจอเดิม)
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_anan_module.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../models/cd_zipcode.dart';
import '../services/cd_zipcode_service.dart';
import '../widgets/cd_master_base.dart';
import '../widgets/cd_zipcode_detail_widget.dart';

class ZipcodeScreen extends StatefulWidget {
  final VoidCallback? onFieldsChanged;
  const ZipcodeScreen({super.key, this.onFieldsChanged});

  @override
  State<ZipcodeScreen> createState() => _ZipcodeScreenState();
}

class _ZipcodeScreenState extends State<ZipcodeScreen> with AutomaticKeepAliveClientMixin, CdMasterScreenMixin<Zipcode, ZipcodeScreen> {
  final GlobalKey<_ZipListState> _listKey = GlobalKey();
  final GlobalKey<ZipcodeDetailWidgetState> _detailKey = GlobalKey();
  bool _busy = false;

  ZipcodeService get _svc => Provider.of<ZipcodeService>(context, listen: false);

  @override
  bool get wantKeepAlive => true;
  @override
  GlobalKey get detailKey => _detailKey;
  @override
  bool sameRow(Zipcode a, Zipcode b) => a.id == b.id;

  Future<void> _onSubmit(Zipcode row) async {
    final add = mode == Mode.add;
    final saved = add ? await _svc.addRow(row) : await _svc.updateRow(row);
    savedSnack(add);
    widget.onFieldsChanged?.call();
    showFresh(await _listKey.currentState?.refresh(), saved);
  }

  void _onDelete() {
    final z = selected;
    if (z?.id == null) return;
    confirmDelete(isEn ? 'Delete "${z!.subDistrict} ${z.district} ${z.province} ${z.zipcode}"?' : 'ลบ "${z!.subDistrict} ${z.district} ${z.province} ${z.zipcode}" ?',
        () => _svc.deleteRow(z.id!), after: () => _listKey.currentState?.refresh());
  }

  Future<void> _import() async {
    final e = isEn;
    final messenger = ScaffoldMessenger.of(context);
    final svc = _svc;
    setState(() => _busy = true);
    try {
      final r = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['xlsx'], withData: kIsWeb);
      if (r != null && (r.files.single.bytes != null || r.files.single.path != null)) {
        await svc.importDataExcel(r.files.single);
        _listKey.currentState?.refresh();
        close();
        widget.onFieldsChanged?.call();
        messenger.showSnackBar(SnackBar(content: Text(e ? 'Import successful' : 'นำเข้าสำเร็จ')));
      }
    } catch (ex) {
      messenger.showSnackBar(SnackBar(content: Text('${e ? 'Import failed' : 'นำเข้าไม่สำเร็จ'}: $ex'), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _export() async {
    final e = isEn;
    final messenger = ScaffoldMessenger.of(context);
    final svc = _svc;
    setState(() => _busy = true);
    try {
      await svc.exportDataExcel();
      messenger.showSnackBar(SnackBar(content: Text(e ? 'Export successful' : 'ส่งออกสำเร็จ')));
    } catch (ex) {
      messenger.showSnackBar(SnackBar(content: Text('${e ? 'Export failed' : 'ส่งออกไม่สำเร็จ'}: $ex'), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteAll() async {
    final e = isEn;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(e ? 'Delete all zipcodes?' : 'ลบรหัสไปรษณีย์ทั้งหมด?'),
        content: Text(e ? 'Every row will be deleted. Import again from Excel to restore.' : 'ข้อมูลทุกแถวจะถูกลบ ต้องนำเข้าจาก Excel ใหม่เพื่อกู้คืน'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(e ? 'Delete all' : 'ลบทั้งหมด', style: const TextStyle(color: Colors.red))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await _svc.deleteRows();
      _listKey.currentState?.refresh();
      close();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'Deleted all' : 'ลบทั้งหมดแล้ว')));
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex'), backgroundColor: Colors.red));
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    isEn = context.watch<LanguageProvider>().isEnglish;
    final perm = MenuScope.of(context);
    final view = mode == Mode.view;
    final all = _listKey.currentState?.rows ?? const <Zipcode>[];
    return ImMasterShell(
      isEnglish: isEn,
      initialListWidth: 330,
      barActions: [
        if (_busy)
          const Padding(padding: EdgeInsets.symmetric(horizontal: 12), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)))
        else ...[
          if (perm?.canCreate ?? true) ImKit.barButton(context, isEn ? 'Import' : 'นำเข้า', Icons.upload_file, _import),
          ImKit.barButton(context, isEn ? 'Export' : 'ส่งออก', Icons.download, _export),
        ],
        if (perm?.canDelete ?? true) IconButton(icon: const Icon(Icons.delete_sweep), tooltip: isEn ? 'Delete all zipcodes' : 'ลบรหัสไปรษณีย์ทั้งหมด', onPressed: _deleteAll),
        if (perm?.canCreate ?? true) ImKit.barButton(context, isEn ? 'Add' : 'เพิ่ม', Icons.add, onAdd, primary: true),
        IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: isEn ? 'Refresh' : 'รีเฟรชรายการ',
          onPressed: () async {
            if (!await confirmLeave()) return;
            final rows = await _listKey.currentState?.refresh();
            final cur = selected;
            cur != null && mode != Mode.add ? showFresh(rows, cur) : close();
          },
        ),
      ],
      list: _ZipList(key: _listKey, selectedId: mode == Mode.view || mode == Mode.edit ? selected?.id : null, onTap: onView, onLoaded: () => setState(() {})),
      detail: mode == Mode.none
          ? ZipcodeDetailWidget(key: _detailKey, mode: Mode.none, onSubmit: (_) async {}, onCancel: close, isPlaceholder: true, requestSeq: requestSeq)
          : ZipcodeDetailWidget(
              key: _detailKey,
              mode: mode,
              selected: mode == Mode.add ? null : selected,
              allRows: all,
              onSubmit: _onSubmit,
              onCancel: view ? close : onCancel,
              onEdit: view && (perm?.canEdit ?? true) ? onEdit : null,
              onDelete: view && (perm?.canDelete ?? true) ? _onDelete : null,
              onOpen: onView,
              requestSeq: requestSeq,
            ),
    );
  }
}

class _ZipList extends StatefulWidget {
  final int? selectedId;
  final ValueChanged<Zipcode> onTap;
  final VoidCallback onLoaded;
  const _ZipList({super.key, required this.selectedId, required this.onTap, required this.onLoaded});

  @override
  State<_ZipList> createState() => _ZipListState();
}

class _ZipListState extends State<_ZipList> {
  final _search = TextEditingController();
  List<Zipcode> rows = [];
  String? _province;
  String? _district;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    refresh();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<List<Zipcode>?> refresh() async {
    setState(() => _loading = true);
    List<Zipcode>? out;
    try {
      out = await Provider.of<ZipcodeService>(context, listen: false).fetchRows();
      if (mounted) setState(() => rows = out!);
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex')));
    }
    if (mounted) setState(() => _loading = false);
    widget.onLoaded();
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    final q = _search.text.trim().toLowerCase();
    final provinces = {for (final z in rows) z.province}.toList()..sort();
    final districts = {for (final z in rows) if (z.province == _province) z.district}.toList()..sort();
    final shown = rows
        .where((z) =>
            (_province == null || z.province == _province) &&
            (_district == null || z.district == _district) &&
            (q.isEmpty || z.subDistrict.toLowerCase().contains(q) || z.district.toLowerCase().contains(q) || z.province.toLowerCase().contains(q) || z.zipcode.contains(q)))
        .toList()
      ..sort((a, b) {
        final x = a.province.compareTo(b.province);
        if (x != 0) return x;
        final y = a.district.compareTo(b.district);
        return y != 0 ? y : a.subDistrict.compareTo(b.subDistrict);
      });
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ImMasterListHeader(
        searchCtrl: _search,
        hint: e ? 'Search sub-district / district / province / zipcode' : 'ค้นหา ตำบล / อำเภอ / จังหวัด / รหัสไปรษณีย์',
        onSearch: (_) => setState(() {}),
        countText: _loading ? (e ? 'Loading...' : 'กำลังโหลด...') : (e ? '${shown.length} of ${rows.length}' : '${shown.length} จาก ${rows.length} แถว'),
        filters: [
          ImMasterFilterChip(
              label: e ? 'All' : 'ทั้งหมด',
              on: _province == null,
              onTap: () => setState(() {
                    _province = null;
                    _district = null;
                  })),
          ImMasterPopupFilter(
            label: e ? 'Province' : 'จังหวัด',
            value: _province,
            options: [for (final p in provinces) (p, p)],
            allLabel: e ? 'All provinces' : 'ทุกจังหวัด',
            onChanged: (v) => setState(() {
              _province = v;
              _district = null;
            }),
          ),
          if (_province != null)
            ImMasterPopupFilter(
              label: e ? 'District' : 'อำเภอ',
              value: _district,
              options: [for (final d in districts) (d, d)],
              allLabel: e ? 'All districts' : 'ทุกอำเภอ',
              onChanged: (v) => setState(() => _district = v),
            ),
        ],
      ),
      Expanded(
        child: _loading && rows.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : shown.isEmpty
                ? Center(child: Text(e ? 'No data found' : 'ไม่พบข้อมูล', style: const TextStyle(color: ImKit.ink2)))
                : ListView.builder(
                    padding: const EdgeInsets.only(top: 2, bottom: 12),
                    itemCount: shown.length,
                    itemBuilder: (_, i) {
                      final z = shown[i];
                      return ImMasterListCard(
                        code: z.zipcode,
                        name: z.subDistrict,
                        meta: TextSpan(text: '${z.district} · ${z.province}'),
                        selected: widget.selectedId != null && widget.selectedId == z.id,
                        onTap: () => widget.onTap(z),
                      );
                    },
                  ),
      ),
    ]);
  }
}

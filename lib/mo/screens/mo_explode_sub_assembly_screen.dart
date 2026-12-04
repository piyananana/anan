// lib/mo/screens/mo_explode_sub_assembly_screen.dart — สร้างใบสั่งผลิตย่อย แบบรายการใบสั่งผลิตซ้าย + งานขวา
// (user 2026-12-04, project_mo_redesign_parts ส่วนที่ 2 ข้อ 2)
//   ซ้าย: ใบสั่งผลิตที่มีส่วนประกอบซึ่งผลิตเองได้ (มีสูตรที่ใช้งาน) — ป้ายจำนวนสินค้าย่อย/ใบย่อยที่มีแล้ว
//   ขวา: สินค้าย่อย ต้องใช้อีก / มีใบย่อยแล้ว (ยังผลิตไม่เสร็จ) / สร้างได้ / จำนวนที่จะสร้าง + ใบย่อยที่มีอยู่ (กดเปิด)
//        ไม่ให้สร้างเกินจำนวนที่ต้องใช้ (กันสร้างซ้ำ), ใบย่อยเป็นร่าง ต้องปล่อยงานเอง
//   backend: GET /mo_header/:id/explosion_candidates, POST /mo_header/:id/explode {component_detail_id, qty, due_date}
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../im/widgets/im_master_kit.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../../utils/date_utils.dart';
import '../models/mo_header.dart';
import '../widgets/mo_report_kit.dart';
import '../widgets/mo_shop_floor_kit.dart';

class MoExplodeSubAssemblyScreen extends StatefulWidget {
  const MoExplodeSubAssemblyScreen({super.key});

  @override
  State<MoExplodeSubAssemblyScreen> createState() => _MoExplodeSubAssemblyScreenState();
}

class _Cand {
  final Map<String, dynamic> c;
  final qty = TextEditingController();
  bool sel;
  _Cand(this.c) : sel = c['can_explode'] == true {
    if (creatable > 0) qty.text = scQty(creatable).replaceAll(',', '');
  }
  double get creatable => scNum(c['creatable_qty']);
  double get entered => double.tryParse(qty.text.trim()) ?? 0;
  bool get can => c['can_explode'] == true;
  bool get tooMuch => entered > creatable + 0.0001;
}

class _MoExplodeSubAssemblyScreenState extends State<MoExplodeSubAssemblyScreen> with ImMasterKit, MoShopFloorList, MoShopFloorDetail {
  bool _isEnglish = false;
  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => false;
  @override
  bool get sfEnglish => _isEnglish;
  @override
  String get sfMode => 'explode';

  Map<String, dynamic>? _d;
  List<_Cand> _cands = [];
  bool _loading = false;
  bool _busy = false;
  int _seq = 0;
  DateTime? _due;

  @override
  void initState() {
    super.initState();
    sfLoad(autoSelect: true);
  }

  @override
  void dispose() {
    for (final c in _cands) {
      c.qty.dispose();
    }
    super.dispose();
  }

  @override
  List<(String, String, bool Function(Map<String, dynamic>))> sfFilters() {
    final e = _isEnglish;
    return [
      ('none', e ? 'No child MO yet' : 'ยังไม่มีใบย่อย', (r) => (r['child_count'] ?? 0) == 0),
      ('all', e ? 'All' : 'ทั้งหมด', (r) => true),
    ];
  }

  @override
  List<Widget> sfChips(Map<String, dynamic> r) {
    final e = _isEnglish;
    return [
      ImKit.chip('${e ? 'Sub' : 'สินค้าย่อย'} ${r['sub_count']}', ImKit.purSoft, ImKit.pur),
      if ((r['child_count'] ?? 0) > 0) ImKit.chip('${e ? 'Child' : 'ใบย่อย'} ${r['child_count']}', ImKit.okSoft, ImKit.ok),
    ];
  }

  @override
  void sfOnSelect(int id) => _loadDetail(id);

  Future<void> _loadDetail(int id) async {
    final seq = ++_seq;
    setState(() => _loading = true);
    try {
      final r = await Future.wait([moApi('GET', 'mo_header/$id'), moApi('GET', 'mo_header/$id/explosion_candidates')]);
      if (seq != _seq || !mounted) return;
      for (final c in _cands) {
        c.qty.dispose();
      }
      final d = scMap(r[0]);
      setState(() {
        _d = d;
        _cands = [for (final c in scList(scMap(r[1])['lines'])) if (c['candidate_bom_header_id'] != null) _Cand(c)];
        _due = parseLocalDateNullable(d['due_date']);
      });
      kScrollTop();
    } catch (e) {
      if (seq == _seq) _snack('$e', error: true);
    } finally {
      if (seq == _seq && mounted) setState(() => _loading = false);
    }
  }

  void _snack(String m, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m), backgroundColor: error ? ImKit.red : ImKit.ok));
  }

  List<_Cand> get _selected => _cands.where((c) => c.can && c.sel && c.entered > 0).toList();

  String? get _blockReason {
    final e = _isEnglish;
    final s = _selected;
    if (s.isEmpty) return e ? 'Select a sub-assembly with quantity to create' : 'เลือกสินค้าย่อยที่ยังสร้างได้และระบุจำนวน';
    if (s.any((c) => c.tooMuch)) return e ? 'Quantity is more than can be created' : 'จำนวนเกินที่สร้างได้';
    return null;
  }

  Future<void> _create() async {
    final e = _isEnglish;
    final d = _d;
    if (d == null || _blockReason != null) return;
    final s = _selected;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(e ? 'Create child MOs' : 'สร้างใบสั่งผลิตย่อย'),
        content: Text(e
            ? 'Create ${s.length} draft child MO(s) for ${d['doc_no']}${_due == null ? '' : ', due ${scDmy(scYmd(_due!))}'}? They must be released separately.'
            : 'สร้างใบสั่งผลิตย่อย (ร่าง) ${s.length} ใบ ของ ${d['doc_no']}${_due == null ? '' : ' กำหนดเสร็จ ${scDmy(scYmd(_due!))}'} ใช่หรือไม่? ใบย่อยต้องปล่อยงานเอง'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(e ? 'Create' : 'สร้าง')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    final created = <String>[];
    final errors = <String>[];
    for (final c in s) {
      try {
        final r = scMap(await moApi('POST', 'mo_header/${d['id']}/explode', body: {
          'component_detail_id': c.c['component_detail_id'],
          'qty': c.entered,
          if (_due != null) 'due_date': scYmd(_due!),
        }));
        created.add('${r['doc_no']}');
      } catch (err) {
        errors.add('${c.c['item_code']}: $err');
      }
    }
    if (errors.isNotEmpty) _snack(errors.join('\n'), error: true);
    if (created.isNotEmpty) _snack(e ? 'Created ${created.join(', ')}' : 'สร้างใบย่อยแล้ว ${created.join(', ')}');
    await _loadDetail(d['id'] as int);
    await sfLoad();
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final canCreate = MenuScope.of(context)?.canCreate ?? true;
    return ImMasterShell(isEnglish: e, initialListWidth: 320, barActions: const [], list: sfList(), detail: _detail(canCreate));
  }

  Widget _detail(bool canCreate) {
    final e = _isEnglish;
    final d = _d;
    if (d == null) {
      return _loading ? const Center(child: CircularProgressIndicator()) : kPlaceholder(Icons.account_tree_outlined, e ? 'Select a manufacturing order' : 'เลือกใบสั่งผลิต');
    }
    final block = _blockReason;
    final n = _selected.length;
    final header = sfHeader(d, acts: [
      DocBarAction.secondary(e ? 'Open MO' : 'เปิดใบสั่งผลิต', () => sfOpenMo(d), kInk),
      DocBarAction.primary(e ? 'Create $n child MO(s)' : 'สร้างใบย่อย $n ใบ', _busy || !canCreate || block != null ? null : _create, ImKit.ok,
          tooltip: !canCreate ? (e ? 'No permission' : 'ไม่มีสิทธิ์') : block),
    ], busy: _busy);
    final children = [for (final c in _cands) ...scList(c.c['children'])];
    final top = kKpis([
      ImKpi(e ? 'Made-in-house parts' : 'สินค้าย่อยที่ผลิตเอง', '${_cands.length}', e ? 'components with an active BOM' : 'ส่วนประกอบที่มีสูตรใช้งาน'),
      ImKpi(e ? 'Can still create' : 'ยังสร้างได้', '${_cands.where((c) => c.can).length}', e ? 'after existing child MOs' : 'หลังหักใบย่อยที่มีแล้ว'),
      ImKpi(e ? 'Child MOs' : 'ใบย่อยที่มีอยู่', '${children.length}', e ? '${children.where((c) => c['status'] == 'Draft').length} draft' : 'ร่าง ${children.where((c) => c['status'] == 'Draft').length} ใบ'),
      ImKpi(e ? 'Parent due' : 'กำหนดเสร็จใบหลัก', scDmy(d['due_date']), moHeaderStatusLabel('${d['status']}', e)),
    ]);
    return kPage(header: header, top: top, sections: [(0, e ? 'Sub-assemblies' : 'สินค้าย่อย', _candCard())]);
  }

  Widget _candCard() {
    final e = _isEnglish;
    return kCard(
      title: e ? 'Made-in-house components' : 'ส่วนประกอบที่ผลิตเอง',
      count: e ? 'Existing child MOs are deducted · child MOs are drafts to release' : 'หักจำนวนที่มีใบย่อยแล้ว · ใบย่อยเป็นร่าง ต้องปล่อยงานเอง',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(width: 260, child: kDate(e ? 'Child due date' : 'กำหนดเสร็จของใบย่อย', _due, (v) => setState(() => _due = v))),
        const SizedBox(height: 12),
        kTable(
          [
            const KCol('', 1),
            KCol(e ? 'Sub-assembly / BOM' : 'สินค้าย่อย / สูตร', 5),
            KCol(e ? 'Still needed' : 'ต้องใช้อีก', 2, num: true),
            KCol(e ? 'In child MOs' : 'มีใบย่อยแล้ว', 2, num: true),
            KCol(e ? 'Can create' : 'สร้างได้', 2, num: true),
            KCol(e ? 'Create qty' : 'จำนวนที่จะสร้าง', 2, num: true),
            KCol(e ? 'Existing child MOs' : 'ใบย่อยที่มีอยู่', 5),
          ],
          [
            for (final c in _cands)
              [
                c.can
                    ? Checkbox(value: c.sel, visualDensity: VisualDensity.compact, onChanged: (v) => setState(() => c.sel = v ?? false))
                    : const SizedBox.shrink(),
                Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  kCell('${c.c['item_code'] ?? ''} ${moName(c.c, 'item_name', 'item_name_en', e)}', bold: true),
                  kCell('${e ? 'BOM' : 'สูตร'} ${c.c['candidate_bom_version'] ?? ''} · ${moUom(c.c, e)}', color: ImKit.ink3),
                ]),
                kCell(scQty(c.c['remaining_qty']), mono: true),
                kCell(scQty(c.c['child_open_qty']), mono: true),
                kCell(scQty(c.creatable), mono: true, bold: true, color: c.creatable <= 0 ? ImKit.ink3 : null),
                c.can ? sfNumField(c.qty, warn: c.tooMuch) : kCell(e ? 'Covered' : 'ครบแล้ว', color: ImKit.ok),
                Wrap(spacing: 6, runSpacing: 2, children: [
                  for (final ch in scList(c.c['children']))
                    InkWell(
                      onTap: () => showMoDocView(context, id: ch['id'] as int, docNo: '${ch['doc_no']}', isEnglish: e),
                      child: Text('${ch['doc_no']} (${moHeaderStatusLabel('${ch['status']}', e)} ${scQty(ch['qty'])})',
                          style: TextStyle(fontSize: 12, color: kInk, decoration: TextDecoration.underline)),
                    ),
                  if (scList(c.c['children']).isEmpty) kCell(''),
                ]),
              ],
          ],
          minWidth: 960,
          rowMinHeight: 48,
          empty: e ? 'No made-in-house components' : 'ไม่มีส่วนประกอบที่ผลิตเอง',
        ),
      ]),
    );
  }
}

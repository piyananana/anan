// lib/im/screens/im_serial_screen.dart — ทะเบียนซีเรียล (lot/serial ขั้นที่ 3, user 2026-12-05 — project_lot_serial_help_design ข้อ 6ง)
//   ซ้าย: ซีเรียลพร้อมสถานะ (ในคลัง / ขายแล้ว / เบิกแล้ว / ใช้ผลิต / คืนผู้ขาย / ออกอื่น) ค้นหาซีเรียล สินค้า ลูกค้า เลขที่เอกสาร
//   ขวา: สถานะปัจจุบัน คลัง/ตำแหน่ง/ล็อต รับจากผู้ขาย ขายให้ลูกค้า + ประวัติการเคลื่อนไหวทุกเอกสาร
//   อ่านอย่างเดียว — สถานะเปลี่ยนเมื่อ Post/ถอยเอกสารสินค้า
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../sa/services/sa_language_provider.dart';
import '../services/im_lot_service.dart';
import '../widgets/im_master_kit.dart';
import '../widgets/im_stock_count_kit.dart' show scDmy, scDmyHm, scItemName, scWhName;

class ImSerialScreen extends StatefulWidget {
  const ImSerialScreen({super.key});
  @override
  State<ImSerialScreen> createState() => _State();
}

const _statusTh = {'IN_STOCK': 'อยู่ในคลัง', 'SOLD': 'ขายแล้ว', 'ISSUED': 'เบิกแล้ว', 'CONSUMED': 'ใช้ผลิตแล้ว', 'RETURNED': 'คืนผู้ขายแล้ว', 'OUT': 'ออกจากคลัง'};
const _statusEn = {'IN_STOCK': 'In stock', 'SOLD': 'Sold', 'ISSUED': 'Issued', 'CONSUMED': 'Used in production', 'RETURNED': 'Returned to vendor', 'OUT': 'Out of stock'};

class _State extends State<ImSerialScreen> with AutomaticKeepAliveClientMixin, ImMasterKit {
  @override
  bool get wantKeepAlive => true;
  bool _isEnglish = false;
  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => true;

  final _svc = ImLotService();
  final _search = TextEditingController();
  String? _status;
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true, _busy = false;
  int? _selId;
  Map<String, dynamic>? _d;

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

  void _err(Object m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$m'.replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      _rows = await _svc.fetchSerials(search: _search.text.trim(), status: _status);
    } catch (e) {
      _err(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _open(int id) async {
    setState(() {
      _selId = id;
      _busy = true;
    });
    kScrollTop();
    try {
      final d = await _svc.fetchSerial(id);
      if (mounted && _selId == id) setState(() => _d = d);
    } catch (e) {
      _err(e);
    }
    if (mounted) setState(() => _busy = false);
  }

  String _st(String? s, bool e) => (e ? _statusEn : _statusTh)[s] ?? (s ?? '');

  Widget _chip(String? s, bool e) => s == 'IN_STOCK'
      ? ImKit.chip(_st(s, e), ImKit.okSoft, ImKit.ok)
      : s == 'SOLD'
          ? ImKit.chip(_st(s, e), const Color(0xFFE6EDF6), const Color(0xFF1E3A5F))
          : ImKit.chip(_st(s, e), ImKit.goldSoft, ImKit.amber);

  String _party(Map<String, dynamic> r, String prefix, bool e) {
    final code = r['${prefix}_code'];
    if (code == null) return '';
    final name = e && '${r['${prefix}_name_en'] ?? ''}'.isNotEmpty ? r['${prefix}_name_en'] : r['${prefix}_name_th'];
    return '$code ${name ?? ''}'.trim();
  }

  Widget _list(bool e) {
    Widget chip(String key) => ImMasterFilterChip(label: _st(key, e), on: _status == key, onTap: () { _status = _status == key ? null : key; _load(); });
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ImMasterListHeader(
        searchCtrl: _search,
        hint: e ? 'Search serial / item / customer / doc no.' : 'ค้นหาซีเรียล / สินค้า / ลูกค้า / เลขที่เอกสาร',
        onSearch: (_) => _load(),
        countText: _loading ? (e ? 'Loading...' : 'กำลังโหลด...') : (e ? '${_rows.length} serial(s)' : '${_rows.length} ซีเรียล'),
        filters: [chip('IN_STOCK'), chip('SOLD'), chip('ISSUED'), chip('RETURNED')],
      ),
      Expanded(
        child: _loading && _rows.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : _rows.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(16),
                    child: Center(
                        child: Text(e ? 'No serials. Serials are registered when serial-tracked items are received.' : 'ไม่มีซีเรียล ซีเรียลถูกลงทะเบียนเมื่อรับสินค้าที่ติดตามซีเรียลเข้าคลัง',
                            textAlign: TextAlign.center, style: const TextStyle(color: ImKit.ink2))))
                : ListView(padding: const EdgeInsets.only(top: 2, bottom: 12), children: [
                    for (final r in _rows)
                      ImMasterListCard(
                        code: '${r['serial_no']}',
                        chips: [_chip('${r['status']}', e)],
                        name: '${r['item_code']}  ${scItemName(r, e)}',
                        meta: TextSpan(
                            text: r['status'] == 'IN_STOCK'
                                ? '${scWhName(r, e)}${r['location_code'] != null ? ' · ${r['location_code']}' : ''}${r['lot_no'] != null ? ' · ${e ? 'lot' : 'ล็อต'} ${r['lot_no']}' : ''}'
                                : '${r['last_doc_no'] ?? ''} ${scDmy(r['last_doc_date'])}${_party(r, 'customer', e).isNotEmpty ? ' · ${_party(r, 'customer', e)}' : ''}'),
                        selected: _selId == r['id'],
                        onTap: () => _open(r['id'] as int),
                      ),
                  ]),
      ),
    ]);
  }

  Widget _detail(bool e) {
    if (_selId == null) return kPlaceholder(Icons.qr_code_2_outlined, e ? 'Select a serial on the left' : 'เลือกซีเรียลจากรายการด้านซ้าย');
    final d = _d;
    if (d == null) return const Center(child: CircularProgressIndicator());
    final moves = [for (final m in (d['movements'] as List? ?? const [])) Map<String, dynamic>.from(m as Map)];
    final inStock = d['status'] == 'IN_STOCK';
    return kPage(
      header: kHeaderBar(code: '${d['serial_no']}', title: '${d['item_code']}  ${scItemName(d, e)}', badges: [_chip('${d['status']}', e)], busy: _busy, acts: const []),
      top: kKpis([
        ImKpi(e ? 'Status' : 'สถานะ', _st('${d['status']}', e),
            inStock ? '${scWhName(d, e)}${d['location_code'] != null ? ' · ${d['location_code']}' : ''}' : '${d['last_doc_no'] ?? ''} ${scDmy(d['last_doc_date'])}'),
        ImKpi(e ? 'Lot' : 'ล็อต', '${d['lot_no'] ?? '—'}', ''),
        ImKpi(e ? 'Received' : 'รับเข้า', scDmy(d['first_doc_date']).isEmpty ? '—' : scDmy(d['first_doc_date']),
            [d['first_doc_no'], _party(d, 'vendor', e)].where((x) => x != null && '$x'.isNotEmpty).join(' · ')),
        ImKpi(e ? 'Customer' : 'ลูกค้า', _party(d, 'customer', e).isEmpty ? '—' : _party(d, 'customer', e),
            d['status'] == 'SOLD' ? '${e ? 'sold' : 'ขายเมื่อ'} ${scDmy(d['last_doc_date'])}' : ''),
      ]),
      sections: [
        (0, e ? 'History' : 'ประวัติ', kCard(
            title: e ? 'Movement history' : 'ประวัติการเคลื่อนไหว',
            count: e ? '${moves.length} document(s)' : '${moves.length} เอกสาร',
            padding: EdgeInsets.zero,
            child: kTable([
              KCol(e ? 'Date' : 'วันที่', 3),
              KCol(e ? 'Document' : 'เอกสาร', 4),
              KCol(e ? 'Type' : 'ประเภท', 4),
              KCol(e ? 'Warehouse' : 'คลัง', 3),
              KCol(e ? 'Status' : 'สถานะ', 3),
              KCol(e ? 'Party' : 'คู่ค้า', 5),
            ], [
              for (final m in moves)
                [
                  kCell(scDmy(m['doc_date'])),
                  kCell('${m['doc_no'] ?? ''}', mono: true),
                  kCell(e && '${m['doc_name_eng'] ?? ''}'.isNotEmpty ? '${m['doc_name_eng']}' : '${m['doc_name_thai'] ?? ''}'),
                  kCell(m['from_warehouse_code'] != null && m['to_warehouse_code'] != null && m['from_warehouse_code'] != m['to_warehouse_code']
                      ? '${m['from_warehouse_code']} > ${m['to_warehouse_code']}'
                      : '${m['to_warehouse_code'] ?? m['from_warehouse_code'] ?? ''}'),
                  _chip('${m['to_status']}', e),
                  kCell(_party(m, 'customer', e).isNotEmpty ? _party(m, 'customer', e) : _party(m, 'vendor', e)),
                ],
            ], minWidth: 720, empty: e ? 'No movements' : 'ยังไม่มีการเคลื่อนไหว'))),
        (1, e ? 'Info' : 'ข้อมูล', kNote('${e ? 'Registered' : 'ลงทะเบียนเมื่อ'} ${scDmyHm(d['created_at'])} · ${e ? 'last change' : 'เปลี่ยนล่าสุด'} ${scDmyHm(d['updated_at'])}')),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    return ImMasterShell(
      isEnglish: e,
      initialListWidth: 320,
      barActions: [
        IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: e ? 'Refresh' : 'รีเฟรช',
          onPressed: _busy
              ? null
              : () async {
                  await _load();
                  if (_selId != null) await _open(_selId!);
                },
        ),
      ],
      list: _list(e),
      detail: _detail(e),
    );
  }
}

// lib/ar/screens/ar_ap_netting_screen.dart — หักกลบลบหนี้ AR/AP (user 2026-12-16, project_ar_ap_netting)
//   ลูกค้าที่เป็นผู้ขายด้วย (ข้อมูลลูกค้า ช่อง "เป็นผู้ขายรหัส") — เลือกใบแจ้งหนี้ AR และใบตั้งหนี้ AP ที่ค้าง ยอดสองฝั่งเท่ากัน
//   ขั้นตอน: สร้าง → ส่งขออนุมัติทันที (วงเงินอนุมัติจ่าย) → อนุมัติ → โพสต์ = ใบเสร็จรับชำระ + ใบจ่ายชำระคู่กัน
//   ลงบัญชีพักหักกลบเดียวกัน (ปุ่ม "ตั้งค่า") · ยกเลิกหลังโพสต์ = ยกเลิกทั้งคู่ · เมนูอยู่ทั้งใน AR และ AP (หน้าจอเดียวกัน)
//   ปุ่ม "จับคู่ลูกค้า-ผู้ขาย" = ผูกหลายคู่ที่เลขผู้เสียภาษี/ชื่อตรงกันในครั้งเดียว
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:anan/config/api_http.dart' as http;
import 'package:provider/provider.dart';
import '../../config/app_config.dart';
import '../../gl/models/gl_account.dart';
import '../../gl/services/gl_account_service.dart';
import '../../gl/widgets/gl_journal_preview.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_doc_approval.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../../sa/widgets/sa_doc_approval_panel.dart';
import '../../sa/widgets/sa_document_reverse_widgets.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../widgets/ar_report_kit.dart';
import '../../im/widgets/im_print_form_runner.dart';

class ArApNettingScreen extends StatefulWidget {
  const ArApNettingScreen({super.key});
  @override
  State<ArApNettingScreen> createState() => _ArApNettingScreenState();
}

typedef _Row = Map<String, dynamic>;

class _ArApNettingScreenState extends State<ArApNettingScreen> with ImMasterKit {
  bool _isEnglish = false;
  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => false;

  // รายการเอกสาร
  final _search = TextEditingController();
  String _filter = 'all';
  List<_Row> _docs = [];
  bool _loadingList = true, _busy = false;

  // เอกสารที่เลือก
  int? _selId;
  _Row? _d;
  int _tab = 0;
  ({List<GlJournalLine> ar, List<GlJournalLine> ap})? _journal;
  String? _journalErr;

  // สร้างใหม่
  bool _creating = false;
  _Row? _pair;
  DateTime _date = DateTime.now();
  final _desc = TextEditingController();
  List<_Row> _ar = [], _ap = [];
  final Map<String, TextEditingController> _amt = {}; // 'AR:id' / 'AP:id' → ยอดหักกลบ
  bool _loadingItems = false;

  @override
  void initState() {
    super.initState();
    _loadDocs();
  }

  @override
  void dispose() {
    _search.dispose();
    _desc.dispose();
    for (final c in _amt.values) {
      c.dispose();
    }
    super.dispose();
  }

  // path ทุกจุดเขียนเต็มเป็นสตริง 'ar_ap_netting/...' — scripts/genPermMap.js จับคู่ API กับเมนูจากสตริงนี้
  String get _api => AppConfig.apiAr;
  Future<Map<String, String>> _headers() async => {...await AuthService().getAuthHeader(), 'Content-Type': 'application/json'};

  String _errMsg(String body) {
    try {
      final m = json.decode(body) as Map<String, dynamic>;
      return (m['message'] ?? m['error'] ?? body).toString();
    } catch (_) {
      return body;
    }
  }

  void _snack(String m, {bool err = false}) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m.replaceFirst('Exception: ', '')), backgroundColor: err ? Colors.red : ImKit.ok));
  }

  Future<dynamic> _get(String path, [Map<String, String>? q]) async {
    final r = await http.get(Uri.parse('$_api/$path').replace(queryParameters: q), headers: await _headers());
    if (r.statusCode != 200) throw Exception(_errMsg(r.body));
    return json.decode(r.body);
  }

  Future<dynamic> _write(String method, String path, [Map<String, dynamic>? body]) async {
    final uri = Uri.parse('$_api/$path');
    final payload = json.encode(body ?? {});
    final h = await _headers();
    final r = switch (method) {
      'POST' => await http.post(uri, headers: h, body: payload),
      'DELETE' => await http.delete(uri, headers: h, body: payload),
      _ => await http.put(uri, headers: h, body: payload),
    };
    if (r.statusCode != 200 && r.statusCode != 201) throw Exception(_errMsg(r.body));
    return r.body.isEmpty ? null : json.decode(r.body);
  }

  Future<void> _loadDocs() async {
    setState(() => _loadingList = true);
    try {
      _docs = ((await _get('ar_ap_netting/docs')) as List).cast<_Row>();
    } catch (e) {
      _snack('$e', err: true);
    }
    if (mounted) setState(() => _loadingList = false);
  }

  Future<void> _open(int id) async {
    setState(() {
      _selId = id;
      _creating = false;
      _d = null;
      _tab = 0;
      _journal = null;
      _journalErr = null;
    });
    kScrollTop();
    try {
      final d = (await _get('ar_ap_netting/docs/$id')) as _Row;
      // รออนุมัติ: เปิดแท็บการอนุมัติให้เห็นคิวผู้อนุมัติทันที
      if (mounted && _selId == id) setState(() { _d = d; if (d['status'] == 'Submitted') _tab = 1; });
    } catch (e) {
      _snack('$e', err: true);
    }
  }

  ({List<GlJournalLine> ar, List<GlJournalLine> ap}) _parseJournal(dynamic j) {
    final m = j as Map<String, dynamic>;
    return (ar: GlJournalLine.listFromJson(m['ar_journal']), ap: GlJournalLine.listFromJson(m['ap_journal']));
  }

  Future<void> _loadJournal() async {
    setState(() {
      _journal = null;
      _journalErr = null;
    });
    try {
      final j = _parseJournal(await _write('POST', 'ar_ap_netting/docs/$_selId/preview'));
      if (mounted) setState(() => _journal = j);
    } catch (e) {
      if (mounted) setState(() => _journalErr = '$e'.replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _run(Future<void> Function() f, String ok, {bool reopen = true}) async {
    setState(() => _busy = true);
    try {
      await f();
      _snack(ok);
      await _loadDocs();
      if (reopen && _selId != null && _docs.any((b) => b['id'] == _selId)) {
        await _open(_selId!);
      } else if (mounted) {
        setState(() => _selId = null);
      }
    } catch (e) {
      _snack('$e', err: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirm(String title, String msg) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(title: Text(title), content: Text(msg), actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(_isEnglish ? 'Cancel' : 'ยกเลิก')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(_isEnglish ? 'Confirm' : 'ยืนยัน')),
        ]),
      ) ==
      true;

  String _journalNote(bool e) => e
      ? '* Both documents use the netting clearing account (receipt Dr / payment Cr), so it nets to zero; AR/AP accounts come from each invoice/bill'
      : '* ใบเสร็จและใบจ่ายลงบัญชีพักหักกลบเดียวกัน (ใบเสร็จ Dr / ใบจ่าย Cr) ยอดสุทธิเป็นศูนย์ · บัญชีลูกหนี้/เจ้าหนี้ตามใบแจ้งหนี้/ใบตั้งหนี้แต่ละใบ';

  Widget _journalView(({List<GlJournalLine> ar, List<GlJournalLine> ap}) j, bool e, {String? arNo, String? apNo}) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('${e ? 'AR receipt' : 'ใบเสร็จรับชำระ (AR)'}${arNo != null ? ' $arNo' : ''}', style: const TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        GlJournalPreview(lines: j.ar, isEnglish: e),
        const SizedBox(height: 14),
        Text('${e ? 'AP payment' : 'ใบจ่ายชำระ (AP)'}${apNo != null ? ' $apNo' : ''}', style: const TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        GlJournalPreview(lines: j.ap, isEnglish: e, note: _journalNote(e)),
      ]);

  Future<bool> _journalDialog(String title, ({List<GlJournalLine> ar, List<GlJournalLine> ap}) j, {Widget? head, required String okLabel}) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: (MediaQuery.of(context).size.width * 0.8).clamp(320.0, 900.0),
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (head != null) ...[head, const SizedBox(height: 12)],
                _journalView(j, _isEnglish),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(_isEnglish ? 'Cancel' : 'ยกเลิก')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(okLabel)),
          ],
        ),
      ) ==
      true;

  // ── ชื่อ / ป้าย ──
  String _cName(_Row x) => _isEnglish && '${x['customer_name_en'] ?? ''}'.trim().isNotEmpty ? '${x['customer_name_en']}' : '${x['customer_name_th'] ?? ''}';
  String _vName(_Row x) => _isEnglish && '${x['vendor_name_en'] ?? ''}'.trim().isNotEmpty ? '${x['vendor_name_en']}' : '${x['vendor_name_th'] ?? ''}';
  String _stName(String s, bool e) => e
      ? s
      : (const {'Draft': 'ร่าง', 'Submitted': 'รออนุมัติ', 'Approved': 'อนุมัติแล้ว', 'Posted': 'โพสต์แล้ว', 'Void': 'ยกเลิก', 'Deleted': 'ลบแล้ว'}[s] ?? s);
  Widget _stChip(String s, bool e) => switch (s) {
        'Posted' => ImKit.chip(_stName(s, e), ImKit.okSoft, ImKit.ok),
        'Approved' => ImKit.chip(_stName(s, e), ImKit.blueSoft, ImKit.blue),
        'Submitted' => ImKit.chip(_stName(s, e), ImKit.goldSoft, ImKit.amber),
        'Draft' => ImKit.chip(_stName(s, e), const Color(0xFFEEF1F4), ImKit.ink2),
        _ => ImKit.chip(_stName(s, e), ImKit.redSoft, ImKit.red),
      };

  // ── ตั้งค่า ──
  Future<void> _openSetup() async {
    final e = _isEnglish;
    final accountSvc = Provider.of<AccountService>(context, listen: false);
    _Row data;
    List<Account> accounts;
    try {
      data = (await _get('ar_ap_netting/setup')) as _Row;
      accounts = (await accountSvc.fetchRows()).where((a) => a.isActive && a.isNormalAccount).toList()
        ..sort((a, b) => a.accountCode.compareTo(b.accountCode));
    } catch (ex) {
      return _snack('$ex', err: true);
    }
    if (!mounted) return;
    final s = (data['setup'] as _Row?) ?? {};
    int? acc = s['clearing_account_id'] as int?, arDoc = s['ar_doc_id'] as int?, apDoc = s['ap_doc_id'] as int?, pm = s['payment_method_id'] as int?;
    final arDocs = (data['ar_docs'] as List).cast<_Row>(), apDocs = (data['ap_docs'] as List).cast<_Row>(), pms = (data['payment_methods'] as List).cast<_Row>();
    String accLabel(int? id) {
      final a = accounts.where((a) => a.id == id).firstOrNull;
      return a == null ? '' : '${a.accountCode} ${e && a.accountNameEng.isNotEmpty ? a.accountNameEng : a.accountNameThai}';
    }

    String docLabel(_Row d) => '${d['doc_code']} ${(e && '${d['doc_name_eng'] ?? ''}'.isNotEmpty ? d['doc_name_eng'] : d['doc_name_thai']) ?? ''}';
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text(e ? 'Netting settings' : 'ตั้งค่าหักกลบลบหนี้'),
          content: SizedBox(
            width: 560,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              InkWell(
                onTap: () async {
                  final a = await _pickAccount(accounts);
                  if (a != null) set(() => acc = a.id);
                },
                child: InputDecorator(
                  decoration: kDec(e ? 'Netting clearing account *' : 'บัญชีพักหักกลบลบหนี้ *', suffixIcon: const Icon(Icons.search, size: 18)),
                  child: Text(accLabel(acc), overflow: TextOverflow.ellipsis),
                ),
              ),
              const SizedBox(height: 4),
              kNote(e
                  ? 'Receipt Dr / payment Cr this account — it always nets to zero. A balance left here means a one-sided entry.'
                  : 'ใบเสร็จ Dr / ใบจ่าย Cr บัญชีนี้ — ยอดสุทธิเป็นศูนย์เสมอ ถ้ามียอดค้างแปลว่ามีรายการหักกลบที่ทำไม่ครบคู่'),
              const SizedBox(height: 14),
              DropdownButtonFormField<int>(
                value: arDocs.any((d) => d['id'] == arDoc) ? arDoc : null,
                isExpanded: true,
                decoration: kDec(e ? 'AR receipt document type *' : 'ประเภทเอกสารรับชำระ (AR) *'),
                items: [for (final d in arDocs) DropdownMenuItem(value: d['id'] as int, child: Text(docLabel(d), overflow: TextOverflow.ellipsis))],
                onChanged: (v) => set(() => arDoc = v),
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<int>(
                value: apDocs.any((d) => d['id'] == apDoc) ? apDoc : null,
                isExpanded: true,
                decoration: kDec(e ? 'AP payment document type *' : 'ประเภทเอกสารจ่ายชำระ (AP) *'),
                items: [for (final d in apDocs) DropdownMenuItem(value: d['id'] as int, child: Text(docLabel(d), overflow: TextOverflow.ellipsis))],
                onChanged: (v) => set(() => apDoc = v),
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<int?>(
                value: pms.any((m) => m['id'] == pm) ? pm : null,
                isExpanded: true,
                decoration: kDec(e ? 'Payment method label (optional)' : 'วิธีชำระที่แสดงในเอกสาร (ไม่บังคับ)'),
                items: [
                  DropdownMenuItem<int?>(value: null, child: Text(e ? '(default: OFFSET)' : '(ค่าเริ่มต้น: หักกลบลบหนี้)')),
                  for (final m in pms)
                    DropdownMenuItem<int?>(
                        value: m['id'] as int, child: Text('${m['method_code']} ${(e && '${m['method_name_en'] ?? ''}'.isNotEmpty ? m['method_name_en'] : m['method_name_th']) ?? ''}')),
                ],
                onChanged: (v) => set(() => pm = v),
              ),
              const SizedBox(height: 4),
              kNote(e ? 'The GL account always comes from the clearing account above.' : 'บัญชีที่ลงใช้บัญชีพักด้านบนเสมอ ไม่ใช้บัญชีของวิธีชำระ'),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
            FilledButton(onPressed: acc == null ? null : () => Navigator.pop(ctx, true), child: Text(e ? 'Save' : 'บันทึก')),
          ],
        ),
      ),
    );
    if (saved != true) return;
    try {
      await _write('PUT', 'ar_ap_netting/setup', {'clearing_account_id': acc, 'ar_doc_id': arDoc, 'ap_doc_id': apDoc, 'payment_method_id': pm});
      _snack(e ? 'Settings saved' : 'บันทึกการตั้งค่าแล้ว');
    } catch (ex) {
      _snack('$ex', err: true);
    }
  }

  Future<Account?> _pickAccount(List<Account> accounts) async {
    final e = _isEnglish;
    final q = TextEditingController();
    final r = await showDialog<Account>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
        final s = q.text.trim().toLowerCase();
        final l = accounts.where((a) => s.isEmpty || '${a.accountCode} ${a.accountNameThai} ${a.accountNameEng}'.toLowerCase().contains(s)).take(300).toList();
        return AlertDialog(
          title: Text(e ? 'Select GL account' : 'เลือกบัญชี GL'),
          content: SizedBox(
            width: 520,
            height: 480,
            child: Column(children: [
              TextField(controller: q, autofocus: true, decoration: kDec(e ? 'Search' : 'ค้นหา', suffixIcon: const Icon(Icons.search)), onChanged: (_) => set(() {})),
              const SizedBox(height: 8),
              Expanded(
                child: ListView(children: [
                  for (final a in l)
                    ListTile(dense: true, title: Text('${a.accountCode}  ${e && a.accountNameEng.isNotEmpty ? a.accountNameEng : a.accountNameThai}'), onTap: () => Navigator.pop(ctx, a)),
                ]),
              ),
            ]),
          ),
        );
      }),
    );
    q.dispose();
    return r;
  }

  // ── จับคู่ลูกค้า-ผู้ขาย (หลายคู่) ──
  Future<void> _openLinker() async {
    final e = _isEnglish;
    List<_Row> rows;
    try {
      rows = ((await _get('ar_ap_netting/link_suggestions')) as List).cast<_Row>();
    } catch (ex) {
      return _snack('$ex', err: true);
    }
    if (!mounted) return;
    if (rows.isEmpty) {
      return _snack(e ? 'No unlinked customer matches a vendor by tax ID or name' : 'ไม่พบลูกค้าที่ยังไม่ผูก ซึ่งเลขผู้เสียภาษีหรือชื่อตรงกับผู้ขาย');
    }
    final q = TextEditingController();
    final picked = <int, int>{}; // customer_id → vendor_id (ลูกค้า 1 รายผูกผู้ขายได้ 1 ราย)
    String matchLabel(String m) => switch (m) {
          'TAX_NAME' => e ? 'tax ID + name' : 'เลขภาษี+ชื่อ',
          'TAX' => e ? 'tax ID' : 'เลขภาษี',
          _ => e ? 'name' : 'ชื่อ',
        };
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
        final s = q.text.trim().toLowerCase();
        final l = rows.where((r) => s.isEmpty || '${r['customer_code']} ${r['customer_name_th']} ${r['vendor_code']} ${r['vendor_name_th']}'.toLowerCase().contains(s)).toList();
        return AlertDialog(
          title: Text(e ? 'Link customers to vendors' : 'จับคู่ลูกค้า-ผู้ขาย (รายเดียวกัน)'),
          content: SizedBox(
            width: 820,
            height: 560,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              kNote(e
                  ? 'Unlinked customers whose tax ID or Thai name matches a vendor. Tick the pairs that are the same company.'
                  : 'ลูกค้าที่ยังไม่ผูก ซึ่งเลขผู้เสียภาษีหรือชื่อไทยตรงกับผู้ขาย — ติ๊กคู่ที่เป็นบริษัทเดียวกัน'),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: TextField(controller: q, decoration: kDec(e ? 'Search' : 'ค้นหา', suffixIcon: const Icon(Icons.search)), onChanged: (_) => set(() {}))),
                const SizedBox(width: 8),
                TextButton(
                    onPressed: () => set(() {
                          for (final r in l.where((r) => r['match_by'] == 'TAX_NAME')) {
                            picked[r['customer_id'] as int] = r['vendor_id'] as int;
                          }
                        }),
                    child: Text(e ? 'Tick tax ID + name matches' : 'ติ๊กคู่ที่เลขภาษีและชื่อตรงกัน')),
                TextButton(onPressed: () => set(picked.clear), child: Text(e ? 'Clear' : 'ล้าง')),
              ]),
              const SizedBox(height: 6),
              Expanded(
                child: ListView(children: [
                  for (final r in l)
                    CheckboxListTile(
                      dense: true,
                      value: picked[r['customer_id']] == r['vendor_id'],
                      onChanged: (v) => set(() => v == true ? picked[r['customer_id'] as int] = r['vendor_id'] as int : picked.remove(r['customer_id'])),
                      title: Text('${r['customer_code']}  ${r['customer_name_th'] ?? ''}'),
                      subtitle: Text('→ ${r['vendor_code']}  ${r['vendor_name_th'] ?? ''}   ·   ${e ? 'tax ID' : 'เลขภาษี'} ${r['customer_tax_id'] ?? '-'} / ${r['vendor_tax_id'] ?? '-'}'),
                      secondary: ImKit.chip(matchLabel('${r['match_by']}'), r['match_by'] == 'NAME' ? ImKit.goldSoft : ImKit.okSoft, r['match_by'] == 'NAME' ? ImKit.amber : ImKit.ok),
                    ),
                ]),
              ),
            ]),
          ),
          actions: [
            Text(e ? '${picked.length} selected   ' : 'เลือก ${picked.length} คู่   '),
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
            FilledButton(onPressed: picked.isEmpty ? null : () => Navigator.pop(ctx, true), child: Text(e ? 'Link' : 'ผูกคู่ที่เลือก')),
          ],
        );
      }),
    );
    q.dispose();
    if (ok != true) return;
    try {
      final r = await _write('POST', 'ar_ap_netting/link', {
        'pairs': [for (final p in picked.entries) {'customer_id': p.key, 'vendor_id': p.value}]
      }) as _Row;
      _snack(e ? 'Linked ${r['linked']} customers' : 'ผูกแล้ว ${r['linked']} ราย');
    } catch (ex) {
      _snack('$ex', err: true);
    }
  }

  // ── สร้างใหม่ ──
  void _startNew() {
    setState(() {
      _creating = true;
      _selId = null;
      _d = null;
      _pair = null;
      _ar = [];
      _ap = [];
      _desc.clear();
      _clearAmounts();
    });
    kScrollTop();
  }

  void _clearAmounts() {
    for (final c in _amt.values) {
      c.dispose();
    }
    _amt.clear();
  }

  Future<void> _pickPair() async {
    final e = _isEnglish;
    List<_Row> pairs;
    try {
      pairs = ((await _get('ar_ap_netting/pairs')) as List).cast<_Row>()..sort((a, b) => arNum(b['nettable']).compareTo(arNum(a['nettable'])));
    } catch (ex) {
      return _snack('$ex', err: true);
    }
    if (!mounted) return;
    if (pairs.isEmpty) {
      return _snack(
          e ? 'No customer is linked to a vendor yet — use "Link customers to vendors" or the customer record' : 'ยังไม่มีลูกค้าที่ผูกกับผู้ขาย — ใช้ปุ่ม "จับคู่ลูกค้า-ผู้ขาย" หรือตั้งที่ข้อมูลลูกค้า',
          err: true);
    }
    final q = TextEditingController();
    final r = await showDialog<_Row>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
        final s = q.text.trim().toLowerCase();
        final l = pairs.where((p) => s.isEmpty || '${p['customer_code']} ${p['customer_name_th']} ${p['vendor_code']} ${p['vendor_name_th']}'.toLowerCase().contains(s)).toList();
        return AlertDialog(
          title: Text(e ? 'Select customer / vendor' : 'เลือกคู่ลูกค้า-ผู้ขาย'),
          content: SizedBox(
            width: 760,
            height: 520,
            child: Column(children: [
              TextField(controller: q, autofocus: true, decoration: kDec(e ? 'Search' : 'ค้นหา', suffixIcon: const Icon(Icons.search)), onChanged: (_) => set(() {})),
              const SizedBox(height: 8),
              Expanded(
                child: ListView(children: [
                  for (final p in l)
                    ListTile(
                      dense: true,
                      enabled: arNum(p['nettable']) > 0,
                      title: Text('${p['customer_code']}  ${_cName(p)}  →  ${p['vendor_code']}'),
                      subtitle: Text(e
                          ? 'AR open ${arMoney.format(arNum(p['ar_open']))} · AP open ${arMoney.format(arNum(p['ap_open']))}'
                          : 'ลูกหนี้ค้าง ${arMoney.format(arNum(p['ar_open']))} · เจ้าหนี้ค้าง ${arMoney.format(arNum(p['ap_open']))}'),
                      trailing: Text(arMoney.format(arNum(p['nettable'])), style: const TextStyle(fontWeight: FontWeight.bold)),
                      onTap: () => Navigator.pop(ctx, p),
                    ),
                ]),
              ),
            ]),
          ),
        );
      }),
    );
    q.dispose();
    if (r == null) return;
    setState(() {
      _pair = r;
      _ar = [];
      _ap = [];
      _clearAmounts();
      _loadingItems = true;
    });
    try {
      final j = (await _get('ar_ap_netting/open_items', {'customer_id': '${r['customer_id']}'})) as _Row;
      if (!mounted) return;
      setState(() {
        _ar = (j['ar'] as List).cast<_Row>();
        _ap = (j['ap'] as List).cast<_Row>();
      });
    } catch (ex) {
      _snack('$ex', err: true);
    } finally {
      if (mounted) setState(() => _loadingItems = false);
    }
  }

  bool _free(_Row x) => '${x['in_net_no'] ?? ''}'.isEmpty && '${x['in_run_no'] ?? ''}'.isEmpty;
  String _k(String side, _Row x) => '$side:${x['id']}';
  double _amtOf(String key) => double.tryParse(_amt[key]?.text.replaceAll(',', '') ?? '') ?? 0;
  double _sum(String side, List<_Row> l) => l.where((x) => _amt.containsKey(_k(side, x))).fold(0.0, (s, x) => s + _amtOf(_k(side, x)));

  void _toggle(String side, _Row x, bool on, [double? amount]) {
    final key = _k(side, x);
    if (on) {
      final v = (amount ?? arNum(x['balance_amount_lc'])).toStringAsFixed(2);
      _amt[key] == null ? _amt[key] = TextEditingController(text: v) : _amt[key]!.text = v;
    } else {
      _amt.remove(key)?.dispose();
    }
  }

  // จับคู่ยอดอัตโนมัติ: ยอดหักกลบ = ยอดค้างฝั่งที่น้อยกว่า ตัดจากใบที่ครบกำหนดก่อนทั้งสองฝั่ง
  void _autoMatch() {
    final ar = _ar.where(_free).toList(), ap = _ap.where(_free).toList();
    final target = [ar.fold(0.0, (s, x) => s + arNum(x['balance_amount_lc'])), ap.fold(0.0, (s, x) => s + arNum(x['balance_amount_lc']))].reduce((a, b) => a < b ? a : b);
    setState(() {
      _clearAmounts();
      for (final (side, list) in [('AR', ar), ('AP', ap)]) {
        var left = (target * 100).round() / 100;
        for (final x in list) {
          if (left <= 0.004) break;
          final take = arNum(x['balance_amount_lc']) < left ? arNum(x['balance_amount_lc']) : left;
          _toggle(side, x, true, take);
          left = ((left - take) * 100).round() / 100;
        }
      }
    });
  }

  Map<String, dynamic> _body() => {
        'doc_date': arYmd.format(_date),
        'customer_id': _pair!['customer_id'],
        'vendor_id': _pair!['vendor_id'],
        'description': _desc.text.trim().isEmpty ? null : _desc.text.trim(),
        'ar_items': [
          for (final x in _ar)
            if (_amt.containsKey(_k('AR', x))) {'id': x['id'], 'amount': _amtOf(_k('AR', x))}
        ],
        'ap_items': [
          for (final x in _ap)
            if (_amt.containsKey(_k('AP', x))) {'id': x['id'], 'amount': _amtOf(_k('AP', x))}
        ],
      };

  Future<void> _create() async {
    final e = _isEnglish;
    final arT = _sum('AR', _ar), apT = _sum('AP', _ap);
    if (arT <= 0 || apT <= 0) return _snack(e ? 'Select at least one item on each side' : 'กรุณาเลือกเอกสารทั้งสองฝั่ง', err: true);
    if ((arT - apT).abs() > 0.005) {
      return _snack(e ? 'Both sides must be equal (AR ${arMoney.format(arT)} / AP ${arMoney.format(apT)})' : 'ยอดสองฝั่งต้องเท่ากัน (ลูกหนี้ ${arMoney.format(arT)} / เจ้าหนี้ ${arMoney.format(apT)})',
          err: true);
    }
    final body = _body();
    setState(() => _busy = true);
    ({List<GlJournalLine> ar, List<GlJournalLine> ap}) journal;
    try {
      journal = _parseJournal(await _write('POST', 'ar_ap_netting/preview', body));
    } catch (ex) {
      _snack('$ex', err: true);
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    final ok = await _journalDialog(e ? 'Create netting and request approval' : 'สร้างการหักกลบและส่งขออนุมัติ', journal,
        head: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${_pair!['customer_code']} ${_cName(_pair!)} ↔ ${_pair!['vendor_code']} · ${arMoney.format(arT)} · ${arDmy.format(_date)}'),
          Text(e ? 'Posted only after it is approved (payment limit).' : 'โพสต์ได้หลังได้รับอนุมัติแล้วเท่านั้น (ตามวงเงินอนุมัติจ่าย)', style: TextStyle(fontSize: 12, color: Colors.orange[800])),
        ]),
        okLabel: e ? 'Confirm' : 'ยืนยัน');
    if (!ok || !mounted) return;
    final menuId = MenuScope.of(context)?.id;
    setState(() => _busy = true);
    try {
      final created = await _write('POST', 'ar_ap_netting/docs', body) as _Row;
      String? submitErr;
      try {
        await _write('PUT', 'ar_ap_netting/docs/${created['id']}/submit', {'menu_id': menuId});
      } catch (ex) {
        submitErr = '$ex'.replaceFirst('Exception: ', '');
      }
      await _loadDocs();
      await _open(created['id'] as int);
      submitErr == null
          ? _snack(e ? 'Netting ${created['doc_no']} created and submitted for approval' : 'สร้าง ${created['doc_no']} และส่งขออนุมัติแล้ว')
          : _snack(e ? '${created['doc_no']} saved as draft but could not be submitted: $submitErr' : 'บันทึก ${created['doc_no']} เป็นร่างแล้ว แต่ส่งขออนุมัติไม่ได้: $submitErr', err: true);
    } catch (ex) {
      _snack('$ex', err: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _post() async {
    final e = _isEnglish;
    setState(() => _busy = true);
    ({List<GlJournalLine> ar, List<GlJournalLine> ap}) journal;
    try {
      journal = _parseJournal(await _write('POST', 'ar_ap_netting/docs/$_selId/preview'));
    } catch (ex) {
      _snack('$ex', err: true);
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    final ok = await _journalDialog(e ? 'Post ${_d!['doc_no']}' : 'โพสต์ ${_d!['doc_no']}', journal,
        head: Text(e ? 'Creates the AR receipt and the AP payment together.' : 'ระบบจะสร้างใบเสร็จรับชำระและใบจ่ายชำระพร้อมกัน'), okLabel: e ? 'Post' : 'โพสต์');
    if (ok) await _run(() => _write('PUT', 'ar_ap_netting/docs/$_selId/post'), e ? 'Posted' : 'โพสต์แล้ว');
  }

  Future<void> _reasonAction(String path, String title, String msg, String label, Color color, String ok) async {
    final why = await showDocReasonDialog(context, isEnglish: _isEnglish, title: title, message: msg, confirmLabel: label, confirmColor: color);
    if (why != null) await _run(() => _write('PUT', 'ar_ap_netting/docs/$_selId/$path', {'reason': why}), ok);
  }

  // ── รายการซ้าย ──
  Widget _list(bool e) {
    final q = _search.text.trim().toLowerCase();
    final l = _docs
        .where((b) =>
            (_filter == 'all' || b['status'] == _filter) &&
            (q.isEmpty || '${b['doc_no']} ${b['customer_code']} ${b['customer_name_th']} ${b['vendor_code']} ${b['description'] ?? ''}'.toLowerCase().contains(q)))
        .toList();
    int n(String s) => _docs.where((b) => b['status'] == s).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ImMasterListHeader(
        searchCtrl: _search,
        hint: e ? 'Search no. / customer' : 'ค้นหาเลขที่ / ลูกค้า',
        onSearch: (_) => setState(() {}),
        filters: [
          ImMasterFilterChip(label: '${e ? 'All' : 'ทั้งหมด'} ${_docs.length}', on: _filter == 'all', onTap: () => setState(() => _filter = 'all')),
          for (final s in const ['Draft', 'Submitted', 'Approved', 'Posted', 'Void'])
            if (n(s) > 0) ImMasterFilterChip(label: '${_stName(s, e)} ${n(s)}', on: _filter == s, onTap: () => setState(() => _filter = s)),
        ],
        countText: e ? '${l.length} documents' : '${l.length} เอกสาร',
      ),
      Expanded(
        child: _loadingList
            ? const Center(child: CircularProgressIndicator())
            : ListView(children: [
                if (_creating) ImMasterListCard(code: e ? 'New netting (not saved)' : 'หักกลบใหม่ (ยังไม่บันทึก)', name: e ? 'select items on the right' : 'เลือกเอกสารด้านขวา', selected: true, onTap: () {}),
                for (final b in l)
                  ImMasterListCard(
                    code: '${b['doc_no'] ?? ''}',
                    chips: [_stChip('${b['status']}', e)],
                    name: '${b['customer_code']} ${_cName(b)}',
                    meta: TextSpan(text: '${arDate(b['doc_date'])} · ↔ ${b['vendor_code']} · ${arMoney.format(arNum(b['amount_lc']))}'),
                    selected: !_creating && _selId == b['id'],
                    active: b['status'] != 'Deleted' && b['status'] != 'Void',
                    onTap: () => _open(b['id'] as int),
                  ),
              ]),
      ),
    ]);
  }

  // ── ตารางเลือกเอกสารฝั่งหนึ่ง ──
  Widget _pickTable(String side, List<_Row> list, bool e) {
    final rows = <List<Widget>>[];
    final colors = <Color?>[];
    for (final x in list) {
      final key = _k(side, x);
      final on = _amt.containsKey(key);
      final ref = '${x['in_net_no'] ?? x['in_run_no'] ?? ''}';
      rows.add([
        Row(mainAxisSize: MainAxisSize.min, children: [
          Checkbox(value: on, onChanged: ref.isNotEmpty ? null : (v) => setState(() => _toggle(side, x, v == true))),
          Flexible(child: kCell('${x['doc_no'] ?? ''}')),
        ]),
        kCell(arDate(x['due_date'] ?? x['doc_date'])),
        kCell(arMoney.format(arNum(x['balance_amount_lc'])), mono: true),
        on
            ? SizedBox(
                width: 120,
                child: TextField(
                  controller: _amt[key],
                  textAlign: TextAlign.right,
                  style: const TextStyle(fontSize: 12.5),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.,]'))],
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 7)),
                ),
              )
            : (ref.isNotEmpty ? ImKit.chip(e ? 'in $ref' : 'อยู่ใน $ref', ImKit.goldSoft, ImKit.amber) : kCell('')),
      ]);
      colors.add(on ? kTheme.soft : null);
    }
    return kTable([
      KCol(e ? 'Document' : 'เอกสาร', 5),
      KCol(e ? 'Due' : 'ครบกำหนด', 3),
      KCol(e ? 'Outstanding' : 'คงค้าง', 3, num: true),
      KCol(e ? 'Net off' : 'ยอดหักกลบ', 3, num: true),
    ], rows, rowColors: colors, minWidth: 560, rowMinHeight: 40, empty: e ? 'No open items' : 'ไม่มีเอกสารค้าง');
  }

  Widget _newPage(bool e) {
    final arT = _sum('AR', _ar), apT = _sum('AP', _ap), diff = arT - apT;
    final canCreate = MenuScope.of(context)?.canCreate ?? true;
    final ready = _pair != null && arT > 0 && (diff.abs() < 0.005);
    return kPage(
      header: kHeaderBar(
        title: e ? 'New netting' : 'หักกลบลบหนี้ใหม่',
        acts: [
          DocBarAction(e ? 'Cancel' : 'ยกเลิก', () => setState(() => _creating = false), fg: kInk),
          DocBarAction(e ? 'Create and request approval' : 'สร้างและส่งขออนุมัติ', _busy || !ready || !canCreate ? null : _create,
              fg: const Color(0xFF0B3A2A), bg: ImKit.gold, primary: true),
        ],
        busy: _busy,
      ),
      top: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        kCard(
          title: e ? 'Netting' : 'การหักกลบ',
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            kRow([
              kFk(
                label: e ? 'Customer ↔ vendor *' : 'ลูกค้า ↔ ผู้ขาย *',
                text: _pair == null ? '' : '${_pair!['customer_code']} ${_cName(_pair!)}  ↔  ${_pair!['vendor_code']} ${_vName(_pair!)}',
                hasValue: _pair != null,
                onSearch: _pickPair,
              ),
              kDate(e ? 'Date *' : 'วันที่ *', _date, (d) => setState(() => _date = d ?? _date)),
            ], const [3, 1]),
            const SizedBox(height: 10),
            kTxt(e ? 'Description' : 'คำอธิบาย', _desc),
          ]),
        ),
        if (_pair != null) ...[
          const SizedBox(height: 12),
          kKpis([
            ImKpi(e ? 'AR selected' : 'ลูกหนี้ที่หัก', arMoney.format(arT), '${_ar.where((x) => _amt.containsKey(_k('AR', x))).length} ${e ? 'items' : 'ใบ'}'),
            ImKpi(e ? 'AP selected' : 'เจ้าหนี้ที่หัก', arMoney.format(apT), '${_ap.where((x) => _amt.containsKey(_k('AP', x))).length} ${e ? 'items' : 'ใบ'}'),
            ImKpi(e ? 'Difference' : 'ผลต่าง', arMoney.format(diff), diff.abs() < 0.005 ? (e ? 'balanced' : 'เท่ากันแล้ว') : (e ? 'must be zero' : 'ต้องเป็นศูนย์'), warn: diff.abs() >= 0.005),
          ]),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: _loadingItems ? null : _autoMatch,
              icon: const Icon(Icons.auto_fix_high, size: 16),
              label: Text(e ? 'Auto-match (smaller side, oldest first)' : 'จับคู่ยอดอัตโนมัติ (ยอดฝั่งที่น้อยกว่า ตัดใบที่ครบกำหนดก่อน)'),
            ),
          ),
        ],
      ]),
      sections: _pair == null
          ? const []
          : [
              (0, '', _loadingItems
                  ? const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()))
                  : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(child: kCard(title: e ? 'AR invoices (customer owes us)' : 'ลูกหนี้ — ใบแจ้งหนี้ที่ลูกค้าค้างเรา', padding: EdgeInsets.zero, child: _pickTable('AR', _ar, e))),
                      const SizedBox(width: 12),
                      Expanded(child: kCard(title: e ? 'AP bills (we owe the vendor)' : 'เจ้าหนี้ — ใบตั้งหนี้ที่เราค้างผู้ขาย', padding: EdgeInsets.zero, child: _pickTable('AP', _ap, e))),
                    ])),
            ],
    );
  }

  // ── เอกสารที่เลือก ──
  Widget _viewPage(bool e) {
    final d = _d;
    if (d == null) return const Center(child: CircularProgressIndicator());
    final status = '${d['status']}';
    final menu = MenuScope.of(context);
    final lines = (d['lines'] as List? ?? const []).cast<_Row>();
    final rows = <List<Widget>>[];
    final colors = <Color?>[];
    for (final side in const ['AR', 'AP']) {
      final l = lines.where((x) => x['side'] == side).toList();
      rows.add([
        kCell(side == 'AR' ? (e ? 'AR — customer invoices' : 'ลูกหนี้ — ใบแจ้งหนี้') : (e ? 'AP — vendor bills' : 'เจ้าหนี้ — ใบตั้งหนี้'), bold: true),
        kCell(''),
        kCell(arMoney.format(l.fold(0.0, (s, x) => s + arNum(x['amount_lc']))), mono: true, bold: true),
      ]);
      colors.add(const Color(0xFFF3F5F6));
      for (final x in l) {
        rows.add([Padding(padding: const EdgeInsets.only(left: 20), child: kCell('${x['doc_no'] ?? ''}')), kCell(arDate(x['due_date'] ?? x['doc_date'])), kCell(arMoney.format(arNum(x['amount_lc'])), mono: true)]);
        colors.add(null);
      }
    }
    final acts = <DocBarAction>[
      if (status == 'Draft' && (menu?.canDelete ?? true))
        DocBarAction(e ? 'Delete' : 'ลบ', _busy
            ? null
            : () async {
                if (await _confirm(e ? 'Delete netting' : 'ลบการหักกลบ', e ? 'Delete ${d['doc_no']}?' : 'ลบ ${d['doc_no']}?')) {
                  await _run(() => _write('DELETE', 'ar_ap_netting/docs/$_selId'), e ? 'Deleted' : 'ลบแล้ว', reopen: false);
                }
              }, fg: ImKit.red),
      if ((status == 'Submitted' || status == 'Approved') && (menu?.canDelete ?? true))
        DocBarAction(
            e ? 'Reverse to draft' : 'ถอยเป็นร่าง',
            _busy
                ? null
                : () => _reasonAction('reverse', e ? 'Reverse to draft' : 'ถอยเป็นร่าง', e ? 'Pending approvals are skipped; it must be submitted again.' : 'ผู้อนุมัติที่ยังไม่ตัดสินจะถูกข้าม ต้องส่งขออนุมัติใหม่',
                    e ? 'Reverse' : 'ถอยเป็นร่าง', Colors.orange.shade800, e ? 'Reversed to draft' : 'ถอยเป็นร่างแล้ว'),
            fg: kInk),
      if (status == 'Posted' && (menu?.canDelete ?? true))
        DocBarAction(
            e ? 'Void' : 'ยกเลิก',
            _busy
                ? null
                : () => _reasonAction(
                    'void',
                    e ? 'Void netting' : 'ยกเลิกการหักกลบ',
                    e
                        ? 'Voids receipt ${d['ar_doc_no']} and payment ${d['ap_doc_no']} together (reversing entries dated today) and restores the balances.'
                        : 'ยกเลิกใบเสร็จ ${d['ar_doc_no']} และใบจ่าย ${d['ap_doc_no']} พร้อมกัน (กลับรายการบัญชีวันนี้) และคืนยอดค้างทั้งสองฝั่ง',
                    e ? 'Void' : 'ยกเลิก',
                    ImKit.red,
                    e ? 'Voided' : 'ยกเลิกแล้ว'),
            fg: ImKit.red),
      if (status == 'Draft' && (menu?.canCreate ?? true))
        DocBarAction(e ? 'Request approval' : 'ขออนุมัติ', _busy
            ? null
            : () async {
                final menuId = menu?.id;
                if (await _confirm(e ? 'Submit for approval' : 'ส่งขออนุมัติ', e ? 'Submit ${d['doc_no']} for approval?' : 'ส่งขออนุมัติ ${d['doc_no']}?')) {
                  await _run(() => _write('PUT', 'ar_ap_netting/docs/$_selId/submit', {'menu_id': menuId}), e ? 'Submitted for approval' : 'ส่งขออนุมัติแล้ว');
                }
              }, fg: Colors.white, bg: kInk, primary: true),
      // หนังสือยืนยันการหักกลบ (แบบฟอร์ม NETTING_CONFIRM) — ส่งให้คู่ค้าลงนามได้ตั้งแต่ร่าง
      if (status != 'Void' && status != 'Deleted')
        DocBarAction(e ? 'Print confirmation' : 'พิมพ์หนังสือยืนยัน', _busy ? null : () => showImQuickPrintDialog(context, module: 'NET', recordId: _selId!), fg: kInk),
      // อนุมัติจากแถบปุ่ม (เหมือนหน้าเอกสารอื่น) — เฉพาะผู้มีสิทธิ์อนุมัติเมนูและถึงคิวตัวเอง
      if (status == 'Submitted' && (menu?.canApprove ?? true) &&
          isMyApprovalTurn(DocApprovalStep.listFromJson(d['approvals']), Provider.of<AuthService>(context, listen: false).currentUser?.id, d['approval_mode']))
        DocBarAction(e ? 'Approve' : 'อนุมัติ', _busy
            ? null
            : () async {
                if (await _confirm(e ? 'Approve netting' : 'อนุมัติการหักกลบ', e ? 'Approve ${d['doc_no']}?' : 'อนุมัติ ${d['doc_no']}?')) {
                  await _run(() => _write('PUT', 'ar_ap_netting/docs/$_selId/approve', {'remarks': null}), e ? 'Approved' : 'อนุมัติแล้ว');
                }
              }, fg: Colors.white, bg: Colors.green.shade600, primary: true),
      if (status == 'Approved' && (menu?.canCreate ?? true)) DocBarAction(e ? 'Post' : 'โพสต์', _busy ? null : _post, fg: const Color(0xFF0B3A2A), bg: ImKit.gold, primary: true),
    ];
    final posted = status == 'Posted' || status == 'Void';
    return kPage(
      header: kHeaderBar(
        code: '${d['doc_no'] ?? ''}',
        title: '${d['customer_code']} ${_cName(d)} ↔ ${d['vendor_code']}',
        badges: [_stChip(status, e)],
        acts: acts,
        busy: _busy,
      ),
      top: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        kKpis([
          ImKpi(e ? 'Netted amount' : 'ยอดหักกลบ', arMoney.format(arNum(d['amount_lc'])), arDate(d['doc_date'])),
          ImKpi(e ? 'Customer' : 'ลูกค้า', '${d['customer_code']}', _cName(d)),
          ImKpi(e ? 'Vendor' : 'ผู้ขาย', '${d['vendor_code']}', _vName(d)),
          ImKpi(e ? 'Documents created' : 'เอกสารที่สร้าง', posted ? '${d['ar_doc_no'] ?? '-'} / ${d['ap_doc_no'] ?? '-'}' : '-',
              posted ? (e ? 'receipt / payment' : 'ใบเสร็จ / ใบจ่าย') : (e ? 'created when posted' : 'สร้างเมื่อโพสต์')),
        ]),
        if ('${d['description'] ?? ''}'.isNotEmpty) ...[const SizedBox(height: 8), kNote('${d['description']}')],
        if (status == 'Void' && '${d['void_reason'] ?? ''}'.isNotEmpty) ...[const SizedBox(height: 4), kNote('${e ? 'Void reason' : 'เหตุผลการยกเลิก'}: ${d['void_reason']}', color: ImKit.red)],
        const SizedBox(height: 12),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final (i, t) in [(0, '${e ? 'Items' : 'รายการ'} ${lines.length}'), (1, e ? 'Approval' : 'การอนุมัติ'), (2, posted ? (e ? 'Journal' : 'รายการบัญชี') : (e ? 'Journal (preview)' : 'รายการบัญชี (ตัวอย่าง)'))])
            ReportChip(t, _tab == i, () {
              setState(() => _tab = i);
              if (i == 2 && _journal == null) _loadJournal();
            }),
        ]),
      ]),
      sections: [
        (0, '', switch (_tab) {
          1 => kCard(
              title: e ? 'Approval' : 'การอนุมัติ',
              child: DocApprovalPanel(
                docNo: '${d['doc_no'] ?? ''}',
                approvals: DocApprovalStep.listFromJson(d['approvals']),
                approvalMode: d['approval_mode'],
                awaiting: status == 'Submitted',
                onApprove: (r) => _write('PUT', 'ar_ap_netting/docs/$_selId/approve', {'remarks': r}),
                onReject: (r) => _write('PUT', 'ar_ap_netting/docs/$_selId/reject', {'remarks': r}),
                onDone: () async {
                  await _loadDocs();
                  await _open(_selId!);
                },
              )),
          2 => kCard(
              title: e ? 'Journal' : 'รายการบัญชี',
              child: _journalErr != null
                  ? kNote(_journalErr!, color: ImKit.red)
                  : (_journal == null
                      ? const Center(child: CircularProgressIndicator())
                      : _journalView(_journal!, e, arNo: posted ? '${d['ar_doc_no'] ?? ''}' : null, apNo: posted ? '${d['ap_doc_no'] ?? ''}' : null))),
          _ => kCard(
              title: e ? 'Netted items' : 'เอกสารที่หักกลบ',
              padding: EdgeInsets.zero,
              child: kTable([
                KCol(e ? 'Document' : 'เอกสาร', 7),
                KCol(e ? 'Due' : 'ครบกำหนด', 3),
                KCol(e ? 'Amount' : 'ยอดหักกลบ', 3, num: true),
              ], rows, rowColors: colors, minWidth: 640, empty: e ? 'No items' : 'ไม่มีรายการ')),
        }),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    _isEnglish = context.watch<LanguageProvider>().isEnglish;
    final e = _isEnglish;
    final menu = MenuScope.of(context);
    final canCreate = menu?.canCreate ?? true;
    return ImMasterShell(
      isEnglish: e,
      initialListWidth: 320,
      barActions: [
        IconButton(icon: const Icon(Icons.refresh), tooltip: e ? 'Refresh' : 'รีเฟรช', onPressed: _busy ? null : _loadDocs),
        if (canCreate) IconButton(icon: const Icon(Icons.link), tooltip: e ? 'Link customers to vendors' : 'จับคู่ลูกค้า-ผู้ขาย', onPressed: _busy ? null : _openLinker),
        if (canCreate) IconButton(icon: const Icon(Icons.settings_outlined), tooltip: e ? 'Settings' : 'ตั้งค่า', onPressed: _busy ? null : _openSetup),
        if (canCreate) ImKit.barButton(context, e ? 'New netting' : 'หักกลบใหม่', Icons.add, _startNew, primary: true),
      ],
      list: _list(e),
      detail: _creating
          ? _newPage(e)
          : _selId == null
              ? kPlaceholder(Icons.compare_arrows, e ? 'Select a netting or press New netting' : 'เลือกเอกสาร หรือกด "หักกลบใหม่"')
              : _viewPage(e),
    );
  }
}

// lib/ap/screens/ap_fx_revaluation_screen.dart — ปรับมูลค่าเจ้าหนี้ตามอัตราแลกเปลี่ยน แบบ IM design B (สำเนาจากหน้า AR — สุทธิแสดงเป็นกำไร(+)/ขาดทุน(−) ส่วนผลต่างรายเอกสาร = เจ้าหนี้เพิ่ม/ลด) (user 2026-12-02, project_ap_redesign_parts ส่วนที่ 2)
//   ซ้าย: รายการปรับมูลค่า (ค้นหา กรองสถานะ แสดงที่ลบแล้ว) · ขวา: แถบหัวพร้อมปุ่มตามสถานะ + ตัวเลขสรุป + แท็บ เอกสาร/รายการบัญชี/ประวัติ
//   สร้างใหม่: วันที่ วิธี (กลับรายการ/เกิดจริง) วันกลับรายการ หมายเหตุ + ตารางอัตราแยกสกุลเงิน (ค่าตั้งต้น = อัตราปัจจุบันในระบบ แก้ได้)
//   ถอยเป็นร่าง → โพสต์ใหม่ด้วยเลขที่รายการบัญชีเดิม หรือลบ; ยกเลิกใช้เมื่อถอยไม่ได้ — ทุกการกระทำต้องมีเหตุผล (ตรรกะเดิม)
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../gl/widgets/gl_journal_preview.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_document_reverse_log.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../../sa/widgets/sa_document_reverse_widgets.dart';
import '../models/ap_year_end.dart';
import '../services/ap_year_end_service.dart';
import '../widgets/ap_report_kit.dart';

class ApFxRevaluationScreen extends StatefulWidget {
  const ApFxRevaluationScreen({super.key});

  @override
  State<ApFxRevaluationScreen> createState() => _ApFxRevaluationScreenState();
}

class _ApFxRevaluationScreenState extends State<ApFxRevaluationScreen> with ImMasterKit {
  final _svc = ApYearEndService();
  static final _rate = NumberFormat('#,##0.0000##', 'en_US');
  bool _isEnglish = false;
  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => false;

  final _search = TextEditingController();
  String _filter = 'all';
  bool _showDeleted = false;
  List<ApFxRevaluationHeader> _rows = [];
  bool _loading = true, _busy = false;

  ApFxRevaluationHeader? _sel;
  List<ApFxRevaluationDetail> _details = [];
  DocActions _actions = const DocActions();
  List<GlJournalLine> _journal = [];
  bool _journalPosted = false;
  String? _journalError;

  // สร้างใหม่
  bool _creating = false;
  DateTime _date = DateTime(DateTime.now().year, 12, 31);
  DateTime? _revDate = DateTime(DateTime.now().year + 1, 1, 1);
  String _method = 'reversing';
  final _note = TextEditingController();
  List<Map<String, dynamic>> _curs = [];
  final Map<int, TextEditingController> _rateCtrl = {};
  List<Map<String, dynamic>> _preview = [];
  double _previewTotal = 0;
  List<GlJournalLine> _previewJournal = [];
  String? _previewJournalError;

  int _tab = 0;
  final Set<String> _collapsed = {};

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  @override
  void dispose() {
    _search.dispose();
    _note.dispose();
    for (final c in _rateCtrl.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _err(Object e) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e'.replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
  }

  Future<void> _loadAll() async {
    setState(() => _loading = true);
    try {
      await ApFilter.loadLookups(); // สกุลเงินหลัก (หัวคอลัมน์) — ไม่ใช้ THB ตายตัว
      _rows = await _svc.fetchRevaluations(showDeleted: _showDeleted);
    } catch (e) {
      _err(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _select(ApFxRevaluationHeader r) async {
    setState(() {
      _sel = r;
      _creating = false;
      _busy = true;
      _tab = 0;
      _collapsed.clear();
    });
    kScrollTop();
    try {
      final d = await _svc.fetchRevaluationDetail(r.id);
      if (!mounted) return;
      setState(() {
        _sel = ApFxRevaluationHeader.fromJson(d['header'] as Map<String, dynamic>);
        _details = [for (final x in (d['details'] as List)) ApFxRevaluationDetail.fromJson(x as Map<String, dynamic>)];
        _actions = DocActions.fromJson(d);
        _journal = GlJournalLine.listFromJson(d['journal']);
        _journalPosted = d['journal_posted'] == true;
        _journalError = d['journal_error']?.toString();
      });
    } catch (e) {
      _err(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _startNew() async {
    setState(() {
      _creating = true;
      _sel = null;
      _preview = [];
      _previewJournal = [];
      _tab = 0;
    });
    await _loadCurrencies();
  }

  Future<void> _loadCurrencies() async {
    setState(() => _busy = true);
    try {
      final l = await _svc.fetchOutstandingCurrencies(arYmd.format(_date));
      for (final c in l) {
        final id = (c['currency_id'] as num).toInt();
        _rateCtrl[id] ??= TextEditingController(text: arNum(c['system_rate']) > 0 ? _rate.format(arNum(c['system_rate'])) : '');
      }
      if (mounted) {
        setState(() {
          _curs = l;
          _preview = [];
        });
      }
    } catch (e) {
      _err(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Map<String, double> get _rates => {
        for (final c in _curs)
          if ((double.tryParse(_rateCtrl[(c['currency_id'] as num).toInt()]?.text.replaceAll(',', '') ?? '') ?? 0) > 0)
            '${c['currency_id']}': double.parse(_rateCtrl[(c['currency_id'] as num).toInt()]!.text.replaceAll(',', '')),
      };

  Future<void> _runPreview() async {
    final e = _isEnglish;
    if (_rates.isEmpty) return _err(e ? 'Enter the new rate for at least one currency' : 'กรุณาใส่อัตราใหม่อย่างน้อย 1 สกุล');
    setState(() => _busy = true);
    try {
      final d = await _svc.previewReval(revalDate: arYmd.format(_date), yearEndRates: _rates, method: _method);
      if (!mounted) return;
      setState(() {
        _preview = [for (final x in (d['details'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        _previewTotal = arNum(d['total_fx_gain_loss']);
        _previewJournal = GlJournalLine.listFromJson(d['journal']);
        _previewJournalError = d['journal_error']?.toString();
      });
    } catch (ex) {
      _err(ex);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    final e = _isEnglish;
    if (_rates.isEmpty) return _err(e ? 'Enter the new rate for at least one currency' : 'กรุณาใส่อัตราใหม่อย่างน้อย 1 สกุล');
    setState(() => _busy = true);
    try {
      final id = await _svc.createReval(
        revalDate: arYmd.format(_date),
        periodYear: _date.year,
        method: _method,
        reversalDate: _method == 'reversing' && _revDate != null ? arYmd.format(_revDate!) : null,
        note: _note.text.trim().isEmpty ? null : _note.text.trim(),
        yearEndRates: _rates,
      );
      await _loadAll();
      final r = _rows.where((x) => x.id == id).firstOrNull;
      if (r != null) await _select(r);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'Draft saved' : 'บันทึกร่างแล้ว'), backgroundColor: ImKit.ok));
    } catch (ex) {
      _err(ex);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _act(int id, Future<void> Function() f) async {
    setState(() => _busy = true);
    try {
      await f();
      await _loadAll();
      final r = _rows.where((x) => x.id == id).firstOrNull;
      if (r != null) {
        await _select(r);
      } else if (mounted) {
        setState(() => _sel = null);
      }
    } catch (ex) {
      _err(ex);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _reason(String title, String msg, String label, {Color color = Colors.red}) =>
      showDocReasonDialog(context, isEnglish: _isEnglish, title: title, message: msg, confirmLabel: label, confirmColor: color);

  Future<void> _post(int id) async {
    final e = _isEnglish;
    final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
              title: Text(e ? 'Post revaluation' : 'ผ่านรายการปรับมูลค่า'),
              content: Text(e ? 'Post this revaluation and create the GL entry?' : 'ผ่านรายการนี้และสร้างรายการบัญชี?'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
                FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(e ? 'Post' : 'ผ่านรายการ')),
              ],
            ));
    if (ok == true) await _act(id, () => _svc.postReval(id));
  }

  String _status(String s, bool e) => e ? s : (const {'Draft': 'ร่าง', 'Posted': 'ผ่านรายการ', 'Void': 'ยกเลิก', 'Deleted': 'ลบแล้ว'}[s] ?? s);
  Widget _statusChip(String s, bool e) => switch (s) {
        'Posted' => ImKit.chip(_status(s, e), ImKit.okSoft, ImKit.ok),
        'Draft' => ImKit.chip(_status(s, e), ImKit.goldSoft, ImKit.amber),
        _ => ImKit.chip(_status(s, e), ImKit.redSoft, ImKit.red),
      };
  String _methodName(String m, bool e) => m == 'realized' ? (e ? 'Realised (adjust balances)' : 'ปรับยอดจริง') : (e ? 'Reversing' : 'กลับรายการ');
  String _money(double v) => v < 0 ? '(${arMoney.format(-v)})' : arMoney.format(v);

  // ── รายการซ้าย ──
  Widget _list(bool e) {
    final q = _search.text.trim().toLowerCase();
    final l = _rows.where((r) {
      if (_filter != 'all' && r.status != _filter) return false;
      return q.isEmpty || '${r.glDocNo ?? ''} ${r.note ?? ''} ${arDmy.format(r.revalDate)}'.toLowerCase().contains(q);
    }).toList();
    int n(String s) => _rows.where((r) => r.status == s).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ImMasterListHeader(
        searchCtrl: _search,
        hint: e ? 'Search GL no. / note' : 'ค้นหาเลขที่ / หมายเหตุ',
        onSearch: (_) => setState(() {}),
        filters: [
          ImMasterFilterChip(label: '${e ? 'All' : 'ทั้งหมด'} ${_rows.length}', on: _filter == 'all', onTap: () => setState(() => _filter = 'all')),
          for (final s in const ['Draft', 'Posted', 'Void']) ImMasterFilterChip(label: '${_status(s, e)} ${n(s)}', on: _filter == s, onTap: () => setState(() => _filter = s)),
          ImMasterFilterChip(
              label: e ? 'Deleted' : 'ที่ลบแล้ว',
              on: _showDeleted,
              fg: ImKit.red,
              onTap: () {
                setState(() {
                  _showDeleted = !_showDeleted;
                  _sel = null;
                });
                _loadAll();
              }),
        ],
        countText: e ? '${l.length} entries' : '${l.length} รายการ',
      ),
      Expanded(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(children: [
                if (_creating)
                  ImMasterListCard(code: e ? 'New (not saved)' : 'สร้างใหม่ (ยังไม่บันทึก)', name: arDmy.format(_date), selected: true, onTap: () {}),
                for (final r in l)
                  ImMasterListCard(
                    code: r.glDocNo ?? '#${r.id}',
                    chips: [_statusChip(r.status, e)],
                    name: '${arDmy.format(r.revalDate)} · ${_methodName(r.method, e)}',
                    meta: TextSpan(text: '${e ? 'net' : 'สุทธิ'} ${_money(-r.totalFxGainLoss)}${r.reversalDate != null ? ' · ${e ? 'reverses' : 'กลับรายการ'} ${arDmy.format(r.reversalDate!)}' : ''}'),
                    selected: _sel?.id == r.id && !_creating,
                    active: r.status != 'Void' && r.status != 'Deleted',
                    onTap: () => _select(r),
                  ),
              ]),
      ),
    ]);
  }

  // ── ตารางเอกสาร (จัดกลุ่มตามผู้ขาย) — ผลต่าง = เจ้าหนี้เพิ่ม(+)/ลด(−) ──
  Widget _docTable(List<Map<String, dynamic>> docs, bool e) {
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final d in docs) {
      groups.putIfAbsent('${d['vendor_code'] ?? ''}|${d['currency_code'] ?? ''}', () => []).add(d);
    }
    final rows = <List<Widget>>[];
    final taps = <VoidCallback?>[];
    final colors = <Color?>[];
    for (final g in groups.entries) {
      final f = g.value.first;
      final col = _collapsed.contains(g.key);
      double s(String k) => g.value.fold(0.0, (a, d) => a + arNum(d[k]));
      final name = e && '${f['vendor_name_en'] ?? ''}'.trim().isNotEmpty ? '${f['vendor_name_en']}' : '${f['vendor_name_th'] ?? ''}';
      rows.add([
        Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(col ? Icons.chevron_right : Icons.expand_more, size: 16, color: ImKit.ink3),
          Flexible(child: kCell('${f['vendor_code'] ?? ''}  $name  (${g.value.length})', bold: true)),
        ]),
        kCell('${f['currency_code']}', bold: true),
        kCell(arMoney.format(s('balance_amount_fc')), mono: true, bold: true),
        kCell(''),
        kCell(arMoney.format(s('balance_amount_lc')), mono: true, bold: true),
        kCell(''),
        kCell(arMoney.format(s('revalued_amount_lc')), mono: true, bold: true),
        kCell(_money(s('fx_gain_loss')), mono: true, bold: true, color: s('fx_gain_loss') > 0 ? ImKit.red : ImKit.ok),
      ]);
      taps.add(() => setState(() => col ? _collapsed.remove(g.key) : _collapsed.add(g.key)));
      colors.add(const Color(0xFFF3F5F6));
      if (col) continue;
      for (final d in g.value) {
        rows.add([
          Padding(padding: const EdgeInsets.only(left: 20), child: kCell('${d['invoice_doc_no'] ?? d['doc_no'] ?? ''}  ${arDate(d['invoice_doc_date'] ?? d['doc_date'])}')),
          kCell('${d['currency_code']}'),
          kCell(arMoney.format(arNum(d['balance_amount_fc'])), mono: true),
          kCell(_rate.format(arNum(d['original_rate'])), mono: true),
          kCell(arMoney.format(arNum(d['balance_amount_lc'])), mono: true),
          kCell(_rate.format(arNum(d['year_end_rate'])), mono: true),
          kCell(arMoney.format(arNum(d['revalued_amount_lc'])), mono: true),
          kCell(_money(arNum(d['fx_gain_loss'])), mono: true, color: arNum(d['fx_gain_loss']) > 0 ? ImKit.red : null),
        ]);
        taps.add(null);
        colors.add(null);
      }
    }
    final base = ApFilter.baseCurrency;
    return kTable([
      KCol(e ? 'Vendor / bill' : 'ผู้ขาย / ใบตั้งหนี้', 7),
      KCol(e ? 'Cur.' : 'สกุล', 2),
      KCol(e ? 'Foreign balance' : 'ยอดค้าง ตปท.', 3, num: true),
      KCol(e ? 'Old rate' : 'อัตราเดิม', 3, num: true),
      KCol('${e ? 'Before' : 'ก่อนปรับ'} ($base)', 3, num: true),
      KCol(e ? 'New rate' : 'อัตราใหม่', 3, num: true),
      KCol('${e ? 'After' : 'หลังปรับ'} ($base)', 3, num: true),
      KCol(e ? 'Difference' : 'ผลต่าง', 3, num: true),
    ], rows, onTap: taps, rowColors: colors, minWidth: 980, empty: e ? 'No documents' : 'ไม่มีเอกสาร');
  }

  List<Map<String, dynamic>> get _selDocs => [
        for (final d in _details)
          {
            'vendor_code': d.vendorCode,
            'vendor_name_th': d.vendorNameTh,
            'vendor_name_en': d.vendorNameEn,
            'currency_code': d.currencyCode,
            'invoice_doc_no': d.invoiceDocNo,
            'invoice_doc_date': d.invoiceDocDate?.toIso8601String(),
            'balance_amount_fc': d.balanceAmountFc,
            'original_rate': d.originalRate,
            'balance_amount_lc': d.balanceAmountLc,
            'year_end_rate': d.yearEndRate,
            'revalued_amount_lc': d.revaluedAmountLc,
            'fx_gain_loss': d.fxGainLoss,
          }
      ];

  List<ImKpi> _kpis(List<Map<String, dynamic>> docs, double total, bool e, {DateTime? reverses}) {
    // AP: fx_gain_loss บวก = เจ้าหนี้เพิ่ม = ขาดทุน; ลบ = เจ้าหนี้ลด = กำไร
    final gain = docs.fold(0.0, (s, d) => s + (arNum(d['fx_gain_loss']) < 0 ? -arNum(d['fx_gain_loss']) : 0));
    final loss = docs.fold(0.0, (s, d) => s + (arNum(d['fx_gain_loss']) > 0 ? -arNum(d['fx_gain_loss']) : 0));
    total = -total; // สุทธิเป็นกำไร(+)/ขาดทุน(−)
    final custs = {for (final d in docs) d['vendor_code']}.length;
    final curs = {for (final d in docs) d['currency_code']}.length;
    return [
      ImKpi(e ? 'Documents revalued' : 'เอกสารที่ปรับ', '${docs.length}', e ? '$custs vendors · $curs currencies' : '$custs ผู้ขาย · $curs สกุลเงิน'),
      ImKpi(e ? 'FX gain' : 'กำไรจากอัตราแลกเปลี่ยน', arMoney.format(gain), e ? 'unrealised' : 'ยังไม่เกิดจริง'),
      ImKpi(e ? 'FX loss' : 'ขาดทุน', _money(loss), '', warn: loss < 0),
      ImKpi(e ? 'Net' : 'สุทธิ', _money(total), reverses == null ? '' : '${e ? 'reverses' : 'กลับรายการ'} ${arDmy.format(reverses)}', warn: total < 0),
    ];
  }

  Widget _tabs(List<String> labels) => Wrap(spacing: 6, runSpacing: 6, children: [
        for (var i = 0; i < labels.length; i++)
          InkWell(
            onTap: () => setState(() => _tab = i),
            borderRadius: BorderRadius.circular(999),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 5),
              decoration: BoxDecoration(
                  color: _tab == i ? kTheme.soft : Colors.white,
                  border: Border.all(color: _tab == i ? Color.lerp(kTheme.soft, kInk, 0.3)! : ImKit.line),
                  borderRadius: BorderRadius.circular(999)),
              child: Text(labels[i], style: TextStyle(fontSize: 12.5, color: _tab == i ? kInk : ImKit.ink2, fontWeight: _tab == i ? FontWeight.w600 : null)),
            ),
          ),
      ]);

  Widget _rateCard(bool e) {
    return kCard(
      title: e ? 'Rates to use' : 'อัตราที่ใช้ปรับ',
      count: e ? 'Default = current rate in the system (no rate history) — edit before calculating' : 'ค่าตั้งต้น = อัตราปัจจุบันในระบบ (ไม่มีอัตราย้อนหลัง) แก้ได้ก่อนคำนวณ',
      padding: EdgeInsets.zero,
      child: kTable([
        KCol(e ? 'Currency' : 'สกุลเงิน', 3),
        KCol(e ? 'Documents' : 'เอกสาร', 2, num: true),
        KCol(e ? 'Foreign balance' : 'ยอดค้าง ตปท.', 3, num: true),
        KCol(e ? 'Average old rate' : 'อัตราเฉลี่ยเดิม', 3, num: true),
        KCol(e ? 'New rate *' : 'อัตราใหม่ *', 3, num: true),
        KCol(e ? 'Estimated difference' : 'ผลต่างโดยประมาณ', 3, num: true),
      ], [
        for (final c in _curs)
          () {
            final id = (c['currency_id'] as num).toInt();
            final fc = arNum(c['balance_fc']), lc = arNum(c['balance_lc']);
            final nr = double.tryParse(_rateCtrl[id]?.text.replaceAll(',', '') ?? '') ?? 0;
            return [
              kCell('${c['currency_code']}  ${e ? (c['currency_name_en'] ?? '') : (c['currency_name_th'] ?? '')}', bold: true),
              kCell('${c['doc_count'] ?? ''}', mono: true),
              kCell(arMoney.format(fc), mono: true),
              kCell(fc == 0 ? '' : _rate.format(lc / fc), mono: true),
              SizedBox(
                width: 130,
                child: TextField(
                  controller: _rateCtrl[id],
                  textAlign: TextAlign.right,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  style: const TextStyle(fontSize: 12.5),
                  onChanged: (_) => setState(() => _preview = []),
                  decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 7)),
                ),
              ),
              kCell(nr <= 0 ? '' : _money(fc * nr - lc), mono: true, color: fc * nr - lc > 0 ? ImKit.red : null),
            ];
          }(),
      ], minWidth: 760, empty: e ? 'No foreign currency balances as of this date' : 'ไม่มียอดค้างสกุลเงินต่างประเทศ ณ วันที่นี้', rowMinHeight: 44),
    );
  }

  Widget _newPage(bool e) {
    final hasPreview = _preview.isNotEmpty;
    return kPage(
      header: kHeaderBar(
        title: e ? 'New revaluation' : 'สร้างรายการปรับมูลค่าใหม่',
        badges: [Text('${e ? 'as of' : 'ณ'} ${arDmy.format(_date)}', style: const TextStyle(color: Colors.white, fontSize: 12))],
        acts: [
          DocBarAction(e ? 'Cancel' : 'ยกเลิก', () => setState(() => _creating = false), fg: kInk),
          DocBarAction(e ? 'Calculate' : 'คำนวณ', _busy ? null : _runPreview, fg: Colors.white, bg: kInk),
          DocBarAction(e ? 'Save draft' : 'บันทึกร่าง', _busy || !hasPreview ? null : _save, fg: const Color(0xFF0B3A2A), bg: ImKit.gold, primary: true),
        ],
        busy: _busy,
      ),
      top: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        kCard(
          title: e ? 'Revaluation' : 'การปรับมูลค่า',
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            kRow([
              kDate(e ? 'Revaluation date *' : 'วันที่ปรับมูลค่า *', _date, (d) {
                if (d == null) return;
                setState(() => _date = d);
                _loadCurrencies();
              }),
              DropdownButtonFormField<String>(
                value: _method,
                isExpanded: true,
                decoration: kDec(e ? 'Method' : 'วิธีปรับมูลค่า'),
                items: [
                  DropdownMenuItem(value: 'reversing', child: Text(_methodName('reversing', e))),
                  DropdownMenuItem(value: 'realized', child: Text(_methodName('realized', e))),
                ],
                onChanged: (v) => setState(() {
                  _method = v ?? _method;
                  _preview = [];
                }),
              ),
              _method == 'reversing' ? kDate(e ? 'Reversal date' : 'วันกลับรายการ', _revDate, (d) => setState(() => _revDate = d)) : const SizedBox(),
            ]),
            const SizedBox(height: 8),
            kTxt(e ? 'Note' : 'หมายเหตุ', _note),
          ]),
        ),
        const SizedBox(height: 12),
        _rateCard(e),
        if (hasPreview) ...[const SizedBox(height: 12), kKpis(_kpis(_preview, _previewTotal, e, reverses: _method == 'reversing' ? _revDate : null))],
      ]),
      sections: !hasPreview
          ? const []
          : [
              (0, '', Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _tabs(['${e ? 'Documents' : 'เอกสาร'} ${_preview.length}', e ? 'Journal (preview)' : 'รายการบัญชี (ตัวอย่าง)']),
                const SizedBox(height: 10),
                _tab == 0
                    ? kCard(title: e ? 'Documents' : 'เอกสารที่ปรับมูลค่า', padding: EdgeInsets.zero, child: _docTable(_preview, e))
                    : kCard(title: e ? 'Journal' : 'รายการบัญชี', child: GlJournalPreview(lines: _previewJournal, isEnglish: e, error: _previewJournalError)),
              ])),
            ],
    );
  }

  Widget _viewPage(bool e, ApFxRevaluationHeader r) {
    final canEdit = MenuScope.of(context)?.canEdit ?? true;
    final canDelete = MenuScope.of(context)?.canDelete ?? true;
    // ปุ่มที่ทำไม่ได้: ล็อกและบอกเหตุผลเมื่อชี้เมาส์
    DocBarAction lock(DocBlock? b, String label, VoidCallback f, {Color? fg, Color bg = Colors.white, bool primary = false}) =>
        DocBarAction(label, b == null && !_busy ? f : null, fg: fg ?? kInk, bg: bg, primary: primary, tooltip: b?.text(e));
    final acts = <DocBarAction>[
      if (r.status == 'Draft' && canDelete)
        lock(_actions.deleteBlock, e ? 'Delete draft' : 'ลบร่าง', () async {
          final why = await _reason(e ? 'Delete draft' : 'ลบร่าง', e ? 'Kept as Deleted for audit.' : 'ระบบเก็บไว้ด้วยสถานะ "ลบแล้ว" เพื่อตรวจสอบ', e ? 'Delete' : 'ลบ');
          if (why != null) await _act(r.id, () => _svc.deleteReval(r.id, why));
        }, fg: ImKit.red),
      if (r.status == 'Draft' && canEdit) lock(null, e ? 'Post' : 'ผ่านรายการ', () => _post(r.id), fg: const Color(0xFF0B3A2A), bg: ImKit.gold, primary: true),
      if (r.status == 'Posted' && canDelete)
        lock(_actions.voidBlock, e ? 'Void' : 'ยกเลิก', () async {
          final why = await _reason(e ? 'Void revaluation' : 'ยกเลิกรายการปรับมูลค่า',
              e ? 'Reversing GL entries are posted today. Use when it cannot be reversed to draft.' : 'ลงรายการบัญชีกลับในวันนี้ ใช้เมื่อถอยเป็นร่างไม่ได้', e ? 'Void' : 'ยืนยันยกเลิก');
          if (why != null) await _act(r.id, () => _svc.voidReval(r.id, why));
        }, fg: ImKit.red),
      if (r.status == 'Posted' && canEdit)
        lock(_actions.reverseBlock, e ? 'Reverse to draft' : 'ถอยเป็นร่าง', () async {
          final why = await _reason(e ? 'Reverse to draft' : 'ถอยเป็นร่าง',
              e ? 'GL entries are removed; post again to reuse the same GL number.' : 'รายการบัญชีจะถูกลบ โพสต์ใหม่ได้ด้วยเลขที่รายการบัญชีเดิม', e ? 'Reverse' : 'ถอยเป็นร่าง',
              color: Colors.orange.shade800);
          if (why != null) await _act(r.id, () => _svc.reverseReval(r.id, why));
        }, fg: Colors.white, bg: kInk, primary: true),
    ];
    final docs = _selDocs;
    return kPage(
      header: kHeaderBar(
        code: r.glDocNo ?? '#${r.id}',
        title: '${arDmy.format(r.revalDate)} · ${_methodName(r.method, e)}',
        badges: [
          _statusChip(r.status, e),
          if (r.reversalDocNo != null) Text('${e ? 'reversal' : 'รายการกลับ'} ${r.reversalDocNo}', style: const TextStyle(color: Colors.white, fontSize: 12)),
        ],
        acts: acts,
        busy: _busy,
      ),
      top: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        kKpis(_kpis(docs, r.totalFxGainLoss, e, reverses: r.reversalDate)),
        if ((r.note ?? '').isNotEmpty || (r.voidReason ?? '').isNotEmpty) ...[
          const SizedBox(height: 8),
          kNote([if ((r.note ?? '').isNotEmpty) '${e ? 'Note' : 'หมายเหตุ'}: ${r.note}', if ((r.voidReason ?? '').isNotEmpty) '${e ? 'Void reason' : 'เหตุผลการยกเลิก'}: ${r.voidReason}'].join('  ·  ')),
        ],
        const SizedBox(height: 12),
        _tabs(['${e ? 'Documents' : 'เอกสาร'} ${docs.length}', e ? 'Journal' : 'รายการบัญชี', '${e ? 'History' : 'ประวัติการถอย/ยกเลิก'} ${_actions.history.length}']),
      ]),
      sections: [
        (0, '', switch (_tab) {
          0 => kCard(title: e ? 'Documents' : 'เอกสารที่ปรับมูลค่า', padding: EdgeInsets.zero, child: _docTable(docs, e)),
          1 => kCard(title: e ? 'Journal' : 'รายการบัญชี', child: GlJournalPreview(lines: _journal, isEnglish: e, posted: _journalPosted, error: _journalError)),
          _ => kCard(
              title: e ? 'Reverse / void history' : 'ประวัติการถอย/ยกเลิก',
              child: DocReverseHistoryPanel(history: _actions.history, isDeleted: r.status == 'Deleted', isEnglish: e, margin: EdgeInsets.zero)),
        }),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    _isEnglish = context.watch<LanguageProvider>().isEnglish;
    final e = _isEnglish;
    final canCreate = MenuScope.of(context)?.canCreate ?? true;
    return ImMasterShell(
      isEnglish: e,
      initialListWidth: 300,
      barActions: [
        IconButton(icon: const Icon(Icons.refresh), tooltip: e ? 'Refresh' : 'รีเฟรช', onPressed: _busy ? null : _loadAll),
        if (canCreate) ImKit.barButton(context, e ? 'New' : 'สร้างใหม่', Icons.add, _startNew, primary: true),
      ],
      list: _list(e),
      detail: _creating
          ? _newPage(e)
          : _sel == null
              ? kPlaceholder(Icons.currency_exchange, e ? 'Select a revaluation or press New' : 'เลือกรายการ หรือกด "สร้างใหม่"')
              : _viewPage(e, _sel!),
    );
  }
}

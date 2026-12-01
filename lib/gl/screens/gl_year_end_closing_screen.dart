// lib/gl/screens/gl_year_end_closing_screen.dart
// ปิดบัญชีสิ้นปีและยกยอด แบบ IM design B (user 2026-12-01, project_gl_rest_screens_mock)
//   ซ้าย = รายการปีบัญชีพร้อมสถานะ/ความคืบหน้า; ขวา = แถบขั้นตอน 6 ขั้น + ตัวเลขสรุป + การ์ดขั้นที่เลือก
//   ขั้น 3/4/5 แสดงเลขที่เอกสารที่สร้าง ตารางตัวอย่างมียอดรวม/ตรวจสมดุล/ส่งออก Excel
//   ขั้น 1 เตือนงวด GL/โมดูลอื่นที่ยังเปิด (ไม่บังคับ); ล็อคปีต้องพิมพ์รหัสปี; ย้อนขั้น 2-5 ได้ก่อนล็อค (ต้องระบุเหตุผล)
import 'package:excel/excel.dart' hide Border, TextSpan;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_company.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../../utils/file_download.dart';
import '../models/gl_period.dart';
import '../models/gl_year_end_closing.dart';
import '../services/gl_period_service.dart';
import '../services/gl_year_end_closing_service.dart';

class YearEndClosingScreen extends StatefulWidget {
  const YearEndClosingScreen({super.key});

  @override
  State<YearEndClosingScreen> createState() => _YearEndClosingScreenState();
}

class _YearEndClosingScreenState extends State<YearEndClosingScreen> with ImMasterKit {
  final _service = YearEndClosingService();
  final _periodService = PeriodService();
  static final _amt = NumberFormat('#,##0.00', 'en_US');
  static final _dmy = DateFormat('dd/MM/yyyy');

  bool _isEnglish = false;
  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => false;

  List<ClosingYearRow> _years = [];
  int? _fyId;
  YearEndClosing? _closing;
  ClosingConfig? _config;
  Company? _company;
  int _userId = 1;
  String _userName = '';

  PostingPeriod? _lastPeriod; // งวดสุดท้ายของปี (ขั้น 3, 4)
  PostingPeriod? _firstNextPeriod; // งวดแรกของปีถัดไป (ขั้น 5)
  int? _nextFyId;
  DateTime? _date3, _date4, _date5;

  List<ClosingPreviewLine>? _prev3, _prev5;
  Map<String, dynamic>? _prev4;
  int _view = 1; // ขั้นที่แสดงการ์ด (1-6)
  final _lockCtrl = TextEditingController();

  bool _loading = false;
  bool _busy = false;

  ClosingYearRow? get _year => _years.where((y) => y.fiscalYearId == _fyId).firstOrNull;

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _lockCtrl.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    final h = await AuthService().getAuthHeader();
    _userId = int.tryParse(h['UserId'] ?? '1') ?? 1;
    _userName = h['UserName'] ?? '';
    try {
      _company = await CompanyService().fetchCompany();
    } catch (_) {}
    try {
      _config = await _service.fetchConfig();
    } catch (_) {}
    await _loadList();
  }

  Future<void> _loadList({bool keep = true}) async {
    setState(() => _loading = true);
    try {
      final ys = await _service.fetchClosingList();
      if (!mounted) return;
      setState(() => _years = ys);
      // เลือกปีแรกที่ยังไม่ล็อค (เก่าสุดก่อน) เมื่อยังไม่ได้เลือก
      if (!keep || _fyId == null || !ys.any((y) => y.fiscalYearId == _fyId)) {
        final open = ys.where((y) => y.closing?.step6LockOk != true).toList()..sort((a, b) => (a.start ?? DateTime(0)).compareTo(b.start ?? DateTime(0)));
        if (open.isNotEmpty) await _select(open.first.fiscalYearId);
      } else {
        await _select(_fyId!, quiet: true);
      }
    } catch (e) {
      _snack('$e', err: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _select(int fyId, {bool quiet = false}) async {
    final changed = fyId != _fyId;
    setState(() {
      _fyId = fyId;
      if (changed) {
        _closing = null;
        _prev3 = _prev5 = null;
        _prev4 = null;
        _date3 = _date4 = _date5 = null;
        _lastPeriod = _firstNextPeriod = null;
        _nextFyId = null;
        _lockCtrl.clear();
      }
    });
    try {
      final c = await _service.getOrInitClosing(fyId);
      if (!mounted || _fyId != fyId) return;
      setState(() {
        _closing = c;
        if (changed || !quiet) _view = c.step6LockOk == true ? 6 : c.currentStep + 1;
      });
      if (changed || _lastPeriod == null) await _loadPeriods(fyId);
      // ปีถัดไป: ที่บันทึกไว้แล้ว หรือปีที่เริ่มหลังปีนี้จบ (ใกล้สุด)
      final y = _year;
      final nxt = c.nextFiscalYearId ??
          (_years.where((o) => o.start != null && y?.end != null && o.start!.isAfter(y!.end!)).toList()
                ..sort((a, b) => a.start!.compareTo(b.start!)))
              .firstOrNull
              ?.fiscalYearId;
      if (nxt != null && nxt != _nextFyId) await _setNextYear(nxt);
    } catch (e) {
      _snack('$e', err: true);
    }
  }

  Future<void> _loadPeriods(int fyId) async {
    try {
      final ps = await _periodService.fetchPostingPeriodsByFiscalYearId(fyId);
      if (ps.isEmpty || !mounted) return;
      ps.sort((a, b) => a.periodEndDate.compareTo(b.periodEndDate));
      setState(() {
        _lastPeriod = ps.last;
        _date3 ??= ps.last.periodEndDate;
        _date4 ??= ps.last.periodEndDate;
      });
    } catch (_) {}
  }

  Future<void> _setNextYear(int fyId) async {
    setState(() {
      _nextFyId = fyId;
      _firstNextPeriod = null;
      _date5 = null;
    });
    try {
      final ps = await _periodService.fetchPostingPeriodsByFiscalYearId(fyId);
      if (ps.isEmpty || !mounted) return;
      ps.sort((a, b) => a.periodStartDate.compareTo(b.periodStartDate));
      setState(() {
        _firstNextPeriod = ps.first;
        _date5 = ps.first.periodStartDate;
      });
    } catch (_) {}
  }

  void _snack(String m, {bool err = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m.replaceFirst('Exception: ', '')), backgroundColor: err ? Colors.red : null));
  }

  bool get _canRun => MenuScope.of(context)?.canApprove ?? true;

  Future<void> _run(Future<void> Function() action, {bool reload = true}) async {
    final e = _isEnglish;
    if (!_canRun) {
      _snack(e ? 'You need the "Approve" permission to run year-end closing' : 'คุณไม่มีสิทธิ์ดำเนินการปิดสิ้นปี (ต้องมีสิทธิ์ "อนุมัติ")', err: true);
      return;
    }
    setState(() => _busy = true);
    try {
      await action();
      if (reload) await _loadList();
    } catch (ex) {
      _snack('$ex', err: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _iso(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

  void _checkDate(DateTime? d, PostingPeriod? p) {
    final e = _isEnglish;
    if (d == null) throw Exception(e ? 'Please select the document date' : 'กรุณาระบุวันที่เอกสาร');
    if (p == null) throw Exception(e ? 'Posting period not found' : 'ไม่พบข้อมูลงวดบัญชี');
    final x = DateTime(d.year, d.month, d.day);
    final s = DateTime(p.periodStartDate.year, p.periodStartDate.month, p.periodStartDate.day);
    final t = DateTime(p.periodEndDate.year, p.periodEndDate.month, p.periodEndDate.day);
    if (x.isBefore(s) || x.isAfter(t)) {
      throw Exception(e
          ? 'Document date must be within ${_dmy.format(s)} – ${_dmy.format(t)}'
          : 'วันที่เอกสารต้องอยู่ในช่วง ${_dmy.format(s)} – ${_dmy.format(t)}');
    }
  }

  // ── ขั้นตอน ──
  Future<void> _step1() => _run(() async {
        final r = await _service.runStep1(_closing!.id);
        final e = _isEnglish;
        if (r['ok'] == true) {
          _snack(e ? 'Checklist passed' : 'ตรวจผ่านแล้ว');
        } else {
          _snack(e
              ? 'Found ${r['unposted_count'] ?? 0} draft and ${r['unbalanced_count'] ?? 0} unbalanced entries'
              : 'พบรายการร่าง ${r['unposted_count'] ?? 0} รายการ และไม่สมดุล ${r['unbalanced_count'] ?? 0} รายการ', err: true);
        }
      });

  Future<void> _step2() => _run(() => _service.confirmStep2(_closing!.id));

  Future<void> _preview3() => _run(() async {
        final l = await _service.previewStep3(_closing!.id);
        setState(() => _prev3 = l);
      }, reload: false);

  Future<void> _confirm3() => _run(() async {
        _checkDate(_date3, _lastPeriod);
        final r = await _service.confirmStep3(_closing!.id, _iso(_date3!), _userId);
        setState(() => _prev3 = null);
        _snack(_isEnglish ? 'Closing entry ${r['doc_no'] ?? ''} created' : 'สร้างเอกสารปิดบัญชี ${r['doc_no'] ?? ''} แล้ว');
      });

  Future<void> _preview4() => _run(() async {
        final d = await _service.previewStep4(_closing!.id);
        setState(() => _prev4 = d);
      }, reload: false);

  Future<void> _confirm4() => _run(() async {
        _checkDate(_date4, _lastPeriod);
        final r = await _service.confirmStep4(_closing!.id, _iso(_date4!), _userId);
        setState(() => _prev4 = null);
        _snack(_isEnglish ? 'Transfer entry ${r['doc_no'] ?? ''} created' : 'สร้างเอกสารโอนกำไร ${r['doc_no'] ?? ''} แล้ว');
      });

  Future<void> _preview5() => _run(() async {
        final l = await _service.previewStep5(_closing!.id);
        setState(() => _prev5 = l);
      }, reload: false);

  Future<void> _confirm5() => _run(() async {
        final e = _isEnglish;
        if (_nextFyId == null) throw Exception(e ? 'Please select the next fiscal year' : 'กรุณาเลือกปีบัญชีถัดไป');
        _checkDate(_date5, _firstNextPeriod);
        final r = await _service.confirmStep5(_closing!.id, _iso(_date5!), _nextFyId!, _userId);
        setState(() => _prev5 = null);
        _snack(e ? 'Carry-forward entry ${r['doc_no'] ?? ''} created' : 'สร้างเอกสารยกยอด ${r['doc_no'] ?? ''} แล้ว');
      });

  Future<void> _lock() => _run(() async {
        await _service.confirmStep6(_closing!.id);
        _lockCtrl.clear();
        _snack(_isEnglish ? 'Fiscal year locked' : 'ล็อคปีบัญชีแล้ว');
      });

  Future<void> _undo(int step) async {
    final e = _isEnglish;
    final ctrl = TextEditingController();
    final docNo = switch (step) { 3 => _closing?.step3DocNo, 4 => _closing?.step4DocNo, 5 => _closing?.step5DocNo, _ => null };
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(e ? 'Undo step $step' : 'ย้อนขั้นที่ $step'),
          content: SizedBox(
            width: 460,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(docNo == null
                  ? (e ? 'The step will be marked as not done.' : 'ขั้นนี้จะกลับเป็นยังไม่ได้ทำ')
                  : (e
                      ? 'Document $docNo will be reversed and marked as deleted (kept for audit). Its amounts leave the balances.'
                      : 'เอกสาร $docNo จะถูกถอยรายการและเปลี่ยนเป็นลบแล้ว (เก็บไว้ตรวจสอบ) ยอดของเอกสารจะออกจากยอดสะสม')),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                autofocus: true,
                decoration: InputDecoration(labelText: e ? 'Reason *' : 'เหตุผล *', border: const OutlineInputBorder(), isDense: true),
                onChanged: (_) => setD(() {}),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
            ElevatedButton(
              onPressed: ctrl.text.trim().isEmpty ? null : () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(backgroundColor: ImKit.red, foregroundColor: Colors.white),
              child: Text(e ? 'Undo step' : 'ย้อนขั้นตอน'),
            ),
          ],
        ),
      ),
    );
    final reason = ctrl.text.trim();
    ctrl.dispose();
    if (ok != true) return;
    await _run(() async {
      await _service.undoStep(_closing!.id, step, reason, _userId);
      _snack(e ? 'Step $step undone' : 'ย้อนขั้นที่ $step แล้ว');
    });
  }

  // ── Excel ของตารางตัวอย่าง ──
  Future<void> _excel(String title, List<ClosingPreviewLine> lines) async {
    final e = _isEnglish;
    try {
      final ex = Excel.createExcel();
      ex.rename('Sheet1', 'Preview');
      final s = ex['Preview'];
      var r = reportExcelHeader(s,
          isEnglish: e,
          company: _company?.displayName(e) ?? '',
          title: title,
          condition: '${e ? 'Fiscal year' : 'ปีบัญชี'} ${_year?.fyCode ?? ''}',
          userName: _userName,
          columns: [e ? 'Account code' : 'รหัสบัญชี', e ? 'Account name' : 'ชื่อบัญชี', e ? 'Branch' : 'สาขา', e ? 'Debit' : 'เดบิต', e ? 'Credit' : 'เครดิต'],
          widths: [14, 40, 10, 16, 16]);
      void put(int c, Object v) => s.cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: r)).value = v is num ? DoubleCellValue(v.toDouble()) : TextCellValue('$v');
      double dr = 0, cr = 0;
      for (final l in lines) {
        put(0, l.accountCode);
        put(1, _accName(l));
        put(2, l.branchCode);
        if (l.debit > 0) put(3, l.debit);
        if (l.credit > 0) put(4, l.credit);
        dr += l.debit;
        cr += l.credit;
        r++;
      }
      put(1, e ? 'Total' : 'รวม');
      put(3, dr);
      put(4, cr);
      final bytes = ex.encode();
      if (bytes == null) return;
      await downloadFile(reportExcelFreeze(bytes, 5), reportFileName(title, 'YearEndPreview', e));
    } catch (ex) {
      _snack('$ex', err: true);
    }
  }

  String _accName(ClosingPreviewLine l) => _isEnglish && l.accountNameEng.isNotEmpty ? l.accountNameEng : l.accountName;

  // ── รายการปีด้านซ้าย ──
  Widget _list() {
    final e = _isEnglish;
    final ys = [..._years]..sort((a, b) => (b.start ?? DateTime(0)).compareTo(a.start ?? DateTime(0)));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
        child: Text(e ? 'Fiscal years (${ys.length})' : 'ปีบัญชี (${ys.length})', style: const TextStyle(fontSize: 11.5, color: ImKit.ink2)),
      ),
      Expanded(
        child: ys.isEmpty
            ? Center(child: Text(_loading ? '' : (e ? 'No fiscal years' : 'ยังไม่มีปีบัญชี'), style: const TextStyle(color: ImKit.ink3)))
            : ListView(children: [
                for (final y in ys) _yearCard(y),
                if (_config != null) _configCard(),
              ]),
      ),
    ]);
  }

  (String, Color, Color) _yearStatus(ClosingYearRow y) {
    final e = _isEnglish;
    final c = y.closing;
    if (c?.step6LockOk == true) return (e ? 'Locked' : 'ล็อคแล้ว', ImKit.okSoft, ImKit.ok);
    final n = c?.doneSteps ?? 0;
    if (n == 0) return (e ? 'Not started' : 'ยังไม่เริ่ม', ImKit.ro, ImKit.ink2);
    return (e ? 'Closing $n/6' : 'กำลังปิด $n/6', ImKit.goldSoft, ImKit.amber);
  }

  Widget _yearCard(ClosingYearRow y) {
    final e = _isEnglish;
    final st = _yearStatus(y);
    final c = y.closing;
    final n = c?.doneSteps ?? 0;
    final meta = c?.step6LockOk == true
        ? '${e ? 'Net' : 'กำไรสุทธิ'} ${_amt.format(c!.netIncome)}${c.step5DocNo == null ? '' : ' · ${e ? 'B/F' : 'ยกยอด'} ${c.step5DocNo}'}'
        : '${y.start == null ? '' : _dmy.format(y.start!)} – ${y.end == null ? '' : _dmy.format(y.end!)}';
    return ImMasterListCard(
      code: y.fyCode,
      chips: [ImKit.chip(st.$1, st.$2, st.$3)],
      name: y.description,
      meta: TextSpan(children: [
        TextSpan(text: meta),
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Padding(
            padding: const EdgeInsets.only(left: 6),
            child: SizedBox(
              width: 60,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(value: n / 6, minHeight: 5, backgroundColor: ImKit.ro, color: ImKit.ok),
              ),
            ),
          ),
        ),
      ]),
      selected: y.fiscalYearId == _fyId,
      active: y.closing?.step6LockOk != true || y.fiscalYearId == _fyId,
      onTap: () => _select(y.fiscalYearId),
    );
  }

  Widget _configCard() {
    final e = _isEnglish;
    final c = _config!;
    String acc(String code, String name) => code.isEmpty ? '-' : '$code $name';
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: Colors.white.withOpacity(0.7), borderRadius: BorderRadius.circular(8)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(e ? 'Closing settings' : 'ค่าที่ตั้งไว้', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text('${e ? 'Income summary' : 'บัญชีสรุปผล'}: ${acc(c.incomeSummaryAccountCode, c.incomeSummaryAccountName)}',
              style: const TextStyle(fontSize: 11.5, color: ImKit.ink2)),
          Text('${e ? 'Retained earnings' : 'กำไรสะสม'}: ${acc(c.retainedEarningsAccountCode, c.retainedEarningsAccountName)}',
              style: const TextStyle(fontSize: 11.5, color: ImKit.ink2)),
          const SizedBox(height: 4),
          InkWell(
            onTap: () => ImKit.openMenu(context, 'YearEndClosingConfigScreen', 'ตั้งค่าการปิดปีบัญชี', 'Year-End Closing Configuration', e),
            child: Text(e ? 'Edit settings' : 'แก้ไขการตั้งค่า',
                style: TextStyle(fontSize: 12, color: kInk, fontWeight: FontWeight.w600, decoration: TextDecoration.underline)),
          ),
        ]),
      ),
    );
  }

  // ── แผงขวา ──
  List<(String, String)> _stepNames() {
    final e = _isEnglish;
    return [
      (e ? 'Pre-close check' : 'ตรวจความพร้อม', e ? 'Drafts, balance, open periods' : 'รายการร่าง ความสมดุล งวดที่เปิด'),
      (e ? 'Adjusting entries' : 'รายการปรับปรุง', e ? 'Confirm they are posted' : 'ยืนยันว่าบันทึกครบ'),
      (e ? 'Close revenue/expense' : 'ปิดรายได้/ค่าใช้จ่าย', e ? 'Into income summary' : 'เข้าบัญชีสรุปผล'),
      (e ? 'Transfer net income' : 'โอนกำไรสุทธิ', e ? 'Into retained earnings' : 'เข้ากำไรสะสม'),
      (e ? 'Carry forward' : 'ยกยอดงบดุล', e ? 'To the next fiscal year' : 'ไปปีบัญชีถัดไป'),
      (e ? 'Lock fiscal year' : 'ล็อคปีบัญชี', e ? 'Close every period' : 'ปิดทุกงวด'),
    ];
  }

  Widget _stepper(YearEndClosing c) {
    final names = _stepNames();
    final cur = c.step6LockOk == true ? 7 : c.currentStep + 1;
    Widget box(int i) {
      final step = i + 1;
      final done = c.stepDone(step);
      final isCur = step == cur;
      final sel = step == _view;
      final ink = kInk;
      return InkWell(
        onTap: () => setState(() => _view = step),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.fromLTRB(9, 7, 9, 7),
          decoration: BoxDecoration(
            color: done ? const Color(0xFFF6FBF7) : Colors.white,
            border: Border.all(color: sel ? ink : ImKit.line, width: sel ? 1.6 : 1),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(children: [
            Container(
              width: 22, height: 22, alignment: Alignment.center,
              decoration: BoxDecoration(color: done ? ImKit.ok : (isCur ? ink : ImKit.ro), borderRadius: BorderRadius.circular(11)),
              child: done
                  ? const Icon(Icons.check, size: 14, color: Colors.white)
                  : Text('$step', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: isCur ? Colors.white : ImKit.ink2)),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(names[i].$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                Text(isCur ? (_isEnglish ? 'Current step' : 'ขั้นปัจจุบัน') : names[i].$2,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: isCur ? ink : ImKit.ink3)),
              ]),
            ),
          ]),
        ),
      );
    }

    return LayoutBuilder(builder: (ctx, cons) {
      final cols = cons.maxWidth >= 980 ? 6 : (cons.maxWidth >= 560 ? 3 : 2);
      final w = (cons.maxWidth - 6 * (cols - 1)) / cols;
      return Wrap(spacing: 6, runSpacing: 6, children: [for (var i = 0; i < 6; i++) SizedBox(width: w, child: box(i))]);
    });
  }

  Map<String, List<String>> get _openPeriods {
    final m = _closing?.step1Result?['open_periods'];
    if (m is! Map) return const {};
    return {for (final k in m.keys) '$k': [for (final x in (m[k] as List? ?? const [])) '$x']};
  }

  List<ImKpi> _kpis(YearEndClosing c) {
    final e = _isEnglish;
    final r = c.step1Result;
    final checked = r != null;
    final at = DateTime.tryParse('${r?['checked_at'] ?? ''}')?.toLocal();
    final mods = _openPeriods.entries.where((x) => x.key != 'GL' && x.value.isNotEmpty).toList();
    final docs = [c.step3DocNo, c.step4DocNo, c.step5DocNo].where((x) => x != null).length;
    return [
      ImKpi(e ? 'Draft entries' : 'รายการร่างค้าง', checked ? '${r['unposted_count'] ?? 0}' : '-',
          checked ? (at == null ? '' : (e ? 'checked ${_dmy.format(at)}' : 'ตรวจเมื่อ ${_dmy.format(at)}')) : (e ? 'Run step 1' : 'ยังไม่ได้ตรวจ (ขั้นที่ 1)'),
          warn: checked && (r['unposted_count'] ?? 0) != 0, onTap: () => setState(() => _view = 1)),
      ImKpi(e ? 'Unbalanced entries' : 'รายการไม่สมดุล', checked ? '${r['unbalanced_count'] ?? 0}' : '-', e ? 'posted entries of the year' : 'เอกสารที่ผ่านรายการทั้งปี',
          warn: checked && (r['unbalanced_count'] ?? 0) != 0, onTap: () => setState(() => _view = 1)),
      ImKpi(e ? 'Modules with open periods' : 'โมดูลที่งวดยังเปิด', checked && r['open_periods'] != null ? '${mods.length}' : '-',
          mods.isEmpty ? (e ? 'AR / AP / IM / CM' : 'AR / AP / IM / CM') : mods.map((x) => '${x.key} ${x.value.length}').join(' · '),
          warn: mods.isNotEmpty, onTap: () => setState(() => _view = 1)),
      ImKpi(e ? 'Net income (loss)' : 'กำไร(ขาดทุน)สุทธิ', _amt.format(c.netIncome), e ? 'revenue − expenses, whole year' : 'รายได้ − ค่าใช้จ่าย ทั้งปี',
          warn: c.netIncome < 0),
      ImKpi(e ? 'Documents created' : 'เอกสารที่สร้าง', '$docs / 3', e ? 'closing · transfer · carry forward' : 'ปิดบัญชี · โอนกำไร · ยกยอด'),
    ];
  }

  Widget _btn(String label, IconData icon, VoidCallback? onPressed, {Color? bg, Color fg = Colors.white}) => ElevatedButton.icon(
        onPressed: _busy ? null : onPressed,
        icon: Icon(icon, size: 16),
        label: Text(label),
        style: ElevatedButton.styleFrom(
            backgroundColor: bg ?? kInk, foregroundColor: fg, minimumSize: const Size(0, 36), padding: const EdgeInsets.symmetric(horizontal: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7))),
      );

  Widget _box(Widget child, {required Color bg, required Color border}) => Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(color: bg, border: Border.all(color: border), borderRadius: BorderRadius.circular(8)),
        child: child,
      );

  Widget _okBox(Widget child) => _box(child, bg: ImKit.okSoft, border: const Color(0xFFBFE0C9));
  Widget _warnBox(Widget child) => _box(DefaultTextStyle.merge(style: const TextStyle(color: ImKit.amber), child: child), bg: ImKit.goldSoft, border: const Color(0xFFF1D58F));

  Widget _dateField(String label, DateTime? v, PostingPeriod? p, ValueChanged<DateTime> onChanged) {
    final e = _isEnglish;
    return SizedBox(
      width: 380,
      child: Row(children: [
        Expanded(
          child: InkWell(
            onTap: p == null
                ? null
                : () async {
                    final d = await showDatePicker(context: context, initialDate: v ?? p.periodEndDate, firstDate: p.periodStartDate, lastDate: p.periodEndDate);
                    if (d != null) onChanged(d);
                  },
            child: InputDecorator(
              decoration: kDec(label),
              child: Row(children: [
                Expanded(child: Text(v == null ? '' : _dmy.format(v), style: const TextStyle(fontSize: ImKit.font))),
                Icon(Icons.calendar_today, size: 16, color: kInk),
              ]),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Flexible(
          child: Text(
            p == null ? (e ? 'Loading period…' : 'กำลังโหลดงวด…') : '${p.periodName}\n${_dmy.format(p.periodStartDate)} – ${_dmy.format(p.periodEndDate)}',
            style: const TextStyle(fontSize: 11.5, color: ImKit.ink2),
          ),
        ),
      ]),
    );
  }

  /// ผลของขั้นที่สร้างเอกสารแล้ว + ปุ่มย้อนขั้น
  Widget _doneDoc(int step, String? docNo, String? date, double total, {required bool canUndo, String? extra}) {
    final e = _isEnglish;
    final d = date == null ? null : DateTime.tryParse(date);
    return _okBox(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 4, children: [
        const Icon(Icons.check_circle, size: 18, color: ImKit.ok),
        Text(e ? 'Done · document' : 'ทำแล้ว · เอกสาร', style: const TextStyle(color: ImKit.ok)),
        if (docNo != null)
          InkWell(
            onTap: () {
              Clipboard.setData(ClipboardData(text: docNo));
              ImKit.openMenu(context, 'GlEntryScreen', 'ธุรกรรมบัญชีแยกประเภท', 'GL Transaction', e);
              _snack(e ? '$docNo copied — search it in GL Transaction' : 'คัดลอก $docNo แล้ว ค้นหาได้ในหน้าธุรกรรมบัญชีแยกประเภท');
            },
            child: Text(docNo, style: const TextStyle(color: ImKit.blue, fontWeight: FontWeight.w600, decoration: TextDecoration.underline)),
          ),
        if (d != null) Text('· ${_dmy.format(d)}', style: const TextStyle(color: ImKit.ok)),
        if (total != 0) Text('· ${_amt.format(total)}', style: const TextStyle(color: ImKit.ok)),
        if (extra != null) Text('· $extra', style: const TextStyle(color: ImKit.ok)),
      ]),
      if (canUndo) ...[
        const SizedBox(height: 8),
        Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 10, runSpacing: 4, children: [
          kGhost(e ? 'Undo this step' : 'ย้อนขั้นตอนนี้', Icons.undo, _busy ? null : () => _undo(step)),
          Text(e ? 'Allowed until the next step is done and the year is locked' : 'ทำได้เมื่อยังไม่ได้ทำขั้นถัดไปและยังไม่ล็อคปี',
              style: const TextStyle(fontSize: 11.5, color: ImKit.ink2)),
        ]),
      ],
    ]));
  }

  Widget _blocked(int needStep) => _box(
        Text(_isEnglish ? 'Available after step $needStep is done' : 'ทำได้หลังขั้นที่ $needStep เสร็จ', style: const TextStyle(color: ImKit.ink2)),
        bg: ImKit.ro,
        border: ImKit.line,
      );

  Widget _previewTable(List<ClosingPreviewLine> lines, String excelTitle) {
    final e = _isEnglish;
    final hasBranch = lines.any((l) => l.branchCode.isNotEmpty);
    final dr = lines.fold<double>(0, (s, l) => s + l.debit);
    final cr = lines.fold<double>(0, (s, l) => s + l.credit);
    final bal = (dr - cr).abs() < 0.005;
    final shown = lines.length > 300 ? lines.sublist(0, 300) : lines;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        ImKit.chip(bal ? (e ? 'Debit = Credit' : 'เดบิต = เครดิต') : (e ? 'Not balanced' : 'ไม่สมดุล'), bal ? ImKit.okSoft : ImKit.redSoft, bal ? ImKit.ok : ImKit.red),
        const SizedBox(width: 8),
        Expanded(child: Text(e ? '${lines.length} lines' : '${lines.length} บรรทัด', style: const TextStyle(fontSize: 12, color: ImKit.ink3))),
        kGhost('Excel', Icons.download, () => _excel(excelTitle, lines)),
      ]),
      const SizedBox(height: 6),
      Container(
        decoration: BoxDecoration(border: Border.all(color: ImKit.line), borderRadius: BorderRadius.circular(8)),
        clipBehavior: Clip.antiAlias,
        child: kTable([
          KCol(e ? 'Code' : 'รหัส', 2),
          KCol(e ? 'Account name' : 'ชื่อบัญชี', 5),
          if (hasBranch) KCol(e ? 'Branch' : 'สาขา', 2),
          KCol(e ? 'Debit' : 'เดบิต', 3, num: true),
          KCol(e ? 'Credit' : 'เครดิต', 3, num: true),
        ], [
          for (final l in shown)
            [
              kCell(l.accountCode, bold: true, mono: true),
              kCell(_accName(l)),
              if (hasBranch) kCell(l.branchCode),
              kCell(l.debit > 0 ? _amt.format(l.debit) : '', mono: true),
              kCell(l.credit > 0 ? _amt.format(l.credit) : '', mono: true),
            ],
          [
            kCell(e ? 'Total' : 'รวม', bold: true),
            kCell(lines.length > shown.length ? (e ? '(first 300 lines shown — Excel has all)' : '(แสดง 300 บรรทัดแรก ดูทั้งหมดใน Excel)') : '', color: ImKit.ink3),
            if (hasBranch) const SizedBox.shrink(),
            kCell(_amt.format(dr), bold: true, mono: true),
            kCell(_amt.format(cr), bold: true, mono: true),
          ],
        ], minWidth: 640, rowColors: [for (var i = 0; i < shown.length; i++) null, const Color(0xFFF6F8FA)]),
      ),
    ]);
  }

  Widget _stepCard(YearEndClosing c) {
    final e = _isEnglish;
    final locked = c.step6LockOk == true;
    final names = _stepNames();
    final step = _view;
    final done = c.stepDone(step);
    final prevDone = step == 1 || c.stepDone(step - 1);
    final nextDone = step < 6 && c.stepDone(step + 1);
    final cfg = _config;
    String title = '${e ? 'Step' : 'ขั้นที่'} $step · ${names[step - 1].$1}';
    if (step == 3 && cfg != null) title += ' → ${cfg.incomeSummaryAccountCode}';
    if (step == 4 && cfg != null) title += ' → ${cfg.retainedEarningsAccountCode}';
    final body = <Widget>[];

    switch (step) {
      case 1:
        final r = c.step1Result;
        if (r != null) {
          final op = _openPeriods;
          body.add(Wrap(spacing: 8, runSpacing: 6, children: [
            ImKit.chip('${e ? 'Drafts' : 'รายการร่าง'} ${r['unposted_count'] ?? 0}', (r['unposted_count'] ?? 0) == 0 ? ImKit.okSoft : ImKit.redSoft,
                (r['unposted_count'] ?? 0) == 0 ? ImKit.ok : ImKit.red),
            ImKit.chip('${e ? 'Unbalanced' : 'ไม่สมดุล'} ${r['unbalanced_count'] ?? 0}', (r['unbalanced_count'] ?? 0) == 0 ? ImKit.okSoft : ImKit.redSoft,
                (r['unbalanced_count'] ?? 0) == 0 ? ImKit.ok : ImKit.red),
          ]));
          if (op.isNotEmpty) {
            final open = op.entries.where((x) => x.value.isNotEmpty).toList();
            body.add(open.isEmpty
                ? _okBox(Text(e ? 'All periods of the year are closed in every module' : 'ทุกงวดของปีปิดแล้วทุกโมดูล', style: const TextStyle(color: ImKit.ok)))
                : _warnBox(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(e ? 'Periods still open (warning only, closing can continue):' : 'งวดที่ยังเปิดอยู่ (เป็นคำเตือน ปิดบัญชีต่อได้):',
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 4),
                    for (final x in open)
                      Text('${x.key}: ${x.value.length} ${e ? 'periods' : 'งวด'} (${x.value.take(4).join(', ')}${x.value.length > 4 ? ', …' : ''})',
                          style: const TextStyle(fontSize: 12.5)),
                  ])));
          }
        } else {
          body.add(kNote(e ? 'Not checked yet.' : 'ยังไม่ได้ตรวจ'));
        }
        if (!c.stepDone(3) && !locked) {
          body.add(Align(
              alignment: Alignment.centerLeft,
              child: _btn(r == null ? (e ? 'Check' : 'ตรวจสอบ') : (e ? 'Check again' : 'ตรวจใหม่'), Icons.fact_check_outlined, _step1)));
        }
        break;
      case 2:
        body.add(kNote(e
            ? 'Post all adjusting entries in GL Transaction, then confirm here.'
            : 'บันทึกรายการปรับปรุงให้ครบที่หน้าธุรกรรมบัญชีแยกประเภท แล้วกดยืนยันที่นี่'));
        if (done) {
          body.add(_okBox(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(e ? 'Confirmed' : 'ยืนยันแล้ว', style: const TextStyle(color: ImKit.ok, fontWeight: FontWeight.w600)),
            if (!nextDone && !locked) ...[const SizedBox(height: 6), kGhost(e ? 'Undo this step' : 'ย้อนขั้นตอนนี้', Icons.undo, _busy ? null : () => _undo(2))],
          ])));
        } else if (!prevDone) {
          body.add(_blocked(1));
        } else {
          body.add(Wrap(spacing: 8, runSpacing: 6, children: [
            kGhost(e ? 'Open GL Transaction' : 'ไปหน้าธุรกรรมบัญชีแยกประเภท', Icons.open_in_new,
                () => ImKit.openMenu(context, 'GlEntryScreen', 'ธุรกรรมบัญชีแยกประเภท', 'GL Transaction', e)),
            _btn(e ? 'Confirm adjusting entries done' : 'ยืนยันรายการปรับปรุงเสร็จ', Icons.check_circle_outline, _step2, bg: ImKit.ok),
          ]));
        }
        break;
      case 3:
        if (done) {
          body.add(_doneDoc(3, c.step3DocNo, c.step3DocDate, c.step3Total, canUndo: !nextDone && !locked));
        } else if (!prevDone) {
          body.add(_blocked(2));
        } else {
          body.add(Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 8, children: [
            _dateField(e ? 'Document date' : 'วันที่เอกสาร', _date3, _lastPeriod, (d) => setState(() => _date3 = d)),
            _btn(e ? 'Preview' : 'ดูตัวอย่าง', Icons.preview_outlined, _preview3, bg: Colors.white, fg: kInk),
            if (_prev3 != null && _prev3!.isNotEmpty) _btn(e ? 'Confirm closing' : 'ยืนยันปิดบัญชี', Icons.done, _confirm3, bg: ImKit.ok),
          ]));
          if (_prev3 != null) {
            body.add(_prev3!.isEmpty
                ? kNote(e ? 'No revenue/expense balances to close.' : 'ไม่มียอดบัญชีรายได้/ค่าใช้จ่ายที่ต้องปิด')
                : _previewTable(_prev3!, e ? 'Revenue/expense closing preview' : 'ตัวอย่างปิดบัญชีรายได้ค่าใช้จ่าย'));
          }
        }
        break;
      case 4:
        if (done) {
          body.add(_doneDoc(4, c.step4DocNo, c.step4DocDate, c.step4Total, canUndo: !nextDone && !locked));
        } else if (!prevDone) {
          body.add(_blocked(3));
        } else {
          body.add(Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 8, children: [
            _dateField(e ? 'Document date' : 'วันที่เอกสาร', _date4, _lastPeriod, (d) => setState(() => _date4 = d)),
            _btn(e ? 'Preview' : 'ดูตัวอย่าง', Icons.preview_outlined, _preview4, bg: Colors.white, fg: kInk),
            if (_prev4 != null) _btn(e ? 'Confirm transfer' : 'ยืนยันการโอน', Icons.done, _confirm4, bg: ImKit.ok),
          ]));
          if (_prev4 != null) {
            final ni = (_prev4!['net_income'] as num?)?.toDouble() ?? 0;
            final br = (_prev4!['by_branch'] as List? ?? const []);
            body.add(Container(
              decoration: BoxDecoration(border: Border.all(color: ImKit.line), borderRadius: BorderRadius.circular(8)),
              clipBehavior: Clip.antiAlias,
              child: kTable([
                KCol(e ? 'Branch' : 'สาขา', 3),
                KCol(e ? 'Net income (loss)' : 'กำไร(ขาดทุน)สุทธิ', 3, num: true),
              ], [
                for (final b in br)
                  [
                    kCell((b['branch_code'] ?? '').toString().isEmpty ? (e ? '(no branch)' : '(ไม่ระบุสาขา)') : '${b['branch_code']}'),
                    kCell(_amt.format((b['net_income'] as num?) ?? 0), mono: true, color: ((b['net_income'] as num?) ?? 0) < 0 ? ImKit.red : null),
                  ],
                [kCell(e ? 'Total' : 'รวม', bold: true), kCell(_amt.format(ni), bold: true, mono: true, color: ni < 0 ? ImKit.red : null)],
              ], minWidth: 360, rowColors: [for (var i = 0; i < br.length; i++) null, const Color(0xFFF6F8FA)]),
            ));
          }
        }
        break;
      case 5:
        if (done) {
          body.add(_doneDoc(5, c.step5DocNo, c.step5DocDate, c.step5Total,
              canUndo: !locked, extra: c.nextFyCode == null ? null : '${e ? 'to' : 'ไปปี'} ${c.nextFyCode}'));
        } else if (!prevDone) {
          body.add(_blocked(4));
        } else {
          final others = _years.where((y) => y.fiscalYearId != _fyId).toList()..sort((a, b) => (a.start ?? DateTime(0)).compareTo(b.start ?? DateTime(0)));
          body.add(Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 8, children: [
            SizedBox(
              width: 220,
              child: DropdownButtonFormField<int>(
                value: others.any((y) => y.fiscalYearId == _nextFyId) ? _nextFyId : null,
                isExpanded: true,
                decoration: kDec(e ? 'Next fiscal year *' : 'ปีบัญชีถัดไป *'),
                items: [for (final y in others) DropdownMenuItem(value: y.fiscalYearId, child: Text('${y.fyCode}  ${y.description}', overflow: TextOverflow.ellipsis))],
                onChanged: (v) {
                  if (v != null) _setNextYear(v);
                },
              ),
            ),
            _dateField(e ? 'Document date (first period)' : 'วันที่เอกสาร (งวดแรก)', _date5, _firstNextPeriod, (d) => setState(() => _date5 = d)),
            _btn(e ? 'Preview' : 'ดูตัวอย่าง', Icons.preview_outlined, _preview5, bg: Colors.white, fg: kInk),
            if (_prev5 != null && _prev5!.isNotEmpty) _btn(e ? 'Confirm carry forward' : 'ยืนยันการยกยอด', Icons.done, _confirm5, bg: ImKit.ok),
          ]));
          if (others.isEmpty) {
            body.add(_warnBox(Text(e ? 'Create the next fiscal year first (Fiscal Year and Period).' : 'ยังไม่มีปีบัญชีถัดไป สร้างได้ที่หน้าปีบัญชีและงวดบัญชี')));
          }
          if (_prev5 != null) {
            body.add(_prev5!.isEmpty
                ? kNote(e ? 'No balance sheet balances to carry forward.' : 'ไม่มียอดบัญชีงบดุลที่ต้องยกไป')
                : _previewTable(_prev5!, e ? 'Carry-forward preview' : 'ตัวอย่างยกยอดงบดุล'));
          }
        }
        break;
      default:
        if (locked) {
          body.add(_okBox(Row(children: [
            const Icon(Icons.lock, size: 18, color: ImKit.ok),
            const SizedBox(width: 8),
            Expanded(child: Text(e ? 'This fiscal year is locked. All periods are closed.' : 'ปีบัญชีนี้ล็อคแล้ว ทุกงวดปิดแล้ว', style: const TextStyle(color: ImKit.ok))),
          ])));
        } else if (!prevDone) {
          body.add(_blocked(5));
        } else {
          final code = _year?.fyCode ?? '';
          body.add(_box(
            Text(e
                ? 'Every period of the year is closed and the year becomes inactive. Steps can no longer be undone.'
                : 'ทุกงวดของปีจะถูกปิด และปีบัญชีจะหยุดใช้ หลังล็อคจะย้อนขั้นตอนไม่ได้',
                style: const TextStyle(color: ImKit.red)),
            bg: ImKit.redSoft,
            border: const Color(0xFFF3C0BB),
          ));
          body.add(Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 10, runSpacing: 8, children: [
            SizedBox(
              width: 260,
              child: TextField(
                controller: _lockCtrl,
                onChanged: (_) => setState(() {}),
                style: const TextStyle(fontSize: ImKit.font),
                decoration: kDec(e ? 'Type "$code" to confirm' : 'พิมพ์ "$code" เพื่อยืนยัน'),
              ),
            ),
            _btn(e ? 'Lock fiscal year' : 'ล็อคปีบัญชี', Icons.lock_outline, _lockCtrl.text.trim() == code && code.isNotEmpty ? _lock : null, bg: ImKit.red),
          ]));
        }
    }

    return kCard(
      title: title,
      count: names[step - 1].$2,
      trailing: done ? ImKit.chip(e ? 'Done' : 'เสร็จแล้ว', ImKit.okSoft, ImKit.ok) : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (var i = 0; i < body.length; i++) ...[if (i > 0) const SizedBox(height: 10), body[i]],
      ]),
    );
  }

  /// บรรทัดย่อของขั้นอื่นใต้การ์ด — กดเพื่อเปิด
  Widget _otherSteps(YearEndClosing c) {
    final e = _isEnglish;
    final names = _stepNames();
    String line(int s) {
      switch (s) {
        case 1:
          final r = c.step1Result;
          return r == null ? (e ? 'not checked' : 'ยังไม่ได้ตรวจ') : '${e ? 'drafts' : 'รายการร่าง'} ${r['unposted_count'] ?? 0} · ${e ? 'unbalanced' : 'ไม่สมดุล'} ${r['unbalanced_count'] ?? 0}';
        case 3:
          return c.step3DocNo ?? '';
        case 4:
          return c.step4DocNo ?? '';
        case 5:
          return [c.step5DocNo, c.nextFyCode == null ? null : '${e ? 'to' : 'ไปปี'} ${c.nextFyCode}'].whereType<String>().join(' · ');
        default:
          return '';
      }
    }

    return Container(
      decoration: BoxDecoration(color: Colors.white, border: Border.all(color: ImKit.line), borderRadius: BorderRadius.circular(10)),
      child: Column(children: [
        for (var s = 1; s <= 6; s++)
          if (s != _view)
            InkWell(
              onTap: () => setState(() => _view = s),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEEF1F4)))),
                child: Row(children: [
                  c.stepDone(s)
                      ? ImKit.chip('✓', ImKit.okSoft, ImKit.ok)
                      : ImKit.chip('$s', ImKit.ro, ImKit.ink2),
                  const SizedBox(width: 10),
                  Text('${e ? 'Step' : 'ขั้นที่'} $s · ${names[s - 1].$1}',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.stepDone(s) || s == c.currentStep + 1 ? null : ImKit.ink3)),
                  const SizedBox(width: 10),
                  Expanded(child: Text(line(s), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: ImKit.ink2))),
                  const Icon(Icons.chevron_right, size: 18, color: ImKit.ink3),
                ]),
              ),
            ),
      ]),
    );
  }

  Widget _detail() {
    final e = _isEnglish;
    final y = _year;
    final c = _closing;
    if (y == null) {
      return kPlaceholder(Icons.event_available_outlined, _loading ? '' : (e ? 'Select a fiscal year' : 'เลือกปีบัญชีจากรายการด้านซ้าย'));
    }
    final st = _yearStatus(ClosingYearRow(fiscalYearId: y.fiscalYearId, fyCode: y.fyCode, description: y.description, isActive: y.isActive, closing: c ?? y.closing));
    return kPage(
      header: kHeaderBar(
        code: y.fyCode,
        title: '${e ? 'Fiscal year' : 'ปีบัญชี'} ${y.description}',
        badges: [
          ImKit.chip(st.$1, st.$2, st.$3),
          if (y.start != null && y.end != null)
            Text('${_dmy.format(y.start!)} – ${_dmy.format(y.end!)}', style: const TextStyle(color: Colors.white, fontSize: 12)),
        ],
        acts: [
          if (_config == null)
            DocBarAction(e ? 'Set up closing' : 'ตั้งค่าการปิดบัญชี',
                () => ImKit.openMenu(context, 'YearEndClosingConfigScreen', 'ตั้งค่าการปิดปีบัญชี', 'Year-End Closing Configuration', e),
                fg: Colors.white, bg: ImKit.red, primary: true),
        ],
        busy: _busy,
      ),
      top: c == null
          ? const SizedBox(height: 80, child: Center(child: CircularProgressIndicator()))
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (_config == null) ...[
                _warnBox(Text(e
                    ? 'Year-end closing is not configured yet. Set the income summary and retained earnings accounts first.'
                    : 'ยังไม่ได้ตั้งค่าการปิดบัญชี กรุณาตั้งบัญชีสรุปผลกำไรขาดทุนและบัญชีกำไรสะสมก่อน')),
                const SizedBox(height: 10),
              ],
              _stepper(c),
              const SizedBox(height: 12),
              kKpis(_kpis(c)),
            ]),
      sections: c == null
          ? const []
          : [
              (0, e ? 'Steps' : 'ขั้นตอน', Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _stepCard(c),
                const SizedBox(height: 12),
                _otherSteps(c),
              ])),
            ],
    );
  }

  @override
  Widget build(BuildContext context) {
    _isEnglish = context.watch<LanguageProvider>().isEnglish;
    final e = _isEnglish;
    return ImMasterShell(
      isEnglish: e,
      initialListWidth: 280,
      barActions: [
        ImKit.barButton(context, e ? 'Closing settings' : 'ตั้งค่าการปิดบัญชี', Icons.settings_outlined,
            () => ImKit.openMenu(context, 'YearEndClosingConfigScreen', 'ตั้งค่าการปิดปีบัญชี', 'Year-End Closing Configuration', e)),
        IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: e ? 'Refresh' : 'รีเฟรช',
          onPressed: _busy
              ? null
              : () async {
                  try {
                    _config = await _service.fetchConfig();
                  } catch (_) {}
                  await _loadList();
                },
        ),
      ],
      list: _list(),
      detail: _detail(),
    );
  }
}

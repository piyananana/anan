// lib/mo/screens/mo_operation_time_log_screen.dart — บันทึกเวลาปฏิบัติงาน แบบรายการใบสั่งผลิตซ้าย + งานขวา
// (user 2026-12-04, project_mo_redesign_parts ส่วนที่ 2) — เฉพาะใบสั่งผลิตที่คิดต้นทุนตามขั้นตอนการผลิต (ROUTING)
//   ซ้าย: ป้าย % ชั่วโมงแรงงานจริงเทียบแผน, ตัวกรอง ยังไม่เสร็จ / ทั้งหมด
//   ขวา: วันที่บันทึก, ตารางขั้นตอน แผน/จริง + ชั่วโมงครั้งนี้ + เสร็จขั้นตอน + ต้นทุนที่จะลงบัญชีครั้งนี้ (ข้อ 6, อัตราปัจจุบันของศูนย์งาน)
//        ประวัติบันทึกเวลา กลับรายการได้พร้อมเหตุผล (เหมือนเดิม)
//   backend: GET /mo_header/:id/shop_floor, PUT /mo_header/:moId/operations/:opId/log_time, PUT /mo_header/:moId/time_logs/:logId/reverse
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../im/widgets/im_master_kit.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../../sa/widgets/sa_document_reverse_widgets.dart';
import '../widgets/mo_shop_floor_kit.dart';

class MoOperationTimeLogScreen extends StatefulWidget {
  const MoOperationTimeLogScreen({super.key});

  @override
  State<MoOperationTimeLogScreen> createState() => _MoOperationTimeLogScreenState();
}

class _Op {
  final Map<String, dynamic> op;
  final labor = TextEditingController();
  final machine = TextEditingController();
  bool done = false;
  _Op(this.op);
  double get l => double.tryParse(labor.text.trim()) ?? 0;
  double get m => double.tryParse(machine.text.trim()) ?? 0;
  bool get isDone => op['status'] == 'Done';
  double get laborCost => l * scNum(op['labor_rate_per_hour']);
  double get machineCost => m * (scNum(op['machine_rate_per_hour']) + scNum(op['overhead_rate_per_hour']));
  bool get hasEntry => l > 0 || m > 0 || done;
  void dispose() {
    labor.dispose();
    machine.dispose();
  }
}

class _MoOperationTimeLogScreenState extends State<MoOperationTimeLogScreen> with ImMasterKit, MoShopFloorList, MoShopFloorDetail {
  bool _isEnglish = false;
  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => false;
  @override
  bool get sfEnglish => _isEnglish;
  @override
  String get sfMode => 'time';

  Map<String, dynamic>? _d;
  List<_Op> _ops = [];
  bool _loading = false;
  bool _busy = false;
  int _seq = 0;
  DateTime _date = DateTime.now();

  @override
  void initState() {
    super.initState();
    sfLoad(autoSelect: true);
  }

  @override
  void dispose() {
    for (final o in _ops) {
      o.dispose();
    }
    super.dispose();
  }

  @override
  List<(String, String, bool Function(Map<String, dynamic>))> sfFilters() {
    final e = _isEnglish;
    return [
      ('todo', e ? 'Not done' : 'ยังไม่เสร็จ', (r) => (r['op_done'] ?? 0) < (r['op_count'] ?? 0)),
      ('all', e ? 'All' : 'ทั้งหมด', (r) => true),
    ];
  }

  @override
  List<Widget> sfChips(Map<String, dynamic> r) {
    final e = _isEnglish;
    final pct = (r['labor_pct'] ?? 0) as num;
    return [
      ImKit.chip('${r['op_done']}/${r['op_count']}', ImKit.ro, ImKit.ink2),
      ImKit.chip('${e ? 'Hrs' : 'ชม.'} $pct%', pct > 100 ? ImKit.goldSoft : ImKit.blueSoft, pct > 100 ? ImKit.amber : ImKit.blue),
    ];
  }

  @override
  void sfOnSelect(int id) => _loadDetail(id);

  Future<void> _loadDetail(int id) async {
    final seq = ++_seq;
    setState(() => _loading = true);
    try {
      final d = scMap(await moApi('GET', 'mo_header/$id/shop_floor'));
      if (seq != _seq || !mounted) return;
      for (final o in _ops) {
        o.dispose();
      }
      setState(() {
        _d = d;
        _ops = [for (final op in scList(d['operations'])) _Op(op)];
        _date = DateTime.now();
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

  List<_Op> get _entries => _ops.where((o) => !o.isDone && o.hasEntry).toList();
  double get _totalCost => _entries.fold<double>(0, (s, o) => s + o.laborCost + o.machineCost);

  String? get _blockReason {
    final e = _isEnglish;
    final d = _d;
    if (d == null) return null;
    if (!['Released', 'InProgress'].contains(d['status'])) return e ? 'Only released / in-progress MOs' : 'บันทึกได้เฉพาะใบที่ปล่อยแล้ว/กำลังผลิต';
    if (_entries.isEmpty) return e ? 'Enter hours or mark a step done' : 'ระบุชั่วโมง หรือเลือกเสร็จขั้นตอน';
    return null;
  }

  Future<void> _submit() async {
    final e = _isEnglish;
    final d = _d;
    if (d == null || _blockReason != null) return;
    final list = _entries;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(e ? 'Log time' : 'บันทึกเวลา'),
        content: Text(e
            ? 'Log ${list.length} step(s) dated ${scDmy(scYmd(_date))}, cost ${scMoney(_totalCost)} posted to WIP?'
            : 'บันทึกเวลา ${list.length} ขั้นตอน ลงวันที่ ${scDmy(scYmd(_date))} ต้นทุน ${scMoney(_totalCost)} ลงงานระหว่างผลิต ใช่หรือไม่?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(e ? 'Log' : 'บันทึก')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    var done = 0;
    final errors = <String>[];
    for (final o in list) {
      try {
        await moApi('PUT', 'mo_header/${d['id']}/operations/${o.op['id']}/log_time', body: {
          'labor_hours': o.l,
          'machine_hours': o.m,
          'mark_done': o.done,
          'log_date': scYmd(_date),
        });
        done++;
      } catch (err) {
        errors.add('${o.op['operation_name'] ?? o.op['work_center_code']}: $err');
      }
    }
    if (errors.isNotEmpty) _snack(errors.join('\n'), error: true);
    if (done > 0) _snack(e ? 'Logged $done step(s)' : 'บันทึกเวลาแล้ว $done ขั้นตอน');
    await _loadDetail(d['id'] as int);
    await sfLoad();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _reverse(Map<String, dynamic> log) async {
    final e = _isEnglish;
    final d = _d;
    if (d == null) return;
    final reason = await showDocReasonDialog(
      context,
      isEnglish: e,
      title: e ? 'Reverse time log' : 'กลับรายการบันทึกเวลา',
      message: e
          ? 'Hours are removed from the step and the labor/overhead journal is reversed.'
          : 'หักชั่วโมงออกจากขั้นตอน และกลับรายการบัญชีค่าแรง/โสหุ้ยที่ปันเข้างาน',
      confirmLabel: e ? 'Reverse' : 'กลับรายการ',
    );
    if (reason == null) return;
    setState(() => _busy = true);
    try {
      await moApi('PUT', 'mo_header/${d['id']}/time_logs/${log['id']}/reverse', body: {'reason': reason});
      _snack(e ? 'Reversed' : 'กลับรายการแล้ว');
      await _loadDetail(d['id'] as int);
      await sfLoad();
    } catch (err) {
      _snack('$err', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final perm = MenuScope.of(context);
    return ImMasterShell(
        isEnglish: e, initialListWidth: 320, barActions: const [], list: sfList(), detail: _detail(perm?.canCreate ?? true, perm?.canEdit ?? true));
  }

  Widget _detail(bool canCreate, bool canEdit) {
    final e = _isEnglish;
    final d = _d;
    if (d == null) {
      return _loading ? const Center(child: CircularProgressIndicator()) : kPlaceholder(Icons.timer_outlined, e ? 'Select a manufacturing order' : 'เลือกใบสั่งผลิต');
    }
    final block = _blockReason;
    final header = sfHeader(d, acts: [
      DocBarAction.secondary(e ? 'Open MO' : 'เปิดใบสั่งผลิต', () => sfOpenMo(d), kInk),
      DocBarAction.primary(e ? 'Log time ${scMoney(_totalCost)}' : 'บันทึกเวลา ${scMoney(_totalCost)}', _busy || !canCreate || block != null ? null : _submit, ImKit.ok,
          tooltip: !canCreate ? (e ? 'No permission' : 'ไม่มีสิทธิ์') : block),
    ], busy: _busy);
    double sum(String k) => _ops.fold<double>(0, (s, o) => s + scNum(o.op[k]));
    final logs = scList(d['time_logs']);
    final postedCost = logs.where((l) => l['reversed_at'] == null).fold<double>(0, (s, l) => s + scNum(l['labor_cost']) + scNum(l['overhead_cost']));
    final top = kKpis([
      ImKpi(e ? 'Labor hours' : 'ชั่วโมงแรงงาน', '${scQty(sum('actual_labor_hours'))} / ${scQty(sum('planned_labor_hours'))}', e ? 'actual / plan' : 'จริง / แผน',
          warn: sum('actual_labor_hours') > sum('planned_labor_hours') + 0.0001),
      ImKpi(e ? 'Machine hours' : 'ชั่วโมงเครื่องจักร', '${scQty(sum('actual_machine_hours'))} / ${scQty(sum('planned_machine_hours'))}', e ? 'actual / plan' : 'จริง / แผน',
          warn: sum('actual_machine_hours') > sum('planned_machine_hours') + 0.0001),
      ImKpi(e ? 'Steps done' : 'ขั้นตอนเสร็จ', '${_ops.where((o) => o.isDone).length} / ${_ops.length}', ''),
      ImKpi(e ? 'Cost posted' : 'ต้นทุนที่ลงบัญชีแล้ว', scMoney(postedCost), e ? 'labor + overhead to WIP' : 'ค่าแรง + โสหุ้ยเข้างาน'),
    ]);
    return kPage(header: header, top: top, sections: [
      (0, e ? 'Steps' : 'ขั้นตอน', _opsCard()),
      (1, e ? 'History' : 'ประวัติ', _logCard(logs, canEdit)),
    ]);
  }

  Widget _opsCard() {
    final e = _isEnglish;
    return kCard(
      title: e ? 'Production steps' : 'ขั้นตอนการผลิต',
      count: e ? 'Cost this time uses the current work-center rates' : 'ต้นทุนครั้งนี้คิดจากอัตราปัจจุบันของศูนย์งาน',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(width: 260, child: kDate(e ? 'Log date *' : 'วันที่บันทึก *', _date, (v) => setState(() => _date = v ?? _date))),
        const SizedBox(height: 12),
        kTable(
          [
            KCol(e ? 'Step / work center' : 'ขั้นตอน / ศูนย์งาน', 5),
            KCol(e ? 'Labor plan/actual' : 'แรงงาน แผน/จริง', 3, num: true),
            KCol(e ? 'Machine plan/actual' : 'เครื่องจักร แผน/จริง', 3, num: true),
            KCol(e ? 'Labor now' : 'แรงงานครั้งนี้', 2, num: true),
            KCol(e ? 'Machine now' : 'เครื่องครั้งนี้', 2, num: true),
            KCol(e ? 'Done' : 'เสร็จ', 2),
            KCol(e ? 'Cost now' : 'ต้นทุนครั้งนี้', 2, num: true),
          ],
          [
            for (final o in _ops)
              [
                Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  kCell('${o.op['line_no']}. ${o.op['operation_name'] ?? ''}', bold: true),
                  kCell('${o.op['work_center_code'] ?? ''} ${moName(o.op, 'work_center_name_th', 'work_center_name_en', e)}', color: ImKit.ink3),
                ]),
                kCell('${scQty(o.op['planned_labor_hours'])} / ${scQty(o.op['actual_labor_hours'])}', mono: true,
                    color: scNum(o.op['actual_labor_hours']) > scNum(o.op['planned_labor_hours']) + 0.0001 ? ImKit.amber : null),
                kCell('${scQty(o.op['planned_machine_hours'])} / ${scQty(o.op['actual_machine_hours'])}', mono: true,
                    color: scNum(o.op['actual_machine_hours']) > scNum(o.op['planned_machine_hours']) + 0.0001 ? ImKit.amber : null),
                o.isDone ? kCell('') : sfNumField(o.labor),
                o.isDone ? kCell('') : sfNumField(o.machine),
                o.isDone
                    ? ImKit.chip(e ? 'Done' : 'เสร็จแล้ว', ImKit.okSoft, ImKit.ok)
                    : Checkbox(value: o.done, visualDensity: VisualDensity.compact, onChanged: (v) => setState(() => o.done = v ?? false)),
                kCell(o.isDone || (o.l <= 0 && o.m <= 0) ? '' : scMoney(o.laborCost + o.machineCost), mono: true, bold: true),
              ],
          ],
          minWidth: 900,
          rowMinHeight: 48,
          empty: e ? 'No production steps' : 'ไม่มีขั้นตอนการผลิต',
        ),
        const SizedBox(height: 8),
        kNote(e
            ? 'Labor = hours x labor rate; machine = hours x (machine + overhead rate). Posted Dr WIP / Cr applied labor & overhead.'
            : 'ค่าแรง = ชม. x อัตราค่าแรง, เครื่องจักร = ชม. x (อัตราเครื่องจักร + โสหุ้ย) ลงบัญชี Dr งานระหว่างผลิต / Cr ค่าแรงและโสหุ้ยที่ปันเข้างาน'),
      ]),
    );
  }

  Widget _logCard(List<Map<String, dynamic>> logs, bool canEdit) {
    final e = _isEnglish;
    final open = ['Released', 'InProgress', 'Completed'].contains(_d?['status']);
    return kCard(
      title: e ? 'Time log history' : 'ประวัติบันทึกเวลา',
      count: e ? 'Reversible with a reason' : 'กลับรายการได้พร้อมเหตุผล',
      padding: EdgeInsets.zero,
      child: kTable(
        [
          KCol(e ? 'Date' : 'วันที่', 2),
          KCol(e ? 'Step' : 'ขั้นตอน', 4),
          KCol(e ? 'Hrs labor / machine' : 'ชม. แรงงาน / เครื่อง', 3, num: true),
          KCol(e ? 'Cost' : 'ต้นทุน', 2, num: true),
          KCol(e ? 'Journal' : 'เลขที่บัญชี', 3),
          KCol(e ? 'By' : 'ผู้บันทึก', 2),
          const KCol('', 3),
        ],
        [
          for (final l in logs)
            [
              kCell(scDmy(l['log_date'])),
              kCell('${l['operation_name'] ?? ''} ${l['work_center_code'] == null ? '' : '· ${l['work_center_code']}'}'),
              kCell('${scQty(l['labor_hours'])} / ${scQty(l['machine_hours'])}', mono: true),
              kCell(scMoney(scNum(l['labor_cost']) + scNum(l['overhead_cost'])), mono: true),
              kCell([
                '${l['gl_doc_no'] ?? ''}',
                if (l['reversal_gl_doc_no'] != null) '${e ? 'rev.' : 'กลับ'} ${l['reversal_gl_doc_no']}',
              ].where((s) => s.isNotEmpty).join(' · ')),
              kCell('${l['created_by'] ?? ''}'),
              l['reversed_at'] != null
                  ? Tooltip(
                      message: '${l['reverse_reason'] ?? ''}',
                      child: ImKit.chip(e ? 'Reversed' : 'กลับรายการแล้ว', ImKit.redSoft, ImKit.red),
                    )
                  : (open && canEdit
                      ? kGhost(e ? 'Reverse' : 'กลับรายการ', Icons.undo, _busy ? null : () => _reverse(l))
                      : kCell('')),
            ],
        ],
        minWidth: 820,
        empty: e ? 'No time logged yet' : 'ยังไม่มีการบันทึกเวลา',
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../models/ap_payment_run.dart';
import '../services/ap_payment_run_service.dart';

/// หน้าต่างการหักของผู้ขายหนึ่งรายในใบขออนุมัติจ่าย: ภาษีหัก ณ ที่จ่าย (หลายแถวได้) + หักเงินมัดจำจ่าย + หักใบลดหนี้
/// คืนรายการหักชุดใหม่ของผู้ขายรายนี้ (null = ยกเลิก) — เฟส 2 การจ่ายชำระใหม่ 2026-12-25
class ApPaymentRunDeductionDialog extends StatefulWidget {
  final ApPaymentRunService svc;
  final int? runId;
  final int vendorId;
  final String vendorLabel;
  final double grossAmount;
  final List<ApPaymentRunDeduction> current;
  final bool isEnglish;

  const ApPaymentRunDeductionDialog({
    super.key,
    required this.svc,
    required this.runId,
    required this.vendorId,
    required this.vendorLabel,
    required this.grossAmount,
    required this.current,
    required this.isEnglish,
  });

  @override
  State<ApPaymentRunDeductionDialog> createState() => _ApPaymentRunDeductionDialogState();
}

class _WhtRow {
  ApRunWhtType? type;
  final base = TextEditingController();
  final rate = TextEditingController();
  final amount = TextEditingController();
  bool amountEdited = false;
  void dispose() {
    base.dispose();
    rate.dispose();
    amount.dispose();
  }
}

class _ApPaymentRunDeductionDialogState extends State<ApPaymentRunDeductionDialog> {
  static final _fmt = NumberFormat('#,##0.00');
  static final _dFmt = DateFormat('dd/MM/yyyy');
  bool _loading = true;
  String? _error;
  List<ApRunWhtType> _types = [];
  List<ApRunAdvance> _advances = [];
  final List<_WhtRow> _whts = [];
  final Map<int, TextEditingController> _advCtrls = {};
  List<ApRunAdvance> _cns = [];
  final Map<int, TextEditingController> _cnCtrls = {};

  bool get e => widget.isEnglish;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final w in _whts) {
      w.dispose();
    }
    for (final c in _advCtrls.values) {
      c.dispose();
    }
    for (final c in _cnCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  double _num(TextEditingController c) => double.tryParse(c.text.replaceAll(',', '').trim()) ?? 0;
  static double _r2(double v) => (v * 100).round() / 100;
  String _txt(double v) => v == 0 ? '' : v.toStringAsFixed(2);

  Future<void> _load() async {
    try {
      final o = await widget.svc.fetchDeductionOptions(widget.vendorId, runId: widget.runId);
      _types = o.whtTypes;
      _advances = o.advances;
      _cns = o.creditNotes;
      for (final d in widget.current.where((d) => d.isWht)) {
        final w = _WhtRow()
          ..type = _types.where((t) => t.id == d.whtTypeId).firstOrNull
          ..amountEdited = true;
        w.base.text = _txt(d.baseAmountLc);
        w.rate.text = _txt(d.whtRate);
        w.amount.text = _txt(d.amountLc);
        _whts.add(w);
      }
      for (final a in _advances) {
        final cur = widget.current.where((d) => d.isAdvance && d.advanceId == a.id).fold(0.0, (s, d) => s + d.amountLc);
        _advCtrls[a.id] = TextEditingController(text: _txt(cur));
      }
      for (final c in _cns) {
        final cur = widget.current.where((d) => d.isCn && d.advanceId == c.id).fold(0.0, (s, d) => s + d.amountLc);
        _cnCtrls[c.id] = TextEditingController(text: _txt(cur));
      }
    } catch (err) {
      _error = '$err';
    }
    if (mounted) setState(() => _loading = false);
  }

  void _addWht() {
    final w = _WhtRow();
    w.base.text = widget.grossAmount.toStringAsFixed(2);
    setState(() => _whts.add(w));
  }

  void _recalc(_WhtRow w) {
    if (w.amountEdited) return;
    final amt = _r2(_num(w.base) * _num(w.rate) / 100);
    w.amount.text = amt == 0 ? '' : amt.toStringAsFixed(2);
  }

  double get _whtTotal => _whts.fold(0.0, (s, w) => s + _r2(_num(w.amount)));
  double get _advTotal => _advCtrls.values.fold(0.0, (s, c) => s + _r2(_num(c)));
  double get _cnTotal => _cnCtrls.values.fold(0.0, (s, c) => s + _r2(_num(c)));
  double get _net => _r2(widget.grossAmount - _whtTotal - _advTotal - _cnTotal);

  String? get _problem {
    for (final a in _advances) {
      if (_num(_advCtrls[a.id]!) > a.availableLc + 0.005) {
        return e ? '${a.docNo}: at most ${_fmt.format(a.availableLc)} can be deducted' : '${a.docNo} หักได้ไม่เกิน ${_fmt.format(a.availableLc)}';
      }
    }
    for (final c in _cns) {
      if (_num(_cnCtrls[c.id]!) > c.availableLc + 0.005) {
        return e ? '${c.docNo}: at most ${_fmt.format(c.availableLc)} can be deducted' : '${c.docNo} หักได้ไม่เกิน ${_fmt.format(c.availableLc)}';
      }
    }
    for (final w in _whts) {
      if (_num(w.amount) > 0 && w.type == null) return e ? 'Choose a withholding tax type' : 'เลือกประเภทภาษีหัก ณ ที่จ่าย';
    }
    if (_net < -0.005) return e ? 'Deductions are more than the amount to pay' : 'ยอดหักมากกว่ายอดจ่าย';
    return null;
  }

  void _ok() {
    final out = <ApPaymentRunDeduction>[
      for (final w in _whts)
        if (_num(w.amount) > 0)
          ApPaymentRunDeduction(
            vendorId: widget.vendorId,
            kind: 'WHT',
            whtTypeId: w.type?.id,
            whtType: w.type?.name,
            incomeType: w.type?.incomeType,
            whtRate: _num(w.rate),
            baseAmountLc: _r2(_num(w.base)),
            amountLc: _r2(_num(w.amount)),
          ),
      for (final a in _advances)
        if (_num(_advCtrls[a.id]!) > 0)
          ApPaymentRunDeduction(vendorId: widget.vendorId, kind: 'ADVANCE', advanceId: a.id, advanceDocNo: a.docNo, amountLc: _r2(_num(_advCtrls[a.id]!))),
      for (final c in _cns)
        if (_num(_cnCtrls[c.id]!) > 0)
          ApPaymentRunDeduction(vendorId: widget.vendorId, kind: 'CN', advanceId: c.id, advanceDocNo: c.docNo, amountLc: _r2(_num(_cnCtrls[c.id]!))),
    ];
    Navigator.pop(context, out);
  }

  InputDecoration _dec(String label) => InputDecoration(
      labelText: label, isDense: true, border: const OutlineInputBorder(), contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10));

  Widget _numField(TextEditingController c, String label, {ValueChanged<String>? onChanged}) => TextField(
        controller: c,
        textAlign: TextAlign.right,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.,]'))],
        style: const TextStyle(fontSize: 13, fontFeatures: [FontFeature.tabularFigures()]),
        decoration: _dec(label),
        onChanged: (v) {
          onChanged?.call(v);
          setState(() {});
        },
      );

  Widget _section(String title, Widget? action) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 6),
        child: Row(children: [
          Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14))),
          if (action != null) action,
        ]),
      );

  Widget _whtRowWidget(_WhtRow w) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            flex: 5,
            child: DropdownButtonFormField<int>(
              value: w.type?.id,
              isExpanded: true,
              decoration: _dec(e ? 'Type' : 'ประเภท'),
              items: [for (final t in _types) DropdownMenuItem(value: t.id, child: Text(t.label(e), overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)))],
              onChanged: (v) => setState(() {
                w.type = _types.where((t) => t.id == v).firstOrNull;
                if (w.type != null) w.rate.text = w.type!.rate.toStringAsFixed(2);
                w.amountEdited = false;
                _recalc(w);
              }),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(flex: 3, child: _numField(w.base, e ? 'Base (before VAT)' : 'ฐานภาษี (ก่อน VAT)', onChanged: (_) => _recalc(w))),
          const SizedBox(width: 8),
          Expanded(flex: 2, child: _numField(w.rate, e ? 'Rate %' : 'อัตรา %', onChanged: (_) => _recalc(w))),
          const SizedBox(width: 8),
          Expanded(flex: 3, child: _numField(w.amount, e ? 'Tax amount' : 'ยอดภาษี', onChanged: (_) => w.amountEdited = true)),
          IconButton(
            tooltip: e ? 'Remove' : 'เอาออก',
            icon: const Icon(Icons.delete_outline, size: 18, color: Colors.red),
            onPressed: () => setState(() {
              _whts.remove(w);
              w.dispose();
            }),
          ),
        ]),
      );

  Widget _totalRow(String label, double v, {bool bold = false, Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Expanded(child: Text(label, style: TextStyle(fontWeight: bold ? FontWeight.bold : FontWeight.normal))),
          Text(_fmt.format(v),
              style: TextStyle(fontWeight: bold ? FontWeight.bold : FontWeight.normal, color: color, fontFeatures: const [FontFeature.tabularFigures()])),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final problem = _loading ? null : _problem;
    return AlertDialog(
      title: Text('${e ? 'Deductions' : 'การหัก'} · ${widget.vendorLabel}', style: const TextStyle(fontSize: 16)),
      content: SizedBox(
        width: 720,
        child: _loading
            ? const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()))
            : _error != null
                ? Text(_error!, style: const TextStyle(color: Colors.red))
                : SingleChildScrollView(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                      _section(e ? 'Withholding tax' : 'ภาษีหัก ณ ที่จ่าย',
                          TextButton.icon(onPressed: _addWht, icon: const Icon(Icons.add, size: 18), label: Text(e ? 'Add' : 'เพิ่ม'))),
                      if (_whts.isEmpty)
                        Text(e ? 'No withholding tax' : 'ไม่มีภาษีหัก ณ ที่จ่าย', style: const TextStyle(fontSize: 12.5, color: Colors.black54)),
                      for (final w in _whts) _whtRowWidget(w),
                      if (_whts.isNotEmpty)
                        Text(
                            e
                                ? 'The base defaults to the amount paid; change it to the amount before VAT when the bills include VAT.'
                                : 'ฐานภาษีตั้งต้นเท่ายอดจ่าย ถ้าใบตั้งหนี้มี VAT ให้แก้เป็นยอดก่อน VAT',
                            style: const TextStyle(fontSize: 12, color: Colors.black54)),
                      _section(e ? 'Deposit deduction' : 'หักเงินมัดจำจ่าย', null),
                      if (_advances.isEmpty)
                        Text(e ? 'This vendor has no open deposit' : 'ผู้ขายรายนี้ไม่มีเงินมัดจำคงเหลือ',
                            style: const TextStyle(fontSize: 12.5, color: Colors.black54)),
                      for (final a in _advances)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(children: [
                            Expanded(
                              flex: 6,
                              child: Text(
                                  '${a.docNo}  ${a.docDate == null ? '' : _dFmt.format(a.docDate!)}'
                                  '${(a.refPoDocNo ?? '').isEmpty ? '' : '  PO ${a.refPoDocNo}'}\n'
                                  '${e ? 'Available' : 'หักได้'} ${_fmt.format(a.availableLc)}',
                                  style: const TextStyle(fontSize: 13)),
                            ),
                            const SizedBox(width: 8),
                            Expanded(flex: 3, child: _numField(_advCtrls[a.id]!, e ? 'Deduct' : 'ยอดหัก')),
                            TextButton(
                              onPressed: () => setState(() {
                                final room = _r2(_net + _num(_advCtrls[a.id]!));
                                final v = room < a.availableLc ? room : a.availableLc;
                                _advCtrls[a.id]!.text = v > 0 ? v.toStringAsFixed(2) : '';
                              }),
                              child: Text(e ? 'Max' : 'หักเต็ม'),
                            ),
                          ]),
                        ),
                      _section(e ? 'Credit note deduction' : 'หักใบลดหนี้', null),
                      if (_cns.isEmpty)
                        Text(e ? 'This vendor has no open credit note' : 'ผู้ขายรายนี้ไม่มีใบลดหนี้คงเหลือ',
                            style: const TextStyle(fontSize: 12.5, color: Colors.black54)),
                      for (final c in _cns)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(children: [
                            Expanded(
                              flex: 6,
                              child: Text(
                                  '${c.docNo}  ${c.docDate == null ? '' : _dFmt.format(c.docDate!)}'
                                  '${(c.refPoDocNo ?? '').isEmpty ? '' : '  ${e ? 'Ref' : 'อ้างอิง'} ${c.refPoDocNo}'}\n'
                                  '${e ? 'Available' : 'หักได้'} ${_fmt.format(c.availableLc)}',
                                  style: const TextStyle(fontSize: 13)),
                            ),
                            const SizedBox(width: 8),
                            Expanded(flex: 3, child: _numField(_cnCtrls[c.id]!, e ? 'Deduct' : 'ยอดหัก')),
                            TextButton(
                              onPressed: () => setState(() {
                                final room = _r2(_net + _num(_cnCtrls[c.id]!));
                                final v = room < c.availableLc ? room : c.availableLc;
                                _cnCtrls[c.id]!.text = v > 0 ? v.toStringAsFixed(2) : '';
                              }),
                              child: Text(e ? 'Max' : 'หักเต็ม'),
                            ),
                          ]),
                        ),
                      const Divider(height: 24),
                      _totalRow(e ? 'Amount to pay (bills)' : 'ยอดจ่ายใบตั้งหนี้', widget.grossAmount),
                      _totalRow(e ? 'Less withholding tax' : 'หัก ภาษี ณ ที่จ่าย', -_whtTotal),
                      _totalRow(e ? 'Less deposit' : 'หัก เงินมัดจำ', -_advTotal),
                      _totalRow(e ? 'Less credit notes' : 'หัก ใบลดหนี้', -_cnTotal),
                      _totalRow(e ? 'Net payment' : 'ยอดจ่ายสุทธิ', _net, bold: true, color: _net < 0 ? Colors.red : null),
                      if (problem != null) ...[
                        const SizedBox(height: 8),
                        Text(problem, style: const TextStyle(color: Colors.red, fontSize: 12.5)),
                      ],
                    ]),
                  ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(e ? 'Cancel' : 'ยกเลิก')),
        ElevatedButton(onPressed: _loading || _error != null || problem != null ? null : _ok, child: Text(e ? 'OK' : 'ตกลง')),
      ],
    );
  }
}

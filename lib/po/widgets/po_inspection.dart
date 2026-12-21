// lib/po/widgets/po_inspection.dart — ผลการตรวจรับสินค้า (user 2026-12-21 รายงานวิเคราะห์การจัดซื้อ ระยะ 3 ขั้นที่ 3)
//   ใช้ในหน้าเอกสาร IM (ใบรับสินค้าจากผู้ขาย '10'/'11'/'12'/'14') และรายงานผลการตรวจรับ
//   ผลของเอกสาร: ยังไม่ตรวจ (null) · ผ่าน · ผ่านบางส่วน · ไม่ผ่าน — มีจำนวนไม่ผ่านแต่เลือก "ผ่าน"/ว่าง → ผ่านบางส่วน (backend utils/poInspection.js)
//   จำนวนไม่ผ่าน = ของที่ปฏิเสธไม่รับ (ไม่เข้าสต็อก) ต่อบรรทัด + เหตุผล (ตารางเหตุผลการส่งคืนสินค้า) — จำนวนรับของบรรทัดคือของที่ผ่านแล้ว
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../../so/widgets/so_return_reason.dart';

const inspectionResults = ['pass', 'partial', 'fail'];

String inspectionResultName(String? r, bool e) => switch (r) {
      'pass' => e ? 'Passed' : 'ผ่าน',
      'partial' => e ? 'Partly rejected' : 'ผ่านบางส่วน',
      'fail' => e ? 'Failed' : 'ไม่ผ่าน',
      _ => e ? 'Not inspected' : 'ยังไม่ได้ตรวจ',
    };

Color inspectionResultColor(String? r) => switch (r) {
      'pass' => const Color(0xFF1B6E3A),
      'partial' => const Color(0xFFB45309),
      'fail' => const Color(0xFFC62828),
      _ => const Color(0xFF6B7785),
    };

/// บรรทัดในกล่องตรวจรับ — rejected/reasonId แก้ในกล่อง
class InspectionLine {
  final int? id;
  final String label;
  final String uom;
  final double qty; // จำนวนที่รับเข้า (หน่วยของบรรทัด)
  double rejected;
  int? reasonId;
  InspectionLine({this.id, required this.label, required this.uom, required this.qty, this.rejected = 0, this.reasonId});
}

class InspectionEdit {
  final String? result;
  final String note;
  final String by;
  final DateTime? date;
  final List<InspectionLine> lines;
  const InspectionEdit(this.result, this.note, this.by, this.date, this.lines);

  /// ผลที่ระบบจะบันทึกจริง (มีจำนวนไม่ผ่าน → อย่างน้อยผ่านบางส่วน)
  static String? effective(String? r, List<InspectionLine> lines) {
    final anyRej = lines.any((l) => l.rejected > 0);
    return anyRej && (r == null || r == 'pass') ? 'partial' : r;
  }

  Map<String, dynamic> toJson() => {
        'inspection_result': result,
        'inspection_note': note.trim(),
        'inspected_by': by.trim(),
        if (date != null) 'inspected_date': DateFormat('yyyy-MM-dd').format(date!),
        'lines': [for (final l in lines) if (l.id != null) {'id': l.id, 'rejected_qty': l.rejected, 'reject_reason_id': l.rejected > 0 ? l.reasonId : null}],
      };
}

/// กล่องบันทึกผลตรวจรับ — คืน null เมื่อยกเลิก
Future<InspectionEdit?> showInspectionDialog(
  BuildContext context, {
  required bool isEnglish,
  required String? result,
  required String note,
  required String by,
  required DateTime? date,
  required DateTime docDate,
  required List<InspectionLine> lines,
  required bool editable,
  String? hint,
}) {
  final e = isEnglish;
  final ls = [for (final l in lines) InspectionLine(id: l.id, label: l.label, uom: l.uom, qty: l.qty, rejected: l.rejected, reasonId: l.reasonId)];
  final noteCtrl = TextEditingController(text: note);
  final byCtrl = TextEditingController(text: by);
  final qtyCtrls = [for (final l in ls) TextEditingController(text: l.rejected > 0 ? _fmt(l.rejected) : '')];
  String? res = result;
  DateTime? dt = date;
  String? err;
  final dateFmt = DateFormat('dd/MM/yyyy');
  const dec = InputDecoration(border: OutlineInputBorder(), isDense: true);

  return showDialog<InspectionEdit>(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
      final eff = InspectionEdit.effective(res, ls);
      return AlertDialog(
        title: Text(e ? 'Receiving inspection' : 'ผลการตรวจรับสินค้า'),
        content: SizedBox(
          width: 760,
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              if (hint != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(hint, style: TextStyle(fontSize: 12.5, color: Colors.grey.shade700))),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final r in [null, ...inspectionResults])
                  ChoiceChip(
                    label: Text(inspectionResultName(r, e)),
                    selected: res == r,
                    selectedColor: inspectionResultColor(r).withOpacity(0.18),
                    onSelected: !editable ? null : (_) => setS(() => res = r),
                  ),
              ]),
              if (eff != res)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(e ? 'Some quantity is rejected, so this will be saved as "Partly rejected"' : 'มีจำนวนที่ไม่ผ่าน ระบบจะบันทึกเป็น "ผ่านบางส่วน"',
                      style: TextStyle(fontSize: 12.5, color: inspectionResultColor('partial'))),
                ),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                  flex: 3,
                  child: TextField(controller: byCtrl, readOnly: !editable, inputFormatters: [LengthLimitingTextInputFormatter(100)],
                      decoration: dec.copyWith(labelText: e ? 'Inspected by (blank = you)' : 'ผู้ตรวจรับ (ว่าง = ผู้บันทึก)')),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: InkWell(
                    onTap: !editable
                        ? null
                        : () async {
                            final p = await showDatePicker(context: ctx, initialDate: dt ?? docDate, firstDate: DateTime(2000), lastDate: DateTime(2100));
                            if (p != null) setS(() => dt = p);
                          },
                    child: InputDecorator(
                      decoration: dec.copyWith(labelText: e ? 'Inspection date' : 'วันที่ตรวจ', suffixIcon: const Icon(Icons.calendar_today, size: 16)),
                      child: Text(dateFmt.format(dt ?? docDate)),
                    ),
                  ),
                ),
              ]),
              const SizedBox(height: 8),
              TextField(controller: noteCtrl, readOnly: !editable, maxLines: 2, inputFormatters: [LengthLimitingTextInputFormatter(1000)],
                  decoration: dec.copyWith(labelText: e ? 'Inspection note' : 'บันทึกการตรวจ')),
              const SizedBox(height: 14),
              Text(e ? 'Rejected quantity (refused, not received into stock)' : 'จำนวนที่ไม่ผ่าน (ปฏิเสธไม่รับ ไม่เข้าสต็อก)',
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              Padding(
                padding: const EdgeInsets.only(top: 2, bottom: 6),
                child: Text(
                    e
                        ? 'The line quantity is what passed and was received. Goods found faulty after receiving go back on a return-to-vendor document.'
                        : 'จำนวนรับของบรรทัดคือของที่ผ่านและรับเข้าแล้ว ของที่รับเข้าแล้วค่อยพบปัญหา ให้ทำใบส่งคืนสินค้าผู้ขาย',
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
              ),
              for (var i = 0; i < ls.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(children: [
                    Expanded(
                      flex: 5,
                      child: Text('${ls[i].label}\n${e ? 'received' : 'รับเข้า'} ${_fmt(ls[i].qty)} ${ls[i].uom}',
                          style: const TextStyle(fontSize: 13), maxLines: 2, overflow: TextOverflow.ellipsis),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 120,
                      child: TextField(
                        controller: qtyCtrls[i],
                        readOnly: !editable,
                        textAlign: TextAlign.right,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                        decoration: dec.copyWith(labelText: '${e ? 'Rejected' : 'ไม่ผ่าน'} ${ls[i].uom}'),
                        onChanged: (v) => setS(() {
                          ls[i].rejected = double.tryParse(v.replaceAll(',', '')) ?? 0;
                          err = null;
                        }),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 4,
                      child: ReturnReasonField(
                        key: ValueKey('insp_reason_$i'),
                        kind: SoReasonKind.poRet,
                        value: ls[i].reasonId,
                        editable: editable && ls[i].rejected > 0,
                        isEnglish: e,
                        decoration: dec.copyWith(labelText: ls[i].rejected > 0 ? (e ? 'Reason *' : 'เหตุผล *') : (e ? 'Reason' : 'เหตุผล')),
                        onChanged: (v) => setS(() {
                          ls[i].reasonId = v;
                          err = null;
                        }),
                      ),
                    ),
                  ]),
                ),
              if (ls.isEmpty) Text(e ? 'No stock lines' : 'ไม่มีรายการสินค้า', style: TextStyle(color: Colors.grey.shade600)),
              if (err != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(err!, style: const TextStyle(color: Colors.red))),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(editable ? (e ? 'Cancel' : 'ยกเลิก') : (e ? 'Close' : 'ปิด'))),
          if (editable)
            FilledButton(
              onPressed: () {
                if (ls.any((l) => l.rejected > 0 && l.reasonId == null)) {
                  setS(() => err = e ? 'Choose a reason for every rejected line' : 'กรุณาเลือกเหตุผลของรายการที่มีจำนวนไม่ผ่าน');
                  return;
                }
                for (final l in ls) {
                  if (l.rejected <= 0) l.reasonId = null;
                }
                Navigator.pop(ctx, InspectionEdit(InspectionEdit.effective(res, ls), noteCtrl.text, byCtrl.text, res == null && !ls.any((l) => l.rejected > 0) ? null : dt, ls));
              },
              child: Text(e ? 'OK' : 'ตกลง'),
            ),
        ],
      );
    }),
  ).whenComplete(() {
    noteCtrl.dispose();
    byCtrl.dispose();
    for (final c in qtyCtrls) {
      c.dispose();
    }
  });
}

String _fmt(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(4).replaceFirst(RegExp(r'0+$'), '');

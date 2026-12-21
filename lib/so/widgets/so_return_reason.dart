// lib/so/widgets/so_return_reason.dart — รหัสเหตุผลฝั่งขาย (user 2026-12-19/20 รายงานวิเคราะห์การขาย ระยะ 3)
//   SoReasonKind.ret  เหตุผลการคืนสินค้า/ลดหนี้ — ใบรับคืน/ลดหนี้ IM '35'/'40', ใบลดหนี้ AR '50'/'55', รายงานการคืนสินค้า
//                     backend: /so/return_reason (utils/returnReason.js)
//   SoReasonKind.lost เหตุผลที่ไม่ได้งาน — ปิดใบเสนอราคาที่ยังสั่งไม่ครบ (ทีละใบ/ปิดหลายใบ), รายงานสถานะใบเสนอราคา
//                     backend: /so/lost_reason (utils/lostReason.js)
//   ไฟล์นี้อ่านอย่างเดียว — เพิ่ม/แก้/ลบอยู่ใน so_return_reason_screen.dart (ตารางสิทธิ์ผูกกับเมนูของแต่ละชนิด)
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:anan/config/api_http.dart' as http;
import '../../config/app_config.dart';
import '../../sa/services/sa_auth_service.dart';

const returnReasonCategories = ['quality', 'delivery', 'price', 'customer', 'other'];
const lostReasonCategories = ['price', 'competitor', 'timing', 'product', 'customer', 'other'];
const poReturnReasonCategories = ['quality', 'delivery', 'price', 'order', 'other'];

/// IM sys_doc_type ที่มีเหตุผลการส่งคืนให้ผู้ขาย (ส่งคืน '15' / ลดหนี้จากผู้ขาย '20')
const imPoReturnReasonTypes = {'15', '20'};

/// AP sys_doc_type ที่มีเหตุผลการส่งคืน/ลดหนี้ ('30' ลดหนี้, '55' ลดหนี้อ้างอิงใบตั้งหนี้)
const apReturnReasonTypes = {'30', '55'};

/// IM sys_doc_type ที่มีเหตุผลการคืน
const imReturnReasonTypes = {'35', '40'};

/// AR sys_doc_type ที่มีเหตุผลการคืน
const arReturnReasonTypes = {'50', '55'};

String returnReasonCategoryName(String? c, bool e) => switch (c) {
      'quality' => e ? 'Quality / damage' : 'สินค้าชำรุด / คุณภาพ',
      'delivery' => e ? 'Delivery' : 'การจัดส่ง',
      'price' => e ? 'Price / document' : 'ราคา / เอกสาร',
      'customer' => e ? 'Customer' : 'ลูกค้า',
      'other' => e ? 'Other' : 'อื่น ๆ',
      _ => e ? '(not specified)' : '(ไม่ระบุ)',
    };

String poReturnReasonCategoryName(String? c, bool e) => switch (c) {
      'quality' => e ? 'Quality / inspection' : 'คุณภาพ / ตรวจรับ',
      'delivery' => e ? 'Vendor delivery' : 'การส่งของของผู้ขาย',
      'price' => e ? 'Price / document / discount' : 'ราคา / เอกสาร / ส่วนลด',
      'order' => e ? 'Our ordering' : 'การสั่งซื้อของเรา',
      'other' => e ? 'Other' : 'อื่น ๆ',
      _ => e ? '(not specified)' : '(ไม่ระบุ)',
    };

String lostReasonCategoryName(String? c, bool e) => switch (c) {
      'price' => e ? 'Price / terms' : 'ราคา / เงื่อนไข',
      'competitor' => e ? 'Competitor' : 'คู่แข่ง',
      'timing' => e ? 'Timing' : 'ระยะเวลา',
      'product' => e ? 'Product / spec' : 'สินค้า / สเปก',
      'customer' => e ? 'Customer' : 'ลูกค้า',
      'other' => e ? 'Other' : 'อื่น ๆ',
      _ => e ? '(not specified)' : '(ไม่ระบุ)',
    };

/// ชนิดของรหัสเหตุผล — url ประกอบจาก AppConfig (ไม่เขียน path เป็นสตริงลอย ๆ
/// เพื่อไม่ให้ตัวสร้างตารางสิทธิ์ผูกเส้นเพิ่ม/แก้/ลบกับทุกหน้าที่ import ไฟล์นี้)
class SoReasonKind {
  final String url;
  final List<String> categories;
  final String Function(String?, bool) categoryName;
  const SoReasonKind._(this.url, this.categories, this.categoryName);
  static const ret = SoReasonKind._('${AppConfig.apiSo}/return_reason', returnReasonCategories, returnReasonCategoryName);
  static const lost = SoReasonKind._('${AppConfig.apiSo}/lost_reason', lostReasonCategories, lostReasonCategoryName);
  // เหตุผลการส่งคืนสินค้า/ลดหนี้ฝั่งซื้อ — IM '15'/'20', AP '30'/'55' (backend utils/poReturnReason.js)
  static const poRet = SoReasonKind._('${AppConfig.apiPo}/return_reason', poReturnReasonCategories, poReturnReasonCategoryName);
  bool get isLost => identical(this, lost);
  bool get isPoRet => identical(this, poRet);
}

class ReturnReason {
  final int? id;
  final String code, nameTh, nameEn, category;
  final String? description;
  final int sortOrder;
  final bool isActive;
  final int imDocs, arDocs, quoteDocs;
  final double lostValue;
  ReturnReason({this.id, required this.code, required this.nameTh, this.nameEn = '', this.category = 'other', this.description, this.sortOrder = 0, this.isActive = true, this.imDocs = 0, this.arDocs = 0, this.quoteDocs = 0, this.lostValue = 0});

  factory ReturnReason.fromJson(Map<String, dynamic> j) => ReturnReason(
        id: (j['id'] as num?)?.toInt(),
        code: '${j['reason_code'] ?? ''}',
        nameTh: '${j['reason_name_thai'] ?? ''}',
        nameEn: '${j['reason_name_eng'] ?? ''}',
        category: '${j['category'] ?? 'other'}',
        description: j['description']?.toString(),
        sortOrder: (j['sort_order'] as num?)?.toInt() ?? 0,
        isActive: j['is_active'] != false,
        imDocs: (j['im_docs'] as num?)?.toInt() ?? 0,
        arDocs: (j['ar_docs'] as num?)?.toInt() ?? 0,
        quoteDocs: (j['quote_docs'] as num?)?.toInt() ?? 0,
        lostValue: (j['lost_value_lc'] as num?)?.toDouble() ?? 0,
      );

  Map<String, dynamic> toJson() => {
        'reason_code': code,
        'reason_name_thai': nameTh,
        'reason_name_eng': nameEn,
        'category': category,
        'description': description,
        'sort_order': sortOrder,
        'is_active': isActive,
      };

  String name(bool e) => e && nameEn.isNotEmpty ? nameEn : nameTh;
  String label(bool e) => '$code  ${name(e)}';
  int get docs => imDocs + arDocs + quoteDocs;
}

class ReturnReasonService {
  final SoReasonKind kind;
  ReturnReasonService([this.kind = SoReasonKind.ret]);
  static final Map<String, List<ReturnReason>> _cache = {};

  String _err(http.Response r) {
    try {
      final j = jsonDecode(r.body);
      return '${j['message'] ?? j['error'] ?? r.body}';
    } catch (_) {
      return r.body;
    }
  }

  Future<List<ReturnReason>> fetchAll() async {
    final h = await AuthService().getAuthHeader();
    final r = await http.get(Uri.parse(kind.url), headers: h);
    if (r.statusCode != 200) throw Exception(_err(r));
    final list = [for (final x in jsonDecode(r.body) as List) ReturnReason.fromJson(Map<String, dynamic>.from(x as Map))];
    _cache[kind.url] = list;
    return list;
  }

  /// รายการสำหรับเลือกในเอกสาร (จำไว้ทั้งแอป — เมนูเหตุผลล้างเมื่อบันทึก)
  Future<List<ReturnReason>> cached() async => _cache[kind.url] ?? await fetchAll();

  /// ล้างรายการที่จำไว้ (หลังเพิ่ม/แก้/ลบในเมนูเหตุผล)
  static void clearCache() => _cache.clear();

  String err(http.Response r) => _err(r);
}

/// ช่องเลือกเหตุผลในหัวเอกสาร — แสดงเฉพาะที่ใช้งานอยู่ + ตัวที่เลือกไว้แล้ว (แม้ปิดใช้งานภายหลัง)
class ReturnReasonField extends StatefulWidget {
  final int? value;
  final bool editable;
  final bool isEnglish;
  final InputDecoration decoration;
  final ValueChanged<int?> onChanged;
  final SoReasonKind kind;
  const ReturnReasonField({super.key, required this.value, required this.editable, required this.isEnglish, required this.decoration, required this.onChanged, this.kind = SoReasonKind.ret});

  @override
  State<ReturnReasonField> createState() => _ReturnReasonFieldState();
}

class _ReturnReasonFieldState extends State<ReturnReasonField> {
  List<ReturnReason> _all = [];

  @override
  void initState() {
    super.initState();
    ReturnReasonService(widget.kind).cached().then((l) {
      if (mounted) setState(() => _all = l);
    }).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.isEnglish;
    final items = [for (final r in _all) if (r.isActive || r.id == widget.value) r];
    final v = items.any((r) => r.id == widget.value) ? widget.value : null;
    return DropdownButtonFormField<int>(
      value: v,
      isExpanded: true,
      isDense: true,
      decoration: widget.decoration,
      items: [
        for (final r in items)
          DropdownMenuItem(value: r.id, child: Text(r.label(e) + (r.isActive ? '' : (e ? ' (inactive)' : ' (หยุดใช้)')), overflow: TextOverflow.ellipsis)),
      ],
      onChanged: widget.editable ? widget.onChanged : null,
    );
  }
}

/// ผลจากกล่องเลือกเหตุผลที่ไม่ได้งาน
class LostReasonPick {
  final int id;
  final String note;
  const LostReasonPick(this.id, this.note);
}

/// กล่องปิดใบเสนอราคาที่ยังสั่งไม่ครบ: เลือกเหตุผลที่ไม่ได้งาน (บังคับ) + หมายเหตุ (ไม่บังคับ)
/// ใช้ในหน้าใบเสนอราคา (ปิดทีละใบ) และหน้าปิดเอกสารหลายใบ
Future<LostReasonPick?> showLostReasonDialog(
  BuildContext context, {
  required bool isEnglish,
  required String title,
  required String message,
  required String confirmLabel,
  Color confirmColor = Colors.red,
}) async {
  final e = isEnglish;
  final noteCtrl = TextEditingController();
  int? id;
  final pick = await showDialog<LostReasonPick>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 460,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(message, style: const TextStyle(fontSize: 13)),
            const SizedBox(height: 12),
            ReturnReasonField(
              kind: SoReasonKind.lost,
              value: id,
              editable: true,
              isEnglish: e,
              decoration: InputDecoration(labelText: e ? 'Lost reason *' : 'เหตุผลที่ไม่ได้งาน *', border: const OutlineInputBorder()),
              onChanged: (v) => setD(() => id = v),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: noteCtrl,
              maxLength: 400,
              maxLines: 2,
              decoration: InputDecoration(labelText: e ? 'Note (optional)' : 'หมายเหตุ (ไม่บังคับ)', border: const OutlineInputBorder()),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(e ? 'Cancel' : 'ยกเลิก')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: confirmColor, foregroundColor: Colors.white),
            onPressed: id == null ? null : () => Navigator.pop(ctx, LostReasonPick(id!, noteCtrl.text.trim())),
            child: Text(confirmLabel),
          ),
        ],
      ),
    ),
  );
  noteCtrl.dispose();
  return pick;
}

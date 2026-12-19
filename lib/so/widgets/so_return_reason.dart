// lib/so/widgets/so_return_reason.dart — เหตุผลการคืนสินค้า/ลดหนี้ฝั่งขาย (user 2026-12-19 รายงานวิเคราะห์การขาย ระยะ 3)
//   ใช้ในใบรับคืน/ลดหนี้ IM '35'/'40', ใบลดหนี้ AR '50'/'55', เมนูเหตุผลการคืน และรายงานการคืนสินค้า
//   backend: GET/POST/PUT/DELETE /so/return_reason (utils/returnReason.js)
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:anan/config/api_http.dart' as http;
import '../../config/app_config.dart';
import '../../sa/services/sa_auth_service.dart';

const returnReasonCategories = ['quality', 'delivery', 'price', 'customer', 'other'];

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

class ReturnReason {
  final int? id;
  final String code, nameTh, nameEn, category;
  final String? description;
  final int sortOrder;
  final bool isActive;
  final int imDocs, arDocs;
  ReturnReason({this.id, required this.code, required this.nameTh, this.nameEn = '', this.category = 'other', this.description, this.sortOrder = 0, this.isActive = true, this.imDocs = 0, this.arDocs = 0});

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
  int get docs => imDocs + arDocs;
}

class ReturnReasonService {
  static List<ReturnReason>? _cache;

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
    final r = await http.get(Uri.parse('${AppConfig.apiSo}/return_reason'), headers: h);
    if (r.statusCode != 200) throw Exception(_err(r));
    final list = [for (final x in jsonDecode(r.body) as List) ReturnReason.fromJson(Map<String, dynamic>.from(x as Map))];
    _cache = list;
    return list;
  }

  /// รายการสำหรับเลือกในเอกสาร (จำไว้ทั้งแอป — เมนูเหตุผลการคืนล้างเมื่อบันทึก)
  Future<List<ReturnReason>> cached() async => _cache ?? await fetchAll();

  /// ล้างรายการที่จำไว้ (หลังเพิ่ม/แก้/ลบในเมนูเหตุผลการคืน)
  static void clearCache() => _cache = null;

  String err(http.Response r) => _err(r);
}

/// ช่องเลือกเหตุผลในหัวเอกสาร — แสดงเฉพาะที่ใช้งานอยู่ + ตัวที่เลือกไว้แล้ว (แม้ปิดใช้งานภายหลัง)
class ReturnReasonField extends StatefulWidget {
  final int? value;
  final bool editable;
  final bool isEnglish;
  final InputDecoration decoration;
  final ValueChanged<int?> onChanged;
  const ReturnReasonField({super.key, required this.value, required this.editable, required this.isEnglish, required this.decoration, required this.onChanged});

  @override
  State<ReturnReasonField> createState() => _ReturnReasonFieldState();
}

class _ReturnReasonFieldState extends State<ReturnReasonField> {
  List<ReturnReason> _all = [];

  @override
  void initState() {
    super.initState();
    ReturnReasonService().cached().then((l) {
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

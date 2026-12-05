// lib/sa/help/sa_help_content.dart — เนื้อหาคู่มือหน้าจอ (ปุ่ม ? บน AppBar)
// user 2026-12-05 (project_lot_serial_help_design ข้อ 7ก/8ค/9ก): เนื้อหาหลักอยู่ในแอป assets/help/<module>.json
// key = target_path ของเมนู (ชื่อเดียวกับ Menu._staticWidgetBuilders) — หลายเมนูใช้หน้าจอเดียวกันได้ด้วย "sameAs"
//
// รูปแบบต่อหน้าจอ:
// "ImItemScreen": {
//   "overview": {"th": "...", "en": "..."},
//   "fields":   [{"th": "รหัสสินค้า", "en": "Item code", "req": true, "alt": ["..."], "d": {"th": "...", "en": "..."}}],
//   "steps":    {"th": "1. ...\n2. ...", "en": "..."},
//   "gl":       {"th": "...", "en": "..."},          (ไม่มี = ไม่แสดงแท็บผลทางบัญชี)
//   "related":  ["ImItemCategoryScreen", ...]
// }
// ข้อความ: บรรทัด "## " = หัวข้อย่อย, "- " = จุด, "1. " = ลำดับ, บรรทัดว่าง = ขึ้นย่อหน้า
import 'dart:convert';

import 'package:flutter/services.dart';

class HelpText {
  final String th, en;
  const HelpText(this.th, this.en);
  String of(bool isEnglish) => isEnglish && en.trim().isNotEmpty ? en : th;
  bool get isEmpty => th.trim().isEmpty && en.trim().isEmpty;

  static HelpText parse(dynamic v) {
    if (v is Map) return HelpText('${v['th'] ?? ''}', '${v['en'] ?? ''}');
    if (v is String) return HelpText(v, v);
    return const HelpText('', '');
  }
}

class HelpField {
  final HelpText label;
  final HelpText desc;
  final bool required;
  final List<String> alt; // ป้ายอื่นของช่องเดียวกัน (ใช้จับคู่ช่องที่กำลังกรอก)
  const HelpField(this.label, this.desc, this.required, this.alt);

  /// ป้ายทุกแบบในรูปที่เทียบกันได้ (ตัด * และช่องว่าง ตัวพิมพ์เล็ก)
  Iterable<String> get keys => [label.th, label.en, ...alt].where((s) => s.trim().isNotEmpty).map(HelpContent.normLabel);
}

class ScreenHelp {
  final HelpText overview;
  final List<HelpField> fields;
  final HelpText steps;
  final HelpText gl;
  final List<String> related;
  const ScreenHelp({required this.overview, required this.fields, required this.steps, required this.gl, required this.related});

  static ScreenHelp parse(Map<String, dynamic> m) => ScreenHelp(
        overview: HelpText.parse(m['overview']),
        fields: [
          for (final f in (m['fields'] as List? ?? const []))
            if (f is Map)
              HelpField(HelpText('${f['th'] ?? ''}', '${f['en'] ?? ''}'), HelpText.parse(f['d']), f['req'] == true,
                  [for (final a in (f['alt'] as List? ?? const [])) '$a']),
        ],
        steps: HelpText.parse(m['steps']),
        gl: HelpText.parse(m['gl']),
        related: [for (final r in (m['related'] as List? ?? const [])) '$r'],
      );
}

class HelpContent {
  static Map<String, ScreenHelp>? _all;
  static Future<Map<String, ScreenHelp>>? _loading;

  static String normLabel(String s) => s.replaceAll('*', '').replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase();

  /// โหลดทุกไฟล์ใน assets/help/ ครั้งเดียว
  static Future<Map<String, ScreenHelp>> _load() async {
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    final files = manifest.listAssets().where((a) => a.startsWith('assets/help/') && a.endsWith('.json')).toList()..sort();
    final raw = <String, dynamic>{};
    for (final f in files) {
      try {
        final j = jsonDecode(await rootBundle.loadString(f));
        if (j is Map) raw.addAll(j.cast<String, dynamic>());
      } catch (_) {
        // ไฟล์คู่มือเสีย ไม่ให้แอปพัง — หน้าจอนั้นจะขึ้น "ยังไม่มีคู่มือ"
      }
    }
    final out = <String, ScreenHelp>{};
    for (final e in raw.entries) {
      var v = e.value;
      // "sameAs": ใช้คู่มือของหน้าจออื่น (เช่น เมนูพิมพ์ฟอร์มหลายเมนูใช้หน้าจอเดียวกัน)
      for (var i = 0; i < 3 && v is Map && v['sameAs'] is String; i++) {
        v = raw[v['sameAs']];
      }
      if (v is Map) out[e.key] = ScreenHelp.parse(v.cast<String, dynamic>());
    }
    return _all = out;
  }

  static Future<ScreenHelp?> of(String targetPath) async {
    final all = _all ?? await (_loading ??= _load());
    return all[targetPath];
  }
}

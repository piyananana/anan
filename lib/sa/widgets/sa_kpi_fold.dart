// lib/sa/widgets/sa_kpi_fold.dart — ย่อ/ขยายการ์ดตัวเลขสรุปบนสุดของ panel รายละเอียด (user 2026-12-08)
//   ขยาย = การ์ดเดิม + ปุ่มย่อมุมขวา / ย่อ = บรรทัดเดียว "ชื่อ ค่า · ชื่อ ค่า" (กดเพื่อขยาย)
//   จำสถานะต่อหน้าจอ (target_path ของเมนู) ต่อเครื่อง ใน SharedPreferences kpi_fold_<target>
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../im/widgets/im_master_kit.dart';
import '../services/sa_language_provider.dart';
import '../utils/sa_menu_scope.dart';
import '../utils/sa_menu_theme.dart';

class KpiFold extends StatefulWidget {
  final List<ImKpi> tiles;
  final Widget expanded;
  const KpiFold({super.key, required this.tiles, required this.expanded});

  @override
  State<KpiFold> createState() => _KpiFoldState();
}

class _KpiFoldState extends State<KpiFold> {
  // ค่าที่อ่าน/ตั้งแล้วในรอบนี้ — ทุกการ์ดในหน้าจอเดียวกันใช้ค่าเดียวกัน
  static final Map<String, ValueNotifier<bool>> _state = {};
  static SharedPreferences? _prefs;

  String _key(BuildContext context) {
    final t = MenuScope.of(context)?.targetPath ?? '';
    return 'kpi_fold_${t.isEmpty ? '_' : t}';
  }

  ValueNotifier<bool> _notifier(String key) {
    final hit = _state[key];
    if (hit != null) return hit;
    final n = ValueNotifier<bool>(_prefs?.getBool(key) ?? false);
    _state[key] = n;
    if (_prefs == null) {
      SharedPreferences.getInstance().then((p) {
        _prefs = p;
        final v = p.getBool(key);
        if (v != null) n.value = v;
      }).catchError((_) {});
    }
    return n;
  }

  void _set(String key, bool v) {
    _notifier(key).value = v;
    SharedPreferences.getInstance().then((p) => p.setBool(key, v)).catchError((_) => false);
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    final key = _key(context);
    return ValueListenableBuilder<bool>(
      valueListenable: _notifier(key),
      builder: (context, collapsed, _) => collapsed ? _collapsed(context, e, () => _set(key, false)) : _expanded(e, () => _set(key, true)),
    );
  }

  Widget _expanded(bool e, VoidCallback onCollapse) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: widget.expanded),
        SizedBox(
          width: 26,
          child: IconButton(
            icon: const Icon(Icons.expand_less, size: 18, color: ImKit.ink2),
            tooltip: e ? 'Collapse summary' : 'ย่อตัวเลขสรุป',
            padding: EdgeInsets.zero,
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints.tightFor(width: 26, height: 26),
            onPressed: onCollapse,
          ),
        ),
      ]);

  Widget _collapsed(BuildContext context, bool e, VoidCallback onExpand) {
    final th = ScreenTheme.of(context);
    final spans = <InlineSpan>[];
    for (final k in widget.tiles) {
      if (spans.isNotEmpty) spans.add(const TextSpan(text: '   ·   ', style: TextStyle(color: ImKit.ink3)));
      spans.add(TextSpan(text: '${k.label} ', style: const TextStyle(color: ImKit.ink2)));
      spans.add(TextSpan(
          text: k.value,
          style: TextStyle(fontWeight: FontWeight.bold, color: k.warn ? ImKit.red : th.ink, fontFeatures: const [FontFeature.tabularFigures()])));
    }
    return Tooltip(
      message: e ? 'Expand summary' : 'ขยายตัวเลขสรุป',
      waitDuration: const Duration(milliseconds: 600),
      child: InkWell(
        onTap: onExpand,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 5, 2, 5),
          decoration: BoxDecoration(color: th.soft, borderRadius: BorderRadius.circular(8)),
          child: Row(children: [
            Expanded(
              child: Text.rich(TextSpan(children: spans), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5)),
            ),
            const SizedBox(width: 6),
            Text(e ? 'Expand' : 'ขยาย', style: const TextStyle(fontSize: 12, color: ImKit.ink2)),
            const Icon(Icons.expand_more, size: 18, color: ImKit.ink2),
          ]),
        ),
      ),
    );
  }
}

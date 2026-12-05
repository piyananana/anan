import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/sa_menu.dart';
import '../services/sa_language_provider.dart';
import '../help/sa_help_host.dart';

/// Injects the active [Menu] into the widget tree so child screens can read
/// their language-aware title without needing a constructor parameter.
class MenuScope extends InheritedWidget {
  final Menu menu;

  const MenuScope({super.key, required this.menu, required super.child});

  static Menu? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MenuScope>()?.menu;

  @override
  bool updateShouldNotify(MenuScope oldWidget) => oldWidget.menu != menu;
}

/// เปิดเมนูอื่นเป็นแท็บจากในหน้าจอ (ลิงก์ข้ามหน้าจอ) — HomeScreen ตั้งค่าไว้ตอนเปิด
/// คืน false = ผู้ใช้ไม่มีเมนูนี้ (ไม่มีสิทธิ์) หรือไม่ได้อยู่ในหน้าหลัก
class MenuOpener {
  static bool Function(String targetPath)? openByTarget;

  /// เมนูของผู้ใช้ที่ชี้หน้าจอนั้น (null = ไม่มีสิทธิ์) — ใช้แสดงชื่อลิงก์ "หน้าจอที่เกี่ยวข้อง" ในคู่มือ
  static Menu? Function(String targetPath)? menuByTarget;

  static bool open(String targetPath) => openByTarget?.call(targetPath) ?? false;
}

/// Displays the current menu name in the active language.
/// Place this as the [AppBar.title] in any screen that is opened from the menu tree.
/// Falls back to [fallback] when no [MenuScope] ancestor is found.
class MenuTitle extends StatelessWidget {
  final String? fallback;
  const MenuTitle({super.key, this.fallback});

  @override
  Widget build(BuildContext context) {
    return Consumer<LanguageProvider>(
      builder: (ctx, lang, _) {
        final menu = MenuScope.of(ctx);
        if (menu == null) return Text(fallback ?? '');
        final name = lang.isEnglish && menu.menuNameEn.isNotEmpty
            ? menu.menuNameEn
            : menu.menuName;
        // ปุ่ม ? คู่มือหน้าจอ (แสดงเมื่ออยู่ในแท็บเมนู — MenuHelpHost) สีเดียวกับชื่อบน AppBar
        return Row(mainAxisSize: MainAxisSize.min, children: [
          Flexible(child: Text(name, overflow: TextOverflow.ellipsis)),
          const SizedBox(width: 4),
          MenuHelpButton(color: DefaultTextStyle.of(ctx).style.color),
        ]);
      },
    );
  }
}

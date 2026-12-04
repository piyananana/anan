// lib/config/api_http.dart — ตัวเรียก HTTP กลางของแอป (ใช้แทน package:http ทุกไฟล์: import ... as http)
// user 2026-12-04 (project_system_review_2026_12 ข้อ 3): backend ตรวจสิทธิ์ตามเมนู — ถูกปฏิเสธได้ 403 code PERM_DENIED
// ตัวนี้แสดงข้อความ "ไม่มีสิทธิ์..." ที่แถบด้านล่างให้ทุกหน้าจอเหมือนกัน (ภาษาตามที่เลือก) ไม่ออกจากระบบ
// หน้าจอยังได้ Response 403 ตามเดิมและจัดการต่อเอง (403 ไม่ใช่ token หมดอายุ — token หมดอายุ = 401)
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as h;

export 'package:http/http.dart' hide get, post, put, delete, patch, head, read, readBytes;

class ApiHttp {
  ApiHttp._();

  /// ผูกกับ MaterialApp.scaffoldMessengerKey ใน main.dart
  static final GlobalKey<ScaffoldMessengerState> messengerKey = GlobalKey<ScaffoldMessengerState>();

  /// ภาษาปัจจุบัน — main.dart ตั้งค่าจาก LanguageProvider
  static bool isEnglish = false;

  static DateTime _lastShown = DateTime.fromMillisecondsSinceEpoch(0);
  static String _lastText = '';

  static h.Response _check(h.Response r) {
    if (r.statusCode != 403) return r;
    try {
      final j = json.decode(utf8.decode(r.bodyBytes));
      if (j is Map && j['code'] == 'PERM_DENIED') {
        final text = '${(isEnglish ? j['message_en'] : j['message']) ?? j['message'] ?? ''}';
        final now = DateTime.now();
        // คำขอหลายเส้นถูกปฏิเสธพร้อมกัน — แสดงข้อความเดิมครั้งเดียว
        if (text != _lastText || now.difference(_lastShown).inSeconds >= 3) {
          _lastText = text;
          _lastShown = now;
          messengerKey.currentState
            ?..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(
              content: Row(children: [
                const Icon(Icons.lock_outline, color: Colors.white, size: 18),
                const SizedBox(width: 10),
                Expanded(child: Text(text)),
              ]),
              backgroundColor: const Color(0xFF37474F),
              duration: const Duration(seconds: 5),
            ));
        }
      }
    } catch (_) {/* ไม่ใช่ JSON — ปล่อยให้หน้าจอจัดการ */}
    return r;
  }
}

Future<h.Response> get(Uri url, {Map<String, String>? headers}) async =>
    ApiHttp._check(await h.get(url, headers: headers));

Future<h.Response> post(Uri url, {Map<String, String>? headers, Object? body, Encoding? encoding}) async =>
    ApiHttp._check(await h.post(url, headers: headers, body: body, encoding: encoding));

Future<h.Response> put(Uri url, {Map<String, String>? headers, Object? body, Encoding? encoding}) async =>
    ApiHttp._check(await h.put(url, headers: headers, body: body, encoding: encoding));

Future<h.Response> patch(Uri url, {Map<String, String>? headers, Object? body, Encoding? encoding}) async =>
    ApiHttp._check(await h.patch(url, headers: headers, body: body, encoding: encoding));

Future<h.Response> delete(Uri url, {Map<String, String>? headers, Object? body, Encoding? encoding}) async =>
    ApiHttp._check(await h.delete(url, headers: headers, body: body, encoding: encoding));

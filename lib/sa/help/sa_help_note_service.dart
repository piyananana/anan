// lib/sa/help/sa_help_note_service.dart — หมายเหตุบริษัทในแผงคู่มือหน้าจอ (sa_menu_help_note)
import 'dart:convert';

import 'package:anan/config/api_http.dart' as http;

import '../../config/app_config.dart';
import '../services/sa_auth_service.dart';

class HelpNote {
  final String noteTh, noteEn;
  final String? updatedBy;
  final DateTime? updatedAt;
  final bool canEdit;
  const HelpNote(this.noteTh, this.noteEn, this.updatedBy, this.updatedAt, this.canEdit);

  String text(bool isEnglish) => isEnglish && noteEn.trim().isNotEmpty ? noteEn : noteTh;

  factory HelpNote.fromJson(Map<String, dynamic> j) => HelpNote(
        '${j['note_th'] ?? ''}',
        '${j['note_en'] ?? ''}',
        j['updated_by'] as String?,
        j['updated_at'] == null ? null : DateTime.tryParse('${j['updated_at']}'),
        j['can_edit'] == true,
      );
}

class HelpNoteService {
  final AuthService _auth = AuthService();

  Future<HelpNote> fetch(String target) async {
    final res = await http.get(Uri.parse('${AppConfig.apiSa}/sa_menu_help_note/${Uri.encodeComponent(target)}'),
        headers: await _auth.getAuthHeader());
    if (res.statusCode != 200) throw Exception('(${res.statusCode})');
    return HelpNote.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
  }

  Future<HelpNote> save(String target, String th, String en) async {
    final res = await http.put(
      Uri.parse('${AppConfig.apiSa}/sa_menu_help_note/${Uri.encodeComponent(target)}'),
      headers: await _auth.getAuthHeader(),
      body: jsonEncode({'note_th': th, 'note_en': en}),
    );
    final body = jsonDecode(res.body);
    if (res.statusCode != 200) throw Exception(body is Map ? (body['message'] ?? res.statusCode) : res.statusCode);
    return HelpNote.fromJson(body as Map<String, dynamic>);
  }
}

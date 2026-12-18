// ignore: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;
import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

/// ใช้แทน FilePickerWeb ของแพ็กเกจ (ดูเหตุผลที่ sa_web_file_picker.dart)
void installSafeWebFilePicker() {
  FilePicker.platform = _SafeWebFilePicker();
}

class _SafeWebFilePicker extends FilePicker {
  html.FileUploadInputElement? _pendingInput;
  Completer<List<html.File>?>? _pending;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = true,
    int compressionQuality = 30,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    if (type != FileType.custom && (allowedExtensions?.isNotEmpty ?? false)) {
      throw Exception('Custom extension filters are only allowed with FileType.custom.');
    }
    // เบราว์เซอร์ที่ไม่มีเหตุการณ์ cancel: ช่องที่ค้างจากครั้งก่อนถือว่ายกเลิกเมื่อเปิดใหม่
    _finish(null);

    final input = html.FileUploadInputElement()
      ..accept = _accept(type, allowedExtensions)
      ..multiple = allowMultiple;
    input.style.display = 'none';
    html.document.body!.append(input);
    final done = Completer<List<html.File>?>();
    _pendingInput = input;
    _pending = done;
    input.onChange.listen((_) => _finish(input.files?.toList() ?? const []));
    input.on['cancel'].listen((_) => _finish(null));

    onFileLoading?.call(FilePickerStatus.picking);
    input.click();
    final files = await done.future;
    if (files == null || files.isEmpty) {
      onFileLoading?.call(FilePickerStatus.done);
      return null;
    }

    final out = <PlatformFile>[];
    for (final f in files) {
      final bytes = await _read(f);
      out.add(PlatformFile(
        name: f.name,
        size: bytes.length,
        bytes: bytes, // บนเว็บไม่มี path ให้อ่าน — ส่ง bytes เสมอ
        readStream: withReadStream ? Stream.value(bytes) : null,
      ));
    }
    onFileLoading?.call(FilePickerStatus.done);
    return FilePickerResult(out);
  }

  void _finish(List<html.File>? files) {
    final c = _pending;
    _pendingInput?.remove();
    _pendingInput = null;
    _pending = null;
    if (c != null && !c.isCompleted) c.complete(files);
  }

  static Future<Uint8List> _read(html.File f) {
    final c = Completer<Uint8List>();
    final reader = html.FileReader();
    reader.onLoadEnd.listen((_) {
      final r = reader.result;
      if (r is Uint8List) {
        c.complete(r);
      } else if (r is ByteBuffer) {
        c.complete(r.asUint8List());
      } else {
        c.completeError(Exception('อ่านไฟล์ ${f.name} ไม่สำเร็จ'));
      }
    });
    reader.readAsArrayBuffer(f);
    return c.future;
  }

  static String _accept(FileType type, List<String>? ext) {
    switch (type) {
      case FileType.any:
        return '';
      case FileType.audio:
        return 'audio/*';
      case FileType.image:
        return 'image/*';
      case FileType.video:
        return 'video/*';
      case FileType.media:
        return 'video/*,image/*';
      case FileType.custom:
        return (ext ?? const []).map((e) => '.$e').join(',');
    }
  }
}

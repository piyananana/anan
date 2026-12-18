// lib/sa/utils/sa_web_file_picker.dart — แทนตัวเลือกไฟล์ของ file_picker บนเว็บ (เรียก installSafeWebFilePicker() ใน main)
// เหตุ (2026-12-18): file_picker 8.3.2 บนเว็บถือว่า "ผู้ใช้ยกเลิก" เมื่อหน้าต่างได้โฟกัสคืนแล้วไม่มีไฟล์ภายใน 1 วินาที
// แต่เบราว์เซอร์ส่งเหตุการณ์เลือกไฟล์ช้ากว่านั้นได้ (วัดจริง 1.5 วินาที ไฟล์ 948 KB) → ได้ null ทั้งที่เลือกไฟล์แล้ว หน้าจอจึงเงียบ
// ตัวนี้รอเหตุการณ์ change จริง และนับเป็นยกเลิกเฉพาะเหตุการณ์ cancel ของเบราว์เซอร์ — ทุกหน้าที่เรียก FilePicker.platform ได้ผลทันที
export 'sa_web_file_picker_stub.dart' if (dart.library.html) 'sa_web_file_picker_web.dart';

// lib/im/models/im_print_form.dart — แบบฟอร์มพิมพ์กลาง (im_print_form / im_print_form_copy)
// ตำแหน่ง/ขนาดทุกชิ้นงานเป็นมิลลิเมตร, ขนาดตัวอักษรเป็น point (pt)
// โหมด LASER = พิมพ์รูปพื้นหลังของแต่ละสำเนา + ข้อมูล (1 เอกสาร = จำนวนแผ่นเท่าจำนวนสำเนา)
// โหมด PREPRINTED = พิมพ์ข้อมูลอย่างเดียวลงกระดาษก๊อปปี้ (รูปพื้นหลังใช้จัดตำแหน่งในหน้าจอออกแบบเท่านั้น)

double _d(dynamic v, [double def = 0]) =>
    v == null ? def : (v is num ? v.toDouble() : double.tryParse(v.toString()) ?? def);

// ── แหล่งข้อมูล / ฟิลด์ ──────────────────────────────────────────────────────
class PrintField {
  final String key;
  final String labelTh;
  final String labelEn;
  final String group; // company / customer / document / total / print / line
  final String type; // text / money / qty / number / date / image
  final String scope; // H = หัวเอกสาร, L = รายการ, P = คำนวณตอนพิมพ์

  const PrintField({
    required this.key,
    required this.labelTh,
    required this.labelEn,
    required this.group,
    required this.type,
    required this.scope,
  });

  bool get isLine => scope == 'L';
  String label(bool isEnglish) => isEnglish ? labelEn : labelTh;

  factory PrintField.fromJson(Map<String, dynamic> j) => PrintField(
        key: j['key'] ?? '',
        labelTh: j['label_th'] ?? '',
        labelEn: j['label_en'] ?? j['label_th'] ?? '',
        group: j['group'] ?? '',
        type: j['type'] ?? 'text',
        scope: j['scope'] ?? 'H',
      );
}

const Map<String, List<String>> printFieldGroupLabels = {
  'company': ['บริษัท/สาขา', 'Company/Branch'],
  'customer': ['ลูกค้า', 'Customer'],
  'vendor': ['ผู้ขาย', 'Vendor'],
  'party': ['ผู้จ่ายเงิน', 'Payer'],
  'cndn': ['ลดหนี้/เพิ่มหนี้ (มูลค่าเดิม/ที่ถูกต้อง/ผลต่าง)', 'Credit/debit note (original/correct/difference)'],
  'document': ['เอกสาร', 'Document'],
  'total': ['ยอดรวม', 'Totals'],
  'deposit': ['หักเงินมัดจำ', 'Deposit deduction'],
  'payment': ['รับชำระ (ขายเงินสด)', 'Payment (cash sale)'],
  'print': ['การพิมพ์', 'Printing'],
  'line': ['รายการ', 'Lines'],
};

class PrintDataSource {
  final String key;
  final String nameTh;
  final String nameEn;
  final List<PrintField> fields;
  final String party; // customer / vendor / warehouse / requester / payee / other — หัวคอลัมน์คู่ค้าในหน้าพิมพ์
  final String? menu; // เมนูพิมพ์ของแหล่งข้อมูล (สิทธิ์ปุ่มพิมพ์ด่วน)
  final bool allowDraft; // เอกสารภายในพิมพ์ร่างได้ (ลายน้ำ "ร่าง" ไม่นับครั้ง)

  const PrintDataSource({
    required this.key,
    required this.nameTh,
    required this.nameEn,
    required this.fields,
    this.party = 'customer',
    this.menu,
    this.allowDraft = false,
  });

  String partyLabel(bool isEnglish) => switch (party) {
        'vendor' => isEnglish ? 'Vendor' : 'ผู้ขาย',
        'warehouse' => isEnglish ? 'Warehouse' : 'คลังสินค้า',
        'requester' => isEnglish ? 'Requester' : 'ผู้ขอซื้อ', // ใบขอซื้อ
        'payee' => isEnglish ? 'Payee' : 'ผู้รับเงิน', // ใบขออนุมัติจ่าย/แจ้งชำระเงิน
        'other' => isEnglish ? 'Source doc / description' : 'เอกสารต้นทาง / คำอธิบาย', // ใบสำคัญ GL
        _ => isEnglish ? 'Customer' : 'ลูกค้า',
      };

  String name(bool isEnglish) => isEnglish ? nameEn : nameTh;
  List<PrintField> get headerFields => fields.where((f) => !f.isLine).toList();
  List<PrintField> get lineFields => fields.where((f) => f.isLine).toList();

  PrintField? field(String? key, {bool line = false}) {
    if (key == null) return null;
    for (final f in fields) {
      if (f.key == key && f.isLine == line) return f;
    }
    return null;
  }

  // ฟิลด์คู่ภาษา (xxx <-> xxx_en) — null = ไม่มีคู่
  PrintField? pairOf(PrintField f) =>
      field(f.key.endsWith('_en') ? f.key.substring(0, f.key.length - 3) : '${f.key}_en', line: f.isLine);

  // ชื่อที่แสดงในหน้าจอออกแบบ — ฟิลด์ที่มีคู่ไทย/อังกฤษแสดงชื่อตามภาษาของข้อมูล เช่น [ชื่อบริษัท] [Company name]
  String displayLabel(PrintField f, bool isEnglish) {
    if (pairOf(f) == null) return f.label(isEnglish);
    return f.key.endsWith('_en') ? f.labelEn.replaceAll(RegExp(r'\s*\(EN\)|,\s*EN(?=\))'), '') : f.labelTh;
  }

  factory PrintDataSource.fromJson(Map<String, dynamic> j) => PrintDataSource(
        key: j['key'] ?? '',
        nameTh: j['name_th'] ?? '',
        nameEn: j['name_en'] ?? j['name_th'] ?? '',
        fields: ((j['fields'] as List?) ?? []).map((e) => PrintField.fromJson(e)).toList(),
        party: j['party'] ?? 'customer',
        menu: j['menu'],
        allowDraft: j['allow_draft'] == true,
      );
}

// สีพื้นกรอบที่เลือกได้ (RRGGBB)
const printFillColors = <String, List<String>>{
  '000000': ['ดำ', 'Black'],
  '808080': ['เทา', 'Gray'],
  'D9D9D9': ['เทาอ่อน', 'Light gray'],
  '1F4E79': ['น้ำเงิน', 'Navy'],
  'BDD7EE': ['ฟ้าอ่อน', 'Light blue'],
  '548235': ['เขียว', 'Green'],
  'E2EFDA': ['เขียวอ่อน', 'Light green'],
  'C00000': ['แดง', 'Red'],
  'FCE4D6': ['ส้มอ่อน', 'Light orange'],
  'FFF2CC': ['เหลืองอ่อน', 'Light yellow'],
};

// ── ชิ้นงาน ─────────────────────────────────────────────────────────────────
// type: field = ค่าจากฟิลด์ (+ข้อความนำหน้า/ต่อท้าย), text = ข้อความคงที่ (แทรก {key} ได้), line = เส้น (x,y)->(x+w,y+h),
//       rect = กรอบ, image = รูป (โลโก้บริษัท หรือรูปที่อัปโหลด), table = ตารางรายการ (ขึ้นหน้าใหม่เมื่อเกินจำนวนแถว)
class PrintColumn {
  String field;
  String title;
  double w;
  String align; // L / C / R
  String fmt; // ว่าง = ตามชนิดฟิลด์
  bool blankZero;
  String field2; // บรรทัดที่ 2 ในช่องเดียวกัน (ว่าง = ไม่มี) — เช่น ราคา/หน่วยบัญชีใต้ชื่อสินค้า

  PrintColumn({required this.field, this.title = '', this.w = 20, this.align = 'L', this.fmt = '', this.blankZero = false, this.field2 = ''});

  factory PrintColumn.fromJson(Map<String, dynamic> j) => PrintColumn(
        field: j['field'] ?? '',
        title: j['title'] ?? '',
        w: _d(j['w'], 20),
        align: j['align'] ?? 'L',
        fmt: j['fmt'] ?? '',
        blankZero: j['blankZero'] == true,
        field2: j['field2'] ?? '',
      );

  Map<String, dynamic> toJson() => {
        'field': field, 'title': title, 'w': w, 'align': align,
        if (fmt.isNotEmpty) 'fmt': fmt,
        if (blankZero) 'blankZero': true,
        if (field2.isNotEmpty) 'field2': field2,
      };

  PrintColumn copy() => PrintColumn.fromJson(toJson());
}

class PrintElement {
  String id;
  String type;
  double x, y, w, h;
  String? field; // field: คีย์ฟิลด์ / image: 'company_logo' หรือ null = รูปที่อัปโหลด
  String text; // text: ข้อความ (แทรก {key})
  String prefix, suffix; // field
  double fontSize;
  bool bold;
  String align; // L / C / R
  int maxLines; // 0 = ตัดบรรทัดตามความกว้างจนเต็มความสูง
  String fmt;
  bool blankZero;
  double strokeWidth; // line / rect / เส้นตาราง (pt) — rect: 0 = ไม่มีเส้นขอบ
  String fillColor; // rect: สีพื้น RRGGBB (ว่าง = ไม่เติมสี)
  double fillOpacity; // rect: ความทึบของสีพื้น 0-1 (1 = ทึบ)
  String pages; // all / first / last
  List<int> copies; // สำเนาที่แสดง (ว่าง = ทุกสำเนา) — ใช้กับโหมด LASER
  String? imageData; // data URL ของรูปที่อัปโหลด
  // table
  double rowHeight;
  bool showHeader;
  double headerHeight;
  int rowOffset; // ตารางต่อเนื่อง: เริ่มที่แถวถัดจาก N แถวแรกของหน้า (เช่น ครึ่งขวาของรายการ 2 คอลัมน์) 0 = ปกติ
  String border; // grid / rows / box / none
  // ข้อความท้ายรายการ (header.line_footer_text หลายบรรทัด) พิมพ์เป็นแถวต่อจากรายการสุดท้าย — เริ่มที่คอลัมน์ footerCol (ว่าง = คอลัมน์ชื่อสินค้า) ยาวถึงขอบขวาตาราง
  bool lineFooter;
  String footerCol;
  List<PrintColumn> columns;

  PrintElement({
    required this.id,
    required this.type,
    this.x = 10,
    this.y = 10,
    this.w = 40,
    this.h = 6,
    this.field,
    this.text = '',
    this.prefix = '',
    this.suffix = '',
    this.fontSize = 14,
    this.bold = false,
    this.align = 'L',
    this.maxLines = 1,
    this.fmt = '',
    this.blankZero = false,
    this.strokeWidth = 0.5,
    this.fillColor = '',
    this.fillOpacity = 1,
    this.pages = 'all',
    List<int>? copies,
    this.imageData,
    this.rowHeight = 6,
    this.showHeader = true,
    this.headerHeight = 7,
    this.rowOffset = 0,
    this.border = 'grid',
    this.lineFooter = true,
    this.footerCol = '',
    List<PrintColumn>? columns,
  })  : copies = copies ?? [],
        columns = columns ?? [];

  // จำนวนแถวรายการต่อหน้า (ตาราง)
  int get rowsPerPage {
    if (type != 'table' || rowHeight <= 0) return 0;
    final n = ((h - (showHeader ? headerHeight : 0)) / rowHeight + 0.0001).floor();
    return n < 1 ? 1 : n;
  }

  bool visibleOnCopy(int copyNo) => copies.isEmpty || copies.contains(copyNo);

  factory PrintElement.fromJson(Map<String, dynamic> j) => PrintElement(
        id: j['id']?.toString() ?? DateTime.now().microsecondsSinceEpoch.toString(),
        type: j['type'] ?? 'text',
        x: _d(j['x']),
        y: _d(j['y']),
        w: _d(j['w'], 40),
        h: _d(j['h'], 6),
        field: j['field'],
        text: j['text'] ?? '',
        prefix: j['prefix'] ?? '',
        suffix: j['suffix'] ?? '',
        fontSize: _d(j['fontSize'], 14),
        bold: j['bold'] == true,
        align: j['align'] ?? 'L',
        maxLines: (j['maxLines'] as num?)?.toInt() ?? 1,
        fmt: j['fmt'] ?? '',
        blankZero: j['blankZero'] == true,
        strokeWidth: _d(j['strokeWidth'], 0.5),
        fillColor: j['fillColor'] ?? '',
        fillOpacity: _d(j['fillOpacity'], 1),
        pages: j['pages'] ?? 'all',
        copies: ((j['copies'] as List?) ?? []).map((e) => (e as num).toInt()).toList(),
        imageData: j['imageData'],
        rowHeight: _d(j['rowHeight'], 6),
        showHeader: j['showHeader'] != false,
        headerHeight: _d(j['headerHeight'], 7),
        rowOffset: (j['rowOffset'] as num?)?.toInt() ?? 0,
        border: j['border'] ?? 'grid',
        lineFooter: j['lineFooter'] != false,
        footerCol: j['footerCol'] ?? '',
        columns: ((j['columns'] as List?) ?? []).map((e) => PrintColumn.fromJson(e)).toList(),
      );

  Map<String, dynamic> toJson() {
    final m = <String, dynamic>{
      'id': id, 'type': type, 'x': x, 'y': y, 'w': w, 'h': h,
      'pages': pages,
      if (copies.isNotEmpty) 'copies': copies,
    };
    switch (type) {
      case 'field':
      case 'text':
        m.addAll({
          if (type == 'field') 'field': field,
          if (type == 'text') 'text': text,
          if (prefix.isNotEmpty) 'prefix': prefix,
          if (suffix.isNotEmpty) 'suffix': suffix,
          'fontSize': fontSize, 'bold': bold, 'align': align, 'maxLines': maxLines,
          if (fmt.isNotEmpty) 'fmt': fmt,
          if (blankZero) 'blankZero': true,
        });
        break;
      case 'line':
        m['strokeWidth'] = strokeWidth;
        break;
      case 'rect':
        m['strokeWidth'] = strokeWidth;
        if (fillColor.isNotEmpty) m.addAll({'fillColor': fillColor, 'fillOpacity': fillOpacity});
        break;
      case 'image':
        m['field'] = field;
        if (field == null && imageData != null) m['imageData'] = imageData;
        break;
      case 'table':
        m.addAll({
          'fontSize': fontSize, 'bold': bold, 'strokeWidth': strokeWidth,
          'rowHeight': rowHeight, 'showHeader': showHeader, 'headerHeight': headerHeight, if (rowOffset > 0) 'rowOffset': rowOffset, 'border': border,
          if (!lineFooter) 'lineFooter': false,
          if (footerCol.isNotEmpty) 'footerCol': footerCol,
          'columns': columns.map((c) => c.toJson()).toList(),
        });
        break;
    }
    return m;
  }

  PrintElement copy({String? newId}) {
    final e = PrintElement.fromJson(toJson());
    if (newId != null) e.id = newId;
    return e;
  }
}

// ── ชุดสำเนา ────────────────────────────────────────────────────────────────
class PrintFormCopy {
  String nameTh;
  String nameEn;
  String? bgImage; // data URL
  double bgOffsetX, bgOffsetY, bgScale, bgRotate;

  PrintFormCopy({
    required this.nameTh,
    this.nameEn = '',
    this.bgImage,
    this.bgOffsetX = 0,
    this.bgOffsetY = 0,
    this.bgScale = 1,
    this.bgRotate = 0,
  });

  String name(bool isEnglish) => isEnglish && nameEn.isNotEmpty ? nameEn : nameTh;

  factory PrintFormCopy.fromJson(Map<String, dynamic> j) => PrintFormCopy(
        nameTh: j['copy_name_th'] ?? '',
        nameEn: j['copy_name_en'] ?? '',
        bgImage: j['bg_image'],
        bgOffsetX: _d(j['bg_offset_x_mm']),
        bgOffsetY: _d(j['bg_offset_y_mm']),
        bgScale: _d(j['bg_scale'], 1),
        bgRotate: _d(j['bg_rotate_deg']),
      );

  Map<String, dynamic> toJson() => {
        'copy_name_th': nameTh, 'copy_name_en': nameEn, 'bg_image': bgImage,
        'bg_offset_x_mm': bgOffsetX, 'bg_offset_y_mm': bgOffsetY, 'bg_scale': bgScale, 'bg_rotate_deg': bgRotate,
      };
}

// ── แบบฟอร์ม ────────────────────────────────────────────────────────────────
class PrintForm {
  int? id;
  String code;
  String nameTh;
  String nameEn;
  String module; // โมดูลเจ้าของฟอร์ม (หน้าจอสร้างฟอร์มของโมดูลนั้น) เปลี่ยนหลังสร้างไม่ได้
  String dataSource;
  String printMode; // LASER / PREPRINTED
  String paperSize;
  double paperWidth, paperHeight;
  double offsetX, offsetY;
  // 2 ใบต่อแผ่น: วางหน้าฟอร์มซ้อนบน-ล่างบนแผ่นสูง 2 เท่า (ครึ่ง A4 -> A4 แนวตั้ง) — เก็บใน layout_json.two_per_sheet
  bool twoPerSheet;
  bool isDefault;
  bool isActive;
  String remark;
  int copyCount; // จากรายการ (ไม่ได้โหลด copies)
  int printCount; // จำนวนครั้งที่พิมพ์ด้วยฟอร์มนี้ (รายการฟอร์ม)
  DateTime? lastPrintedAt;
  List<int> defaultDocIds; // ประเภทเอกสาร (sa_module_document.id) ที่ใช้ฟอร์มนี้เป็นค่าเริ่มต้น
  List<PrintElement> elements;
  List<PrintFormCopy> copies;

  PrintForm({
    this.id,
    this.code = '',
    this.nameTh = '',
    this.nameEn = '',
    this.module = 'IM',
    this.dataSource = '',
    this.printMode = 'LASER',
    this.paperSize = 'A4',
    this.paperWidth = 210,
    this.paperHeight = 297,
    this.offsetX = 0,
    this.offsetY = 0,
    this.twoPerSheet = false,
    this.isDefault = false,
    this.isActive = true,
    this.remark = '',
    this.copyCount = 0,
    this.printCount = 0,
    this.lastPrintedAt,
    List<int>? defaultDocIds,
    List<PrintElement>? elements,
    List<PrintFormCopy>? copies,
  })  : defaultDocIds = defaultDocIds ?? [],
        elements = elements ?? [],
        copies = copies ?? [];

  bool get isPreprinted => printMode == 'PREPRINTED';
  /// ขนาดแผ่นที่ส่งเข้าเครื่องพิมพ์ (มม.) — 2 ใบต่อแผ่น = สูง 2 เท่าของหน้าฟอร์ม
  double get sheetWidth => paperWidth;
  double get sheetHeight => twoPerSheet ? paperHeight * 2 : paperHeight;
  String name(bool isEnglish) => isEnglish && nameEn.isNotEmpty ? nameEn : nameTh;

  factory PrintForm.fromJson(Map<String, dynamic> j) {
    final layout = j['layout_json'];
    return PrintForm(
      id: j['id'],
      code: j['form_code'] ?? '',
      nameTh: j['form_name_th'] ?? '',
      nameEn: j['form_name_en'] ?? '',
      module: j['module'] ?? 'IM',
      dataSource: j['data_source'] ?? '',
      printMode: j['print_mode'] ?? 'LASER',
      paperSize: j['paper_size'] ?? 'CUSTOM',
      paperWidth: _d(j['paper_width_mm'], 210),
      paperHeight: _d(j['paper_height_mm'], 297),
      offsetX: _d(j['offset_x_mm']),
      offsetY: _d(j['offset_y_mm']),
      twoPerSheet: layout is Map && layout['two_per_sheet'] == true,
      isDefault: j['is_default'] == true,
      isActive: j['is_active'] != false,
      remark: j['remark'] ?? '',
      copyCount: (j['copy_count'] as num?)?.toInt() ?? ((j['copies'] as List?)?.length ?? 0),
      printCount: (j['print_count'] as num?)?.toInt() ?? 0,
      lastPrintedAt: j['last_printed_at'] == null ? null : DateTime.tryParse(j['last_printed_at'].toString())?.toLocal(),
      defaultDocIds: ((j['default_doc_ids'] as List?) ?? []).map((e) => (e as num).toInt()).toList(),
      elements: layout is Map
          ? ((layout['elements'] as List?) ?? []).map((e) => PrintElement.fromJson(Map<String, dynamic>.from(e))).toList()
          : [],
      copies: ((j['copies'] as List?) ?? []).map((e) => PrintFormCopy.fromJson(e)).toList(),
    );
  }

  Map<String, dynamic> toJson() => {
        'form_code': code, 'form_name_th': nameTh, 'form_name_en': nameEn, 'module': module, 'data_source': dataSource,
        'print_mode': printMode, 'paper_size': paperSize, 'paper_width_mm': paperWidth, 'paper_height_mm': paperHeight,
        'offset_x_mm': offsetX, 'offset_y_mm': offsetY, 'is_default': isDefault, 'is_active': isActive, 'remark': remark,
        'default_doc_ids': defaultDocIds,
        'layout_json': {'elements': elements.map((e) => e.toJson()).toList(), if (twoPerSheet) 'two_per_sheet': true},
        'copies': copies.map((c) => c.toJson()).toList(),
      };

  PrintForm clone() => PrintForm.fromJson({...toJson(), 'id': id, 'copy_count': copyCount});
}

// ── ข้อมูลพิมพ์ ─────────────────────────────────────────────────────────────
class PrintDoc {
  final String key;
  final Map<String, dynamic> header;
  final List<Map<String, dynamic>> lines;

  const PrintDoc({required this.key, required this.header, required this.lines});

  factory PrintDoc.fromJson(Map<String, dynamic> j) => PrintDoc(
        key: j['key'] ?? '',
        header: Map<String, dynamic>.from(j['header'] ?? {}),
        lines: ((j['lines'] as List?) ?? []).map((e) => Map<String, dynamic>.from(e)).toList(),
      );
}

class PrintData {
  final Map<String, dynamic> company;
  final List<PrintDoc> docs;
  final List<String> skipped;

  const PrintData({required this.company, required this.docs, this.skipped = const []});

  factory PrintData.fromJson(Map<String, dynamic> j) => PrintData(
        company: Map<String, dynamic>.from(j['company'] ?? {}),
        docs: ((j['docs'] as List?) ?? []).map((e) => PrintDoc.fromJson(e)).toList(),
        skipped: ((j['skipped'] as List?) ?? []).map((e) => e.toString()).toList(),
      );
}

// เอกสารในหน้าจอพิมพ์
class PrintDocRow {
  final String key;
  final String module;
  final String docCode;
  final String sysDocType;
  final String docNo;
  final String docDate;
  final String status;
  final bool isDraft; // เอกสารร่าง/รออนุมัติ (พิมพ์ร่าง ไม่นับครั้ง)
  final String customerCode;
  final String customerName;
  final String customerNameEn;
  final double totalAmount;
  // สกุลเงินของเอกสาร — สกุลเงินหลักไม่ต้องแสดงรหัสต่อท้ายยอด
  final String currencyCode;
  final bool isBaseCurrency;
  final int printCount;
  final DateTime? lastPrintedAt;

  String partyName(bool isEnglish) => isEnglish && customerNameEn.isNotEmpty ? customerNameEn : customerName;

  const PrintDocRow({
    required this.key,
    required this.module,
    required this.docCode,
    this.sysDocType = '',
    required this.docNo,
    required this.docDate,
    this.status = '',
    this.isDraft = false,
    required this.customerCode,
    required this.customerName,
    this.customerNameEn = '',
    required this.totalAmount,
    this.currencyCode = '',
    this.isBaseCurrency = true,
    required this.printCount,
    this.lastPrintedAt,
  });

  factory PrintDocRow.fromJson(Map<String, dynamic> j) => PrintDocRow(
        key: j['key'] ?? '',
        module: j['module'] ?? '',
        docCode: j['doc_code'] ?? '',
        sysDocType: j['sys_doc_type'] ?? '',
        docNo: j['doc_no'] ?? '',
        docDate: j['doc_date'] ?? '',
        status: j['status'] ?? '',
        isDraft: j['is_draft'] == true,
        customerCode: j['customer_code'] ?? '',
        customerName: j['customer_name'] ?? '',
        customerNameEn: j['customer_name_en'] ?? '',
        totalAmount: _d(j['total_amount']),
        currencyCode: j['currency_code'] ?? '',
        isBaseCurrency: j['is_base_currency'] != false,
        printCount: (j['print_count'] as num?)?.toInt() ?? 0,
        lastPrintedAt: j['last_printed_at'] == null ? null : DateTime.tryParse(j['last_printed_at'].toString())?.toLocal(),
      );
}

// ผลค้นหาเอกสาร — truncated = เกิน limit ใบ (แสดงเฉพาะ limit ใบแรก)
class PrintDocList {
  final List<PrintDocRow> docs;
  final bool truncated;
  final int limit;
  const PrintDocList({required this.docs, this.truncated = false, this.limit = 2000});
}

// ประวัติการพิมพ์ของเอกสาร
class PrintLogEntry {
  final int printNo;
  final String docNo;
  final String formName;
  final String copies;
  final String printedBy;
  final DateTime? printedAt;
  final String reason;

  const PrintLogEntry({required this.printNo, required this.docNo, required this.formName, required this.copies,
      required this.printedBy, this.printedAt, required this.reason});

  factory PrintLogEntry.fromJson(Map<String, dynamic> j) => PrintLogEntry(
        printNo: (j['print_no'] as num?)?.toInt() ?? 0,
        docNo: j['doc_no'] ?? '',
        formName: j['form_name'] ?? '',
        copies: j['copies'] ?? '',
        printedBy: j['printed_by'] ?? '',
        printedAt: j['printed_at'] == null ? null : DateTime.tryParse(j['printed_at'].toString())?.toLocal(),
        reason: j['reason'] ?? '',
      );
}

// ข้อมูลกล่องพิมพ์ด่วนจากหน้าเอกสาร (GET /print_form_source/for_doc)
class PrintDocInfo {
  final String? source;
  final String sourceNameTh, sourceNameEn;
  final bool allowed;
  final String reason; // NO_SOURCE / NO_MENU / NO_DOC_TYPE
  final String key;
  final String docNo;
  final String status;
  final bool printable;
  final bool isDraft;
  final int printCount;
  final List<PrintForm> forms;
  final int? defaultFormId;
  // มีฟอร์มของแหล่งข้อมูล แต่ไม่มีฟอร์มที่ใช้กับเอกสารนี้ได้ (เช่น ใบรับเงินมัดจำมี VAT แต่ยังไม่มีฟอร์มใบกำกับภาษี)
  final String formNote;

  const PrintDocInfo({this.source, this.sourceNameTh = '', this.sourceNameEn = '', required this.allowed, this.reason = '',
      this.key = '', this.docNo = '', this.status = '', this.printable = false, this.isDraft = false, this.printCount = 0,
      this.forms = const [], this.defaultFormId, this.formNote = ''});

  String sourceName(bool isEnglish) => isEnglish ? sourceNameEn : sourceNameTh;

  factory PrintDocInfo.fromJson(Map<String, dynamic> j) => PrintDocInfo(
        source: j['source'],
        sourceNameTh: j['source_name_th'] ?? '',
        sourceNameEn: j['source_name_en'] ?? j['source_name_th'] ?? '',
        allowed: j['allowed'] == true,
        reason: j['reason'] ?? '',
        key: j['key'] ?? '',
        docNo: j['doc_no'] ?? '',
        status: j['status'] ?? '',
        printable: j['printable'] == true,
        isDraft: j['is_draft'] == true,
        printCount: (j['print_count'] as num?)?.toInt() ?? 0,
        forms: ((j['forms'] as List?) ?? []).map((e) => PrintForm.fromJson(e)).toList(),
        defaultFormId: (j['default_form_id'] as num?)?.toInt(),
        formNote: j['form_note'] ?? '',
      );
}

// พิมพ์ซ้ำโดยไม่มีเหตุผล (backend 400 code REPRINT_REASON)
class PrintReprintReasonRequired implements Exception {
  final List<String> docNos;
  const PrintReprintReasonRequired(this.docNos);
  @override
  String toString() => 'REPRINT_REASON';
}

class PrintDocType {
  final int id;
  final String module;
  final String sysDocType;
  final String docCode;
  final String nameTh;
  final String nameEn;

  const PrintDocType({required this.id, required this.module, this.sysDocType = '', required this.docCode, required this.nameTh, required this.nameEn});

  String name(bool isEnglish) => isEnglish && nameEn.isNotEmpty ? nameEn : nameTh;

  factory PrintDocType.fromJson(Map<String, dynamic> j) => PrintDocType(
        id: j['id'],
        module: j['module'] ?? '',
        sysDocType: j['sys_doc_type'] ?? '',
        docCode: j['doc_code'] ?? '',
        nameTh: j['doc_name_thai'] ?? '',
        nameEn: j['doc_name_eng'] ?? '',
      );
}

// ── ชุดพิมพ์จากหน้าธุรกรรม (user 2026-12-30) ──────────────────────────────────────
// GET /print_form_source/print_set — ฟอร์มของเอกสารเอง + เอกสารที่ส่งต่อ/ต้นทาง
class PrintSetItem {
  final String key;
  final String source;
  final String group; // self / linked / origin
  final bool checked; // ค่าเริ่มต้นติ๊ก
  final String titleTh, titleEn;
  final String docNo;
  final String ownerModule;
  final String status;
  final String mode; // print = พิมพ์จริง / preview = ดูตัวอย่างอย่างเดียว / none = พิมพ์ไม่ได้
  final bool allowed;
  final String reason; // NO_PRINT_RIGHT / NO_DOC_TYPE
  final String watermark; // ร่าง / รออนุมัติ / ยกเลิก
  final int? formId;
  final String formCode, formNameTh, formNameEn;
  final int printCount;
  final DateTime? lastPrintedAt;
  final String lastPrintedBy;

  const PrintSetItem({
    required this.key,
    required this.source,
    required this.group,
    required this.checked,
    required this.titleTh,
    required this.titleEn,
    required this.docNo,
    required this.ownerModule,
    required this.status,
    required this.mode,
    required this.allowed,
    required this.reason,
    required this.watermark,
    required this.formId,
    required this.formCode,
    required this.formNameTh,
    required this.formNameEn,
    required this.printCount,
    required this.lastPrintedAt,
    required this.lastPrintedBy,
  });

  String id() => '$source|$key';
  String title(bool en) => en ? titleEn : titleTh;
  String formName(bool en) => en ? formNameEn : formNameTh;
  bool get usable => allowed && formId != null && mode != 'none';
  bool get printable => usable && mode == 'print';

  factory PrintSetItem.fromJson(Map<String, dynamic> j) {
    final f = j['form'] as Map<String, dynamic>?;
    return PrintSetItem(
      key: j['key'] ?? '',
      source: j['source'] ?? '',
      group: j['group'] ?? 'self',
      checked: j['checked'] == true,
      titleTh: j['title_th'] ?? '',
      titleEn: j['title_en'] ?? j['title_th'] ?? '',
      docNo: j['doc_no']?.toString() ?? '',
      ownerModule: j['owner_module'] ?? '',
      status: j['status']?.toString() ?? '',
      mode: j['mode'] ?? 'none',
      allowed: j['allowed'] == true,
      reason: j['reason']?.toString() ?? '',
      watermark: j['watermark']?.toString() ?? '',
      formId: (f?['id'] as num?)?.toInt(),
      formCode: f?['code']?.toString() ?? '',
      formNameTh: f?['name_th']?.toString() ?? '',
      formNameEn: f?['name_en']?.toString() ?? f?['name_th']?.toString() ?? '',
      printCount: (j['print_count'] as num?)?.toInt() ?? 0,
      lastPrintedAt: j['last_printed_at'] == null ? null : DateTime.tryParse(j['last_printed_at'].toString())?.toLocal(),
      lastPrintedBy: j['last_printed_by']?.toString() ?? '',
    );
  }
}

/// เช็คของเอกสาร (พิมพ์ที่หน้าพิมพ์เช็ค)
class PrintSetInfo {
  final String kind;
  final String checkNo;
  final String checkDate;
  final double amount;
  final String menu;
  const PrintSetInfo({required this.kind, required this.checkNo, required this.checkDate, required this.amount, required this.menu});
  factory PrintSetInfo.fromJson(Map<String, dynamic> j) => PrintSetInfo(
        kind: j['kind'] ?? '',
        checkNo: j['check_no']?.toString() ?? '',
        checkDate: j['check_date']?.toString() ?? '',
        amount: (j['amount'] as num?)?.toDouble() ?? 0,
        menu: j['menu']?.toString() ?? '',
      );
}

/// เอกสารต่อเนื่อง/อ้างอิง (ไม่พิมพ์ในชุด — D9)
class PrintSetLink {
  final String module;
  final int recordId;
  final String docNo;
  final String status;
  final List<String> menus;
  const PrintSetLink({required this.module, required this.recordId, required this.docNo, required this.status, required this.menus});
  factory PrintSetLink.fromJson(Map<String, dynamic> j) => PrintSetLink(
        module: j['module'] ?? '',
        recordId: (j['record_id'] as num?)?.toInt() ?? 0,
        docNo: j['doc_no']?.toString() ?? '',
        status: j['status']?.toString() ?? '',
        menus: ((j['menus'] as List?) ?? []).map((e) => '$e').toList(),
      );
}

class PrintSet {
  final String module;
  final int recordId;
  final String docNo;
  final String status;
  final String docNameTh, docNameEn;
  final List<PrintSetItem> items;
  final List<PrintSetInfo> infos;
  final List<PrintSetLink> links;
  const PrintSet({
    required this.module,
    required this.recordId,
    required this.docNo,
    required this.status,
    required this.docNameTh,
    required this.docNameEn,
    required this.items,
    required this.infos,
    required this.links,
  });
  factory PrintSet.fromJson(Map<String, dynamic> j) {
    final o = Map<String, dynamic>.from(j['origin'] ?? {});
    return PrintSet(
      module: o['module'] ?? '',
      recordId: (o['record_id'] as num?)?.toInt() ?? 0,
      docNo: o['doc_no']?.toString() ?? '',
      status: o['status']?.toString() ?? '',
      docNameTh: o['doc_name_th']?.toString() ?? '',
      docNameEn: o['doc_name_en']?.toString() ?? '',
      items: ((j['items'] as List?) ?? []).map((e) => PrintSetItem.fromJson(Map<String, dynamic>.from(e))).toList(),
      infos: ((j['infos'] as List?) ?? []).map((e) => PrintSetInfo.fromJson(Map<String, dynamic>.from(e))).toList(),
      links: ((j['links'] as List?) ?? []).map((e) => PrintSetLink.fromJson(Map<String, dynamic>.from(e))).toList(),
    );
  }
}

/// ข้อมูลพิมพ์ของชุด: ต่อรายการ (source|key) = ข้อมูล 1 เอกสาร
class PrintSetData {
  final Map<String, dynamic> company;
  final Map<String, PrintDoc> docs;
  const PrintSetData({required this.company, required this.docs});
  factory PrintSetData.fromJson(Map<String, dynamic> j) => PrintSetData(
        company: Map<String, dynamic>.from(j['company'] ?? {}),
        docs: {
          for (final e in ((j['items'] as List?) ?? []).cast<Map>())
            '${e['source']}|${e['key']}': PrintDoc.fromJson(Map<String, dynamic>.from(e['doc'] ?? {})),
        },
      );
  PrintData dataFor(String id) => PrintData(company: company, docs: [if (docs[id] != null) docs[id]!]);
}

/// หน้าตั้งค่าชุดพิมพ์: รายการที่อาจอยู่ในชุดของประเภทเอกสาร (key = "<group>:<source>", checked = ค่าระบบ)
class PrintSetCandidate {
  final String key, group, source, nameTh, nameEn;
  final bool checked;
  final String? formCode, formNameTh, formNameEn;
  const PrintSetCandidate({required this.key, required this.group, required this.source, required this.nameTh, required this.nameEn,
      required this.checked, this.formCode, this.formNameTh, this.formNameEn});
  factory PrintSetCandidate.fromJson(Map<String, dynamic> j) => PrintSetCandidate(
        key: j['key']?.toString() ?? '',
        group: j['group']?.toString() ?? '',
        source: j['source']?.toString() ?? '',
        nameTh: j['name_th']?.toString() ?? '',
        nameEn: j['name_en']?.toString() ?? '',
        checked: j['checked'] == true,
        formCode: j['form_code']?.toString(),
        formNameTh: j['form_name_th']?.toString(),
        formNameEn: j['form_name_en']?.toString(),
      );
  String name(bool en) => en && nameEn.isNotEmpty ? nameEn : nameTh;
}

/// หน้าตั้งค่าชุดพิมพ์: 1 แถว = 1 ประเภทเอกสารของต้นทาง (module) — NET = doc_id 0
class PrintSetDocSetting {
  final String module, moduleNameTh, moduleNameEn, sysDocType, docCode, docNameTh, docNameEn;
  final int docId;
  final bool isActive;
  final List<PrintSetCandidate> items;
  bool autoOpen;
  Map<String, bool> ticks;
  String? updatedBy;
  DateTime? updatedAt;
  PrintSetDocSetting({required this.module, required this.moduleNameTh, required this.moduleNameEn, required this.sysDocType,
      required this.docCode, required this.docNameTh, required this.docNameEn, required this.docId, required this.isActive,
      required this.items, required this.autoOpen, required this.ticks, this.updatedBy, this.updatedAt});
  factory PrintSetDocSetting.fromJson(Map<String, dynamic> j) => PrintSetDocSetting(
        module: j['module']?.toString() ?? '',
        moduleNameTh: j['module_name_th']?.toString() ?? '',
        moduleNameEn: j['module_name_en']?.toString() ?? '',
        sysDocType: j['sys_doc_type']?.toString() ?? '',
        docCode: j['doc_code']?.toString() ?? '',
        docNameTh: j['doc_name_th']?.toString() ?? '',
        docNameEn: j['doc_name_en']?.toString() ?? '',
        docId: (j['doc_id'] as num?)?.toInt() ?? 0,
        isActive: j['is_active'] != false,
        items: ((j['items'] as List?) ?? []).map((e) => PrintSetCandidate.fromJson(Map<String, dynamic>.from(e))).toList(),
        autoOpen: j['auto_open'] == true,
        ticks: {for (final e in Map<String, dynamic>.from(j['ticks'] ?? {}).entries) if (e.value is bool) e.key: e.value as bool},
        updatedBy: j['updated_by']?.toString(),
        updatedAt: j['updated_at'] == null ? null : DateTime.tryParse(j['updated_at'].toString())?.toLocal(),
      );
  String moduleName(bool en) => en ? moduleNameEn : moduleNameTh;
  String docName(bool en) => en && docNameEn.isNotEmpty ? docNameEn : docNameTh;
  /// ค่าที่ใช้จริงของรายการ (ตั้งไว้ > ค่าระบบ)
  bool effective(PrintSetCandidate c) => ticks[c.key] ?? c.checked;
  /// ติ๊กที่ต่างจากค่าระบบ (เฉพาะรายการที่ยังอยู่ในชุด)
  int get customCount => items.where((c) => ticks.containsKey(c.key) && ticks[c.key] != c.checked).length;
  bool get isCustom => autoOpen || customCount > 0;
}

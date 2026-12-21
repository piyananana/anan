// lib/po/widgets/po_purchase_filter.dart — ตัวกรองชุดกลางของรายงานวิเคราะห์การจัดซื้อ (user 2026-12-21, ระยะ 2)
//   ผู้ขาย (ตัวกรองมาตรฐาน AP) · ประเภทธุรกิจ · สินค้า · คลัง · รายการ (สินค้า/ค่าใช้จ่าย) · ใบสั่งซื้อ (ผ่าน/ไม่ผ่าน) · แหล่งข้อมูล
//   ใช้กับ endpoint ที่อ่าน v_purchase_line (/po/purchase_analysis, /po/price_match) และ endpoint ที่ใช้เฉพาะตัวกรองผู้ขาย/สินค้า
//   PurchaseFilter.cards(...) คืนการ์ดตัวกรองตามที่เลือก · params() / label() / toPreset() / applyPreset()
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../ap/widgets/ap_report_kit.dart';
import '../../cd/services/cd_business_type_service.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../im/widgets/im_report_kit.dart';
import '../../sa/models/sa_company.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import 'po_report_kit.dart';

String _ymd(DateTime d, bool e) => e ? arDmy.format(d) : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year + 543}';
String purchaseYmd(DateTime d, bool e) => _ymd(d, e);

class PurchaseFilter {
  final ap = ApFilter();
  final im = ImFilter()..types.clear();
  final Set<int> wh = {}, bt = {};
  String kind = 'all', po = 'all';
  bool srcIm = true, srcAp = true, srcRecv = true;
  static List<ArLookup> btList = [];

  static Future<void> loadLookups() async {
    await Future.wait([ApFilter.loadLookups(), ImFilter.loadLookups()]);
    if (btList.isEmpty) {
      try {
        btList = [
          for (final b in await BusinessTypeService().fetchRows())
            if (b.id != null) ArLookup(b.id!, b.businessTypeCode, b.businessTypeNameThai, b.businessTypeNameEng)
        ];
      } catch (_) {}
    }
  }

  void dispose() {
    ap.dispose();
    im.dispose();
  }

  bool get anySource => srcIm || srcAp || srcRecv;

  /// [lines] = ส่ง line_kind/po_link/sources (endpoint บน v_purchase_line) · [items] = ส่งตัวกรองสินค้า
  Map<String, String> params({bool lines = true, bool items = true, bool vendorType = true}) => {
        ...ap.params(type: vendorType),
        if (items) ...im.params(branch: false, uom: false, warehouse: false),
        if (wh.isNotEmpty) 'warehouse_ids': wh.join(','),
        if (bt.isNotEmpty) 'business_type_ids': bt.join(','),
        if (lines) 'sources': [if (srcIm) 'IM', if (srcAp) 'AP', if (srcRecv) 'IM_RECV'].join(','),
        if (lines && kind != 'all') 'line_kind': kind,
        if (lines && po != 'all') 'po_link': po,
      };

  static String kindName(String k, bool e) => switch (k) {
        'item' => e ? 'Items only' : 'เฉพาะสินค้า',
        'expense' => e ? 'Expenses only' : 'เฉพาะค่าใช้จ่าย',
        _ => e ? 'Items and expenses' : 'สินค้าและค่าใช้จ่าย',
      };
  static String poName(String k, bool e) => switch (k) {
        'with' => e ? 'With PO' : 'ผ่านใบสั่งซื้อ',
        'without' => e ? 'Without PO' : 'ไม่ผ่านใบสั่งซื้อ',
        _ => e ? 'All' : 'ทั้งหมด',
      };

  String label(bool e, {bool lines = true, bool items = true}) => [
        ap.label(e),
        bt.isEmpty ? '' : '${e ? 'Business type' : 'ประเภทธุรกิจ'}: ${btList.where((x) => bt.contains(x.id)).map((x) => x.code).join(', ')}',
        if (items) im.label(e, warehouse: false),
        PoWarehouseCard.label2(wh, e),
        if (lines && kind != 'all') kindName(kind, e),
        if (lines && po != 'all') poName(po, e),
        if (lines && !(srcIm && srcAp && srcRecv))
          '${e ? 'Source' : 'แหล่งข้อมูล'}: ${[
            if (srcIm) e ? 'stock purchases billed' : 'ซื้อสินค้าที่ตั้งหนี้แล้ว',
            if (srcAp) e ? 'entered in AP' : 'บันทึกใน AP',
            if (srcRecv) e ? 'received, not billed' : 'รับของรอใบแจ้งหนี้',
          ].join(', ')}',
      ].where((s) => s.isNotEmpty).join('  |  ');

  Map<String, dynamic> toPreset() => {'ap': ap.toPreset(), 'im': im.toPreset(), 'wh': wh.toList(), 'bt': bt.toList(), 'k': kind, 'po': po, 'src': [srcIm, srcAp, srcRecv]};
  void applyPreset(Map<String, dynamic> p) {
    Set<int> ints(Object? v) => {...((v as List?) ?? const []).map((x) => (x as num).toInt())};
    if (p['ap'] is Map) ap.applyPreset(Map<String, dynamic>.from(p['ap'] as Map));
    if (p['im'] is Map) im.applyPreset(Map<String, dynamic>.from(p['im'] as Map));
    wh
      ..clear()
      ..addAll(ints(p['wh']));
    bt
      ..clear()
      ..addAll(ints(p['bt']));
    kind = const ['all', 'item', 'expense'].contains(p['k']) ? '${p['k']}' : 'all';
    po = const ['all', 'with', 'without'].contains(p['po']) ? '${p['po']}' : 'all';
    final src = (p['src'] as List?) ?? const [true, true, true];
    srcIm = src.isNotEmpty && src[0] == true;
    srcAp = src.length > 1 && src[1] == true;
    srcRecv = src.length > 2 && src[2] == true;
  }

  /// การ์ดตัวกรองเริ่มที่หมายเลข [no] — [extra] = การ์ดเพิ่มของรายงาน (ต่อท้ายก่อนการ์ดรายการ/แหล่งข้อมูล)
  List<Widget> cards({
    required int no,
    required bool isEnglish,
    required VoidCallback onChanged,
    bool businessType = true,
    bool items = true,
    bool lines = true,
    bool kindChoice = true,
    bool poChoice = true,
    bool vendorType = true,
    String? warehouseLabel,
  }) {
    final e = isEnglish;
    var n = no;
    void set(VoidCallback f) {
      f();
      onChanged();
    }

    return [
      ApFilterCard(filter: ap, no: n++, isEnglish: e, onChanged: onChanged, showType: vendorType),
      if (businessType)
        ReportFilterCard(no: n++, title: e ? 'Vendor classification' : 'จำแนกผู้ขาย', color: ImKit.gParty, children: [
          ReportLabel(e ? 'Business type' : 'ประเภทธุรกิจ'),
          btList.isEmpty
              ? Text(e ? '(none set up)' : '(ยังไม่ได้ตั้งค่า)', style: const TextStyle(fontSize: 12, color: ImKit.ink3))
              : Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final x in btList) ReportChip(x.label(e), bt.contains(x.id), () => set(() => bt.contains(x.id) ? bt.remove(x.id) : bt.add(x.id))),
                ]),
        ]),
      if (items) ImItemFilterCard(filter: im, no: n++, isEnglish: e, onChanged: onChanged, showCosting: false, showBrand: true),
      PoWarehouseCard(no: n++, isEnglish: e, selected: wh, onChanged: onChanged, label: warehouseLabel ?? (e ? 'Warehouse (stock purchases only)' : 'คลัง (เฉพาะซื้อสินค้า)')),
      if (lines)
        ReportFilterCard(no: n++, title: e ? 'Lines and sources' : 'รายการและแหล่งข้อมูล', color: ImKit.gMore, children: [
          if (kindChoice) ...[
            ReportLabel(e ? 'Lines' : 'รายการ'),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final k in const ['all', 'item', 'expense']) ReportChip(kindName(k, e), kind == k, () => set(() => kind = k)),
            ]),
          ],
          if (poChoice) ...[
            ReportLabel(e ? 'Purchase order' : 'ใบสั่งซื้อ'),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final k in const ['all', 'with', 'without']) ReportChip(poName(k, e), po == k, () => set(() => po = k)),
            ]),
          ],
          ReportLabel(e ? 'Data sources' : 'แหล่งข้อมูล'),
          ReportCheck(e ? 'Stock purchases billed (IM)' : 'ซื้อสินค้าที่ตั้งหนี้แล้ว (IM)', srcIm, (v) => set(() => srcIm = v)),
          ReportCheck(e ? 'Bills entered in AP' : 'ใบตั้งหนี้/ลดหนี้ที่บันทึกใน AP', srcAp, (v) => set(() => srcAp = v), hint: e ? 'expenses, services, consignment settlement' : 'ค่าใช้จ่าย งานบริการ ตัดฝากขาย'),
          ReportCheck(e ? 'Received, not yet billed' : 'รับของแล้วรอใบแจ้งหนี้', srcRecv, (v) => set(() => srcRecv = v), hint: e ? 'valued at the price entered on receipt' : 'มูลค่าตามราคาที่กรอกตอนรับ'),
        ]),
    ];
  }
}

/// การ์ดช่วงวันที่พร้อมปุ่มลัด (12 เดือนล่าสุด / ต้นปี / ทั้งปีก่อน / 3 เดือน / เดือนนี้)
class PurchasePeriodCard extends StatelessWidget {
  final int no;
  final bool isEnglish;
  final String label;
  final DateTime from, to;
  final void Function(DateTime from, DateTime to) onChanged;
  const PurchasePeriodCard({super.key, required this.no, required this.isEnglish, required this.label, required this.from, required this.to, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final e = isEnglish;
    final n = DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    final presets = <(String, DateTime, DateTime)>[
      (e ? 'Last 12 months' : '12 เดือนล่าสุด', DateTime(n.year - 1, n.month, n.day + 1), today),
      (e ? 'Year to date' : 'ต้นปีถึงวันนี้', DateTime(n.year, 1, 1), today),
      (e ? 'Last full year' : 'ทั้งปีก่อน', DateTime(n.year - 1, 1, 1), DateTime(n.year - 1, 12, 31)),
      (e ? 'Last 3 months' : '3 เดือนล่าสุด', DateTime(n.year, n.month - 3, n.day + 1), today),
      (e ? 'Month to date' : 'ต้นเดือนถึงวันนี้', DateTime(n.year, n.month, 1), today),
    ];
    return ReportFilterCard(no: no, title: e ? 'Period' : 'ช่วงเวลา', color: ImKit.gDoc, children: [
      ReportLabel(label),
      Row(children: [
        Expanded(child: ArDateField(e ? 'From' : 'ตั้งแต่', from, (d) => onChanged(d ?? from, to))),
        const SizedBox(width: 6),
        Expanded(child: ArDateField(e ? 'To' : 'ถึง', to, (d) => onChanged(from, d ?? to))),
      ]),
      Wrap(spacing: 4, runSpacing: 4, children: [
        for (final p in presets) ReportChip(p.$1, from == p.$2 && to == p.$3, () => onChanged(p.$2, p.$3)),
      ]),
    ]);
  }
}

/// ฐานของหน้ารายงานวิเคราะห์การจัดซื้อระยะ 2 — โหลดค่าอ้างอิง/บริษัท/ผู้ใช้ ห่อการประมวลผล และโครงหน้า ReportShell
abstract class PurchaseReportState<T extends StatefulWidget> extends State<T> {
  final pf = PurchaseFilter();
  Company? company;
  String userName = '';
  bool loading = true, generating = false, generated = false;
  String? error;
  bool isEnglish = false;
  int version = 0;
  String runCond = '';
  late DateTime from = DateTime(DateTime.now().year - 1, DateTime.now().month, DateTime.now().day + 1), to = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    pf.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      userName = (await AuthService().getAuthHeader())['UserName'] ?? '';
      company = await CompanyService().fetchCompany();
      await PurchaseFilter.loadLookups();
    } catch (ex) {
      error = ex.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => loading = false);
  }

  void snack(String msg, {Color color = Colors.red}) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg), backgroundColor: color));

  /// ตรวจช่วงวันที่ + แหล่งข้อมูล แล้วเรียก [run] — [run] ทำ setState ผลลัพธ์เอง
  Future<void> generate(Future<void> Function() run, {bool checkDates = true, bool checkSources = false}) async {
    final e = isEnglish;
    if (checkSources && !pf.anySource) return snack(e ? 'Choose at least one data source' : 'เลือกแหล่งข้อมูลอย่างน้อย 1 แหล่ง');
    if (checkDates && to.isBefore(from)) return snack(e ? 'The start date is after the end date' : 'วันที่เริ่มต้องไม่เกินวันที่สิ้นสุด');
    setState(() => generating = true);
    try {
      await run();
      if (mounted) {
        setState(() {
          generated = true;
          version++;
        });
      }
    } catch (ex) {
      if (mounted) snack(ex.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => generating = false);
    }
  }

  void bump(VoidCallback f) => setState(() {
        f();
        version++;
      });

  String periodLabel(bool e, {String? prefix}) => '${prefix ?? (e ? 'Date' : 'วันที่')} ${_ymd(from, e)} - ${_ymd(to, e)}';

  Widget periodCard(int no, String label) => PurchasePeriodCard(
      no: no,
      isEnglish: isEnglish,
      label: label,
      from: from,
      to: to,
      onChanged: (a, b) => setState(() {
            from = a;
            to = b;
          }));

  /// โครงหน้า: [titleTh]/[titleEn] ใช้เมื่อไม่ได้เปิดจากเมนู · [result] สร้างเมื่อประมวลผลแล้ว
  Widget shell(BuildContext context, {required String titleTh, required String titleEn, required List<Widget> Function(bool e) filters, required Widget Function(bool e, String title, bool canPrint, bool canExport) result, Future<void> Function()? onGenerate}) {
    final e = context.watch<LanguageProvider>().isEnglish;
    isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? titleEn : titleTh));
    return Scaffold(
      appBar: AppBar(title: const MenuTitle(), backgroundColor: ScreenTheme.of(context).bar, foregroundColor: Colors.white),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : error != null
              ? Center(child: Text(error!, style: const TextStyle(color: ImKit.red)))
              : ReportShell(
                  title: title,
                  condition: generated ? runCond : '',
                  generating: generating,
                  onGenerate: onGenerate ?? () {},
                  filters: filters(e),
                  body: !generated
                      ? Center(child: Text(e ? 'Choose conditions and press Generate' : 'เลือกเงื่อนไขแล้วกด "ประมวลผล"', style: const TextStyle(color: ImKit.ink2)))
                      : result(e, title, menu?.canPrint ?? true, menu?.canExport ?? true),
                ),
    );
  }
}

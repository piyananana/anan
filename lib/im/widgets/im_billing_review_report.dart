// lib/im/widgets/im_billing_review_report.dart — รายงาน GR / DLN รอตั้งหนี้ บนชุดรายงานกลาง (user 2026-12-02, project_im_redesign_parts ส่วนที่ 1)
//   ใช้ร่วม 2 หน้า: ImGrBillingReportScreen (GR '12' รอตั้งหนี้ AP) / ImDlnBillingReportScreen (DLN '32' รอตั้งหนี้ AR)
//   ซ้าย: ณ วันที่ / ช่วงวันที่เอกสาร / ผู้ขายหรือลูกค้า (หลายราย) + สถานะ + ค้างเกิน N วัน / คลังและสาขาของเอกสาร / เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป + ตารางจัดกลุ่มตามผู้ขาย/ลูกค้า / PDF / Excel
//   backend: GET /im_transaction/gr_billing_report | dln_billing_report (+ vendor_ids/customer_ids, warehouse_ids, branch_ids)
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../ap/services/ap_vendor_service.dart';
import '../../ar/services/ar_customer_service.dart';
import '../../sa/models/sa_company.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import 'im_master_kit.dart';
import 'im_report_kit.dart';

class ImBillingReviewReport extends StatefulWidget {
  final bool isGr; // true = GR รอตั้งหนี้ (ผู้ขาย), false = DLN รอตั้งหนี้ (ลูกค้า)
  const ImBillingReviewReport({super.key, required this.isGr});
  @override
  State<ImBillingReviewReport> createState() => _State();
}

class _State extends State<ImBillingReviewReport> {
  final _f = ImFilter();
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  DateTime _asOf = DateTime.now();
  DateTime? _from, _to;
  final Map<int, String> _parties = {}; // id -> รหัส
  String _status = ''; // '' = ทั้งสอง / pending / Posted
  int _overDays = 0;

  List<Map<String, dynamic>> _groups = [];
  String _runCond = '';
  int _version = 0;

  bool get _gr => widget.isGr;
  String get _pending => _gr ? 'Received' : 'Delivered';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _f.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      _userName = (await AuthService().getAuthHeader())['UserName'] ?? '';
      _company = await CompanyService().fetchCompany();
      await ImFilter.loadLookups();
    } catch (ex) {
      _error = ex.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _pickParties() async {
    final e = _isEnglish;
    List<(int, String, String)> all = [];
    try {
      all = _gr
          ? [for (final v in await ApVendorService().fetchRows()) if (v.id != null) (v.id!, v.vendorCode, e && (v.vendorNameEn ?? '').isNotEmpty ? v.vendorNameEn! : v.vendorNameTh)]
          : [for (final c in await ArCustomerService().fetchRows()) if (c.id != null) (c.id!, c.customerCode, e && (c.customerNameEn ?? '').isNotEmpty ? c.customerNameEn! : c.customerNameTh)];
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex'), backgroundColor: Colors.red));
      return;
    }
    if (!mounted) return;
    final sel = Map<int, String>.from(_parties);
    var q = '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          final shown = all.where((x) => '${x.$2} ${x.$3}'.toLowerCase().contains(q.toLowerCase())).take(300).toList();
          return AlertDialog(
            title: Text(_gr ? (e ? 'Select vendors' : 'เลือกผู้ขาย') : (e ? 'Select customers' : 'เลือกลูกค้า')),
            content: SizedBox(
              width: 520,
              height: 460,
              child: Column(children: [
                TextField(
                  autofocus: true,
                  decoration: InputDecoration(hintText: e ? 'Search code / name' : 'ค้นหา รหัส / ชื่อ', prefixIcon: const Icon(Icons.search), border: const OutlineInputBorder(), isDense: true),
                  onChanged: (v) => set(() => q = v),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: ListView(children: [
                    for (final x in shown)
                      CheckboxListTile(
                        dense: true,
                        value: sel.containsKey(x.$1),
                        title: Text('${x.$2}  ${x.$3}', style: const TextStyle(fontSize: 13)),
                        onChanged: (v) => set(() => v == true ? sel[x.$1] = x.$2 : sel.remove(x.$1)),
                      ),
                  ]),
                ),
              ]),
            ),
            actions: [
              TextButton(onPressed: () => set(sel.clear), child: Text(e ? 'Clear' : 'ล้าง')),
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(e ? 'OK' : 'ตกลง')),
            ],
          );
        },
      ),
    );
    if (ok == true) {
      setState(() => _parties
        ..clear()
        ..addAll(sel));
    }
  }

  Future<void> _generate() async {
    setState(() => _generating = true);
    try {
      final j = await imReportGet(_gr ? 'im_transaction/gr_billing_report' : 'im_transaction/dln_billing_report', {
        'as_of_date': arYmd.format(_asOf),
        if (_from != null) 'date_from': arYmd.format(_from!),
        if (_to != null) 'date_to': arYmd.format(_to!),
        if (_parties.isNotEmpty) (_gr ? 'vendor_ids' : 'customer_ids'): _parties.keys.join(','),
        if (_status.isNotEmpty) 'status': _status == 'pending' ? _pending : 'Posted',
        ..._f.params(items: false, uom: false),
      });
      if (!mounted) return;
      final e = _isEnglish;
      setState(() {
        _groups = [for (final x in (j as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        _generated = true;
        _runCond = [
          '${e ? 'As of' : 'ณ'} ${arDmy.format(_asOf)}',
          if (_from != null || _to != null) '${_from == null ? '' : arDmy.format(_from!)} - ${_to == null ? '' : arDmy.format(_to!)}',
          if (_parties.isNotEmpty) _parties.values.join(', '),
          if (_status.isNotEmpty) _status == 'pending' ? (e ? 'awaiting billing' : 'รอตั้งหนี้') : (e ? 'billed' : 'ตั้งหนี้แล้ว'),
          if (_overDays > 0) '${e ? 'outstanding >' : 'ค้างเกิน'} $_overDays ${e ? 'days' : 'วัน'}',
          _f.label(e, items: false),
        ].where((s) => s.isNotEmpty).join('  |  ');
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Map<String, dynamic> _presetNow() => {..._f.toPreset(), 'p': {for (final x in _parties.entries) '${x.key}': x.value}, 'st': _status, 'od': _overDays};
  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      _f.applyPreset(p);
      _parties
        ..clear()
        ..addAll({for (final x in (p['p'] is Map ? Map<String, dynamic>.from(p['p'] as Map) : const <String, dynamic>{}).entries) int.parse(x.key): '${x.value}'});
      _status = '${p['st'] ?? ''}';
      _overDays = (p['od'] as num?)?.toInt() ?? 0;
    });
    _generate();
  }

  List<Widget> _filters(bool e) => [
        ReportFilterCard(no: 1, title: e ? 'Dates' : 'วันที่', color: ImKit.gDoc, children: [
          ReportLabel(e ? 'Days outstanding as of' : 'นับวันค้าง ณ วันที่'),
          ArDateField('', _asOf, (d) => setState(() => _asOf = d ?? _asOf)),
          ReportLabel(_gr ? (e ? 'Receipt date from – to' : 'วันที่รับสินค้า ตั้งแต่ – ถึง') : (e ? 'Delivery date from – to' : 'วันที่ส่งสินค้า ตั้งแต่ – ถึง')),
          Row(children: [
            Expanded(child: ArDateField(e ? 'From' : 'ตั้งแต่', _from, (d) => setState(() => _from = d), clearable: true)),
            const SizedBox(width: 6),
            Expanded(child: ArDateField(e ? 'To' : 'ถึง', _to, (d) => setState(() => _to = d), clearable: true)),
          ]),
        ]),
        ReportFilterCard(no: 2, title: _gr ? (e ? 'Vendors' : 'ผู้ขาย') : (e ? 'Customers' : 'ลูกค้า'), color: ImKit.gParty, children: [
          Row(children: [
            Expanded(
                child: Text(_parties.isEmpty ? (_gr ? (e ? 'All vendors' : 'ทุกผู้ขาย') : (e ? 'All customers' : 'ทุกลูกค้า')) : _parties.values.join(', '),
                    maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5))),
            OutlinedButton(onPressed: _pickParties, child: Text(e ? 'Select' : 'เลือก')),
          ]),
          ReportLabel(e ? 'Status' : 'สถานะ'),
          ReportSeg<String>(
              options: [('', e ? 'All' : 'ทั้งหมด'), ('pending', e ? 'Awaiting billing' : 'รอตั้งหนี้'), ('Posted', e ? 'Billed' : 'ตั้งหนี้แล้ว')], value: _status, onChanged: (v) => setState(() => _status = v)),
          ReportLabel(e ? 'Outstanding more than' : 'ค้างเกิน'),
          ReportSeg<int>(options: [(0, e ? 'All' : 'ทั้งหมด'), (30, e ? '30 days' : '30 วัน'), (60, e ? '60 days' : '60 วัน'), (90, e ? '90 days' : '90 วัน')], value: _overDays, onChanged: (v) => setState(() {
                _overDays = v;
                _version++;
              })),
        ]),
        ImWarehouseFilterCard(filter: _f, no: 3, isEnglish: e, showUom: false, branchLabel: e ? 'Branch of the document (your branches)' : 'สาขาของเอกสาร (เฉพาะที่มีสิทธิ์)', onChanged: () => setState(() {})),
        ReportFilterCard(no: 4, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: _gr ? 'im_gr_billing' : 'im_dln_billing', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final fallback = _gr ? (e ? 'GR Awaiting Billing' : 'รายงาน GR รอตั้งหนี้') : (e ? 'DLN Awaiting Billing' : 'รายงาน DLN รอตั้งหนี้');
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? fallback);
    return Scaffold(
      appBar: AppBar(title: const MenuTitle(), backgroundColor: ScreenTheme.of(context).bar, foregroundColor: Colors.white),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text(_error!, style: const TextStyle(color: ImKit.red)))
              : ReportShell(
                  title: title,
                  condition: _generated ? _runCond : '',
                  generating: _generating,
                  onGenerate: _generate,
                  filters: _filters(e),
                  body: !_generated
                      ? Center(child: Text(e ? 'Choose conditions and press Generate' : 'เลือกเงื่อนไขแล้วกด "ประมวลผล"', style: const TextStyle(color: ImKit.ink2)))
                      : _result(e, title, menu?.canPrint ?? true, menu?.canExport ?? true),
                ),
    );
  }

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final rows = <ArRow>[];
    var nDoc = 0, nPending = 0, nOver30 = 0;
    double base = 0, extra = 0, over30 = 0;
    final parties = <dynamic>{};
    for (final g in _groups) {
      final docs = [
        for (final d in (g['documents'] as List? ?? const []))
          if (_overDays == 0 || ((d as Map)['days_outstanding'] as num? ?? -1) > _overDays) Map<String, dynamic>.from(d as Map),
      ];
      if (docs.isEmpty) continue;
      parties.add(g[_gr ? 'vendor_id' : 'customer_id']);
      double gb = 0, gx = 0;
      final detail = <ArRow>[];
      for (final d in docs) {
        nDoc++;
        final pending = d['status'] == _pending;
        final days = (d['days_outstanding'] as num?)?.toInt();
        final b = arNum(_gr ? d['stock_value'] : d['cogs_value']);
        final x = _gr ? arNum(d['variance_value']) : arNum(pending ? d['estimated_revenue'] : d['billed_revenue']);
        gb += b;
        gx += x;
        if (pending) {
          nPending++;
          if ((days ?? 0) > 30) {
            nOver30++;
            over30 += b;
          }
        }
        detail.add(ArRow(ArRowKind.detail, [
          '${d['doc_no']}',
          arDate(d['doc_date']),
          '${d['warehouse_code'] ?? ''}',
          '${d['ref_no'] ?? ''}',
          pending ? days : null,
          b,
          x,
          pending ? (_gr ? (e ? 'Received' : 'รับสินค้าแล้ว') : (e ? 'Delivered' : 'ส่งสินค้าแล้ว')) : (e ? 'Billed' : 'ตั้งหนี้แล้ว'),
        ], indent: 1, color: pending && (days ?? 0) > 30 ? ImKit.red : null));
      }
      base += gb;
      extra += gx;
      rows.add(ArRow(ArRowKind.group, ['${g[_gr ? 'vendor_code' : 'customer_code'] ?? ''}  ${g[_gr ? 'vendor_name_th' : 'customer_name_th'] ?? (e ? '(no name)' : '(ไม่ระบุชื่อ)')}  (${docs.length})', '', '', '', null, gb, gx, '']));
      rows.addAll(detail);
    }
    rows.add(ArRow(ArRowKind.total, [e ? 'Grand total ($nDoc documents)' : 'รวมทั้งสิ้น ($nDoc เอกสาร)', '', '', '', null, base, extra, '']));
    final kpis = [
      ImKpi(_gr ? (e ? 'GR awaiting billing' : 'GR ค้างตั้งหนี้') : (e ? 'DLN awaiting billing' : 'DLN ค้างตั้งหนี้'), '$nPending',
          _gr ? (e ? '${parties.length} vendors' : '${parties.length} ผู้ขาย') : (e ? '${parties.length} customers' : '${parties.length} ลูกค้า')),
      ImKpi(_gr ? (e ? 'Stock value' : 'มูลค่าสต็อก') : (e ? 'Cost of sales' : 'ต้นทุนขาย'), arMoney.format(base), ''),
      ImKpi(e ? 'Outstanding > 30 days' : 'ค้างเกิน 30 วัน', '$nOver30', arMoney.format(over30), warn: nOver30 > 0, onTap: () => setState(() {
            _overDays = 30;
            _version++;
          })),
      ImKpi(_gr ? (e ? 'Price variance' : 'ส่วนต่างราคา') : (e ? 'Sales value (estimated / billed)' : 'มูลค่าขาย (ประมาณ / ตั้งหนี้)'), arMoney.format(extra),
          _gr ? (e ? 'billed vs stock cost' : 'ราคาตั้งหนี้เทียบต้นทุนสต็อก') : (e ? 'from document prices' : 'ตามราคาในเอกสาร')),
    ];
    return ArReportResult(
      key: ValueKey(_gr ? 'imgr' : 'imdln'),
      kpis: kpis,
      cols: [
        ArCol(_gr ? (e ? 'Vendor / doc no.' : 'ผู้ขาย / เลขที่') : (e ? 'Customer / doc no.' : 'ลูกค้า / เลขที่'), 10),
        ArCol(e ? 'Date' : 'วันที่', 3),
        ArCol(e ? 'Warehouse' : 'คลัง', 2.6),
        ArCol(e ? 'Ref. no.' : 'เลขที่อ้างอิง', 3.4),
        ArCol(e ? 'Days' : 'ค้าง (วัน)', 2.2, fmt: ArFmt.int),
        ArCol(_gr ? (e ? 'Stock value' : 'มูลค่าสต็อก') : (e ? 'Cost of sales' : 'ต้นทุนขาย'), 4, fmt: ArFmt.money),
        ArCol(_gr ? (e ? 'Price variance' : 'ส่วนต่างราคา') : (e ? 'Sales value' : 'มูลค่าขาย'), 4, fmt: ArFmt.money),
        ArCol(e ? 'Status' : 'สถานะ', 3.4),
      ],
      rows: rows,
      title: title,
      fileTh: _gr ? 'GR รอตั้งหนี้' : 'DLN รอตั้งหนี้',
      fileEn: _gr ? 'ImGrAwaitingBilling' : 'ImDlnAwaitingBilling',
      condition: _runCond,
      summary: e ? '$nDoc documents · ${arMoney.format(base)}' : '$nDoc เอกสาร · ${arMoney.format(base)}',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      emptyText: e ? 'No documents' : 'ไม่มีเอกสาร',
    );
  }
}

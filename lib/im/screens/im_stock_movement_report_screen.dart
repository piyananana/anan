// lib/im/screens/im_stock_movement_report_screen.dart — บัญชีคุมสินค้า (Stock card) บนชุดรายงานกลาง (user 2026-12-02, project_im_redesign_parts ส่วนที่ 1)
//   ซ้าย: ช่วงวันที่ / สินค้า (ตัวกรองมาตรฐาน IM) / คลังและสาขา + หน่วย / การแสดงผล / เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป (ยกมา รับ จ่าย ยกไป ร่างค้าง) + ตาราง คลัง > สินค้า (ยอดยกมา → รายการ → คงเหลือสะสม) / PDF / Excel
//   backend: GET /im_stock_movement_report — รวมยอดยกมาที่นำเข้า (แก้ 2026-12-02 เดิมไม่นับ)
//   วิเคราะห์ต้นทุน ระยะ A4 (user 2026-12-22, project_inventory_costing_design): แสดงมูลค่า = เพิ่ม ต้นทุน/หน่วยของรายการ (มูลค่า ÷ จำนวน)
//     และ % ที่ต้นทุนเฉลี่ยคงเหลือเปลี่ยนจากแถวก่อน · ระบายแถวที่เปลี่ยนเกินเกณฑ์ (5/10/20%) เพื่อหาว่าต้นทุนเปลี่ยนเพราะรายการไหน
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../sa/models/sa_company.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../widgets/im_master_kit.dart';
import '../widgets/im_report_kit.dart';

import '../models/im_uom.dart';
class ImStockMovementReportScreen extends StatefulWidget {
  const ImStockMovementReportScreen({super.key});
  @override
  State<ImStockMovementReportScreen> createState() => _State();
}

class _State extends State<ImStockMovementReportScreen> {
  final _f = ImFilter();
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  late DateTime _from = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _to = DateTime.now();
  bool _showValue = true;
  bool _hideIdle = true;
  double _jump = 10; // เกณฑ์ % ต้นทุนเฉลี่ยเปลี่ยน

  List<Map<String, dynamic>> _rows = [];
  int _drafts = 0;
  String _runCond = '';
  int _version = 0;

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

  Future<void> _generate() async {
    setState(() => _generating = true);
    try {
      final range = {'date_from': arYmd.format(_from), 'date_to': arYmd.format(_to)};
      final j = await imReportGet('im_stock_movement_report', {...range, ..._f.params()});
      final d = await imPendingDrafts({...range, ..._f.params(uom: false, items: false)});
      if (!mounted) return;
      final e = _isEnglish;
      setState(() {
        _rows = [for (final x in (j as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        _drafts = d;
        _generated = true;
        _runCond = ['${arDmy.format(_from)} - ${arDmy.format(_to)}', _f.label(e)].where((s) => s.isNotEmpty).join('  |  ');
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Map<String, dynamic> _presetNow() => {..._f.toPreset(), 'val': _showValue, 'idle': _hideIdle, 'jump': _jump};
  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      _f.applyPreset(p);
      _showValue = p['val'] != false;
      _hideIdle = p['idle'] != false;
      _jump = const [5.0, 10.0, 20.0].contains((p['jump'] as num?)?.toDouble()) ? (p['jump'] as num).toDouble() : 10;
    });
    _generate();
  }

  List<Widget> _filters(bool e) => [
        ArDateRangeCard(no: 1, isEnglish: e, label: e ? 'Date range' : 'ช่วงวันที่', from: _from, to: _to, onChanged: (a, b) => setState(() {
              _from = a;
              _to = b;
            })),
        ImItemFilterCard(filter: _f, no: 2, isEnglish: e, onChanged: () => setState(() {})),
        ImWarehouseFilterCard(filter: _f, no: 3, isEnglish: e, onChanged: () => setState(() {})),
        ReportFilterCard(no: 4, title: e ? 'Display' : 'การแสดงผล', color: ImKit.gMore, children: [
          ReportLabel(e ? 'Show' : 'แสดง'),
          ReportSeg<bool>(options: [(false, e ? 'Quantity' : 'จำนวน'), (true, e ? 'Quantity + value' : 'จำนวน + มูลค่า')], value: _showValue, onChanged: (v) => setState(() {
                _showValue = v;
                _version++;
              })),
          ReportCheck(e ? 'Hide items without movements and zero balance' : 'ซ่อนสินค้าที่ไม่มีรายการและยอดเป็นศูนย์', _hideIdle, (v) => setState(() {
                _hideIdle = v;
                _version++;
              })),
          if (_showValue) ...[
            ReportLabel(e ? 'Flag average cost changes over' : 'ระบายเมื่อต้นทุนเฉลี่ยเปลี่ยนเกิน'),
            ReportSeg<double>(options: const [(5.0, '5%'), (10.0, '10%'), (20.0, '20%')], value: _jump, onChanged: (v) => setState(() {
                  _jump = v;
                  _version++;
                })),
          ],
        ]),
        ReportFilterCard(no: 5, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'im_stock_card', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Stock Card' : 'บัญชีคุมสินค้า'));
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
    // แถวจาก backend: หนึ่งแถวต่อรายการ (การ์ดว่าง = แถวเดียวที่ doc_no เป็น null) เรียง คลัง > กลุ่ม > สินค้า > วันที่
    final cards = <String, List<Map<String, dynamic>>>{};
    for (final r in _rows) {
      cards.putIfAbsent('${r['warehouse_id']}|${r['item_id']}', () => []).add(r);
    }
    final rows = <ArRow>[];
    double open = 0, rcv = 0, iss = 0, close = 0, rcvQ = 0, issQ = 0;
    var nCards = 0, nLines = 0, nJumps = 0;
    String? wh;
    for (final c in cards.values) {
      final f = c.first;
      final lines = c.where((x) => x['doc_no'] != null).toList();
      final last = lines.isEmpty ? null : lines.last;
      final closeQ = last == null ? arNum(f['opening_qty']) : arNum(last['running_qty']);
      final closeV = last == null ? arNum(f['opening_value']) : arNum(last['running_value']);
      if (_hideIdle && lines.isEmpty && closeQ.abs() < 0.0000005) continue;
      if (wh != '${f['warehouse_code']}') {
        wh = '${f['warehouse_code']}';
        rows.add(ArRow(ArRowKind.group, ['${e ? 'Warehouse' : 'คลัง'} $wh  ${imName(f, 'warehouse_name_th', 'warehouse_name_en', e)}', '', null, null, null, null, null, null, null]));
      }
      nCards++;
      final name = imName(f, 'item_name_th', 'item_name_en', e);
      open += arNum(f['opening_value']);
      close += closeV;
      rows.add(ArRow(ArRowKind.sub, [
        '${f['item_code']}  $name  (${uomNameOf(f, e)})',
        e ? 'Opening' : 'ยอดยกมา',
        null,
        null,
        arNum(f['opening_qty']),
        null,
        arNum(f['opening_qty']).abs() > 0.0000005 ? arNum(f['opening_value']) / arNum(f['opening_qty']) : null,
        null,
        arNum(f['opening_value']),
      ], indent: 1, customerCode: '${f['item_id']}', customerName: '${f['item_code']}  $name'));
      double? prevAvg = arNum(f['opening_qty']).abs() > 0.0000005 ? arNum(f['opening_value']) / arNum(f['opening_qty']) : null;
      for (final r in lines) {
        nLines++;
        final q = arNum(r['qty']);
        final v = arNum(r['total_value_lc']);
        if (q > 0) {
          rcvQ += q;
          rcv += v;
        } else {
          issQ += -q;
          iss += -v;
        }
        final rq = arNum(r['running_qty']);
        final avg = rq.abs() > 0.0000005 ? arNum(r['running_value']) / rq : null;
        // % เปลี่ยนของต้นทุนเฉลี่ยคงเหลือเทียบแถวก่อน (มีทั้งสองค่าและค่าก่อนไม่ใช่ 0)
        final chg = avg != null && prevAvg != null && prevAvg.abs() > 0.000001 ? (avg / prevAvg - 1) * 100 : null;
        if (chg != null && chg.abs() > _jump) nJumps++;
        if (avg != null) prevAvg = avg;
        rows.add(ArRow(ArRowKind.detail, [
          '${arDate(r['doc_date'])}  ${r['doc_no']}${r['lot_no'] != null ? '  ${e ? 'lot' : 'ล็อต'} ${r['lot_no']}' : ''}${r['serial_no'] != null ? '  S/N ${r['serial_no']}' : ''}${r['is_free'] == true ? (e ? '  (free)' : '  (ของแถม)') : ''}',
          imDocName(r, e),
          q > 0 ? q : null,
          q < 0 ? -q : null,
          rq,
          q.abs() > 0.0000005 ? (v / q).abs() : null,
          avg,
          chg != null && chg.abs() >= 0.005 ? chg : null,
          arNum(r['running_value']),
        ], indent: 2, color: r['sys_doc_type'] == 'OB' ? ImKit.blue : null));
      }
    }
    rows.add(ArRow(ArRowKind.total, [e ? 'Grand total ($nCards cards, $nLines lines)' : 'รวมทั้งสิ้น ($nCards การ์ด $nLines รายการ)', '', null, null, null, null, null, null, close]));
    final cols = [
      ArCol(e ? 'Warehouse / item / date · doc no.' : 'คลัง / สินค้า / วันที่ · เลขที่', 12),
      ArCol(e ? 'Type' : 'ประเภท', 4.5),
      ArCol(e ? 'In' : 'รับ', 3, fmt: ArFmt.qty),
      ArCol(e ? 'Out' : 'จ่าย', 3, fmt: ArFmt.qty),
      ArCol(e ? 'Balance' : 'คงเหลือ', 3.2, fmt: ArFmt.qty, blankZero: false),
      if (_showValue) ArCol(e ? 'Line unit cost' : 'ต้นทุนรายการ/หน่วย', 3.4, fmt: ArFmt.money),
      if (_showValue) ArCol(e ? 'Average cost' : 'ต้นทุนเฉลี่ยคงเหลือ', 3.6, fmt: ArFmt.money),
      if (_showValue) ArCol(e ? 'Avg change %' : 'เปลี่ยน %', 2.4, fmt: ArFmt.pct),
      if (_showValue) ArCol(e ? 'Balance value' : 'มูลค่าคงเหลือ', 4.2, fmt: ArFmt.money, blankZero: false),
    ];
    final shown = _showValue ? rows : [for (final r in rows) ArRow(r.kind, r.cells.take(5).toList(), indent: r.indent, customerCode: r.customerCode, customerName: r.customerName, color: r.color)];
    final kpis = [
      ImKpi(e ? 'Opening' : 'ยอดยกมา', arMoney.format(open), arDmy.format(_from)),
      ImKpi(e ? 'In' : 'รับ', arMoney.format(rcv), '${e ? 'qty' : 'จำนวน'} ${imQty(rcvQ)}'),
      ImKpi(e ? 'Out' : 'จ่าย', arMoney.format(iss), '${e ? 'qty' : 'จำนวน'} ${imQty(issQ)}'),
      ImKpi(e ? 'Closing' : 'ยอดยกไป', arMoney.format(close), arDmy.format(_to)),
      ImKpi(e ? 'Draft IM documents' : 'เอกสารร่างค้าง', '$_drafts', e ? 'not in these figures' : 'ไม่อยู่ในยอด', warn: _drafts > 0),
      if (_showValue)
        ImKpi(e ? 'Average cost jumps' : 'ต้นทุนเฉลี่ยเปลี่ยนมาก', '$nJumps', '${e ? 'lines over' : 'รายการที่เปลี่ยนเกิน'} ${_jump.toStringAsFixed(0)}%', warn: nJumps > 0),
    ];
    return ArReportResult(
      key: const ValueKey('imcard'),
      kpis: kpis,
      cols: cols,
      rows: shown,
      title: title,
      fileTh: 'บัญชีคุมสินค้า',
      fileEn: 'ImStockCard',
      condition: _runCond,
      summary: e ? '$nCards cards · closing ${arMoney.format(close)}' : '$nCards การ์ด · ยอดยกไป ${arMoney.format(close)}',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      groupsCollapsible: true,
      cellBg: !_showValue
          ? null
          : (ri, ci) {
              if (ci != 7 || ri >= shown.length) return null;
              final c = shown[ri].cells[7];
              return c is double && c.abs() > _jump ? const Color(0xFFFBE3E1) : null;
            },
      emptyText: e ? 'No movements in this period' : 'ไม่มีความเคลื่อนไหวในช่วงนี้',
      onCustomer: (id, name) {
        final i = int.tryParse(id);
        if (i != null) {
          showImStockCard(context, itemId: i, code: name.split('  ').first, name: name.split('  ').skip(1).join(' '), from: _from, to: _to, warehouses: _f.warehouses, isEnglish: e);
        }
      },
    );
  }
}

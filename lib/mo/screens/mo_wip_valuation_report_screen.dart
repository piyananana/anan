// lib/mo/screens/mo_wip_valuation_report_screen.dart — มูลค่างานระหว่างผลิต ณ วันที่ บนชุดรายงานกลาง
// (user 2026-12-04, project_mo_redesign_parts ส่วนที่ 1 ข้อ 2)
//   ซ้าย: ณ วันที่ · สินค้าผลิต · คลัง · เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป (WIP ตามใบสั่งผลิต ยอดบัญชี ผลต่าง ค้างนาน) + ตาราง/PDF/Excel
//     ยอดของใบสั่งผลิตคำนวณจากเอกสาร ณ วันที่ (เบิก + บันทึกเวลา/โสหุ้ย − รับเข้าคลัง; ปิดก่อนวันที่ = 0) ให้เป็นวันเดียวกับยอดบัญชี
//     + กลุ่ม "รายการในบัญชี WIP ที่ไม่ได้มาจากใบสั่งผลิต" (สาเหตุของผลต่าง)
//   backend: GET /mo_header/report/wip_valuation (controllers/mo/moReportController.js)
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../im/widgets/im_report_kit.dart';
import '../../po/widgets/po_report_kit.dart' show PoWarehouseCard;
import '../../sa/models/sa_company.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../widgets/mo_report_kit.dart';

class MoWipValuationReportScreen extends StatefulWidget {
  const MoWipValuationReportScreen({super.key});
  @override
  State<MoWipValuationReportScreen> createState() => _State();
}

class _State extends State<MoWipValuationReportScreen> {
  final _im = ImFilter()..types.clear();
  final Set<int> _wh = {};
  final _ageCtrl = TextEditingController(text: '30');
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  DateTime _asOf = DateTime.now();
  Map<String, dynamic> _data = {};
  int _ageLimit = 30;
  String _runCond = '';
  int _version = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _im.dispose();
    _ageCtrl.dispose();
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
      final j = await moGet('mo_header/report/wip_valuation', {
        'as_of': arYmd.format(_asOf),
        if (_wh.isNotEmpty) 'warehouse_ids': _wh.join(','),
        ..._im.params(branch: false, uom: false, warehouse: false),
      });
      if (!mounted) return;
      final e = _isEnglish;
      setState(() {
        _data = Map<String, dynamic>.from(j as Map);
        _ageLimit = int.tryParse(_ageCtrl.text) ?? 30;
        _generated = true;
        _runCond = [
          '${e ? 'As of' : 'ณ'} ${arDmy.format(_asOf)}',
          _im.label(e, warehouse: false),
          PoWarehouseCard.label2(_wh, e),
        ].where((s) => s.isNotEmpty).join('  |  ');
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Map<String, dynamic> _presetNow() => {'im': _im.toPreset(), 'wh': _wh.toList(), 'age': _ageCtrl.text};
  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      if (p['im'] is Map) _im.applyPreset(Map<String, dynamic>.from(p['im'] as Map));
      _wh
        ..clear()
        ..addAll(((p['wh'] as List?) ?? const []).map((x) => (x as num).toInt()));
      _ageCtrl.text = '${p['age'] ?? '30'}';
    });
    _generate();
  }

  List<Widget> _filters(bool e) => [
        ReportFilterCard(no: 1, title: e ? 'As of' : 'ณ วันที่', color: ImKit.gDoc, children: [
          ReportLabel(e ? 'MO balances and GL on the same date' : 'ยอดใบสั่งผลิตและยอดบัญชีคิดวันเดียวกัน'),
          ArDateField('', _asOf, (d) => setState(() => _asOf = d ?? _asOf)),
          ReportLabel(e ? 'Flag WIP older than (days)' : 'เตือน WIP ค้างนานเกิน (วัน)'),
          TextField(
            controller: _ageCtrl,
            keyboardType: TextInputType.number,
            style: const TextStyle(fontSize: 12.5),
            decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 9)),
          ),
        ]),
        ImItemFilterCard(filter: _im, no: 2, isEnglish: e, onChanged: () => setState(() {}), showType: false, showCosting: false),
        PoWarehouseCard(no: 3, isEnglish: e, selected: _wh, onChanged: () => setState(() {})),
        ReportFilterCard(no: 4, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'mo_wip_valuation', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'WIP Valuation Report' : 'รายงานมูลค่างานระหว่างผลิต'));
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
    final lines = [for (final x in (_data['lines'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
    final unrelated = [for (final x in (_data['unrelated'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
    final accounts = [for (final x in (_data['accounts'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
    final total = arNum(_data['total_mo_wip']);
    final gl = _data['gl_balance'] == null ? null : arNum(_data['gl_balance']);
    final diff = _data['difference'] == null ? null : arNum(_data['difference']);
    final rows = <ArRow>[];
    var aged = 0;
    double agedV = 0;
    rows.add(ArRow(ArRowKind.group, ['${e ? 'Manufacturing orders with WIP' : 'ใบสั่งผลิตที่มี WIP'}  (${lines.length})', '', null, null, null, total, '']));
    for (final r in lines) {
      final age = (r['age_days'] as num?)?.toInt() ?? 0;
      final old = age > _ageLimit;
      if (old) {
        aged++;
        agedV += arNum(r['wip_as_of']);
      }
      rows.add(ArRow(ArRowKind.detail, [
        '${r['doc_no']}  ${r['item_code'] ?? ''} ${imName(r, 'item_name_th', 'item_name_en', e)}',
        '$age ${e ? 'd' : 'วัน'}${r['last_move_date'] != null ? ' · ${e ? 'last' : 'ล่าสุด'} ${arDate(r['last_move_date'])}' : ''}',
        arNum(r['issued_value']),
        arNum(r['conversion_value']),
        -arNum(r['received_value']),
        arNum(r['wip_as_of']),
        '${r['warehouse_code'] ?? ''}',
      ], indent: 1, customerCode: '${r['id']}', customerName: '${r['doc_no']}', color: old ? ImKit.red : null));
    }
    if (unrelated.isNotEmpty) {
      final uSum = unrelated.fold(0.0, (s, x) => s + arNum(x['debit_lc']) - arNum(x['credit_lc']));
      rows.add(ArRow(ArRowKind.group, ['${e ? 'WIP account entries not from manufacturing orders' : 'รายการในบัญชี WIP ที่ไม่ได้มาจากใบสั่งผลิต'}  (${unrelated.length})', '', null, null, null, uSum, '']));
      for (final x in unrelated) {
        rows.add(ArRow(ArRowKind.detail, [
          '${x['doc_no'] ?? ''}  ${x['description'] ?? ''}',
          arDate(x['posting_date']),
          null,
          null,
          null,
          arNum(x['debit_lc']) - arNum(x['credit_lc']),
          '${x['account_code'] ?? ''}',
        ], indent: 1, color: ImKit.amber));
      }
    }
    final accLabel = accounts.map((a) => '${a['account_code']} ${e && '${a['account_name_eng'] ?? ''}'.isNotEmpty ? a['account_name_eng'] : a['account_name_thai'] ?? ''}').join(', ');
    final kpis = [
      ImKpi(e ? 'WIP per MOs' : 'WIP ตามใบสั่งผลิต', arMoney.format(total), e ? '${lines.length} MOs' : '${lines.length} ใบ'),
      ImKpi(e ? 'WIP account balance' : 'ยอดบัญชี WIP', gl == null ? '-' : arMoney.format(gl), accLabel.isEmpty ? (e ? 'no WIP account set up' : 'ไม่ได้ตั้งบัญชี WIP') : accLabel),
      ImKpi(e ? 'Difference' : 'ผลต่าง', diff == null ? '-' : arMoney.format(diff),
          unrelated.isEmpty ? (e ? 'GL - MOs' : 'บัญชี - ใบสั่งผลิต') : (e ? '${unrelated.length} entries not from MOs' : 'รายการที่ไม่ได้มาจากใบสั่งผลิต ${unrelated.length}'),
          warn: diff != null && diff.abs() > 0.005),
      ImKpi('${e ? 'Older than' : 'ค้างนานเกิน'} $_ageLimit ${e ? 'days' : 'วัน'}', '$aged', arMoney.format(agedV), warn: aged > 0),
    ];
    return ArReportResult(
      key: const ValueKey('mowip'),
      kpis: kpis,
      cols: [
        ArCol(e ? 'MO / item' : 'ใบสั่งผลิต / สินค้าผลิต', 11),
        ArCol(e ? 'Age' : 'อายุ', 4.5),
        ArCol(e ? 'Issued' : 'เบิกวัตถุดิบ', 3.2, fmt: ArFmt.money),
        ArCol(e ? 'Labor / overhead' : 'แรงงาน/โสหุ้ย', 3.2, fmt: ArFmt.money),
        ArCol(e ? 'Received' : 'รับเข้าคลัง', 3.2, fmt: ArFmt.money),
        ArCol(e ? 'WIP as of date' : 'WIP ณ วันที่', 3.4, fmt: ArFmt.money),
        ArCol(e ? 'Whse / account' : 'คลัง / บัญชี', 2.6),
      ],
      rows: rows,
      title: title,
      fileTh: 'มูลค่างานระหว่างผลิต',
      fileEn: 'MoWipValuation',
      condition: _runCond,
      summary: e
          ? 'MOs ${arMoney.format(total)} · GL ${gl == null ? '-' : arMoney.format(gl)} · difference ${diff == null ? '-' : arMoney.format(diff)}'
          : 'ใบสั่งผลิต ${arMoney.format(total)} · บัญชี ${gl == null ? '-' : arMoney.format(gl)} · ผลต่าง ${diff == null ? '-' : arMoney.format(diff)}',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      emptyText: e ? 'No WIP on this date' : 'ไม่มีงานระหว่างผลิต ณ วันที่นี้',
      onCustomer: (code, name) {
        final id = int.tryParse(code);
        if (id != null) showMoDocView(context, id: id, docNo: name, isEnglish: e);
      },
    );
  }
}

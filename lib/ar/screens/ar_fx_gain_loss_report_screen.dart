// lib/ar/screens/ar_fx_gain_loss_report_screen.dart — รายงานกำไร/ขาดทุนจากอัตราแลกเปลี่ยน บนชุดรายงานกลาง (user 2026-12-01, project_ar_redesign_parts)
//   กำไร/ขาดทุนที่เกิดจริงตอนรับชำระ: ยอดเงินตปท. × (อัตรารับชำระ − อัตราแจ้งหนี้) ต่อลูกค้า × สกุลเงิน แสดงรายคู่เอกสารได้
//   ไม่รวมการปรับมูลค่าสิ้นงวด (ดูที่หน้าปรับมูลค่าหนี้ตามอัตราแลกเปลี่ยน)
//   backend: GET /ar_fx_gain_loss_report (currency_codes, fx_only + ตัวกรองมาตรฐาน)
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_company.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../widgets/ar_report_kit.dart';

class ArFxGainLossReportScreen extends StatefulWidget {
  const ArFxGainLossReportScreen({super.key});

  @override
  State<ArFxGainLossReportScreen> createState() => _ArFxGainLossReportScreenState();
}

class _ArFxGainLossReportScreenState extends State<ArFxGainLossReportScreen> {
  final _f = ArFilter();
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  late DateTime _from = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _to = DateTime.now();
  bool _fxOnly = true;
  bool _detail = true;
  String _sort = 'customer'; // customer / net_desc / net_asc

  List<Map<String, dynamic>> _rows = [];
  String _base = '';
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
      await ArFilter.loadLookups();
    } catch (ex) {
      _error = ex.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _generate() async {
    setState(() => _generating = true);
    try {
      final j = await arReportGet('ar_fx_gain_loss_report', {
        'date_from': arYmd.format(_from),
        'date_to': arYmd.format(_to),
        ..._f.params(),
        if (_fxOnly) 'fx_only': 'true',
        'sort_by': _sort,
      }) as Map;
      if (!mounted) return;
      setState(() {
        _base = '${j['base_currency_code'] ?? ArFilter.baseCurrency}';
        _rows = [for (final x in (j['rows'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        _generated = true;
        _runCond = ['${_isEnglish ? 'Receipt date' : 'วันที่รับชำระ'} ${arDmy.format(_from)} - ${arDmy.format(_to)}', _f.label(_isEnglish)].join('  |  ');
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Map<String, dynamic> _presetNow() => {..._f.toPreset(), 'fx': _fxOnly, 'detail': _detail, 'sort': _sort};

  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      _f.applyPreset(p);
      _fxOnly = p['fx'] != false;
      _detail = p['detail'] != false;
      _sort = '${p['sort'] ?? 'customer'}';
    });
    _generate();
  }

  List<Widget> _filters(bool e) => [
        ArDateRangeCard(
            no: 1,
            isEnglish: e,
            label: e ? 'Receipt date' : 'ช่วงวันที่รับชำระ',
            from: _from,
            to: _to,
            onChanged: (a, b) => setState(() {
                  _from = a;
                  _to = b;
                })),
        ArFilterCard(filter: _f, no: 2, isEnglish: e, onChanged: () => setState(() {}), salespersonLabel: e ? 'Salesperson (of the invoice)' : 'พนักงานขาย (ของใบแจ้งหนี้)'),
        ReportFilterCard(no: 3, title: e ? 'Exchange rate' : 'อัตราแลกเปลี่ยน', color: ImKit.gFin, children: [
          ReportCheck(e ? 'Only receipts with a difference' : 'เฉพาะรายการที่มีผลต่าง', _fxOnly, (v) => setState(() => _fxOnly = v)),
          ReportCheck(e ? 'Show each receipt / invoice pair' : 'แสดงรายคู่ใบรับชำระ / ใบแจ้งหนี้', _detail, (v) => setState(() {
                _detail = v;
                _version++;
              })),
          ReportLabel(e ? 'Sort by' : 'เรียงตาม'),
          ReportSeg<String>(
              options: [('customer', e ? 'Customer' : 'ลูกค้า'), ('net_desc', e ? 'Gain first' : 'กำไรมาก'), ('net_asc', e ? 'Loss first' : 'ขาดทุนมาก')],
              value: _sort,
              onChanged: (v) => setState(() => _sort = v)),
          Text(e ? 'Realised on receipt only — period-end revaluation is on the FX revaluation screen.' : 'เฉพาะที่เกิดจริงตอนรับชำระ — การปรับมูลค่าสิ้นงวดดูที่หน้าปรับมูลค่าหนี้ตามอัตราแลกเปลี่ยน',
              style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
        ]),
        ReportFilterCard(no: 4, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'ar_fx', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'FX Gain/Loss Report' : 'รายงานกำไร/ขาดทุนจากอัตราแลกเปลี่ยน'));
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
    double gain = 0, loss = 0;
    final byCur = <String, double>{};
    var pairs = 0;
    for (final g in _rows) {
      final name = e && '${g['customer_name_en'] ?? ''}'.trim().isNotEmpty ? '${g['customer_name_en']}' : '${g['customer_name_th'] ?? ''}';
      final cur = '${g['currency_code']}';
      gain += arNum(g['fx_gain']);
      loss += arNum(g['fx_loss']);
      byCur[cur] = (byCur[cur] ?? 0) + arNum(g['fx_net']);
      rows.add(ArRow(_detail ? ArRowKind.group : ArRowKind.detail, [
        '${g['customer_code']}  $name',
        cur,
        arNum(g['total_fc']),
        arNum(g['weighted_inv_rate']),
        arNum(g['weighted_rec_rate']),
        arNum(g['fx_gain']),
        -arNum(g['fx_loss']),
        arNum(g['fx_net']),
      ], customerCode: '${g['customer_code']}', customerName: name, color: arNum(g['fx_net']) < 0 ? ImKit.red : null));
      for (final d in (g['details'] as List? ?? const [])) {
        pairs++;
        if (!_detail) continue;
        final m = Map<String, dynamic>.from(d as Map);
        final fx = arNum(m['fx_amount']);
        rows.add(ArRow(ArRowKind.detail, [
          '${m['receipt_no']} ${arDate(m['receipt_date'])} < ${m['invoice_no']} ${arDate(m['invoice_date'])}',
          '',
          arNum(m['applied_fc']),
          arNum(m['invoice_rate']),
          arNum(m['receipt_rate']),
          fx > 0 ? fx : null,
          fx < 0 ? fx : null,
          fx,
        ], indent: 1));
      }
    }
    rows.add(ArRow(ArRowKind.total, [e ? 'Grand total' : 'รวมทั้งสิ้น', '', null, null, null, gain, -loss, gain - loss]));
    final kpis = [
      ImKpi(e ? 'FX gain' : 'กำไร FX', arMoney.format(gain), e ? '$pairs pairs' : '$pairs คู่เอกสาร'),
      ImKpi(e ? 'FX loss' : 'ขาดทุน FX', arMoney.format(-loss), '', warn: loss > 0.005),
      ImKpi(e ? 'Net' : 'สุทธิ', arMoney.format(gain - loss), gain - loss >= 0 ? (e ? 'gain' : 'กำไร') : (e ? 'loss' : 'ขาดทุน'), warn: gain - loss < 0),
      for (final c in byCur.entries.take(3)) ImKpi(c.key, '${c.value >= 0 ? '+' : ''}${arMoney.format(c.value)}', '$_base'),
    ];
    return ArReportResult(
      key: const ValueKey('fx'),
      kpis: kpis,
      cols: [
        ArCol(e ? 'Customer / receipt < invoice' : 'ลูกค้า / ใบรับชำระ < ใบแจ้งหนี้', 12),
        ArCol(e ? 'Currency' : 'สกุล', 2.4),
        ArCol(e ? 'Foreign amount' : 'ยอดเงินตปท.', 4.2, fmt: ArFmt.money),
        ArCol(e ? 'Invoice rate' : 'อัตราแจ้งหนี้', 3.4, fmt: ArFmt.rate),
        ArCol(e ? 'Receipt rate' : 'อัตรารับชำระ', 3.4, fmt: ArFmt.rate),
        ArCol(e ? 'Gain' : 'กำไร', 3.8, fmt: ArFmt.money),
        ArCol(e ? 'Loss' : 'ขาดทุน', 3.8, fmt: ArFmt.money),
        ArCol(e ? 'Net ($_base)' : 'สุทธิ ($_base)', 4, fmt: ArFmt.money),
      ],
      rows: rows,
      title: title,
      fileTh: 'รายงานกำไรขาดทุนอัตราแลกเปลี่ยน',
      fileEn: 'ArFxGainLoss',
      condition: _runCond,
      summary: e ? '${_rows.length} customer/currency groups · net ${arMoney.format(gain - loss)} $_base · realised on receipt' : '${_rows.length} กลุ่มลูกค้า/สกุลเงิน · สุทธิ ${arMoney.format(gain - loss)} $_base · เกิดจริงตอนรับชำระ',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      onCustomer: (code, name) => showArCustomerMovement(context, code: code, name: name, from: _from, to: _to, isEnglish: e),
    );
  }
}

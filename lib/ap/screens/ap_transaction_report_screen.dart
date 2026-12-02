// lib/ap/screens/ap_transaction_report_screen.dart — รายงานธุรกรรมเจ้าหนี้ บนชุดรายงานกลาง (user 2026-12-02, project_ap_redesign_parts)
//   เงื่อนไข: ช่วงวันที่ · ผู้ขาย (มาตรฐาน AR) · ประเภทเอกสาร · สถานะ (ผ่านรายการ/ร่าง/ยกเลิก) · จัดกลุ่มตามประเภท/ผู้ขาย/วันที่
//   ตัวเลขสรุปต่อประเภท + ภาษีซื้อ; ตารางมีก่อนภาษี/ภาษี/รวม และยอดสกุลเงินเอกสาร
//   backend: GET /ap_transaction_report (statuses, sys_doc_types + ตัวกรองมาตรฐาน)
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
import '../../utils/date_utils.dart';
import '../widgets/ap_report_kit.dart';

class ApTransactionReportScreen extends StatefulWidget {
  const ApTransactionReportScreen({super.key});

  @override
  State<ApTransactionReportScreen> createState() => _ApTransactionReportScreenState();
}

/// กลุ่มประเภทเอกสาร AP (sys_doc_type)
const _kinds = <(String, List<String>, String, String)>[
  ('inv', ['10'], 'ตั้งหนี้', 'Bills'),
  ('dn', ['50', '55'], 'เพิ่มหนี้', 'Debit notes'),
  ('cn', ['30', '35'], 'ลดหนี้', 'Credit notes'),
  ('dep', ['60'], 'จ่ายมัดจำ', 'Deposits paid'),
  ('ret', ['65'], 'รับคืนมัดจำ', 'Deposit refunds'),
  ('rc', ['80'], 'จ่ายชำระ', 'Payments'),
];
/// ประเภทที่ลดยอดเจ้าหนี้/ภาษีซื้อ (แสดงเป็นลบ): ลดหนี้ และรับคืนมัดจำ
const _minus = ['30', '35', '65'];

class _ApTransactionReportScreenState extends State<ApTransactionReportScreen> {
  final _f = ApFilter();
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  late DateTime _from = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _to = DateTime.now();
  final Set<String> _types = {}; // ว่าง = ทั้งหมด (key ของ _kinds)
  final Set<String> _status = {'Posted'};
  String _group = 'type'; // type / vendor / date

  List<Map<String, dynamic>> _docs = [];
  ({int count, double amount}) _drafts = (count: 0, amount: 0.0);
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
      await ApFilter.loadLookups();
    } catch (ex) {
      _error = ex.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _loading = false);
  }

  String _kindOf(String sdt) => _kinds.where((k) => k.$2.contains(sdt)).map((k) => k.$1).firstOrNull ?? 'inv';

  Future<void> _generate() async {
    setState(() => _generating = true);
    try {
      final base = {'date_from': arYmd.format(_from), 'date_to': arYmd.format(_to), ..._f.params()};
      final sdts = [for (final k in _kinds) if (_types.contains(k.$1)) ...k.$2];
      final j = await apReportGet('ap_transaction_report', {
        ...base,
        'statuses': (_status.isEmpty ? {'Posted'} : _status).join(','),
        if (sdts.isNotEmpty) 'sys_doc_types': sdts.join(','),
      }) as List;
      final d = await apPendingDrafts(base);
      final docs = <Map<String, dynamic>>[];
      for (final c in j) {
        final cm = Map<String, dynamic>.from(c as Map);
        for (final t in (cm['transactions'] as List? ?? const [])) {
          docs.add({
            ...Map<String, dynamic>.from(t as Map),
            'vendor_code': cm['vendor_code'],
            'vendor_name': '${cm['vendor_name_th'] ?? ''}',
            'vendor_name_en': '${cm['vendor_name_en'] ?? ''}',
          });
        }
      }
      if (!mounted) return;
      setState(() {
        _docs = docs;
        _drafts = d;
        _generated = true;
        _runCond = [
          '${arDmy.format(_from)} - ${arDmy.format(_to)}',
          _f.label(_isEnglish),
          '${_isEnglish ? 'Type' : 'ประเภท'}: ${_types.isEmpty ? (_isEnglish ? 'All' : 'ทั้งหมด') : _kinds.where((k) => _types.contains(k.$1)).map((k) => _isEnglish ? k.$4 : k.$3).join(', ')}',
          '${_isEnglish ? 'Status' : 'สถานะ'}: ${_status.map(_statusName).join(', ')}',
        ].join('  |  ');
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  String _statusName(String s) => switch (s) {
        'Draft' => _isEnglish ? 'Draft' : 'ร่าง',
        'Void' => _isEnglish ? 'Void' : 'ยกเลิก',
        _ => _isEnglish ? 'Posted' : 'ผ่านรายการ',
      };

  Map<String, dynamic> _presetNow() => {..._f.toPreset(), 'types': _types.toList(), 'status': _status.toList(), 'group': _group};

  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      _f.applyPreset(p);
      _types
        ..clear()
        ..addAll(((p['types'] as List?) ?? const []).map((x) => '$x'));
      _status
        ..clear()
        ..addAll(((p['status'] as List?) ?? const ['Posted']).map((x) => '$x'));
      _group = '${p['group'] ?? 'type'}';
    });
    _generate();
  }

  List<Widget> _filters(bool e) => [
        ArDateRangeCard(
            no: 1,
            isEnglish: e,
            label: e ? 'Document date' : 'ช่วงวันที่เอกสาร',
            from: _from,
            to: _to,
            onChanged: (a, b) => setState(() {
                  _from = a;
                  _to = b;
                })),
        ApFilterCard(filter: _f, no: 2, isEnglish: e, onChanged: () => setState(() {})),
        ReportFilterCard(no: 3, title: e ? 'Documents' : 'เอกสาร', color: ImKit.gFin, children: [
          ReportLabel(e ? 'Document type' : 'ประเภทเอกสาร'),
          Wrap(spacing: 4, runSpacing: 4, children: [
            ReportChip(e ? 'All' : 'ทั้งหมด', _types.isEmpty, () => setState(_types.clear)),
            for (final k in _kinds)
              ReportChip(e ? k.$4 : k.$3, _types.contains(k.$1), () => setState(() => _types.contains(k.$1) ? _types.remove(k.$1) : _types.add(k.$1))),
          ]),
          ReportLabel(e ? 'Status' : 'สถานะ'),
          Wrap(spacing: 4, runSpacing: 4, children: [
            for (final s in const ['Posted', 'Draft', 'Void'])
              ReportChip(_statusName(s), _status.contains(s), () => setState(() {
                    _status.contains(s) ? _status.remove(s) : _status.add(s);
                    if (_status.isEmpty) _status.add('Posted');
                  })),
          ]),
          ReportLabel(e ? 'Group by' : 'จัดกลุ่ม'),
          ReportSeg<String>(
              options: [('type', e ? 'Type' : 'ประเภท'), ('vendor', e ? 'Vendor' : 'ผู้ขาย'), ('date', e ? 'Date' : 'วันที่')],
              value: _group,
              onChanged: (v) => setState(() {
                    _group = v;
                    _version++;
                  })),
        ]),
        ReportFilterCard(no: 4, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'ap_txn', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'AP Transaction Report' : 'รายงานธุรกรรมเจ้าหนี้'));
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
    String groupKey(Map<String, dynamic> d) => switch (_group) {
          'vendor' => '${d['vendor_code']}',
          'date' => arYmd.format(parseLocalDateNullable(d['doc_date']) ?? DateTime(0)),
          _ => '${_kinds.indexWhere((k) => k.$1 == _kindOf('${d['sys_doc_type']}'))}',
        };
    String groupLabel(Map<String, dynamic> d) => switch (_group) {
          'vendor' => '${d['vendor_code']}  ${e && '${d['vendor_name_en']}'.trim().isNotEmpty ? d['vendor_name_en'] : d['vendor_name']}',
          'date' => arDate(d['doc_date']),
          _ => () {
              final k = _kinds.firstWhere((k) => k.$1 == _kindOf('${d['sys_doc_type']}'));
              return e ? k.$4 : k.$3;
            }(),
        };
    final docs = [..._docs]..sort((a, b) {
        final g = groupKey(a).compareTo(groupKey(b));
        if (g != 0) return g;
        final d = '${a['doc_date']}'.compareTo('${b['doc_date']}');
        return d != 0 ? d : '${a['doc_no']}'.compareTo('${b['doc_no']}');
      });
    final rows = <ArRow>[];
    String? cur;
    double gb = 0, gv = 0, gt = 0;
    var gn = 0;
    void closeGroup() {
      if (cur == null) return;
      rows.add(ArRow(ArRowKind.sub, [e ? 'Subtotal ($gn)' : 'รวม ($gn ใบ)', '', '', '', gb, gv, gt, '', ''], indent: 1));
    }

    for (final d in docs) {
      final k = groupKey(d);
      if (k != cur) {
        closeGroup();
        cur = k;
        gb = gv = gt = 0;
        gn = 0;
        rows.add(ArRow(ArRowKind.group, [groupLabel(d), '', '', '', null, null, null, '', '']));
      }
      final cr = _minus.contains('${d['sys_doc_type']}');
      final sign = cr ? -1.0 : 1.0;
      final b = arNum(d['before_vat_lc']) * sign, v = arNum(d['vat_amount_lc']) * sign, t = arNum(d['total_amount_lc']) * sign;
      gb += b;
      gv += v;
      gt += t;
      gn++;
      final fc = '${d['currency_code'] ?? ''}' != ApFilter.baseCurrency && '${d['currency_code'] ?? ''}'.isNotEmpty
          ? '${d['currency_code']} ${arMoney.format(arNum(d['total_amount_fc']))} @${arNum(d['exchange_rate']).toStringAsFixed(4)}'
          : '';
      final name = e && '${d['vendor_name_en']}'.trim().isNotEmpty ? '${d['vendor_name_en']}' : '${d['vendor_name']}';
      rows.add(ArRow(ArRowKind.detail, [
        '${d['doc_code'] ?? ''} ${d['doc_no'] ?? ''}',
        arDate(d['doc_date']),
        _group == 'vendor' ? '' : '${d['vendor_code']} $name',
        [if ('${d['tax_invoice_no'] ?? ''}'.isNotEmpty) '${d['tax_invoice_no']}', if ('${d['ref_doc_no'] ?? ''}'.isNotEmpty) '${d['ref_doc_no']}', if (fc.isNotEmpty) fc].join('  '),
        b,
        v,
        t,
        _statusName('${d['status']}'),
        '',
      ], indent: 1, customerCode: _group == 'vendor' ? null : '${d['vendor_code']}', customerName: name, color: d['status'] == 'Void' ? ImKit.ink3 : null));
    }
    closeGroup();
    // ตัวเลขสรุปต่อประเภท (เฉพาะผ่านรายการ)
    final posted = _docs.where((d) => d['status'] == 'Posted');
    (double, int) sumKind(String k) {
      final l = posted.where((d) => _kindOf('${d['sys_doc_type']}') == k);
      return (l.fold(0.0, (s, d) => s + arNum(d['total_amount_lc'])), l.length);
    }

    final vat = posted.fold(0.0, (s, d) => s + arNum(d['vat_amount_lc']) * (_minus.contains('${d['sys_doc_type']}') ? -1 : 1));
    final inv = sumKind('inv'), dn = sumKind('dn'), cn = sumKind('cn'), dep = sumKind('dep'), rc = sumKind('rc');
    final kpis = [
      ImKpi(e ? 'Bills' : 'ตั้งหนี้', arMoney.format(inv.$1), e ? '${inv.$2} docs' : '${inv.$2} ใบ', onTap: () => _quick('inv')),
      ImKpi(e ? 'Debit / credit notes' : 'เพิ่ม / ลดหนี้', '+${arMoney.format(dn.$1)} / -${arMoney.format(cn.$1)}', e ? '${dn.$2} / ${cn.$2} docs' : '${dn.$2} / ${cn.$2} ใบ'),
      ImKpi(e ? 'Deposits paid' : 'จ่ายมัดจำ', arMoney.format(dep.$1), e ? '${dep.$2} docs' : '${dep.$2} ใบ', onTap: () => _quick('dep')),
      ImKpi(e ? 'Payments' : 'จ่ายชำระ', arMoney.format(rc.$1), e ? '${rc.$2} docs' : '${rc.$2} ใบ', onTap: () => _quick('rc')),
      ImKpi(e ? 'Input VAT' : 'ภาษีซื้อ', arMoney.format(vat), e ? 'posted documents, net of credit notes' : 'เอกสารผ่านรายการ หักลดหนี้แล้ว'),
      if (!_status.contains('Draft'))
        ImKpi(e ? 'Draft documents' : 'เอกสารร่างค้าง', '${_drafts.count}', e ? 'press to include drafts' : 'กดเพื่อรวมเอกสารร่าง',
            warn: _drafts.count > 0, onTap: _drafts.count > 0 ? () => setState(() => _status.add('Draft')) : null),
    ];
    return ArReportResult(
      key: const ValueKey('txn'),
      kpis: kpis,
      cols: [
        ArCol(e ? 'Group / document' : 'กลุ่ม / เลขที่', 7.5),
        ArCol(e ? 'Date' : 'วันที่', 3.4),
        ArCol(e ? 'Vendor' : 'ผู้ขาย', 8),
        ArCol(e ? 'Vendor invoice / ref. / currency' : 'ใบกำกับผู้ขาย / อ้างอิง / สกุลเงิน', 8),
        ArCol(e ? 'Before VAT' : 'ก่อนภาษี', 4.2, fmt: ArFmt.money),
        ArCol(e ? 'VAT' : 'ภาษี', 3.6, fmt: ArFmt.money),
        ArCol(e ? 'Total' : 'รวม', 4.4, fmt: ArFmt.money),
        ArCol(e ? 'Status' : 'สถานะ', 3),
        const ArCol('', 0.5),
      ],
      rows: rows,
      title: title,
      fileTh: 'รายงานธุรกรรมเจ้าหนี้',
      fileEn: 'ApTransaction',
      condition: _runCond,
      summary: e
          ? '${_docs.length} documents · credit notes and refunds shown as negative${_drafts.count > 0 && !_status.contains('Draft') ? ' · ${_drafts.count} drafts not included' : ''}'
          : '${_docs.length} เอกสาร · ลดหนี้/คืนมัดจำแสดงเป็นค่าลบ${_drafts.count > 0 && !_status.contains('Draft') ? ' · เอกสารร่าง ${_drafts.count} ใบไม่รวม' : ''}',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      onCustomer: (code, name) => showApVendorMovement(context, code: code, name: name, from: _from, to: _to, isEnglish: e),
    );
  }

  void _quick(String kind) {
    setState(() {
      _types
        ..clear()
        ..add(kind);
    });
    _generate();
  }
}

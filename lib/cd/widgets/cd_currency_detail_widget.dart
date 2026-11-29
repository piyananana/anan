// lib/cd/widgets/cd_currency_detail_widget.dart — สกุลเงินและอัตราแลกเปลี่ยน แบบ B ของ IM (user 2026-11-29)
//   แถบหัว + ตัวเลขสรุป (อัตราตั้งต้น เอกสารปีนี้ ลูกค้า/ผู้ขาย บัญชีธนาคาร ที่ใช้สกุลนี้) + ข้อมูลสกุลเงิน
//   คงคำเตือนผลกระทบเมื่อเปลี่ยนสกุลเงินหลัก (_confirmBaseChange) จากหน้าจอเดิม
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_anan_module.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_app_l10n.dart';
import '../models/cd_currency.dart';
import '../models/cd_master_summary.dart';
import '../services/cd_currency_service.dart';
import 'cd_master_base.dart';

class CurrencyDetailWidget extends StatefulWidget {
  final Mode mode;
  final Currency? selected;
  final CdCurrencyUsage? usage;
  final Future<void> Function(Currency) onSubmit;
  final VoidCallback onCancel;
  final bool isPlaceholder;
  final int requestSeq;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  const CurrencyDetailWidget({
    super.key,
    required this.mode,
    this.selected,
    this.usage,
    required this.onSubmit,
    required this.onCancel,
    this.isPlaceholder = false,
    this.requestSeq = 0,
    this.onEdit,
    this.onDelete,
  });

  @override
  State<CurrencyDetailWidget> createState() => CurrencyDetailWidgetState();
}

class CurrencyDetailWidgetState extends State<CurrencyDetailWidget> with ImMasterKit implements CdDirtyCheck {
  bool _isEnglish = false;

  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => widget.mode == Mode.view;

  final _currencyCodeController = TextEditingController();
  final _nameTh = TextEditingController();
  final _nameEn = TextEditingController();
  final _rate = TextEditingController();
  final _symbol = TextEditingController();
  int _numOfDecimal = 2;
  bool _baseCurrencyFlag = false;
  bool _isActive = true;
  bool _isSaving = false;
  String _snapshot = '';

  @override
  bool get isDirty => !kitReadOnly && !widget.isPlaceholder && _fingerprint() != _snapshot;

  @override
  void initState() {
    super.initState();
    _apply();
  }

  @override
  void didUpdateWidget(covariant CurrencyDetailWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected == oldWidget.selected && widget.mode == oldWidget.mode && widget.requestSeq == oldWidget.requestSeq) return;
    _apply();
    kScrollTop();
  }

  @override
  void dispose() {
    for (final c in [_currencyCodeController, _nameTh, _nameEn, _rate, _symbol]) {
      c.dispose();
    }
    super.dispose();
  }

  void _apply() {
    final d = widget.mode == Mode.add ? null : widget.selected;
    _currencyCodeController.text = d?.currencyCode ?? '';
    _nameTh.text = d?.currencyNameThai ?? '';
    _nameEn.text = d?.currencyNameEng ?? '';
    _rate.text = d == null ? '1' : NumberFormat('0.######').format(d.baseRate);
    _symbol.text = d?.symbol ?? '';
    _numOfDecimal = d?.numOfDecimal ?? 2;
    _baseCurrencyFlag = d?.baseCurrencyFlag ?? false;
    _isActive = d?.isActive ?? true;
    _snapshot = widget.mode == Mode.add ? '' : _fingerprint();
  }

  Currency _build() => Currency(
        id: widget.selected?.id ?? 0,
        currencyCode: _currencyCodeController.text.trim().toUpperCase(),
        currencyNameThai: _nameTh.text.trim(),
        currencyNameEng: _nameEn.text.trim(),
        baseRate: double.tryParse(_rate.text.trim()) ?? 1,
        baseCurrencyFlag: _baseCurrencyFlag,
        symbol: _symbol.text.trim(),
        numOfDecimal: _numOfDecimal,
        isActive: _isActive,
      );

  String _fingerprint() {
    try {
      final j = _build().toJson()..removeWhere((k, _) => k.endsWith('_at') || k.endsWith('_by') || k.startsWith('locked'));
      return jsonEncode(j);
    } catch (_) {
      return '';
    }
  }

  // เปลี่ยนสกุลเงินหลัก (ตั้งสกุลอื่นเป็นหลัก หรือยกเลิกสกุลหลักปัจจุบัน) — เตือนผลกระทบและให้ยืนยันก่อนบันทึก
  Future<bool> _confirmBaseChange() async {
    final wasBase = widget.selected?.baseCurrencyFlag ?? false;
    if (_baseCurrencyFlag == wasBase) return true;
    final isEnglish = Provider.of<LanguageProvider>(context, listen: false).isEnglish;
    Map<String, dynamic> impact = {};
    try {
      impact = await CurrencyService().fetchBaseChangeImpact();
    } catch (_) {}
    if (!mounted) return false;
    int n(String k) => (impact[k] as num?)?.toInt() ?? 0;
    final oldCode = (impact['base_currency_code'] as String?) ?? CurrencyService.baseCode;
    final newCode = _currencyCodeController.text.trim().toUpperCase();
    final turningOff = wasBase && !_baseCurrencyFlag;
    final title = turningOff
        ? (isEnglish ? 'Remove base currency $newCode?' : 'ยกเลิกสกุลเงินหลัก $newCode?')
        : (isEnglish ? 'Change base currency $oldCode → $newCode?' : 'เปลี่ยนสกุลเงินหลัก $oldCode → $newCode?');
    final target = turningOff ? (isEnglish ? 'no base currency (the system will fall back to THB)' : 'ไม่มีสกุลเงินหลัก (ระบบจะใช้ THB แทน)') : newCode;
    final items = <String>[
      isEnglish
          ? 'Base-currency amounts already recorded stay in $oldCode and are NOT converted: '
              '${n('gl_entries')} posted GL entries, ${n('ar_documents')} AR / ${n('ap_documents')} AP documents, ${n('im_documents')} IM documents. '
              'Reports and GL balances will mix $oldCode and the new base currency.'
          : 'ยอดสกุลเงินหลักที่บันทึกไปแล้วยังเป็น $oldCode และระบบจะไม่แปลงย้อนหลัง: '
              'รายการบัญชีที่โพสต์แล้ว ${n('gl_entries')} รายการ, เอกสาร AR ${n('ar_documents')} / AP ${n('ap_documents')} ใบ, เอกสาร IM ${n('im_documents')} ใบ '
              '— รายงานและยอดคงเหลือบัญชีจะรวมยอด $oldCode กับสกุลเงินหลักใหม่ปนกัน',
      isEnglish
          ? 'Base exchange rates of the other ${n('other_currencies')} active currencies are quoted against $oldCode — they must all be re-entered against the new base.'
          : 'อัตราแลกเปลี่ยนพื้นฐานของสกุลเงินอื่นที่ใช้งานอยู่ ${n('other_currencies')} สกุล เทียบกับ $oldCode — ต้องแก้ใหม่ทั้งหมดให้เทียบกับสกุลเงินหลักใหม่',
      isEnglish
          ? 'Open receivables ${n('open_ar_documents')} / payables ${n('open_ap_documents')}: FX revaluation and realized gain/loss will be calculated against the wrong base.'
          : 'ลูกหนี้ค้างชำระ ${n('open_ar_documents')} ใบ / เจ้าหนี้ค้างชำระ ${n('open_ap_documents')} ใบ: การตีราคาและกำไรขาดทุนจากอัตราแลกเปลี่ยนจะคำนวณเทียบกับสกุลเงินหลักที่ผิด',
      isEnglish
          ? 'Credit limits of ${n('customers_with_credit_limit')} customers are amounts in $oldCode but will be compared in the new base currency.'
          : 'วงเงินเครดิตลูกค้า ${n('customers_with_credit_limit')} ราย เป็นยอด $oldCode แต่จะถูกเทียบเป็นสกุลเงินหลักใหม่',
      isEnglish
          ? 'New documents without a currency, tax-invoice base amounts and labels will use $target. Other users must log out and back in.'
          : 'เอกสารใหม่ที่ไม่ระบุสกุลเงิน ยอดสกุลเงินหลักในใบกำกับภาษี และป้ายบนหน้าจอ จะใช้ $target — ผู้ใช้อื่นต้องออกจากระบบแล้วเข้าใหม่',
    ];
    bool understood = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Row(children: [
            Icon(Icons.warning_amber, color: Colors.red[700]),
            const SizedBox(width: 8),
            Expanded(child: Text(title)),
          ]),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(isEnglish
                    ? 'Changing the base currency should only be done before go-live. Impact on this database:'
                    : 'การเปลี่ยนสกุลเงินหลักควรทำก่อนเริ่มใช้งานระบบเท่านั้น ผลกระทบกับฐานข้อมูลนี้:',
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                ...items.map((t) => Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Text('•  '),
                        Expanded(child: Text(t)),
                      ]),
                    )),
                if (impact.isEmpty)
                  Text(isEnglish ? '(Could not load document counts)' : '(โหลดจำนวนเอกสารไม่สำเร็จ)',
                      style: TextStyle(color: Colors.grey[600])),
                const Divider(),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: understood,
                  onChanged: (v) => setD(() => understood = v ?? false),
                  title: Text(isEnglish ? 'I understand the impact and want to continue' : 'ฉันเข้าใจผลกระทบและต้องการดำเนินการต่อ'),
                ),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppL10n(isEnglish).cancel)),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.red[700], foregroundColor: Colors.white),
              onPressed: understood ? () => Navigator.pop(ctx, true) : null,
              child: Text(isEnglish ? 'Confirm change' : 'ยืนยันการเปลี่ยน'),
            ),
          ],
        ),
      ),
    );
    return ok == true;
  }

  Future<void> _submit() async {
    final e = _isEnglish;
    String? err;
    final rate = double.tryParse(_rate.text.trim());
    if (_currencyCodeController.text.trim().isEmpty) {
      err = e ? 'Please enter the currency code' : 'โปรดระบุรหัสสกุลเงิน';
    } else if (_nameTh.text.trim().isEmpty || _nameEn.text.trim().isEmpty) {
      err = e ? 'Please enter the Thai and English names' : 'โปรดระบุชื่อไทยและอังกฤษ';
    } else if (rate == null || rate <= 0) {
      err = e ? 'Please enter a valid rate' : 'โปรดระบุอัตราแลกเปลี่ยนที่ถูกต้อง';
    }
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err), backgroundColor: Colors.red));
      return;
    }
    if (!await _confirmBaseChange()) return;
    setState(() => _isSaving = true);
    try {
      await widget.onSubmit(_build());
    } catch (ex) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('${e ? 'An error occurred' : 'เกิดข้อผิดพลาด'}: ${ex.toString().replaceFirst('Exception: ', '')}'), backgroundColor: Colors.red));
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Widget _mainCard() {
    final e = _isEnglish;
    final ro = kitReadOnly;
    final base = CurrencyService.baseCode;
    return kCard(
      title: e ? 'Currency details' : 'ข้อมูลสกุลเงิน',
      trailing: kLegend(withAuto: false),
      child: kGroups([
        kGroup(1, e ? 'Main' : 'ข้อมูลหลัก', ImKit.gDoc, [
          kRow([
            kTxt(e ? 'Currency code *' : 'รหัสสกุลเงิน *', _currencyCodeController, editable: widget.mode == Mode.add, cap: TextCapitalization.characters),
            kTxt(e ? 'Symbol' : 'สัญลักษณ์', _symbol),
          ]),
          kTxt(e ? 'Name (TH) *' : 'ชื่อ (ไทย) *', _nameTh),
          kTxt(e ? 'Name (EN) *' : 'ชื่อ (อังกฤษ) *', _nameEn),
        ]),
        kGroup(2, e ? 'Rate and decimals' : 'อัตราและทศนิยม', ImKit.gFin, [
          kRow([
            kTxt(e ? 'Default rate (vs base)' : 'อัตราตั้งต้น (ต่อสกุลหลัก)', _rate, numeric: true, editable: !ro && !_baseCurrencyFlag),
            kDd<int>(e ? 'Decimals' : 'ทศนิยม', _numOfDecimal, [for (final d in [0, 1, 2, 3, 4]) DropdownMenuItem(value: d, child: Text('$d'))],
                ro ? null : (v) => setState(() => _numOfDecimal = v ?? 2), auto: false),
          ]),
          kNote(_baseCurrencyFlag
              ? (e ? 'The base currency always has rate 1' : 'สกุลเงินหลักมีอัตรา 1 เสมอ')
              : (e
                  ? '1 ${_currencyCodeController.text} = ${_rate.text} $base · used as the default when this currency is chosen on a document (editable there); no rate history is kept'
                  : '1 ${_currencyCodeController.text} = ${_rate.text} $base · ใช้เป็นค่าตั้งต้นเมื่อเลือกสกุลนี้ในเอกสาร (แก้ในเอกสารได้) ระบบไม่เก็บประวัติอัตรา')),
          kChecks([
            kCk(e ? 'Base currency' : 'เป็นสกุลเงินหลัก', _baseCurrencyFlag, ro ? null : (v) => setState(() {
                  _baseCurrencyFlag = v;
                  if (v) _rate.text = '1';
                })),
            kCk(e ? 'Active' : 'ใช้งาน', _isActive, ro ? null : (v) => setState(() => _isActive = v)),
          ]),
          if (!ro) kNote(e ? 'Changing the base currency shows its impact before saving' : 'เปลี่ยนสกุลเงินหลัก ระบบแสดงผลกระทบให้ยืนยันก่อนบันทึก', color: ImKit.amber),
        ]),
      ]),
    );
  }

  Widget? _kpis() {
    final e = _isEnglish;
    final u = widget.usage;
    final f = NumberFormat('#,##0');
    return kKpis([
      ImKpi(e ? 'Default rate' : 'อัตราตั้งต้น', _rate.text, e ? 'per 1 ${_currencyCodeController.text} in ${CurrencyService.baseCode}' : 'ต่อ 1 ${_currencyCodeController.text} เป็น ${CurrencyService.baseCode}'),
      ImKpi(e ? 'Documents this year' : 'เอกสารปีนี้', f.format(u?.docTotal ?? 0),
          (u?.docs.isEmpty ?? true) ? (e ? 'none yet' : 'ยังไม่มี') : u!.docs.entries.map((x) => '${x.key} ${f.format(x.value)}').join(' · ')),
      ImKpi(e ? 'Customers / vendors' : 'ลูกค้า / ผู้ขาย', '${f.format(u?.customerCount ?? 0)} / ${f.format(u?.vendorCount ?? 0)}', e ? 'with this default currency' : 'ตั้งสกุลนี้เป็นค่าตั้งต้น'),
      ImKpi(e ? 'Bank accounts' : 'บัญชีธนาคาร', '${u?.bankAccounts.length ?? 0}',
          (u?.bankAccounts.isEmpty ?? true) ? '—' : u!.bankAccounts.take(4).join(' · ') + (u.bankAccounts.length > 4 ? ' …' : '')),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final isEnglish = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = isEnglish;
    final e = isEnglish;
    if (widget.isPlaceholder) {
      return kPlaceholder(Icons.currency_exchange, e ? 'Select a currency on the left, or press "Add currency"' : 'เลือกสกุลเงินจากรายการด้านซ้าย หรือกด "เพิ่มสกุลเงิน"');
    }
    final ro = kitReadOnly;
    final isAdd = widget.mode == Mode.add;
    final saved = !isAdd && widget.selected?.id != null;
    final base = CurrencyService.baseCode;
    return kPage(
      header: kHeaderBar(
        code: isAdd ? null : widget.selected?.currencyCode,
        title: isAdd ? (e ? 'New currency' : 'สกุลเงินใหม่') : cdName(_nameTh.text, _nameEn.text, e),
        badges: [
          if (!isAdd) ImKit.activeChip(_isActive, e),
          if (_baseCurrencyFlag) ImKit.chip(e ? 'Base currency' : 'สกุลหลัก', ImKit.okSoft, ImKit.ok),
          if (!_baseCurrencyFlag && _currencyCodeController.text.isNotEmpty)
            Text('1 ${_currencyCodeController.text} = ${_rate.text} $base', style: const TextStyle(color: Colors.white70, fontSize: 12)),
          if (!ro) kEditingBadge(),
        ],
        busy: _isSaving,
        acts: kStdActs(saving: _isSaving, onEdit: widget.onEdit, onDelete: widget.onDelete, onClose: widget.onCancel, onCancel: widget.onCancel, onSave: _submit),
      ),
      top: saved ? _kpis() : null,
      sections: [(0, e ? 'Main' : 'ข้อมูลหลัก', _mainCard())],
    );
  }
}

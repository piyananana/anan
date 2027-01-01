import 'package:flutter/material.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../utils/vat_calc.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../sa/services/sa_language_provider.dart';
import '../models/ar_transaction.dart';
import '../models/ar_customer.dart';
import '../services/ar_transaction_service.dart';
import '../services/ar_customer_service.dart';
import '../../gl/models/gl_account.dart';
import '../../gl/services/gl_account_service.dart';
import '../../cd/models/cd_currency.dart';
import '../../cd/services/cd_currency_service.dart';
import '../../sa/models/sa_module_document.dart';
import '../../sa/models/sa_user_branch.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../cd/models/cd_branch.dart';
import '../../cd/services/cd_branch_service.dart';
import '../../gl/models/gl_period.dart';
import '../../gl/services/gl_period_service.dart';
import '../../cd/models/cd_vat_rate.dart';
import '../../cd/services/cd_vat_rate_service.dart';
import '../models/ar_gl_account_setup.dart';
import '../services/ar_gl_account_setup_service.dart';
import '../../utils/date_utils.dart' show parseLocalDateNullable, formatLocalDate;
import '../../cm/models/cm_payment_method.dart';
import '../../cd/models/cd_wht_type.dart';
import '../../cd/services/cd_wht_type_service.dart';
import '../../cm/widgets/cm_payment_method_list_widget.dart';
import '../../gl/services/gl_entry_service.dart';
import '../../gl/models/gl_entry.dart';
import '../../gl/models/gl_dimension.dart';
import '../../sa/widgets/sa_document_reverse_widgets.dart';
import '../../gl/services/gl_dimension_service.dart';
import '../../gl/widgets/gl_dimension_picker_field.dart';
import '../../gl/widgets/gl_line_account_dims.dart';
import '../../cd/models/cd_doc_salesperson.dart';
import '../../cd/widgets/cd_salesperson_split_editor.dart';
import '../../config/app_config.dart';
import '../../im/widgets/im_print_form_runner.dart';
import '../../im/widgets/im_print_set_dialog.dart';
import '../../sa/models/sa_credit_approval.dart';
import '../../sa/services/sa_credit_approval_service.dart';
import '../../sa/widgets/sa_credit_limit_panel.dart';
import '../../sa/widgets/sa_doc_list_kit.dart';
import '../../so/services/so_transaction_service.dart';
import '../../utils/order_ref_picker.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../../so/widgets/so_return_reason.dart';

class ArTransactionDetailWidget extends StatefulWidget {
  final int? transactionId;
  final bool viewOnly;
  final int resetKey;
  final VoidCallback onSaveSuccess;
  final VoidCallback onCancel;
  final bool canDelete;
  /// ปุ่มของเอกสารแสดงบน AppBar ของหน้าจอแม่ (แทนแถบปุ่มเดิม)
  final DocAppBarActions? actions;

  const ArTransactionDetailWidget({
    super.key,
    this.transactionId,
    this.viewOnly = false,
    this.resetKey = 0,
    required this.onSaveSuccess,
    required this.onCancel,
    this.canDelete = true,
    this.actions,
  });

  @override
  State<ArTransactionDetailWidget> createState() => _ArTransactionDetailWidgetState();
}

class _ArTransactionDetailWidgetState extends State<ArTransactionDetailWidget> implements DocAppBarActionsHost {
  final _formKey = GlobalKey<FormState>();
  final ArTransactionService _service = ArTransactionService();
  final ArCustomerService _customerService = ArCustomerService();
  final AccountService _accountService = AccountService();
  final CurrencyService _currencyService = CurrencyService();
  final PeriodService _periodService = PeriodService();
  final AuthService _authService = AuthService();
  final BranchService _branchService = BranchService();
  List<Branch> _allBranches = [];
  final VatRateService _vatRateService = VatRateService();
  final ArGlAccountSetupService _glSetupService = ArGlAccountSetupService();
  final GlEntryService _glEntryService = GlEntryService();
  final GlDimensionService _dimService = GlDimensionService();

  bool _isLoading = false;
  bool _isEnglish = false;

  // GL Dimensions
  List<GlDimensionType> _dimTypes = [];
  Map<String, List<GlDimensionValue>> _dimValues = {}; // keyed by typeCode
  Map<int, int?> _dimSelections = {};   // slotNo → selected dimValueId
  Map<int, String?> _dimNames = {};     // slotNo → display name

  // Master data
  List<ModuleDocument> _allowedDocTypes = [];
  List<ArCustomer> _customers = [];
  List<Account> _accounts = [];
  List<Currency> _currencies = [];
  List<PostingPeriod> _openPeriods = [];
  List<VatRate> _vatRates = [];
  ArGlAccountSetup? _docSetup;

  // State
  ModuleDocument? _selectedDocType;
  ArCustomer? _selectedCustomer;
  Currency? _selectedCurrency;
  UserBranch? _selectedBranch;
  bool _isReadOnly = false;

  // GL section state
  List<_GlEditRow> _glEditRows = [];
  bool _glLoading = false;
  bool _glSectionExpanded = true;
  final ScrollController _glHeaderHScroll = ScrollController();
  final ScrollController _glBodyHScroll   = ScrollController();
  final ScrollController _glFooterHScroll = ScrollController();

  // Header values
  int _transactionId = 0;
  int? _glEntryId;
  String _docNo = 'AUTO';
  DateTime _docDate = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);
  DateTime? _billingDate;
  DateTime? _dueDate;
  DateTime? _expectedPaymentDate;
  int? _arAccountId;
  double _exchangeRate = 1.0;
  final _refNoCtrl = TextEditingController();
  final _poNoCtrl = TextEditingController(); // ใบแจ้งหนี้: เลขที่ใบสั่งซื้อของลูกค้า
  int? _returnReasonId; // ลดหนี้ '50'/'55' — เหตุผลการคืน/ลดหนี้ (บังคับตอน Post)
  bool get _hasReturnReason => _isCreditNote || _isCreditNoteWithBill;
  // ระยะเครดิต (เดือน/วัน) ของเอกสาร — ค่าเริ่มต้นจากลูกค้า แก้ได้ แล้วคำนวณวันครบกำหนดใหม่ (แบบธุรกรรม IM)
  final _creditMonthsCtrl = TextEditingController();
  final _creditDaysCtrl = TextEditingController();
  int get _creditMonths => int.tryParse(_creditMonthsCtrl.text.trim()) ?? 0;
  int get _creditDays => int.tryParse(_creditDaysCtrl.text.trim()) ?? 0;
  DateTime? _poDate;
  // ใบมัดจำ: ใบสั่งขายที่อ้างอิง — ใบส่งสินค้าที่อ้างอิงใบสั่งขายเดียวกันจะแนะนำให้หักมัดจำนี้
  int? _refSoId;
  String? _refSoDocNo;
  final _descCtrl = TextEditingController();
  String _status = 'Draft';
  // ถอยเป็นร่าง / ยกเลิก: null = ทำได้ หรือรหัสเหตุผลจาก backend
  String? _reverseBlock;
  String? _reverseBlockRef;
  String? _voidBlock;
  String? _voidBlockRef;
  List<DocReverseLog> _reverseHistory = [];
  // พนักงานขาย (ใบแจ้งหนี้/เพิ่มหนี้/ลดหนี้) — ค่าเริ่มต้นจากลูกค้า แก้ได้ระหว่างเป็นร่าง
  List<DocSalesperson> _salespersons = [];
  ArCashSaleReceipt? _cashSale; // ใบแจ้งหนี้ที่ขายเงินสด IM สร้าง → การ์ดรับชำระ (อ่านอย่างเดียว)
  // วงเงินเครดิต: คำขออนุมัติเกินวงเงินของเอกสารนี้ — รออนุมัติ = แก้เอกสารไม่ได้จนกว่าจะถอนคำขอ
  DocCreditState _credit = const DocCreditState();
  final _creditService = CreditApprovalService(AppConfig.apiAr, 'ar_transaction');
  int? _lastSavedId; // id ของเอกสารที่ _save เพิ่งบันทึก (ใช้ตอนบันทึกร่างแล้วขออนุมัติ)

  // Detail rows
  List<_DetailRow> _detailRows = [];
  // คอลัมน์หน่วย — แสดงเมื่อมีบรรทัดที่มีหน่วย (ใบแจ้งหนี้/ลดหนี้/เพิ่มหนี้ที่สร้างจากเอกสาร IM)
  bool get _showUnitCol => _detailRows.any((r) => (r.unitCode ?? '').isNotEmpty);

  // Apply rows (for Receipt/CN)
  List<_ApplyRow> _applyRows = [];
  // ยอดตัดชำระที่บันทึกไว้ในร่างนี้ (server หักออกจากยอดคงค้างแล้ว) — ใช้คำนวณ "รับเต็มยอด" (C10)
  Map<int, double> _savedApplied = {};
  List<ArTransactionHeader> _openInvoices = [];
  final Map<int, TextEditingController> _applyCtrlMap = {};

  // Advance deduction rows (for Receipt)
  List<_ApplyRow> _advanceRows = [];
  List<ArTransactionHeader> _openAdvances = [];
  final Map<int, TextEditingController> _advanceCtrlMap = {};

  // CN deduction rows (for Receipt — แนวทาง B)
  List<_ApplyRow> _cnRows = [];
  List<ArTransactionHeader> _openCreditNotes = [];
  final Map<int, TextEditingController> _cnCtrlMap = {};

  // Advance refund rows (for RDP-65)
  List<_ApplyRow> _advanceRefundRows = [];
  List<ArTransactionHeader> _openAdvancesForRefund = [];
  final Map<int, TextEditingController> _advanceRefundCtrlMap = {};

  // Payment rows (for Receipt / Advance Receipt)
  List<_PaymentRow> _paymentRows = [];

  // ภาษีที่ลูกค้าหัก ณ ที่จ่าย (Receipt เท่านั้น) — กรอกเป็นสกุลเงินเอกสาร เก็บเป็นบาท (× อัตราแลกเปลี่ยน)
  List<_WhtRow> _whtRows = [];
  List<CdWhtType> _whtTypes = [];
  double get _totalWht => _whtRows.fold(0.0, (s, w) => s + (double.tryParse(w.whtCtrl.text) ?? 0));

  // ใบรับชำระ: ค่าธรรมเนียม/ส่วนขาดที่ยอมรับ และยอดรับเกินที่เก็บเป็นเครดิตลูกค้า (สกุลเงินเอกสาร — user 2026-12-30)
  final _feeCtrl = TextEditingController();
  final _excessCtrl = TextEditingController();
  double get _feeFc => _isReceipt ? (double.tryParse(_feeCtrl.text.replaceAll(',', '')) ?? 0) : 0;
  double get _excessFc => _isReceipt ? (double.tryParse(_excessCtrl.text.replaceAll(',', '')) ?? 0) : 0;
  bool _savingCert = false;

  // ข้อมูลวางบิลของแต่ละ invoice (invoice_id → {bc_doc_no, billing_date, billed_amount})
  // โหลดเฉพาะเมื่อ Receipt + requiresBilling
  Map<int, Map<String, dynamic>> _invoiceBcMap = {};

  // Totals
  double _subtotalFc = 0;
  bool _priceIncludesVat = false; // ราคาที่กรอกรวม VAT — ดู lib/utils/vat_calc.dart
  double _discountAmountFc = 0;
  // ส่วนลดท้ายบิล (ใบแจ้งหนี้/ใบเพิ่มหนี้/ใบลดหนี้) — ปันส่วนเข้าแต่ละรายการ (computeSalesDiscounts)
  final _billDiscPctCtrl = TextEditingController();
  final _cashDiscCtrl = TextEditingController();
  double _beforeVatFc = 0;
  double _vatAmountFc = 0;
  double _totalAmountFc = 0;

  final _fmt = NumberFormat('#,##0.00');
  final _dateFmt = DateFormat('dd/MM/yyyy');

  bool get _isReceipt              => _selectedDocType?.sysDocType == arDocTypeReceipt.toString();
  bool get _isCreditNote           => _selectedDocType?.sysDocType == arDocTypeCreditNote.toString();
  bool get _isCreditNoteWithBill   => _selectedDocType?.sysDocType == arDocTypeCreditNoteWithBill.toString();
  bool get _isDebitNoteWithBill    => _selectedDocType?.sysDocType == arDocTypeDebitNoteWithBill.toString();
  bool get _isAdvanceReceipt       => _selectedDocType?.sysDocType == arDocTypeAdvanceReceipt.toString();
  bool get _isAdvanceRefund        => _selectedDocType?.sysDocType == arDocTypeAdvanceRefund.toString();
  bool get _isBillCollection       => _selectedDocType?.sysDocType == arDocTypeBillCollection.toString();
  // Convenience
  bool get _hasDetailRows          => !_isReceipt && !_isAdvanceRefund && !_isDebitNoteWithBill && !_isCreditNoteWithBill && !_isBillCollection;
  bool get _hasApplySection        => _isReceipt || _isCreditNoteWithBill || _isDebitNoteWithBill || _isBillCollection;
  bool get _hasAdvanceRefundSection => _isAdvanceRefund;
  bool get _isInvoice              => _selectedDocType?.sysDocType == arDocTypeInvoice.toString();
  // ส่วนลดเอกสารขาย: ขั้นบันได + เงินของรายการ + ท้ายบิล % / เงินสด (มิเรอร์ backend applyArSalesDiscounts)
  bool get _salesDiscountMode      => const ['10', '30', '50'].contains(_selectedDocType?.sysDocType);
  // เอกสารขายที่มีพนักงานขาย (ตั้งหนี้ / เพิ่มหนี้ / ลดหนี้)
  bool get _hasSalespersons        => const ['10', '30', '35', '50', '55'].contains(_selectedDocType?.sysDocType);
  // ตรวจวงเงินเครดิต (ตั้งหนี้ / เพิ่มหนี้ / ลดหนี้) — ยอดรวม VAT สกุลท้องถิ่น ใบลดหนี้ติดลบ
  bool get _hasCreditCheck         => _hasSalespersons;
  double get _creditAmount =>
      (const ['50', '55'].contains(_selectedDocType?.sysDocType) ? -1 : 1) * ((_totalAmountFc - _invAdvanceTotal) * _exchangeRate * 100).roundToDouble() / 100;
  // มัดจำที่หักในใบแจ้งหนี้ (ตอนตั้งหนี้) — ยอดลูกหนี้ของใบนี้ = ยอดรวม − มัดจำที่หัก
  double get _invAdvanceTotal => _isInvoice ? _advanceRows.fold(0.0, (s, a) => s + a.appliedAmountLc) : 0;

  bool _headerExpanded  = true;

  void _syncGlHScroll() {
    final offset = _glBodyHScroll.offset;
    if (_glHeaderHScroll.hasClients && _glHeaderHScroll.offset != offset) {
      _glHeaderHScroll.jumpTo(offset);
    }
    if (_glFooterHScroll.hasClients && _glFooterHScroll.offset != offset) {
      _glFooterHScroll.jumpTo(offset);
    }
  }

  @override
  void initState() {
    super.initState();
    widget.actions?.attach(this);
    _glBodyHScroll.addListener(_syncGlHScroll);
    _initMasterData();
  }

  @override
  void dispose() {
    widget.actions?.detach(this);
    _refNoCtrl.dispose();
    _poNoCtrl.dispose();
    _creditMonthsCtrl.dispose();
    _creditDaysCtrl.dispose();
    _descCtrl.dispose();
    _billDiscPctCtrl.dispose();
    _cashDiscCtrl.dispose();
    _feeCtrl.dispose();
    _excessCtrl.dispose();
    for (final r in _detailRows) r.dispose();
    for (final c in _applyCtrlMap.values) c.dispose();
    for (final c in _advanceCtrlMap.values) c.dispose();
    for (final c in _cnCtrlMap.values) c.dispose();
    for (final c in _advanceRefundCtrlMap.values) c.dispose();
    for (final r in _paymentRows) r.dispose();
    for (final r in _whtRows) r.dispose();
    for (final r in _glEditRows) r.dispose();
    _glHeaderHScroll.dispose();
    _glBodyHScroll.dispose();
    _glFooterHScroll.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant ArTransactionDetailWidget old) {
    super.didUpdateWidget(old);
    if (widget.actions != old.actions) {
      old.actions?.detach(this);
      widget.actions?.attach(this);
    }
    if (widget.transactionId != old.transactionId ||
        widget.viewOnly != old.viewOnly ||
        widget.resetKey != old.resetKey) {
      _loadTransactionData().then((_) async { if (mounted) await _loadDocSetup(); _markClean(); });
    }
  }

  Future<void> _initMasterData() async {
    setState(() => _isLoading = true);
    try {
      final results = await Future.wait([
        _service.fetchDocTypesByUser(),
        _customerService.fetchRows(),
        _accountService.fetchRows(),
        _currencyService.fetchActiveRows(),
        _periodService.fetchOpenGlPeriods(),
        _vatRateService.fetchRows(),
        _dimService.fetchActiveTypes(),
        _branchService.fetchRows(),
      ]);
      _allowedDocTypes = results[0] as List<ModuleDocument>;
      _customers = results[1] as List<ArCustomer>;
      _accounts = results[2] as List<Account>;
      _currencies = results[3] as List<Currency>;
      _openPeriods = results[4] as List<PostingPeriod>;
      _vatRates = (results[5] as List<VatRate>).where((v) => v.isActive).toList();
      _dimTypes = results[6] as List<GlDimensionType>;
      _allBranches = results[7] as List<Branch>;
      try { _whtTypes = await CdWhtTypeService().fetchActiveRows(); } catch (_) { _whtTypes = []; }

      // Load values for each active dimension type
      final dimValueResults = await Future.wait(
        _dimTypes.map((t) => _dimService.fetchValuesByType(t.typeCode)),
      );
      for (int i = 0; i < _dimTypes.length; i++) {
        _dimValues[_dimTypes[i].typeCode] = dimValueResults[i];
      }

      // Set default doc type
      if (_allowedDocTypes.isNotEmpty && _selectedDocType == null) {
        _selectedDocType = _allowedDocTypes.first;
      }
      // Set default currency (สกุลเงินหลัก)
      if (_currencies.isNotEmpty) {
        _selectedCurrency = _currencies.cast<Currency?>()
            .firstWhere((c) => c!.baseCurrencyFlag, orElse: () => null)
            ?? _currencies.first;
      }
      // Set default branch from user's default
      _selectedBranch ??= _authService.defaultBranch;
      await _loadTransactionData();
      await _loadDocSetup();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error loading master: $e')));
    } finally {
      if (mounted) setState(() => _isLoading = false);
      _markClean();
    }
  }

  Future<void> _loadTransactionData() async {
    if (widget.transactionId == null) {
      _resetForm();
      return;
    }
    setState(() => _isLoading = true);
    try {
      final data = await _service.fetchRow(widget.transactionId!);
      final h = data.header;
      setState(() {
        _transactionId = h.id;
        _glEntryId = h.glEntryId;
        _docNo = h.docNo;
        _docDate = h.docDate;
        _dueDate = h.dueDate;
        _billingDate = h.billingDate;
        _expectedPaymentDate = h.expectedPaymentDate;
        _arAccountId = h.arAccountId;
        _exchangeRate = h.exchangeRate;
        _refNoCtrl.text = h.refNo ?? '';
        _poNoCtrl.text = h.customerPoNo ?? '';
        _returnReasonId = h.returnReasonId;
        _creditMonthsCtrl.text = h.creditTermMonths?.toString() ?? '';
        _creditDaysCtrl.text = h.creditTermDays?.toString() ?? '';
        _priceIncludesVat = h.priceIncludesVat;
        _billDiscPctCtrl.text = h.billDiscountPercent != 0 ? _fmtInput(h.billDiscountPercent) : '';
        _cashDiscCtrl.text = h.cashDiscountAmount != 0 ? _fmtInput(h.cashDiscountAmount) : '';
        _feeCtrl.text = h.feeAmountFc != 0 ? h.feeAmountFc.toStringAsFixed(2) : '';
        _excessCtrl.text = h.excessAmountFc != 0 ? h.excessAmountFc.toStringAsFixed(2) : '';
        _refSoId = h.refSoId;
        _refSoDocNo = h.refSoDocNo;
        _poDate = h.customerPoDate;
        _descCtrl.text = h.description ?? '';
        _status = h.status;
        _credit = data.credit;
        _isReadOnly = widget.viewOnly || h.status != 'Draft' || data.credit.isPending;
        _reverseBlock = data.reverseBlock;
        _reverseBlockRef = data.reverseBlockRef;
        _voidBlock = data.voidBlock;
        _voidBlockRef = data.voidBlockRef;
        _reverseHistory = data.reverseHistory;
        _salespersons = data.salespersons;
        _cashSale = data.cashSale;

        // Populate dimension selections from loaded header
        _dimSelections = {
          1: h.dim1Id, 2: h.dim2Id, 3: h.dim3Id, 4: h.dim4Id, 5: h.dim5Id,
        };
        _dimNames = {
          1: h.dim1Name, 2: h.dim2Name, 3: h.dim3Name, 4: h.dim4Name, 5: h.dim5Name,
        };

        if (_allowedDocTypes.isNotEmpty) {
          try { _selectedDocType = _allowedDocTypes.firstWhere((d) => d.id == h.docId); } catch (_) {}
        }
        if (_customers.isNotEmpty) {
          try { _selectedCustomer = _customers.firstWhere((c) => c.id == h.customerId); } catch (_) {}
        }
        if (_currencies.isNotEmpty) {
          try { _selectedCurrency = _currencies.firstWhere((c) => c.id == h.currencyId); } catch (_) {
            try { _selectedCurrency = _currencies.firstWhere((c) => c.currencyCode == h.currencyCode); } catch (_) {}
          }
        }
        // Restore branch from allowed list
        if (h.branchId != null) {
          final branches = _authService.allowedBranches;
          final found = branches.cast<UserBranch?>()
              .firstWhere((b) => b?.branchId == h.branchId, orElse: () => null);
          _selectedBranch = found ?? _authService.defaultBranch;
        }

        // Load detail rows
        for (final r in _detailRows) r.dispose();
        _detailRows = data.details.map((d) => _DetailRow.fromModel(d)).toList();

        // Load apply rows — BC ใช้ bc_* apply types, เอกสารอื่นใช้ invoice/advance/cn
        // _selectedDocType ถูก set แล้วข้างบน ดังนั้น _isBillCollection ใช้งานได้เลย
        // สำหรับ FC transaction ใช้ appliedAmountFc เป็น "entered amount" ใน controller
        final isBc = _isBillCollection;
        final isFcLoad = _selectedCurrency?.baseCurrencyFlag == false;
        double _fcAmt(ArTransactionApply a) =>
            isFcLoad && a.appliedAmountFc > 0 ? a.appliedAmountFc : a.appliedAmountLc;
        _applyRows = data.applies
            .where((a) => isBc
                ? a.applyType == 'bc_invoice'
                : (a.applyType == 'invoice' || a.applyType == 'dn_ref'))
            .map((a) => _ApplyRow(
                  appliedToId: a.appliedToId,
                  appliedToDocNo: a.appliedToDocNo ?? '',
                  appliedToDocDate: a.appliedToDocDate,
                  appliedToTotal: a.appliedToTotal ?? 0,
                  appliedToTotalFc: a.appliedToTotalFc,
                  appliedToExchangeRate: a.appliedToExchangeRate,
                  appliedToDueDate: a.appliedToDueDate,
                  appliedToExpectedPaymentDate: a.appliedToExpectedPaymentDate,
                  appliedAmountLc: _fcAmt(a),
                ))
            .toList();
        _advanceRows = data.applies
            .where((a) => isBc ? a.applyType == 'bc_advance' : (a.applyType == 'advance' || a.applyType == 'inv_advance'))
            .map((a) => _ApplyRow(
                  appliedToId: a.appliedToId,
                  appliedToDocNo: a.appliedToDocNo ?? '',
                  appliedToDocDate: a.appliedToDocDate,
                  appliedToTotal: a.appliedToTotal ?? 0,
                  appliedToTotalFc: a.appliedToTotalFc,
                  appliedToExchangeRate: a.appliedToExchangeRate,
                  appliedToDueDate: a.appliedToDueDate,
                  appliedToExpectedPaymentDate: a.appliedToExpectedPaymentDate,
                  appliedAmountLc: _fcAmt(a),
                ))
            .toList();
        _savedApplied = h.status == 'Draft' ? {for (final a in _applyRows) a.appliedToId: a.appliedAmountLc} : {};
        _cnRows = data.applies
            .where((a) => isBc ? a.applyType == 'bc_cn' : a.applyType == 'cn')
            .map((a) => _ApplyRow(
                  appliedToId: a.appliedToId,
                  appliedToDocNo: a.appliedToDocNo ?? '',
                  appliedToDocDate: a.appliedToDocDate,
                  appliedToTotal: a.appliedToTotal ?? 0,
                  appliedToTotalFc: a.appliedToTotalFc,
                  appliedToExchangeRate: a.appliedToExchangeRate,
                  appliedToDueDate: a.appliedToDueDate,
                  appliedToExpectedPaymentDate: a.appliedToExpectedPaymentDate,
                  appliedAmountLc: _fcAmt(a),
                ))
            .toList();
        _advanceRefundRows = data.applies
            .where((a) => a.applyType == 'advance_refund')
            .map((a) => _ApplyRow(
                  appliedToId: a.appliedToId,
                  appliedToDocNo: a.appliedToDocNo ?? '',
                  appliedToDocDate: a.appliedToDocDate,
                  appliedToTotal: a.appliedToTotal ?? 0,
                  appliedToTotalFc: a.appliedToTotalFc,
                  appliedToExchangeRate: a.appliedToExchangeRate,
                  appliedToDueDate: a.appliedToDueDate,
                  appliedToExpectedPaymentDate: a.appliedToExpectedPaymentDate,
                  appliedAmountLc: _fcAmt(a),
                ))
            .toList();
        for (final r in _paymentRows) r.dispose();
        _paymentRows = data.payments.map((p) => _PaymentRow.fromModel(p, isFcLoad)).toList();
        for (final r in _whtRows) r.dispose();
        final loadRate = h.exchangeRate == 0 ? 1.0 : h.exchangeRate;
        _whtRows = data.whts.map((x) => _WhtRow.fromModel(x, _whtTypes, loadRate)).toList();
      });
      _recalcTotals();
      if (h.status == 'Posted') _loadPostedGl();

      // โหลด open invoices สำหรับ Receipt, CN-55, DN-35
      if ((_isReceipt || _isCreditNoteWithBill || _isDebitNoteWithBill || _isBillCollection) && _selectedCustomer?.id != null) {
        await _loadOpenInvoicesKeepApplied(_selectedCustomer!.id!);
      }
      // โหลด open advances และ open CNs สำหรับ Receipt, BC
      if ((_isReceipt || _isBillCollection || _isInvoice) && _selectedCustomer?.id != null) {
        await _loadOpenAdvancesKeepApplied(_selectedCustomer!.id!);
        await _loadOpenCreditNotesKeepApplied(_selectedCustomer!.id!);
      }
      // โหลดข้อมูลวางบิลเฉพาะ Receipt + ลูกค้าที่ต้องวางบิล
      if (_isReceipt && _selectedCustomer?.id != null &&
          (_selectedCustomer!.requiresBilling)) {
        await _loadInvoiceBillingSummary(_selectedCustomer!.id!);
      }
      // โหลดข้อมูล BC จาก ref_no เพื่อแสดงคอลัมน์วางบิลใน view mode
      if (_isReceipt && _refNoCtrl.text.trim().isNotEmpty && _invoiceBcMap.isEmpty) {
        await _loadBcMapForView(_refNoCtrl.text.trim());
      }
      // โหลด open advances for refund สำหรับ RDP-65
      if (_isAdvanceRefund && _selectedCustomer?.id != null) {
        await _loadOpenAdvancesForRefundKeepApplied(_selectedCustomer!.id!);
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error loading: $e')));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _resetForm() {
    setState(() {
      _cashSale = null;
      _transactionId = 0;
      _glEntryId = null;
      _docNo = 'AUTO';
      _docDate = DateTime.now();
      _billingDate = null;
      _dueDate = null;
      _expectedPaymentDate = null;
      _arAccountId = null;
      _exchangeRate = 1.0;
      _refNoCtrl.clear();
      _poNoCtrl.clear();
      _returnReasonId = null;
      _creditMonthsCtrl.clear();
      _creditDaysCtrl.clear();
      _poDate = null;
      _priceIncludesVat = false;
      _billDiscPctCtrl.clear();
      _cashDiscCtrl.clear();
      _refSoId = null;
      _refSoDocNo = null;
      _descCtrl.clear();
      _status = 'Draft';
      _isReadOnly = false;
      _reverseBlock = null; _reverseBlockRef = null; _voidBlock = null; _voidBlockRef = null; _reverseHistory = [];
      _salespersons = [];
      _credit = const DocCreditState();

      // reset selections ที่ไม่ได้ clear ก่อนหน้านี้
      _selectedDocType = null;
      _selectedBranch  = _authService.defaultBranch;
      _selectedCurrency = _currencies.cast<Currency?>()
          .firstWhere((c) => c!.baseCurrencyFlag, orElse: () => null)
          ?? (_currencies.isNotEmpty ? _currencies.first : null);
      _selectedCustomer = null;
      _docSetup = null;

      _dimSelections = {};
      _dimNames = {};

      for (final r in _detailRows) r.dispose();
      _detailRows = [];

      _applyRows = [];
      _savedApplied = {};
      _openInvoices = [];
      for (final c in _applyCtrlMap.values) c.dispose();
      _applyCtrlMap.clear();

      _advanceRows = [];
      _openAdvances = [];
      for (final c in _advanceCtrlMap.values) c.dispose();
      _advanceCtrlMap.clear();

      _cnRows = [];
      _openCreditNotes = [];
      for (final c in _cnCtrlMap.values) c.dispose();
      _cnCtrlMap.clear();

      _advanceRefundRows = [];
      _openAdvancesForRefund = [];
      for (final c in _advanceRefundCtrlMap.values) c.dispose();
      _advanceRefundCtrlMap.clear();

      for (final r in _paymentRows) r.dispose();
      _paymentRows = [];
      for (final r in _whtRows) r.dispose();
      _whtRows = [];
      _feeCtrl.clear();
      _excessCtrl.clear();

      for (final r in _glEditRows) r.dispose();
      _glEditRows = [];

      _invoiceBcMap = {};

      _recalcTotals();
    });
  }

  // แก้ระยะเครดิต → วันครบกำหนดใหม่ (ว่างทั้งคู่ = คงวันครบกำหนดเดิม)
  void _onCreditTermChanged() {
    setState(() {
      if (_creditMonths > 0 || _creditDays > 0) {
        _dueDate = _calcDueDate(_docDate, _billingDate, _selectedCustomer?.billingConditions ?? const [], _creditMonths, _creditDays);
      }
      _expectedPaymentDate = _calcExpectedPaymentDate(_billingDate, _dueDate);
    });
  }

  // คำนวณวันครบกำหนด — ตรงกับ _previewCalcDueDate ใน ar_customer_detail_widget
  DateTime _calcDueDate(
      DateTime invoiceDate,
      DateTime? billingDate,
      List<ArCustomerBillingCondition> conditions,
      int months,
      int days) {
    final useFromBilling =
        billingDate != null && conditions.any((c) => c.dueFromBillingDate);
    var base = useFromBilling ? billingDate! : invoiceDate;
    if (months > 0) base = DateTime(base.year, base.month + months, base.day);
    if (days > 0) base = base.add(Duration(days: days));
    return base;
  }

  // คำนวณวันที่วางบิล — ตรงกับ _previewCalcBillingDate ใน ar_customer_detail_widget
  DateTime? _calcBillingDate(DateTime docDate, List<ArCustomerBillingCondition> conditions) {
    if (conditions.isEmpty) return null;
    final cond = conditions.reduce((a, b) => a.sortOrder <= b.sortOrder ? a : b);

    if (cond.billWithDelivery) return docDate;

    if (cond.billingDayOfMonth.isNotEmpty) {
      final days = [...cond.billingDayOfMonth]..sort();
      for (final day in days) {
        final lastDay = DateTime(docDate.year, docDate.month + 1, 0).day;
        final candidate = day == 31
            ? DateTime(docDate.year, docDate.month + 1, 0)
            : DateTime(docDate.year, docDate.month, day.clamp(1, lastDay));
        if (!candidate.isBefore(docDate)) return candidate;
      }
      final d = days.first;
      return d == 31
          ? DateTime(docDate.year, docDate.month + 2, 0)
          : DateTime(docDate.year, docDate.month + 1, d.clamp(1, 28));
    }

    if (cond.billingDayOfWeek.isNotEmpty) {
      if (cond.billingWeekOfMonth.isNotEmpty) {
        for (int m = 0; m <= 2; m++) {
          final totalMonth = docDate.month + m;
          final y = docDate.year + (totalMonth - 1) ~/ 12;
          final mo = ((totalMonth - 1) % 12) + 1;
          for (final wd in cond.billingDayOfWeek) {
            for (final wom in cond.billingWeekOfMonth) {
              final d = _nthWeekdayOfMonth(y, mo, wd, wom);
              if (d != null && !d.isBefore(docDate)) return d;
            }
          }
        }
      } else {
        for (int offset = 0; offset <= 13; offset++) {
          final candidate = docDate.add(Duration(days: offset));
          if (cond.billingDayOfWeek.contains(candidate.weekday % 7)) return candidate;
        }
      }
    }

    return null;
  }

  // คำนวณวันที่ weekday ลำดับที่ weekOfMonth ของเดือน
  DateTime? _nthWeekdayOfMonth(int year, int month, int weekday, int weekOfMonth) {
    if (weekOfMonth == -1) {
      final last = DateTime(year, month + 1, 0).day;
      for (int d = last; d >= 1; d--) {
        if (DateTime(year, month, d).weekday % 7 == weekday) return DateTime(year, month, d);
      }
    } else {
      int count = 0;
      for (int d = 1; d <= 31; d++) {
        final date = DateTime(year, month, d);
        if (date.month != month) break;
        if (date.weekday % 7 == weekday) {
          count++;
          if (count == weekOfMonth) return date;
        }
      }
    }
    return null;
  }

  List<DateTime> _generatePaymentCandidates(
      DateTime startDate, ArCustomerPaymentCondition cond, int maxMonths) {
    final result = <DateTime>[];
    for (int m = 0; m <= maxMonths; m++) {
      final totalMonth = startDate.month + m;
      final y  = startDate.year + (totalMonth - 1) ~/ 12;
      final mo = ((totalMonth - 1) % 12) + 1;
      if (cond.paymentDayOfMonth.isNotEmpty) {
        for (final day in cond.paymentDayOfMonth) {
          final lastDay = DateTime(y, mo + 1, 0).day;
          final d = day == 31
              ? DateTime(y, mo + 1, 0)
              : DateTime(y, mo, day.clamp(1, lastDay));
          if (!d.isBefore(startDate)) result.add(d.add(Duration(days: cond.additionalDays)));
        }
      } else if (cond.paymentDayOfWeek.isNotEmpty) {
        if (cond.paymentWeekOfMonth.isNotEmpty) {
          for (final wd in cond.paymentDayOfWeek) {
            for (final wom in cond.paymentWeekOfMonth) {
              final d = _nthWeekdayOfMonth(y, mo, wd, wom);
              if (d != null && !d.isBefore(startDate)) result.add(d.add(Duration(days: cond.additionalDays)));
            }
          }
        } else {
          for (int day = 1; day <= 31; day++) {
            final d = DateTime(y, mo, day);
            if (d.month != mo) break;
            if (!d.isBefore(startDate) && cond.paymentDayOfWeek.contains(d.weekday % 7)) {
              result.add(d.add(Duration(days: cond.additionalDays)));
            }
          }
        }
      }
    }
    return result;
  }

  // คำนวณวันที่ชำระ (คาด) จากเงื่อนไขการรับชำระของลูกค้า
  DateTime? _calcExpectedPaymentDate(DateTime? billingDate, DateTime? dueDate) {
    if (dueDate == null) return null;
    final conditions = _selectedCustomer?.paymentConditions ?? [];
    if (conditions.isEmpty) return dueDate;
    final cond = conditions.reduce((a, b) => a.sortOrder <= b.sortOrder ? a : b);
    final base = billingDate ?? dueDate;
    final maxM = cond.withinMonthsFromBilling > 0 ? cond.withinMonthsFromBilling + 1 : 6;
    var candidates = _generatePaymentCandidates(base, cond, maxM);
    if (cond.withinMonthsFromBilling > 0) {
      final limit = DateTime(base.year, base.month + cond.withinMonthsFromBilling, base.day);
      candidates = candidates.where((d) => !d.isAfter(limit)).toList();
    }
    if (candidates.isEmpty) return dueDate;
    final onOrAfter = candidates.where((d) => !d.isBefore(dueDate)).toList();
    if (onOrAfter.isNotEmpty) { onOrAfter.sort(); return onOrAfter.first; }
    candidates.sort((a, b) => b.compareTo(a));
    return candidates.first;
  }

  Future<void> _selectBillingDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _billingDate ?? _docDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() {
      _billingDate = picked;
      // ถ้า dueFromBillingDate ให้คำนวณวันครบกำหนดใหม่จากวันวางบิลที่เปลี่ยน
      if (_selectedCustomer != null && (_creditMonths > 0 || _creditDays > 0)) {
        _dueDate = _calcDueDate(_docDate, _billingDate, _selectedCustomer!.billingConditions, _creditMonths, _creditDays);
      }
      _expectedPaymentDate = _calcExpectedPaymentDate(_billingDate, _dueDate);
    });
  }

  // พนักงานขายของลูกค้า → ค่าเริ่มต้นของเอกสาร (รายชื่ออย่างเดียว)
  Future<void> _loadCustomerSalespersons(int customerId) async {
    try {
      final c = await _customerService.fetchRow(customerId);
      if (!mounted || _selectedCustomer?.id != customerId) return;
      setState(() => _salespersons = DocSalesperson.namesOnly(c.salespersons));
    } catch (_) {}
  }

  // ใบมัดจำ: เลือกใบสั่งขายของลูกค้านี้
  Future<void> _pickRefSo() async {
    final isEnglish = _isEnglish;
    final customerId = _selectedCustomer?.id;
    if (customerId == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(isEnglish ? 'Please select a customer first' : 'กรุณาเลือกลูกค้าก่อน')));
      return;
    }
    final o = await showOrderRefPicker(context,
        title: isEnglish ? 'Select Sales Order' : 'เลือกใบสั่งขาย',
        isEnglish: isEnglish,
        load: () async => (await SoTransactionService().fetchRows(customerId: customerId))
            .map((h) => OrderRef(id: h.id, docNo: h.docNo, docDate: h.docDate, status: h.status,
                totalAmountLc: h.totalAmountLc != 0 ? h.totalAmountLc : h.totalValueLc))
            .toList());
    if (o != null && mounted) setState(() { _refSoId = o.id; _refSoDocNo = o.docNo; });
  }

  void _onCustomerChanged(ArCustomer? customer) {
    if (!_isReadOnly) {
      _salespersons = [];
      if (customer?.id != null) _loadCustomerSalespersons(customer!.id!);
    }
    setState(() {
      if (customer?.id != _selectedCustomer?.id) { _refSoId = null; _refSoDocNo = null; }
      _selectedCustomer = customer;
      // Default AR account from customer
      _arAccountId = customer?.arAccountId;
      // Default billing date from billing conditions
      _billingDate = customer != null
          ? _calcBillingDate(_docDate, customer.billingConditions)
          : null;
      // ระยะเครดิตของเอกสาร = ค่าของลูกค้า (แก้ได้) แล้วคำนวณวันครบกำหนด
      _creditMonthsCtrl.text = customer != null && customer.creditTermMonths > 0 ? '${customer.creditTermMonths}' : '';
      _creditDaysCtrl.text = customer != null && customer.creditTermDays > 0 ? '${customer.creditTermDays}' : '';
      if (customer != null && (customer.creditTermMonths > 0 || customer.creditTermDays > 0)) {
        _dueDate = _calcDueDate(_docDate, _billingDate, customer.billingConditions,
            customer.creditTermMonths, customer.creditTermDays);
      }
      _expectedPaymentDate = _calcExpectedPaymentDate(_billingDate, _dueDate);
      // Default currency and exchange rate from customer
      if (customer != null && customer.currencyCode.isNotEmpty) {
        final matched = _currencies.cast<Currency?>()
            .firstWhere((c) => c!.currencyCode == customer.currencyCode, orElse: () => null);
        if (matched != null) {
          _selectedCurrency = matched;
          _exchangeRate = matched.baseRate > 0 ? matched.baseRate : 1.0;
        }
      }
    });
    // Load open invoices สำหรับ Receipt, CN-55, DN-35, BC
    if ((_isReceipt || _isCreditNoteWithBill || _isDebitNoteWithBill || _isBillCollection) && customer != null) {
      _loadOpenInvoices(customer.id!);
    }
    // Load open advances และ CNs สำหรับ Receipt, BC
    if ((_isReceipt || _isBillCollection || _isInvoice) && customer != null) {
      _loadOpenAdvances(customer.id!);
      _loadOpenCreditNotes(customer.id!);
    }
    // โหลดข้อมูลวางบิลเฉพาะ Receipt + ลูกค้าที่ต้องวางบิล
    if (_isReceipt && customer != null && customer.requiresBilling) {
      _loadInvoiceBillingSummary(customer.id!);
    }
    // Load open advances for refund สำหรับ RDP-65
    if (_isAdvanceRefund && customer != null) {
      _loadOpenAdvancesForRefund(customer.id!);
    }
  }

  Future<void> _loadOpenInvoices(int customerId) async {
    try {
      final invoices = await _service.fetchOpenInvoices(customerId);
      // dispose controllers ของ invoice เก่าก่อน
      for (final c in _applyCtrlMap.values) c.dispose();
      _applyCtrlMap.clear();
      setState(() => _openInvoices = invoices);
      // auto-fill ยอดคงเหลือสำหรับ invoice ที่ billing_date ตรงกับ doc_date
      _autoFillBillCollection();
    } catch (_) {}
  }

  // สำหรับวางบิล: ถ้า billing_date ของ invoice ตรงกับ doc_date ของเอกสาร
  // ให้ pre-fill ยอดคงเหลือเข้าช่องชำระ/หักกลบ (ยังแก้ไขได้)
  void _autoFillBillCollection() {
    if (!_isBillCollection) return;
    final isFc = _selectedCurrency?.baseCurrencyFlag == false;
    final dd = DateTime(_docDate.year, _docDate.month, _docDate.day);
    bool changed = false;
    for (final inv in _openInvoices) {
      if (inv.billingDate == null) continue;
      final bd = DateTime(
          inv.billingDate!.year, inv.billingDate!.month, inv.billingDate!.day);
      if (bd != dd) continue;
      if (inv.balanceAmountLc <= 0) continue;
      // ไม่ override ถ้ามีค่าอยู่แล้ว
      if (_applyRows.any((a) => a.appliedToId == inv.id)) continue;
      final fillAmt = isFc && inv.exchangeRate > 0
          ? inv.balanceAmountLc / inv.exchangeRate
          : inv.balanceAmountLc;
      _applyRows.add(_ApplyRow(
        appliedToId: inv.id,
        appliedToDocNo: inv.docNo,
        appliedToDocDate: inv.docDate,
        appliedToTotal: isFc ? inv.totalAmountFc : inv.totalAmountLc,
        appliedAmountLc: fillAmt,
      ));
      final ctrl = _applyCtrlMap[inv.id];
      if (ctrl != null) {
        ctrl.text = fillAmt.toStringAsFixed(2);
      } else {
        _applyCtrlMap[inv.id] = TextEditingController(
            text: fillAmt.toStringAsFixed(2));
      }
      changed = true;
    }
    if (changed && mounted) setState(() => _recalcTotals());
  }

  // โหลด open invoices โดยไม่ clear _applyCtrlMap
  // ใช้เมื่อ _applyRows มีข้อมูลอยู่แล้ว (กรณีโหลดเอกสารที่บันทึกไว้)
  Future<void> _loadOpenInvoicesKeepApplied(int customerId) async {
    try {
      final invoices = await _service.fetchOpenInvoices(customerId);
      // เพิ่ม invoices ที่อยู่ใน _applyRows แต่ไม่อยู่ใน open list
      // (เช่น invoice ที่ชำระครบแล้วหลัง Post จึงหายจาก open list แต่ยังต้องแสดง)
      final openIds = invoices.map((i) => i.id).toSet();
      final missingApplied = _applyRows
          .where((a) => !openIds.contains(a.appliedToId))
          .map((a) => ArTransactionHeader(
                id: a.appliedToId,
                docId: 0,
                docNo: a.appliedToDocNo,
                docDate: a.appliedToDocDate ?? DateTime.now(),
                customerId: customerId,
                exchangeRate: a.appliedToExchangeRate ?? 1.0,
                totalAmountLc: a.appliedToTotal ?? 0,
                totalAmountFc: a.appliedToTotalFc ?? a.appliedToTotal ?? 0,
                paidAmountLc: a.appliedToTotal ?? 0,
                balanceAmountLc: 0,
                dueDate: a.appliedToDueDate,
                expectedPaymentDate: a.appliedToExpectedPaymentDate,
                status: 'Posted',
              ))
          .toList();
      if (!mounted) return;
      setState(() => _openInvoices = [...invoices, ...missingApplied]);
      // sync controllers จาก _applyRows ให้มี text ถูกต้อง
      for (final a in _applyRows) {
        if (_applyCtrlMap.containsKey(a.appliedToId)) {
          _applyCtrlMap[a.appliedToId]!.text = a.appliedAmountLc.toStringAsFixed(2);
        } else {
          _applyCtrlMap[a.appliedToId] =
              TextEditingController(text: a.appliedAmountLc.toStringAsFixed(2));
        }
      }
    } catch (_) {}
  }

  Future<void> _loadOpenAdvances(int customerId) async {
    try {
      final advances = await _service.fetchOpenAdvances(customerId);
      for (final c in _advanceCtrlMap.values) c.dispose();
      _advanceCtrlMap.clear();
      setState(() => _openAdvances = advances);
    } catch (_) {}
  }

  Future<void> _loadOpenAdvancesKeepApplied(int customerId) async {
    try {
      final advances = await _service.fetchOpenAdvances(customerId);
      final openIds = advances.map((a) => a.id).toSet();
      final missing = _advanceRows
          .where((a) => !openIds.contains(a.appliedToId))
          .map((a) => ArTransactionHeader(
                id: a.appliedToId,
                docId: 0,
                docNo: a.appliedToDocNo,
                docDate: a.appliedToDocDate ?? DateTime.now(),
                customerId: customerId,
                exchangeRate: a.appliedToExchangeRate ?? 1.0,
                totalAmountLc: a.appliedToTotal ?? 0,
                totalAmountFc: a.appliedToTotalFc ?? a.appliedToTotal ?? 0,
                paidAmountLc: a.appliedToTotal ?? 0,
                balanceAmountLc: 0,
                status: 'Posted',
              ))
          .toList();
      if (!mounted) return;
      setState(() => _openAdvances = [...advances, ...missing]);
      for (final a in _advanceRows) {
        if (_advanceCtrlMap.containsKey(a.appliedToId)) {
          _advanceCtrlMap[a.appliedToId]!.text = a.appliedAmountLc.toStringAsFixed(2);
        } else {
          _advanceCtrlMap[a.appliedToId] =
              TextEditingController(text: a.appliedAmountLc.toStringAsFixed(2));
        }
      }
    } catch (_) {}
  }

  Future<void> _loadOpenCreditNotes(int customerId) async {
    try {
      final cns = await _service.fetchOpenCreditNotes(customerId);
      for (final c in _cnCtrlMap.values) c.dispose();
      _cnCtrlMap.clear();
      if (mounted) setState(() => _openCreditNotes = cns);
    } catch (_) {}
  }

  Future<void> _loadOpenCreditNotesKeepApplied(int customerId) async {
    try {
      final cns = await _service.fetchOpenCreditNotes(customerId);
      final openIds = cns.map((c) => c.id).toSet();
      final missing = _cnRows
          .where((r) => !openIds.contains(r.appliedToId))
          .map((r) => ArTransactionHeader(
                id: r.appliedToId,
                docId: 0,
                docNo: r.appliedToDocNo,
                docDate: r.appliedToDocDate ?? DateTime.now(),
                customerId: customerId,
                exchangeRate: r.appliedToExchangeRate ?? 1.0,
                totalAmountLc: r.appliedToTotal ?? 0,
                totalAmountFc: r.appliedToTotalFc ?? r.appliedToTotal ?? 0,
                paidAmountLc: r.appliedToTotal ?? 0,
                balanceAmountLc: 0,
                status: 'Posted',
              ))
          .toList();
      if (!mounted) return;
      setState(() => _openCreditNotes = [...cns, ...missing]);
      for (final r in _cnRows) {
        if (_cnCtrlMap.containsKey(r.appliedToId)) {
          _cnCtrlMap[r.appliedToId]!.text = r.appliedAmountLc.toStringAsFixed(2);
        } else {
          _cnCtrlMap[r.appliedToId] =
              TextEditingController(text: r.appliedAmountLc.toStringAsFixed(2));
        }
      }
    } catch (_) {}
  }

  // โหลดข้อมูลวางบิลเฉพาะเมื่อ Receipt + ลูกค้าต้องวางบิล
  Future<void> _loadInvoiceBillingSummary(int customerId) async {
    try {
      final map = await _service.fetchInvoiceBillingSummary(customerId);
      if (mounted) setState(() => _invoiceBcMap = map);
    } catch (_) {}
  }

  // โหลดข้อมูล BC จาก ref_no เพื่อแสดงคอลัมน์วางบิลใน view mode
  // ใช้ viewOnly=true เพื่อข้ามการตรวจสอบสถานะ (BC ที่ชำระแล้วก็ดึงได้)
  Future<void> _loadBcMapForView(String refNo) async {
    try {
      final bc = await _service.fetchBillCollectionByDocNo(refNo, viewOnly: true);
      if (bc == null || !mounted) return;
      final bcDate = bc.header.billingDate ?? bc.header.docDate;
      final matchedCcy = _currencies.cast<Currency?>().firstWhere(
        (c) => c!.id == bc.header.currencyId || c!.currencyCode == bc.header.currencyCode,
        orElse: () => null,
      );
      final isFcBc = matchedCcy?.baseCurrencyFlag == false;
      double bcAmt(ArTransactionApply a) =>
          isFcBc && a.appliedAmountFc > 0 ? a.appliedAmountFc : a.appliedAmountLc;
      final newBcMap = <int, Map<String, dynamic>>{};
      for (final a in bc.applies.where((a) => a.applyType == 'bc_invoice')) {
        newBcMap[a.appliedToId] = {
          'bc_doc_no': bc.header.docNo,
          'billing_date': bcDate.toIso8601String(),
          'billed_amount': bcAmt(a),
        };
      }
      if (mounted) setState(() => _invoiceBcMap = newBcMap);
    } catch (_) {}
  }

  Future<void> _loadOpenAdvancesForRefund(int customerId) async {
    try {
      final advances = await _service.fetchOpenAdvancesForRefund(customerId);
      for (final c in _advanceRefundCtrlMap.values) c.dispose();
      _advanceRefundCtrlMap.clear();
      if (mounted) setState(() => _openAdvancesForRefund = advances);
    } catch (_) {}
  }

  Future<void> _loadOpenAdvancesForRefundKeepApplied(int customerId) async {
    try {
      final advances = await _service.fetchOpenAdvancesForRefund(customerId);
      final openIds = advances.map((a) => a.id).toSet();
      final missing = _advanceRefundRows
          .where((a) => !openIds.contains(a.appliedToId))
          .map((a) => ArTransactionHeader(
                id: a.appliedToId,
                docId: 0,
                docNo: a.appliedToDocNo,
                docDate: a.appliedToDocDate ?? DateTime.now(),
                customerId: customerId,
                exchangeRate: a.appliedToExchangeRate ?? 1.0,
                totalAmountLc: a.appliedToTotal ?? 0,
                totalAmountFc: a.appliedToTotalFc ?? a.appliedToTotal ?? 0,
                paidAmountLc: a.appliedToTotal ?? 0,
                balanceAmountLc: 0,
                status: 'Posted',
              ))
          .toList();
      if (!mounted) return;
      setState(() => _openAdvancesForRefund = [...advances, ...missing]);
      for (final a in _advanceRefundRows) {
        if (_advanceRefundCtrlMap.containsKey(a.appliedToId)) {
          _advanceRefundCtrlMap[a.appliedToId]!.text = a.appliedAmountLc.toStringAsFixed(2);
        } else {
          _advanceRefundCtrlMap[a.appliedToId] =
              TextEditingController(text: a.appliedAmountLc.toStringAsFixed(2));
        }
      }
    } catch (_) {}
  }

  Future<void> _loadDocSetup() async {
    final docCode = _selectedDocType?.docCode;
    if (docCode == null) {
      if (mounted) setState(() => _docSetup = null);
      return;
    }
    try {
      final setup = await _glSetupService.fetchRow(docCode);
      if (mounted) {
        // บรรทัดที่ยังใช้บัญชีเริ่มต้นของประเภทเอกสารเดิม (หรือยังไม่มีบัญชี) เปลี่ยนตามประเภทเอกสารใหม่
        final oldDefault = _docSetup?.revenueAccountId;
        setState(() {
          _docSetup = setup;
          if (!_isReadOnly) {
            for (final r in _detailRows) {
              if (r.revenueAccountId == null || r.revenueAccountId == oldDefault) r.revenueAccountId = setup.revenueAccountId;
            }
          }
        });
        if (!_isReadOnly) _rebuildGlRows();
      }
    } catch (_) {
      if (mounted) setState(() => _docSetup = null);
    }
  }

  void _rebuildGlRows() {
    final lines = _computeGlPreview();
    for (final r in _glEditRows) r.dispose();
    setState(() {
      _glEditRows = lines.map((l) => _GlEditRow.fromLine(l,
        dimIds: l.dims ?? Map<int, int?>.from(_dimSelections),
        dimNames: Map<int, String?>.from(_dimNames),
      )).toList();
    });
  }

  Future<void> _loadPostedGl() async {
    if (_glEntryId == null || !mounted) return;
    setState(() => _glLoading = true);
    try {
      final result = await _glEntryService.fetchEntryDetail(_glEntryId!);
      final details = result['details'] as List<GlEntryDetail>;
      for (final r in _glEditRows) r.dispose();
      if (mounted) {
        setState(() {
          _glEditRows = details.map(_GlEditRow.fromDetail).toList();
          _glLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _glLoading = false);
    }
  }

  bool _validatePeriod(DateTime date) {
    final d = DateTime(date.year, date.month, date.day); // strip time component
    return _openPeriods.any((p) =>
        !d.isBefore(p.periodStartDate) && !d.isAfter(p.periodEndDate));
  }

  // วันที่เอกสารอ้างอิงต้องไม่เกินวันที่เอกสารธุรกรรม
  bool _isInvoiceDateValid(DateTime? docDate) {
    if (docDate == null) return true;
    final d = DateTime(docDate.year, docDate.month, docDate.day);
    final txDate = DateTime(_docDate.year, _docDate.month, _docDate.day);
    return !d.isAfter(txDate);
  }

  Future<void> _selectDate(bool isDueDate) async {
    final initial = isDueDate ? (_dueDate ?? _docDate) : _docDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null) return;
    if (!isDueDate && !_validatePeriod(picked)) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_isEnglish ? 'Document date must be within an open accounting period' : 'วันที่เอกสารต้องอยู่ในงวดบัญชีที่เปิดใช้งาน'), backgroundColor: Colors.red),
      );
      return;
    }
    setState(() {
      if (isDueDate) {
        _dueDate = picked;
      } else {
        _docDate = picked;
        if (_selectedCustomer != null) {
          _billingDate = _calcBillingDate(picked, _selectedCustomer!.billingConditions);
          if (_creditMonths > 0 || _creditDays > 0) {
            _dueDate = _calcDueDate(picked, _billingDate, _selectedCustomer!.billingConditions, _creditMonths, _creditDays);
          }
        }
      }
      _expectedPaymentDate = _calcExpectedPaymentDate(_billingDate, _dueDate);
    });
  }

  void _addDetailRow() {
    final defaultVat = _vatRates.cast<VatRate?>()
        .firstWhere((v) => v!.rate > 0, orElse: () => _vatRates.isNotEmpty ? _vatRates.first : null);
    setState(() => _detailRows.add(_DetailRow(
      revenueAccountId: _docSetup?.revenueAccountId,
      vatType: defaultVat?.vatCode ?? '',
      vatRate: defaultVat?.rate ?? 0.0,
    )));
  }

  void _removeDetailRow(int index) {
    setState(() {
      _detailRows[index].dispose();
      _detailRows.removeAt(index);
      _recalcTotals();
    });
  }

  // ยอดของบรรทัด (ก่อน VAT) ตามตัวเลือกราคารวม VAT
  LineAmounts _amt(_DetailRow r, [Map<_DetailRow, SalesLineDiscount>? sd]) => calcLineAmounts(
        qty: _n(r.qtyCtrl.text),
        price: _n(r.priceCtrl.text),
        discountPercent: _salesDiscountMode ? 0 : _n(r.discPctCtrl.text),
        discountAmount: _salesDiscountMode ? ((sd ?? _salesDiscounts())[r]?.total ?? 0) : null,
        vatRate: r.vatRate,
        noVat: r.vatType == 'NOVAT',
        priceIncludesVat: _priceIncludesVat,
      );

  static double _n(String s) => double.tryParse(s.trim()) ?? 0;
  static String _fmtInput(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();
  double get _billDiscPct => _n(_billDiscPctCtrl.text);
  double get _cashDisc => _n(_cashDiscCtrl.text);
  bool get _hasBillDiscount => _billDiscPct != 0 || _cashDisc != 0;

  // ส่วนลดของแต่ละบรรทัด (หน่วยเดียวกับราคาที่กรอก): own = ขั้นบันได + เงิน, bill = ส่วนที่ปันมาจากท้ายบิล
  Map<_DetailRow, SalesLineDiscount> _salesDiscounts() {
    final res = computeSalesDiscounts([
      for (final r in _detailRows)
        SalesDiscountInput(
          entered: _n(r.qtyCtrl.text) * _n(r.priceCtrl.text),
          stepText: r.discPctCtrl.text,
          lineAmount: _n(r.lineDiscAmtCtrl.text),
        ),
    ], billDiscountPercent: _billDiscPct, cashDiscountAmount: _cashDisc);
    return {for (var i = 0; i < _detailRows.length; i++) _detailRows[i]: res[i]};
  }

  // ส่วนลดท้ายบิลเปลี่ยนยอดของทุกบรรทัด — ปรับช่องรวมของทุกบรรทัด
  void _refreshLineTotals() {
    final sd = _salesDiscountMode ? _salesDiscounts() : null;
    for (final r in _detailRows) {
      r.totalCtrl.text = _amt(r, sd).total.toStringAsFixed(2);
    }
    _recalcTotals();
  }

  // ส่วนลดเกินยอด: รายการ (ขั้นบันได + เงิน) เกินยอดของรายการ / ขั้นบันไดผิดรูปแบบ / ท้ายบิล % เกิน 100 / เงินสดเกินยอดคงเหลือ
  bool _checkSalesDiscountTotals() {
    final isEnglish = _isEnglish;
    void warn(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m), backgroundColor: Colors.red));
    if (_billDiscPct < 0 || _billDiscPct > 100) {
      warn(isEnglish ? 'Bill discount must be 0-100%' : 'ส่วนลดท้ายบิลต้องอยู่ระหว่าง 0-100%');
      return false;
    }
    double remaining = 0;
    for (var i = 0; i < _detailRows.length; i++) {
      final r = _detailRows[i];
      final label = r.itemCodeCtrl.text.isNotEmpty ? r.itemCodeCtrl.text : (isEnglish ? 'Line ${i + 1}' : 'รายการที่ ${i + 1}');
      final step = parseStepDiscount(r.discPctCtrl.text);
      if (!step.valid) {
        warn('$label: ${isEnglish ? 'discount must be % separated by + (max $maxDiscountSteps steps), e.g. 10+5+2' : 'ส่วนลดต้องเป็น % คั่นด้วย + ไม่เกิน $maxDiscountSteps ขั้น เช่น 10+5+2'}');
        return false;
      }
      final entered = _n(r.qtyCtrl.text) * _n(r.priceCtrl.text);
      final own = entered * (1 - step.factor) + _n(r.lineDiscAmtCtrl.text);
      if (own > entered + 0.005) {
        warn('$label: ${isEnglish ? 'line discount exceeds the line amount' : 'ส่วนลดของรายการมากกว่ายอดของรายการ'}');
        return false;
      }
      remaining += entered - own;
    }
    remaining -= remaining * _billDiscPct / 100;
    if (_cashDisc < 0 || _cashDisc > remaining + 0.005) {
      warn(isEnglish ? 'Cash discount exceeds the remaining amount' : 'ส่วนลดเงินสดท้ายบิลมากกว่ายอดหลังส่วนลด');
      return false;
    }
    return true;
  }


  

  void _recalcTotals() {
    double subFc = 0;
    double discFc = 0;
    double vatFc = 0;
    if (_isReceipt || _isBillCollection) {
      // Receipt / BC: total = sum(invoice applies) - advance - CN deductions - WHT (receipt)
      final applied    = _applyRows.fold(0.0, (s, a) => s + a.appliedAmountLc);
      final advanced   = _advanceRows.fold(0.0, (s, a) => s + a.appliedAmountLc);
      final cnDeducted = _cnRows.fold(0.0, (s, a) => s + a.appliedAmountLc);
      // ใบรับชำระ: − ค่าธรรมเนียม/ส่วนขาด + ยอดรับเกิน (เงินที่รับจริง)
      subFc = applied - advanced - cnDeducted - (_isReceipt ? _totalWht + _feeFc - _excessFc : 0);
    } else if (_isCreditNoteWithBill || _isDebitNoteWithBill) {
      // CN-55 / DN-35: total = sum of apply rows (no detail lines)
      subFc = _applyRows.fold(0.0, (s, a) => s + a.appliedAmountLc);
    } else if (_isAdvanceRefund) {
      // For advance refund: total = sum of refunded advances
      subFc = _advanceRefundRows.fold(0.0, (s, a) => s + a.appliedAmountLc);
    } else {
      final sd = _salesDiscountMode ? _salesDiscounts() : null;
      for (final r in _detailRows) {
        final amt = _amt(r, sd);
        final sub = amt.gross;
        final disc = amt.discount;
        final vat = amt.vat;
        subFc += sub;
        discFc += disc;
        vatFc += vat;
      }
    }
    final beforeVat = subFc - discFc;
    setState(() {
      _subtotalFc = subFc;
      _discountAmountFc = discFc;
      _beforeVatFc = beforeVat;
      _vatAmountFc = vatFc;
      _totalAmountFc = beforeVat + vatFc;
    });
    if (!_isReadOnly) _rebuildGlRows();
  }

  // Post: ตรวจวงเงินก่อน — เกินและยังไม่ได้รับอนุมัติ ให้เลือกบันทึกร่างแล้วขออนุมัติ
  Future<void> _onPost() async {
    // ใบรับชำระ: วิธีรับชำระต้องรวมเท่ายอดที่ต้องรับ (B5) — แจ้งชัดก่อนส่ง แทน "เดบิตไม่เท่าเครดิต" จาก server
    if (_isReceipt) {
      final e = _isEnglish;
      final paid = _paymentRows.fold(0.0, (s, r) => s + (double.tryParse(r.amountCtrl.text) ?? 0));
      final diff = _totalAmountFc - paid;
      String? msg;
      if (_totalAmountFc > 0.005 && _paymentRows.isEmpty) {
        msg = e ? 'Add a payment method (amount to receive ${_fmt.format(_totalAmountFc)})' : 'ยังไม่ได้ระบุวิธีรับชำระ (ยอดที่ต้องรับ ${_fmt.format(_totalAmountFc)})';
      } else if (_paymentRows.isNotEmpty && diff.abs() > 0.005) {
        msg = e
            ? 'Payment methods total ${_fmt.format(paid)} but ${_fmt.format(_totalAmountFc)} is due (${diff > 0 ? 'short' : 'over'} ${_fmt.format(diff.abs())}). Fix the amounts, or use the button under the payment card to book it as a fee / customer credit.'
            : 'ยอดวิธีรับชำระ ${_fmt.format(paid)} ไม่เท่ากับยอดที่ต้องรับ ${_fmt.format(_totalAmountFc)} (${diff > 0 ? 'ขาด' : 'เกิน'} ${_fmt.format(diff.abs())}) — แก้ยอด หรือกดปุ่มใต้การ์ดวิธีรับชำระเพื่อบันทึกเป็นค่าธรรมเนียม/เครดิตลูกค้า';
      } else if (_feeFc > 0.005) {
        final limit = _docSetup?.receiptFeeLimit ?? 0;
        if (_docSetup?.receiptFeeAccountId == null) {
          msg = e ? 'No fee / short-payment account is set for this receipt type (AR GL setup)' : 'ยังไม่ได้ตั้งบัญชีค่าธรรมเนียม/ส่วนขาดรับชำระ ของประเภทเอกสารนี้ (หน้าตั้งค่ารหัสบัญชี AR)';
        } else if (_feeFc * _exchangeRate > limit + 0.005) {
          msg = e ? 'Fee / short payment ${_fmt.format(_feeFc * _exchangeRate)} is over the limit ${_fmt.format(limit)}' : 'ค่าธรรมเนียม/ส่วนขาด ${_fmt.format(_feeFc * _exchangeRate)} เกินวงเงิน ${_fmt.format(limit)} บาท';
        }
      }
      if (msg != null) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg), backgroundColor: Colors.red, duration: const Duration(seconds: 6)));
        return;
      }
    }
    // ใบเสร็จที่หักมัดจำ แต่ใบแจ้งหนี้ที่รับชำระหักมัดจำไปแล้วตอนตั้งหนี้ — เตือนก่อนหักซ้ำ
    if (_isReceipt && _advanceRows.isNotEmpty) {
      final already = _openInvoices.where((inv) => inv.invAdvanceAmountFc > 0 && _applyRows.any((a) => a.appliedToId == inv.id)).toList();
      if (already.isNotEmpty) {
        final isEnglish = _isEnglish;
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(isEnglish ? 'Deposit already deducted on the invoice' : 'ใบแจ้งหนี้หักเงินมัดจำไปแล้ว'),
            content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(isEnglish
                  ? 'These invoices already deducted a deposit when billed. Deduct another deposit in this receipt?'
                  : 'ใบแจ้งหนี้ต่อไปนี้หักเงินมัดจำไปแล้วตอนตั้งหนี้ ต้องการหักเงินมัดจำในใบเสร็จนี้อีกหรือไม่'),
              const SizedBox(height: 8),
              for (final inv in already) Text('${inv.docNo}: ${_fmt.format(inv.invAdvanceAmountFc)}', style: const TextStyle(fontSize: 13)),
            ]),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(isEnglish ? 'Cancel' : 'ยกเลิก')),
              ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: Text(isEnglish ? 'Continue' : 'ทำต่อ')),
            ],
          ),
        );
        if (ok != true || !mounted) return;
      }
    }
    if (_hasCreditCheck && _selectedCustomer?.id != null) {
      final go = await checkCreditBeforePost(
        context,
        service: _creditService,
        customerId: _selectedCustomer!.id!,
        docId: _transactionId == 0 ? null : _transactionId,
        amount: _creditAmount,
        credit: _credit,
        saveDraft: () async {
          await _save('Draft', notify: false);
          return _lastSavedId;
        },
        onRequested: widget.onSaveSuccess,
      );
      if (!go) return;
    }
    await _save('Post');
  }

  // ข้อมูลที่บันทึก (หัวเอกสาร/บรรทัด/ตัดชำระ/รับชำระ/ภาษีหัก ณ ที่จ่าย) — ใช้ทั้งตอนบันทึกและตรวจการแก้ไขค้าง
  ({ArTransactionHeader header, List<ArTransactionDetail> details, List<ArTransactionApply> applies,
    List<ArTransactionPayment> payments, List<ArTransactionWht> whts}) _savePayload() {
    final userName = _authService.currentUser?.userName ?? '';
    final lc = _exchangeRate;

    final header = ArTransactionHeader(
      id: _transactionId,
      docId: _selectedDocType!.id,
      docNo: _docNo,
      docDate: _docDate,
      dueDate: _dueDate,
      billingDate: _isInvoice ? _billingDate : null,
      expectedPaymentDate: _isInvoice ? _expectedPaymentDate : null,
      customerId: _selectedCustomer!.id!,
      customerCode: _selectedCustomer!.customerCode,
      customerNameTh: _selectedCustomer!.customerNameTh,
      arAccountId: _arAccountId,
      vatAccountId: _docSetup?.vatOutputAccountId,
      glDocId: _docSetup?.glDocId,
      currencyId: _selectedCurrency?.id,
      currencyCode: _selectedCurrency?.currencyCode ?? CurrencyService.baseCode,
      exchangeRate: _exchangeRate,
      subtotalFc: _subtotalFc,
      discountAmountFc: _discountAmountFc,
      beforeVatFc: _beforeVatFc,
      vatAmountFc: _vatAmountFc,
      totalAmountFc: _totalAmountFc,
      subtotalLc: _subtotalFc * lc,
      discountAmountLc: _discountAmountFc * lc,
      beforeVatLc: _beforeVatFc * lc,
      vatAmountLc: _vatAmountFc * lc,
      totalAmountLc: _totalAmountFc * lc,
      refNo: _refNoCtrl.text.isEmpty ? null : _refNoCtrl.text,
      customerPoNo: _isInvoice && _poNoCtrl.text.trim().isNotEmpty ? _poNoCtrl.text.trim() : null,
      returnReasonId: _hasReturnReason ? _returnReasonId : null,
      creditTermMonths: _isInvoice && _creditMonthsCtrl.text.trim().isNotEmpty ? _creditMonths : null,
      creditTermDays: _isInvoice && _creditDaysCtrl.text.trim().isNotEmpty ? _creditDays : null,
      customerPoDate: _isInvoice ? _poDate : null,
      priceIncludesVat: _priceIncludesVat,
      billDiscountPercent: _salesDiscountMode ? _billDiscPct : 0,
      cashDiscountAmount: _salesDiscountMode ? _cashDisc : 0,
      feeAmountFc: _feeFc,
      excessAmountFc: _excessFc,
      refSoId: _isAdvanceReceipt ? _refSoId : null,
      description: _descCtrl.text.isEmpty ? null : _descCtrl.text,
      status: _status,
      createdBy: _transactionId == 0 ? userName : null,
      updatedBy: _transactionId != 0 ? userName : null,
      dim1Id: _dimSelections[1],
      dim2Id: _dimSelections[2],
      dim3Id: _dimSelections[3],
      dim4Id: _dimSelections[4],
      dim5Id: _dimSelections[5],
      branchId: _selectedBranch?.branchId,
    );

    final sd = _salesDiscountMode ? _salesDiscounts() : null;
    final details = _detailRows.asMap().entries.map((e) {
      final i = e.key;
      final r = e.value;
      final qty = double.tryParse(r.qtyCtrl.text) ?? 0;
      final price = double.tryParse(r.priceCtrl.text) ?? 0;
      // เอกสารขาย: % เทียบเท่าของส่วนลดรวม (backend คำนวณซ้ำและเก็บค่าของตัวเอง)
      final entered = qty * price;
      final discPct = sd != null
          ? (entered != 0 ? (sd[r]?.total ?? 0) / entered * 100 : 0.0)
          : double.tryParse(r.discPctCtrl.text) ?? 0;
      final stepText = r.discPctCtrl.text.trim();
      final amt = _amt(r, sd);
      final disc = amt.discount;
      final afterDisc = amt.net;
      final vat = amt.vat;
      return ArTransactionDetail(
        lineNo: i + 1,
        itemCode: r.itemCodeCtrl.text.isEmpty ? null : r.itemCodeCtrl.text,
        itemName: r.itemNameCtrl.text.isEmpty ? null : r.itemNameCtrl.text,
        description: r.descCtrl.text.isEmpty ? null : r.descCtrl.text,
        quantity: qty,
        unitCode: r.unitCode,
        unitPriceFc: price,
        discountPercent: discPct,
        discountAmountFc: disc,
        subtotalFc: afterDisc,
        vatType: r.vatType,
        vatRate: r.vatRate,
        vatAmountFc: vat,
        totalAmountFc: afterDisc + vat,
        revenueAccountId: r.revenueAccountId,
        subtotalLc: afterDisc * lc,
        vatAmountLc: vat * lc,
        totalAmountLc: (afterDisc + vat) * lc,
        isDeferredVat: r.isDeferredVat && r.vatType != 'NOVAT',
        discountText: sd != null ? (parseStepDiscount(stepText).factor == 1 ? '' : stepText) : null,
        lineDiscountAmount: sd != null ? _n(r.lineDiscAmtCtrl.text) : 0,
        dim1Id: r.dims[1], dim2Id: r.dims[2], dim3Id: r.dims[3], dim4Id: r.dims[4], dim5Id: r.dims[5],
      );
    }).toList();

    // _ApplyRow.appliedAmountLc เก็บ "ยอดที่ผู้ใช้ป้อน" ซึ่งเป็น FC สำหรับ FC transaction
    // appliedAmountFc = ยอด FC, appliedAmountLc = FC × exchangeRate = LC
    final applies = [
      ..._applyRows.map((a) => ArTransactionApply(
            appliedToId: a.appliedToId,
            appliedAmountFc: a.appliedAmountLc,
            appliedAmountLc: a.appliedAmountLc * lc,
            applyType: _isDebitNoteWithBill ? 'dn_ref' : _isBillCollection ? 'bc_invoice' : 'invoice',
          )),
      ..._advanceRows.map((a) => ArTransactionApply(
            appliedToId: a.appliedToId,
            appliedAmountFc: a.appliedAmountLc,
            appliedAmountLc: a.appliedAmountLc * lc,
            applyType: _isBillCollection ? 'bc_advance' : _isInvoice ? 'inv_advance' : 'advance',
          )),
      ..._cnRows.map((a) => ArTransactionApply(
            appliedToId: a.appliedToId,
            appliedAmountFc: a.appliedAmountLc,
            appliedAmountLc: a.appliedAmountLc * lc,
            applyType: _isBillCollection ? 'bc_cn' : 'cn',
          )),
      ..._advanceRefundRows.map((a) => ArTransactionApply(
            appliedToId: a.appliedToId,
            appliedAmountFc: a.appliedAmountLc,
            appliedAmountLc: a.appliedAmountLc * lc,
            applyType: 'advance_refund',
          )),
    ];

    final payments = _paymentRows.asMap().entries.map((e) {
      final i = e.key;
      final r = e.value;
      return ArTransactionPayment(
        lineNo: i + 1,
        paymentMethodId: r.paymentMethodId,
        paymentMethodCode: r.paymentMethodCode,
        paymentMethodName: r.paymentMethodName,
        paymentMethodType: r.paymentMethodType,
        cmBankAccountId: r.cmBankAccountId,
        glAccountId: r.glAccountId,
        amountLc: (double.tryParse(r.amountCtrl.text) ?? 0) * lc,
        amountFc: double.tryParse(r.amountCtrl.text) ?? 0,
        refNo: r.refNoCtrl.text.isEmpty ? null : r.refNoCtrl.text,
        paymentDate: r.paymentDate,
        remark: r.remarkCtrl.text.isEmpty ? null : r.remarkCtrl.text,
        drawerBankName: r.drawerBankNameCtrl.text.isEmpty ? null : r.drawerBankNameCtrl.text,
        drawerBankBranch: r.drawerBankBranchCtrl.text.isEmpty ? null : r.drawerBankBranchCtrl.text,
        drawerAccountNo: r.drawerAccountNoCtrl.text.isEmpty ? null : r.drawerAccountNoCtrl.text,
        cardType: r.cardType,
        cardLast4: r.cardLast4Ctrl.text.isEmpty ? null : r.cardLast4Ctrl.text,
        approvalCode: r.approvalCodeCtrl.text.isEmpty ? null : r.approvalCodeCtrl.text,
        terminalId: r.terminalIdCtrl.text.isEmpty ? null : r.terminalIdCtrl.text,
        batchNo: r.batchNoCtrl.text.isEmpty ? null : r.batchNoCtrl.text,
      );
    }).toList();

    final whts = !_isReceipt ? <ArTransactionWht>[] : _whtRows.asMap().entries
        .where((e) => (double.tryParse(e.value.whtCtrl.text) ?? 0) > 0)
        .map((e) {
      final r = e.value;
      final t = r.selectedWhtType;
      return ArTransactionWht(
        lineNo: e.key + 1,
        whtTypeId: t?.id, whtCode: t?.whtCode, whtName: t?.whtName, incomeType: t?.incomeType,
        whtRate: t?.whtRate ?? 0,
        baseAmountLc: (double.tryParse(r.baseCtrl.text) ?? 0) * lc,
        whtAmountLc: (double.tryParse(r.whtCtrl.text) ?? 0) * lc,
        certificateNo: r.certCtrl.text.trim().isEmpty ? null : r.certCtrl.text.trim(),
        certificateDate: r.certDate,
        description: r.descCtrl.text.trim().isEmpty ? null : r.descCtrl.text.trim(),
      );
    }).toList();

    return (header: header, details: details, applies: applies, payments: payments, whts: whts);
  }

  Future<void> _save(String action, {bool notify = true}) async {
    _lastSavedId = null;
    if (!_formKey.currentState!.validate()) return;
    if (_selectedDocType == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_isEnglish ? 'Please select a document type' : 'กรุณาเลือกประเภทเอกสาร')));
      return;
    }
    if (_selectedCustomer == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_isEnglish ? 'Please select a customer' : 'กรุณาเลือกลูกค้า')));
      return;
    }
    if (action == 'Post' && _hasReturnReason && _returnReasonId == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_isEnglish ? 'Please select a return reason' : 'กรุณาเลือกเหตุผลการคืน/ลดหนี้')));
      return;
    }
    // BC ไม่ลงบัญชี จึงไม่ต้องตรวจสอบงวดบัญชี
    if (action == 'Post' && !_isBillCollection && !_validatePeriod(_docDate)) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_isEnglish ? 'Document date is not within an open accounting period' : 'วันที่เอกสารไม่อยู่ในงวดบัญชีที่เปิด')));
      return;
    }

    // ตรวจสอบวันที่เอกสารอ้างอิงต้องไม่เกินวันที่เอกสาร
    final hasInvalidRef = [
      ..._applyRows, ..._advanceRows, ..._cnRows, ..._advanceRefundRows,
    ].any((a) => !_isInvoiceDateValid(a.appliedToDocDate));
    if (hasInvalidRef) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(_isEnglish
            ? 'There are referenced documents dated after the document date. Please check the rows highlighted in red.'
            : 'มีเอกสารอ้างอิงที่มีวันที่หลังวันที่เอกสาร กรุณาตรวจสอบรายการที่ไฮไลท์สีแดง'),
        backgroundColor: Colors.red,
        duration: const Duration(seconds: 5),
      ));
      return;
    }

    if (_salesDiscountMode && !_checkSalesDiscountTotals()) return;
    _recalcTotals();
    if (_isInvoice && _invAdvanceTotal > _totalAmountFc + 0.005) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_isEnglish
          ? 'Deposit deducted exceeds the invoice total'
          : 'ยอดหักเงินมัดจำเกินยอดรวมของใบแจ้งหนี้')));
      return;
    }
    final p = _savePayload();
    final header = p.header, details = p.details, applies = p.applies, payments = p.payments, whts = p.whts;

    setState(() => _isLoading = true);
    try {
      if (_transactionId == 0) {
        final created = await _service.createTransaction(
          header: header, details: details, applies: applies, payments: payments, whts: whts, action: action,
          salespersons: _hasSalespersons ? _salespersons : null,
        );
        _lastSavedId = created['id'] as int?;
      } else {
        await _service.updateTransaction(
          id: _transactionId, header: header, details: details, applies: applies, payments: payments, whts: whts, action: action,
          salespersons: _hasSalespersons ? _salespersons : null,
        );
        _lastSavedId = _transactionId;
      }
      _markClean();
      if (mounted && notify) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(action == 'Post'
              ? (_isEnglish ? 'Saved and posted successfully' : 'บันทึกและ Post เรียบร้อย')
              : (_isEnglish ? 'Draft saved successfully' : 'บันทึก Draft เรียบร้อย'))),
        );
        if (action == 'Post') await autoOpenPrintSetAfterPost(context, module: 'AR', recordId: _lastSavedId); // D6
        if (!mounted) return;
        widget.onSaveSuccess();
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_isEnglish
              ? 'Save failed: ${e.toString().replaceFirst('Exception: ', '')}'
              : 'บันทึกไม่สำเร็จ: ${e.toString().replaceFirst('Exception: ', '')}'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _void() async {
    final isEnglish = _isEnglish;
    final reasonCtrl = TextEditingController();
    final voidReason = await showDialog<String>(
      context: context,
      builder: (ctx) {
        String? errorText;
        return StatefulBuilder(
          builder: (ctx, setStateDialog) => AlertDialog(
            title: Row(children: [
              Icon(Icons.cancel_outlined, color: Colors.red[700], size: 20),
              const SizedBox(width: 8),
              Text(isEnglish ? 'Confirm Void Document' : 'ยืนยันการยกเลิกเอกสาร'),
            ]),
            content: SizedBox(
              width: 400,
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: Colors.red[50], borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.red[200]!)),
                  child: Text(_isBillCollection
                      ? (isEnglish
                          ? 'A voided document cannot be restored.\nThe billed amount will be cleared.'
                          : 'เอกสารที่ยกเลิกแล้วไม่สามารถกู้คืนได้\nยอดวางบิลจะถูกเคลียร์ออก')
                      : (isEnglish
                          ? 'A voided document cannot be restored.\n'
                            'The original GL entry is kept and a reversing entry is posted today (the period must be open).\n'
                            'If the original period is still open, consider "Reverse to Draft" instead.'
                          : 'เอกสารที่ยกเลิกแล้วไม่สามารถกู้คืนได้\n'
                            'รายการบัญชีเดิมยังอยู่ ระบบจะลงรายการกลับรายการ ณ วันนี้ (งวดต้องเปิดอยู่)\n'
                            'ถ้างวดของเอกสารยังเปิดอยู่ ควรใช้ "ถอยเป็นร่าง" แทน'),
                      style: const TextStyle(fontSize: 13)),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: reasonCtrl,
                  maxLines: 2,
                  decoration: InputDecoration(
                    labelText: isEnglish ? 'Void Reason *' : 'เหตุผลการยกเลิก *',
                    hintText: isEnglish ? 'e.g. incorrect amount, wrong customer' : 'เช่น ยอดเงินผิด, ลูกหนี้ผิดราย',
                    border: const OutlineInputBorder(),
                    errorText: errorText,
                  ),
                  autofocus: true,
                ),
              ]),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: Text(isEnglish ? 'Close' : 'ปิด')),
              ElevatedButton.icon(
                onPressed: () {
                  if (reasonCtrl.text.trim().isEmpty) {
                    setStateDialog(() => errorText = isEnglish ? 'Please specify a reason' : 'กรุณาระบุเหตุผล');
                    return;
                  }
                  Navigator.pop(ctx, reasonCtrl.text.trim());
                },
                icon: const Icon(Icons.check, size: 16),
                label: Text(isEnglish ? 'Confirm Void' : 'ยืนยัน Void'),
                style: ElevatedButton.styleFrom(backgroundColor: Colors.red[700], foregroundColor: Colors.white),
              ),
            ],
          ),
        );
      },
    );
    if (voidReason == null) return;
    setState(() => _isLoading = true);
    try {
      await _service.voidTransaction(_transactionId, voidReason: voidReason);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(isEnglish ? 'Document voided successfully' : 'ยกเลิกเอกสารเรียบร้อย')));
        widget.onSaveSuccess();
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // เหตุผลที่ถอยเป็นร่าง / ยกเลิกไม่ได้ (ตามรหัสจาก backend) — null = ทำได้
  String? _reverseBlockMessage(bool isEnglish) => _blockMessage(_reverseBlock, _reverseBlockRef, isEnglish);
  String? _voidBlockMessage(bool isEnglish) => _blockMessage(_voidBlock, _voidBlockRef, isEnglish);

  String? _blockMessage(String? code, String? blockRef, bool isEnglish) {
    final ref = blockRef != null ? ' ($blockRef)' : '';
    switch (code) {
      case null:
        return null;
      case 'NOT_REVERSIBLE':
        return isEnglish ? 'Only posted documents can be reversed' : 'ถอยได้เฉพาะเอกสารที่โพสต์แล้ว';
      case 'NOT_POSTED':
        return isEnglish ? 'Only posted documents can be voided (delete drafts instead)' : 'ยกเลิกได้เฉพาะเอกสารที่โพสต์แล้ว (เอกสารร่างให้ลบแทน)';
      case 'IM_SOURCE':
        return isEnglish ? 'Created by Inventory — do it from the source IM document' : 'สร้างจากโมดูลสินค้าคงคลัง กรุณาทำจากเอกสาร IM ต้นทาง';
      case 'IMPORTED':
        return isEnglish ? 'Imported opening balance without GL entry' : 'เอกสารยอดยกมาที่นำเข้า ไม่มีรายการบัญชี';
      case 'PERIOD_CLOSED':
        return isEnglish ? 'The accounting period of this document is closed' : 'งวดบัญชีของเอกสารนี้ปิดแล้ว';
      case 'APPLIED':
        return isEnglish ? 'Referenced by other documents$ref' : 'มีเอกสารอ้างอิงเอกสารนี้อยู่$ref';
      case 'BC_PAID':
        return isEnglish ? 'This bill collection has been received$ref' : 'ใบวางบิลนี้ถูกนำไปรับชำระแล้ว$ref';
      case 'FX_REVAL':
        return isEnglish ? 'Included in an FX revaluation$ref' : 'อยู่ในการปรับมูลค่าอัตราแลกเปลี่ยน$ref';
      case 'ALLOWANCE':
        return isEnglish ? 'Included in an allowance for doubtful accounts run$ref' : 'อยู่ในการตั้งค่าเผื่อหนี้สงสัยจะสูญ$ref';
      case 'CM_CLEARED':
        return isEnglish ? 'Bank item already cleared/reconciled$ref' : 'รายการรับ/จ่ายเงินผ่านธนาคารเคลียร์/กระทบยอดแล้ว$ref';
      default:
        return code;
    }
  }

  Future<void> _reverse() async {
    final isEnglish = _isEnglish;
    final reason = await showDocReasonDialog(
      context,
      isEnglish: isEnglish,
      title: isEnglish ? 'Reverse to Draft' : 'ถอยเอกสารกลับเป็นร่าง',
      message: _isBillCollection
          ? (isEnglish
              ? 'The document returns to Draft. Edit it and post again with the same document no. $_docNo'
              : 'เอกสารจะกลับเป็นร่าง แก้ไขแล้วโพสต์ใหม่ได้ด้วยเลขที่เดิม $_docNo')
          : (isEnglish
              ? 'The GL entry is removed and the document returns to Draft.\n'
                'Edit it and post again with the same document no. $_docNo (and the same GL entry no.)'
              : 'ระบบจะลบรายการบัญชีออกและเอกสารกลับเป็นร่าง\n'
                'แก้ไขแล้วโพสต์ใหม่ได้ด้วยเลขที่เดิม $_docNo (เลขที่รายการบัญชีเดิม)'),
      confirmLabel: isEnglish ? 'Reverse to Draft' : 'ถอยเป็นร่าง',
      confirmColor: Colors.orange[800]!,
    );
    if (reason == null) return;
    setState(() => _isLoading = true);
    try {
      await _service.reverseTransaction(_transactionId, reason);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(isEnglish ? 'Reversed to draft' : 'ถอยเป็นร่างเรียบร้อย')));
        widget.onSaveSuccess();
      }
    } catch (e) {
      if (mounted) {
        final msg = e.toString().replaceFirst('Exception: ', '');
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(isEnglish ? 'Reverse failed: $msg' : 'ถอยไม่สำเร็จ: $msg'), backgroundColor: Colors.red));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _delete() async {
    final isEnglish = _isEnglish;
    final reason = await showDocReasonDialog(
      context,
      isEnglish: isEnglish,
      title: isEnglish ? 'Delete Draft' : 'ลบ Draft',
      message: isEnglish
          ? 'Delete document $_docNo?\nThe document is kept for audit but cannot be used again.'
          : 'ต้องการลบเอกสาร $_docNo ใช่หรือไม่?\nระบบจะเก็บเอกสารไว้เพื่อตรวจสอบ แต่นำกลับมาใช้ต่อไม่ได้',
      confirmLabel: isEnglish ? 'Delete' : 'ลบ',
    );
    if (reason == null) return;
    try {
      await _service.deleteTransaction(_transactionId, reason);
      if (mounted) widget.onSaveSuccess();
    } catch (e) {
      if (mounted) {
        final msg = e.toString().replaceFirst('Exception: ', '');
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(isEnglish ? 'Delete failed: $msg' : 'ลบไม่สำเร็จ: $msg'), backgroundColor: Colors.red));
      }
    }
  }

  // ── Bill Collection lookup (ใช้ใน Receipt เท่านั้น) ─────────────────────
  // ดึงข้อมูลจากใบวางบิลมา pre-fill apply rows ของ Receipt
  Future<void> _lookupBillCollectionFromRefNo() async {
    final isEnglish = _isEnglish;
    final docNo = _refNoCtrl.text.trim();
    if (docNo.isEmpty) return;
    setState(() => _isLoading = true);
    try {
      final bc = await _service.fetchBillCollectionByDocNo(docNo);
      if (bc == null) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(isEnglish ? 'Bill collection not found: $docNo' : 'ไม่พบใบวางบิล: $docNo'), backgroundColor: Colors.orange));
        return;
      }
      if (_selectedCustomer?.id != null && bc.header.customerId != _selectedCustomer!.id) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(isEnglish ? 'The bill collection does not match the selected customer' : 'ใบวางบิลไม่ตรงกับลูกค้าที่เลือก'), backgroundColor: Colors.red));
        return;
      }
      // ถ้ายังไม่ได้เลือกลูกค้า ให้ set จาก BC
      if (_selectedCustomer == null && _customers.isNotEmpty) {
        try { _selectedCustomer = _customers.firstWhere((c) => c.id == bc.header.customerId); } catch (_) {}
        if (_selectedCustomer != null) await _loadOpenInvoicesKeepApplied(_selectedCustomer!.id!);
      }
      // ─── ดึงสกุลเงินและอัตราแลกเปลี่ยนจากใบวางบิล ───
      final matchedCcy = _currencies.cast<Currency?>()
          .firstWhere(
            (c) => c!.id == bc.header.currencyId || c!.currencyCode == bc.header.currencyCode,
            orElse: () => null);
      final isFcBc = matchedCcy?.baseCurrencyFlag == false;
      double bcAmt(ArTransactionApply a) =>
          isFcBc && a.appliedAmountFc > 0 ? a.appliedAmountFc : a.appliedAmountLc;
      // สร้าง invoiceBcMap สำหรับแสดงคอลัมน์วางบิลวันที่
      final bcDate = bc.header.billingDate ?? bc.header.docDate;
      final newBcMap = <int, Map<String, dynamic>>{};
      for (final a in bc.applies.where((a) => a.applyType == 'bc_invoice')) {
        newBcMap[a.appliedToId] = {
          'bc_doc_no': bc.header.docNo,
          'billing_date': bcDate.toIso8601String(),
          'billed_amount': bcAmt(a),
        };
      }
      setState(() {
        if (matchedCcy != null) {
          _selectedCurrency = matchedCcy;
          _exchangeRate = bc.header.exchangeRate > 0
              ? bc.header.exchangeRate
              : (matchedCcy.baseRate > 0 ? matchedCcy.baseRate : 1.0);
        }
        _invoiceBcMap = newBcMap;
        _applyRows = bc.applies
            .where((a) => a.applyType == 'bc_invoice')
            .map((a) => _ApplyRow(
                  appliedToId: a.appliedToId,
                  appliedToDocNo: a.appliedToDocNo ?? '',
                  appliedToDocDate: a.appliedToDocDate,
                  appliedToTotal: a.appliedToTotal ?? 0,
                  appliedAmountLc: bcAmt(a),
                ))
            .toList();
        _advanceRows = bc.applies
            .where((a) => a.applyType == 'bc_advance')
            .map((a) => _ApplyRow(
                  appliedToId: a.appliedToId,
                  appliedToDocNo: a.appliedToDocNo ?? '',
                  appliedToDocDate: a.appliedToDocDate,
                  appliedToTotal: a.appliedToTotal ?? 0,
                  appliedAmountLc: bcAmt(a),
                ))
            .toList();
        _cnRows = bc.applies
            .where((a) => a.applyType == 'bc_cn')
            .map((a) => _ApplyRow(
                  appliedToId: a.appliedToId,
                  appliedToDocNo: a.appliedToDocNo ?? '',
                  appliedToDocDate: a.appliedToDocDate,
                  appliedToTotal: a.appliedToTotal ?? 0,
                  appliedAmountLc: bcAmt(a),
                ))
            .toList();
      });
      // ซิงค์ค่า controller ให้ตรงกับยอดในใบวางบิล
      for (final a in _applyRows) {
        _applyCtrlMap.putIfAbsent(a.appliedToId, () => TextEditingController())
            .text = a.appliedAmountLc.toStringAsFixed(2);
      }
      for (final a in _advanceRows) {
        _advanceCtrlMap.putIfAbsent(a.appliedToId, () => TextEditingController())
            .text = a.appliedAmountLc.toStringAsFixed(2);
      }
      for (final a in _cnRows) {
        _cnCtrlMap.putIfAbsent(a.appliedToId, () => TextEditingController())
            .text = a.appliedAmountLc.toStringAsFixed(2);
      }
      _recalcTotals();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(isEnglish ? 'Fetched bill collection ${bc.header.docNo} successfully' : 'ดึงข้อมูลวางบิล ${bc.header.docNo} เรียบร้อย')));
    } on BcAlreadyPaidException catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            icon: const Icon(Icons.error_outline, color: Colors.red, size: 40),
            title: Text(isEnglish ? 'Bill Collection Already Paid' : 'ใบวางบิลถูกชำระแล้ว'),
            content: Text(
              isEnglish
                  ? 'Bill collection "$docNo" has already been paid.\nReceipt No.: ${e.receiptDocNo}'
                  : 'ใบวางบิล "$docNo" ถูกนำไปชำระเรียบร้อยแล้ว\n'
                    'โดยเลขที่ใบรับชำระ: ${e.receiptDocNo}',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(isEnglish ? 'Close' : 'ปิด'),
              ),
            ],
          ),
        );
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // ── Detail row sync helpers ───────────────────────────────────────────────
  // เมื่อ qty / price / disc / vat เปลี่ยน → คำนวณ total ใหม่ แล้วอัปเดต totalCtrl
  void _onDetailFieldChanged(_DetailRow r) {
    // เอกสารขาย: ส่วนลดท้ายบิลปันตามยอดทุกบรรทัด — บรรทัดหนึ่งเปลี่ยน ยอดบรรทัดอื่นเปลี่ยนด้วย
    if (_salesDiscountMode) {
      _refreshLineTotals();
      return;
    }
    final amt = _amt(r);
    r.totalCtrl.text = amt.total.toStringAsFixed(2);
    _recalcTotals();
  }

  // เมื่อ total ถูกแก้ไข → ถอด VAT ออก แล้วคำนวณราคา/หน่วยใหม่
  void _onTotalChanged(_DetailRow r, String value) {
    final total   = double.tryParse(value) ?? 0;
    final qty     = double.tryParse(r.qtyCtrl.text)    ?? 0;
    final discPct = double.tryParse(r.discPctCtrl.text) ?? 0;
    // total = afterDisc × (1 + vatRate/100)  →  afterDisc = total / (1 + vatRate/100)
    // ราคารวม VAT: ราคาที่กรอกรวม VAT อยู่แล้ว จึงไม่ต้องถอด VAT ออกก่อนหาราคา/หน่วย
    final afterDisc = _priceIncludesVat || r.vatType == 'NOVAT' ? total : total / (1 + r.vatRate / 100);
    // เอกสารขาย (ไม่มีส่วนลดท้ายบิล — มีแล้วช่องรวมแก้ไม่ได้): afterDisc = qty × price × factor − ส่วนลดเงิน
    if (_salesDiscountMode) {
      final f = qty * parseStepDiscount(r.discPctCtrl.text).factor;
      r.priceCtrl.text = f != 0 ? ((afterDisc + _n(r.lineDiscAmtCtrl.text)) / f).toStringAsFixed(4) : '0.0000';
      _recalcTotals();
      return;
    }
    // afterDisc = qty × price × (1 - discPct/100)  →  price = afterDisc / (qty × (1-discPct/100))
    final qtyFactor = qty * (1 - discPct / 100);
    r.priceCtrl.text = qtyFactor != 0
        ? (afterDisc / qtyFactor).toStringAsFixed(4)
        : '0.0000';
    _recalcTotals();
  }

  // ── VAT helpers ───────────────────────────────────────────────────────────
  String _vatLabel(String vatCode) {
    final v = _vatRates.cast<VatRate?>()
        .firstWhere((x) => x?.vatCode == vatCode, orElse: () => null);
    if (v != null) {
      final rateStr = v.rate.toStringAsFixed(v.rate % 1 == 0 ? 0 : 2);
      return '${v.vatCode}  $rateStr%';
    }
    return vatCode;
  }

  String _safeVatCode(String vatCode) {
    if (_vatRates.any((v) => v.vatCode == vatCode)) return vatCode;
    return _vatRates.isNotEmpty ? _vatRates.first.vatCode : vatCode;
  }

  // UserBranch (allowed branches) has no English name — resolve it from the
  // full bilingual Branch list (loaded in _initMasterData) by branchId.
  String _resolveBranchName(int? branchId, String fallbackThai, bool isEnglish) {
    if (isEnglish) {
      final match = _allBranches.where((b) => b.id == branchId);
      if (match.isNotEmpty && match.first.branchNameEng.isNotEmpty) {
        return match.first.branchNameEng;
      }
    }
    return fallbackThai;
  }

  // ---- Show branch picker dialog ----
  Future<void> _showBranchDialog() async {
    final isEnglish = context.read<LanguageProvider>().isEnglish;
    final branches = _authService.allowedBranches;
    if (branches.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(isEnglish ? 'No authorized branches configured. Please contact the administrator.' : 'ยังไม่ได้กำหนดสาขาที่มีสิทธิ์ กรุณาติดต่อผู้ดูแลระบบ')),
      );
      return;
    }
    final result = await showDialog<UserBranch>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(children: [
          Icon(Icons.business, size: 20, color: ScreenTheme.of(context).ink),
          const SizedBox(width: 8),
          Text(isEnglish ? 'Select Branch' : 'เลือกสาขา'),
        ]),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: branches.map((b) => ListTile(
              dense: true,
              selected: _selectedBranch?.branchId == b.branchId,
              selectedTileColor: ScreenTheme.of(context).soft,
              leading: _selectedBranch?.branchId == b.branchId
                  ? Icon(Icons.check_circle, color: ScreenTheme.of(context).ink, size: 18)
                  : const SizedBox(width: 18),
              title: Text('${b.branchCode}  ${_resolveBranchName(b.branchId, b.branchNameThai, isEnglish)}',
                  style: const TextStyle(fontSize: 14)),
              onTap: () => Navigator.of(ctx).pop(b),
            )).toList(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: Text(isEnglish ? 'Close' : 'ปิด')),
        ],
      ),
    );
    if (result != null && mounted) setState(() => _selectedBranch = result);
  }

  // ---- Show customer picker dialog ----
  Future<ArCustomer?> _showCustomerPicker() async {
    final isEnglish = context.read<LanguageProvider>().isEnglish;
    final searchCtrl = TextEditingController();
    List<ArCustomer> filtered = List.from(_customers);

    return showDialog<ArCustomer>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
        void doFilter() {
          final q = searchCtrl.text.toUpperCase();
          setS(() => filtered = q.isEmpty
              ? _customers
              : _customers.where((c) =>
                  c.customerCode.toUpperCase().contains(q) ||
                  c.customerNameTh.toUpperCase().contains(q) ||
                  (c.customerNameEn ?? '').toUpperCase().contains(q)).toList());
        }
        return Dialog(
          child: SizedBox(
            width: 500, height: 500,
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: TextField(
                  controller: searchCtrl,
                  decoration: InputDecoration(labelText: isEnglish ? 'Search Customer' : 'ค้นหาลูกค้า', prefixIcon: const Icon(Icons.search), border: const OutlineInputBorder()),
                  onChanged: (_) => doFilter(),
                  autofocus: true,
                ),
              ),
              Expanded(child: ListView.builder(
                itemCount: filtered.length,
                itemBuilder: (_, i) {
                  final c = filtered[i];
                  final displayName = isEnglish && (c.customerNameEn ?? '').isNotEmpty ? c.customerNameEn! : c.customerNameTh;
                  return ListTile(
                    dense: true,
                    title: Text('${c.customerCode} - $displayName', style: const TextStyle(fontSize: 13)),
                    subtitle: !isEnglish && c.customerNameEn != null ? Text(c.customerNameEn!, style: const TextStyle(fontSize: 11)) : null,
                    onTap: () => Navigator.pop(ctx, c),
                  );
                },
              )),
              TextButton(onPressed: () => Navigator.pop(ctx), child: Text(isEnglish ? 'Cancel' : 'ยกเลิก')),
            ]),
          ),
        );
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    widget.actions?.scheduleRefresh();
    final isEnglish = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = isEnglish;
    if (_isLoading) return const Center(child: CircularProgressIndicator());
    // การ์ดข้อมูลเอกสาร fix ด้านบน (สูงไม่เกิน 60% แล้วเลื่อนในการ์ด) — การ์ดอื่นเลื่อนด้านล่าง (แบบเดียวกับ IM / GL)
    return Form(
      key: _formKey,
      child: docListTheme(context, LayoutBuilder(builder: (context, box) => Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: box.maxHeight.isFinite ? box.maxHeight * 0.6 : double.infinity),
            child: SingleChildScrollView(child: _buildHeaderSection()),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_reverseHistory.isNotEmpty) ...[
                  DocReverseHistoryPanel(
                      history: _reverseHistory, isDeleted: _status == 'Deleted', isEnglish: isEnglish,
                      margin: EdgeInsets.zero),
                  const SizedBox(height: 12),
                ],
                if (_hasDetailRows) ...[
                  _buildDetailSection(),
                  const SizedBox(height: 16),
                ],
                // ใบแจ้งหนี้: หักเงินมัดจำตอนตั้งหนี้ (ฐาน VAT ลดลงตามมัดจำ — ดู postGlEntry ฝั่ง backend)
                if (_isInvoice && (_openAdvances.isNotEmpty || _advanceRows.isNotEmpty)) ...[
                  ..._advanceCardWidgets(),
                  const SizedBox(height: 16),
                ],
                if (_hasApplySection) ...[
                  _buildApplySection(),
                  const SizedBox(height: 16),
                ],
                if (_hasAdvanceRefundSection) ...[
                  _buildAdvanceRefundSection(),
                  const SizedBox(height: 16),
                ],
                if (_isReceipt) ...[
                  _buildWhtSection(),
                  const SizedBox(height: 16),
                ],
                if (_isReceipt || _isAdvanceReceipt) ...[
                  _buildPaymentSection(),
                  const SizedBox(height: 16),
                ],
                _buildTotalsSection(),
                if (_isInvoice && _cashSale != null) ...[
                  const SizedBox(height: 16),
                  _buildCashSaleSection(),
                ],
                if (_selectedCustomer != null && _selectedDocType != null && !_isBillCollection) ...[
                  const SizedBox(height: 12),
                  _buildGlSection(),
                ],
              ],
            ),
          ),
        ),
      ]))),
    );
  }

  // ── รูปแบบช่อง (user design 2026-11-23 — เหมือนหน้ารายละเอียด IM / GL) ──────────────────────────
  // หัวเอกสาร: กรอบ 40 / ตัวอักษร 13 / ป้ายลอย 12; ตาราง: กรอบ 36 / ตัวอักษร 13
  // สีช่อง: ขาว = กรอกเอง, ฟ้า = ระบบเติมให้ (แก้ได้), เทา = อ่านอย่างเดียว
  static const _gDoc = Color(0xFF1E5AA8);
  static const _gParty = Color(0xFF1F7A4D);
  static const _gFin = Color(0xFFB45309);
  static const _gMore = Color(0xFF5B6B7C);
  static const _hAuto = Color(0xFFE3EEFA);
  static const _hRo = Color(0xFFEEF0F2);
  static const _errRed = Color(0xFFC62828);
  static const _ink2 = Color(0xFF4A5562);
  static const double _hFieldH = 40;
  static const double _cellH = 36;
  static const _numStyle = TextStyle(fontSize: 13, fontFeatures: [FontFeature.tabularFigures()]);
  Icon get _calIcon => Icon(Icons.calendar_today, size: 16, color: ScreenTheme.of(context).bar);
  Icon get _searchIcon => Icon(Icons.search, size: 18, color: ScreenTheme.of(context).bar);

  // ไม่ dense (กรอบขั้นต่ำ 48) + จำกัดความสูง → กรอบเท่ากันทุกช่อง; ข้อความผิดพลาดซ่อน (กรอบแดงแทน)
  InputDecoration _hDec(String label, {bool req = false, bool auto = false, bool forcedReadOnly = false, Widget? suffixIcon}) {
    final ro = _isReadOnly || forcedReadOnly;
    return InputDecoration(
      label: req
          ? Text.rich(TextSpan(text: label, children: const [TextSpan(text: ' *', style: TextStyle(color: _errRed))]))
          : Text(label),
      border: const OutlineInputBorder(),
      isDense: false,
      constraints: const BoxConstraints.tightFor(height: _hFieldH),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      suffixIcon: suffixIcon,
      suffixIconConstraints: const BoxConstraints(minWidth: 32, minHeight: 24, maxHeight: 24),
      filled: ro || auto,
      fillColor: ro ? _hRo : _hAuto,
      errorStyle: const TextStyle(height: 0, fontSize: 0),
    );
  }

  // ช่องในตาราง: กรอบ 36
  InputDecoration _cDec({Color? fill, bool err = false, String? hint}) => InputDecoration(
        isDense: false,
        constraints: const BoxConstraints.tightFor(height: _cellH),
        contentPadding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        border: const OutlineInputBorder(),
        enabledBorder: err ? const OutlineInputBorder(borderSide: BorderSide(color: _errRed, width: 1.4)) : null,
        filled: fill != null,
        fillColor: fill,
        hintText: hint,
        hintStyle: TextStyle(fontSize: 13, color: Colors.grey.shade500),
      );

  // ช่องแสดงค่า (อ่านอย่างเดียว / คำนวณ) ขนาดเท่าช่องกรอกในตาราง
  Widget _cBox(String text, {bool right = true, bool bold = false, Color? fill, Color? color, String? tip}) {
    final f = fill ?? _hRo;
    final box = Container(
      height: _cellH,
      alignment: right ? Alignment.centerRight : Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 7),
      decoration: BoxDecoration(
        color: f,
        border: Border.all(color: f == _hAuto ? const Color(0xFF8FB0D6) : const Color(0xFFC3C9D0)),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: _numStyle.copyWith(fontWeight: bold ? FontWeight.bold : FontWeight.normal, color: color ?? (f == _hRo ? _ink2 : Colors.black87))),
    );
    return tip == null ? box : Tooltip(message: tip, child: box);
  }

  Widget _chip(String text, Color fg, Color bg) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
        child: Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: fg), overflow: TextOverflow.ellipsis),
      );

  Widget _groupLabel(int no, String title, Color color) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 18,
          height: 18,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(9)),
          child: Text('$no', style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
        ),
        const SizedBox(width: 6),
        Flexible(child: Text(title, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.bold), overflow: TextOverflow.ellipsis)),
      ]);

  // การ์ดมาตรฐาน: หัวการ์ด 16 ตัวหนา + ชิป + ปุ่มด้านขวา
  Widget _card(String title, List<Widget> children, {List<Widget> chips = const [], List<Widget> actions = const []}) => Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(
                child: Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  ...chips,
                ]),
              ),
              for (final a in actions) ...[const SizedBox(width: 8), a],
            ]),
            const SizedBox(height: 10),
            ...children,
          ]),
        ),
      );

  Widget _addButton(String label, VoidCallback? onPressed) => OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          visualDensity: VisualDensity.compact,
          foregroundColor: ScreenTheme.of(context).bar,
          side: BorderSide(color: ScreenTheme.of(context).bar),
        ),
        icon: const Icon(Icons.add, size: 16),
        label: Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
        onPressed: onPressed,
      );

  // ตารางแบบการ์ดรายการสินค้า: แถบสีกลุ่มเหนือหัวคอลัมน์ + หัวคอลัมน์ 12 ตัวหนา + แถว (ช่อง 36)
  // cols: (หัวคอลัมน์, กว้าง, กลุ่ม, ชิดขวา) — กว้าง 0 = ยืดตามพื้นที่ที่เหลือ; rows: เซลล์ต่อแถว; footer: เซลล์แถวรวม (null = ไม่มี)
  Widget _gridTable({
    required List<(String, double, int, bool)> cols,
    required String Function(int group) groupTitle,
    required List<List<Widget>> rows,
    List<Widget>? footer,
    Widget? empty,
  }) {
    const gap = 6.0;
    return LayoutBuilder(builder: (context, cons) {
      final fixed = cols.fold<double>(0, (s, c) => s + c.$2) + gap * (cols.length - 1);
      final flexN = cols.where((c) => c.$2 == 0).length;
      final free = cons.maxWidth - fixed;
      final flexW = flexN == 0 ? 0.0 : (free / flexN > 160 ? free / flexN : 160.0);
      final tableW = fixed + flexW * flexN;
      double w((String, double, int, bool) c) => c.$2 == 0 ? flexW : c.$2;
      Widget cells(List<Widget> ws) => Row(children: [
            for (var i = 0; i < cols.length; i++) ...[
              if (i > 0) const SizedBox(width: gap),
              SizedBox(
                width: w(cols[i]),
                child: Align(alignment: cols[i].$4 ? Alignment.centerRight : Alignment.centerLeft, child: i < ws.length ? ws[i] : null),
              ),
            ],
          ]);
      Color gc(int g) => g == 1 ? _gDoc : g == 2 ? _gParty : g == 3 ? _gFin : _gMore;
      final groupRow = <Widget>[];
      var i = 0;
      while (i < cols.length) {
        var j = i;
        var span = w(cols[i]);
        while (j + 1 < cols.length && cols[j + 1].$3 == cols[i].$3) {
          j++;
          span += gap + w(cols[j]);
        }
        if (i > 0) groupRow.add(const SizedBox(width: gap));
        final g = cols[i].$3;
        groupRow.add(SizedBox(
          width: span,
          child: g == 0
              ? null
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Container(height: 3, decoration: BoxDecoration(color: gc(g), borderRadius: BorderRadius.circular(2))),
                  const SizedBox(height: 3),
                  _groupLabel(g, groupTitle(g), gc(g)),
                ]),
        ));
        i = j + 1;
      }
      const hd = TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: _ink2);
      Widget head((String, double, int, bool) c) {
        final req = c.$1.endsWith(' *');
        final t = req ? c.$1.substring(0, c.$1.length - 2) : c.$1;
        return Tooltip(
          message: t,
          child: Text.rich(
            TextSpan(text: t, children: [if (req) const TextSpan(text: ' *', style: TextStyle(color: _errRed))]),
            style: hd,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: c.$4 ? TextAlign.right : TextAlign.left,
          ),
        );
      }

      final table = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (cols.any((c) => c.$3 != 0)) Row(crossAxisAlignment: CrossAxisAlignment.start, children: groupRow),
        Container(
          padding: const EdgeInsets.symmetric(vertical: 6),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFDDE3EA)))),
          child: cells([for (final c in cols) head(c)]),
        ),
        if (rows.isEmpty && empty != null) Padding(padding: const EdgeInsets.symmetric(vertical: 16), child: Center(child: empty)),
        for (final r in rows)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 5),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEEF1F4)))),
            child: cells(r),
          ),
        if (footer != null && rows.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: const BoxDecoration(color: Color(0xFFF6F8FA), border: Border(top: BorderSide(color: Color(0xFFDDE3EA)))),
            child: cells(footer),
          ),
      ]);
      if (tableW <= cons.maxWidth + 0.5) return table;
      return _HScrollBox(width: tableW, child: table);
    });
  }

  String _salespersonNames(bool isEnglish) => _salespersons
      .map((s) => isEnglish && (s.salespersonNameEng ?? '').isNotEmpty ? s.salespersonNameEng! : s.salespersonNameThai)
      .join(', ');

  Future<void> _editSalespersons(bool isEnglish) async {
    var list = List<DocSalesperson>.from(_salespersons);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(isEnglish ? 'Salespersons' : 'พนักงานขาย', style: const TextStyle(fontWeight: FontWeight.bold)),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: SalespersonSplitEditor(items: list, isEnglish: isEnglish, onChanged: (l) => setD(() => list = l)),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(isEnglish ? 'Cancel' : 'ยกเลิก')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: Text(isEnglish ? 'OK' : 'ตกลง')),
          ],
        ),
      ),
    );
    if (ok == true && mounted) setState(() => _salespersons = list);
  }

  Future<void> _pickCustomer() async {
    final c = await _showCustomerPicker();
    if (c != null && c.id != null) {
      try {
        // fetch full customer เพื่อให้ได้ billingConditions + paymentConditions
        final full = await _customerService.fetchRow(c.id!);
        if (mounted) _onCustomerChanged(full);
      } catch (_) {
        if (mounted) _onCustomerChanged(c);
      }
    }
  }

  Widget _datePick(String label, DateTime? value, VoidCallback? onTap, {bool req = false, bool auto = false, bool forcedReadOnly = false, VoidCallback? onClear}) =>
      InkWell(
        onTap: _isReadOnly || forcedReadOnly ? null : onTap,
        child: InputDecorator(
          decoration: _hDec(label, req: req, auto: auto, forcedReadOnly: forcedReadOnly,
              suffixIcon: _isReadOnly || forcedReadOnly ? null : _calIcon),
          child: Row(children: [
            Expanded(child: Text(value != null ? _dateFmt.format(value) : '—', maxLines: 1)),
            if (!_isReadOnly && !forcedReadOnly && value != null && onClear != null)
              InkWell(onTap: onClear, child: const Icon(Icons.clear, size: 14, color: Colors.grey)),
          ]),
        ),
      );

  // 4 กลุ่มเรียงตามความกว้าง: จอกว้างแถวเดียว / จอกลาง 2×2 / จอแคบเรียงลง
  Widget _groupLayout(List<Widget> groups, List<int> flexes) => LayoutBuilder(builder: (context, c) {
        Widget row(List<(Widget, int)> items) => IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (var i = 0; i < items.length; i++) ...[
                  if (i > 0) const SizedBox(width: 10),
                  Expanded(flex: items[i].$2, child: items[i].$1),
                ],
              ]),
            );
        if (c.maxWidth >= 1150) return row([for (var i = 0; i < groups.length; i++) (groups[i], flexes[i])]);
        if (c.maxWidth >= 640) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (var i = 0; i < groups.length; i += 2) ...[
              if (i > 0) const SizedBox(height: 10),
              i + 1 < groups.length ? row([(groups[i], 1), (groups[i + 1], 1)]) : groups[i],
            ],
          ]);
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 0; i < groups.length; i++) ...[if (i > 0) const SizedBox(height: 10), groups[i]],
        ]);
      });

  Widget _hRow(List<Widget> children) => Row(children: [
        for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(width: 8), Expanded(child: children[i])],
      ]);

  // ── การ์ดข้อมูลเอกสาร: 4 กลุ่มสี (เหมือน IM) — fix ด้านบน, ย่อเป็นแถบสรุปได้ ─────────────────────
  Widget _buildHeaderSection() {
    final isEnglish = _isEnglish;
    final auto = _selectedDocType?.isAutoNumbering == true;
    final customerName = _selectedCustomer == null
        ? ''
        : (isEnglish && (_selectedCustomer!.customerNameEn ?? '').isNotEmpty ? _selectedCustomer!.customerNameEn! : _selectedCustomer!.customerNameTh);
    final inOpenPeriod = _validatePeriod(_docDate);

    final titleRow = Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
      Expanded(
        child: Wrap(spacing: 10, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Text(isEnglish ? 'Document Header' : 'ข้อมูลเอกสาร', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          if (_docNo.isNotEmpty && _docNo != 'AUTO')
            Text(_docNo, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: ScreenTheme.of(context).ink)),
          docStatusBadge(_status, label: arTransactionStatusLabel(_status, isEnglish)),
          if (!_isReadOnly && !inOpenPeriod)
            _chip(isEnglish ? 'Date is not in an open period' : 'วันที่ไม่อยู่ในงวดที่เปิด', const Color(0xFFB71C1C), const Color(0xFFFDECEA)),
          // วงเงินเครดิตของลูกค้า: อยู่ในวงเงิน = แถบสั้นบรรทัดเดียว, เกินวงเงิน/มีคำขอ = แผงขอ/อนุมัติเต็ม
          if (_hasCreditCheck && _selectedCustomer?.id != null && (_status == 'Draft' || _credit.status != null))
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: CreditLimitPanel(
                compact: true,
                service: _creditService,
                customerId: _selectedCustomer!.id,
                docId: _transactionId == 0 ? null : _transactionId,
                docNo: _docNo,
                amount: _creditAmount,
                credit: _credit,
                isDraft: _status == 'Draft' && !widget.viewOnly,
                onChanged: _loadTransactionData,
              ),
            ),
        ]),
      ),
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
            visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 10), foregroundColor: Colors.blueGrey.shade800),
        icon: Icon(_headerExpanded ? Icons.expand_less : Icons.expand_more, size: 18),
        label: Text(_headerExpanded ? (isEnglish ? 'Collapse' : 'ย่อ') : (isEnglish ? 'Expand' : 'ขยาย'), style: const TextStyle(fontSize: 12)),
        onPressed: () => setState(() => _headerExpanded = !_headerExpanded),
      ),
    ]);

    // ① เอกสาร
    final g1 = docFilterGroup(1, isEnglish ? 'Document' : 'เอกสาร', color: _gDoc, [
      DropdownButtonFormField<ModuleDocument>(
        value: _selectedDocType,
        isExpanded: true,
        isDense: true,
        decoration: _hDec(isEnglish ? 'Document Type' : 'ประเภทเอกสาร', req: true),
        items: _allowedDocTypes
            .map((d) => DropdownMenuItem(
                  value: d,
                  child: Text('${d.docCode} ${isEnglish && d.docNameEng.isNotEmpty ? d.docNameEng : d.docNameThai}', overflow: TextOverflow.ellipsis),
                ))
            .toList(),
        onChanged: _isReadOnly ? null : _onDocTypeChanged,
        validator: (v) => v == null ? (isEnglish ? 'Please select' : 'กรุณาเลือก') : null,
      ),
      _hRow([
        TextFormField(
          key: ValueKey('ar_docNo_${widget.resetKey}_$_transactionId'),
          initialValue: _docNo == 'AUTO' ? '' : _docNo,
          decoration: _hDec(isEnglish ? 'Doc No.' : 'เลขที่เอกสาร', req: !auto, auto: auto)
              .copyWith(hintText: auto ? (isEnglish ? 'Auto' : 'อัตโนมัติ') : null),
          readOnly: _isReadOnly || auto,
          onChanged: (v) => _docNo = v.isEmpty ? 'AUTO' : v,
        ),
        _datePick(isEnglish ? 'Doc Date' : 'วันที่เอกสาร', _docDate, () => _selectDate(false), req: true, auto: true),
      ]),
    ]);

    // ② ลูกค้า / อ้างอิง
    final g2 = docFilterGroup(2, isEnglish ? 'Customer / Reference' : 'ลูกค้า / อ้างอิง', color: _gParty, [
      InkWell(
        onTap: _isReadOnly ? null : _pickCustomer,
        child: InputDecorator(
          decoration: _hDec(isEnglish ? 'Customer' : 'ลูกค้า', req: true, suffixIcon: _isReadOnly ? null : _searchIcon),
          child: _selectedCustomer == null
              ? Text(isEnglish ? 'Click to select customer' : 'คลิกเพื่อเลือกลูกค้า', style: TextStyle(color: Colors.grey.shade600), maxLines: 1)
              : Text.rich(
                  TextSpan(children: [
                    TextSpan(text: _selectedCustomer!.customerCode, style: const TextStyle(fontWeight: FontWeight.bold)),
                    TextSpan(text: '  $customerName', style: const TextStyle(color: _ink2)),
                  ]),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis),
        ),
      ),
      if (_isInvoice)
        _hRow([
          TextFormField(
            controller: _poNoCtrl,
            readOnly: _isReadOnly,
            inputFormatters: [LengthLimitingTextInputFormatter(50)],
            decoration: _hDec(isEnglish ? 'Customer PO No.' : 'เลขที่ใบสั่งซื้อลูกค้า'),
          ),
          _datePick(isEnglish ? 'Customer PO Date' : 'วันที่ใบสั่งซื้อลูกค้า', _poDate, () async {
            final picked = await showDatePicker(context: context, initialDate: _poDate ?? _docDate, firstDate: DateTime(2000), lastDate: DateTime(2100));
            if (picked != null) setState(() => _poDate = picked);
          }, onClear: () => setState(() => _poDate = null)),
        ]),
      if (_hasReturnReason)
        ReturnReasonField(
          value: _returnReasonId,
          editable: !_isReadOnly,
          isEnglish: isEnglish,
          decoration: _hDec(isEnglish ? 'Return reason' : 'เหตุผลการคืน/ลดหนี้', req: true),
          onChanged: (v) => setState(() => _returnReasonId = v),
        ),
      if (_isAdvanceReceipt)
        OrderRefField(
          docNo: _refSoDocNo,
          readOnly: _isReadOnly,
          decoration: _hDec(isEnglish ? 'Sales Order' : 'อ้างอิงใบสั่งขาย', auto: true),
          onClear: () => setState(() {
            _refSoId = null;
            _refSoDocNo = null;
          }),
          onPick: _pickRefSo,
        ),
      TextFormField(
        controller: _refNoCtrl,
        readOnly: _isReadOnly,
        decoration: _hDec(isEnglish ? 'Reference No.' : 'เลขที่อ้างอิง').copyWith(
          suffixIcon: (_isReceipt && !_isReadOnly)
              ? IconButton(
                  icon: _searchIcon,
                  tooltip: isEnglish ? 'Fetch from bill collection' : 'ดึงข้อมูลจากใบวางบิล',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  onPressed: _lookupBillCollectionFromRefNo,
                )
              : null,
        ),
      ),
    ]);

    // ③ เงื่อนไขการเงิน
    final isBase = _selectedCurrency?.baseCurrencyFlag ?? true;
    final g3 = docFilterGroup(3, isEnglish ? 'Financial Terms' : 'เงื่อนไขการเงิน', color: _gFin, [
      if (_isInvoice) ...[
        _hRow([
          TextFormField(
            controller: _creditMonthsCtrl,
            readOnly: _isReadOnly,
            textAlign: TextAlign.right,
            style: _numStyle,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(3)],
            decoration: _hDec(isEnglish ? 'Credit (months)' : 'เครดิต (เดือน)', auto: true),
            onChanged: (_) => _onCreditTermChanged(),
          ),
          TextFormField(
            controller: _creditDaysCtrl,
            readOnly: _isReadOnly,
            textAlign: TextAlign.right,
            style: _numStyle,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
            decoration: _hDec(isEnglish ? 'Credit (days)' : 'เครดิต (วัน)', auto: true),
            onChanged: (_) => _onCreditTermChanged(),
          ),
          _datePick(isEnglish ? 'Due Date' : 'วันครบกำหนด', _dueDate, () => _selectDate(true), auto: true),
        ]),
        _hRow([
          _datePick(isEnglish ? 'Billing Date' : 'วันที่วางบิล', _billingDate, _selectBillingDate, auto: true),
          _datePick(isEnglish ? 'Expected Payment' : 'วันที่ชำระ (คาด)', _expectedPaymentDate, null, forcedReadOnly: true),
        ]),
      ],
      _hRow([
        DropdownButtonFormField<Currency>(
          value: _selectedCurrency,
          isExpanded: true,
          isDense: true,
          decoration: _hDec(isEnglish ? 'Currency' : 'สกุลเงิน', auto: true),
          items: _currencies
              .map((c) => DropdownMenuItem(
                    value: c,
                    child: Text('${c.currencyCode} - ${isEnglish && c.currencyNameEng.isNotEmpty ? c.currencyNameEng : c.currencyNameThai}',
                        overflow: TextOverflow.ellipsis),
                  ))
              .toList(),
          selectedItemBuilder: (_) => [for (final c in _currencies) Text(c.currencyCode, overflow: TextOverflow.ellipsis)],
          onChanged: _isReadOnly
              ? null
              : (v) => setState(() {
                    _selectedCurrency = v;
                    _exchangeRate = v?.baseRate ?? 1.0;
                  }),
        ),
        TextFormField(
          key: ValueKey('ar_rate_${widget.resetKey}_${_transactionId}_${_selectedCurrency?.currencyCode}'),
          initialValue: _exchangeRate.toStringAsFixed(6),
          textAlign: TextAlign.right,
          style: _numStyle,
          decoration: _hDec(isEnglish ? 'Exchange Rate' : 'อัตราแลกเปลี่ยน', auto: true, forcedReadOnly: isBase),
          keyboardType: TextInputType.number,
          readOnly: _isReadOnly || isBase,
          onChanged: (v) => setState(() => _exchangeRate = double.tryParse(v) ?? 1.0),
        ),
      ]),
    ]);

    // ④ เพิ่มเติม
    final g4 = docFilterGroup(4, isEnglish ? 'More' : 'เพิ่มเติม', color: _gMore, [
      _hRow([
        InkWell(
          onTap: _isReadOnly ? null : _showBranchDialog,
          child: InputDecorator(
            decoration: _hDec(isEnglish ? 'Branch' : 'สาขา', auto: true, suffixIcon: _isReadOnly ? null : _searchIcon),
            child: _selectedBranch == null
                ? Text(isEnglish ? '— Not specified —' : '— ไม่ระบุสาขา —', style: TextStyle(color: Colors.grey.shade600), maxLines: 1)
                : Text.rich(
                    TextSpan(children: [
                      TextSpan(text: _selectedBranch!.branchCode, style: const TextStyle(fontWeight: FontWeight.bold)),
                      TextSpan(
                          text: '  ${_resolveBranchName(_selectedBranch!.branchId, _selectedBranch!.branchNameThai, isEnglish)}',
                          style: const TextStyle(color: _ink2)),
                    ]),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
          ),
        ),
        if (_hasSalespersons)
          InkWell(
            onTap: _isReadOnly ? null : () => _editSalespersons(isEnglish),
            child: InputDecorator(
              decoration: _hDec(isEnglish ? 'Salespersons' : 'พนักงานขาย', auto: true,
                  suffixIcon: _isReadOnly ? null : Icon(Icons.edit, size: 16, color: ScreenTheme.of(context).bar)),
              child: Text(_salespersons.isEmpty ? (isEnglish ? '— Not specified —' : '— ไม่ระบุ —') : _salespersonNames(isEnglish),
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: _salespersons.isEmpty ? Colors.grey.shade600 : null)),
            ),
          ),
      ]),
      // มิติหัวเอกสาร — แถวละ 2 ช่อง
      for (var i = 0; i < _dimTypes.length; i += 2)
        _hRow([
          for (final t in _dimTypes.skip(i).take(2)) _headerDimPicker(t),
          if (i + 1 >= _dimTypes.length) const SizedBox.shrink(),
        ]),
      TextFormField(
        controller: _descCtrl,
        readOnly: _isReadOnly,
        decoration: _hDec(isEnglish ? 'Description' : 'คำอธิบาย'),
      ),
    ]);

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          titleRow,
          const SizedBox(height: 10),
          if (_headerExpanded) _groupLayout([g1, g2, g3, g4], const [10, 12, 12, 12]) else _headerSummary(isEnglish, customerName),
        ]),
      ),
    );
  }

  Widget _headerDimPicker(GlDimensionType dimType) {
    final values = _dimValues[dimType.typeCode] ?? [];
    final selectedId = _dimSelections[dimType.slotNo];
    GlDimensionValue? selectedVal;
    for (final v in values) {
      if (v.id == selectedId) selectedVal = v;
    }
    return GlDimensionPickerField(
      dimType: dimType,
      values: values,
      selected: selectedVal,
      readOnly: _isReadOnly,
      fontSize: 13,
      decoration: _hDec(_isEnglish && (dimType.nameEng ?? '').isNotEmpty ? dimType.nameEng! : dimType.nameThai),
      onSelected: (val) => setState(() {
        _dimSelections[dimType.slotNo] = val?.id;
        _dimNames[dimType.slotNo] = val?.valueNameThai;
      }),
    );
  }

  // แถบสรุปตอนย่อการ์ด — จุดสีบอกกลุ่มที่มา
  Widget _headerSummary(bool isEnglish, String customerName) {
    Widget item(Color c, String label, String value) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(4))),
          const SizedBox(width: 6),
          Text('$label ', style: TextStyle(fontSize: 12, color: Colors.blueGrey.shade700)),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Text(value, style: const TextStyle(fontSize: 13), overflow: TextOverflow.ellipsis),
          ),
        ]);
    final terms = [
      if (_creditMonths > 0) isEnglish ? '$_creditMonths mo' : '$_creditMonths เดือน',
      if (_creditDays > 0) isEnglish ? '$_creditDays d' : '$_creditDays วัน',
    ].join(' ');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: const Color(0xFFF6F8FA), borderRadius: BorderRadius.circular(4)),
      child: Wrap(spacing: 22, runSpacing: 6, children: [
        if (_selectedDocType != null)
          item(_gDoc, isEnglish ? 'Type' : 'ประเภท',
              '${_selectedDocType!.docCode} ${isEnglish && _selectedDocType!.docNameEng.isNotEmpty ? _selectedDocType!.docNameEng : _selectedDocType!.docNameThai}'),
        item(_gDoc, isEnglish ? 'Date' : 'วันที่', _dateFmt.format(_docDate)),
        if (_selectedCustomer != null) item(_gParty, isEnglish ? 'Customer' : 'ลูกค้า', '${_selectedCustomer!.customerCode} $customerName'),
        if (_refNoCtrl.text.trim().isNotEmpty) item(_gParty, isEnglish ? 'Ref' : 'อ้างอิง', _refNoCtrl.text.trim()),
        if (_isInvoice && (terms.isNotEmpty || _dueDate != null))
          item(_gFin, isEnglish ? 'Credit' : 'เครดิต',
              [if (terms.isNotEmpty) terms, if (_dueDate != null) '${isEnglish ? 'due' : 'ครบ'} ${_dateFmt.format(_dueDate!)}'].join(' · ')),
        if (_selectedCurrency != null)
          item(_gFin, isEnglish ? 'Currency' : 'สกุลเงิน',
              (_selectedCurrency!.baseCurrencyFlag) ? _selectedCurrency!.currencyCode : '${_selectedCurrency!.currencyCode} @ ${_exchangeRate.toStringAsFixed(4)}'),
        if (_hasSalespersons && _salespersons.isNotEmpty) item(_gMore, isEnglish ? 'Salespersons' : 'พนักงานขาย', _salespersonNames(isEnglish)),
        if (_descCtrl.text.trim().isNotEmpty) item(_gMore, isEnglish ? 'Description' : 'คำอธิบาย', _descCtrl.text.trim()),
      ]),
    );
  }

  // เปลี่ยนประเภทเอกสาร: ล้างบรรทัด/การจับคู่ แล้วโหลดรายการค้างของลูกค้าตามประเภทใหม่
  void _onDocTypeChanged(ModuleDocument? v) {
    setState(() {
      _selectedDocType = v;
      _detailRows.clear();
      _applyRows.clear();
      _advanceRows.clear();
      _cnRows.clear();
      _advanceRefundRows.clear();
      for (final r in _paymentRows) {
        r.dispose();
      }
      _paymentRows.clear();
      _openInvoices.clear();
      _openAdvances.clear();
      _openCreditNotes.clear();
      _openAdvancesForRefund.clear();
    });
    if (_selectedCustomer != null) {
      if (_isReceipt || _isCreditNoteWithBill || _isDebitNoteWithBill || _isBillCollection) {
        _loadOpenInvoices(_selectedCustomer!.id!);
      }
      if (_isReceipt || _isBillCollection || _isInvoice) {
        _loadOpenAdvances(_selectedCustomer!.id!);
        _loadOpenCreditNotes(_selectedCustomer!.id!);
      }
      if (_isAdvanceRefund) {
        _loadOpenAdvancesForRefund(_selectedCustomer!.id!);
      }
    }
    _recalcTotals();
    _loadDocSetup();
  }

  // ── การ์ดรายการสินค้า / บริการ: ตารางแบบการ์ดรายการสินค้าของ IM (ช่อง 36, 4 กลุ่มสี) ──────────────────
  Widget _cellField(TextEditingController c,
          {bool numeric = true, String? allow, bool bold = false, Color? color, ValueChanged<String>? onChanged, bool forcedReadOnly = false}) =>
      TextFormField(
        controller: c,
        readOnly: _isReadOnly || forcedReadOnly,
        textAlign: numeric ? TextAlign.right : TextAlign.left,
        keyboardType: numeric ? TextInputType.number : null,
        inputFormatters: allow == null ? null : [FilteringTextInputFormatter.allow(RegExp(allow))],
        style: _numStyle.copyWith(
            fontWeight: bold ? FontWeight.bold : FontWeight.normal,
            color: color ?? (_isReadOnly || forcedReadOnly ? _ink2 : Colors.black87)),
        decoration: _cDec(fill: _isReadOnly || forcedReadOnly ? _hRo : null),
        onChanged: onChanged,
      );

  Widget _buildDetailSection() {
    final isEnglish = _isEnglish;
    final sd = _salesDiscountMode ? _salesDiscounts() : null;
    final cols = <(String, double, int, bool)>[
      ('#', 28, 0, false),
      (isEnglish ? 'Item Code' : 'รหัสสินค้า', 110, 1, false),
      (isEnglish ? 'Item / Service Name *' : 'ชื่อสินค้า/บริการ *', 0, 1, false),
      (isEnglish ? 'Remark' : 'หมายเหตุ', 150, 1, false),
      (isEnglish ? 'Qty' : 'จำนวน', 80, 2, true),
      if (_showUnitCol) (isEnglish ? 'Unit' : 'หน่วย', 70, 2, false),
      (isEnglish ? 'Unit Price' : 'ราคา/หน่วย', 100, 3, true),
      (_salesDiscountMode ? (isEnglish ? 'Disc % (10+5)' : 'ส่วนลด % (10+5)') : (isEnglish ? 'Disc %' : 'ส่วนลด %'), _salesDiscountMode ? 92 : 70, 3, true),
      if (_salesDiscountMode) ...[
        (isEnglish ? 'Disc (amt)' : 'ส่วนลด (เงิน)', 96, 3, true),
        (isEnglish ? 'Net Disc' : 'ส่วนลดสุทธิ', 96, 3, true),
      ],
      (isEnglish ? 'Net Amount' : 'ยอดสุทธิ', 110, 3, true),
      ('VAT *', 104, 4, false),
      (isEnglish ? 'VAT Amount' : 'ยอด VAT', 92, 4, true),
      (isEnglish ? 'Total' : 'รวม', 110, 4, true),
      (isEnglish ? 'Deferred VAT' : 'VAT รอตัด', 64, 4, false),
      (isEnglish ? 'Account' : 'บัญชี', 196, 4, false),
      if (_dimTypes.isNotEmpty) (isEnglish ? 'Dimensions' : 'มิติ', 146, 4, false),
      if (!_isReadOnly) ('', 36, 0, false),
    ];

    final rows = <List<Widget>>[];
    double sumNet = 0, sumVat = 0, sumTotal = 0;
    for (var i = 0; i < _detailRows.length; i++) {
      final r = _detailRows[i];
      final amt = _amt(r, sd);
      sumNet += amt.net;
      sumVat += amt.vat;
      sumTotal += double.tryParse(r.totalCtrl.text) ?? amt.total;
      final discOk = parseStepDiscount(r.discPctCtrl.text).valid;
      rows.add([
        Text('${i + 1}.', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.grey.shade700)),
        _cellField(r.itemCodeCtrl, numeric: false),
        _cellField(r.itemNameCtrl, numeric: false),
        Tooltip(
          message: isEnglish ? 'Line remark — printed instead of the name for service items' : 'หมายเหตุของรายการ — สินค้าบริการพิมพ์หมายเหตุแทนชื่อสินค้า',
          child: _cellField(r.descCtrl, numeric: false),
        ),
        _cellField(r.qtyCtrl, allow: r'[0-9.]', onChanged: (_) => _onDetailFieldChanged(r)),
        if (_showUnitCol) _cBox(r.unitLabel(isEnglish), right: false),
        _cellField(r.priceCtrl, allow: r'[0-9.]', onChanged: (_) => _onDetailFieldChanged(r)),
        Tooltip(
          message: _salesDiscountMode ? (isEnglish ? 'Step discount, up to $maxDiscountSteps steps e.g. 10+5+2' : 'ส่วนลดขั้นบันได ไม่เกิน $maxDiscountSteps ขั้น เช่น 10+5+2') : '',
          child: _cellField(r.discPctCtrl,
              allow: _salesDiscountMode ? r'[0-9.+]' : r'[0-9.]', color: discOk ? null : _errRed, onChanged: (_) => _onDetailFieldChanged(r)),
        ),
        if (_salesDiscountMode) ...[
          _cellField(r.lineDiscAmtCtrl, allow: r'[0-9.]', onChanged: (_) => _onDetailFieldChanged(r)),
          _cBox(_fmt.format(sd?[r]?.total ?? 0),
              tip: isEnglish ? 'Line discount + allocated bill discount' : 'ส่วนลดของรายการ + ส่วนลดท้ายบิลที่ปันส่วน'),
        ],
        _cBox(_fmt.format(amt.net), bold: true),
        _isReadOnly
            ? _cBox(_vatLabel(r.vatType), right: false)
            : DropdownButtonFormField<String>(
                value: _safeVatCode(r.vatType),
                isDense: true,
                isExpanded: true,
                decoration: _cDec(fill: Colors.white),
                items: _vatRates.map((v) {
                  final rateStr = v.rate.toStringAsFixed(v.rate % 1 == 0 ? 0 : 2);
                  return DropdownMenuItem<String>(
                      value: v.vatCode, child: Text('${v.vatCode}  $rateStr%', style: const TextStyle(fontSize: 13), overflow: TextOverflow.ellipsis));
                }).toList(),
                onChanged: (code) {
                  if (code == null) return;
                  final v = _vatRates.cast<VatRate?>().firstWhere((x) => x?.vatCode == code, orElse: () => null);
                  setState(() {
                    r.vatType = code;
                    r.vatRate = v?.rate ?? 0.0;
                  });
                  _onDetailFieldChanged(r);
                },
              ),
        _cBox(_fmt.format(amt.vat)),
        // รวม: กรอกยอดรวมแล้วถอดราคาได้ (ยกเว้นมีส่วนลดท้ายบิล — ยอดของบรรทัดขึ้นกับการปันส่วน)
        _isReadOnly || (_salesDiscountMode && _hasBillDiscount)
            ? _cBox(_fmt.format(double.tryParse(r.totalCtrl.text) ?? 0), bold: true)
            : _cellField(r.totalCtrl, allow: r'[0-9.]', bold: true, onChanged: (v) => _onTotalChanged(r, v)),
        Tooltip(
          message: isEnglish ? 'VAT recorded at payment, not at billing' : 'VAT บันทึกตอนรับชำระ ไม่ใช่ตอนตั้งหนี้',
          child: Center(
            child: Checkbox(
              value: r.isDeferredVat,
              visualDensity: VisualDensity.compact,
              onChanged: (r.vatType == 'NOVAT' || _isReadOnly)
                  ? null
                  : (v) {
                      setState(() => r.isDeferredVat = v ?? false);
                      _rebuildGlRows();
                    },
            ),
          ),
        ),
        GlLineAccountCell(
          accounts: _accounts,
          accountId: r.revenueAccountId,
          readOnly: _isReadOnly,
          width: 196,
          boxed: true,
          onChanged: (a) {
            setState(() => r.revenueAccountId = a.id);
            _rebuildGlRows();
          },
        ),
        if (_dimTypes.isNotEmpty)
          GlLineDimsCell(
            dimTypes: _dimTypes,
            dimValues: _dimValues,
            lineDims: r.dims,
            headerDims: _dimSelections,
            account: findAccount(_accounts, r.revenueAccountId),
            readOnly: _isReadOnly,
            width: 146,
            boxed: true,
            onChanged: (d) {
              setState(() => r.dims = d);
              _rebuildGlRows();
            },
          ),
        if (!_isReadOnly)
          IconButton(
            tooltip: isEnglish ? 'Delete line' : 'ลบรายการ',
            icon: const Icon(Icons.delete_outline, size: 18, color: Colors.red),
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
            onPressed: () => _removeDetailRow(i),
          ),
      ]);
    }

    // แถวรวม: ตรงคอลัมน์ ยอดสุทธิ / ยอด VAT / รวม
    final footer = <Widget>[];
    for (final c in cols) {
      final label = c.$1;
      if (footer.isEmpty) {
        footer.add(const SizedBox.shrink());
      } else if (footer.length == 1) {
        footer.add(Padding(
          padding: const EdgeInsets.only(left: 4),
          child: Text(isEnglish ? 'Total ${_detailRows.length} lines' : 'รวม ${_detailRows.length} รายการ',
              style: const TextStyle(fontWeight: FontWeight.bold), maxLines: 1, softWrap: false, overflow: TextOverflow.visible),
        ));
      } else if (label == (isEnglish ? 'Net Amount' : 'ยอดสุทธิ')) {
        footer.add(Padding(padding: const EdgeInsets.only(right: 7), child: Text(_fmt.format(sumNet), style: _numStyle.copyWith(fontWeight: FontWeight.bold))));
      } else if (label == (isEnglish ? 'VAT Amount' : 'ยอด VAT')) {
        footer.add(Padding(padding: const EdgeInsets.only(right: 7), child: Text(_fmt.format(sumVat), style: _numStyle.copyWith(fontWeight: FontWeight.bold))));
      } else if (label == (isEnglish ? 'Total' : 'รวม')) {
        footer.add(Padding(padding: const EdgeInsets.only(right: 7), child: Text(_fmt.format(sumTotal), style: _numStyle.copyWith(fontWeight: FontWeight.bold))));
      } else {
        footer.add(const SizedBox.shrink());
      }
    }

    return _card(
      isEnglish ? 'Items / Services' : 'รายการสินค้า / บริการ',
      chips: [_chip(isEnglish ? '${_detailRows.length} lines' : '${_detailRows.length} รายการ', const Color(0xFF1E4F8F), _hAuto)],
      actions: [
        // ราคารวม VAT — ยอดก่อน VAT/VAT/ยอดรวมคำนวณใหม่ทั้งเอกสาร
        InkWell(
          onTap: _isReadOnly ? null : () => _setPriceIncludesVat(!_priceIncludesVat),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Checkbox(
              value: _priceIncludesVat,
              visualDensity: VisualDensity.compact,
              onChanged: _isReadOnly ? null : (v) => _setPriceIncludesVat(v ?? false),
            ),
            Text(isEnglish ? 'Prices include VAT' : 'ราคารวม VAT', style: const TextStyle(fontSize: 13)),
          ]),
        ),
        if (!_isReadOnly) _addButton(isEnglish ? 'Add Line' : 'เพิ่มรายการ', _addDetailRow),
      ],
      [
        _gridTable(
          cols: cols,
          groupTitle: (g) => switch (g) {
            1 => isEnglish ? 'Item / Service' : 'สินค้า / บริการ',
            2 => isEnglish ? 'Quantity' : 'จำนวน',
            3 => isEnglish ? 'Price / Discount' : 'ราคา / ส่วนลด',
            _ => isEnglish ? 'VAT / Account' : 'VAT / บัญชี',
          },
          rows: rows,
          footer: footer,
          empty: Text(isEnglish ? 'No items — click Add Line' : 'ไม่มีรายการ — กดเพิ่มรายการ', style: const TextStyle(color: Colors.grey)),
        ),
      ],
    );
  }

  void _setPriceIncludesVat(bool v) => setState(() {
        _priceIncludesVat = v;
        for (final r in _detailRows) {
          r.totalCtrl.text = _amt(r).total.toStringAsFixed(2);
        }
        _recalcTotals();
      });

  // ช่องยอดจับคู่ (ชำระ / หักมัดจำ / หักลดหนี้) — กรอกยอด >0 = เลือกเอกสารนั้น, ว่าง/0 = ไม่เลือก
  Widget _applyAmountCell(TextEditingController ctrl, double? existing, void Function(double amount) onAmount, {double? full}) => _isReadOnly
      ? _cBox(existing == null || existing == 0 ? '' : _fmt.format(existing), bold: true)
      : TextFormField(
          controller: ctrl,
          textAlign: TextAlign.right,
          style: _numStyle.copyWith(fontWeight: FontWeight.w600),
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
          decoration: _cDec(fill: (existing ?? 0) > 0 ? _hAuto : Colors.white).copyWith(
            // ปุ่ม "เต็มยอด" (C10)
            prefixIcon: full == null || full <= 0.005
                ? null
                : Tooltip(
                    message: _isEnglish ? 'Full balance ${_fmt.format(full)}' : 'รับเต็มยอด ${_fmt.format(full)}',
                    child: InkWell(
                      onTap: () {
                        ctrl.text = full.toStringAsFixed(2);
                        onAmount(full);
                      },
                      child: Icon(Icons.done_all, size: 15, color: ScreenTheme.of(context).bar),
                    ),
                  ),
            prefixIconConstraints: const BoxConstraints(minWidth: 24, minHeight: 24),
          ),
          onChanged: (v) => onAmount(double.tryParse(v) ?? 0),
        );

  // ── รับชำระ: เต็มยอด / เลือกทั้งหมด / กระจายยอดตามวันครบกำหนด (C10) ──
  // ยอดคงค้างของใบแจ้งหนี้ (สกุลเงินเอกสาร) รวมยอดที่ร่างนี้จองไว้แล้ว
  double _invRemaining(ArTransactionHeader inv) {
    final isFc = _selectedCurrency?.baseCurrencyFlag == false;
    final bal = isFc && inv.exchangeRate > 0 ? inv.balanceAmountLc / inv.exchangeRate : inv.balanceAmountLc;
    return ((bal + (_savedApplied[inv.id] ?? 0)) * 100).roundToDouble() / 100;
  }

  void _setInvoiceApply(ArTransactionHeader inv, double amount) {
    final isFc = _selectedCurrency?.baseCurrencyFlag == false;
    final ctrl = _applyCtrlMap.putIfAbsent(inv.id, () => TextEditingController());
    ctrl.text = amount > 0 ? amount.toStringAsFixed(2) : '';
    _upsertApply(
        _applyRows,
        (a) => _ApplyRow(
            appliedToId: inv.id,
            appliedToDocNo: inv.docNo,
            appliedToDocDate: inv.docDate,
            appliedToTotal: isFc ? inv.totalAmountFc : inv.totalAmountLc,
            appliedAmountLc: a),
        inv.id,
        amount);
  }

  List<ArTransactionHeader> get _payableInvoices =>
      _openInvoices.where((inv) => _isInvoiceDateValid(inv.docDate) && _invRemaining(inv) > 0.005).toList()
        ..sort((a, b) {
          final da = a.dueDate ?? a.docDate, db = b.dueDate ?? b.docDate;
          final c = da.compareTo(db);
          return c != 0 ? c : a.docNo.compareTo(b.docNo);
        });

  void _payAllInvoices() {
    for (final inv in _payableInvoices) {
      _setInvoiceApply(inv, _invRemaining(inv));
    }
  }

  Future<void> _allocateReceived() async {
    final e = _isEnglish;
    final paid = _paymentRows.fold(0.0, (s, r) => s + (double.tryParse(r.amountCtrl.text) ?? 0));
    final deductions = _advanceRows.fold(0.0, (s, a) => s + a.appliedAmountLc) + _cnRows.fold(0.0, (s, a) => s + a.appliedAmountLc);
    // ยอดตัดหนี้ = เงินที่รับ + ภาษีถูกหัก + ค่าธรรมเนียม − รับเกิน + มัดจำ/ลดหนี้ที่หัก
    final suggest = paid > 0 ? paid + _totalWht + _feeFc - _excessFc + deductions : 0.0;
    final ctrl = TextEditingController(text: suggest > 0 ? suggest.toStringAsFixed(2) : '');
    final amount = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(e ? 'Allocate amount to invoices' : 'กระจายยอดให้ใบแจ้งหนี้'),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(
              controller: ctrl,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
              decoration: InputDecoration(labelText: e ? 'Amount to settle' : 'ยอดที่ต้องการตัดหนี้', border: const OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            Text(
                e
                    ? 'Fills invoices from the earliest due date until the amount runs out; the last one may be partial. Other amounts in this table are cleared. Default = payments + WHT + fee − overpaid + deposit/credit deducted.'
                    : 'ใส่ยอดให้ใบที่ครบกำหนดก่อนจนหมดยอด ใบสุดท้ายอาจชำระบางส่วน ยอดเดิมในตารางจะถูกล้าง — ค่าเริ่มต้น = ยอดวิธีรับชำระ + ภาษีถูกหัก + ค่าธรรมเนียม − รับเกิน + มัดจำ/ลดหนี้ที่หัก',
                style: const TextStyle(fontSize: 12, color: _ink2)),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(e ? 'Cancel' : 'ยกเลิก')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, double.tryParse(ctrl.text.replaceAll(',', ''))), child: Text(e ? 'Allocate' : 'กระจายยอด')),
        ],
      ),
    );
    ctrl.dispose();
    if (amount == null || amount <= 0 || !mounted) return;
    var left = amount;
    for (final inv in _openInvoices) {
      if (_applyRows.any((a) => a.appliedToId == inv.id)) _setInvoiceApply(inv, 0);
    }
    for (final inv in _payableInvoices) {
      if (left <= 0.005) break;
      final rem = _invRemaining(inv);
      final take = left < rem ? left : rem;
      _setInvoiceApply(inv, (take * 100).roundToDouble() / 100);
      left -= take;
    }
    if (left > 0.005 && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(e ? '${_fmt.format(left)} is left over — more than all open invoices' : 'เหลือ ${_fmt.format(left)} ที่เกินยอดค้างทุกใบ — บันทึกเป็นรับเกินได้ที่การ์ดวิธีรับชำระ')));
    }
  }

  // บวก/แก้/ลบแถวจับคู่ตามยอดที่กรอก
  void _upsertApply(List<_ApplyRow> rows, _ApplyRow Function(double) make, int id, double amount) {
    final idx = rows.indexWhere((a) => a.appliedToId == id);
    setState(() {
      if (amount <= 0) {
        if (idx >= 0) rows.removeAt(idx);
      } else if (idx >= 0) {
        rows[idx] = make(amount);
      } else {
        rows.add(make(amount));
      }
      _recalcTotals();
    });
  }

  Widget _footerAmount(double v) =>
      Padding(padding: const EdgeInsets.only(right: 7), child: Text(_fmt.format(v), style: _numStyle.copyWith(fontWeight: FontWeight.bold)));

  Widget _footerLabel(String t) => Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(t, style: const TextStyle(fontWeight: FontWeight.bold), maxLines: 1, softWrap: false, overflow: TextOverflow.visible));

  // การ์ดหักมัดจำ — ใบเสร็จ/ใบวางบิล (หักตอนรับชำระ) และใบแจ้งหนี้ (หักตอนตั้งหนี้, apply_type 'inv_advance')
  List<Widget> _advanceCardWidgets() {
    final isEnglish = _isEnglish;
    final totalAdvance = _advanceRows.fold(0.0, (s, a) => s + a.appliedAmountLc);
    final currency = _selectedCurrency?.currencyCode ?? '';
    final isFcDoc = _selectedCurrency?.baseCurrencyFlag == false;
    final sfx = isFcDoc ? ' ($currency)' : '';
    final list = _openAdvances.where((adv) => _isInvoiceDateValid(adv.docDate)).toList();
    final rows = <List<Widget>>[
      for (final adv in list)
        () {
          final existing = _advanceRows.where((a) => a.appliedToId == adv.id).firstOrNull;
          final ctrl = _advanceCtrlMap.putIfAbsent(adv.id, () => TextEditingController(text: existing?.appliedAmountLc.toStringAsFixed(2) ?? ''));
          final balance = isFcDoc && adv.exchangeRate > 0 ? adv.balanceAmountLc / adv.exchangeRate : adv.balanceAmountLc;
          return <Widget>[
            Text(adv.docNo, style: const TextStyle(fontWeight: FontWeight.bold), maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(_dateFmt.format(adv.docDate), style: _numStyle),
            (adv.refSoDocNo ?? '').isEmpty ? const Text('—', style: TextStyle(color: Colors.grey)) : Text(adv.refSoDocNo!, maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(_fmt.format(isFcDoc ? adv.totalAmountFc : adv.totalAmountLc), style: _numStyle),
            Text(_fmt.format(balance), style: _numStyle.copyWith(color: Colors.orange[800])),
            _applyAmountCell(ctrl, existing?.appliedAmountLc, (amount) => _upsertApply(
                _advanceRows,
                (a) => _ApplyRow(
                    appliedToId: adv.id,
                    appliedToDocNo: adv.docNo,
                    appliedToDocDate: adv.docDate,
                    appliedToTotal: isFcDoc ? adv.totalAmountFc : adv.totalAmountLc,
                    appliedAmountLc: a),
                adv.id,
                amount)),
          ];
        }(),
    ];
    return [
      _card(
        isEnglish ? 'Advance Deduction' : 'หักเงินมัดจำ',
        chips: [
          _chip(isEnglish ? '${list.length} open · ${_advanceRows.length} selected' : 'ค้าง ${list.length} ใบ · เลือก ${_advanceRows.length}',
              const Color(0xFF8A4B00), const Color(0xFFFFF0D9)),
        ],
        [
          _gridTable(
            cols: [
              (isEnglish ? 'Advance No.' : 'เลขที่มัดจำ', 0, 1, false),
              (isEnglish ? 'Date' : 'วันที่', 92, 1, false),
              (isEnglish ? 'Sales Order' : 'อ้างอิงใบสั่งขาย', 130, 2, false),
              ('${isEnglish ? 'Advance Amount' : 'ยอดมัดจำ'}$sfx', 120, 3, true),
              ('${isEnglish ? 'Balance' : 'คงเหลือ'}$sfx', 120, 3, true),
              ('${isEnglish ? 'Deduct' : 'หักมัดจำ'}$sfx', 130, 3, true),
            ],
            groupTitle: (g) => g == 1 ? (isEnglish ? 'Advance' : 'ใบรับมัดจำ') : g == 2 ? (isEnglish ? 'Reference' : 'อ้างอิง') : (isEnglish ? 'Amounts' : 'ยอด'),
            rows: rows,
            footer: [
              _footerLabel(isEnglish ? 'Total deducted' : 'หักมัดจำรวม'),
              const SizedBox.shrink(),
              const SizedBox.shrink(),
              const SizedBox.shrink(),
              const SizedBox.shrink(),
              _footerAmount(totalAdvance),
            ],
            empty: Text(isEnglish ? 'No open advance receipts' : 'ไม่มีใบรับมัดจำค้าง', style: const TextStyle(color: Colors.grey)),
          ),
        ],
      ),
      const SizedBox(height: 12),
    ];
  }

  Widget _buildApplySection() {
    final isEnglish = _isEnglish;
    final totalApplied = _applyRows.fold(0.0, (s, a) => s + a.appliedAmountLc);
    final totalAdvance = _advanceRows.fold(0.0, (s, a) => s + a.appliedAmountLc);
    final totalCnDeduct = _cnRows.fold(0.0, (s, a) => s + a.appliedAmountLc);
    final totalCash = totalApplied - totalAdvance - totalCnDeduct - (_isReceipt ? _totalWht : 0);
    final currency = _selectedCurrency?.currencyCode ?? '';
    final showBcCols = _isReceipt && (_selectedCustomer?.requiresBilling == true || _invoiceBcMap.isNotEmpty || _refNoCtrl.text.trim().isNotEmpty);
    final showBcBillingCol = _isBillCollection; // วางบิล: แสดงคอลัมน์วันที่วางบิลตามใบแจ้งหนี้
    final isFcDoc = _selectedCurrency?.baseCurrencyFlag == false; // เอกสารเป็น FC
    final sfx = isFcDoc ? ' ($currency)' : '';
    final docDateOnly = DateTime(_docDate.year, _docDate.month, _docDate.day);

    // เงื่อนไขการแสดง card หักมัดจำ / หักใบลดหนี้ (Receipt และ BC)
    final showAdvanceCard = (_isReceipt || _isBillCollection) && (_openAdvances.isNotEmpty || _advanceRows.isNotEmpty);
    final showCnCard = (_isReceipt || _isBillCollection) && (_openCreditNotes.isNotEmpty || _cnRows.isNotEmpty);

    final title = _isDebitNoteWithBill
        ? (isEnglish ? 'Referenced Invoices (Debit Note)' : 'ใบแจ้งหนี้อ้างอิง (เพิ่มหนี้)')
        : _isCreditNoteWithBill
            ? (isEnglish ? 'Match with Invoices (Credit Note)' : 'จับคู่กับใบแจ้งหนี้ (ลดหนี้)')
            : _isBillCollection
                ? (isEnglish ? 'Bill Collection Items' : 'รายการวางบิล')
                : (isEnglish ? 'Match Payment' : 'จับคู่ชำระหนี้');
    final payLabel = isFcDoc ? '${isEnglish ? 'Pay' : 'ชำระ'}$sfx' : (_isReceipt ? (isEnglish ? 'Pay this time' : 'ชำระครั้งนี้') : (isEnglish ? 'Amount' : 'ยอด'));

    final cols = <(String, double, int, bool)>[
      (isEnglish ? 'Doc No.' : 'เลขที่', 0, 1, false),
      (isEnglish ? 'Date' : 'วันที่', 92, 1, false),
      if (showBcBillingCol) (isEnglish ? 'Billing Date' : 'วันที่วางบิล', 96, 1, false),
      (isEnglish ? 'Due Date' : 'ครบกำหนด', 100, 1, false),
      if (_isReceipt) (isEnglish ? 'Expected' : 'ชำระ (คาด)', 96, 1, false),
      if (showBcCols) ...[
        (isEnglish ? 'Billed Date' : 'วางบิลวันที่', 96, 2, false),
        (isEnglish ? 'Billed Amount' : 'ยอดวางบิล', 110, 2, true),
      ],
      (isEnglish ? 'Sales Order' : 'อ้างอิงใบสั่งขาย', 120, 2, false),
      (isEnglish ? 'Customer PO' : 'เลขที่ใบสั่งซื้อลูกค้า', 130, 2, false),
      ('${isEnglish ? 'Total' : 'ยอดรวม'}$sfx', 116, 3, true),
      ('${isEnglish ? 'Balance' : 'คงเหลือ'}$sfx', 116, 3, true),
      (payLabel, 130, 3, true),
    ];

    final list = _openInvoices.where((inv) => _isInvoiceDateValid(inv.docDate)).toList();
    final rows = <List<Widget>>[];
    for (final inv in list) {
      final existing = _applyRows.where((a) => a.appliedToId == inv.id).firstOrNull;
      final ctrl = _applyCtrlMap.putIfAbsent(inv.id, () => TextEditingController(text: existing?.appliedAmountLc.toStringAsFixed(2) ?? ''));
      final bcInfo = _invoiceBcMap[inv.id];
      final invBdOnly = inv.billingDate == null ? null : DateTime(inv.billingDate!.year, inv.billingDate!.month, inv.billingDate!.day);
      final isBillingMatch = showBcBillingCol && invBdOnly != null && invBdOnly == docDateOnly;
      final overdue = _isReceipt && inv.dueDate != null && inv.dueDate!.isBefore(docDateOnly);
      Widget dash() => const Text('—', style: TextStyle(color: Colors.grey));
      rows.add([
        Text(inv.docNo, style: const TextStyle(fontWeight: FontWeight.bold), maxLines: 1, overflow: TextOverflow.ellipsis),
        Text(_dateFmt.format(inv.docDate), style: _numStyle),
        if (showBcBillingCol)
          Text(inv.billingDate != null ? _dateFmt.format(inv.billingDate!) : '—',
              style: _numStyle.copyWith(
                  fontWeight: isBillingMatch ? FontWeight.bold : FontWeight.normal, color: isBillingMatch ? ScreenTheme.of(context).bar : Colors.black54)),
        inv.dueDate == null
            ? dash()
            : overdue
                ? _chip(_dateFmt.format(inv.dueDate!), const Color(0xFFB71C1C), const Color(0xFFFDECEA))
                : Text(_dateFmt.format(inv.dueDate!), style: _numStyle),
        if (_isReceipt)
          () {
            final epd = inv.expectedPaymentDate;
            if (epd == null) return dash();
            final isLate = DateTime(epd.year, epd.month, epd.day) != docDateOnly;
            return Text(_dateFmt.format(epd), style: _numStyle.copyWith(color: isLate ? Colors.red : null, fontWeight: isLate ? FontWeight.bold : null));
          }(),
        if (showBcCols) ...[
          () {
            final hasRefNo = _refNoCtrl.text.trim().isNotEmpty;
            final d = hasRefNo
                ? (bcInfo != null && bcInfo['billing_date'] != null ? parseLocalDateNullable(bcInfo['billing_date']) : null)
                : inv.billingDate;
            return d == null ? dash() : Text(_dateFmt.format(d), style: _numStyle.copyWith(color: Colors.blue[700]));
          }(),
          bcInfo == null ? dash() : Text(_fmt.format(num.tryParse(bcInfo['billed_amount'].toString()) ?? 0), style: _numStyle.copyWith(color: Colors.blue[700])),
        ],
        (inv.refSoDocNo ?? '').isEmpty ? dash() : Text(inv.refSoDocNo!, maxLines: 1, overflow: TextOverflow.ellipsis),
        (inv.customerPoNo ?? '').isEmpty ? dash() : Text(inv.customerPoNo!, maxLines: 1, overflow: TextOverflow.ellipsis),
        Text(_fmt.format(isFcDoc ? inv.totalAmountFc : inv.totalAmountLc), style: _numStyle),
        Text(_fmt.format(isFcDoc && inv.exchangeRate > 0 ? inv.balanceAmountLc / inv.exchangeRate : inv.balanceAmountLc),
            style: _numStyle.copyWith(color: Colors.blue[700])),
        _applyAmountCell(ctrl, existing?.appliedAmountLc, (amount) => _upsertApply(
            _applyRows,
            (a) => _ApplyRow(
                appliedToId: inv.id,
                appliedToDocNo: inv.docNo,
                appliedToDocDate: inv.docDate,
                appliedToTotal: isFcDoc ? inv.totalAmountFc : inv.totalAmountLc,
                appliedAmountLc: a),
            inv.id,
            amount), full: _isReceipt ? _invRemaining(inv) : null),
      ]);
    }
    final footer = <Widget>[
      _footerLabel(isEnglish ? 'Total selected ${_applyRows.length}' : 'รวมที่เลือก ${_applyRows.length} ใบ'),
      for (var i = 1; i < cols.length - 1; i++) const SizedBox.shrink(),
      _footerAmount(totalApplied),
    ];

    final applyCard = _card(
      title,
      actions: [
        if (_isReceipt && !_isReadOnly && _selectedCustomer != null && list.isNotEmpty) ...[
          _addButton(isEnglish ? 'Pay all' : 'รับเต็มทุกใบ', _payAllInvoices),
          const SizedBox(width: 6),
          _addButton(isEnglish ? 'Allocate amount...' : 'กระจายยอด...', _allocateReceived),
        ],
      ],
      chips: [
        if (_selectedCustomer != null)
          _chip(isEnglish ? '${list.length} open · ${_applyRows.length} selected' : 'ค้าง ${list.length} ใบ · เลือก ${_applyRows.length}',
              const Color(0xFF1E4F8F), _hAuto),
      ],
      [
        if (_selectedCustomer == null)
          Text(isEnglish ? 'Please select a customer first' : 'กรุณาเลือกลูกค้าก่อน', style: const TextStyle(color: Colors.grey))
        else
          _gridTable(
            cols: cols,
            groupTitle: (g) => g == 1 ? (isEnglish ? 'Invoice' : 'ใบแจ้งหนี้') : g == 2 ? (isEnglish ? 'Reference' : 'อ้างอิง') : (isEnglish ? 'Amounts' : 'ยอด'),
            rows: rows,
            footer: footer,
            empty: Text(isEnglish ? 'No outstanding invoices found' : 'ไม่พบใบแจ้งหนี้ค้างชำระ', style: const TextStyle(color: Colors.grey)),
          ),
      ],
    );

    // ── หักใบลดหนี้ (Receipt / BC) ──
    Widget? cnCard;
    if (showCnCard) {
      final cnList = _openCreditNotes.where((cn) => _isInvoiceDateValid(cn.docDate)).toList();
      cnCard = _card(
        // ใบรับชำระที่รับเกินไว้ (เครดิตลูกค้า C9) แสดงในการ์ดนี้ด้วย
        _isReceipt ? (isEnglish ? 'Credit Note / Customer Credit Deduction' : 'หักใบลดหนี้ / เครดิตรับเกิน') : (isEnglish ? 'Credit Note Deduction' : 'หักใบลดหนี้'),
        chips: [
          _chip(isEnglish ? '${cnList.length} open · ${_cnRows.length} selected' : 'ค้าง ${cnList.length} ใบ · เลือก ${_cnRows.length}',
              const Color(0xFFB71C1C), const Color(0xFFFDECEA)),
        ],
        [
          _gridTable(
            cols: [
              (isEnglish ? 'Doc No.' : 'เลขที่', 0, 1, false),
              (isEnglish ? 'Date' : 'วันที่', 92, 1, false),
              ('${isEnglish ? 'CN Amount' : 'ยอดลดหนี้'}$sfx', 120, 3, true),
              ('${isEnglish ? 'Balance' : 'คงเหลือ'}$sfx', 120, 3, true),
              ('${isEnglish ? 'Deduct' : 'หักลดหนี้'}$sfx', 130, 3, true),
            ],
            groupTitle: (g) => g == 1 ? (isEnglish ? 'Credit Note' : 'ใบลดหนี้') : (isEnglish ? 'Amounts' : 'ยอด'),
            rows: [
              for (final cn in cnList)
                () {
                  final existing = _cnRows.where((r) => r.appliedToId == cn.id).firstOrNull;
                  final ctrl = _cnCtrlMap.putIfAbsent(cn.id, () => TextEditingController(text: existing?.appliedAmountLc.toStringAsFixed(2) ?? ''));
                  return <Widget>[
                    Text(cn.docNo, style: const TextStyle(fontWeight: FontWeight.bold), maxLines: 1, overflow: TextOverflow.ellipsis),
                    Text(_dateFmt.format(cn.docDate), style: _numStyle),
                    Text(_fmt.format(isFcDoc ? cn.totalAmountFc : cn.totalAmountLc), style: _numStyle),
                    Text(_fmt.format(isFcDoc && cn.exchangeRate > 0 ? cn.balanceAmountLc / cn.exchangeRate : cn.balanceAmountLc),
                        style: _numStyle.copyWith(color: Colors.red[700])),
                    _applyAmountCell(ctrl, existing?.appliedAmountLc, (amount) => _upsertApply(
                        _cnRows,
                        (a) => _ApplyRow(
                            appliedToId: cn.id,
                            appliedToDocNo: cn.docNo,
                            appliedToDocDate: cn.docDate,
                            appliedToTotal: isFcDoc ? cn.totalAmountFc : cn.totalAmountLc,
                            appliedAmountLc: a),
                        cn.id,
                        amount)),
                  ];
                }(),
            ],
            footer: [
              _footerLabel(isEnglish ? 'Total deducted' : 'หักใบลดหนี้รวม'),
              const SizedBox.shrink(),
              const SizedBox.shrink(),
              const SizedBox.shrink(),
              _footerAmount(totalCnDeduct),
            ],
          ),
        ],
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      applyCard,
      if (showAdvanceCard) ...[const SizedBox(height: 12), ..._advanceCardWidgets()] else const SizedBox(height: 0),
      if (cnCard != null) ...[if (!showAdvanceCard) const SizedBox(height: 12), cnCard],
      // ── รับเงินสุทธิ (เฉพาะใบรับชำระ) ──
      if (_isReceipt && (showAdvanceCard || showCnCard || _totalWht > 0)) ...[
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerRight,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(color: ScreenTheme.of(context).soft, borderRadius: BorderRadius.circular(6)),
            child: Text('${isEnglish ? 'Net Cash Received' : 'รับเงินสุทธิ'}: ${_fmt.format(totalCash)} $currency',
                style: _numStyle.copyWith(fontSize: 15, fontWeight: FontWeight.bold, color: ScreenTheme.of(context).ink)),
          ),
        ),
      ],
    ]);
  }

  Widget _buildAdvanceRefundSection() {
    final isEnglish = _isEnglish;
    final totalRefund = _advanceRefundRows.fold(0.0, (s, a) => s + a.appliedAmountLc);
    final list = _openAdvancesForRefund.where((adv) => _isInvoiceDateValid(adv.docDate)).toList();
    return _card(
      isEnglish ? 'Advance Refund' : 'คืนเงินมัดจำ',
      chips: [
        if (_selectedCustomer != null)
          _chip(isEnglish ? '${list.length} open · ${_advanceRefundRows.length} selected' : 'ค้าง ${list.length} ใบ · เลือก ${_advanceRefundRows.length}',
              const Color(0xFF6A1B9A), const Color(0xFFF3E5F5)),
      ],
      [
        if (_selectedCustomer == null)
          Text(isEnglish ? 'Please select a customer first' : 'กรุณาเลือกลูกค้าก่อน', style: const TextStyle(color: Colors.grey))
        else
          _gridTable(
            cols: [
              (isEnglish ? 'Advance No.' : 'เลขที่มัดจำ', 0, 1, false),
              (isEnglish ? 'Date' : 'วันที่', 92, 1, false),
              (isEnglish ? 'Advance Amount' : 'ยอดมัดจำ', 120, 3, true),
              (isEnglish ? 'Balance' : 'คงเหลือ', 120, 3, true),
              (isEnglish ? 'Refund' : 'คืนมัดจำ', 130, 3, true),
            ],
            groupTitle: (g) => g == 1 ? (isEnglish ? 'Advance' : 'ใบรับมัดจำ') : (isEnglish ? 'Amounts' : 'ยอด'),
            rows: [
              for (final adv in list)
                () {
                  final existing = _advanceRefundRows.where((a) => a.appliedToId == adv.id).firstOrNull;
                  final ctrl = _advanceRefundCtrlMap.putIfAbsent(
                      adv.id, () => TextEditingController(text: existing?.appliedAmountLc.toStringAsFixed(2) ?? ''));
                  return <Widget>[
                    Text(adv.docNo, style: const TextStyle(fontWeight: FontWeight.bold), maxLines: 1, overflow: TextOverflow.ellipsis),
                    Text(_dateFmt.format(adv.docDate), style: _numStyle),
                    Text(_fmt.format(adv.totalAmountLc), style: _numStyle),
                    Text(_fmt.format(adv.balanceAmountLc), style: _numStyle.copyWith(color: Colors.purple[700])),
                    _applyAmountCell(ctrl, existing?.appliedAmountLc, (amount) => _upsertApply(
                        _advanceRefundRows,
                        (a) => _ApplyRow(
                            appliedToId: adv.id,
                            appliedToDocNo: adv.docNo,
                            appliedToDocDate: adv.docDate,
                            appliedToTotal: adv.totalAmountLc,
                            appliedAmountLc: a),
                        adv.id,
                        amount)),
                  ];
                }(),
            ],
            footer: [
              _footerLabel(isEnglish ? 'Total refund' : 'ยอดคืนมัดจำรวม'),
              const SizedBox.shrink(),
              const SizedBox.shrink(),
              const SizedBox.shrink(),
              _footerAmount(totalRefund),
            ],
            empty: Text(isEnglish ? 'No advance receipts pending refund' : 'ไม่พบใบรับเงินมัดจำค้างคืน', style: const TextStyle(color: Colors.grey)),
          ),
      ],
    );
  }

  // ภาษีที่ลูกค้าหัก ณ ที่จ่าย — ฐานภาษีเริ่มต้นจากยอดก่อน VAT ไม่ได้ (ใบรับชำระไม่มีรายการ) จึงให้กรอกเอง
  // ฐานภาษีหัก ณ ที่จ่ายที่เสนอ (C11): ยอดก่อน VAT ตามสัดส่วนยอดที่ชำระของแต่ละใบแจ้งหนี้ (สกุลเงินเอกสาร)
  double _suggestWhtBase() {
    var base = 0.0;
    for (final a in _applyRows) {
      final inv = _openInvoices.where((i) => i.id == a.appliedToId).firstOrNull;
      if (inv == null) continue;
      final total = inv.totalAmountFc != 0 ? inv.totalAmountFc : inv.totalAmountLc;
      final before = inv.totalAmountFc != 0 ? inv.beforeVatFc : inv.beforeVatLc;
      if (total == 0 || before == 0) continue; // ไม่รู้ยอดก่อน VAT — ไม่เดา
      base += a.appliedAmountLc * before / total;
    }
    return (base * 100).roundToDouble() / 100;
  }

  void _applySuggestedWhtBase() {
    final base = _suggestWhtBase();
    if (base <= 0) return;
    setState(() {
      if (_whtRows.isEmpty) _whtRows.add(_WhtRow());
      final w = _whtRows.first;
      final others = _whtRows.skip(1).fold(0.0, (s, r) => s + (double.tryParse(r.baseCtrl.text) ?? 0));
      final b = (base - others) < 0 ? 0.0 : base - others;
      w.baseCtrl.text = b.toStringAsFixed(2);
      w.whtCtrl.text = (b * (w.selectedWhtType?.whtRate ?? 0) / 100).toStringAsFixed(2);
    });
    _recalcTotals();
  }

  // ใบรับชำระที่โพสต์แล้ว: บันทึกเลขที่/วันที่หนังสือรับรอง 50 ทวิ ที่ได้รับภายหลัง (B7) — ไม่ถอยเอกสาร ไม่กระทบรายการบัญชี
  Future<void> _saveWhtCerts() async {
    final e = _isEnglish;
    setState(() => _savingCert = true);
    try {
      await _service.updateWhtCertificates(_transactionId, [
        for (final w in _whtRows)
          if (w.id != 0)
            {'id': w.id, 'certificate_no': w.certCtrl.text.trim(), 'certificate_date': w.certDate == null ? null : formatLocalDate(w.certDate!)},
      ]);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(e ? 'Certificate details saved' : 'บันทึกเลขที่หนังสือรับรองแล้ว'), backgroundColor: Colors.green));
      }
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex'), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _savingCert = false);
    }
  }

  Widget _buildWhtSection() {
    final isEnglish = _isEnglish;
    final currency = _selectedCurrency?.currencyCode ?? CurrencyService.baseCode;
    // โพสต์แล้ว: แก้ได้เฉพาะเลขที่/วันที่หนังสือรับรอง
    final certEditPosted = _isReadOnly && _status == 'Posted' && _transactionId != 0;
    final certEditable = !_isReadOnly || certEditPosted;
    Widget certDateCell(_WhtRow w) => InkWell(
          onTap: !certEditable
              ? null
              : () async {
                  final d = await showDatePicker(
                      context: context, initialDate: w.certDate ?? _docDate, firstDate: DateTime(2000), lastDate: DateTime(2100));
                  if (d != null) setState(() => w.certDate = d);
                },
          child: InputDecorator(
            decoration: _cDec(fill: certEditable ? Colors.white : _hRo),
            child: Text(w.certDate == null ? '' : _dateFmt.format(w.certDate!), style: _numStyle),
          ),
        );
    final rows = <List<Widget>>[];
    for (var i = 0; i < _whtRows.length; i++) {
      final w = _whtRows[i];
      final rate = w.selectedWhtType?.whtRate ?? 0;
      void recalc() {
        final base = double.tryParse(w.baseCtrl.text) ?? 0;
        w.whtCtrl.text = (base * (w.selectedWhtType?.whtRate ?? 0) / 100).toStringAsFixed(2);
      }

      rows.add([
        _isReadOnly
            ? _cBox(w.selectedWhtType == null ? '—' : '${w.selectedWhtType!.whtCode} — ${isEnglish && (w.selectedWhtType!.whtNameEn ?? '').isNotEmpty ? w.selectedWhtType!.whtNameEn! : w.selectedWhtType!.whtName}',
                right: false)
            : DropdownButtonFormField<CdWhtType?>(
                value: w.selectedWhtType,
                isExpanded: true,
                isDense: true,
                decoration: _cDec(fill: Colors.white, err: w.selectedWhtType == null),
                items: [
                  DropdownMenuItem(value: null, child: Text(isEnglish ? '— Select type —' : '— เลือกประเภท —', style: const TextStyle(fontSize: 13))),
                  ..._whtTypes.map((t) => DropdownMenuItem(
                        value: t,
                        child: Text('${t.whtCode} — ${isEnglish && (t.whtNameEn ?? '').isNotEmpty ? t.whtNameEn! : t.whtName}',
                            style: const TextStyle(fontSize: 13), overflow: TextOverflow.ellipsis),
                      )),
                ],
                onChanged: (t) {
                  setState(() {
                    w.selectedWhtType = t;
                    recalc();
                  });
                  _recalcTotals();
                },
              ),
        _cBox(rate > 0 ? '${rate.toStringAsFixed(2)}%' : '—'),
        _cellField(w.baseCtrl, allow: r'[0-9.]', onChanged: (_) {
          setState(recalc);
          _recalcTotals();
        }),
        _cellField(w.whtCtrl, allow: r'[0-9.]', bold: true, onChanged: (_) => _recalcTotals()),
        certEditPosted
            ? TextFormField(controller: w.certCtrl, style: _numStyle, decoration: _cDec(fill: Colors.white))
            : _cellField(w.certCtrl, numeric: false),
        certDateCell(w),
        _cellField(w.descCtrl, numeric: false),
        if (!_isReadOnly)
          IconButton(
            tooltip: isEnglish ? 'Delete' : 'ลบ',
            icon: const Icon(Icons.delete_outline, size: 18, color: Colors.red),
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
            onPressed: () {
              setState(() {
                w.dispose();
                _whtRows.removeAt(i);
              });
              _recalcTotals();
            },
          ),
      ]);
    }
    return _card(
      isEnglish ? 'Withholding Tax Deducted by Customer' : 'ภาษีที่ลูกค้าหัก ณ ที่จ่าย',
      chips: [
        _chip(isEnglish ? '${_whtRows.length} lines' : '${_whtRows.length} รายการ', const Color(0xFF1E4F8F), _hAuto),
      ],
      actions: [
        if (!_isReadOnly && _applyRows.isNotEmpty)
          _addButton(isEnglish ? 'Base from invoices' : 'ฐานภาษีจากใบแจ้งหนี้', _applySuggestedWhtBase),
        if (!_isReadOnly)
          _addButton(isEnglish ? 'Add WHT' : 'เพิ่มรายการ', () {
            final first = _whtRows.isEmpty;
            setState(() => _whtRows.add(_WhtRow()));
            if (first) _applySuggestedWhtBase(); // แถวแรก: เสนอฐานภาษีจากใบแจ้งหนี้ที่เลือก (แก้ได้)
          }),
        if (certEditPosted && _whtRows.any((w) => w.id != 0))
          _addButton(_savingCert ? (isEnglish ? 'Saving...' : 'กำลังบันทึก...') : (isEnglish ? 'Save certificate no.' : 'บันทึกเลขที่หนังสือรับรอง'),
              _savingCert ? null : _saveWhtCerts),
      ],
      [
        _gridTable(
          cols: [
            (isEnglish ? 'WHT Type *' : 'ประเภทภาษี *', 0, 1, false),
            (isEnglish ? 'Rate' : 'อัตรา', 80, 1, true),
            ('${isEnglish ? 'Tax base' : 'ฐานภาษี'} ($currency)', 130, 3, true),
            ('${isEnglish ? 'WHT' : 'ภาษีที่หัก'} ($currency)', 130, 3, true),
            (isEnglish ? 'Certificate No.' : 'เลขที่หนังสือรับรอง', 160, 4, false),
            (isEnglish ? 'Certificate date' : 'วันที่หนังสือรับรอง', 120, 4, false),
            (isEnglish ? 'Description' : 'คำอธิบาย', 0, 4, false),
            if (!_isReadOnly) ('', 36, 0, false),
          ],
          groupTitle: (g) => g == 1 ? (isEnglish ? 'Tax Type' : 'ประเภทภาษี') : g == 3 ? (isEnglish ? 'Amounts' : 'ยอด') : (isEnglish ? 'Details' : 'รายละเอียด'),
          rows: rows,
          footer: [
            _footerLabel(isEnglish ? 'Total WHT' : 'รวมภาษีที่ถูกหัก'),
            const SizedBox.shrink(),
            const SizedBox.shrink(),
            _footerAmount(_totalWht),
            const SizedBox.shrink(),
            const SizedBox.shrink(),
            const SizedBox.shrink(),
            if (!_isReadOnly) const SizedBox.shrink(),
          ],
          empty: Text(isEnglish ? 'No withholding tax' : 'ไม่มีการหัก ณ ที่จ่าย', style: const TextStyle(color: Colors.grey)),
        ),
      ],
    );
  }

  // ── รับชำระ (ขายเงินสด) — ใบแจ้งหนี้ที่ขายเงินสด IM สร้าง: วิธีรับชำระจากใบเสร็จคู่กัน (อ่านอย่างเดียว แก้ที่เอกสาร IM) ──
  Widget _buildCashSaleSection() {
    final cs = _cashSale!;
    final isEnglish = _isEnglish;
    final currency = _selectedCurrency?.currencyCode ?? CurrencyService.baseCode;
    final base = CurrencyService.baseCode;
    const typeColors = <String, Color>{
      'CASH': Colors.green, 'CHECK': Colors.blue, 'TRANSFER': Colors.indigo,
      'CREDIT_CARD': Colors.purple, 'DEBIT_CARD': Colors.deepPurple,
      'QR_CODE': Colors.teal, 'MOBILE_BANKING': Colors.cyan,
      'BILL_OF_EXCHANGE': Colors.brown, 'OTHER': Colors.grey,
    };
    String join(List<String?> xs, String sep) => xs.whereType<String>().where((x) => x.isNotEmpty).join(sep);
    String details(ArTransactionPayment p) {
      final parts = <String>[
        join([p.bankAccountCode, p.bankAccountNameTh], ' '),
        join([p.drawerBankName, p.drawerBankBranch, p.drawerAccountNo], ' / '),
        if ((p.cardType ?? '').isNotEmpty || (p.cardLast4 ?? '').isNotEmpty)
          '${p.cardType ?? ''} ****${p.cardLast4 ?? ''}${(p.approvalCode ?? '').isNotEmpty ? ' (${p.approvalCode})' : ''}'.trim(),
        p.remark ?? '',
      ].where((x) => x.isNotEmpty).toList();
      return parts.isEmpty ? '—' : parts.join(' · ');
    }

    final payTotal = cs.payments.fold(0.0, (s, p) => s + p.amountFc);
    final whtTotal = cs.whts.fold(0.0, (s, w) => s + w.whtAmountLc);
    final rows = [
      for (final p in cs.payments)
        <Widget>[
          Row(children: [
            Container(
                width: 4,
                height: 24,
                decoration: BoxDecoration(color: typeColors[p.paymentMethodType] ?? Colors.grey, borderRadius: BorderRadius.circular(2))),
            const SizedBox(width: 6),
            Expanded(child: _cBox(join([p.paymentMethodCode, p.paymentMethodName], ' — '), right: false, fill: _hRo)),
          ]),
          _cBox(details(p), right: false, fill: _hRo, tip: details(p)),
          _cBox((p.refNo ?? '').isEmpty ? '—' : p.refNo!, right: false, fill: _hRo),
          _cBox(p.paymentDate == null ? '—' : DateFormat('dd/MM/yyyy').format(p.paymentDate!), right: false, fill: _hRo),
          _cBox(_fmt.format(p.amountFc), bold: true, fill: _hRo),
        ],
    ];

    return _card(
      isEnglish ? 'Payment Received (Cash Sale)' : 'รับชำระ (ขายเงินสด)',
      chips: [
        if (cs.receiptDocNo != null) _chip('${isEnglish ? 'Receipt' : 'ใบเสร็จ'} ${cs.receiptDocNo}', const Color(0xFF1E4F8F), _hAuto),
        if (cs.receiptStatus != null) docStatusBadge(cs.receiptStatus!, label: docStatusLabel(cs.receiptStatus!, isEnglish)),
        if (cs.imDocNo != null) _chip('${isEnglish ? 'From' : 'จาก'} ${cs.imDocNo}', _gMore, _hRo),
      ],
      [
        if (cs.receiptDocNo == null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Center(
              child: Text(
                  isEnglish
                      ? 'No receipt — the deposit covers the whole sale, or the cash sale is not posted yet'
                      : 'ไม่มีใบเสร็จ — เงินมัดจำครอบคลุมยอดขายทั้งหมด หรือเอกสารขายเงินสดยังไม่ผ่านรายการ',
                  style: const TextStyle(color: Colors.grey)),
            ),
          )
        else ...[
          _gridTable(
            cols: [
              (isEnglish ? 'Payment Method' : 'วิธีชำระ', 220, 1, false),
              (isEnglish ? 'Bank / Card / Remark' : 'บัญชีธนาคาร / บัตร / หมายเหตุ', 0, 2, false),
              (isEnglish ? 'Ref / Cheque No.' : 'เลขอ้างอิง / เลขที่เช็ค', 150, 2, false),
              (isEnglish ? 'Date' : 'วันที่', 100, 2, false),
              ('${isEnglish ? 'Amount' : 'จำนวนเงิน'} ($currency)', 130, 3, true),
            ],
            groupTitle: (g) => g == 1 ? (isEnglish ? 'Method' : 'วิธีชำระ') : g == 2 ? (isEnglish ? 'Details' : 'รายละเอียด') : (isEnglish ? 'Amount' : 'ยอด'),
            rows: rows,
            footer: [
              _footerLabel(isEnglish ? 'Total received' : 'รวมรับชำระ'),
              const SizedBox.shrink(),
              const SizedBox.shrink(),
              const SizedBox.shrink(),
              _footerAmount(payTotal),
            ],
            empty: Text(isEnglish ? 'No payment methods' : 'ไม่มีวิธีชำระ', style: const TextStyle(color: Colors.grey)),
          ),
          if (cs.whts.isNotEmpty) ...[
            const SizedBox(height: 12),
            _gridTable(
              cols: [
                (isEnglish ? 'WHT Type' : 'ประเภทภาษี', 0, 1, false),
                (isEnglish ? 'Rate' : 'อัตรา', 80, 1, true),
                ('${isEnglish ? 'Tax base' : 'ฐานภาษี'} ($base)', 130, 3, true),
                ('${isEnglish ? 'WHT' : 'ภาษีที่หัก'} ($base)', 130, 3, true),
                (isEnglish ? 'Certificate No.' : 'เลขที่หนังสือรับรอง', 160, 4, false),
              ],
              groupTitle: (g) => g == 1
                  ? (isEnglish ? 'Withholding Tax Deducted by Customer' : 'ภาษีที่ลูกค้าหัก ณ ที่จ่าย')
                  : g == 3
                      ? (isEnglish ? 'Amounts' : 'ยอด')
                      : (isEnglish ? 'Details' : 'รายละเอียด'),
              rows: [
                for (final w in cs.whts)
                  <Widget>[
                    _cBox(join([w.whtCode, w.whtName], ' — '), right: false, fill: _hRo),
                    _cBox(w.whtRate > 0 ? '${w.whtRate.toStringAsFixed(2)}%' : '—', fill: _hRo),
                    _cBox(_fmt.format(w.baseAmountLc), fill: _hRo),
                    _cBox(_fmt.format(w.whtAmountLc), bold: true, fill: _hRo),
                    _cBox((w.certificateNo ?? '').isEmpty ? '—' : w.certificateNo!, right: false, fill: _hRo),
                  ],
              ],
              footer: [
                _footerLabel(isEnglish ? 'Total WHT' : 'รวมภาษีที่ถูกหัก'),
                const SizedBox.shrink(),
                const SizedBox.shrink(),
                _footerAmount(whtTotal),
                const SizedBox.shrink(),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: SizedBox(
              width: 380,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _sumRow('${isEnglish ? 'Total received' : 'รวมรับชำระ'} ($currency)', payTotal),
                if (whtTotal > 0) _sumRow('${isEnglish ? 'WHT deducted' : 'ภาษีถูกหัก ณ ที่จ่าย'} ($base)', whtTotal),
                if (cs.cashReceived > 0) ...[
                  _sumRow('${isEnglish ? 'Cash tendered' : 'รับเงินมา'} ($currency)', cs.cashReceived),
                  _sumRow('${isEnglish ? 'Change' : 'เงินทอน'} ($currency)', cs.changeAmount, line: true),
                ],
              ]),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildPaymentSection() {
    final isEnglish = _isEnglish;
    final currency = _selectedCurrency?.currencyCode ?? CurrencyService.baseCode;
    final totalPayments = _paymentRows.fold(0.0, (s, r) => s + (double.tryParse(r.amountCtrl.text) ?? 0));
    final cashExpected = _totalAmountFc;
    final diff = cashExpected - totalPayments;
    final ok = diff.abs() <= 0.005;
    final statusChip = ok
        ? _chip(isEnglish ? 'Fully paid' : 'ครบยอด', const Color(0xFF1E6B3A), const Color(0xFFE6F4EA))
        : diff > 0
            ? _chip('${isEnglish ? 'Short' : 'ขาด'} ${_fmt.format(diff)}', const Color(0xFF8A4B00), const Color(0xFFFFF0D9))
            : _chip('${isEnglish ? 'Over' : 'เกิน'} ${_fmt.format(-diff)}', const Color(0xFFB71C1C), const Color(0xFFFDECEA));

    return _card(
      isEnglish ? 'Payment Methods' : 'วิธีรับชำระเงิน',
      chips: [if (_paymentRows.isNotEmpty || cashExpected != 0) statusChip],
      actions: [
        if (!_isReadOnly)
          _addButton(isEnglish ? 'Add Payment Method' : 'เพิ่มวิธีชำระ', () async {
            await CmPaymentMethodListWidget.search(context, onSelected: (pm) {
              setState(() {
                _paymentRows.add(_PaymentRow(
                  paymentMethodId: pm.id,
                  paymentMethodCode: pm.methodCode,
                  paymentMethodName: pm.methodNameTh,
                  paymentMethodType: pm.methodType,
                  cmBankAccountId: pm.cmBankAccountId,
                  glAccountId: pm.glAccountId,
                  paymentDate: _docDate,
                ));
              });
            });
          }),
      ],
      [
        if (_paymentRows.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Center(
              child: Text(
                  isEnglish ? 'No payment methods yet — click "Add Payment Method"' : 'ยังไม่มีวิธีชำระ — กด "เพิ่มวิธีชำระ"',
                  style: const TextStyle(color: Colors.grey)),
            ),
          )
        else
          for (var i = 0; i < _paymentRows.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            _buildPaymentRowCard(i, _paymentRows[i]),
          ],
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerRight,
          child: SizedBox(
            width: 380,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (_isReceipt) ...[
                _sumInput(isEnglish ? 'Fee / short payment' : 'ค่าธรรมเนียม/ส่วนขาด', _feeCtrl,
                    tip: isEnglish ? 'Accepted short transfer (bank fee) — posted to the fee account, within the limit set for this document type'
                        : 'ยอดที่ลูกค้าโอนขาด (ค่าธรรมเนียมโอน) ลงบัญชีค่าธรรมเนียม ไม่เกินวงเงินที่ตั้งไว้ของประเภทเอกสาร'),
                _sumInput(isEnglish ? 'Overpaid (customer credit)' : 'รับเกิน (เครดิตลูกค้า)', _excessCtrl,
                    tip: isEnglish ? 'Kept as a credit for this customer — deduct it on a later receipt (credit note card)'
                        : 'เก็บเป็นเครดิตของลูกค้า — ใช้หักในใบรับชำระครั้งต่อไป (การ์ดหักใบลดหนี้/เครดิต)'),
              ],
              _sumRow('${isEnglish ? 'Expected' : 'ยอดที่ต้องรับ'} ($currency)', cashExpected),
              _sumRow('${isEnglish ? 'Total Paid' : 'รวมรับชำระ'} ($currency)', totalPayments),
              if (_isReceipt && !_isReadOnly && !ok && _paymentRows.isNotEmpty)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    icon: Icon(diff > 0 ? Icons.receipt_long_outlined : Icons.savings_outlined, size: 16),
                    label: Text(diff > 0
                        ? (isEnglish ? 'Book short ${_fmt.format(diff)} as fee' : 'บันทึกส่วนขาด ${_fmt.format(diff)} เป็นค่าธรรมเนียม')
                        : (isEnglish ? 'Keep extra ${_fmt.format(-diff)} as customer credit' : 'เก็บส่วนเกิน ${_fmt.format(-diff)} เป็นเครดิตลูกค้า')),
                    onPressed: () => _settleDifference(diff),
                  ),
                ),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                    color: ok ? const Color(0xFFE6F4EA) : const Color(0xFFFDECEA), borderRadius: BorderRadius.circular(6)),
                child: Row(children: [
                  Expanded(
                    child: Text(ok ? (isEnglish ? 'Difference · fully paid' : 'ส่วนต่าง · ครบยอด') : (isEnglish ? 'Difference' : 'ส่วนต่าง'),
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: ok ? const Color(0xFF1E6B3A) : const Color(0xFFB71C1C))),
                  ),
                  Text(_fmt.format(diff),
                      style: _numStyle.copyWith(
                          fontSize: 17, fontWeight: FontWeight.bold, color: ok ? const Color(0xFF1E6B3A) : const Color(0xFFB71C1C))),
                ]),
              ),
            ]),
          ),
        ),
      ],
    );
  }

  // ส่วนต่างวิธีรับชำระ (diff = ยอดที่ต้องรับ − รวมรับ): ขาด → ค่าธรรมเนียม (ลดยอดรับเกินก่อน), เกิน → เครดิตลูกค้า (ลดค่าธรรมเนียมก่อน)
  void _settleDifference(double diff) {
    String f(double v) => v <= 0.005 ? '' : v.toStringAsFixed(2);
    setState(() {
      if (diff > 0) {
        final useExcess = diff < _excessFc ? diff : _excessFc;
        _excessCtrl.text = f(_excessFc - useExcess);
        _feeCtrl.text = f(_feeFc + diff - useExcess);
      } else {
        final over = -diff;
        final useFee = over < _feeFc ? over : _feeFc;
        _feeCtrl.text = f(_feeFc - useFee);
        _excessCtrl.text = f(_excessFc + over - useFee);
      }
    });
    _recalcTotals();
  }

  Widget _sumInput(String label, TextEditingController c, {String? tip}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
        child: Row(children: [
          Expanded(
            child: Tooltip(
              message: tip ?? '',
              child: Text(label, style: const TextStyle(fontSize: 13, color: _ink2)),
            ),
          ),
          SizedBox(
            width: 140,
            child: TextFormField(
              controller: c,
              readOnly: _isReadOnly,
              textAlign: TextAlign.right,
              style: _numStyle,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
              decoration: _cDec(fill: _isReadOnly ? _hRo : Colors.white, hint: '0.00'),
              onChanged: (_) => _recalcTotals(),
            ),
          ),
        ]),
      );

  // แถววิธีชำระ: กลุ่มย่อย (แถบสีตามประเภท) — แถวแรก วิธีชำระ/จำนวนเงิน/วันที่/หมายเหตุ, แถวสอง ช่องตามประเภท
  Widget _buildPaymentRowCard(int index, _PaymentRow r) {
    final isEnglish = _isEnglish;
    final type = r.paymentMethodType;
    final isCheck = type == 'CHECK';
    final isTransfer = type == 'TRANSFER' || type == 'MOBILE_BANKING';
    final isBillOfEx = type == 'BILL_OF_EXCHANGE';
    final isCard = type == 'CREDIT_CARD' || type == 'DEBIT_CARD';
    final isQr = type == 'QR_CODE';
    final needDrawer = isCheck || isTransfer || isBillOfEx;
    final typeColor = {
          'CASH': Colors.green, 'CHECK': Colors.blue, 'TRANSFER': Colors.indigo,
          'CREDIT_CARD': Colors.purple, 'DEBIT_CARD': Colors.deepPurple,
          'QR_CODE': Colors.teal, 'MOBILE_BANKING': Colors.cyan,
          'BILL_OF_EXCHANGE': Colors.brown, 'OTHER': Colors.grey,
        }[type] ??
        Colors.grey;

    Widget f(String label, TextEditingController c, {String? hint, bool numeric = false, int? maxLength, bool req = false, int flex = 2}) =>
        Expanded(flex: flex, child: _payField(label: label, ctrl: c, hint: hint, numeric: numeric, maxLength: maxLength, req: req, onChanged: numeric ? (_) => setState(() {}) : null));

    final row1 = Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(
        flex: 3,
        child: InputDecorator(
          decoration: _hDec((cmMethodTypeOptions[type] ?? type).split(' ').first, forcedReadOnly: true),
          child: Text.rich(
            TextSpan(children: [
              TextSpan(text: r.paymentMethodCode ?? '', style: TextStyle(fontWeight: FontWeight.bold, color: typeColor.shade800)),
              TextSpan(text: '  ${r.paymentMethodName ?? ''}', style: const TextStyle(color: _ink2)),
            ]),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
      const SizedBox(width: 8),
      f(isEnglish ? 'Amount' : 'จำนวนเงิน', r.amountCtrl, hint: '0.00', numeric: true, req: true),
      const SizedBox(width: 8),
      Expanded(
        flex: 2,
        child: _datePick(
          isCheck ? (isEnglish ? 'Check Date' : 'วันที่บนเช็ค') : isBillOfEx ? (isEnglish ? 'Due Date' : 'วันครบกำหนด') : (isEnglish ? 'Payment Date' : 'วันที่ชำระ'),
          r.paymentDate,
          () async {
            final picked = await showDatePicker(context: context, initialDate: r.paymentDate ?? _docDate, firstDate: DateTime(2000), lastDate: DateTime(2100));
            if (picked != null) setState(() => r.paymentDate = picked);
          },
          auto: true,
        ),
      ),
      const SizedBox(width: 8),
      f(isEnglish ? 'Remark' : 'หมายเหตุ', r.remarkCtrl, flex: 3),
      if (!_isReadOnly)
        Padding(
          padding: const EdgeInsets.only(left: 4, top: 4),
          child: IconButton(
            tooltip: isEnglish ? 'Delete' : 'ลบ',
            icon: Icon(Icons.delete_outline, color: Colors.red[400], size: 18),
            visualDensity: VisualDensity.compact,
            onPressed: () => setState(() {
              _paymentRows[index].dispose();
              _paymentRows.removeAt(index);
            }),
          ),
        ),
    ]);

    Widget? row2;
    if (needDrawer) {
      row2 = Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        f(isCheck ? (isEnglish ? 'Check No.' : 'เลขที่เช็ค') : isBillOfEx ? (isEnglish ? 'Bill No.' : 'เลขที่ตั๋ว') : (isEnglish ? 'Reference / Slip No.' : 'เลขอ้างอิง / Slip No'),
            r.refNoCtrl,
            req: isCheck || isBillOfEx),
        const SizedBox(width: 8),
        f(isCheck ? (isEnglish ? 'Issuing Bank' : 'ธนาคารผู้ออกเช็ค') : isBillOfEx ? (isEnglish ? 'Bank (Payer)' : 'ธนาคาร (ผู้จ่าย)') : (isEnglish ? 'Transfer From Bank' : 'โอนจากธนาคาร'),
            r.drawerBankNameCtrl),
        const SizedBox(width: 8),
        f(isEnglish ? 'Branch' : 'สาขา', r.drawerBankBranchCtrl),
        if (isCheck) ...[const SizedBox(width: 8), f(isEnglish ? 'Account No. (Drawer)' : 'เลขที่บัญชี (เจ้าของเช็ค)', r.drawerAccountNoCtrl)],
      ]);
    } else if (isQr) {
      row2 = Row(children: [
        f(isEnglish ? 'Reference No. (Ref No)' : 'เลขที่อ้างอิง (Ref No)', r.refNoCtrl,
            req: true, hint: isEnglish ? 'Transaction No. from PromptPay' : 'เลขที่ Transaction จากระบบ PromptPay', flex: 3),
        const Spacer(flex: 5),
      ]);
    } else if (isCard) {
      row2 = Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          flex: 2,
          child: _isReadOnly
              ? InputDecorator(
                  decoration: _hDec(isEnglish ? 'Card Type' : 'ประเภทบัตร'),
                  child: Text(cmCardNetworkOptions[r.cardType] ?? r.cardType ?? '—', maxLines: 1, overflow: TextOverflow.ellipsis))
              : DropdownButtonFormField<String>(
                  value: r.cardType,
                  isExpanded: true,
                  isDense: true,
                  decoration: _hDec(isEnglish ? 'Card Type' : 'ประเภทบัตร'),
                  hint: Text(isEnglish ? 'Select' : 'เลือก'),
                  items: cmCardNetworkOptions.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis))).toList(),
                  onChanged: (v) => setState(() => r.cardType = v),
                ),
        ),
        const SizedBox(width: 8),
        f(isEnglish ? 'Last 4 Digits' : '4 หลักท้าย', r.cardLast4Ctrl, hint: 'XXXX', maxLength: 4, numeric: true, req: true, flex: 1),
        const SizedBox(width: 8),
        f(isEnglish ? 'Approval Code' : 'รหัสอนุมัติ', r.approvalCodeCtrl, hint: isEnglish ? 'For later verification' : 'ใช้ตรวจสอบย้อนหลัง', req: true),
        const SizedBox(width: 8),
        f(isEnglish ? 'Terminal ID (EDC)' : 'รหัสเครื่อง EDC', r.terminalIdCtrl),
        const SizedBox(width: 8),
        f('Batch No', r.batchNoCtrl),
      ]);
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFFFBFCFD),
          border: Border.all(color: const Color(0xFFDDE3EA)),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(height: 3, color: typeColor.shade400),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 12, 10, 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              row1,
              if (row2 != null) ...[const SizedBox(height: 12), row2],
            ]),
          ),
        ]),
      ),
    );
  }

  // ── ช่องรายละเอียดการชำระ (กรอบ 40) ─────────────────
  Widget _payField({
    required String label,
    required TextEditingController ctrl,
    String? hint,
    bool numeric = false,
    int? maxLength,
    bool req = false,
    void Function(String)? onChanged,
  }) {
    if (_isReadOnly) {
      return InputDecorator(
        decoration: _hDec(label),
        child: Text(ctrl.text.isEmpty ? '—' : ctrl.text, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: numeric ? TextAlign.right : TextAlign.left,
            style: numeric ? _numStyle : null),
      );
    }
    return TextFormField(
      controller: ctrl,
      decoration: _hDec(label, req: req).copyWith(hintText: hint),
      textAlign: numeric ? TextAlign.right : TextAlign.left,
      style: numeric ? _numStyle : null,
      keyboardType: numeric ? TextInputType.number : TextInputType.text,
      inputFormatters: [
        if (numeric) FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
        if (maxLength != null) LengthLimitingTextInputFormatter(maxLength),
      ],
      onChanged: onChanged,
    );
  }

  // ส่วนลดท้ายบิล — % ของยอดหลังส่วนลดรายการ แล้วตามด้วยส่วนลดเงินสด ปันส่วนเข้าแต่ละรายการตามสัดส่วนยอด
  Widget _billDiscountInputs(bool isEnglish) => Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
        SizedBox(
          width: 160,
          child: TextField(
            controller: _billDiscPctCtrl,
            readOnly: _isReadOnly,
            textAlign: TextAlign.right,
            style: _numStyle,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
            decoration: _hDec(isEnglish ? 'Bill discount %' : 'ส่วนลดท้ายบิล %'),
            onChanged: (_) => _refreshLineTotals(),
          ),
        ),
        SizedBox(
          width: 180,
          child: TextField(
            controller: _cashDiscCtrl,
            readOnly: _isReadOnly,
            textAlign: TextAlign.right,
            style: _numStyle,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
            decoration: _hDec(isEnglish ? 'Cash discount' : 'ส่วนลดเงินสดท้ายบิล'),
            onChanged: (_) => _refreshLineTotals(),
          ),
        ),
        Text(isEnglish ? 'Allocated to lines by amount' : 'ปันส่วนเข้าแต่ละรายการตามสัดส่วนยอด', style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
      ]);

  // ── การ์ดสรุปยอด: ซ้าย = ส่วนลดท้ายบิล, ขวา = ยอด → ยอดรวมสุทธิ 17 ตัวหนา ─────────────────────────────
  Widget _buildTotalsSection() {
    final isEnglish = _isEnglish;
    final cur = _selectedCurrency?.currencyCode ?? CurrencyService.baseCode;
    final itemDoc = !_isReceipt && !_isAdvanceRefund && !_isBillCollection;
    final afterDeposit = _invAdvanceTotal > 0;
    final finalAmount = afterDeposit ? _totalAmountFc - _invAdvanceTotal : _totalAmountFc;
    final finalLabel = afterDeposit
        ? (isEnglish ? 'Receivable after deposit' : 'ยอดลูกหนี้หลังหักมัดจำ')
        : (isEnglish ? 'Net Total' : 'ยอดรวมสุทธิ');

    final figures = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (itemDoc) ...[
        _sumRow(isEnglish ? 'Subtotal' : 'ยอดรวมสินค้า', _subtotalFc),
        _sumRow(isEnglish ? 'Total Discount' : 'ส่วนลดรวม', -_discountAmountFc, neg: _discountAmountFc != 0),
        _sumRow(isEnglish ? 'Amount Before VAT' : 'ยอดก่อน VAT', _beforeVatFc, line: true),
        ..._vatSumRows(),
      ],
      if (afterDeposit) ...[
        _sumRow(isEnglish ? 'Net Total' : 'ยอดรวมสุทธิ', _totalAmountFc, line: true),
        _sumRow(isEnglish ? 'Less: deposit deducted' : 'หัก เงินมัดจำ', -_invAdvanceTotal, neg: true),
      ],
      const SizedBox(height: 6),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(color: ScreenTheme.of(context).soft, borderRadius: BorderRadius.circular(6)),
        child: Row(children: [
          Expanded(child: Text('$finalLabel ($cur)', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: ScreenTheme.of(context).ink))),
          Text(_fmt.format(finalAmount), style: _numStyle.copyWith(fontSize: 17, fontWeight: FontWeight.bold, color: ScreenTheme.of(context).ink)),
        ]),
      ),
      if (_exchangeRate != 1.0)
        _sumRow(isEnglish ? 'Total (${CurrencyService.baseCode})' : 'ยอดรวม (${CurrencyService.baseCode})', finalAmount * _exchangeRate),
    ]);

    final left = (_salesDiscountMode && _detailRows.isNotEmpty)
        ? docFilterGroup(3, isEnglish ? 'Bill Discount' : 'ส่วนลดท้ายบิล', color: _gFin, [_billDiscountInputs(isEnglish)])
        : const SizedBox.shrink();

    return _card(isEnglish ? 'Summary' : 'สรุปยอด', [
      LayoutBuilder(
        builder: (context, c) => c.maxWidth >= 760
            ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: Align(alignment: Alignment.topLeft, child: left)),
                const SizedBox(width: 24),
                SizedBox(width: 380, child: figures),
              ])
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [left, const SizedBox(height: 10), figures]),
      ),
    ]);
  }

  Widget _sumRow(String label, double v, {bool line = false, bool neg = false, Color? color}) => Container(
        padding: EdgeInsets.only(top: line ? 7 : 3, bottom: 3),
        margin: EdgeInsets.only(top: line ? 4 : 0),
        decoration: line ? const BoxDecoration(border: Border(top: BorderSide(color: Color(0xFFDDE3EA)))) : null,
        child: Row(children: [
          Expanded(child: Text(label, style: TextStyle(fontSize: 13, color: color ?? const Color(0xFF33404D)))),
          Text(_fmt.format(v), style: _numStyle.copyWith(fontWeight: FontWeight.w600, color: color ?? (neg ? _errRed : null))),
        ]),
      );

  List<Widget> _vatSumRows() {
    final isEnglish = _isEnglish;
    final deferredVat = _detailRows.where((r) => r.isDeferredVat && r.vatType != 'NOVAT').fold(0.0, (s, r) => s + _amt(r).vat);
    if (deferredVat > 0) {
      return [
        _sumRow(isEnglish ? 'VAT (Immediate)' : 'VAT (ทันที)', _vatAmountFc - deferredVat),
        _sumRow(isEnglish ? 'VAT (Deferred)' : 'VAT (รอตัด)', deferredVat, color: Colors.orange[800]),
      ];
    }
    return [_sumRow('VAT', _vatAmountFc)];
  }

  // ── ปุ่มของเอกสาร (แสดงบน AppBar ของหน้าจอ แทนแถบปุ่มเดิม) — ปุ่ม "กลับ" ตัดออก (ใช้ลูกศรย้อนกลับ) ──
  List<DocBarAction> _barActions(bool en) {
    final a = <DocBarAction>[];
    final isDraft = _status == 'Draft';
    final isPosted = _status == 'Posted';
    if (_selectedDocType != null && _selectedCustomer != null && !_isBillCollection) {
      a.add(DocBarAction.secondary(isPosted ? 'GL Entry' : (en ? 'GL Preview' : 'ตัวอย่าง GL'), _showGlEntryDialog, Colors.indigo[700]!));
    }
    if (!_isReadOnly && isDraft) {
      if (_transactionId != 0 && widget.canDelete) {
        a.add(DocBarAction.secondary(en ? 'Delete' : 'ลบ', _delete, DocBarColors.delete));
      }
      a.add(DocBarAction.secondary(en ? 'Save Draft' : 'บันทึก Draft', () => _save('Draft'), DocBarColors.save));
      a.add(DocBarAction.primary(en ? 'Post Document' : 'Post เอกสาร', _onPost, DocBarColors.post));
    }
    if (isPosted && widget.canDelete && !widget.viewOnly) {
      final msg = _reverseBlockMessage(en);
      a.add(DocBarAction.secondary(en ? 'Reverse to Draft' : 'ถอยเป็นร่าง', msg == null ? _reverse : null, DocBarColors.reverse, tooltip: msg));
    }
    if (isPosted && widget.canDelete) {
      final msg = _voidBlockMessage(en);
      a.add(DocBarAction.primary(en ? 'Void' : 'ยกเลิก (Void)', msg == null ? _void : null, DocBarColors.voidBg, tooltip: msg));
    }
    // ใบรับเงินมัดจำที่โพสต์แล้ว: พิมพ์ (ระบบเลือกฟอร์มมี/ไม่มี VAT ตามเอกสาร)
    // ชุดพิมพ์ (user 2026-12-30): ทุกประเภทเอกสาร AR ที่บันทึกแล้ว — ร่าง/ยกเลิก ดูตัวอย่างพร้อมลายน้ำ
    if (_transactionId != 0 && (MenuScope.of(context)?.canPrint ?? true)) {
      a.insert(0, DocBarAction.secondary(en ? 'Print' : 'พิมพ์', () => showImQuickPrintDialog(context, module: 'AR', recordId: _transactionId), DocBarColors.save));
    }
    return a;
  }

  @override
  Widget buildAppBarActions(BuildContext context, bool en) =>
      _isLoading ? const SizedBox.shrink() : buildDocBarActions(context, _barActions(en), isEnglish: en);

  // ── มีการแก้ไขค้าง — ข้อมูลที่จะบันทึกต่างจากตอนโหลดเสร็จ (เฉพาะร่างที่แก้ไขได้) ──
  String? _cleanFingerprint;

  String _formFingerprint() {
    if (_selectedDocType == null || _selectedCustomer == null) {
      return 'incomplete|${_selectedDocType?.id}|${_selectedCustomer?.id}|${docFingerprint(_detailRows.length)}|${_descCtrl.text}|${_refNoCtrl.text}';
    }
    try {
      final p = _savePayload();
      return docFingerprint([p.header, p.details, p.applies, p.payments, p.whts, _hasSalespersons ? _salespersons : null]);
    } catch (_) {
      return '';
    }
  }

  void _markClean() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _cleanFingerprint = _formFingerprint();
    });
  }

  @override
  bool get isDirty {
    if (_isLoading || _isReadOnly || widget.viewOnly || _status != 'Draft') return false;
    return _cleanFingerprint != null && _cleanFingerprint != _formFingerprint();
  }

  // ── Inline GL Section ────────────────────────────────────────────────────
  Widget _buildGlSection() {
    final isEnglish = _isEnglish;
    final fmt = NumberFormat('#,##0.00');
    final totalDebit  = _glEditRows.fold(0.0, (s, r) => s + r.debit);
    final totalCredit = _glEditRows.fold(0.0, (s, r) => s + r.credit);
    final isBalanced  = _glEditRows.isEmpty || (totalDebit - totalCredit).abs() < 0.005;
    final hasFc = _glEditRows.any((r) => r.debitFc > 0 || r.creditFc > 0);
    final lcLabel = _currencies.cast<Currency?>()
        .firstWhere((c) => c!.baseCurrencyFlag, orElse: () => null)?.currencyCode ?? CurrencyService.baseCode;
    final fcLabel = _selectedCurrency?.currencyCode ?? 'FC';
    final activeDims = _dimTypes.where((t) => t.slotNo >= 1 && t.slotNo <= 5).toList();

    Widget tableContent;
    if (_glLoading) {
      tableContent = const Padding(padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()));
    } else if (_glEditRows.isEmpty) {
      tableContent = Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(
          isEnglish
              ? 'No items yet — please enter item/service details above'
              : 'ยังไม่มีรายการ — กรุณาป้อนรายการสินค้า/บริการด้านบน',
          style: const TextStyle(color: Colors.grey, fontSize: 13)),
      );
    } else {
      const double wNo   = 36;
      const double wCode = 130;
      const double wAmt  = 120;
      const double wDim  = 120;
      const double wNameMin = 160;
      const double wDescMin = 180;

      tableContent = LayoutBuilder(builder: (context, constraints) {
        final double fixedTotal = wNo + wCode + wAmt * (2 + (hasFc ? 2 : 0)) + wDim * activeDims.length;
        final double remaining = constraints.maxWidth - fixedTotal;
        final double wName, wDesc;
        if (remaining > wNameMin + wDescMin) {
          final extra = remaining - wNameMin - wDescMin;
          wName = wNameMin + extra * 0.4;
          wDesc = wDescMin + extra * 0.6;
        } else {
          wName = wNameMin;
          wDesc = wDescMin;
        }

        Widget hdr(String t, {required double w, TextAlign align = TextAlign.left}) =>
            Container(width: w, color: Colors.blue[50],
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              child: Text(t, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                textAlign: align, overflow: TextOverflow.ellipsis));

        Widget buildRow(int i, _GlEditRow r) {
          final hasErr = r.acctCodeCtrl.text.startsWith('!');
          final bg = hasErr ? Colors.red[50]! : (i.isOdd ? Colors.grey[50]! : Colors.white);
          return Container(color: bg, child: Row(children: [
            SizedBox(width: wNo, child: Center(
              child: Text('${i + 1}', style: const TextStyle(fontSize: 12, color: Colors.grey)))),
            SizedBox(width: wCode, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                  child: Text(r.acctCodeCtrl.text,
                    style: TextStyle(fontSize: 12, color: hasErr ? Colors.red : null),
                    overflow: TextOverflow.ellipsis))),
            SizedBox(width: wName, child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
              child: Text(r.accountName, style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis))),
            SizedBox(width: wDesc, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                  child: Text(r.descCtrl.text, style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis))),
            if (hasFc) ...[
              SizedBox(width: wAmt, child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                child: Text(r.debitFc  > 0 ? fmt.format(r.debitFc)  : '',
                  style: TextStyle(fontSize: 12, color: Colors.blue[700]), textAlign: TextAlign.right))),
              SizedBox(width: wAmt, child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                child: Text(r.creditFc > 0 ? fmt.format(r.creditFc) : '',
                  style: TextStyle(fontSize: 12, color: Colors.red[700]), textAlign: TextAlign.right))),
            ],
            SizedBox(width: wAmt, child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
              child: Text(r.debit  > 0 ? fmt.format(r.debit)  : '',
                style: TextStyle(fontSize: 12, color: Colors.blue[800]), textAlign: TextAlign.right))),
            SizedBox(width: wAmt, child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
              child: Text(r.credit > 0 ? fmt.format(r.credit) : '',
                style: TextStyle(fontSize: 12, color: Colors.red[800]), textAlign: TextAlign.right))),
            for (final dt in activeDims)
              SizedBox(width: wDim, child: GlDimensionPickerField(
                dimType: dt, values: _dimValues[dt.typeCode] ?? [],
                selected: () {
                  final vid = r.dimIds[dt.slotNo];
                  if (vid == null) return null;
                  final vals = _dimValues[dt.typeCode] ?? [];
                  try { return vals.firstWhere((v) => v.id == vid); } catch (_) { return null; }
                }(),
                readOnly: true, isDense: true,
                onSelected: (_) {},
              )),
          ]));
        }

        final headerRow = Row(children: [
          hdr('#', w: wNo, align: TextAlign.center),
          hdr(isEnglish ? 'Account Code' : 'รหัสบัญชี', w: wCode),
          hdr(isEnglish ? 'Account Name' : 'ชื่อบัญชี', w: wName),
          hdr(isEnglish ? 'Description' : 'รายละเอียด', w: wDesc),
          if (hasFc) ...[
            hdr('${isEnglish ? 'Debit' : 'เดบิต'} ($fcLabel)', w: wAmt, align: TextAlign.right),
            hdr('${isEnglish ? 'Credit' : 'เครดิต'} ($fcLabel)', w: wAmt, align: TextAlign.right),
          ],
          hdr('${isEnglish ? 'Debit' : 'เดบิต'} ($lcLabel)', w: wAmt, align: TextAlign.right),
          hdr('${isEnglish ? 'Credit' : 'เครดิต'} ($lcLabel)', w: wAmt, align: TextAlign.right),
          for (final dt in activeDims) hdr(isEnglish && (dt.nameEng ?? '').isNotEmpty ? dt.nameEng! : dt.nameThai, w: wDim),
        ]);

        final totalsRow = Row(children: [
          SizedBox(width: wNo + wCode + wName),
          Container(width: wDesc, padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            child: Text(isEnglish ? 'Total' : 'รวม', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
              textAlign: TextAlign.right)),
          if (hasFc) ...[
            Container(width: wAmt, padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              child: Text(fmt.format(_glEditRows.fold(0.0, (s, r) => s + r.debitFc)),
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.blue[700]),
                textAlign: TextAlign.right)),
            Container(width: wAmt, padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              child: Text(fmt.format(_glEditRows.fold(0.0, (s, r) => s + r.creditFc)),
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.red[700]),
                textAlign: TextAlign.right)),
          ],
          Container(width: wAmt, padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            child: Text(fmt.format(totalDebit),
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.blue[800]),
              textAlign: TextAlign.right)),
          Container(width: wAmt, padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            child: Text(fmt.format(totalCredit),
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.red[800]),
              textAlign: TextAlign.right)),
        ]);

        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            controller: _glHeaderHScroll,
            physics: const NeverScrollableScrollPhysics(),
            child: headerRow),
          const Divider(height: 1, thickness: 1),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 340),
            child: SingleChildScrollView(
              scrollDirection: Axis.vertical,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                controller: _glBodyHScroll,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start,
                  children: _glEditRows.asMap().entries.map((e) => buildRow(e.key, e.value)).toList())))),
          const Divider(height: 1, thickness: 1),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            controller: _glFooterHScroll,
            physics: const NeverScrollableScrollPhysics(),
            child: totalsRow),
        ]);
      });
    }

    // หัวการ์ดแบบเดียวกับการ์ดอื่น (16 ตัวหนา + ชิปสมดุล + ปุ่มย่อ/ขยาย)
    final posted = _status == 'Posted';
    return _card(
      posted ? (isEnglish ? 'GL Entries (Posted)' : 'รายการบัญชี (Posted)') : (isEnglish ? 'GL Preview (Draft)' : 'ตัวอย่างรายการบัญชี (Draft)'),
      chips: [
        if (!_glLoading && _glEditRows.isNotEmpty) ...[
          isBalanced
              ? _chip(isEnglish ? 'Balanced' : 'สมดุล', const Color(0xFF1E6B3A), const Color(0xFFE6F4EA))
              : _chip(isEnglish ? 'Unbalanced' : 'ไม่สมดุล', const Color(0xFFB71C1C), const Color(0xFFFDECEA)),
          Text('Dr ${fmt.format(totalDebit)} · Cr ${fmt.format(totalCredit)}', style: _numStyle.copyWith(fontSize: 12, color: _ink2)),
        ],
      ],
      actions: [
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
              visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 10), foregroundColor: Colors.blueGrey.shade800),
          icon: Icon(_glSectionExpanded ? Icons.expand_less : Icons.expand_more, size: 18),
          label: Text(_glSectionExpanded ? (isEnglish ? 'Collapse' : 'ย่อ') : (isEnglish ? 'Expand' : 'ขยาย'), style: const TextStyle(fontSize: 12)),
          onPressed: () => setState(() => _glSectionExpanded = !_glSectionExpanded),
        ),
      ],
      [
        if (_glSectionExpanded) ...[
          tableContent,
          if (_status != 'Posted' && !_glLoading && _glEditRows.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(isEnglish ? '* Accounts come from the document type\'s GL account setup; the account and dimensions of each item line can be chosen on the line (blank line dimensions use the header) — the entry is recalculated on Post' : '* รหัสบัญชีกำหนดจากการตั้งค่ารหัสบัญชีของประเภทเอกสาร ส่วนบัญชีและมิติของแต่ละบรรทัดรายการเลือกได้ที่บรรทัด (มิติที่ว่างใช้ตามหัวเอกสาร) — ระบบคำนวณรายการบัญชีใหม่ตอน Post',
                  style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: Colors.blueGrey.shade600)),
            ),
        ],
      ],
    );
  }

  // ── GL Entry dialog ───────────────────────────────────────────────────────

  Future<void> _showGlEntryDialog() async {
    final isEnglish = _isEnglish;
    final isPosted = _status == 'Posted';

    if (isPosted && _glEntryId != null) {
      // Show loading, then fetch real GL
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => const Center(child: CircularProgressIndicator()),
      );
      try {
        final result = await _glEntryService.fetchEntryDetail(_glEntryId!);
        if (!mounted) return;
        Navigator.of(context).pop();
        final header = result['header'] as GlEntryHeader;
        final details = result['details'] as List<GlEntryDetail>;
        _showGlDialog(
          title: isEnglish ? 'GL Entry — Actual Posted Entries' : 'GL Entry — รายการลงบัญชีจริง',
          statusLabel: 'Posted',
          statusColor: ScreenTheme.of(context).ink,
          glDocNo: header.docNo,
          refDocNo: header.refDocNo?.isNotEmpty == true ? header.refDocNo! : _docNo,
          docDate: header.docDate,
          description: header.description,
          lines: details.map((d) => _GlLine(d.accountCode, isEnglish && d.accountNameEng.isNotEmpty ? d.accountNameEng : d.accountName, d.description, d.debitLc, d.creditLc, d.debitFc, d.creditFc)).toList(),
          currencyCode: _selectedCurrency?.currencyCode ?? '',
        );
      } catch (e) {
        if (!mounted) return;
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(isEnglish ? 'Failed to load GL: $e' : 'โหลด GL ล้มเหลว: $e')));
      }
    } else {
      // Draft preview: same computation used by the always-visible inline GL section (_rebuildGlRows),
      // so both stay in sync — no separate async fetch needed anymore.
      _showGlDialog(
        title: isEnglish ? 'GL Entry Preview (Draft)' : 'ตัวอย่าง GL Entry (Draft)',
        statusLabel: 'Draft Preview',
        statusColor: Colors.orange[700]!,
        glDocNo: '—',
        refDocNo: _docNo,
        docDate: _docDate,
        description: _descCtrl.text,
        lines: _computeGlPreview(),
        currencyCode: _selectedCurrency?.currencyCode ?? '',
      );
    }
  }

  void _showGlDialog({
    required String title,
    required String statusLabel,
    required Color statusColor,
    required String glDocNo,
    required String refDocNo,
    required DateTime docDate,
    required String description,
    required List<_GlLine> lines,
    String currencyCode = '',
  }) {
    final isEnglish = _isEnglish;
    final fmt = NumberFormat('#,##0.00');
    final dateFmt = DateFormat('dd/MM/yyyy');
    final totalDebit   = lines.fold(0.0, (s, l) => s + l.debit);
    final totalCredit  = lines.fold(0.0, (s, l) => s + l.credit);
    final isBalanced   = (totalDebit - totalCredit).abs() < 0.005;
    final hasFc        = lines.any((l) => l.debitFc > 0 || l.creditFc > 0);
    final totalDebitFc  = hasFc ? lines.fold(0.0, (s, l) => s + l.debitFc)  : 0.0;
    final totalCreditFc = hasFc ? lines.fold(0.0, (s, l) => s + l.creditFc) : 0.0;
    final fcLabel = currencyCode.isNotEmpty ? currencyCode : 'FC';
    final lcLabel = _currencies.cast<Currency?>()
        .firstWhere((c) => c!.baseCurrencyFlag, orElse: () => null)?.currencyCode ?? CurrencyService.baseCode;

    Widget cell(String text, {TextAlign align = TextAlign.left, bool bold = false, Color? color}) =>
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Text(text,
              style: TextStyle(fontSize: 12, fontWeight: bold ? FontWeight.bold : FontWeight.normal, color: color),
              textAlign: align),
        );

    TableRow headerRow = hasFc
        ? TableRow(
            decoration: BoxDecoration(color: Colors.grey[200]),
            children: [
              cell('#',                   bold: true, align: TextAlign.center),
              cell(isEnglish ? 'Account Code' : 'รหัสบัญชี',            bold: true),
              cell(isEnglish ? 'Account Name' : 'ชื่อบัญชี',             bold: true),
              cell(isEnglish ? 'Description' : 'รายละเอียด',            bold: true),
              cell('${isEnglish ? 'Debit' : 'เดบิต'} ($fcLabel)',      bold: true, align: TextAlign.right),
              cell('${isEnglish ? 'Credit' : 'เครดิต'} ($fcLabel)',     bold: true, align: TextAlign.right),
              cell('${isEnglish ? 'Debit' : 'เดบิต'} ($lcLabel)',      bold: true, align: TextAlign.right),
              cell('${isEnglish ? 'Credit' : 'เครดิต'} ($lcLabel)',     bold: true, align: TextAlign.right),
            ],
          )
        : TableRow(
            decoration: BoxDecoration(color: Colors.grey[200]),
            children: [
              cell('#',        bold: true, align: TextAlign.center),
              cell(isEnglish ? 'Account Code' : 'รหัสบัญชี', bold: true),
              cell(isEnglish ? 'Account Name' : 'ชื่อบัญชี',  bold: true),
              cell(isEnglish ? 'Description' : 'รายละเอียด', bold: true),
              cell(isEnglish ? 'Debit' : 'เดบิต',     bold: true, align: TextAlign.right),
              cell(isEnglish ? 'Credit' : 'เครดิต',    bold: true, align: TextAlign.right),
            ],
          );

    List<TableRow> dataRows = lines.asMap().entries.map((e) {
      final i = e.key;
      final l = e.value;
      final bg = i.isOdd ? Colors.grey[50] : Colors.white;
      return hasFc
          ? TableRow(decoration: BoxDecoration(color: bg), children: [
              cell('${i + 1}', align: TextAlign.center),
              cell(l.accountCode),
              cell(l.accountName),
              cell(l.description),
              cell(l.debitFc  > 0 ? fmt.format(l.debitFc)  : '', align: TextAlign.right, color: Colors.blue[700]),
              cell(l.creditFc > 0 ? fmt.format(l.creditFc) : '', align: TextAlign.right, color: Colors.red[700]),
              cell(l.debit  > 0 ? fmt.format(l.debit)  : '', align: TextAlign.right, color: Colors.blue[800]),
              cell(l.credit > 0 ? fmt.format(l.credit) : '', align: TextAlign.right, color: Colors.red[800]),
            ])
          : TableRow(decoration: BoxDecoration(color: bg), children: [
              cell('${i + 1}', align: TextAlign.center),
              cell(l.accountCode),
              cell(l.accountName),
              cell(l.description),
              cell(l.debit  > 0 ? fmt.format(l.debit)  : '', align: TextAlign.right, color: Colors.blue[700]),
              cell(l.credit > 0 ? fmt.format(l.credit) : '', align: TextAlign.right, color: Colors.red[700]),
            ]);
    }).toList();

    TableRow totalsRow = hasFc
        ? TableRow(decoration: BoxDecoration(color: Colors.grey[100]), children: [
            cell(''), cell(''), cell(''),
            cell(isEnglish ? 'Total' : 'รวม', bold: true, align: TextAlign.right),
            cell(fmt.format(totalDebitFc),  bold: true, align: TextAlign.right, color: Colors.blue[700]),
            cell(fmt.format(totalCreditFc), bold: true, align: TextAlign.right, color: Colors.red[700]),
            cell(fmt.format(totalDebit),    bold: true, align: TextAlign.right, color: Colors.blue[800]),
            cell(fmt.format(totalCredit),   bold: true, align: TextAlign.right, color: Colors.red[800]),
          ])
        : TableRow(decoration: BoxDecoration(color: Colors.grey[100]), children: [
            cell(''), cell(''), cell(''),
            cell(isEnglish ? 'Total' : 'รวม', bold: true, align: TextAlign.right),
            cell(fmt.format(totalDebit),  bold: true, align: TextAlign.right, color: Colors.blue[800]),
            cell(fmt.format(totalCredit), bold: true, align: TextAlign.right, color: Colors.red[800]),
          ]);

    showDialog(
      context: context,
      builder: (_) => Dialog(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: hasFc ? 1100 : 900, maxHeight: 720),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              // ── Title row ──
              Row(children: [
                Icon(Icons.account_balance_outlined, color: Colors.indigo[700], size: 20),
                const SizedBox(width: 8),
                Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                const Spacer(),
                if (hasFc) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(color: Colors.indigo[50], borderRadius: BorderRadius.circular(8)),
                    child: Text('${isEnglish ? 'Currency' : 'สกุลเงิน'}: $fcLabel', style: TextStyle(fontSize: 11, color: Colors.indigo[700], fontWeight: FontWeight.w600)),
                  ),
                  const SizedBox(width: 8),
                ],
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: statusColor.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: statusColor),
                  ),
                  child: Text(statusLabel, style: TextStyle(color: statusColor, fontWeight: FontWeight.bold, fontSize: 12)),
                ),
              ]),
              const Divider(height: 20),
              // ── Header info chips ──
              Wrap(spacing: 24, runSpacing: 6, children: [
                _glInfoChip('GL Doc', glDocNo),
                _glInfoChip('AR Doc', refDocNo),
                _glInfoChip(isEnglish ? 'Date' : 'วันที่', dateFmt.format(docDate)),
                if (description.isNotEmpty) _glInfoChip(isEnglish ? 'Description' : 'คำอธิบาย', description),
              ]),
              const SizedBox(height: 16),
              // ── Table ──
              Expanded(
                child: SingleChildScrollView(
                  child: Table(
                    columnWidths: hasFc
                        ? const {
                            0: FixedColumnWidth(36),
                            1: FixedColumnWidth(90),
                            2: FlexColumnWidth(1.8),
                            3: FlexColumnWidth(2.0),
                            4: FixedColumnWidth(100),
                            5: FixedColumnWidth(100),
                            6: FixedColumnWidth(100),
                            7: FixedColumnWidth(100),
                          }
                        : const {
                            0: FixedColumnWidth(36),
                            1: FixedColumnWidth(100),
                            2: FlexColumnWidth(2.0),
                            3: FlexColumnWidth(2.5),
                            4: FixedColumnWidth(115),
                            5: FixedColumnWidth(115),
                          },
                    border: TableBorder.all(color: Colors.grey[300]!, width: 0.5),
                    children: [headerRow, ...dataRows, totalsRow],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              // ── Balance status + close ──
              Row(children: [
                Icon(
                  isBalanced ? Icons.check_circle_outline : Icons.warning_amber_outlined,
                  color: isBalanced ? Colors.teal : Colors.orange,
                  size: 18,
                ),
                const SizedBox(width: 6),
                Text(
                  isBalanced
                      ? (isEnglish ? 'Balanced' : 'บาลานซ์ถูกต้อง (Balanced)')
                      : '${isEnglish ? 'Unbalanced — difference' : 'ไม่บาลานซ์ — ส่วนต่าง'} ${fmt.format((totalDebit - totalCredit).abs())} $lcLabel',
                  style: TextStyle(
                    color: isBalanced ? Colors.teal : Colors.orange,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
                const Spacer(),
                TextButton(onPressed: () => Navigator.pop(context), child: Text(isEnglish ? 'Close' : 'ปิด')),
              ]),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _glInfoChip(String label, String value) => Row(mainAxisSize: MainAxisSize.min, children: [
    Text('$label: ', style: TextStyle(fontSize: 12, color: Colors.grey[600])),
    Text(value, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
  ]);

  // ── Client-side GL preview for Draft ──────────────────────────────────────

  // VAT ที่ต้อง reverse จากมัดจำเดิม ตามสัดส่วนของยอดที่คืนต่อยอดมัดจำเต็มใบ
  // VAT รอตัดของใบมัดจำ (pendFc) กลับรายการที่บัญชี VAT รอตัด ไม่ใช่ภาษีขาย (เหมือน backend)
  ({double vatLc, double vatFc, double pendFc}) _advanceRefundVatTotals() {
    double vatLc = 0, vatFc = 0, pendFc = 0;
    for (final row in _advanceRefundRows) {
      final adv = _openAdvancesForRefund.where((a) => a.id == row.appliedToId).firstOrNull;
      if (adv == null || adv.totalAmountFc == 0) continue;
      final ratio = row.appliedAmountLc / adv.totalAmountFc;
      vatFc += (adv.vatAmountFc - adv.deferredVatAmountFc) * ratio;
      vatLc += (adv.vatAmountLc - adv.deferredVatAmountLc) * ratio;
      pendFc += adv.deferredVatAmountFc * ratio;
    }
    return (vatLc: vatLc, vatFc: vatFc, pendFc: pendFc);
  }

  // มัดจำที่ตัด/หัก แยกเป็น ส่วนก่อน VAT / VAT ที่ออกแล้ว / VAT รอตัด ตามสัดส่วนของใบมัดจำ (เหมือน backend depositParts)
  ({double net, double vat, double pend}) _depositSplit(int appliedToId, double amount) {
    final dep = _openAdvances.where((d) => d.id == appliedToId).firstOrNull;
    if (dep == null || dep.totalAmountLc == 0) return (net: amount, vat: 0, pend: 0);
    final vat = amount * (dep.vatAmountLc - dep.deferredVatAmountLc) / dep.totalAmountLc;
    final pend = amount * dep.deferredVatAmountLc / dep.totalAmountLc;
    return (net: amount - vat - pend, vat: vat, pend: pend);
  }

  // VAT รอตัดบัญชีที่ต้องรับรู้ ตามสัดส่วนที่ชำระจริงของแต่ละใบที่ apply (เหมือน backend postGlEntry)
  double _receiptDeferredVatLc() {
    double total = 0;
    for (final a in _applyRows) {
      final inv = _openInvoices.where((x) => x.id == a.appliedToId).firstOrNull;
      if (inv == null || inv.totalAmountFc == 0 || inv.deferredVatAmountLc == 0) continue;
      final ratio = a.appliedAmountLc / inv.totalAmountFc;
      total += inv.deferredVatAmountLc * ratio;
    }
    return total;
  }

  List<_GlLine> _computeGlPreview() {
    final isEnglish = _isEnglish;
    final lines = <_GlLine>[];
    final lc = _exchangeRate;
    final isFcDoc = _selectedCurrency?.baseCurrencyFlag == false;
    final setup = _docSetup;
    final sysType = int.tryParse(_selectedDocType?.sysDocType ?? '');
    final cashFallback = isEnglish ? 'Cash' : 'เงินสด';
    final advanceFallback = isEnglish ? 'Advance' : 'เงินมัดจำ';

    if (setup == null) {
      if (_totalAmountFc == 0 && _detailRows.isEmpty && _applyRows.isEmpty && _advanceRefundRows.isEmpty) return lines;
      final arLabel = isEnglish ? 'Accounts Receivable' : 'ลูกหนี้การค้า';
      final notSetupArLabel = isEnglish ? '!AR account not configured' : '!ยังไม่ตั้งค่าบัญชีลูกหนี้';
      final notSetupRevLabel = isEnglish ? '!Revenue account not configured' : '!ยังไม่ตั้งค่าบัญชีรายได้';
      final notSetupLabel = isEnglish ? 'Not configured' : 'ยังไม่ตั้งค่าบัญชี';
      final revenueDefaultDesc = isEnglish ? 'Revenue' : 'รายได้';
      final notSetupVatLabel = isEnglish ? '!VAT account not configured' : '!ยังไม่ตั้งค่าบัญชี VAT';
      final vatDesc = isEnglish ? 'VAT' : 'ภาษีมูลค่าเพิ่ม';
      final notSetupCashLabel = isEnglish ? '!Cash account not configured' : '!ยังไม่ตั้งค่าบัญชีเงินสด';
      final cashBankLabel = isEnglish ? 'Cash/Bank' : 'เงินสด/ธนาคาร';
      final advanceReceivedDesc = isEnglish ? 'Advance Received' : 'รับมัดจำ';
      final notSetupAdvanceLabel = isEnglish ? '!Advance account not configured' : '!ยังไม่ตั้งค่าบัญชีมัดจำ';
      final advanceReceivedLabel = isEnglish ? 'Advance Received' : 'มัดจำรับ';
      final advanceRefundDesc = isEnglish ? 'Advance Refund' : 'คืนมัดจำ';
      final payAdvanceRefundDesc = isEnglish ? 'Pay Advance Refund' : 'จ่ายคืนเงินมัดจำ';
      final receivePaymentDesc = isEnglish ? 'Receive Payment' : 'รับชำระ';
      final settleDebtDesc = isEnglish ? 'Settle Debt' : 'ชำระหนี้';
      if (sysType == arDocTypeInvoice || sysType == arDocTypeDebitNote || sysType == arDocTypeDebitNoteWithBill) {
        lines.add(_GlLine(notSetupArLabel, arLabel, arLabel, (_totalAmountFc - _invAdvanceTotal) * lc, 0, isFcDoc ? _totalAmountFc - _invAdvanceTotal : 0, 0));
        for (final r in _detailRows) {
          final amt = _amt(r);
          final afterDisc = amt.net;
          final vat = amt.vat;
          final desc     = r.itemNameCtrl.text.isNotEmpty ? r.itemNameCtrl.text : revenueDefaultDesc;
          lines.add(_GlLine(notSetupRevLabel, notSetupLabel, desc, 0, afterDisc * lc, 0, isFcDoc ? afterDisc : 0));
          if (vat > 0) lines.add(_GlLine(notSetupVatLabel, 'VAT Output', vatDesc, 0, vat * lc, 0, isFcDoc ? vat : 0));
        }
      } else if (sysType == arDocTypeCreditNote) {
        lines.add(_GlLine(notSetupArLabel, arLabel, arLabel, 0, _totalAmountFc * lc, 0, isFcDoc ? _totalAmountFc : 0));
        for (final r in _detailRows) {
          final amt = _amt(r);
          final afterDisc = amt.net;
          final vat = amt.vat;
          final desc     = r.itemNameCtrl.text.isNotEmpty ? r.itemNameCtrl.text : revenueDefaultDesc;
          lines.add(_GlLine(notSetupRevLabel, notSetupLabel, desc, afterDisc * lc, 0, isFcDoc ? afterDisc : 0, 0));
          if (vat > 0) lines.add(_GlLine(notSetupVatLabel, 'VAT Output', vatDesc, vat * lc, 0, isFcDoc ? vat : 0, 0));
        }
      } else if (sysType == arDocTypeCreditNoteWithBill) {
        for (final a in _applyRows) {
          lines.add(_GlLine(notSetupRevLabel, notSetupLabel, '${isEnglish ? 'Credit Note' : 'ลดหนี้'} ${a.appliedToDocNo}', a.appliedAmountLc * lc, 0, isFcDoc ? a.appliedAmountLc : 0, 0));
        }
        lines.add(_GlLine(notSetupArLabel, arLabel, arLabel, 0, _totalAmountFc * lc, 0, isFcDoc ? _totalAmountFc : 0));
      } else if (sysType == arDocTypeAdvanceReceipt) {
        lines.add(_GlLine(notSetupCashLabel, cashBankLabel, advanceReceivedDesc, _totalAmountFc * lc, 0, isFcDoc ? _totalAmountFc : 0, 0));
        lines.add(_GlLine(notSetupAdvanceLabel, advanceReceivedLabel, advanceReceivedLabel, 0, _beforeVatFc * lc, 0, isFcDoc ? _beforeVatFc : 0));
        if (_vatAmountFc > 0) {
          lines.add(_GlLine(notSetupVatLabel, 'VAT Output', vatDesc, 0, _vatAmountFc * lc, 0, isFcDoc ? _vatAmountFc : 0));
        }
      } else if (sysType == arDocTypeAdvanceRefund) {
        final refundVat = _advanceRefundVatTotals();
        final advanceNetFc = _totalAmountFc - refundVat.vatFc;
        lines.add(_GlLine(notSetupAdvanceLabel, advanceReceivedLabel, advanceRefundDesc, advanceNetFc * lc, 0, isFcDoc ? advanceNetFc : 0, 0));
        if (refundVat.vatFc > 0) {
          lines.add(_GlLine(notSetupVatLabel, 'VAT Output', vatDesc, refundVat.vatFc * lc, 0, isFcDoc ? refundVat.vatFc : 0, 0));
        }
        lines.add(_GlLine(notSetupCashLabel, cashBankLabel, payAdvanceRefundDesc, 0, _totalAmountFc * lc, 0, isFcDoc ? _totalAmountFc : 0));
      } else if (sysType == arDocTypeReceipt) {
        for (final a in _applyRows) {
          lines.add(_GlLine(notSetupCashLabel, cashBankLabel, '$receivePaymentDesc ${a.appliedToDocNo}', a.appliedAmountLc * lc, 0, isFcDoc ? a.appliedAmountLc : 0, 0));
        }
        if (lines.isNotEmpty) {
          lines.add(_GlLine(notSetupArLabel, arLabel, settleDebtDesc, 0, _totalAmountFc * lc, 0, isFcDoc ? _totalAmountFc : 0));
        }
      }
      return lines;
    }


    // Lookup account code/name from _accounts list, falling back to setup fields
    String acctCode(int? id, String? fallback) {
      if (id != null) {
        try { return _accounts.firstWhere((a) => a.id == id).accountCode; } catch (_) {}
      }
      return fallback ?? '—';
    }
    String acctName(int? id, String? fallback) {
      if (id != null) {
        try {
          final acc = _accounts.firstWhere((a) => a.id == id);
          return _isEnglish && acc.accountNameEng.isNotEmpty ? acc.accountNameEng : acc.accountNameThai;
        } catch (_) {}
      }
      return fallback ?? '';
    }

    final arDesc = isEnglish ? 'Accounts Receivable' : 'ลูกหนี้การค้า';
    final revenueDefaultDesc = isEnglish ? 'Revenue' : 'รายได้';
    final notSetupDiscountLabel = isEnglish ? '!Discount account not configured' : '!ยังไม่ตั้งค่าบัญชีส่วนลด';
    final discountPaidLabel = isEnglish ? 'Discount Paid' : 'ส่วนลดจ่าย';
    final notSetupVatPendingLabel = isEnglish ? '!Deferred VAT not configured' : '!ยังไม่ตั้งค่า VAT รอตัด';
    final deferredVatLabel = isEnglish ? 'Deferred VAT' : 'VAT รอตัดบัญชี';
    // บัญชี VAT รอตัดที่ใบมัดจำลงไว้ (ตั้งที่ประเภทเอกสารรับมัดจำ — ไม่ใช่ประเภทเอกสารนี้)
    final depositPendingVatLabel = isEnglish ? 'Deferred VAT (per deposit document type)' : 'VAT รอตัด (ตามประเภทเอกสารรับมัดจำ)';
    final notSetupVatLabel2 = isEnglish ? '!VAT account not configured' : '!ยังไม่ตั้งค่าบัญชี VAT';
    final vatDesc2 = isEnglish ? 'VAT' : 'ภาษีมูลค่าเพิ่ม';
    final creditNoteDesc = isEnglish ? 'Credit Note' : 'ลดหนี้';
    final advanceReceivedDesc2 = isEnglish ? 'Advance Received' : 'รับมัดจำ';
    final advanceReceivedLabel2 = isEnglish ? 'Advance Received' : 'มัดจำรับ';
    final advanceRefundDesc2 = isEnglish ? 'Advance Refund' : 'คืนมัดจำ';
    final payAdvanceRefundDesc2 = isEnglish ? 'Pay Advance Refund' : 'จ่ายคืนเงินมัดจำ';
    final receivePaymentDesc2 = isEnglish ? 'Receive Payment' : 'รับชำระ';
    final advanceDeductDesc = isEnglish ? 'Advance Deducted' : 'ตัดมัดจำ';
    final settleDebtDesc2 = isEnglish ? 'Settle Debt' : 'ชำระหนี้';
    final fxGainName = isEnglish ? 'Exchange Gain' : 'กำไรอัตราแลกเปลี่ยน';
    final fxGainDesc = isEnglish ? 'Exchange Gain' : 'กำไรจากอัตราแลกเปลี่ยน';
    final fxLossName = isEnglish ? 'Exchange Loss' : 'ขาดทุนอัตราแลกเปลี่ยน';
    final fxLossDesc = isEnglish ? 'Exchange Loss' : 'ขาดทุนจากอัตราแลกเปลี่ยน';
    final deferredVatRecognizedName = isEnglish ? 'Deferred VAT' : 'VAT รอตัดบัญชี';
    final deferredVatRecognizeDesc = isEnglish ? 'Recognize Deferred VAT' : 'รับรู้ VAT รอตัดบัญชี';
    final deferredVatRecognizedDesc = isEnglish ? 'Deferred VAT Recognized' : 'VAT รอตัดบัญชีที่รับรู้';

    // AR account: customer → customer group → document type setup (เหมือน backend utils/arAccount.js)
    final arAccountId = _selectedCustomer?.arAccountId
        ?? _selectedCustomer?.groupArAccountId
        ?? setup.arAccountId;
    final arCode = _selectedCustomer?.arAccountCode
        ?? _selectedCustomer?.groupArAccountCode
        ?? setup.arAccountCode
        ?? acctCode(arAccountId, '—');
    final arName = acctName(arAccountId, _selectedCustomer?.arAccountNameThai
        ?? _selectedCustomer?.groupArAccountNameThai
        ?? setup.arAccountName
        ?? (isEnglish ? 'AR Account' : 'บัญชีลูกหนี้'));

    // Resolve payment GL account: วิธีชำระ (p.glAccountId) → บัญชีตามชนิดการชำระของประเภทเอกสาร → เงินสด (เหมือน backend)
    String paymentAcctCode(_PaymentRow p) {
      // บัญชีของวิธีชำระ (เก็บในแถวชำระ) มาก่อน เหมือน backend resolvePaymentGlAccount — บัญชีของประเภทเอกสารเป็นค่าสำรอง
      if (p.glAccountId != null && _accounts.any((a) => a.id == p.glAccountId)) return acctCode(p.glAccountId, null);
      final type = p.paymentMethodType;
      int? setupId;
      String? setupCode;
      switch (type) {
        case 'CHECK':            setupId = setup.checkAccountId;           setupCode = setup.checkAccountCode; break;
        case 'TRANSFER':         setupId = setup.transferAccountId;        setupCode = setup.transferAccountCode; break;
        case 'CREDIT_CARD':      setupId = setup.creditCardAccountId;      setupCode = setup.creditCardAccountCode; break;
        case 'DEBIT_CARD':       setupId = setup.debitCardAccountId;       setupCode = setup.debitCardAccountCode; break;
        case 'QR_CODE':          setupId = setup.qrCodeAccountId;          setupCode = setup.qrCodeAccountCode; break;
        case 'MOBILE_BANKING':   setupId = setup.mobileBankingAccountId;   setupCode = setup.mobileBankingAccountCode; break;
        case 'BILL_OF_EXCHANGE': setupId = setup.billOfExchangeAccountId;  setupCode = setup.billOfExchangeAccountCode; break;
        default: break; // CASH / OTHER → fall through to CM or cash default
      }
      if (setupCode != null) return setupCode;
      if (setupId != null) {
        final c = acctCode(setupId, setup.cashAccountCode);
        return c.isEmpty ? (setup.cashAccountCode ?? '—') : c;
      }
      return acctCode(p.glAccountId, setup.cashAccountCode ?? '—');
    }

    String paymentAcctName(_PaymentRow p) {
      // บัญชีของวิธีชำระ (เก็บในแถวชำระ) มาก่อน เหมือน backend resolvePaymentGlAccount — บัญชีของประเภทเอกสารเป็นค่าสำรอง
      if (p.glAccountId != null && _accounts.any((a) => a.id == p.glAccountId)) return acctName(p.glAccountId, null);
      final type = p.paymentMethodType;
      int? setupId;
      String? setupName;
      switch (type) {
        case 'CHECK':            setupId = setup.checkAccountId;           setupName = setup.checkAccountName; break;
        case 'TRANSFER':         setupId = setup.transferAccountId;        setupName = setup.transferAccountName; break;
        case 'CREDIT_CARD':      setupId = setup.creditCardAccountId;      setupName = setup.creditCardAccountName; break;
        case 'DEBIT_CARD':       setupId = setup.debitCardAccountId;       setupName = setup.debitCardAccountName; break;
        case 'QR_CODE':          setupId = setup.qrCodeAccountId;          setupName = setup.qrCodeAccountName; break;
        case 'MOBILE_BANKING':   setupId = setup.mobileBankingAccountId;   setupName = setup.mobileBankingAccountName; break;
        case 'BILL_OF_EXCHANGE': setupId = setup.billOfExchangeAccountId;  setupName = setup.billOfExchangeAccountName; break;
        default: break;
      }
      if (setupId != null) {
        final n = acctName(setupId, setupName);
        return n.isEmpty ? (setup.cashAccountName ?? cashFallback) : n;
      }
      if (setupName != null && setupName.isNotEmpty) return setupName;
      return acctName(p.glAccountId, setup.cashAccountName ?? cashFallback);
    }

    // ── Invoice (10) / DN (30) / DN-with-bill (35) ────────────────────────
    if (sysType == arDocTypeInvoice || sysType == arDocTypeDebitNote || sysType == arDocTypeDebitNoteWithBill) {
      lines.add(_GlLine(arCode, arName, arDesc, (_totalAmountFc - _invAdvanceTotal) * lc, 0, isFcDoc ? _totalAmountFc - _invAdvanceTotal : 0, 0));
      for (final r in _detailRows) {
        final amt = _amt(r);
        final sub = amt.gross;
        final disc = amt.discount;
        final afterDisc = amt.net;
        final vat = amt.vat;
        final revCode  = acctCode(r.revenueAccountId, setup.revenueAccountCode);
        final revName  = acctName(r.revenueAccountId, setup.revenueAccountName);
        final desc     = r.itemNameCtrl.text.isNotEmpty ? r.itemNameCtrl.text : (r.descCtrl.text.isNotEmpty ? r.descCtrl.text : revenueDefaultDesc);
        final revenueFallback = isEnglish ? 'Revenue' : 'รายได้';
        final dims = effectiveLineDims(r.dims, _dimSelections);
        if (setup.discountAccountId != null && disc > 0) {
          lines.add(_GlLine(revCode, revName.isEmpty ? revenueFallback : revName, desc, 0, sub * lc, 0, isFcDoc ? sub : 0, dims));
          final discCode = setup.discountAccountCode ?? acctCode(setup.discountAccountId, notSetupDiscountLabel);
          final discName = acctName(setup.discountAccountId, setup.discountAccountName ?? discountPaidLabel);
          lines.add(_GlLine(discCode, discName.isEmpty ? discountPaidLabel : discName, discountPaidLabel, disc * lc, 0, isFcDoc ? disc : 0, 0, dims));
        } else {
          lines.add(_GlLine(revCode, revName.isEmpty ? revenueFallback : revName, desc, 0, afterDisc * lc, 0, isFcDoc ? afterDisc : 0, dims));
        }
        if (vat > 0) {
          final vatOutputFallback = isEnglish ? 'VAT Output' : 'ภาษีขาย';
          String vatAcctCode, vatAcctName;
          if (r.isDeferredVat) {
            vatAcctCode = setup.vatPendingOutputAccountCode ?? notSetupVatPendingLabel;
            vatAcctName = acctName(setup.vatPendingOutputAccountId, setup.vatPendingOutputAccountName ?? deferredVatLabel);
          } else {
            final vr = _vatRates.cast<VatRate?>().firstWhere((v) => v?.vatCode == r.vatType, orElse: () => null);
            if (vr?.glAccountCode != null && vr!.glAccountCode!.isNotEmpty) {
              vatAcctCode = vr.glAccountCode!;
              vatAcctName = acctName(vr.glAccountId, vr.glAccountName ?? setup.vatOutputAccountName ?? vatOutputFallback);
            } else if (setup.vatOutputAccountCode != null && setup.vatOutputAccountCode!.isNotEmpty) {
              vatAcctCode = setup.vatOutputAccountCode!;
              vatAcctName = acctName(setup.vatOutputAccountId, setup.vatOutputAccountName ?? vatOutputFallback);
            } else {
              vatAcctCode = notSetupVatLabel2;
              vatAcctName = vatOutputFallback;
            }
          }
          lines.add(_GlLine(vatAcctCode, vatAcctName, vatDesc2, 0, vat * lc, 0, isFcDoc ? vat : 0));
        }
      }
      // หักเงินมัดจำตอนตั้งหนี้: Dr เงินมัดจำรับ (ส่วนก่อน VAT) + Dr ภาษีขาย (VAT ของมัดจำที่ออกไปแล้ว) แทนลูกหนี้ส่วนนั้น
      if (_invAdvanceTotal > 0) {
        final depLabel = isEnglish ? 'Deposit deducted' : 'หักเงินมัดจำ';
        for (final a in _advanceRows) {
          final split = _depositSplit(a.appliedToId, a.appliedAmountLc);
          final vatPart = split.vat;
          final netPart = split.net;
          lines.add(_GlLine(setup.advanceAccountCode ?? (isEnglish ? '!Advance account not configured' : '!ยังไม่ตั้งค่าบัญชีเงินมัดจำ'), setup.advanceAccountName ?? depLabel, '$depLabel ${a.appliedToDocNo}', netPart * lc, 0, isFcDoc ? netPart : 0, 0));
          if (vatPart > 0) {
            lines.add(_GlLine(setup.vatOutputAccountCode ?? notSetupVatLabel2, setup.vatOutputAccountName ?? 'VAT Output', '$depLabel ${a.appliedToDocNo}', vatPart * lc, 0, isFcDoc ? vatPart : 0, 0));
          }
          if (split.pend > 0) {
            lines.add(_GlLine('—', depositPendingVatLabel, '$depLabel ${a.appliedToDocNo}', split.pend * lc, 0, isFcDoc ? split.pend : 0, 0));
          }
        }
      }
    }
    // ── Credit Note (50) ──────────────────────────────────────────────────
    else if (sysType == arDocTypeCreditNote) {
      lines.add(_GlLine(arCode, arName, arDesc, 0, _totalAmountFc * lc, 0, isFcDoc ? _totalAmountFc : 0));
      for (final r in _detailRows) {
        final amt = _amt(r);
        final sub = amt.gross;
        final disc = amt.discount;
        final afterDisc = amt.net;
        final vat = amt.vat;
        final revCode  = acctCode(r.revenueAccountId, setup.revenueAccountCode);
        final revName  = acctName(r.revenueAccountId, setup.revenueAccountName);
        final desc     = r.itemNameCtrl.text.isNotEmpty ? r.itemNameCtrl.text : (r.descCtrl.text.isNotEmpty ? r.descCtrl.text : revenueDefaultDesc);
        final revenueFallback = isEnglish ? 'Revenue' : 'รายได้';
        final dims = effectiveLineDims(r.dims, _dimSelections);
        if (setup.discountAccountId != null && disc > 0) {
          lines.add(_GlLine(revCode, revName.isEmpty ? revenueFallback : revName, desc, sub * lc, 0, isFcDoc ? sub : 0, 0, dims));
          final discCode = setup.discountAccountCode ?? acctCode(setup.discountAccountId, notSetupDiscountLabel);
          final discName = acctName(setup.discountAccountId, setup.discountAccountName ?? discountPaidLabel);
          lines.add(_GlLine(discCode, discName.isEmpty ? discountPaidLabel : discName, discountPaidLabel, 0, disc * lc, 0, isFcDoc ? disc : 0, dims));
        } else {
          lines.add(_GlLine(revCode, revName.isEmpty ? revenueFallback : revName, desc, afterDisc * lc, 0, isFcDoc ? afterDisc : 0, 0, dims));
        }
        if (vat > 0) {
          final vatOutputFallback = isEnglish ? 'VAT Output' : 'ภาษีขาย';
          String vatAcctCode, vatAcctName;
          if (r.isDeferredVat) {
            vatAcctCode = setup.vatPendingOutputAccountCode ?? notSetupVatPendingLabel;
            vatAcctName = acctName(setup.vatPendingOutputAccountId, setup.vatPendingOutputAccountName ?? deferredVatLabel);
          } else {
            final vr = _vatRates.cast<VatRate?>().firstWhere((v) => v?.vatCode == r.vatType, orElse: () => null);
            if (vr?.glAccountCode != null && vr!.glAccountCode!.isNotEmpty) {
              vatAcctCode = vr.glAccountCode!;
              vatAcctName = acctName(vr.glAccountId, vr.glAccountName ?? setup.vatOutputAccountName ?? vatOutputFallback);
            } else if (setup.vatOutputAccountCode != null && setup.vatOutputAccountCode!.isNotEmpty) {
              vatAcctCode = setup.vatOutputAccountCode!;
              vatAcctName = acctName(setup.vatOutputAccountId, setup.vatOutputAccountName ?? vatOutputFallback);
            } else {
              vatAcctCode = notSetupVatLabel2;
              vatAcctName = vatOutputFallback;
            }
          }
          lines.add(_GlLine(vatAcctCode, vatAcctName, vatDesc2, vat * lc, 0, isFcDoc ? vat : 0, 0));
        }
      }
    }
    // ── CN-with-bill (55) ────────────────────────────────────────────────
    else if (sysType == arDocTypeCreditNoteWithBill) {
      final revCode = setup.revenueAccountCode ?? '—';
      final revName = acctName(setup.revenueAccountId, setup.revenueAccountName ?? (isEnglish ? 'Revenue' : 'รายได้'));
      for (final a in _applyRows) {
        lines.add(_GlLine(revCode, revName, '$creditNoteDesc ${a.appliedToDocNo}', a.appliedAmountLc * lc, 0, isFcDoc ? a.appliedAmountLc : 0, 0));
      }
      lines.add(_GlLine(arCode, arName, arDesc, 0, _totalAmountFc * lc, 0, isFcDoc ? _totalAmountFc : 0));
    }
    // ── Advance Receipt (60) ────────────────────────────────────────────
    else if (sysType == arDocTypeAdvanceReceipt) {
      if (_paymentRows.isEmpty) {
        lines.add(_GlLine(setup.cashAccountCode ?? '—', acctName(setup.cashAccountId, setup.cashAccountName ?? cashFallback), advanceReceivedDesc2, _totalAmountFc * lc, 0, isFcDoc ? _totalAmountFc : 0, 0));
      } else {
        for (final p in _paymentRows) {
          final amt = double.tryParse(p.amountCtrl.text) ?? 0;
          lines.add(_GlLine(
            paymentAcctCode(p),
            paymentAcctName(p).isEmpty ? cashFallback : paymentAcctName(p),
            p.paymentMethodName ?? advanceReceivedDesc2,
            amt * lc, 0, isFcDoc ? amt : 0, 0,
          ));
        }
      }
      lines.add(_GlLine(setup.advanceAccountCode ?? '—', acctName(setup.advanceAccountId, setup.advanceAccountName ?? advanceFallback), advanceReceivedLabel2, 0, _beforeVatFc * lc, 0, isFcDoc ? _beforeVatFc : 0));
      final pendVatFc = _detailRows.where((r) => r.isDeferredVat && r.vatType != 'NOVAT').fold(0.0, (s, r) => s + _amt(r).vat);
      final nowVatFc = _vatAmountFc - pendVatFc;
      if (nowVatFc > 0.005) {
        final vatOutputFallback2 = isEnglish ? 'VAT Output' : 'ภาษีขาย';
        final vatCode = setup.vatOutputAccountCode ?? notSetupVatLabel2;
        final vatName = acctName(setup.vatOutputAccountId, setup.vatOutputAccountName ?? vatOutputFallback2);
        lines.add(_GlLine(vatCode, vatName.isEmpty ? vatOutputFallback2 : vatName, vatDesc2, 0, nowVatFc * lc, 0, isFcDoc ? nowVatFc : 0));
      }
      if (pendVatFc > 0.005) {
        lines.add(_GlLine(setup.vatPendingOutputAccountCode ?? notSetupVatPendingLabel,
            acctName(setup.vatPendingOutputAccountId, setup.vatPendingOutputAccountName ?? deferredVatLabel), deferredVatLabel,
            0, pendVatFc * lc, 0, isFcDoc ? pendVatFc : 0));
      }
    }
    // ── Advance Refund (65) ──────────────────────────────────────────────
    else if (sysType == arDocTypeAdvanceRefund) {
      final refundVat = _advanceRefundVatTotals();
      final advanceNetFc = _totalAmountFc - refundVat.vatFc - refundVat.pendFc;
      lines.add(_GlLine(setup.advanceAccountCode ?? '—', acctName(setup.advanceAccountId, setup.advanceAccountName ?? advanceFallback), advanceRefundDesc2, advanceNetFc * lc, 0, isFcDoc ? advanceNetFc : 0, 0));
      if (refundVat.vatFc > 0) {
        final vatOutputFallback3 = isEnglish ? 'VAT Output' : 'ภาษีขาย';
        final vatCode = setup.vatOutputAccountCode ?? notSetupVatLabel2;
        final vatName = acctName(setup.vatOutputAccountId, setup.vatOutputAccountName ?? vatOutputFallback3);
        lines.add(_GlLine(vatCode, vatName.isEmpty ? vatOutputFallback3 : vatName, vatDesc2, refundVat.vatFc * lc, 0, isFcDoc ? refundVat.vatFc : 0, 0));
      }
      if (refundVat.pendFc > 0.005) {
        lines.add(_GlLine('—', depositPendingVatLabel, advanceRefundDesc2, refundVat.pendFc * lc, 0, isFcDoc ? refundVat.pendFc : 0, 0));
      }
      lines.add(_GlLine(setup.cashAccountCode ?? '—', acctName(setup.cashAccountId, setup.cashAccountName ?? cashFallback), payAdvanceRefundDesc2, 0, _totalAmountFc * lc, 0, isFcDoc ? _totalAmountFc : 0));
    }
    // ── Receipt (80) ────────────────────────────────────────────────────
    else if (sysType == arDocTypeReceipt) {
      final isFcReceipt = _selectedCurrency?.baseCurrencyFlag == false;
      final totalInvoiceApplied = _applyRows.fold(0.0, (s, a) => s + a.appliedAmountLc);
      final totalAdvanceDeducted = _advanceRows.fold(0.0, (s, a) => s + a.appliedAmountLc);
      final totalCashLc = _totalAmountFc * lc;

      // Build invoice rate map for FX calculation (keyed by invoice ID)
      final invRateMap = <int, double>{
        for (final inv in _openInvoices) if (inv.id != 0) inv.id: inv.exchangeRate,
      };

      // Compute AR credit at invoice exchange rate and receipt exchange rate (FC only)
      double totalInvAtInvRate = 0; // FC × invoiceRate → LC needed to zero-out AR
      double totalInvAtRecRate = 0; // FC × receiptRate → LC actually received
      if (isFcReceipt) {
        for (final a in _applyRows) {
          final invRate = invRateMap[a.appliedToId] ?? lc;
          totalInvAtInvRate += a.appliedAmountLc * invRate;
          totalInvAtRecRate += a.appliedAmountLc * lc;
        }
      }

      // DR: Cash/Bank per payment method (or single cash line)
      if (_paymentRows.isEmpty) {
        if (totalCashLc > 0.005) {
          lines.add(_GlLine(setup.cashAccountCode ?? '—', acctName(setup.cashAccountId, setup.cashAccountName ?? cashFallback), receivePaymentDesc2, totalCashLc, 0, isFcReceipt ? _totalAmountFc : 0, 0));
        }
      } else {
        for (final p in _paymentRows) {
          final amt = double.tryParse(p.amountCtrl.text) ?? 0;
          if (amt <= 0) continue;
          lines.add(_GlLine(
            paymentAcctCode(p),
            paymentAcctName(p).isEmpty ? cashFallback : paymentAcctName(p),
            p.paymentMethodName ?? receivePaymentDesc2,
            amt * lc, 0, isFcReceipt ? amt : 0, 0,
          ));
        }
      }

      // DR: เงินมัดจำรับ (ตัดมัดจำ)
      if (totalAdvanceDeducted > 0.005) {
        double net = 0, vat = 0, pend = 0;
        for (final a in _advanceRows) {
          final s = _depositSplit(a.appliedToId, a.appliedAmountLc);
          net += s.net; vat += s.vat; pend += s.pend;
        }
        lines.add(_GlLine(
          setup.advanceAccountCode ?? '—', acctName(setup.advanceAccountId, setup.advanceAccountName ?? advanceFallback),
          advanceDeductDesc, net * lc, 0, isFcReceipt ? net : 0, 0,
        ));
        if (vat > 0.005) {
          lines.add(_GlLine(setup.vatOutputAccountCode ?? notSetupVatLabel2, setup.vatOutputAccountName ?? 'VAT Output', advanceDeductDesc, vat * lc, 0, isFcReceipt ? vat : 0, 0));
        }
        if (pend > 0.005) {
          lines.add(_GlLine('—', depositPendingVatLabel, advanceDeductDesc, pend * lc, 0, isFcReceipt ? pend : 0, 0));
        }
      }

      // DR: ภาษีถูกหัก ณ ที่จ่าย
      final whtFc = _totalWht;
      if (whtFc > 0.005) {
        lines.add(_GlLine(
          setup.whtAccountCode ?? '—', acctName(setup.whtAccountId, setup.whtAccountName ?? (_isEnglish ? 'Withholding tax' : 'ภาษีถูกหัก ณ ที่จ่าย')),
          _isEnglish ? 'Withholding tax' : 'ภาษีถูกหัก ณ ที่จ่าย', whtFc * lc, 0, isFcReceipt ? whtFc : 0, 0,
        ));
      }

      // DR: ค่าธรรมเนียม/ส่วนขาดรับชำระ (C8)
      final feeFc = _feeFc;
      if (feeFc > 0.005) {
        lines.add(_GlLine(
          setup.receiptFeeAccountCode ?? (isEnglish ? '!Fee account not configured' : '!ยังไม่ตั้งบัญชีค่าธรรมเนียม'),
          acctName(setup.receiptFeeAccountId, setup.receiptFeeAccountName ?? (isEnglish ? 'Receipt fee' : 'ค่าธรรมเนียมรับชำระ')),
          isEnglish ? 'Fee / short payment' : 'ค่าธรรมเนียม/ส่วนขาด', feeFc * lc, 0, isFcReceipt ? feeFc : 0, 0,
        ));
      }

      // CR: ลูกหนี้การค้า — FC = applied FC, LC = at invoice rate
      // ล้างเข้าบัญชีลูกหนี้ที่ใบแจ้งหนี้/ใบลดหนี้แต่ละใบลงไว้ (เหมือน backend) ไม่มีใบอ้างอิงใช้บัญชีของใบรับชำระ
      final docArAccount = <int, int?>{
        for (final d in [..._openInvoices, ..._openCreditNotes]) d.id: d.arAccountId,
      };
      final arCredit = <int?, List<double>>{}; // accountId → [lc, fc]
      void addAr(int? acc, double lcAmt, double fcAmt) {
        final cur = arCredit.putIfAbsent(acc, () => [0, 0]);
        cur[0] += lcAmt;
        cur[1] += fcAmt;
      }
      final hasInvoiceApplied = isFcReceipt ? totalInvAtInvRate > 0 : totalInvoiceApplied > 0;
      if (hasInvoiceApplied) {
        for (final a in _applyRows) {
          final lcAmt = isFcReceipt ? a.appliedAmountLc * (invRateMap[a.appliedToId] ?? lc) : a.appliedAmountLc * lc;
          addAr(docArAccount[a.appliedToId] ?? arAccountId, lcAmt, isFcReceipt ? a.appliedAmountLc : 0);
        }
        for (final a in _cnRows) {
          final lcAmt = isFcReceipt ? a.appliedAmountLc * (invRateMap[a.appliedToId] ?? lc) : a.appliedAmountLc * lc;
          addAr(docArAccount[a.appliedToId] ?? arAccountId, -lcAmt, isFcReceipt ? -a.appliedAmountLc : 0);
        }
        // ยอดรับเกิน → เครดิตลูกค้าในบัญชีลูกหนี้ของใบนี้ (C9)
        if (_excessFc > 0.005) addAr(arAccountId, _excessFc * lc, isFcReceipt ? _excessFc : 0);
      } else {
        addAr(arAccountId, totalCashLc + whtFc * lc + feeFc * lc, 0);
      }
      arCredit.forEach((acc, v) {
        if (v[0].abs() <= 0.005) return;
        final code = acc == arAccountId ? arCode : acctCode(acc, '—');
        final name = acc == arAccountId ? arName : acctName(acc, arName);
        // ใบลดหนี้มากกว่าใบแจ้งหนี้ในบัญชีเดียวกัน → เดบิตบัญชีนั้น
        lines.add(v[0] > 0
            ? _GlLine(code, name, settleDebtDesc2, 0, v[0], 0, v[1])
            : _GlLine(code, name, settleDebtDesc2, -v[0], 0, -v[1], 0));
      });

      // FX Gain/Loss: difference between LC at receipt rate vs invoice rate (pure LC — no FC equivalent)
      if (isFcReceipt) {
        final fxNet = totalInvAtRecRate - totalInvAtInvRate;
        if (fxNet >= 0.005 && setup.fxGainAccountId != null) {
          lines.add(_GlLine(
            setup.fxGainAccountCode ?? acctCode(setup.fxGainAccountId, '—'),
            acctName(setup.fxGainAccountId, setup.fxGainAccountName ?? fxGainName),
            fxGainDesc,
            0, fxNet,
          ));
        } else if (fxNet <= -0.005 && setup.fxLossAccountId != null) {
          lines.add(_GlLine(
            setup.fxLossAccountCode ?? acctCode(setup.fxLossAccountId, '—'),
            acctName(setup.fxLossAccountId, setup.fxLossAccountName ?? fxLossName),
            fxLossDesc,
            fxNet.abs(), 0,
          ));
        }
      }

      // DR: ภาษีขายรอตัดบัญชี / CR: ภาษีขาย (รับรู้ VAT รอตัดบัญชีตามสัดส่วนที่ชำระ)
      final deferredVatLc = _receiptDeferredVatLc();
      if (deferredVatLc > 0.005 && setup.vatPendingOutputAccountId != null && setup.vatOutputAccountId != null) {
        lines.add(_GlLine(
          setup.vatPendingOutputAccountCode ?? acctCode(setup.vatPendingOutputAccountId, '—'),
          acctName(setup.vatPendingOutputAccountId, setup.vatPendingOutputAccountName ?? deferredVatRecognizedName),
          deferredVatRecognizeDesc, deferredVatLc, 0,
        ));
        lines.add(_GlLine(
          setup.vatOutputAccountCode ?? acctCode(setup.vatOutputAccountId, '—'),
          acctName(setup.vatOutputAccountId, setup.vatOutputAccountName ?? (isEnglish ? 'VAT Output' : 'ภาษีขาย')),
          deferredVatRecognizedDesc, 0, deferredVatLc,
        ));
      }
    }

    return lines;
  }
}

// ---- Helper: editable detail row state ----
class _DetailRow {
  final TextEditingController itemCodeCtrl;
  final TextEditingController itemNameCtrl;
  final TextEditingController descCtrl;
  final TextEditingController qtyCtrl;
  final TextEditingController priceCtrl;
  final TextEditingController discPctCtrl; // เอกสารขาย = ขั้นบันได "10+5+2"
  final TextEditingController lineDiscAmtCtrl; // เอกสารขาย: ส่วนลดเงินต่อทั้งรายการ
  final TextEditingController totalCtrl;
  String vatType;
  double vatRate;
  int? revenueAccountId;
  bool isDeferredVat;
  Map<int, int?> dims; // มิติของบรรทัด slot → value id (ว่าง = ใช้มิติหัวเอกสาร)
  // หน่วยของบรรทัด (บรรทัดที่สร้างจากเอกสาร IM) — แสดงอย่างเดียว ส่งรหัสกลับตอนบันทึกเพื่อไม่ให้หาย
  String? unitCode, unitNameTh, unitNameEn;

  _DetailRow({
    String? itemCode,
    String? itemName,
    String? desc,
    double qty = 1,
    double price = 0,
    double discPct = 0,
    String? discText,
    double lineDiscAmt = 0,
    this.vatType = '',
    this.vatRate = 0.0,
    this.revenueAccountId,
    this.isDeferredVat = false,
    double totalFc = 0,
    Map<int, int?>? dims,
    this.unitCode,
    this.unitNameTh,
    this.unitNameEn,
  })  : dims = dims ?? {},
        itemCodeCtrl = TextEditingController(text: itemCode ?? ''),
        itemNameCtrl = TextEditingController(text: itemName ?? ''),
        descCtrl = TextEditingController(text: desc ?? ''),
        qtyCtrl = TextEditingController(text: qty.toString()),
        priceCtrl = TextEditingController(text: price.toStringAsFixed(2)),
        discPctCtrl = TextEditingController(text: discText ?? discPct.toStringAsFixed(2)),
        lineDiscAmtCtrl = TextEditingController(text: lineDiscAmt != 0 ? lineDiscAmt.toStringAsFixed(2) : ''),
        totalCtrl = TextEditingController(text: totalFc.toStringAsFixed(2));

  factory _DetailRow.fromModel(ArTransactionDetail d) {
    return _DetailRow(
      itemCode: d.itemCode,
      itemName: d.itemName,
      desc: d.description,
      qty: d.quantity,
      price: d.unitPriceFc,
      discPct: d.discountPercent,
      discText: d.discountText,
      lineDiscAmt: d.lineDiscountAmount,
      vatType: d.vatType,
      vatRate: d.vatRate,
      revenueAccountId: d.revenueAccountId,
      isDeferredVat: d.isDeferredVat,
      totalFc: d.totalAmountFc,
      dims: {1: d.dim1Id, 2: d.dim2Id, 3: d.dim3Id, 4: d.dim4Id, 5: d.dim5Id},
      unitCode: d.unitCode,
      unitNameTh: d.unitNameTh,
      unitNameEn: d.unitNameEn,
    );
  }

  String unitLabel(bool isEnglish) {
    final n = isEnglish && (unitNameEn ?? '').isNotEmpty ? unitNameEn! : (unitNameTh ?? '');
    return n.isNotEmpty ? n : (unitCode ?? '');
  }

  void dispose() {
    itemCodeCtrl.dispose();
    itemNameCtrl.dispose();
    descCtrl.dispose();
    qtyCtrl.dispose();
    priceCtrl.dispose();
    discPctCtrl.dispose();
    lineDiscAmtCtrl.dispose();
    totalCtrl.dispose();
  }
}

// ---- Helper: apply row state ----
class _ApplyRow {
  final int appliedToId;
  final String appliedToDocNo;
  final DateTime? appliedToDocDate;
  final double appliedToTotal;
  final double? appliedToTotalFc;
  final double? appliedToExchangeRate;
  final DateTime? appliedToDueDate;
  final DateTime? appliedToExpectedPaymentDate;
  double appliedAmountLc;

  _ApplyRow({
    required this.appliedToId,
    required this.appliedToDocNo,
    this.appliedToDocDate,
    this.appliedToTotal = 0,
    this.appliedToTotalFc,
    this.appliedToExchangeRate,
    this.appliedToDueDate,
    this.appliedToExpectedPaymentDate,
    this.appliedAmountLc = 0,
  });
}

// ---- Helper: payment row state ----
class _WhtRow {
  CdWhtType? selectedWhtType;
  int id; // แถวที่บันทึกแล้ว (แก้เลขที่หนังสือรับรองหลังโพสต์)
  DateTime? certDate; // วันที่ในหนังสือรับรอง
  final TextEditingController baseCtrl;
  final TextEditingController whtCtrl;
  final TextEditingController certCtrl;
  final TextEditingController descCtrl;

  _WhtRow({this.selectedWhtType, double base = 0, double wht = 0, String? cert, String? desc, this.id = 0, this.certDate})
      : baseCtrl = TextEditingController(text: base > 0 ? base.toStringAsFixed(2) : ''),
        whtCtrl  = TextEditingController(text: wht > 0 ? wht.toStringAsFixed(2) : ''),
        certCtrl = TextEditingController(text: cert ?? ''),
        descCtrl = TextEditingController(text: desc ?? '');

  // เก็บเป็นบาท — แสดงเป็นสกุลเงินเอกสาร (÷ อัตราแลกเปลี่ยนของใบ)
  static _WhtRow fromModel(ArTransactionWht w, List<CdWhtType> types, double rate) => _WhtRow(
        selectedWhtType: w.whtTypeId == null ? null : types.cast<CdWhtType?>().firstWhere((t) => t!.id == w.whtTypeId, orElse: () => null),
        base: w.baseAmountLc / rate, wht: w.whtAmountLc / rate, cert: w.certificateNo, desc: w.description, id: w.id, certDate: w.certificateDate,
      );

  void dispose() {
    baseCtrl.dispose(); whtCtrl.dispose(); certCtrl.dispose(); descCtrl.dispose();
  }
}

class _PaymentRow {
  final int? paymentMethodId;
  final String? paymentMethodCode;
  final String? paymentMethodName;
  final String paymentMethodType;
  final int? cmBankAccountId;
  final int? glAccountId;
  // ── controllers (common) ──
  final TextEditingController amountCtrl;
  final TextEditingController refNoCtrl;
  final TextEditingController remarkCtrl;
  DateTime? paymentDate;
  // ── CHECK / TRANSFER / BILL_OF_EXCHANGE ──
  final TextEditingController drawerBankNameCtrl;
  final TextEditingController drawerBankBranchCtrl;
  final TextEditingController drawerAccountNoCtrl;
  // ── CREDIT_CARD / DEBIT_CARD ──
  String? cardType;
  final TextEditingController cardLast4Ctrl;
  final TextEditingController approvalCodeCtrl;
  final TextEditingController terminalIdCtrl;
  final TextEditingController batchNoCtrl;

  _PaymentRow({
    this.paymentMethodId,
    this.paymentMethodCode,
    this.paymentMethodName,
    this.paymentMethodType = 'CASH',
    this.cmBankAccountId,
    this.glAccountId,
    double amount = 0,
    String? refNo,
    String? remark,
    this.paymentDate,
    String? drawerBankName,
    String? drawerBankBranch,
    String? drawerAccountNo,
    this.cardType,
    String? cardLast4,
    String? approvalCode,
    String? terminalId,
    String? batchNo,
  })  : amountCtrl = TextEditingController(text: amount > 0 ? amount.toStringAsFixed(2) : ''),
        refNoCtrl = TextEditingController(text: refNo ?? ''),
        remarkCtrl = TextEditingController(text: remark ?? ''),
        drawerBankNameCtrl = TextEditingController(text: drawerBankName ?? ''),
        drawerBankBranchCtrl = TextEditingController(text: drawerBankBranch ?? ''),
        drawerAccountNoCtrl = TextEditingController(text: drawerAccountNo ?? ''),
        cardLast4Ctrl = TextEditingController(text: cardLast4 ?? ''),
        approvalCodeCtrl = TextEditingController(text: approvalCode ?? ''),
        terminalIdCtrl = TextEditingController(text: terminalId ?? ''),
        batchNoCtrl = TextEditingController(text: batchNo ?? '');

  factory _PaymentRow.fromModel(ArTransactionPayment p, [bool isFc = false]) {
    return _PaymentRow(
      paymentMethodId: p.paymentMethodId,
      paymentMethodCode: p.paymentMethodCode,
      paymentMethodName: p.paymentMethodName,
      paymentMethodType: p.paymentMethodType,
      cmBankAccountId: p.cmBankAccountId,
      glAccountId: p.glAccountId,
      amount: isFc && p.amountFc > 0 ? p.amountFc : p.amountLc,
      refNo: p.refNo,
      remark: p.remark,
      paymentDate: p.paymentDate,
      drawerBankName: p.drawerBankName,
      drawerBankBranch: p.drawerBankBranch,
      drawerAccountNo: p.drawerAccountNo,
      cardType: p.cardType,
      cardLast4: p.cardLast4,
      approvalCode: p.approvalCode,
      terminalId: p.terminalId,
      batchNo: p.batchNo,
    );
  }

  void dispose() {
    amountCtrl.dispose();
    refNoCtrl.dispose();
    remarkCtrl.dispose();
    drawerBankNameCtrl.dispose();
    drawerBankBranchCtrl.dispose();
    drawerAccountNoCtrl.dispose();
    cardLast4Ctrl.dispose();
    approvalCodeCtrl.dispose();
    terminalIdCtrl.dispose();
    batchNoCtrl.dispose();
  }
}

// ---- Helper: GL preview line ----
class _GlLine {
  final String accountCode;
  final String accountName;
  final String description;
  final double debit;    // LC amount
  final double credit;   // LC amount
  final double debitFc;  // FC amount (0 for base-currency docs)
  final double creditFc; // FC amount
  final Map<int, int?>? dims; // มิติของบรรทัด (null = มิติหัวเอกสาร)

  const _GlLine(this.accountCode, this.accountName, this.description, this.debit, this.credit, [this.debitFc = 0, this.creditFc = 0, this.dims]);
}

// ---- Helper: editable GL row for inline section ----
class _GlEditRow {
  String accountName;
  double debit;
  double credit;
  double debitFc;
  double creditFc;
  Map<int, int?> dimIds;
  Map<int, String?> dimCodes;
  Map<int, String?> dimNames;
  final TextEditingController acctCodeCtrl;
  final TextEditingController descCtrl;

  _GlEditRow({
    required String accountCode,
    required this.accountName,
    required String description,
    required this.debit,
    required this.credit,
    required this.debitFc,
    required this.creditFc,
    Map<int, int?>? dimIds,
    Map<int, String?>? dimCodes,
    Map<int, String?>? dimNames,
  })  : acctCodeCtrl = TextEditingController(text: accountCode),
        descCtrl = TextEditingController(text: description),
        dimIds = dimIds ?? {},
        dimCodes = dimCodes ?? {},
        dimNames = dimNames ?? {};

  factory _GlEditRow.fromLine(_GlLine l, {
    Map<int, int?>? dimIds,
    Map<int, String?>? dimCodes,
    Map<int, String?>? dimNames,
  }) =>
      _GlEditRow(
        accountCode: l.accountCode,
        accountName: l.accountName,
        description: l.description,
        debit: l.debit,
        credit: l.credit,
        debitFc: l.debitFc,
        creditFc: l.creditFc,
        dimIds: dimIds,
        dimCodes: dimCodes,
        dimNames: dimNames,
      );

  factory _GlEditRow.fromDetail(GlEntryDetail d) => _GlEditRow(
        accountCode: d.accountCode,
        accountName: d.accountName,
        description: d.description,
        debit: d.debitLc,
        credit: d.creditLc,
        debitFc: d.debitFc,
        creditFc: d.creditFc,
        dimIds:   {1: d.dim1Id,   2: d.dim2Id,   3: d.dim3Id,   4: d.dim4Id,   5: d.dim5Id},
        dimCodes: {1: d.dim1Code, 2: d.dim2Code, 3: d.dim3Code, 4: d.dim4Code, 5: d.dim5Code},
        dimNames: {1: d.dim1Name, 2: d.dim2Name, 3: d.dim3Name, 4: d.dim4Name, 5: d.dim5Name},
      );

  void dispose() {
    acctCodeCtrl.dispose();
    descCtrl.dispose();
  }
}

// ตารางกว้างเกินการ์ด → เลื่อนแนวนอน (ต้องมี controller ของตัวเอง ไม่งั้น Scrollbar ไปผูกกับ scroll แนวตั้งของหน้า แล้วลากไม่ได้)
class _HScrollBox extends StatefulWidget {
  final double width;
  final Widget child;
  const _HScrollBox({required this.width, required this.child});

  @override
  State<_HScrollBox> createState() => _HScrollBoxState();
}

class _HScrollBoxState extends State<_HScrollBox> {
  final ScrollController _ctrl = ScrollController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scrollbar(
        controller: _ctrl,
        thumbVisibility: true,
        child: SingleChildScrollView(
          controller: _ctrl,
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.only(bottom: 12),
          child: SizedBox(width: widget.width, child: widget.child),
        ),
      );
}

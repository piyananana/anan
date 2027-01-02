import 'package:flutter/material.dart';

import '../screens/sa_backup_screen.dart';
import '../screens/sa_company_profile_screen.dart';
import '../screens/sa_group_management_screen.dart';
import '../screens/sa_group_menu_management_screen.dart';
import '../screens/sa_group_user_management_screen.dart';
import '../screens/sa_menu_screen.dart';
import '../screens/sa_module_document_screen.dart';
import '../screens/sa_password_policy_screen.dart';
import '../screens/sa_login_branding_screen.dart';
import '../screens/sa_doc_number_branch_setup_screen.dart';
import '../screens/sa_doc_number_reset_screen.dart';
import '../screens/sa_module_approver_screen.dart';
import '../screens/sa_print_set_setting_screen.dart';
import '../screens/sa_user_document_screen.dart';
import '../screens/sa_user_menu_screen.dart';
import '../screens/sa_user_screen.dart';

import '../../cd/screens/cd_branch_screen.dart';
import '../../cd/screens/cd_business_type_screen.dart';
import '../../cd/screens/cd_currency_screen.dart';
import '../../cd/screens/cd_zipcode_screen.dart';
import '../../cd/screens/cd_vat_rate_screen.dart';
import '../../cd/screens/cd_bank_screen.dart';
import '../../cd/screens/cd_sales_territory_screen.dart';
import '../../cd/screens/cd_salesperson_screen.dart';
import '../../cd/screens/cd_wht_type_screen.dart';

import '../../gl/screens/gl_account_screen.dart';
import '../../gl/screens/gl_account_import_screen.dart';
import '../../gl/screens/gl_opening_balance_import_screen.dart';
import '../../gl/screens/gl_chart_of_accounts_report_screen.dart';
import '../../gl/screens/gl_financial_report_builder_screen.dart';
import '../../gl/screens/gl_entry_screen.dart';
import '../../gl/screens/gl_financial_report_screen.dart';
import '../../gl/screens/gl_general_ledger_report_screen.dart';
import '../../gl/screens/gl_period_screen.dart';
import '../../gl/screens/gl_trial_balance_report_screen.dart';
import '../../gl/screens/gl_balance_sheet_report_screen.dart';
import '../../gl/screens/gl_income_statement_report_screen.dart';
import '../../gl/screens/gl_daily_transaction_report_screen.dart';
import '../../gl/screens/gl_year_end_closing_screen.dart';
import '../../gl/screens/gl_year_end_closing_config_screen.dart';
import '../../gl/screens/gl_dimension_type_screen.dart';
import '../../gl/screens/gl_dimension_value_screen.dart';
import '../../gl/screens/gl_reset_screen.dart';

import '../../ar/screens/ar_customer_screen.dart';
import '../../ar/screens/ar_ap_netting_screen.dart';
import '../../ar/screens/ar_ap_netting_balance_report_screen.dart';
import '../../ar/screens/ar_customer_group_screen.dart';
import '../../ar/screens/ar_customer_import_screen.dart';
import '../../ar/screens/ar_customer_balance_import_screen.dart';
import '../../ar/screens/ar_customer_running_screen.dart';
import '../../ar/screens/ar_transaction_screen.dart';
import '../../ar/screens/ar_aging_report_screen.dart';
import '../../ar/screens/ar_due_report_screen.dart';
import '../../ar/screens/ar_movement_report_screen.dart';
import '../../ar/screens/ar_wht_report_screen.dart';
import '../../ar/screens/ar_billing_plan_report_screen.dart';
import '../../ar/screens/ar_bulk_billing_screen.dart';
import '../../ar/screens/ar_transaction_report_screen.dart';
import '../../ar/screens/ar_billing_status_report_screen.dart';
import '../../ar/screens/ar_receipt_payment_report_screen.dart';
import '../../ar/screens/ar_credit_limit_report_screen.dart';
import '../../ar/screens/ar_customer_report_screen.dart';
import '../../ar/screens/ar_fx_gain_loss_report_screen.dart';
import '../../vt/screens/vt_vat_report_screen.dart';
import '../../ar/screens/ar_collector_screen.dart';
import '../../ar/screens/ar_gl_account_setup_screen.dart';
import '../../ar/screens/ar_reset_screen.dart';
import '../../ar/screens/ar_year_end_setup_screen.dart';
import '../../ar/screens/ar_pre_close_check_screen.dart';
import '../../ar/screens/ar_fx_revaluation_screen.dart';
import '../../ar/screens/ar_allowance_run_screen.dart';

import '../../cm/screens/cm_bank_account_screen.dart';
import '../../cm/screens/cm_payment_method_screen.dart';
import '../../cm/screens/cm_checkbook_screen.dart';
import '../../cm/screens/cm_check_print_config_screen.dart';
import '../../cm/screens/cm_bank_statement_screen.dart';
import '../../cm/screens/cm_bank_reconcile_screen.dart';
import '../../cm/screens/cm_bank_fx_revaluation_screen.dart';
import '../../cm/screens/cm_cash_position_report_screen.dart';
import '../../cm/screens/cm_bank_transaction_report_screen.dart';
import '../../cm/screens/cm_check_report_screen.dart';
import '../../cm/screens/cm_transaction_screen.dart';
import '../../cm/screens/cm_transaction_gl_setup_screen.dart';
import '../../cm/screens/cm_pre_close_check_screen.dart';
import '../../cm/screens/cm_reset_screen.dart';
import '../../cm/screens/cm_bank_gl_reconcile_report_screen.dart';
import '../../cm/screens/cm_dashboard_screen.dart';
import '../../cm/screens/cm_year_end_screen.dart';
import '../../cm/screens/cm_check_print_screen.dart';
import '../../cm/screens/cm_bank_opening_balance_screen.dart';
import '../../cm/screens/cm_fx_gain_loss_report_screen.dart';
import '../../cm/screens/cm_cash_flow_statement_screen.dart';
import '../../cm/screens/cm_bank_file_export_screen.dart';
import '../../cm/screens/cm_bank_statement_import_screen.dart';
import '../../cm/screens/cm_post_dated_check_screen.dart';

import '../../im/screens/im_item_screen.dart';
import '../../im/screens/im_item_import_screen.dart';
import '../../im/screens/im_location_screen.dart';
import '../../im/screens/im_print_form_designer_screen.dart';
import '../../im/screens/im_print_form_print_screen.dart';
import '../../im/screens/im_location_import_screen.dart';
import '../../im/screens/im_master_import_screen.dart';
import '../../im/screens/im_item_category_screen.dart';
import '../../im/screens/im_item_running_screen.dart';
import '../../im/screens/im_uom_screen.dart';
import '../../im/screens/im_warehouse_screen.dart';
import '../../mo/screens/mo_bom_screen.dart';
import '../../mo/screens/mo_work_center_screen.dart';
import '../../mo/screens/mo_gl_account_setup_screen.dart';
import '../../mo/screens/mo_header_screen.dart';
import '../../mo/screens/mo_issue_screen.dart';
import '../../mo/screens/mo_receipt_screen.dart';
import '../../mo/screens/mo_operation_time_log_screen.dart';
import '../../mo/screens/mo_material_availability_screen.dart';
import '../../mo/screens/mo_explode_sub_assembly_screen.dart';
import '../../mo/screens/mo_status_report_screen.dart';
import '../../mo/screens/mo_cost_variance_report_screen.dart';
import '../../mo/screens/mo_wip_valuation_report_screen.dart';
import '../../mo/screens/mo_bom_cost_report_screen.dart';
import '../../mo/screens/mo_work_center_efficiency_report_screen.dart';
import '../../im/screens/im_price_list_screen.dart';
import '../../im/screens/im_price_group_screen.dart';
import '../../im/screens/im_item_brand_screen.dart';
import '../../im/screens/im_price_change_screen.dart';
import '../../im/screens/im_price_change_report_screen.dart';
import '../../im/screens/im_gl_account_setup_screen.dart';
import '../../im/screens/im_accounting_setting_screen.dart';
import '../../im/screens/im_period_closing_screen.dart';
import '../../im/screens/im_transaction_screen.dart';
import '../../im/screens/im_opening_balance_import_screen.dart';
import '../../im/screens/im_stock_count_running_screen.dart';
import '../../im/screens/im_stock_count_create_screen.dart';
import '../../im/screens/im_stock_count_print_screen.dart';
import '../../im/screens/im_stock_count_record_screen.dart';
import '../../im/screens/im_stock_count_variance_report_screen.dart';
import '../../im/screens/im_stock_count_summary_screen.dart';
import '../../im/screens/im_gr_billing_report_screen.dart';
import '../../im/screens/im_dln_billing_report_screen.dart';
import '../../im/screens/im_reset_screen.dart';
import '../../im/screens/im_item_report_screen.dart';
import '../../im/screens/im_transaction_report_screen.dart';
import '../../im/screens/im_item_transaction_report_screen.dart';
import '../../im/screens/im_stock_movement_report_screen.dart';
import '../../im/screens/im_cost_recon_screen.dart';
import '../../im/screens/im_cost_variance_screen.dart';
import '../../im/screens/im_cost_health_screen.dart';
import '../../im/screens/im_cost_adj_screen.dart';
import '../../im/screens/im_landed_cost_screen.dart';
import '../../im/screens/im_nrv_screen.dart';
import '../../im/screens/im_std_cost_screen.dart';
import '../../im/screens/im_recost_screen.dart';
import '../../im/screens/im_stock_balance_by_item_report_screen.dart';
import '../../im/screens/im_stock_aging_report_screen.dart';
import '../../im/screens/im_consignment_settlement_screen.dart';
import '../../im/screens/im_lot_screen.dart';
import '../../im/screens/im_serial_screen.dart';
import '../../im/screens/im_lot_expiry_report_screen.dart';
import '../../im/screens/im_lot_trace_report_screen.dart';
import '../../po/screens/po_transaction_screen.dart';
import '../../so/screens/so_transaction_screen.dart';
import '../../po/screens/po_replenishment_report_screen.dart';
import '../../po/screens/po_pr_transaction_screen.dart';
import '../../so/screens/so_quote_transaction_screen.dart';
import '../../po/screens/po_pr_po_status_report_screen.dart';
import '../../po/screens/po_pending_receipt_report_screen.dart';
import '../../po/screens/po_bulk_close_screen.dart';
import '../../so/screens/so_quote_so_status_report_screen.dart';
import '../../so/screens/so_pending_delivery_report_screen.dart';
import '../../so/screens/so_sales_analysis_screen.dart';
import '../../po/screens/po_purchase_analysis_screen.dart';
import '../../po/screens/po_purchase_monthly_screen.dart';
import '../../po/screens/po_purchase_daily_screen.dart';
import '../../po/screens/po_purchase_price_screen.dart';
import '../../po/screens/po_purchase_abc_screen.dart';
import '../../po/screens/po_vendor_delivery_screen.dart';
import '../../po/screens/po_receiving_inspection_screen.dart';
import '../../po/screens/po_vendor_scorecard_screen.dart';
import '../../po/screens/po_price_match_screen.dart';
import '../../po/screens/po_purchase_discount_screen.dart';
import '../../po/screens/po_purchase_return_screen.dart';
import '../../po/screens/po_cycle_time_screen.dart';
import '../../po/screens/po_without_po_screen.dart';
import '../../po/screens/po_payment_terms_screen.dart';
import '../../po/screens/po_commitment_screen.dart';
import '../../so/screens/so_sales_monthly_screen.dart';
import '../../so/screens/so_sales_yoy_screen.dart';
import '../../so/screens/so_sales_daily_screen.dart';
import '../../so/screens/so_sales_gp_screen.dart';
import '../../so/screens/so_sales_salesperson_screen.dart';
import '../../so/screens/so_sales_price_screen.dart';
import '../../so/screens/so_sales_discount_screen.dart';
import '../../so/screens/so_sales_abc_screen.dart';
import '../../so/screens/so_sales_rfm_screen.dart';
import '../../so/screens/so_sales_activity_screen.dart';
import '../../so/screens/so_sales_return_screen.dart';
import '../../so/screens/so_sales_collection_screen.dart';
import '../../so/screens/so_sales_target_screen.dart';
import '../../so/screens/so_sales_target_report_screen.dart';
import '../../so/screens/so_return_reason_screen.dart';
import '../../so/screens/so_bulk_close_screen.dart';

import '../../ap/screens/ap_vendor_screen.dart';
import '../../ap/screens/ap_vendor_group_screen.dart';
import '../../ap/screens/ap_vendor_import_screen.dart';
import '../../ap/screens/ap_vendor_balance_import_screen.dart';
import '../../ap/screens/ap_vendor_running_screen.dart';
import '../../ap/screens/ap_payment_run_running_screen.dart';
import '../../ap/screens/ap_payment_policy_screen.dart';
import '../../ap/screens/ap_payment_release_screen.dart';
import '../../ap/screens/ap_payment_schedule_screen.dart';
import '../../ap/screens/ap_cash_plan_screen.dart';
import '../../ap/screens/ap_reset_screen.dart';
import '../../ap/screens/ap_vendor_report_screen.dart';
import '../../ap/screens/ap_wht_report_screen.dart';
import '../../ap/screens/ap_transaction_screen.dart';
import '../../ap/screens/ap_gl_account_setup_screen.dart';
import '../../ap/screens/ap_payment_run_screen.dart';
import '../../ap/screens/ap_aging_report_screen.dart';
import '../../ap/screens/ap_due_report_screen.dart';
import '../../ap/screens/ap_fx_gain_loss_report_screen.dart';
import '../../ap/screens/ap_movement_report_screen.dart';
import '../../ap/screens/ap_payment_report_screen.dart';
import '../../ap/screens/ap_transaction_report_screen.dart';
import '../../ap/screens/ap_credit_limit_report_screen.dart';
import '../../ap/screens/ap_year_end_setup_screen.dart';
import '../../ap/screens/ap_pre_close_check_screen.dart';
import '../../ap/screens/ap_fx_revaluation_screen.dart';
import '../../ap/screens/ap_wht_certificate_screen.dart';
import '../../ap/screens/ap_wht_cert_running_screen.dart';
import '../../ap/screens/ap_wht_filing_screen.dart';
import '../../ap/screens/ap_bulk_payment_screen.dart';
import '../../cm/screens/cm_bank_file_format_screen.dart';
import '../screens/sa_smtp_config_screen.dart';
import '../screens/sa_user_audit_log_screen.dart';
import '../screens/sa_access_review_report_screen.dart';
import '../screens/sa_audit_log_reset_screen.dart';
import '../screens/sa_system_reset_screen.dart';
import '../screens/sa_perm_map_screen.dart';

class Menu {
  final int id;
  final int? parentId;
  final String menuName;
  final String menuNameEn;
  final String menuType; // 'folder', 'link', 'widget'
  final String?
      targetPath; // e.g., 'HomePage', 'ProductListScreen', '/products'
  final int sortOrder;
  final Widget Function(BuildContext context)
      builder; // ฟังก์ชันสำหรับสร้าง Widget ของหน้านั้นๆ
  final bool isActive;
  final bool isSystem;
  final bool canView;
  final bool canCreate;
  final bool canEdit;
  final bool canDelete;
  final bool canApprove;
  final bool canPrint;
  final bool canExport;
  final bool requiresApproval;
  final String? approvalDescription; // ข้อความอธิบายการอนุมัติ (ไทย) — ตั้งค่าที่ sa_module_approver_screen
  final String? approvalDescriptionEn; // ข้อความอธิบายการอนุมัติ (อังกฤษ)
  final String approvalMode; // 'ALL' = ต้องอนุมัติครบทุกคนตามลำดับ, 'ANY' = คนใดคนหนึ่งอนุมัติก็พอ
  final bool usesDocType; // true = เมนูนี้ครอบคลุมหลายประเภทเอกสาร ต้องตั้งผู้อนุมัติแยกต่อประเภทได้
  // ไม่มีผู้อนุมัติในคิว: 'ALLOW' = ให้ผ่าน (อนุมัติอัตโนมัติ), 'BLOCK' = ไม่ให้ผ่าน (ใช้กับทุกการอนุมัติที่อิงคิวผู้อนุมัติของเมนู)
  final String noApproverAction;
  final String? docTypeModule; // sys_module ของประเภทเอกสารที่ใช้ (เช่น '11'=AR, '21'=AP, '01'=GL)
  final String? themeColor; // สีธีม (รหัสใน MenuTheme.themes) — null = ตามเมนูแม่

  List<Menu> children = [];
  static final Map<String, Widget Function(BuildContext context)>
      _staticWidgetBuilders = {
    // 'HomePage': (context) => const Text('This is the Home Page content!'),
    // 'ProductListScreen': (context) => const Text('List of Products!'),
    // 'UserProfileView': (context) => const Text('User Profile Details!'),
    'BackupScreen': (context) => const BackupScreen(),
    'CompanyProfileScreen': (context) => const CompanyProfileScreen(),
    'GroupManagementScreen': (context) => const GroupManagementScreen(),
    'GroupMenuManagementScreen': (context) => const GroupMenuManagementScreen(),
    'GroupUserManagementScreen': (context) => const GroupUserManagementScreen(),
    'MenuScreen': (context) => MenuScreen(
          onMenusChanged: () {},
        ),
    'ModuleDocumentScreen': (context) => ModuleDocumentScreen(
          onFieldsChanged: () {},
        ),
    'PasswordPolicyScreen': (context) => const PasswordPolicyScreen(),
    'LoginBrandingScreen': (context) => const LoginBrandingScreen(),
    'DocNumberBranchSetupScreen': (context) => const DocNumberBranchSetupScreen(),
    'DocNumberResetScreen': (context) => const DocNumberResetScreen(),
    'SaModuleApproverScreen': (context) => const SaModuleApproverScreen(),
    'SaPrintSetSettingScreen': (context) => const SaPrintSetSettingScreen(), // ตั้งค่าชุดพิมพ์ (2026-12-30)
    // แบบฟอร์มพิมพ์กลาง — หน้าจอพิมพ์ลงทะเบียนแยกต่อแหล่งข้อมูล (utils/printDataSources.js ฝั่ง backend)
    'ImPrintFormDesignerScreen': (context) => const ImPrintFormDesignerScreen(),
    // สร้างฟอร์มแยกตามโมดูล — หน้าจอเดียวกัน เห็นเฉพาะฟอร์ม/แหล่งข้อมูลของโมดูล (user 2026-12-10)
    'ArPrintFormDesignerScreen': (context) => const ImPrintFormDesignerScreen(module: 'AR'),
    'ApPrintFormDesignerScreen': (context) => const ImPrintFormDesignerScreen(module: 'AP'),
    'CmPrintFormDesignerScreen': (context) => const ImPrintFormDesignerScreen(module: 'CM'),
    'PoPrintFormDesignerScreen': (context) => const ImPrintFormDesignerScreen(module: 'PO'),
    'SoPrintFormDesignerScreen': (context) => const ImPrintFormDesignerScreen(module: 'SO'),
    'MoPrintFormDesignerScreen': (context) => const ImPrintFormDesignerScreen(module: 'MO'),
    'GlPrintFormDesignerScreen': (context) => const ImPrintFormDesignerScreen(module: 'GL'), // ใบสำคัญ GL (2026-12-13)
    'GlPrintVoucherScreen': (context) => const ImPrintFormPrintScreen(dataSource: 'GL_VOUCHER'), // พิมพ์ใบสำคัญ GL ทุกประเภท
    'ImPrintSalesInvoiceScreen': (context) => const ImPrintFormPrintScreen(dataSource: 'SALES_INVOICE'),
    'ImPrintPaymentVoucherScreen': (context) => const ImPrintFormPrintScreen(dataSource: 'PAYMENT_VOUCHER'), // ใบสำคัญจ่าย ซื้อเงินสด IM '14'
    'ImPrintGoodsReceiptScreen': (context) => const ImPrintFormPrintScreen(dataSource: 'GOODS_RECEIPT'), // ใบรับสินค้า IM 10-14
    'ImPrintPurchaseReturnScreen': (context) => const ImPrintFormPrintScreen(dataSource: 'PURCHASE_RETURN'), // ใบคืน/ลดหนี้-เพิ่มหนี้ผู้ขาย IM 15/16/20/25
    'ImPrintSalesCnDnScreen': (context) => const ImPrintFormPrintScreen(dataSource: 'SALES_CN_DN'), // ใบลดหนี้/เพิ่มหนี้ลูกค้า IM 35/40/45 + AR 30/35/50/55
    'ImPrintStockMovementScreen': (context) => const ImPrintFormPrintScreen(dataSource: 'STOCK_MOVEMENT'), // ใบเบิก/โอน/ปรับยอด/ผลิต IM 60-95 (พิมพ์ร่างได้)
    'ArPrintBillingNoteScreen': (context) => const ImPrintFormPrintScreen(dataSource: 'BILLING_NOTE'), // ใบวางบิล AR 70 (user 2026-12-09)
    'ArPrintReceiptScreen': (context) => const ImPrintFormPrintScreen(dataSource: 'AR_RECEIPT'), // ใบเสร็จรับเงิน AR 80 (user 2026-12-11)
    'ArPrintDepositScreen': (context) => const ImPrintFormPrintScreen(dataSource: 'AR_DEPOSIT'), // ใบรับเงินมัดจำ AR 60 (user 2026-12-24)
    'PoPrintPurchaseOrderScreen': (context) => const ImPrintFormPrintScreen(dataSource: 'PURCHASE_ORDER'), // ใบสั่งซื้อ PO 10 (user 2026-12-23, พิมพ์ร่างได้)
    'PoPrintPurchaseRequisitionScreen': (context) => const ImPrintFormPrintScreen(dataSource: 'PURCHASE_REQUISITION'), // ใบขอซื้อ PO 05 (user 2026-12-24, พิมพ์ร่างได้)
    'SoPrintQuotationScreen': (context) => const ImPrintFormPrintScreen(dataSource: 'SALES_QUOTATION'), // ใบเสนอราคา SO 05 (user 2026-12-24, พิมพ์ร่างได้)
    'SoPrintSalesOrderScreen': (context) => const ImPrintFormPrintScreen(dataSource: 'SALES_ORDER'), // ใบสั่งขาย SO 10 ใช้ภายใน (user 2026-12-24, พิมพ์ร่างได้)
    'MoPrintWorkOrderScreen': (context) => const ImPrintFormPrintScreen(dataSource: 'MO_WORK_ORDER'), // ใบสั่งผลิต MO 10 ใช้ภายใน (user 2026-12-28, พิมพ์ร่างได้)
    'UserDocumentScreen': (context) => const UserDocumentScreen(),
    'UserMenuScreen': (context) => const UserMenuScreen(),
    'UserScreen': (context) => const UserScreen(),

    'BranchScreen': (context) => BranchScreen(
          onFieldsChanged: () {},
        ),
    'BusinessTypeScreen': (context) => BusinessTypeScreen(
          onFieldsChanged: () {},
        ),
    'CurrencyScreen': (context) => CurrencyScreen(
          onFieldsChanged: () {},
        ),
    'ZipcodeScreen': (context) => ZipcodeScreen(
          onFieldsChanged: () {},
        ),
    'VatRateScreen': (context) => VatRateScreen(
          onFieldsChanged: () {},
        ),
    'SalesTerritoryScreen': (context) => SalesTerritoryScreen(
          onFieldsChanged: () {},
        ),
    'SalespersonScreen': (context) => SalespersonScreen(
          onFieldsChanged: () {},
        ),

    'AccountScreen': (context) => AccountScreen(
          onFieldsChanged: () {},
        ),
    'AccountImportScreen': (context) => AccountImportScreen(onFieldsChanged: () {}),
    'GlOpeningBalanceImportScreen': (context) => GlOpeningBalanceImportScreen(onFieldsChanged: () {}),
    'GlEntryScreen': (context) => const GlEntryScreen(),
    'GlDimensionTypeScreen': (context) => const GlDimensionTypeScreen(),
    'GlDimensionValueScreen': (context) => const GlDimensionValueScreen(),
    'FinancialReportScreen': (context) => const FinancialReportScreen(),
    'GeneralLedgerReportScreen': (context) => const GeneralLedgerReportScreen(),
    'PeriodScreen': (context) => PeriodScreen(
          onFieldsChanged: () {},
        ),
    'ChartOfAccountsReportScreen': (context) => const ChartOfAccountsReportScreen(),
    'TrialBalanceReportScreen': (context) => const TrialBalanceReportScreen(),
    'DailyTransactionReportScreen': (context) => const DailyTransactionReportScreen(),
    'BalanceSheetReportScreen': (context) => const BalanceSheetReportScreen(),
    'IncomeStatementReportScreen': (context) => const IncomeStatementReportScreen(),
    'FinancialReportBuilderScreen': (context) => const FinancialReportBuilderScreen(),
    'YearEndClosingScreen': (context) => const YearEndClosingScreen(),
    'YearEndClosingConfigScreen': (context) => const YearEndClosingConfigScreen(),
    'GlResetScreen': (context) => const GlResetScreen(),

    'ArCustomerScreen': (context) => ArCustomerScreen(
          onFieldsChanged: () {},
        ),
    'ArCustomerGroupScreen': (context) => ArCustomerGroupScreen(
          onFieldsChanged: () {},
        ),
    'ArCustomerImportScreen': (context) => ArCustomerImportScreen(onFieldsChanged: () {}),
    'ArCustomerBalanceImportScreen': (context) => ArCustomerBalanceImportScreen(onFieldsChanged: () {}),
    'ArCustomerRunningScreen': (context) => const ArCustomerRunningScreen(),
    'ArTransactionScreen': (context) => const ArTransactionScreen(),
    'ArAgingReportScreen': (context) => const ArAgingReportScreen(),
    'ArDueReportScreen':      (context) => const ArDueReportScreen(),
    'ArMovementReportScreen':      (context) => const ArMovementReportScreen(),
    'ArBillingPlanReportScreen':   (context) => const ArBillingPlanReportScreen(),
    'ArBulkBillingScreen':         (context) => const ArBulkBillingScreen(),
    'ArTransactionReportScreen':    (context) => const ArTransactionReportScreen(),
    'ArBillingStatusReportScreen':      (context) => const ArBillingStatusReportScreen(),
    'ArReceiptPaymentReportScreen':    (context) => const ArReceiptPaymentReportScreen(),
    'ArCreditLimitReportScreen':      (context) => const ArCreditLimitReportScreen(),
    'ArCustomerReportScreen':         (context) => const ArCustomerReportScreen(),
    'ArFxGainLossReportScreen':       (context) => const ArFxGainLossReportScreen(),
    'VatReportScreen':        (context) => const VatReportScreen(),
    'ArCollectorScreen': (context) => ArCollectorScreen(onFieldsChanged: () {}),
    'BankScreen': (context) => BankScreen(onFieldsChanged: () {}),
    'CdWhtTypeScreen': (context) => CdWhtTypeScreen(onFieldsChanged: () {}),
    'ArGlAccountSetupScreen': (context) => const ArGlAccountSetupScreen(),
    'ArResetScreen': (context) => const ArResetScreen(),
    'ArYearEndSetupScreen':   (context) => const ArYearEndSetupScreen(),
    'ArPreCloseCheckScreen':  (context) => const ArPreCloseCheckScreen(),
    'ArFxRevaluationScreen':  (context) => const ArFxRevaluationScreen(),
    'ArAllowanceRunScreen':   (context) => const ArAllowanceRunScreen(),

    'CmBankScreen': (context) => BankScreen(onFieldsChanged: () {}),
    'CmBankAccountScreen': (context) => CmBankAccountScreen(onFieldsChanged: () {}),
    'CmPaymentMethodScreen': (context) => CmPaymentMethodScreen(onFieldsChanged: () {}),
    'CmCheckbookScreen': (context) => const CmCheckbookScreen(),
    'CmCheckPrintConfigScreen': (context) => const CmCheckPrintConfigScreen(),
    'CmBankStatementScreen':         (context) => const CmBankStatementScreen(),
    'CmBankReconcileScreen':         (context) => const CmBankReconcileScreen(),
    'CmBankFxRevaluationScreen':     (context) => const CmBankFxRevaluationScreen(),
    'CmCashPositionReportScreen':    (context) => const CmCashPositionReportScreen(),
    'CmBankTransactionReportScreen': (context) => const CmBankTransactionReportScreen(),
    'CmCheckReportScreen':           (context) => const CmCheckReportScreen(),
    'CmPreCloseCheckScreen':             (context) => const CmPreCloseCheckScreen(),
    'CmResetScreen':                     (context) => const CmResetScreen(),
    'CmBankGlReconcileReportScreen':     (context) => const CmBankGlReconcileReportScreen(),
    'CmDashboardScreen':                 (context) => const CmDashboardScreen(),
    'CmYearEndScreen':                   (context) => const CmYearEndScreen(),
    'CmCheckPrintScreen':                (context) => const CmCheckPrintScreen(),
    'CmBankOpeningBalanceScreen':        (context) => const CmBankOpeningBalanceScreen(),
    'CmFxGainLossReportScreen':          (context) => const CmFxGainLossReportScreen(),
    'CmCashFlowStatementScreen':         (context) => const CmCashFlowStatementScreen(),
    'CmBankFileExportScreen':            (context) => const CmBankFileExportScreen(),
    'CmBankStatementImportScreen':       (context) => const CmBankStatementImportScreen(),
    'CmPostDatedCheckScreen':            (context) => const CmPostDatedCheckScreen(),
    'CmTransactionScreen':               (context) => const CmTransactionScreen(),
    'CmTransactionGlSetupScreen':        (context) => const CmTransactionGlSetupScreen(),

    'ImItemScreen': (context) => ImItemScreen(onFieldsChanged: () {}),
    'ImItemImportScreen': (context) => ImItemImportScreen(onFieldsChanged: () {}),
    'ImItemCategoryScreen': (context) => ImItemCategoryScreen(onFieldsChanged: () {}),
    'ImItemRunningScreen': (context) => const ImItemRunningScreen(),
    'ImUomScreen': (context) => ImUomScreen(onFieldsChanged: () {}),
    'ImWarehouseScreen': (context) => ImWarehouseScreen(onFieldsChanged: () {}),
    'ImLocationScreen': (context) => ImLocationScreen(onFieldsChanged: () {}),
    'ImLocationImportScreen': (context) => ImLocationImportScreen(onFieldsChanged: () {}),
    // นำเข้าหมวดสินค้า / หน่วยนับ + อัตราแปลงมาตรฐาน (2027-01-02) — หน้าจอเดียว สองเมนู
    'ImItemCategoryImportScreen': (context) => const ImMasterImportScreen(kind: 'item_category'),
    'ImUomImportScreen': (context) => const ImMasterImportScreen(kind: 'uom'),
    'MoBomScreen': (context) => MoBomScreen(onFieldsChanged: () {}),
    'MoWorkCenterScreen': (context) => MoWorkCenterScreen(onFieldsChanged: () {}),
    'MoGlAccountSetupScreen': (context) => const MoGlAccountSetupScreen(),
    'MoHeaderScreen': (context) => const MoHeaderScreen(),
    'MoIssueScreen': (context) => const MoIssueScreen(),
    'MoReceiptScreen': (context) => const MoReceiptScreen(),
    'MoOperationTimeLogScreen': (context) => const MoOperationTimeLogScreen(),
    'MoMaterialAvailabilityScreen': (context) => const MoMaterialAvailabilityScreen(),
    'MoExplodeSubAssemblyScreen': (context) => const MoExplodeSubAssemblyScreen(),
    'MoStatusReportScreen': (context) => const MoStatusReportScreen(),
    'MoCostVarianceReportScreen': (context) => const MoCostVarianceReportScreen(),
    'MoWipValuationReportScreen': (context) => const MoWipValuationReportScreen(),
    'MoBomCostReportScreen': (context) => const MoBomCostReportScreen(),
    'MoWorkCenterEfficiencyReportScreen': (context) => const MoWorkCenterEfficiencyReportScreen(),
    'ImPriceListScreen': (context) => ImPriceListScreen(onFieldsChanged: () {}),
    'ImPriceGroupScreen': (context) => ImPriceGroupScreen(onFieldsChanged: () {}),
    'ImItemBrandScreen': (context) => ImItemBrandScreen(onFieldsChanged: () {}),
    'ImPriceChangeScreen': (context) => ImPriceChangeScreen(onFieldsChanged: () {}),
    'ImPriceChangeReportScreen': (context) => const ImPriceChangeReportScreen(),
    'ImGlAccountSetupScreen': (context) => const ImGlAccountSetupScreen(),
    'ImAccountingSettingScreen': (context) => const ImAccountingSettingScreen(),
    'ImPeriodClosingScreen': (context) => const ImPeriodClosingScreen(),
    'ImTransactionScreen': (context) => const ImTransactionScreen(),
    'ImOpeningBalanceImportScreen': (context) => ImOpeningBalanceImportScreen(onFieldsChanged: () {}),
    'ImStockCountRunningScreen': (context) => const ImStockCountRunningScreen(),
    'ImStockCountCreateScreen': (context) => const ImStockCountCreateScreen(),
    'ImStockCountPrintScreen': (context) => const ImStockCountPrintScreen(),
    'ImStockCountRecordScreen': (context) => const ImStockCountRecordScreen(),
    'ImStockCountVarianceReportScreen': (context) => const ImStockCountVarianceReportScreen(),
    'ImStockCountSummaryScreen': (context) => const ImStockCountSummaryScreen(),
    'ImGrBillingReportScreen': (context) => const ImGrBillingReportScreen(),
    'ImDlnBillingReportScreen': (context) => const ImDlnBillingReportScreen(),
    'ImResetScreen': (context) => const ImResetScreen(),
    'ImItemReportScreen': (context) => const ImItemReportScreen(),
    'ImTransactionReportScreen': (context) => const ImTransactionReportScreen(),
    'ImItemTransactionReportScreen': (context) => const ImItemTransactionReportScreen(),
    'ImStockMovementReportScreen': (context) => const ImStockMovementReportScreen(),
    'ImCostReconScreen': (context) => const ImCostReconScreen(),
    'ImCostVarianceScreen': (context) => const ImCostVarianceScreen(),
    'ImCostHealthScreen': (context) => const ImCostHealthScreen(),
    'ImCostAdjScreen': (context) => const ImCostAdjScreen(),
    'ImLandedCostScreen': (context) => const ImLandedCostScreen(),
    'ImNrvScreen': (context) => const ImNrvScreen(),
    'ImStdCostScreen': (context) => const ImStdCostScreen(),
    'ImRecostScreen': (context) => const ImRecostScreen(),
    'ImStockBalanceByItemReportScreen': (context) => const ImStockBalanceByItemReportScreen(),
    'ImStockAgingReportScreen': (context) => const ImStockAgingReportScreen(),
    'ImConsignmentSettlementScreen': (context) => const ImConsignmentSettlementScreen(),
    'ImLotScreen': (context) => const ImLotScreen(), // ข้อมูลล็อต (lot/serial ขั้นที่ 1)
    'ImSerialScreen': (context) => const ImSerialScreen(), // ทะเบียนซีเรียล (lot/serial ขั้นที่ 3)
    'ImLotExpiryReportScreen': (context) => const ImLotExpiryReportScreen(), // สินค้าใกล้หมดอายุ (lot/serial ขั้นที่ 4)
    'ImLotTraceReportScreen': (context) => const ImLotTraceReportScreen(), // ติดตามล็อต/ซีเรียล (lot/serial ขั้นที่ 4)
    'PoTransactionScreen': (context) => const PoTransactionScreen(),
    'SoTransactionScreen': (context) => const SoTransactionScreen(),
    'PoReplenishmentReportScreen': (context) => const PoReplenishmentReportScreen(),
    'PrTransactionScreen': (context) => const PrTransactionScreen(),
    'QuoteTransactionScreen': (context) => const QuoteTransactionScreen(),
    'PrPoStatusReportScreen': (context) => const PrPoStatusReportScreen(),
    'PoPendingReceiptReportScreen': (context) => const PoPendingReceiptReportScreen(),
    'QuoteSoStatusReportScreen': (context) => const QuoteSoStatusReportScreen(),
    'SoPendingDeliveryReportScreen': (context) => const SoPendingDeliveryReportScreen(),
    'SoSalesAnalysisScreen': (context) => const SoSalesAnalysisScreen(),
    'PoPurchaseAnalysisScreen': (context) => const PoPurchaseAnalysisScreen(),
    'PoPurchaseMonthlyScreen': (context) => const PoPurchaseMonthlyScreen(),
    'PoPurchaseDailyScreen': (context) => const PoPurchaseDailyScreen(),
    'PoPurchasePriceScreen': (context) => const PoPurchasePriceScreen(),
    'PoPurchaseAbcScreen': (context) => const PoPurchaseAbcScreen(),
    'PoVendorDeliveryScreen': (context) => const PoVendorDeliveryScreen(),
    'PoReceivingInspectionScreen': (context) => const PoReceivingInspectionScreen(),
    'PoVendorScorecardScreen': (context) => const PoVendorScorecardScreen(),
    'PoPriceMatchScreen': (context) => const PoPriceMatchScreen(),
    'PoPurchaseDiscountScreen': (context) => const PoPurchaseDiscountScreen(),
    'PoPurchaseReturnScreen': (context) => const PoPurchaseReturnScreen(),
    'PoCycleTimeScreen': (context) => const PoCycleTimeScreen(),
    'PoWithoutPoScreen': (context) => const PoWithoutPoScreen(),
    'PoPaymentTermsScreen': (context) => const PoPaymentTermsScreen(),
    'PoCommitmentScreen': (context) => const PoCommitmentScreen(),
    'SoSalesMonthlyScreen': (context) => const SoSalesMonthlyScreen(),
    'SoSalesYoyScreen': (context) => const SoSalesYoyScreen(),
    'SoSalesDailyScreen': (context) => const SoSalesDailyScreen(),
    'SoSalesGpScreen': (context) => const SoSalesGpScreen(),
    'SoSalesSalespersonScreen': (context) => const SoSalesSalespersonScreen(),
    'SoSalesPriceScreen': (context) => const SoSalesPriceScreen(),
    'SoSalesDiscountScreen': (context) => const SoSalesDiscountScreen(),
    'SoSalesAbcScreen': (context) => const SoSalesAbcScreen(),
    'SoSalesRfmScreen': (context) => const SoSalesRfmScreen(),
    'SoSalesActivityScreen': (context) => const SoSalesActivityScreen(),
    'SoSalesReturnScreen': (context) => const SoSalesReturnScreen(),
    'SoSalesCollectionScreen': (context) => const SoSalesCollectionScreen(),
    'SoSalesTargetScreen': (context) => const SoSalesTargetScreen(),
    'SoSalesTargetReportScreen': (context) => const SoSalesTargetReportScreen(),
    'SoReturnReasonScreen': (context) => const SoReturnReasonScreen(),
    'SoLostReasonScreen': (context) => const SoLostReasonScreen(),
    'PoReturnReasonScreen': (context) => const PoReturnReasonScreen(),
    'SoBulkCloseScreen': (context) => const SoBulkCloseScreen(),
    'PoBulkCloseScreen': (context) => const PoBulkCloseScreen(),

    'ApVendorScreen': (context) => ApVendorScreen(onFieldsChanged: () {}),
    'ApVendorGroupScreen': (context) => const ApVendorGroupScreen(),
    'ApVendorImportScreen': (context) => ApVendorImportScreen(onFieldsChanged: () {}),
    'ApVendorBalanceImportScreen': (context) => ApVendorBalanceImportScreen(onFieldsChanged: () {}),
    'ApResetScreen': (context) => const ApResetScreen(),
    'ApVendorRunningScreen': (context) => const ApVendorRunningScreen(),
    'ApPaymentRunRunningScreen': (context) => const ApPaymentRunRunningScreen(),
    'ApPaymentPolicyScreen': (context) => const ApPaymentPolicyScreen(), // นโยบายการจ่าย (เฟส 1 การจ่ายใหม่ 2026-12-25)
    'ApPaymentReleaseScreen': (context) => const ApPaymentReleaseScreen(), // ศูนย์ปล่อยจ่าย (เฟส 3 การจ่ายใหม่ 2026-12-26)
    'ApPaymentScheduleScreen': (context) => const ApPaymentScheduleScreen(), // ปฏิทินรอบการจ่าย + ข้อเสนอจ่าย (เฟส 4)
    'ApCashPlanScreen': (context) => const ApCashPlanScreen(), // แผนการจ่ายและเงินสด (เฟส 4)
    'ApVendorReportScreen': (context) => const ApVendorReportScreen(),
    'ApWhtReportScreen':   (context) => const ApWhtReportScreen(),
    'ArWhtReportScreen':   (context) => const ArWhtReportScreen(),
    'ApTransactionScreen': (context) => const ApTransactionScreen(),
    'ApGlAccountSetupScreen': (context) => const ApGlAccountSetupScreen(),
    'ApPaymentRunScreen': (context) => const ApPaymentRunScreen(),
    'ApAgingReportScreen':       (context) => const ApAgingReportScreen(),
    'ApDueReportScreen':         (context) => const ApDueReportScreen(),
    'ApFxGainLossReportScreen':  (context) => const ApFxGainLossReportScreen(),
    'ApMovementReportScreen':    (context) => const ApMovementReportScreen(),
    'ApPaymentReportScreen':     (context) => const ApPaymentReportScreen(),
    'ApTransactionReportScreen':  (context) => const ApTransactionReportScreen(),
    'ApCreditLimitReportScreen': (context) => const ApCreditLimitReportScreen(),
    'ApYearEndSetupScreen':     (context) => const ApYearEndSetupScreen(),
    'ApPreCloseCheckScreen':    (context) => const ApPreCloseCheckScreen(),
    'ApFxRevaluationScreen':    (context) => const ApFxRevaluationScreen(),
    'ApRemittanceAdviceScreen': (context) => const ImPrintFormPrintScreen(dataSource: 'REMITTANCE_ADVICE'), // ใบขออนุมัติจ่าย/แจ้งชำระเงิน — ระบบแบบฟอร์ม (user 2026-12-25)
    'ApWhtCertificateScreen': (context) => const ApWhtCertificateScreen(),
    'ApWhtCertRunningScreen': (context) => const ApWhtCertRunningScreen(),
    'ApWhtFilingScreen': (context) => const ApWhtFilingScreen(),
    'ApBulkPaymentScreen':      (context) => const ApBulkPaymentScreen(),
    // หักกลบลบหนี้ — หน้าจอเดียวกัน เมนูอยู่ทั้งใน AR และ AP (คิวผู้อนุมัติตามเมนูที่ส่ง)
    'ArApNettingScreen':        (context) => const ArApNettingScreen(),
    'ApArNettingScreen':        (context) => const ArApNettingScreen(),
    'ArApNettingBalanceReportScreen': (context) => const ArApNettingBalanceReportScreen(),
    'ApArNettingBalanceReportScreen': (context) => const ArApNettingBalanceReportScreen(),
    'CmBankFileFormatScreen': (context) => const CmBankFileFormatScreen(),
    'SaSmtpConfigScreen':        (context) => const SaSmtpConfigScreen(),
    'SaUserAuditLogScreen':      (context) => const SaUserAuditLogScreen(),
    'SaAccessReviewReportScreen': (context) => const SaAccessReviewReportScreen(),
    'SaAuditLogResetScreen':     (context) => const SaAuditLogResetScreen(),
    'SaSystemResetScreen':       (context) => const SaSystemResetScreen(),
    'SaPermMapScreen':           (context) => const SaPermMapScreen(), // ตารางจับคู่สิทธิ์ API (developer, user 2026-12-04)
    // 'PeriodScreen': (context) => const PeriodScreen(),
    // Add all your custom widgets here
    // 'YourCustomWidget1': (context) => const YourCustomWidget1(),
    // 'YourCustomWidget2': (context) => const YourCustomWidget2(),
  };

  /// ชื่อหน้าจอที่ลงทะเบียนไว้ทั้งหมด — หน้าจอจัดการเมนูใช้ตรวจ/เลือกชื่อ Widget
  static List<String> get registeredScreens => _staticWidgetBuilders.keys.toList()..sort();
  static bool isRegisteredScreen(String? name) => name != null && _staticWidgetBuilders.containsKey(name);

  String localName(bool isEnglish) =>
      isEnglish && menuNameEn.isNotEmpty ? menuNameEn : menuName;

  String? localApprovalDescription(bool isEnglish) =>
      isEnglish && (approvalDescriptionEn ?? '').isNotEmpty
          ? approvalDescriptionEn
          : approvalDescription;

  Menu({
    required this.id,
    this.parentId,
    required this.menuName,
    this.menuNameEn = '',
    required this.menuType,
    this.targetPath,
    required this.sortOrder,
    this.children = const [],
    required this.builder,
    this.isActive = true,
    this.isSystem = false,
    this.canView = true,
    this.canCreate = false,
    this.canEdit = false,
    this.canDelete = false,
    this.canApprove = false,
    this.canPrint = false,
    this.canExport = false,
    this.requiresApproval = false,
    this.approvalDescription,
    this.approvalDescriptionEn,
    this.approvalMode = 'ALL',
    this.usesDocType = false,
    this.noApproverAction = 'ALLOW',
    this.docTypeModule,
    this.themeColor,
  });

  factory Menu.fromJson(Map<String, dynamic> json) {
    String? path = json['target_path'];
    Widget Function(BuildContext context) screenBuilder =
        _staticWidgetBuilders[path] ??
            ((context) => Center(child: Text('Widget for "$path" not found!')));

    return Menu(
        id: json['id'],
        parentId: json['parent_id'],
        menuName: json['menu_name'] ?? '',
        menuNameEn: json['menu_name_en'] ?? '',
        menuType: json['menu_type'],
        targetPath: json['target_path'] ?? '',
        sortOrder: json['sort_order'],
        children: [],
        builder: screenBuilder,
        isActive: json['is_active'] ?? true,
        isSystem: json['is_system'] ?? false,
        canView: json['can_view'] ?? true,
        canCreate: json['can_create'] ?? false,
        canEdit: json['can_edit'] ?? false,
        canDelete: json['can_delete'] ?? false,
        canApprove: json['can_approve'] ?? false,
        canPrint: json['can_print'] ?? false,
        canExport: json['can_export'] ?? false,
        requiresApproval: json['requires_approval'] ?? false,
        approvalDescription: json['approval_description'] as String?,
        approvalDescriptionEn: json['approval_description_en'] as String?,
        approvalMode: json['approval_mode'] as String? ?? 'ALL',
        usesDocType: json['uses_doc_type'] ?? false,
        noApproverAction: json['no_approver_action'] == 'BLOCK' ? 'BLOCK' : 'ALLOW',
        docTypeModule: json['doc_type_module'] as String?,
        themeColor: json['theme_color'] as String?);
  }
}

class MenuContent {
  final String menuName;
  final String menuType;
  final String? targetPath;
  final String? contentType;
  final String? contentData;

  MenuContent({
    required this.menuName,
    required this.menuType,
    this.targetPath,
    this.contentType,
    this.contentData,
  });

  factory MenuContent.fromJson(Map<String, dynamic> json) {
    return MenuContent(
      menuName: json['menu_name'],
      menuType: json['menu_type'],
      targetPath: json['target_path'],
      contentType: json['content_type'],
      contentData: json['content_data'],
    );
  }
}

// lib/im/screens/im_landed_cost_screen.dart — ใบปันต้นทุนแฝง (ต้นทุน B2, user 2026-12-22, project_inventory_costing_design)
// รูปแบบเดียวกับหน้าจอเอกสารมาตรฐาน (มิเรอร์ po_pr_transaction_screen.dart): หน้ารายการ (OrderDocListWidget) / หน้ารายละเอียด
// ไม่มีแถบแท็บ — หน้ารายละเอียดใช้ลูกศรย้อนกลับบน AppBar · ปุ่มของเอกสารอยู่บน AppBar (DocAppBarActions) · ปุ่ม "เพิ่มเอกสาร" ที่หน้ารายการ
// เมนูอยู่ในโฟลเดอร์ "การปรับปรุงต้นทุน" · backend controllers/im/imLandedCostController.js
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../widgets/im_landed_cost_detail_widget.dart';
import '../widgets/im_landed_cost_list_widget.dart';

class ImLandedCostScreen extends StatefulWidget {
  // เปิดตรงไปที่หน้ารายละเอียดของ id นี้ทันที (เช่น จากกระดิ่งรายการรออนุมัติ)
  final int? initialDetailId;
  const ImLandedCostScreen({super.key, this.initialDetailId});

  @override
  State<ImLandedCostScreen> createState() => _ImLandedCostScreenState();
}

class _ImLandedCostScreenState extends State<ImLandedCostScreen> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final _detailActions = DocAppBarActions();
  int _currentTabIndex = 0;
  int? _selectedId;
  bool _isViewOnly = false;
  bool _shouldRefreshList = false;
  int _detailResetKey = 0;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(_onTabChanged);
    if (widget.initialDetailId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openDetailTab(id: widget.initialDetailId);
      });
    }
  }

  void _onTabChanged() {
    if (!_tabController.indexIsChanging && _currentTabIndex != _tabController.index) {
      setState(() => _currentTabIndex = _tabController.index);
    }
  }

  @override
  void dispose() {
    _tabController.removeListener(_onTabChanged);
    _tabController.dispose();
    _detailActions.dispose();
    super.dispose();
  }

  void _openDetailTab({int? id, bool viewOnly = false}) {
    setState(() {
      if (id == null) _detailResetKey++;
      _selectedId = id;
      _isViewOnly = viewOnly;
      _currentTabIndex = 1;
    });
    _tabController.animateTo(1);
  }

  Future<void> _confirmBackToList(bool isEnglish) async {
    if (_detailActions.isDirty && !await confirmDiscardChanges(context, isEnglish)) return;
    if (mounted) _backToList();
  }

  void _backToList() {
    setState(() => _currentTabIndex = 0);
    _tabController.animateTo(0);
  }

  void _onSaveSuccess() {
    setState(() {
      _shouldRefreshList = true;
      _selectedId = null;
      _currentTabIndex = 0;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _tabController.animateTo(0);
    });
  }

  @override
  Widget build(BuildContext context) {
    final isEnglish = context.watch<LanguageProvider>().isEnglish;
    final perm = MenuScope.of(context);
    final canCreate = perm?.canCreate ?? true;
    final canEdit = perm?.canEdit ?? true;
    final canDelete = perm?.canDelete ?? true;
    return Scaffold(
      appBar: AppBar(
        leading: _currentTabIndex == 1
            ? IconButton(icon: const Icon(Icons.arrow_back), tooltip: isEnglish ? 'Back to list' : 'กลับไปรายการ', onPressed: () => _confirmBackToList(isEnglish))
            : null,
        automaticallyImplyLeading: false,
        title: _currentTabIndex == 1
            ? Row(mainAxisSize: MainAxisSize.min, children: [
                const Flexible(child: MenuTitle()),
                Text('  >  ${isEnglish ? 'Landed Cost Details' : 'รายละเอียดใบปันต้นทุนแฝง'}'),
              ])
            : const MenuTitle(),
        backgroundColor: ScreenTheme.of(context).bar,
        foregroundColor: Colors.white,
        actions: [
          if (_currentTabIndex == 1) AnimatedBuilder(animation: _detailActions, builder: (ctx, _) => _detailActions.build(ctx, isEnglish)),
          if (_currentTabIndex == 0 && canCreate)
            buildDocBarActions(context, [DocBarAction.primary(isEnglish ? 'Add Document' : 'เพิ่มเอกสาร', () => _openDetailTab(), DocBarColors.submit)], isEnglish: isEnglish),
          if (_currentTabIndex == 0)
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: isEnglish ? 'Refresh list' : 'รีเฟรชรายการ',
              onPressed: () => setState(() {
                _shouldRefreshList = true;
                _selectedId = null;
              }),
            ),
        ],
      ),
      body: TabBarView(
        controller: _tabController,
        physics: const NeverScrollableScrollPhysics(),
        children: [
          ImLandedCostListWidget(
            onEditPressed: (id) => _openDetailTab(id: id),
            onViewPressed: (id) => _openDetailTab(id: id),
            shouldRefresh: _shouldRefreshList,
            onRefreshComplete: () => setState(() => _shouldRefreshList = false),
            enableEditButton: canEdit,
          ),
          ImLandedCostDetailWidget(
            transactionId: _selectedId,
            viewOnly: _isViewOnly || !canEdit,
            resetKey: _detailResetKey,
            onSaveSuccess: _onSaveSuccess,
            onCancel: _backToList,
            canDelete: canDelete,
            actions: _detailActions,
          ),
        ],
      ),
    );
  }
}

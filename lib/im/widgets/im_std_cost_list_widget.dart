// lib/im/widgets/im_std_cost_list_widget.dart — หน้ารายการใบปรับต้นทุนมาตรฐาน
// แบบเดียวกับหน้ารายการเอกสาร PO/PR/SO: OrderDocListWidget (sa_order_doc_list.dart)
import 'package:flutter/material.dart';
import '../../sa/widgets/sa_order_doc_list.dart';
import '../../utils/date_utils.dart';
import '../services/im_cost_adj_service.dart' show imCostAdjStatusLabel;
import '../services/im_std_cost_service.dart';

class ImStdCostListWidget extends StatelessWidget {
  final Function(int) onEditPressed;
  final Function(int) onViewPressed;
  final bool shouldRefresh;
  final VoidCallback onRefreshComplete;
  final bool enableEditButton;

  const ImStdCostListWidget({
    super.key,
    required this.onEditPressed,
    required this.onViewPressed,
    required this.shouldRefresh,
    required this.onRefreshComplete,
    this.enableEditButton = true,
  });

  static final _service = ImStdCostService();

  static final _config = OrderDocListConfig(
    prefKey: 'im_std_cost_list_filter_collapsed',
    statuses: const ['Draft', 'Submitted', 'Approved', 'Posted', 'Void', 'Deleted'],
    statusLabel: imCostAdjStatusLabel,
    editableStatuses: const {'Draft'},
    partyLabel: (en) => en ? 'Journal' : 'รายการบัญชี',
    docNoLabel: (en) => en ? 'Doc No. / Journal' : 'เลขที่ / รายการบัญชี',
    personLabel: (en) => en ? 'Created by' : 'ผู้จัดทำ',
    qtyLabel: (en) => en ? 'Items' : 'รายการ',
    valueLabel: (en) => en ? 'Revaluation' : 'ผลต่างมูลค่า',
    searchTooltip: (en) => en ? 'Doc no. / journal / description' : 'เลขที่ / รายการบัญชี / คำอธิบาย',
  );

  static double _n(dynamic v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;

  static OrderDocRow _row(StdCostRow r) => OrderDocRow(
        id: r['id'] as int,
        docNo: '${r['doc_no'] ?? ''}',
        docDate: parseLocalDate(r['doc_date_txt'] ?? r['doc_date']),
        status: '${r['status']}',
        partyNameTh: r['gl_doc_nos'] as String?,
        partyNameEn: r['gl_doc_nos'] as String?,
        person: r['created_by'] as String?,
        totalQty: _n(r['line_count']),
        valueLc: _n(r['total_delta']),
        description: r['description'] as String?,
      );

  @override
  Widget build(BuildContext context) => OrderDocListWidget(
        config: _config,
        fetch: ({required dateFrom, required dateTo, required includeDeleted}) async =>
            (await _service.fetchRows(dateFrom: dateFrom, dateTo: dateTo, includeDeleted: includeDeleted)).map(_row).toList(),
        onEditPressed: onEditPressed,
        onViewPressed: onViewPressed,
        shouldRefresh: shouldRefresh,
        onRefreshComplete: onRefreshComplete,
        enableEditButton: enableEditButton,
      );
}

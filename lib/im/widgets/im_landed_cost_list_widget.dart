// lib/im/widgets/im_landed_cost_list_widget.dart — หน้ารายการใบปันต้นทุนแฝง
// แบบเดียวกับหน้ารายการเอกสาร PO/PR/SO: OrderDocListWidget (sa_order_doc_list.dart)
import 'package:flutter/material.dart';
import '../../sa/widgets/sa_order_doc_list.dart';
import '../../utils/date_utils.dart';
import '../services/im_cost_adj_service.dart' show imCostAdjStatusLabel;
import '../services/im_landed_cost_service.dart';

class ImLandedCostListWidget extends StatelessWidget {
  final Function(int) onEditPressed;
  final Function(int) onViewPressed;
  final bool shouldRefresh;
  final VoidCallback onRefreshComplete;
  final bool enableEditButton;

  const ImLandedCostListWidget({
    super.key,
    required this.onEditPressed,
    required this.onViewPressed,
    required this.shouldRefresh,
    required this.onRefreshComplete,
    this.enableEditButton = true,
  });

  static final _service = ImLandedCostService();

  static final _config = OrderDocListConfig(
    prefKey: 'im_landed_cost_list_filter_collapsed',
    statuses: const ['Draft', 'Submitted', 'Approved', 'Posted', 'Void', 'Deleted'],
    statusLabel: imCostAdjStatusLabel,
    editableStatuses: const {'Draft'},
    partyLabel: (en) => en ? 'Warehouse' : 'คลัง',
    docNoLabel: (en) => en ? 'Doc No. / Warehouse' : 'เลขที่ / คลัง',
    personLabel: (en) => en ? 'Created by' : 'ผู้จัดทำ',
    qtyLabel: (en) => en ? 'Receipt lines' : 'บรรทัดรับ',
    valueLabel: (en) => en ? 'Charges allocated' : 'ยอดที่ปัน',
    searchTooltip: (en) => en ? 'Doc no. / warehouse / description' : 'เลขที่ / คลัง / คำอธิบาย',
  );

  static double _n(dynamic v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;

  static OrderDocRow _row(LcRow r) => OrderDocRow(
        id: r['id'] as int,
        docNo: '${r['doc_no'] ?? ''}',
        docDate: parseLocalDate(r['doc_date_txt'] ?? r['doc_date']),
        status: '${r['status']}',
        partyCode: r['warehouse_code'] as String?,
        partyNameTh: r['warehouse_name_th'] as String?,
        partyNameEn: r['warehouse_name_en'] as String?,
        warehouseCode: r['warehouse_code'] as String?,
        warehouseNameTh: r['warehouse_name_th'] as String?,
        warehouseNameEn: r['warehouse_name_en'] as String?,
        person: r['created_by'] as String?,
        totalQty: _n(r['line_count']),
        valueLc: _n(r['total_amount']),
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

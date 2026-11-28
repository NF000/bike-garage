import 'package:flutter/material.dart';

import '../fmt.dart';
import '../models.dart';
import '../ride_import.dart';
import '../theme.dart';

/// 导入前的确认弹窗：先给用户看清「解析出了什么」，再选记到哪辆车。
///
/// 支持多选文件：显示文件数、合计里程，以及前几个文件名。
/// 只做确认，不写数据——落盘由 AppActions.importRides 负责。
Future<Bike?> showImportRideDialog(
  BuildContext context, {
  required List<ImportedRide> rides,
  required List<Bike> bikes,
  String? preferredBikeId,
}) {
  if (bikes.isEmpty || rides.isEmpty) return Future<Bike?>.value(null);
  var selected = bikes.first;
  if (preferredBikeId != null) {
    for (final bike in bikes) {
      if (bike.id == preferredBikeId) {
        selected = bike;
        break;
      }
    }
  }

  final totalKm = rides.fold<double>(0, (sum, r) => sum + r.km);
  final single = rides.length == 1 ? rides.first : null;

  return showDialog<Bike>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialogState) {
        return AlertDialog(
          title: const Text('导入骑行记录'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (single != null) ...[
                _InfoRow(label: '文件', value: single.fileName),
                _InfoRow(label: '格式', value: single.formatLabel),
                _InfoRow(
                  label: '日期',
                  value: single.startedAt == null
                      ? '文件里没有时间，按今天记'
                      : fmtDateTime(single.startedAt!),
                ),
                _InfoRow(label: '距离', value: '${single.km.toStringAsFixed(1)} km'),
                if (single.sport != null && single.sport!.isNotEmpty)
                  _InfoRow(label: '类型', value: single.sport!),
              ] else ...[
                _InfoRow(label: '文件', value: '${rides.length} 个'),
                _InfoRow(
                    label: '合计', value: '${totalKm.toStringAsFixed(1)} km'),
                for (final ride in rides.take(4))
                  _InfoRow(
                    label: '',
                    value: '· ${ride.fileName}（${ride.km.toStringAsFixed(1)} km）',
                  ),
                if (rides.length > 4)
                  _InfoRow(label: '', value: '· 还有 ${rides.length - 4} 个文件…'),
              ],
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                // 值一变就重建字段，避免 FormField 只在首帧读 initialValue
                key: ValueKey('import-bike-${selected.id}'),
                initialValue: selected.id,
                isExpanded: true,
                decoration: const InputDecoration(labelText: '记到哪辆车'),
                items: bikes
                    .map((bike) => DropdownMenuItem(
                          value: bike.id,
                          child: Text(
                            bike.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ))
                    .toList(),
                onChanged: (id) {
                  if (id == null) return;
                  setDialogState(() {
                    selected = bikes.firstWhere((b) => b.id == id);
                  });
                },
              ),
              const SizedBox(height: 10),
              Text(
                '里程会加到「${selected.displayName}」并摊到它的保养项；'
                '同一个文件重复导入会被跳过。导入错了可以在「骑行记录」里改或删。',
                style: const TextStyle(
                    fontSize: AppTheme.fsMeta, color: AppTheme.textSecondary),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, selected),
              child: Text(rides.length > 1 ? '导入 ${rides.length} 条' : '导入'),
            ),
          ],
        );
      },
    ),
  );
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;

  const _InfoRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 48,
            child: Text(label,
                style: const TextStyle(
                    fontSize: AppTheme.fsMeta, color: AppTheme.textSecondary)),
          ),
          Expanded(
            child: Text(
              value,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: AppTheme.fsMeta, color: AppTheme.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}

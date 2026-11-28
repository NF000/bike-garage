import 'package:flutter/material.dart';

import '../fmt.dart';
import '../models.dart';
import '../ride_import.dart';
import '../theme.dart';

/// 导入前的确认弹窗：先给用户看清「解析出了什么」，再选记到哪辆车。
///
/// 只做确认，不写数据——落盘由 AppActions.importRide 负责。
Future<Bike?> showImportRideDialog(
  BuildContext context, {
  required ImportedRide ride,
  required List<Bike> bikes,
  String? preferredBikeId,
}) {
  if (bikes.isEmpty) return Future<Bike?>.value(null);
  var selected = bikes.first;
  if (preferredBikeId != null) {
    for (final bike in bikes) {
      if (bike.id == preferredBikeId) {
        selected = bike;
        break;
      }
    }
  }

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
              _InfoRow(label: '文件', value: ride.fileName),
              _InfoRow(label: '格式', value: ride.formatLabel),
              _InfoRow(
                label: '日期',
                value: ride.startedAt == null
                    ? '文件里没有时间，按今天记'
                    : fmtDateTime(ride.startedAt!),
              ),
              _InfoRow(
                label: '距离',
                value: '${ride.km.toStringAsFixed(1)} km'
                    '${ride.roundedKm == ride.km ? '' : '（按 ${ride.roundedKm} km 记）'}',
              ),
              if (ride.sport != null && ride.sport!.isNotEmpty)
                _InfoRow(label: '类型', value: ride.sport!),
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
                '同一个文件重复导入会被跳过。',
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
              child: const Text('导入'),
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

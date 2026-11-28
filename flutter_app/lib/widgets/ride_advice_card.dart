import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../ai_advice.dart';
import '../providers.dart';
import '../theme.dart';

/// 骑行建议卡片：有配置走 AI，无配置走本地规则兜底。
/// 纯展示组件，AI 失败时自动降级到本地建议，不打断用户。
class RideAdviceCard extends ConsumerStatefulWidget {
  final RideSummary summary;
  const RideAdviceCard({required this.summary, super.key});

  @override
  ConsumerState<RideAdviceCard> createState() => _RideAdviceCardState();
}

class _RideAdviceCardState extends ConsumerState<RideAdviceCard> {
  late String _text;
  bool _isAi = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _text = localRideAdvice(widget.summary); // 先用本地兜底填充，无空白期
    _loadAi();
  }

  Future<void> _loadAi() async {
    final config = await ref.read(lookupConfigProvider.future);
    if (!config.isReady) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final advice = await RideAdviceService.fetch(
        config: config,
        summary: widget.summary,
      );
      if (advice != null && mounted) {
        setState(() {
          _text = advice;
          _isAi = true;
          _loading = false;
        });
        return;
      }
    } on RideAdviceException {
      // AI 失败静默降级到本地建议，不弹错、不打断
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(LucideIcons.lightbulb, size: 20, color: AppTheme.warning),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text('骑行建议', style: AppTheme.sectionTitle),
                    if (_loading)
                      Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: AppTheme.primary),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(_text,
                    style: const TextStyle(
                        fontSize: AppTheme.fsMeta,
                        color: AppTheme.textSecondary,
                        height: 1.5)),
                const SizedBox(height: 6),
                Text(_isAi ? '由 AI 生成' : '基于本地规则',
                    style: const TextStyle(
                        fontSize: 11, color: AppTheme.textHint)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

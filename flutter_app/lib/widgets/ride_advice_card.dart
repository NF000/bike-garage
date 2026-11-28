import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../ai_advice.dart';
import '../providers.dart';
import '../theme.dart';

/// 骑行建议卡片：**默认只给本地规则建议，不联网**。
///
/// 隐私口径：统计页一打开就自动请求大模型，会把累计里程 / 本月里程 / 次数 /
/// 各车名字发给用户配置的服务商，与「不点就不联网」的承诺冲突，还会每次都计费。
/// 现在只有用户点「让 AI 分析」才会发一次请求；AI 不可用或失败时保留本地建议，
/// 不弹错、不打断。
class RideAdviceCard extends ConsumerStatefulWidget {
  final RideSummary summary;
  const RideAdviceCard({required this.summary, super.key});

  @override
  ConsumerState<RideAdviceCard> createState() => _RideAdviceCardState();
}

class _RideAdviceCardState extends ConsumerState<RideAdviceCard> {
  late String _text = localRideAdvice(widget.summary);
  bool _isAi = false;
  bool _loading = false;
  bool _failed = false;

  @override
  void didUpdateWidget(RideAdviceCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 骑行数据变了，之前那条 AI 建议已经对不上当前数字，退回本地规则，
    // 避免「建议说本月 30 km，页面显示 300 km」这种自相矛盾。
    if (oldWidget.summary.toPromptText() != widget.summary.toPromptText()) {
      setState(() {
        _text = localRideAdvice(widget.summary);
        _isAi = false;
        _failed = false;
      });
    }
  }

  Future<void> _askAi() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final config = await ref.read(lookupConfigProvider.future);
      final advice = await RideAdviceService.fetch(
        config: config,
        summary: widget.summary,
      );
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (advice != null && advice.isNotEmpty) {
          _text = advice;
          _isAi = true;
        } else {
          _failed = true;
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final configReady = ref.watch(lookupConfigProvider).value?.isReady ?? false;
    // 没配置服务时不给按钮：点了必然失败，不如直接展示本地建议。
    final canAsk = configReady && !_loading;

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
                      const Padding(
                        padding: EdgeInsets.only(left: 8),
                        child: SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: AppTheme.primary),
                        ),
                      ),
                    const Spacer(),
                    if (configReady)
                      TextButton(
                        onPressed: canAsk ? _askAi : null,
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding:
                              const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        child: Text(_isAi ? '重新分析' : '让 AI 分析'),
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
                Text(
                  _isAi
                      ? '由 AI 生成 · 只发送里程聚合数字，不含位置与车架号'
                      : (_failed
                          ? 'AI 暂时不可用，以上为本地规则建议'
                          : '基于本地规则 · 未联网'),
                  style: const TextStyle(
                      fontSize: 11, color: AppTheme.textHint),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

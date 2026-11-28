import 'package:flutter/material.dart';

import '../theme.dart';

/// 应用内隐私与权限说明。
/// 与 README「隐私说明」保持同一口径：无账号、默认离线、唯一联网点、密钥不进包。
class PrivacyScreen extends StatelessWidget {
  const PrivacyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('隐私与权限说明')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: const [
          _Section(
            title: '一句话',
            body: '这是一个本地优先的单机 App：没有账号、没有云同步、没有自建服务器。'
                '你的车库数据只存在这台手机的应用私有目录里。',
          ),
          _Section(
            title: '哪些功能完全离线',
            body: '车型目录、车库管理（新增 / 编辑 / 删除）、车辆图片、骑行记录、'
                '按里程保养、统计、桌面小组件——全部离线可用，不发起任何网络请求。'
                '导入码表文件（GPX / TCX / FIT）也只在本地解析：只读你选中的那个文件，'
                '不申请定位权限、不上传、不留副本。',
          ),
          _Section(
            title: '会联网的两处，都必须你主动点',
            body: '（1）添加 / 编辑页的「联网查参数」——向你填的服务端发一次 HTTPS 请求；'
                '（2）车库统计页的「让 AI 分析」——同样发一次，内容只有累计/本月里程、'
                '骑行次数和各车型号，不含位置、车架号等。两处都调用 OpenAI 兼容的 '
                '/chat/completions；不点这两个按钮就完全不联网，AI 建议默认走本地规则。'
                '调用会产生你所在服务商的费用，模型返回的内容可能与实车有出入，'
                '采用前请核对。',
          ),
          _Section(
            title: '密钥存在哪',
            body: 'API Key 以明文存在手机应用私有目录的 lookup_config.json 里。'
                '它不写进代码、不打包进 APK、不进版本库，也不进导出的备份包。'
                'Android 应用私有目录按 UID 隔离，其他 App 读不到。',
          ),
          _Section(
            title: '系统备份与换机迁移',
            body: '联网密钥在 Android 11 及以下通过 fullBackupContent、在 Android 12+ '
                '通过 dataExtractionRules（云备份与设备间直传 D2D 两段）显式排除，'
                '不会随系统云备份或换机直传流出设备。车库数据本身允许系统备份；'
                '如需换机手动迁移，请用「我的 → 导出 / 导入备份」。',
          ),
          _Section(
            title: '导出的备份包含什么',
            body: '车辆、骑行、保养 JSON 与你上传的图片，打成 zip 后交给系统分享，'
                '由你决定存到哪里（网盘 / 发给自己 / 本地文件）。App 不上传任何数据。'
                '备份包不含联网密钥；导入采用「合并不覆盖」，不会回退本机已有里程。',
          ),
          _Section(
            title: '申请了哪些权限',
            body: 'INTERNET：仅用于上面那一个联网查询功能。\n'
                'WAKE_LOCK / ACCESS_NETWORK_STATE / RECEIVE_BOOT_COMPLETED / '
                'FOREGROUND_SERVICE：由桌面小组件依赖的 home_widget（WorkManager）'
                '合并进来，用于按系统调度刷新组件，不会后台上传数据、不会持续定位。\n'
                'App 不申请定位、通讯录、短信、相机等权限；添加车辆图片走系统相册选择。',
          ),
          SizedBox(height: 24),
          Center(
            child: Text(
              '自行车车库 · 数据留在你自己的手机上',
              style: TextStyle(fontSize: AppTheme.fsMeta, color: AppTheme.textSecondary),
            ),
          ),
          SizedBox(height: 24),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final String body;

  const _Section({required this.title, required this.body});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: AppTheme.sectionTitle),
            const SizedBox(height: 8),
            Text(body,
                style: const TextStyle(fontSize: AppTheme.fsMeta, height: 1.6)),
          ],
        ),
      ),
    );
  }
}

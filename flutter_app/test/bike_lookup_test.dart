import 'package:bike_garage/bike_lookup.dart';
import 'package:bike_garage/lookup_config.dart';
import 'package:bike_garage/web_search.dart';
import 'package:flutter_test/flutter_test.dart';

/// 联网查参数的请求体契约测试。
/// 重点锁定 DeepSeek V4 的 thinking 兼容处理：默认思考会把 max_tokens
/// 吃光导致 content 为空（真机「模型没有返回内容」报错的根因）。
void main() {
  final messages = [
    {'role': 'user', 'content': '你好'},
  ];

  group('buildChatRequestBody', () {
    test('DeepSeek 域名 + deepseek 模型：关闭 thinking', () {
      final config = LookupConfig(
        baseUrl: 'https://api.deepseek.com/v1',
        apiKey: 'sk-test',
        model: 'deepseek-flash',
      );
      final body = BikeLookupService.buildChatRequestBody(
        config,
        messages,
        uri: Uri.parse('https://api.deepseek.com/v1/chat/completions'),
        maxTokens: 16,
      );
      expect(body['thinking'], {'type': 'disabled'});
      expect(body['max_tokens'], 16);
      expect(body['model'], 'deepseek-flash');
      expect(body['temperature'], 0.1);
      expect(body['stream'], false);
    });

    test('模型名是 deepseek 但域名是中转：也关闭 thinking', () {
      final config = LookupConfig(
        baseUrl: 'https://proxy.example.com/v1',
        apiKey: 'sk-test',
        model: 'deepseek-v4-pro',
      );
      final body = BikeLookupService.buildChatRequestBody(
        config,
        messages,
        uri: Uri.parse('https://proxy.example.com/v1/chat/completions'),
      );
      expect(body['thinking'], {'type': 'disabled'});
    });

    test('其它服务商不带 thinking 私有字段', () {
      for (final preset in kLookupPresets) {
        if (preset.name == 'DeepSeek' || preset.name == '自定义') continue;
        final config = LookupConfig(
          baseUrl: preset.baseUrl,
          apiKey: 'sk-test',
          model: preset.model,
        );
        final body = BikeLookupService.buildChatRequestBody(
          config,
          messages,
          uri: Uri.parse('${preset.baseUrl}/chat/completions'),
        );
        expect(body.containsKey('thinking'), isFalse,
            reason: '${preset.name} 不该收到 DeepSeek 私有字段');
        expect(body['model'], preset.model);
      }
    });
  });
  _lookupEnhancementTests();
}

/// 检索增强：请求体、资料拼装、置信度解析的纯函数契约。
void _lookupEnhancementTests() {
  group('Tavily 搜索请求体', () {
    test('带上车型关键词与中文站点偏好，不拉完整 HTML', () {
      final body = buildSearchRequest('VOOK', 'ONE');
      expect(body['query'], contains('VOOK'));
      expect(body['query'], contains('ONE'));
      expect(body['query'], contains('参数'));
      expect(body['search_depth'], 'basic');
      expect(body['max_results'], 5);
      expect(body['include_answer'], isFalse);
      expect(body['include_raw_content'], isFalse);
      expect(body['language'], 'zh-cn');
    });
  });

  group('资料拼装', () {
    test('每条来源带编号与 URL，并写明只依据资料提取', () {
      final sources = [
        WebSource(
            id: 1,
            title: 'VOOK ONE 官网',
            url: 'https://vookbikes.com/blogs/product-news/vook-one',
            content: '8.3kg, 6069 aluminum frame',
            score: 0.9),
      ];
      final prompt = buildSourcesPrompt(sources, brand: 'VOOK', model: 'ONE');
      expect(prompt, contains('【本次只查询：VOOK ONE】'));
      expect(prompt, contains('[1]'));
      expect(prompt, contains('vookbikes.com'));
      expect(prompt, contains('只允许依据上述资料'));
    });

    test('超长正文被截断，避免提示词膨胀', () {
      final source = WebSource.fromJson(
        {'title': 't', 'url': 'https://x.com', 'content': 'a' * 5000, 'score': 1},
        1,
      );
      expect(source.content.length, lessThanOrEqualTo(WebSource.maxContentChars + 1));
      expect(source.isValid, isTrue);
    });

    test('无 URL 或空正文的来源被过滤', () {
      final s = WebSource.fromJson({'title': 't', 'url': '', 'content': 'x'}, 1);
      expect(s.isValid, isFalse);
    });
  });

  group('置信度与来源解析', () {
    test('解析带对象的 specs：value / source / confidence', () {
      final s = BikeSuggestion.fromJson({
        'brand': 'VOOK',
        'model': 'ONE',
        'category': '公路车',
        'specs': {
          '车架': {'value': '6069铝合金', 'source': 1, 'confidence': 'high'},
          '变速': {'value': 'IPK 13速', 'source': 2, 'confidence': 'low'},
        },
        'confidence': 'medium',
      });
      expect(s.specs['车架'], '6069铝合金');
      expect(s.facts['车架']!.source, 1);
      expect(s.facts['车架']!.isLowFor(true), isFalse);
      expect(s.facts['变速']!.isLowFor(true), isTrue);
      expect(s.confidence, 'medium');
    });

    test('兼容旧字符串 specs：降级模式下不因 source=0 全判低可信', () {
      final s = BikeSuggestion.fromJson({
        'brand': 'VOOK',
        'model': 'ONE',
        'specs': {'车架': '6069铝合金'},
      });
      expect(s.specs['车架'], '6069铝合金');
      expect(s.facts['车架']!.isLowFor(false), isFalse);
      expect(s.facts['车架']!.isLowFor(true), isTrue);
    });

    test('检索来源以真实检索结果为准，不信任模型编造的 URL', () {
      final real = [
        WebSource(id: 1, title: '真实', url: 'https://real.com', content: 'x', score: 1)
      ];
      final s = BikeSuggestion.fromJson(
        {
          'specs': {},
          'sources': [{'title': '编造', 'url': 'https://fake.com'}],
        },
        searchSources: real,
        usedSearch: true,
      );
      expect(s.sources.length, 1);
      expect(s.sources.first.url, 'https://real.com');
      expect(s.usedSearch, isTrue);
    });
  });

  group('配置兼容', () {
    test('老配置没有 searchApiKey 时按空字符串读取', () {
      final c = LookupConfig.fromJson({
        'baseUrl': 'https://api.deepseek.com/v1',
        'apiKey': 'sk-x',
        'model': 'deepseek-flash',
      });
      expect(c.searchApiKey, '');
      expect(c.isSearchReady, isFalse);
      expect(c.toJson()['searchApiKey'], '');
    });
  });
}

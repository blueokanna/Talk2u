import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talk2u/src/services/companion_lookup.dart';
import 'package:talk2u/src/services/offline_speech_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('only a requested read can supply external arguments', () async {
    for (final message in [
      '别上网查这个',
      '昨天我搜索了资料',
      '搜索引擎是怎么工作的？',
      '打开摄像头',
      '帮我卸载游戏',
    ]) {
      expect(
        await CompanionLookup.resolve(
          message,
          (_, _) => fail('Unrequested lookup'),
        ),
        isNull,
      );
    }
    expect(CompanionLookup.requestsWrite('帮我卸载游戏'), isTrue);
    const question = '能帮我去网上找一找 Cubism 的资料吗';
    for (final invalid in [
      '{"url":"http://localhost"}',
      '{"query":"old chat content"}',
      '{"query":"Cubism","tool":"send"}',
      'not json',
    ]) {
      expect(
        await CompanionLookup.resolve(question, (_, _) async => invalid),
        isNull,
      );
    }
    final read = await CompanionLookup.resolve(
      question,
      (_, _) async => '{"query":"Cubism"}',
    );
    expect(read!.query, 'Cubism');
    expect((await CompanionLookup.resolve(question, null))?.query, 'Cubism');
    expect((await read.run(disconnected: true)).sources, isEmpty);
    expect((await read.run(disconnected: true)).message, contains('offline'));
  });

  test('launcher queries stay local even when disconnected', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('talk2u/app_lookup');
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'findLauncherApps');
      expect(call.arguments, {'query': 'Talk2U'});
      return {
        'matched': 1,
        'apps': [
          {'name': 'Talk2U', 'version': '1.0.6'},
        ],
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final lookup = CompanionLookup.fromUser('我手机上的Talk2U是什么版本？')!;
    final evidence = await lookup.run(disconnected: true);
    expect(evidence.data, contains('1.0.6'));
    expect(CompanionLookup.fromUser('手机上有哪些应用')!.query, isEmpty);
    expect(
      CompanionLookup.fromUser('Is Talk2U installed on my phone?')!.query,
      'Talk2U',
    );
    expect(
      CompanionLookup.fromUser(
        'Can you check if Talk2U is installed on my phone?',
      )!.query,
      'Talk2U',
    );
  });

  test(
    'a quoted web search keeps separators and negative words in its query',
    () {
      const request =
          'Search online for "Cubism; getting started without code"';
      expect(
        CompanionLookup.quotedWebQuery(request)?.query,
        'Cubism; getting started without code',
      );
      expect(
        CompanionLookup.quotedWebQuery('$request; search online for "Other"'),
        isNull,
      );
    },
  );

  test('a feed can supply snippets and source links only', () {
    final evidence = CompanionLookup.parseSearchResults(
      '<rss><channel>'
      '<item><link>intent://camera</link><title>camera</title></item>'
      '<item><link>https://example.org/article</link><title>Result</title><description>Text from the page</description></item>'
      '</channel></rss>',
    );
    expect(evidence.sources.map((uri) => uri.host), ['example.org']);
    expect(evidence.data, contains('Text from the page'));
    expect(evidence.data, isNot(contains('camera')));
    final reply = '查到了。\n\n<${evidence.sources.single}>';
    expect(OfflineSpeechService.prepareSpeech(reply).spokenText, '查到了。');
  });
}

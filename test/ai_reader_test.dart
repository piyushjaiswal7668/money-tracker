import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:money_tracker/services/ai_reader.dart';
import 'package:money_tracker/services/secrets.dart';

final Uint8List png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0, 0, 0, 0]);

String claudeReply(String text, {String stop = 'end_turn'}) => jsonEncode({
  'content': [
    {'type': 'text', 'text': text},
  ],
  'stop_reason': stop,
});

void main() {
  group('parseAiHoldings', () {
    test('a clean JSON array', () {
      final r = parseAiHoldings(
        '[{"name":"INFY","type":"Stocks","units":5,"avgPrice":1500,"currentPrice":1600,"invested":7500,"currentValue":8000}]',
      )!;
      expect(r.single.name, 'INFY');
      expect(r.single.units, 5);
      expect(r.single.currentValue, 8000);
    });

    test('wrapped in prose and a code fence, with ₹ and commas', () {
      final r = parseAiHoldings(
        'Here you go:\n```json\n[{"name":"ULIP 1","invested":"₹1,20,000","currentValue":"1,32,500.50"}]\n```\nDone.',
      )!;
      expect(r.single.invested, 120000);
      expect(r.single.currentValue, 132500.5);
    });

    test('a {"holdings": [...]} object', () {
      expect(
        parseAiHoldings('{"holdings":[{"name":"A","currentValue":10}]}')!
            .single
            .name,
        'A',
      );
    });

    test('nothing readable gives null; an empty list gives []', () {
      expect(parseAiHoldings('Sorry, I can’t see any holdings.'), isNull);
      expect(parseAiHoldings('[]'), isEmpty);
      expect(parseAiHoldings('[{"bad": true}'), isNull);
    });
  });

  group('AiReader', () {
    late MemorySecretStore secrets;
    late int calls;
    late http.Request? last;

    AiReader reader(http.Response Function(http.Request) respond) => AiReader(
      secrets: secrets,
      httpClient: MockClient((req) async {
        calls++;
        last = req;
        return respond(req);
      }),
    );

    setUp(() {
      secrets = MemorySecretStore();
      calls = 0;
      last = null;
    });

    const on = AiConfig(
      enabled: true,
      provider: AiProvider.anthropic,
      model: 'claude-opus-5-5',
    );
    const off = AiConfig(
      enabled: false,
      provider: AiProvider.anthropic,
      model: 'claude-opus-5-5',
    );

    test('no request at all when AI is off or there is no key', () async {
      final r = reader((_) => http.Response('[]', 200));
      await expectLater(
        r.readHoldings(png, on),
        throwsA(
          isA<AiError>().having((e) => e.kind, 'kind', AiErrorKind.notEnabled),
        ),
      );
      await secrets.write(SecretKeys.aiKey, 'sk-ant-xxxxxxxxxxxxxxxxxxxx');
      await expectLater(
        r.readHoldings(png, off),
        throwsA(
          isA<AiError>().having((e) => e.kind, 'kind', AiErrorKind.notEnabled),
        ),
      );
      expect(calls, 0);
    });

    test('Anthropic request: image, effort, fallback, headers', () async {
      await secrets.write(SecretKeys.aiKey, 'sk-ant-key-123456789012345');
      final r = reader(
        (_) =>
            http.Response(claudeReply('[{"name":"A","currentValue":5}]'), 200),
      );
      final rows = await r.readHoldings(png, on);
      expect(rows.single.name, 'A');
      expect(calls, 1);
      expect(last!.url.toString(), 'https://api.anthropic.com/v1/messages');
      expect(last!.headers['x-api-key'], 'sk-ant-key-123456789012345');
      expect(
        last!.headers['anthropic-beta'],
        'server-side-fallback-2026-07-01',
      );
      final body = jsonDecode(last!.body) as Map<String, dynamic>;
      expect(body['model'], 'claude-opus-5-5');
      expect(body['fallbacks'], 'default');
      expect((body['output_config'] as Map)['effort'], 'low');
      final content =
          ((body['messages'] as List).single as Map)['content'] as List;
      expect(
        ((content.first as Map)['source'] as Map)['media_type'],
        'image/png',
      );
    });

    test('OpenAI request uses the Responses API with an input_image', () async {
      await secrets.write(
        SecretKeys.aiKey,
        'sk-proj-abcdefghijklmnopqrstuvwxyz',
      );
      final r = reader(
        (_) => http.Response(
          jsonEncode({
            'output': [
              {
                'type': 'message',
                'content': [
                  {
                    'type': 'output_text',
                    'text': '[{"name":"B","invested":1}]',
                  },
                ],
              },
            ],
          }),
          200,
        ),
      );
      final rows = await r.readHoldings(
        png,
        const AiConfig(
          enabled: true,
          provider: AiProvider.openai,
          model: 'gpt-6.3-astra',
        ),
      );
      expect(rows.single.name, 'B');
      expect(last!.url.toString(), 'https://api.openai.com/v1/responses');
      expect(
        last!.headers['Authorization'] ?? last!.headers['authorization'],
        'Bearer sk-proj-abcdefghijklmnopqrstuvwxyz',
      );
      expect(last!.body, contains('input_image'));
      expect(last!.body, contains('data:image/png;base64,'));
    });

    test('errors map to plain messages', () async {
      await secrets.write(SecretKeys.aiKey, 'sk-ant-key-123456789012345');
      Future<AiErrorKind> kind(int status, String body) async {
        try {
          await reader((_) => http.Response(body, status))
              .readHoldings(png, on);
        } on AiError catch (e) {
          expect(e.message, isNotEmpty);
          expect(e.message, isNot(contains('sk-ant')));
          return e.kind;
        }
        fail('no error');
      }

      expect(await kind(401, '{}'), AiErrorKind.badKey);
      expect(await kind(402, '{}'), AiErrorKind.noCredit);
      expect(
        await kind(429, '{"error":{"code":"insufficient_quota"}}'),
        AiErrorKind.noCredit,
      );
      expect(await kind(429, '{}'), AiErrorKind.rateLimit);
      expect(
        await kind(200, claudeReply('', stop: 'refusal')),
        AiErrorKind.unreadable,
      );
      expect(await kind(200, claudeReply('no idea')), AiErrorKind.unreadable);
    });

    test('offline is reported as offline', () async {
      await secrets.write(SecretKeys.aiKey, 'sk-ant-key-123456789012345');
      final r = AiReader(
        secrets: secrets,
        httpClient: MockClient(
          (_) async => throw http.ClientException('no network'),
        ),
      );
      await expectLater(
        r.readHoldings(png, on),
        throwsA(
          isA<AiError>().having((e) => e.kind, 'kind', AiErrorKind.offline),
        ),
      );
    });

    test('the key is shown masked to its last 4 characters', () {
      expect(maskSecret('sk-ant-abcdefWXYZ'), '••••WXYZ');
    });
  });
}

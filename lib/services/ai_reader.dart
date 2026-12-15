/// NETWORK CODE (1 of 2). Optional "Read with AI" with the user's own key.
///
/// A request is sent only when all three hold: the user saved a key, turned
/// AI reading on, and tapped "Read with AI" (or "Test key"). The screenshot
/// goes straight to the chosen provider; there is no server of ours.
/// The key is read from secure storage and is never logged or stored
/// anywhere else.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'holdings_parser.dart';
import 'secrets.dart';

enum AiProvider { anthropic, openai }

class AiModelOption {
  const AiModelOption(this.id, this.label);
  final String id;
  final String label;
}

/// Model choices, checked against each provider's docs (Dec 2026).
const Map<AiProvider, List<AiModelOption>> aiModels = {
  AiProvider.anthropic: [
    AiModelOption('claude-opus-5-5', 'Claude Opus 5.5 (recommended)'),
    AiModelOption('claude-sonnet-5-5', 'Claude Sonnet 5.5 (cheaper)'),
    AiModelOption('claude-haiku-5-5', 'Claude Haiku 5.5 (cheapest)'),
  ],
  AiProvider.openai: [
    AiModelOption('gpt-6.3-astra', 'GPT-6.3 Astra (recommended)'),
    AiModelOption('gpt-6.1-terra', 'GPT-6.1 Terra (cheaper)'),
    AiModelOption('gpt-6-luna', 'GPT-6 Luna (cheapest)'),
  ],
};

const Map<AiProvider, String> aiProviderNames = {
  AiProvider.anthropic: 'Anthropic (Claude)',
  AiProvider.openai: 'OpenAI (ChatGPT)',
};

const Map<AiProvider, String> aiKeyUrls = {
  AiProvider.anthropic: 'https://platform.claude.com/settings/keys',
  AiProvider.openai: 'https://platform.openai.com/api-keys',
};

const Map<AiProvider, String> aiLimitUrls = {
  AiProvider.anthropic: 'https://platform.claude.com/settings/limits',
  AiProvider.openai: 'https://platform.openai.com/settings/organization/limits',
};

String defaultModel(AiProvider p) => aiModels[p]!.first.id;

enum AiErrorKind {
  badKey,
  noCredit,
  rateLimit,
  offline,
  timeout,
  unreadable,
  notEnabled,
  other,
}

class AiError implements Exception {
  AiError(this.kind, [this.detail]);
  final AiErrorKind kind;
  final String? detail;

  /// Plain words for the user. Never includes the key or the request.
  String get message => switch (kind) {
    AiErrorKind.badKey => 'The provider rejected your key. Check it in Settings → AI screenshot reading.',
    AiErrorKind.noCredit => 'Your AI account is out of credit or hit its spending limit. Add credit on the provider\'s site.',
    AiErrorKind.rateLimit =>
      'Too many requests right now. Wait a minute and try again.',
    AiErrorKind.offline => "You're offline. Connect to the internet, or read the screenshot offline.",
    AiErrorKind.timeout =>
      'The AI took longer than 60 seconds. Try again, or read it offline.',
    AiErrorKind.unreadable =>
      "The AI's reply couldn't be read. Try again, or read it offline.",
    AiErrorKind.notEnabled =>
      'AI reading is off. Turn it on in Settings first.',
    AiErrorKind.other =>
      'The AI request failed${detail != null ? ' ($detail)' : ''}. Try reading it offline.',
  };

  @override
  String toString() => 'AiError($kind)';
}

/// The strict prompt. Asks for a JSON array only, with null for anything not
/// visible.
const String aiPrompt = '''This image is a screenshot from an Indian investment app or statement: a ULIP fund statement, a stock broker's holdings page, or a mutual fund app. Read every holding that is visible.
Reply with only a JSON array, one object per holding, and nothing else:
{"name": string, "type": "ULIP" | "Stocks" | "SIP / Mutual fund" | "Other", "units": number or null, "avgPrice": number or null, "currentPrice": number or null, "invested": number or null, "currentValue": number or null}
- avgPrice is the average buy price, or purchase NAV, per unit or share.
- currentPrice is the current price, LTP or current NAV per unit or share.
- invested is the total amount invested; currentValue is the total current value.
Write plain numbers in rupees, with no commas and no ₹ sign. Use null for anything not visible; never guess. If no holdings are visible, reply [].''';

class AiConfig {
  const AiConfig({
    required this.enabled,
    required this.provider,
    required this.model,
  });
  final bool enabled;
  final AiProvider provider;
  final String model;
}

class AiReader {
  AiReader({required this.secrets, this.httpClient});
  final SecretStore secrets;
  final http.Client? httpClient;

  static const Duration timeout = Duration(seconds: 60);

  /// Reads holdings from [image]. Throws [AiError].
  Future<List<Holding>> readHoldings(Uint8List image, AiConfig cfg) async {
    final key = await _keyOrThrow(cfg);
    final reply = await _send(
      cfg,
      key,
      image: image,
      prompt: aiPrompt,
      maxTokens: 8000,
    );
    final rows = parseAiHoldings(reply);
    if (rows == null) throw AiError(AiErrorKind.unreadable);
    return rows;
  }

  /// Sends a tiny text-only request to check the key works.
  Future<void> testKey(AiConfig cfg) async {
    final key = await _keyOrThrow(cfg, requireEnabled: false);
    await _send(cfg, key, prompt: 'Reply with the word OK.', maxTokens: 2000);
  }

  Future<String> _keyOrThrow(AiConfig cfg, {bool requireEnabled = true}) async {
    if (requireEnabled && !cfg.enabled) throw AiError(AiErrorKind.notEnabled);
    final key = (await secrets.read(SecretKeys.aiKey))?.trim();
    if (key == null || key.isEmpty) throw AiError(AiErrorKind.notEnabled);
    return key;
  }

  Future<String> _send(
    AiConfig cfg,
    String key, {
    Uint8List? image,
    required String prompt,
    required int maxTokens,
  }) async {
    final client = httpClient ?? http.Client();
    try {
      final req = cfg.provider == AiProvider.anthropic
          ? _anthropicRequest(cfg.model, key, image, prompt, maxTokens)
          : _openAiRequest(cfg.model, key, image, prompt, maxTokens);
      final res = await client
          .post(req.url, headers: req.headers, body: req.body)
          .timeout(timeout);
      _throwForStatus(res);
      final text = cfg.provider == AiProvider.anthropic
          ? _anthropicText(res.body)
          : _openAiText(res.body);
      if (text == null) throw AiError(AiErrorKind.unreadable);
      return text;
    } on TimeoutException {
      throw AiError(AiErrorKind.timeout);
    } on SocketException {
      throw AiError(AiErrorKind.offline);
    } on http.ClientException {
      throw AiError(AiErrorKind.offline);
    } finally {
      if (httpClient == null) client.close();
    }
  }

  void _throwForStatus(http.Response res) {
    final s = res.statusCode;
    if (s >= 200 && s < 300) return;
    String? type;
    try {
      final j = jsonDecode(res.body);
      if (j is Map && j['error'] is Map) {
        final e = j['error'] as Map;
        type = (e['type'] ?? e['code'])?.toString();
      }
    } catch (_) {}
    if (s == 401 || s == 403) throw AiError(AiErrorKind.badKey);
    if (s == 402) throw AiError(AiErrorKind.noCredit);
    if (s == 429) {
      // OpenAI uses 429 "insufficient_quota" for no credit.
      if (type == 'insufficient_quota') throw AiError(AiErrorKind.noCredit);
      throw AiError(AiErrorKind.rateLimit);
    }
    if (s == 400 && (type?.contains('credit') ?? false)) {
      throw AiError(AiErrorKind.noCredit);
    }
    throw AiError(AiErrorKind.other, 'error $s');
  }
}

class _Req {
  _Req(this.url, this.headers, this.body);
  final Uri url;
  final Map<String, String> headers;
  final String body;
}

String imageMediaType(Uint8List b) {
  if (b.length > 4 && b[0] == 0x89 && b[1] == 0x50) return 'image/png';
  if (b.length > 12 &&
      b[8] == 0x57 &&
      b[9] == 0x45 &&
      b[10] == 0x42 &&
      b[11] == 0x50) {
    return 'image/webp';
  }
  if (b.length > 3 && b[0] == 0x47 && b[1] == 0x49) return 'image/gif';
  return 'image/jpeg';
}

/// Models that accept `output_config.effort` and the server-side fallback.
const Set<String> _anthropicEffortModels = {
  'claude-opus-5-5',
  'claude-sonnet-5-5',
  'claude-haiku-5-5',
};
const Set<String> _anthropicFallbackModels = {
  'claude-opus-5-5',
  'claude-sonnet-5-5',
};

_Req _anthropicRequest(
  String model,
  String key,
  Uint8List? image,
  String prompt,
  int maxTokens,
) {
  final fallback = _anthropicFallbackModels.contains(model);
  final body = <String, Object?>{
    'model': model,
    'max_tokens': maxTokens,
    // Reading a screenshot is a simple extraction task.
    if (_anthropicEffortModels.contains(model))
      'output_config': {'effort': 'low'},
    // If a safety check declines, the API retries on a fallback model.
    if (fallback) 'fallbacks': 'default',
    'messages': [
      {
        'role': 'user',
        'content': [
          if (image != null)
            {
              'type': 'image',
              'source': {
                'type': 'base64',
                'media_type': imageMediaType(image),
                'data': base64Encode(image),
              },
            },
          {'type': 'text', 'text': prompt},
        ],
      },
    ],
  };
  return _Req(Uri.parse('https://api.anthropic.com/v1/messages'), {
    'x-api-key': key,
    'anthropic-version': '2026-10-21',
    if (fallback) 'anthropic-beta': 'server-side-fallback-2026-07-01',
    'content-type': 'application/json',
  }, jsonEncode(body));
}

String? _anthropicText(String raw) {
  try {
    final j = jsonDecode(raw);
    if (j is! Map) return null;
    if (j['stop_reason'] == 'refusal') return null;
    final content = j['content'];
    if (content is! List) return null;
    final parts = [
      for (final b in content)
        if (b is Map && b['type'] == 'text' && b['text'] is String)
          b['text'] as String,
    ];
    return parts.isEmpty ? null : parts.join('\n');
  } catch (_) {
    return null;
  }
}

_Req _openAiRequest(
  String model,
  String key,
  Uint8List? image,
  String prompt,
  int maxTokens,
) {
  final body = <String, Object?>{
    'model': model,
    'max_output_tokens': maxTokens,
    'input': [
      {
        'role': 'user',
        'content': [
          {'type': 'input_text', 'text': prompt},
          if (image != null)
            {
              'type': 'input_image',
              'image_url':
                  'data:${imageMediaType(image)};base64,${base64Encode(image)}',
              'detail': 'high',
            },
        ],
      },
    ],
  };
  return _Req(Uri.parse('https://api.openai.com/v1/responses'), {
    'Authorization': 'Bearer $key',
    'Content-Type': 'application/json',
  }, jsonEncode(body));
}

String? _openAiText(String raw) {
  try {
    final j = jsonDecode(raw);
    if (j is! Map) return null;
    if (j['output_text'] is String) return j['output_text'] as String;
    final out = j['output'];
    if (out is! List) return null;
    final parts = <String>[];
    for (final item in out) {
      if (item is Map && item['type'] == 'message' && item['content'] is List) {
        for (final c in item['content'] as List) {
          if (c is Map && c['text'] is String) parts.add(c['text'] as String);
        }
      }
    }
    return parts.isEmpty ? null : parts.join('\n');
  } catch (_) {
    return null;
  }
}

double? _aiNum(Object? v) {
  if (v == null) return null;
  if (v is num) return v > 0 && v.isFinite ? v.toDouble() : null;
  final s = v.toString().replaceAll(
    RegExp(r'₹|,|\s|rs\.?', caseSensitive: false),
    '',
  );
  final n = double.tryParse(s);
  return (n != null && n > 0 && n.isFinite) ? n : null;
}

/// Parses the AI reply defensively. Accepts a bare array, an array wrapped in
/// prose or ```json fences, or {"holdings": [...]}. Returns null if nothing
/// usable can be found (an empty array is valid and returns []).
List<Holding>? parseAiHoldings(String reply) {
  Object? decoded;
  var s = reply
      .trim()
      .replaceAll(RegExp(r'```(?:json)?', caseSensitive: false), '')
      .trim();
  try {
    decoded = jsonDecode(s);
  } catch (_) {
    final a = s.indexOf('['), b = s.lastIndexOf(']');
    if (a < 0 || b <= a) return null;
    s = s.substring(a, b + 1);
    try {
      decoded = jsonDecode(s);
    } catch (_) {
      return null;
    }
  }
  if (decoded is Map) {
    final inner = decoded['holdings'] ?? decoded['items'] ?? decoded['data'];
    decoded = inner;
  }
  if (decoded is! List) return null;
  const types = {'ULIP', 'Stocks', 'SIP / Mutual fund'};
  final out = <Holding>[];
  for (final r in decoded) {
    if (r is! Map) continue;
    final name = (r['name'] ?? '').toString().trim();
    if (name.isEmpty) continue;
    final type = r['type']?.toString();
    final h = Holding(
      name: name.length > 60 ? name.substring(0, 60) : name,
      type: types.contains(type) ? type! : 'Other',
      units: _aiNum(r['units']),
      avgPrice: _aiNum(r['avgPrice']),
      currentPrice: _aiNum(r['currentPrice']),
      invested: _aiNum(r['invested']),
      currentValue: _aiNum(r['currentValue']),
    )..complete();
    if (h.usable) out.add(h);
  }
  return out;
}

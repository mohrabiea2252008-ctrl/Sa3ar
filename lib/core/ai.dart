// Claude through the Supabase "ai" Edge Function (the key never ships in the app).
// The app runs the tool loop itself, because the live catalog lives on the phone.
import 'dart:async';
import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'cloud.dart';

class AiException implements Exception {
  final String message;
  const AiException(this.message);
  @override
  String toString() => message;
}

class AiReply {
  final List<Map<String, dynamic>> content;
  final String stopReason;
  const AiReply(this.content, this.stopReason);

  String get text => [
    for (final b in content)
      if (b['type'] == 'text') b['text'] as String,
  ].join('\n').trim();

  List<Map<String, dynamic>> get toolUses => [
    for (final b in content)
      if (b['type'] == 'tool_use') b,
  ];
}

/// One request to Claude. [format] is a JSON schema for structured output.
Future<AiReply> askClaude({
  String? system,
  required List<Map<String, dynamic>> messages,
  List<Map<String, dynamic>>? tools,
  Map<String, dynamic>? format,
  String effort = 'low',
  bool answerNow = false, // forbid tool calls: the model must reply in text
}) async {
  final c = cloud;
  if (c == null) {
    throw const AiException(
      'AI needs Supabase. Add your project keys in lib/core/config.dart.',
    );
  }
  try {
    final r = await c.functions
        .invoke(
          'ai',
          body: {
            if (system != null) 'system': system,
            'messages': messages,
            if (tools != null) 'tools': tools,
            if (format != null)
              'format': {'type': 'json_schema', 'schema': format},
            'effort': effort,
            if (answerNow) 'tool_choice': 'none',
          },
        )
        .timeout(const Duration(seconds: 120));
    final d = r.data is String ? jsonDecode(r.data as String) : r.data;
    final content = [
      for (final b in (d['content'] as List? ?? const []))
        Map<String, dynamic>.from(b as Map),
    ];
    return AiReply(content, d['stop_reason'] as String? ?? 'end_turn');
  } on FunctionException catch (e) {
    final msg = e.details is Map ? (e.details as Map)['error'] : null;
    throw AiException(
      e.status == 404
          ? 'The AI function is not deployed yet (supabase functions deploy ai).'
          : msg?.toString() ?? 'AI is unavailable right now (${e.status}).',
    );
  } on TimeoutException {
    throw const AiException('The AI took too long. Try again.');
  } on AiException {
    rethrow;
  } catch (_) {
    throw const AiException('No connection to the AI. Check your internet.');
  }
}

/// A function Claude may call; [run] returns anything JSON-encodable.
class AiTool {
  final String name, description;
  final Map<String, dynamic> schema;
  final FutureOr<Object?> Function(Map<String, dynamic> input) run;
  const AiTool(this.name, this.description, this.schema, this.run);

  Map<String, dynamic> get definition => {
    'name': name,
    'description': description,
    'input_schema': schema,
  };
}

/// Multi-turn chat with tools. Keeps Claude's content blocks exactly as returned
/// (thinking blocks must be passed back unchanged).
class AiAgent {
  final String system;
  final List<AiTool> tools;
  final List<Map<String, dynamic>> _history = [];
  AiAgent({required this.system, required this.tools});

  static const _maxMessages = 56; // the Edge Function accepts up to 60

  void reset() => _history.clear();

  /// Sends [text]; [onTool] fires as each tool runs (for the "thinking" UI).
  Future<String> send(String text, {void Function(String tool)? onTool}) async {
    if (_history.length > _maxMessages - 8) _history.clear(); // fresh chat
    final start = _history.length;
    _history.add({'role': 'user', 'content': text});
    final byName = {for (final t in tools) t.name: t};
    try {
      const steps = 5; // each step is one AI request; the free Gemini tier has a daily cap
      for (var step = 0; step < steps; step++) {
        final r = await askClaude(
          system: system,
          messages: _history,
          tools: [for (final t in tools) t.definition],
          // Last step: answer with what the tools found instead of searching on.
          answerNow: step == steps - 1,
        );
        _history.add({'role': 'assistant', 'content': r.content});
        if (r.stopReason == 'refusal') {
          return "I can't help with that one. Ask me about products, prices or PC builds.";
        }
        final uses = r.toolUses;
        if (r.stopReason != 'tool_use' || uses.isEmpty) {
          return r.text.isEmpty ? '…' : r.text;
        }
        final results = <Map<String, dynamic>>[];
        for (final u in uses) {
          final tool = byName[u['name']];
          onTool?.call(u['name'] as String);
          try {
            if (tool == null) throw StateError('unknown tool ${u['name']}');
            final out = await tool.run(
              Map<String, dynamic>.from(u['input'] as Map? ?? const {}),
            );
            results.add({
              'type': 'tool_result',
              'tool_use_id': u['id'],
              'content': jsonEncode(out),
            });
          } catch (e) {
            results.add({
              'type': 'tool_result',
              'tool_use_id': u['id'],
              'content': 'Error: $e',
              'is_error': true,
            });
          }
        }
        // All results of one turn go back in a single user message.
        _history.add({'role': 'user', 'content': results});
      }
      return 'That took too many steps. Try asking more specifically.';
    } catch (e) {
      // Drop the failed turn so the next message starts from a valid history.
      _history.removeRange(start, _history.length);
      rethrow;
    }
  }
}

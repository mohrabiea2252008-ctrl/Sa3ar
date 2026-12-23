// Gemini through the Supabase "ai" Edge Function (the key never ships in the app).
// The app runs the tool loop itself, because the live catalog lives on the phone.
import 'dart:async';
import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'cloud.dart';
import 'strings.dart';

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

/// One request to Gemini. [format] is a JSON schema for structured output.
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
    throw AiException(t('ai_off'));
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
          ? t('ai_unavailable')
          : e.status == 429
          ? t(msg.toString().contains('limit') ? 'ai_limit' : 'ai_busy')
          : t('ai_unavailable'),
    );
  } on TimeoutException {
    throw AiException(t('ai_slow'));
  } on AiException {
    rethrow;
  } catch (_) {
    throw AiException(t('ai_no_net'));
  }
}

/// A function Gemini may call; [run] returns anything JSON-encodable.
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

/// Multi-turn chat with tools. Keeps the AI's content blocks exactly as returned
/// (thinking blocks must be passed back unchanged).
class AiAgent {
  final String system;
  final List<AiTool> tools;
  final List<Map<String, dynamic>> _history = [];

  /// Sends the conversation; tests pass a fake one.
  late final Future<AiReply> Function(
    List<Map<String, dynamic>> messages, {
    required bool answerNow,
  })
  _ask;

  AiAgent({
    required this.system,
    required this.tools,
    Future<AiReply> Function(
      List<Map<String, dynamic>> messages, {
      required bool answerNow,
    })?
    ask,
  }) {
    _ask =
        ask ??
        (messages, {required answerNow}) => askClaude(
          system: system,
          messages: messages,
          tools: [for (final t in tools) t.definition],
          answerNow: answerNow,
        );
  }

  static const _maxMessages = 56; // the Edge Function accepts up to 60

  void reset() => _history.clear();

  /// Makes room for one more turn (up to 9 messages) by forgetting the oldest
  /// questions. A cut only falls on a typed question, so no tool result is left
  /// without its call.
  void _dropOldTurns() {
    while (_history.length > _maxMessages - 9) {
      final next = _history.indexWhere(
        (m) => m['role'] == 'user' && m['content'] is String,
        1,
      );
      if (next < 0) return _history.clear();
      _history.removeRange(0, next);
    }
  }

  /// Sends [text]; [onTool] fires as each tool runs (for the "thinking" UI).
  Future<String> send(String text, {void Function(String tool)? onTool}) async {
    _dropOldTurns();
    final start = _history.length;
    _history.add({'role': 'user', 'content': text});
    final byName = {for (final t in tools) t.name: t};
    try {
      var retried = false;
      const steps = 5; // each step is one AI request; the free Gemini tier has a daily cap
      for (var step = 0; step < steps; step++) {
        final r = await _ask(
          _history,
          // Last step: answer with what the tools found instead of searching on.
          answerNow: step == steps - 1,
        );
        if (r.stopReason == 'refusal') {
          // Nothing of a refused turn stays: an empty reply would make every later request invalid.
          _history.removeRange(start, _history.length);
          return t('ai_refused');
        }
        final uses = r.toolUses;
        if (r.text.isEmpty && uses.isEmpty) {
          // Gemini sometimes answers with nothing. Ask once more; storing the empty
          // reply would make every later request of this chat invalid.
          if (retried) throw AiException(t('ai_busy'));
          retried = true;
          step--;
          continue;
        }
        _history.add({'role': 'assistant', 'content': r.content});
        if (r.stopReason != 'tool_use' || uses.isEmpty) return r.text;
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
      _history.removeRange(start, _history.length); // ends without an answer
      return t('ai_steps');
    } catch (e) {
      // Drop the failed turn so the next message starts from a valid history.
      _history.removeRange(start, _history.length);
      rethrow;
    }
  }
}

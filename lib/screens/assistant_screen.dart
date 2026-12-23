// Chat with Sa3ar AI in a frosted sheet. Two chats live for the whole session:
// the shopping agent and the PC-builder agent.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/ai.dart';
import '../core/ai_tools.dart';
import '../core/share_build.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import '../widgets/ai_orb.dart';
import '../widgets/product_detail.dart' show openProduct;
import '../widgets/ambient.dart';

/// Root navigator, so AI tools can open screens from anywhere.
final rootNav = GlobalKey<NavigatorState>();

/// One conversation. The question in flight lives here, not in the sheet: the user
/// may close the sheet while the AI answers and find the answer when it reopens.
class AiChat extends ChangeNotifier {
  final AiAgent agent;
  final String titleKey, introKey;
  final List<String> suggestionKeys;
  final List<({bool user, String text, bool error})> lines = [];
  bool busy = false;
  String? tool; // what the AI is doing right now
  AiChat(this.agent, this.titleKey, this.introKey, this.suggestionKeys);

  Future<void> send(String text) async {
    text = text.trim();
    if (text.isEmpty || busy) return;
    lines.add((user: true, text: text, error: false));
    busy = true;
    tool = null;
    notifyListeners();
    try {
      final reply = await agent.send(
        text,
        onTool: (name) {
          tool = name;
          notifyListeners();
        },
      );
      lines.add((user: false, text: reply, error: false));
    } catch (e) {
      lines.add((user: false, text: '$e', error: true));
    }
    busy = false;
    notifyListeners();
  }

  void clear() {
    if (busy) return;
    lines.clear();
    agent.reset();
    notifyListeners();
  }
}

final shopChat = AiChat(
  shopAgent((p) {
    final ctx = rootNav.currentContext;
    if (ctx != null) openProduct(ctx, p);
  }),
  'ai_title',
  'ai_intro',
  const ['ai_sug_1', 'ai_sug_2', 'ai_sug_3'],
);

final builderChat = AiChat(
  builderAgent(),
  'ai_build_title',
  'ai_build_intro',
  const ['ai_bsug_1', 'ai_bsug_2', 'ai_bsug_3'],
);

Future<void> showAssistant(BuildContext context, AiChat chat) {
  return showModalBottomSheet<void>(
    context: context,
    sheetAnimationStyle: kSheetMotion,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.45),
    builder: (_) => DraggableScrollableSheet(
      initialChildSize: 0.9,
      minChildSize: 0.5,
      maxChildSize: 0.97,
      expand: false,
      builder: (ctx, scroll) => _ChatSheet(chat: chat, scroll: scroll),
    ),
  );
}

class _ChatSheet extends StatefulWidget {
  final AiChat chat;
  final ScrollController scroll;
  const _ChatSheet({required this.chat, required this.scroll});

  @override
  State<_ChatSheet> createState() => _ChatSheetState();
}

class _ChatSheetState extends State<_ChatSheet> {
  final _input = TextEditingController();
  AiChat get chat => widget.chat;
  bool get _busy => chat.busy;
  String? get _tool => chat.tool;
  late int _shown = chat.lines.length;

  @override
  void initState() {
    super.initState();
    chat.addListener(_changed);
    if (_shown > 0) _toBottom(); // reopened: show the latest answer
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    if (chat.lines.length != _shown) _toBottom();
    _shown = chat.lines.length;
  }

  @override
  void dispose() {
    chat.removeListener(_changed);
    _input.dispose();
    super.dispose();
  }

  void _send(String text) {
    if (text.trim().isEmpty || _busy) return;
    _input.clear();
    chat.send(text);
  }

  void _toBottom() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (widget.scroll.hasClients) {
      widget.scroll.animateTo(
        widget.scroll.position.maxScrollExtent + 200,
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeOutCubic,
      );
    }
  });

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    // Sideways with the keyboard up there is only room for the talk and the input; the
    // title row comes back when the keyboard closes.
    final room = MediaQuery.sizeOf(context).height - bottom > 240;
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      child: Container(
        decoration: BoxDecoration(
          color: p.bg,
          border: Border(
            top: BorderSide(color: p.green.withValues(alpha: 0.4)),
          ),
        ),
        padding: EdgeInsets.only(bottom: bottom),
        child: Column(
          children: [
            const SizedBox(height: 8),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: p.muted.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            if (room)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
                child: Row(
                  children: [
                    AiOrb(size: 34, busy: _busy),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        t(chat.titleKey),
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                          color: p.text,
                        ),
                      ),
                    ),
                    // The AI builder fills the Build tab, so its result can go straight to WhatsApp.
                    if (identical(chat, builderChat))
                      IconButton(
                        tooltip: t('share_whatsapp'),
                        onPressed: _busy
                            ? null
                            : () => shareCurrentBuild(context),
                        icon: Icon(Icons.share_outlined, color: p.muted),
                      ),
                    IconButton(
                      tooltip: t('ai_new'),
                      onPressed: _busy ? null : chat.clear,
                      icon: Icon(Icons.refresh_rounded, color: p.muted),
                    ),
                    IconButton(
                      tooltip: MaterialLocalizations.of(context)
                          .closeButtonTooltip,
                      onPressed: () => Navigator.pop(context),
                      icon: Icon(Icons.close_rounded, color: p.muted),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: ListView(
                controller: widget.scroll,
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                children: [
                  _Bubble(text: t(chat.introKey), user: false),
                  if (chat.lines.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4, bottom: 8),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final k in chat.suggestionKeys)
                            ActionChip(
                              avatar: Icon(
                                Icons.bolt_rounded,
                                size: 16,
                                color: p.green,
                              ),
                              label: Text(t(k)),
                              onPressed: () => _send(t(k)),
                            ),
                        ],
                      ),
                    ),
                  for (final (i, l) in chat.lines.indexed)
                    _Bubble(
                      key: ValueKey(i),
                      text: l.text,
                      user: l.user,
                      error: l.error,
                    ),
                  if (_busy)
                    _Typing(
                      label: t(
                        _tool == null ? 'ai_thinking' : 'ai_tool_$_tool',
                      ),
                    ),
                ],
              ),
            ),
            SafeArea(
              top: false,
              minimum: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Container(
                padding: const EdgeInsetsDirectional.only(start: 16, end: 6),
                decoration: BoxDecoration(
                  color: p.card,
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(color: p.green.withValues(alpha: 0.3)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _input,
                        enabled: !_busy,
                        minLines: 1,
                        maxLines: 4,
                        textInputAction: TextInputAction.send,
                        onSubmitted: _send,
                        decoration: InputDecoration(
                          border: InputBorder.none,
                          hintText: t('ai_hint'),
                        ),
                      ),
                    ),
                    IconButton.filled(
                      tooltip: t('ai_send'),
                      // Said here: sideways, the theme's pale icon buttons won.
                      style: IconButton.styleFrom(
                        backgroundColor: Theme.of(context).colorScheme.primary,
                        foregroundColor: Theme.of(context)
                            .colorScheme
                            .onPrimary,
                      ),
                      onPressed: _busy ? null : () => _send(_input.text),
                      icon: const Icon(Icons.arrow_upward_rounded),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  final String text;
  final bool user, error;
  const _Bubble({
    super.key,
    required this.text,
    required this.user,
    this.error = false,
  });

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 380),
      curve: Curves.easeOutBack,
      builder: (_, v, child) => Opacity(
        opacity: v.clamp(0, 1),
        child: Transform.translate(
          offset: Offset(0, 16 * (1 - v)),
          child: Transform.scale(
            scale: 0.92 + 0.08 * v,
            alignment: user
                ? AlignmentDirectional.bottomEnd
                : AlignmentDirectional.bottomStart,
            child: child,
          ),
        ),
      ),
      child: Align(
        alignment: user
            ? AlignmentDirectional.centerEnd
            : AlignmentDirectional.centerStart,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 5),
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width * 0.8,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            gradient: user ? LinearGradient(colors: [p.chip, p.deep]) : null,
            color: user
                ? null
                : error
                ? p.red.withValues(alpha: 0.14)
                : p.card.withValues(alpha: 0.85),
            borderRadius: BorderRadiusDirectional.only(
              topStart: const Radius.circular(20),
              topEnd: const Radius.circular(20),
              bottomStart: Radius.circular(user ? 20 : 6),
              bottomEnd: Radius.circular(user ? 6 : 20),
            ),
            border: user
                ? null
                : Border.all(color: p.text.withValues(alpha: 0.06)),
          ),
          child: SelectableText.rich(
            _md(
              text,
              TextStyle(
                color: user ? Colors.white : (error ? p.red : p.text),
                height: 1.35,
              ),
            ),
            // By the text, not the app language: an Arabic answer in an English app
            // would otherwise put its punctuation and prices on the wrong side.
            textDirection: _startsArabic.hasMatch(text)
                ? TextDirection.rtl
                : TextDirection.ltr,
          ),
        ),
      ),
    );
  }

  static final _startsArabic = RegExp(
    r'^[^A-Za-z\u0600-\u06FF]*[\u0600-\u06FF]',
  );

  /// **bold** only; the AI's lists already read fine as plain lines.
  static TextSpan _md(String s, TextStyle base) {
    final parts = s
        .replaceAll(RegExp(r'^#+\s*', multiLine: true), '')
        .split('**');
    return TextSpan(
      style: base,
      children: [
        for (var i = 0; i < parts.length; i++)
          TextSpan(
            text: parts[i],
            style: i.isOdd
                ? const TextStyle(fontWeight: FontWeight.w800)
                : null,
          ),
      ],
    );
  }
}

class _Typing extends StatefulWidget {
  final String label;
  const _Typing({required this.label});

  @override
  State<_Typing> createState() => _TypingState();
}

class _TypingState extends State<_Typing> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    loopWhile(context, _c);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 5),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: p.card.withValues(alpha: 0.85),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedBuilder(
              animation: _c,
              builder: (_, __) => Row(
                children: [
                  for (var i = 0; i < 3; i++)
                    Container(
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      width: 7,
                      height: 7,
                      transform: Matrix4.translationValues(
                        0,
                        -5 * math.sin(math.pi * ((_c.value - i * 0.2) % 1)),
                        0,
                      ),
                      decoration: BoxDecoration(
                        color: p.green,
                        shape: BoxShape.circle,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              child: Text(
                '${widget.label}…',
                key: ValueKey(widget.label),
                style: TextStyle(color: p.muted, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

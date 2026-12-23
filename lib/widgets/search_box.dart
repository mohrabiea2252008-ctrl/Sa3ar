// The search field on Home: type, clear with X, scan, or search what was copied in
// another app. Recent searches sit under it while it is empty.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_state.dart';
import '../core/smart_paste.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import 'bouncy_tap.dart';
import 'toast.dart';

class SearchBox extends StatefulWidget {
  final TextEditingController controller;
  final VoidCallback onScan;
  const SearchBox({super.key, required this.controller, required this.onScan});

  @override
  State<SearchBox> createState() => _SearchBoxState();
}

class _SearchBoxState extends State<SearchBox> with WidgetsBindingObserver {
  final _focus = FocusNode();
  TextEditingController get _c => widget.controller;

  /// Something was copied since the app was last opened. Only "is there text" is asked;
  /// the text itself is read when the chip is tapped, never before.
  bool _copied = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _c.addListener(_typed);
    _look();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _soon?.cancel();
    _c.removeListener(_typed);
    _focus.dispose();
    super.dispose();
  }

  /// The list is searched once the typing pauses, not on every letter.
  static const _pause = Duration(milliseconds: 250);
  Timer? _soon;

  void _search(String q) {
    _soon?.cancel();
    _soon = Timer(_pause, () => appState.setQuery(q));
  }

  late bool _empty = _c.text.isEmpty;

  /// Only the X and the recent searches depend on the text: redraw when it starts or ends.
  void _typed() {
    if (_c.text.isEmpty != _empty) setState(() => _empty = !_empty);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _look();
  }

  Future<void> _look() async {
    try {
      final has = await Clipboard.hasStrings();
      if (mounted && has != _copied) setState(() => _copied = has);
    } catch (_) {} // no clipboard on this device: no chip
  }

  void _run(String q) {
    final s = q.trim();
    _soon?.cancel();
    _focus.unfocus();
    if (_c.text != q) _c.text = q;
    appState.setQuery(s);
    if (s.isEmpty) return;
    appState.rememberSearch(s);
    appState.searchOnline(s);
  }

  Future<void> _paste() async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    setState(() => _copied = false); // used once per copy
    final q = searchFromCopied(d?.text);
    if (q == null) {
      toast(context, t('paste_none'), icon: Icons.info_outline_rounded);
    } else {
      _run(q);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    final empty = _empty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsetsDirectional.only(start: 16, end: 4),
          decoration: cardDecoration(context, r: 16),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _c,
                  focusNode: _focus,
                  onChanged: _search,
                  textInputAction: TextInputAction.search,
                  onSubmitted: _run,
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    hintText: t('search_hint'),
                    hintStyle: TextStyle(color: p.muted, fontSize: 14),
                    prefixIcon: Icon(Icons.search_rounded, color: p.muted),
                  ),
                ),
              ),
              if (!empty)
                IconButton(
                  tooltip: t('clear_search'),
                  icon: Icon(Icons.close_rounded, color: p.muted, size: 20),
                  onPressed: () {
                    _soon?.cancel();
                    _c.clear();
                    appState.setQuery('');
                  },
                ),
              IconButton(
                tooltip: t('scan'),
                onPressed: widget.onScan,
                icon: Icon(Icons.document_scanner_outlined, color: p.muted),
              ),
              BouncyTap(
                onTap: () => _run(_c.text),
                child: Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: p.chip,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  // Arrow, not a second magnifier: the field already has one.
                  child: Icon(
                    Icons.arrow_forward_rounded,
                    semanticLabel: t('search'),
                    color: p.chipText,
                  ),
                ),
              ),
            ],
          ),
        ),
        AnimatedSize(
          duration: Duration(
            milliseconds: MediaQuery.disableAnimationsOf(context) ? 1 : 220,
          ),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: empty && (_copied || appState.recent.isNotEmpty)
              ? _chips(p)
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }

  Widget _chips(AppPalette p) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (_copied)
          _Chip(
            icon: Icons.content_paste_search_rounded,
            label: t('paste_search'),
            strong: true,
            onTap: _paste,
          ),
        for (final q in appState.recent.take(5))
          _Chip(icon: Icons.history_rounded, label: q, onTap: () => _run(q)),
        if (appState.recent.isNotEmpty)
          TextButton(
            onPressed: () {
              final undo = appState.clearRecent();
              toast(
                context,
                t('recent_cleared'),
                icon: Icons.history_rounded,
                onUndo: undo,
              );
            },
            child: Text(t('filters_clear')),
          ),
      ],
    ),
  );
}

class _Chip extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool strong;
  final VoidCallback onTap;
  const _Chip({
    required this.icon,
    required this.label,
    required this.onTap,
    this.strong = false,
  });

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    return BouncyTap(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 240),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: strong
              ? p.green.withValues(alpha: 0.16)
              : p.card.withValues(alpha: 0.8),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: strong ? p.green : p.text.withValues(alpha: 0.08),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: strong ? p.green : p.muted),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: p.text, fontSize: 13),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// Part: #jo-only
// Keeps what you were looking at on screen when the phone turns and a page moves its
// blocks between one column and two.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'adaptive.dart' show isLandscape;

/// Wrap each block of a page in `block(name, child)`. The key keeps the block's own state
/// (typed text, open toggles), and after a turn the block that was at the top of the
/// screen is scrolled back to the top.
/// Find: #generics #jo-only
mixin KeepPlace<T extends StatefulWidget> on State<T> {
  final _keys = <Object, GlobalKey>{};
  final _paneOf = <Object, String>{};
  bool? _wasLandscape;

  /// The pane the finger moved last, when a page has two side by side.
  String? lastPane;

  /// Names a block of the page, so it can be found again after the phone turns.
  Widget block(Object name, String pane, Widget child) {
    _paneOf[name] = pane;
    return KeyedSubtree(
      key: _keys.putIfAbsent(name, GlobalKey.new),
      child: child,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final land = isLandscape(context);
    if (_wasLandscape != null && _wasLandscape != land) {
      final name = _topBlock(sideBySide: _wasLandscape!);
      if (name != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final c = _keys[name]?.currentContext;
          final box = c?.findRenderObject();
          if (c == null || box == null || !box.attached) return;
          // Only this page's own list. Scrollable.ensureVisible would also move the tab
          // pager around it and throw the user onto another tab.
          Scrollable.maybeOf(c)?.position.ensureVisible(box);
        });
      }
    }
    _wasLandscape = land;
  }

  /// The first block still showing at the top of its scroll view; null when the page is
  /// at its start.
  Object? _topBlock({required bool sideBySide}) {
    // Typing somewhere: that box wins, wherever on the screen it is.
    final typing = FocusManager.instance.primaryFocus?.context;
    if (typing != null) {
      for (final e in _keys.entries) {
        var inside = false;
        typing.visitAncestorElements((x) {
          inside = identical(x.widget.key, e.value);
          return !inside;
        });
        if (inside) return e.key;
      }
    }
    for (final e in _keys.entries) {
      if (sideBySide && lastPane != null && _paneOf[e.key] != lastPane)
        continue;
      final c = e.value.currentContext;
      final box = c?.findRenderObject();
      if (c == null || box is! RenderBox || !box.hasSize) continue;
      final position = Scrollable.maybeOf(c)?.position;
      final view = RenderAbstractViewport.maybeOf(box);
      if (position == null || view == null) continue;
      if (position.pixels <= position.minScrollExtent) return null;
      final top = view.getOffsetToReveal(box, 0).offset;
      if (top + box.size.height > position.pixels + 1) return e.key;
    }
    return null;
  }
}

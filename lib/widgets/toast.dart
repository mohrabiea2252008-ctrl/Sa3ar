// Part: #jo-only
// The short message at the bottom of the screen. The icon pops in, and an Undo button
// shows when the action can be taken back.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/strings.dart';
import '../core/theme.dart';

/// Shows a short message at the bottom, with Undo when it can be undone.
void toast(
  BuildContext context,
  String text, {
  IconData icon = Icons.check_circle_rounded,
  VoidCallback? onUndo,
  (String, VoidCallback)? action,
}) {
  final m = ScaffoldMessenger.maybeOf(context);
  if (m == null) return;
  final size = MediaQuery.sizeOf(m.context);
  // A sideways phone is too short for a floating bar above the keyboard.
  final floating = size.height >= 480;
  final act = onUndo != null ? (t('undo'), onUndo) : action;
  m
    ..clearSnackBars()
    ..showSnackBar(
      SnackBar(
        behavior: floating ? SnackBarBehavior.floating : SnackBarBehavior.fixed,
        width: floating ? math.min(480, size.width - 32) : null,
        shape: floating
            ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))
            : null,
        duration: Duration(milliseconds: act == null ? 2200 : 5000),
        persist: false,
        content: Row(
          children: [
            _PopIn(child: Icon(icon, color: kMint, size: 22)),
            const SizedBox(width: 12),
            Expanded(
              child: Text(text, maxLines: 3, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
        action: act == null
            ? null
            : SnackBarAction(
                label: act.$1,
                textColor: kMint,
                onPressed: act.$2,
              ),
      ),
    );
}

/// Copies [text] and says so.
Future<void> copyText(BuildContext context, String text, String said) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) toast(context, said, icon: Icons.copy_rounded);
}

/// Scales its child in once with a small overshoot.
class _PopIn extends StatelessWidget {
  final Widget child;
  const _PopIn({required this.child});

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(
      begin: MediaQuery.disableAnimationsOf(context) ? 1 : 0.3,
      end: 1,
    ),
    duration: const Duration(milliseconds: 320),
    curve: Curves.easeOutBack,
    builder: (_, v, c) => Transform.scale(scale: v, child: c),
    child: child,
  );
}

// Under the password box on sign-up: a strength bar that fills as you type, what is still
// missing in plain words, and a button that writes a strong password for you.
import 'package:flutter/material.dart';

import '../core/password.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import 'press_feel.dart';

class PasswordHelp extends StatelessWidget {
  final TextEditingController controller;
  final bool Function() onSuggest;
  const PasswordHelp({
    super.key,
    required this.controller,
    required this.onSuggest,
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final p = palette(context);
      final text = controller.text;
      final score = passwordScore(text);
      final misses = passwordMisses(text);
      final color = switch (score) {
        0 || 1 => p.red,
        2 => const Color(0xFFE08A00),
        3 => p.green,
        _ => const Color(0xFF22A06B),
      };
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              label: t('pw_strength'),
              value: t('pw_level_$score'),
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: score / 4),
                duration: const Duration(milliseconds: 320),
                curve: Curves.easeOutCubic,
                builder: (_, v, _) => ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: v,
                    minHeight: 6,
                    color: color,
                    backgroundColor: p.muted.withValues(alpha: 0.2),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            if (score > 0)
              Text(
                t('pw_level_$score'),
                style: TextStyle(color: color, fontWeight: FontWeight.w700),
              ),
            for (final r in PwRule.values)
              _Rule(
                met: !misses.contains(r),
                text: switch (r) {
                  PwRule.length when misses.contains(r) && text.isNotEmpty => t(
                    'pw_short',
                    {'n': '${kMinPassword - text.length}'},
                  ),
                  _ => t('pw_${r.name}'),
                },
              ),
            const SizedBox(height: 4),
            ActionButton(
              icon: Icons.auto_fix_high_rounded,
              label: t('pw_suggest'),
              onPressed: onSuggest,
            ),
          ],
        ),
      );
    },
  );
}

class _Rule extends StatelessWidget {
  final bool met;
  final String text;
  const _Rule({required this.met, required this.text});

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
            child: Icon(
              met ? Icons.check_circle_rounded : Icons.circle_outlined,
              key: ValueKey(met),
              size: 16,
              color: met ? const Color(0xFF22A06B) : p.muted,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: met ? p.muted : p.text, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}

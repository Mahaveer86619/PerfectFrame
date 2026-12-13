import 'package:flutter/material.dart';

import '../coach/verdict.dart';

/// The one thing the coach has to say. Never more than one at a time.
class TipCard extends StatelessWidget {
  const TipCard({super.key, required this.tip, required this.satisfied});

  final RuleVerdict? tip;
  final bool satisfied;

  @override
  Widget build(BuildContext context) {
    final verdict = tip;
    final visible = verdict != null && verdict.severity > 0;

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.3),
            end: Offset.zero,
          ).animate(animation),
          child: child,
        ),
      ),
      child: !visible && !satisfied
          ? const SizedBox(height: 44, key: ValueKey('empty'))
          : Container(
              key: ValueKey(satisfied ? 'satisfied' : verdict!.tip),
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 18),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: satisfied
                    ? const Color(0xFF16A34A).withValues(alpha: 0.92)
                    : Colors.black.withValues(alpha: 0.65),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(
                  color: satisfied
                      ? const Color(0xFF4ADE80)
                      : Colors.white.withValues(alpha: 0.18),
                ),
              ),
              child: Text(
                satisfied ? 'Nice' : verdict!.tip,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
    );
  }
}

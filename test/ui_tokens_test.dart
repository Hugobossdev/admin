import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/ui/admin_tokens.dart';

double _luminance(Color c) {
  double channel(double v) =>
      v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b);
}

double contrast(Color a, Color b) {
  final la = _luminance(a), lb = _luminance(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  const white = Color(0xFFFFFFFF);
  final textTokens = {
    'ink': AdminColors.ink,
    'muted': AdminColors.muted,
    'action': AdminColors.action,
    'errorText': AdminColors.errorText,
    'info': AdminColors.info,
    'warningText': AdminColors.warningText,
  };

  test('les jetons de texte atteignent 4,5:1 sur blanc et sur le fond', () {
    for (final entry in textTokens.entries) {
      for (final bg in [white, AdminColors.canvas]) {
        expect(
          contrast(entry.value, bg),
          greaterThanOrEqualTo(4.5),
          reason: '${entry.key} sur $bg',
        );
      }
    }
  });

  test('le texte d’une pastille teintée reste lisible', () {
    for (final tone in [
      AdminColors.warning,
      AdminColors.success,
      AdminColors.error,
      AdminColors.info,
      AdminColors.brand,
    ]) {
      final background = Color.alphaBlend(tone.withValues(alpha: .11), white);
      expect(
        contrast(AdminColors.onTint(tone), background),
        greaterThanOrEqualTo(4.5),
        reason: '$tone',
      );
    }
  });

  test('palette Design 02', () {
    expect(AdminColors.brand, const Color(0xFFF45116));
    expect(AdminColors.action, const Color(0xFFB8360F));
    expect(AdminColors.canvas, const Color(0xFFF7F8FA));
    expect(AdminColors.ink, const Color(0xFF24211F));
  });
}

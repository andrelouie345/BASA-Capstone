// lib/ui/theme/basa_colors.dart
// The app's colour names and their default values, for light and dark mode.
// The user's changes (ThemeSettingsViewModel, saved per device) are laid over
// these defaults: a name the user never changed always takes the value here,
// so the defaults can change without touching anyone's saved file.
//
// Each name is a ColorScheme role, so screens read them the usual way:
// Theme.of(context).colorScheme.primary. Roles not listed here are derived
// from `primary` by Flutter (ColorScheme.fromSeed).
//
// Look: Electric Calm enterprise SaaS — crisp slate-gray & pure white light
// surfaces (deep obsidian-slate in dark mode), restrained cobalt blue primary,
// WCAG AA emerald success, amber attention and crimson error accents.
import 'package:flutter/material.dart';

/// One colour the user can change.
class BasaColor {
  /// Saved name (letters, digits, underscores; ThemeSettings checks it).
  final String name;

  /// What the Colours screen calls it.
  final String label;

  /// What it is used for, in a few words.
  final String usage;

  /// Defaults, ARGB (0xAARRGGBB).
  final int light;
  final int dark;

  const BasaColor(this.name, this.label, this.usage, {required this.light, required this.dark});

  int defaultFor(Brightness b) => b == Brightness.light ? light : dark;
}

/// Every colour the user can change, in the order the Colours screen shows them.
const List<BasaColor> basaColors = [
  BasaColor('primary', 'Primary', 'main buttons, selected items, links', light: 0xFF2563EB, dark: 0xFF60A5FA),
  BasaColor('onPrimary', 'Text on primary', 'text and icons on primary', light: 0xFFFFFFFF, dark: 0xFF0A1E42),
  BasaColor(
    'primaryContainer',
    'Primary container',
    'highlighted cards, selected chips',
    light: 0xFFE8F0FE,
    dark: 0xFF1B3358,
  ),
  BasaColor(
    'onPrimaryContainer',
    'Text on primary container',
    'text on highlighted cards',
    light: 0xFF102A63,
    dark: 0xFFDBEAFE,
  ),
  BasaColor('secondary', 'Accent', 'secondary actions, badges', light: 0xFFB45309, dark: 0xFFFBBF24),
  BasaColor('onSecondary', 'Text on accent', 'text and icons on the accent', light: 0xFFFFFFFF, dark: 0xFF3B1D00),
  BasaColor('secondaryContainer', 'Accent container', 'notices, pending items', light: 0xFFFEF3C7, dark: 0xFF422A07),
  BasaColor('onSecondaryContainer', 'Text on accent container', 'text on notices', light: 0xFF451A03, dark: 0xFFFEF3C7),
  BasaColor('tertiary', 'Success', 'online, done, ready', light: 0xFF047857, dark: 0xFF34D399),
  BasaColor('onTertiary', 'Text on success', 'text and icons on success', light: 0xFFFFFFFF, dark: 0xFF022C22),
  BasaColor('error', 'Error', 'errors and refusals', light: 0xFFDC2626, dark: 0xFFF87171),
  BasaColor('onError', 'Text on error', 'text and icons on error', light: 0xFFFFFFFF, dark: 0xFF450A0A),
  BasaColor('surface', 'Background', 'the page behind everything', light: 0xFFF8FAFC, dark: 0xFF0B0F19),
  BasaColor('onSurface', 'Text', 'normal text and icons', light: 0xFF0F172A, dark: 0xFFF1F5F9),
  BasaColor('onSurfaceVariant', 'Muted text', 'labels, hints, secondary text', light: 0xFF475569, dark: 0xFF94A3B8),
  BasaColor('surfaceContainer', 'Card', 'cards, fields, menus', light: 0xFFF1F5F9, dark: 0xFF131A29),
  BasaColor('outline', 'Border', 'borders and dividers', light: 0xFFCBD5E1, dark: 0xFF334155),
];

/// Default value of [name] in [b]; null when the app has no such colour.
int? basaDefaultColor(Brightness b, String name) {
  for (final c in basaColors) {
    if (c.name == name) return c.defaultFor(b);
  }
  return null;
}

/// The colour scheme for [b]: the defaults above with the user's [changes]
/// (name → ARGB) laid over them. Unknown names in [changes] are ignored.
ColorScheme basaColorScheme(Brightness b, Map<String, int> changes) {
  Color c(String name) => Color(changes[name] ?? basaDefaultColor(b, name)!);
  final surface = c('surface');
  final container = c('surfaceContainer');
  final onSurface = c('onSurface');
  final isLight = b == Brightness.light;
  // In light mode cards (surfaceContainerLowest) are pure crisp white sitting
  // on the cool slate canvas; in dark mode cards lift clearly above the canvas.
  final cardBg = isLight ? Color.lerp(surface, const Color(0xFFFFFFFF), 0.92)! : container;
  return ColorScheme.fromSeed(seedColor: c('primary'), brightness: b).copyWith(
    primary: c('primary'),
    onPrimary: c('onPrimary'),
    primaryContainer: c('primaryContainer'),
    onPrimaryContainer: c('onPrimaryContainer'),
    secondary: c('secondary'),
    onSecondary: c('onSecondary'),
    secondaryContainer: c('secondaryContainer'),
    onSecondaryContainer: c('onSecondaryContainer'),
    tertiary: c('tertiary'),
    onTertiary: c('onTertiary'),
    error: c('error'),
    onError: c('onError'),
    surface: surface,
    onSurface: onSurface,
    onSurfaceVariant: c('onSurfaceVariant'),
    outline: c('outline'),
    outlineVariant: isLight ? Color.lerp(c('outline'), surface, 0.35) : Color.lerp(c('outline'), surface, 0.45),
    surfaceContainerLowest: cardBg,
    surfaceContainerLow: isLight ? Color.lerp(surface, container, 0.55) : Color.lerp(surface, container, 0.65),
    surfaceContainer: container,
    surfaceContainerHigh: Color.lerp(container, onSurface, isLight ? 0.04 : 0.06),
    surfaceContainerHighest: Color.lerp(container, onSurface, isLight ? 0.08 : 0.11),
  );
}

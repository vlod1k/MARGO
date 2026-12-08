import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../sync/controller.dart';

const ink = Color(0xff192826),
    gold = Color(0xffb88737),
    brandGold = Color(0xffc6a667),
    sand = Color(0xffe8d8b8),
    ivory = Color(0xfff9faf7);

const editionMobileGutter = 22.0,
    editionWideGutter = 64.0,
    editionReadingWidth = 700.0,
    editionMaxWidth = 1248.0,
    editionControlRadius = 4.0;

const editionControlShape = RoundedRectangleBorder(
  borderRadius: BorderRadius.all(Radius.circular(editionControlRadius)),
);

final themeProvider = NotifierProvider<ThemeController, ThemeMode>(
  ThemeController.new,
);

class ThemeController extends Notifier<ThemeMode> {
  @override
  ThemeMode build() {
    return ThemeMode.system;
  }

  Future<void> load() async {
    final repository = await ref.read(repositoryProvider.future);
    final settings = await repository.local.read('settings') ?? {};
    if (!ref.mounted) return;
    state = ThemeMode.values.firstWhere(
      (v) => v.name == settings['theme'],
      orElse: () => ThemeMode.system,
    );
  }

  Future<void> change(ThemeMode mode) async {
    state = mode;
    final repository = await ref.read(repositoryProvider.future);
    await repository.local.write('settings', {
      ...await repository.local.read('settings') ?? {},
      'theme': mode.name,
    });
  }
}

ThemeData margoTheme(
  Brightness brightness, {
  String? fontFamily,
  bool headlinesOnly = false,
}) {
  final dark = brightness == Brightness.dark;
  final primary = dark ? const Color(0xffa8d4c6) : const Color(0xff234f46);
  final onPrimary = dark ? const Color(0xff172e2a) : Colors.white;
  final background = dark ? const Color(0xff151e25) : ivory;
  final foreground = dark ? const Color(0xffedf1e9) : ink;
  final panel = dark ? const Color(0xff1e2c33) : const Color(0xffeef1eb);
  final rule = dark ? const Color(0xff39484b) : const Color(0xffced6cf);
  final muted = dark ? const Color(0xffb3c5c0) : const Color(0xff4e615b);
  final accent = dark ? const Color(0xffa0cfc0) : const Color(0xff25544a);
  final focus = dark ? const Color(0xfff1c47d) : const Color(0xff9a541e);
  final controlLine = dark ? const Color(0xff758e87) : const Color(0xff6f857b);
  final bodyFamily = (headlinesOnly ? null : fontFamily) ?? 'Manrope';
  final display = fontFamily ?? 'Cormorant';
  final field = OutlineInputBorder(
    borderRadius: BorderRadius.circular(5),
    borderSide: BorderSide(color: controlLine),
  );
  final scheme =
      ColorScheme.fromSeed(seedColor: primary, brightness: brightness).copyWith(
        primary: primary,
        onPrimary: onPrimary,
        secondaryContainer: panel,
        onSecondaryContainer: foreground,
        surface: background,
        onSurface: foreground,
        onSurfaceVariant: muted,
        tertiary: accent,
        outline: controlLine,
        outlineVariant: rule,
        surfaceContainer: panel,
        surfaceContainerHighest: panel,
        error: dark ? const Color(0xffffab9d) : const Color(0xffa33229),
      );
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: background,
    dividerColor: rule,
    fontFamily: bodyFamily,
    fontFamilyFallback: fontFamily == null
        ? const ['Arial', 'Roboto']
        : const ['Manrope', 'Arial', 'Roboto'],
    textTheme: TextTheme(
      headlineLarge: TextStyle(
        fontFamily: display,
        fontSize: 38,
        fontWeight: FontWeight.w600,
        letterSpacing: -1.4,
        color: scheme.onSurface,
      ),
      headlineMedium: TextStyle(
        fontFamily: display,
        fontSize: 30,
        fontWeight: FontWeight.w600,
        height: .98,
        letterSpacing: -1.1,
      ),
      titleLarge: TextStyle(
        fontFamily: headlinesOnly ? 'Cormorant' : display,
        fontSize: 27,
        fontWeight: FontWeight.w600,
        height: 1.05,
      ),
      bodyLarge: const TextStyle(fontSize: 16, height: 1.7),
      bodyMedium: const TextStyle(fontSize: 15, height: 1.55),
      labelSmall: const TextStyle(
        fontSize: 11,
        letterSpacing: .8,
        fontWeight: FontWeight.w600,
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(4),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: .4)),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style:
          FilledButton.styleFrom(
            minimumSize: const Size(0, 46),
            textStyle: TextStyle(fontFamily: bodyFamily, fontWeight: FontWeight.w800),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
            shape: editionControlShape,
          ).copyWith(
            backgroundColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.disabled)) return null;
              if (states.contains(WidgetState.hovered)) {
                return dark ? const Color(0xffc5e8dd) : const Color(0xff163a33);
              }
              return primary;
            }),
          ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerHighest,
      border: field,
      enabledBorder: field,
      focusedBorder: field.copyWith(
        borderSide: BorderSide(color: focus, width: 2),
      ),
      errorBorder: field.copyWith(borderSide: BorderSide(color: scheme.error)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        textStyle: TextStyle(fontFamily: bodyFamily, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        textStyle: TextStyle(fontFamily: bodyFamily, fontWeight: FontWeight.w700),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
        side: BorderSide(color: scheme.outline),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: panel,
      indicatorColor: Colors.transparent,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          color: states.contains(WidgetState.selected) ? accent : muted,
          fontSize: 12,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w500,
        ),
      ),
    ),
    chipTheme: ChipThemeData(
      selectedColor: scheme.primary.withValues(alpha: .22),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
      side: BorderSide(color: scheme.outlineVariant),
      shape: editionControlShape,
    ),
  );
}

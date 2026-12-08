import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:margo/app/theme.dart';
import 'package:margo/data/models.dart';
import 'package:margo/features/onboarding/auth_screen.dart';
import 'package:margo/sync/controller.dart';

class SignedOutSession extends SessionController {
  @override
  Future<AppData> build() async => const AppData();
}

void main() {
  for (final width in [360.0, 390.0, 412.0, 430.0]) {
    for (final register in [false, true]) {
      testWidgets('keyboard preserves input at $width (register=$register)', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetViewInsets);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [sessionProvider.overrideWith(SignedOutSession.new)],
            child: MaterialApp(
              theme: margoTheme(Brightness.light),
              locale: const Locale('ru'),
              supportedLocales: const [Locale('ru')],
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              home: const AuthScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        if (register) {
          final toggle = find.text('Первое открытие? Создать аккаунт');
          await tester.ensureVisible(toggle);
          await tester.tap(toggle);
          await tester.pumpAndSettle();
        }
        for (final label in ['Электронная почта', 'Пароль']) {
          final field = find.widgetWithText(TextFormField, label);
          final editable = find.descendant(
            of: field,
            matching: find.byType(EditableText),
          );
          await tester.ensureVisible(field);
          await tester.tap(field);
          await tester.pumpAndSettle();
          final before = tester.state<EditableTextState>(editable);
          // Android animates the keyboard across the old 520px breakpoint.
          for (final bottom in [200.0, 340.0, 380.0, 300.0, 0.0]) {
            tester.view.viewInsets = FakeViewPadding(bottom: bottom);
            await tester.pumpAndSettle();
            expect(tester.state<EditableTextState>(editable), same(before));
            expect(before.widget.focusNode.hasFocus, isTrue);
            expect(tester.testTextInput.isVisible, isTrue);
            tester.testTextInput.enterText('reader@example.com');
            await tester.pump();
            expect(before.widget.controller.text, 'reader@example.com');
            expect(tester.takeException(), isNull);
          }
        }
      });
    }
  }
}

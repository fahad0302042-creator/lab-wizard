import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_wizard_v2/app/providers.dart';
import 'package:lab_wizard_v2/core/theme/glass_theme.dart';
import 'package:lab_wizard_v2/features/auth/presentation/glass_auth_screen.dart';

class _Auth extends AuthController {
  @override
  AuthState build() => const AuthState(phase: AuthPhase.signedOut);
}

class _Prefs extends PreferencesController {
  @override
  AppPreferences build() => const AppPreferences();
}

Widget _app() => ProviderScope(
  overrides: [
    authProvider.overrideWith(_Auth.new),
    preferencesProvider.overrideWith(_Prefs.new),
  ],
  child: MaterialApp(theme: GlassTheme.dark(), home: const GlassAuthScreen()),
);

void main() {
  testWidgets('sign-in asks for an email and a password, and stops there', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    expect(find.text('Your shelf\nis waiting.'), findsOneWidget);
    expect(find.text('EMAIL'), findsOneWidget);
    expect(find.text('PASSWORD'), findsOneWidget);
    // No name field until the person says they are new.
    expect(find.text('YOUR NAME'), findsNothing);

    // Nothing is sent to the server while the form is empty.
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid email'), findsOneWidget);
    expect(find.text('At least 6 characters'), findsOneWidget);
  });

  testWidgets('a short password is refused before any sign-in call', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField).first, 'fadi@lab.test');
    await tester.enterText(find.byType(TextFormField).last, '123');
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();

    expect(find.text('At least 6 characters'), findsOneWidget);
    expect(find.text('Enter a valid email'), findsNothing);
  });

  testWidgets('creating an account adds the name field', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Create a new account'));
    await tester.pumpAndSettle();

    expect(find.text('Start a shelf.'), findsOneWidget);
    expect(find.text('YOUR NAME'), findsOneWidget);
    expect(find.text('Create account'), findsOneWidget);
  });
}

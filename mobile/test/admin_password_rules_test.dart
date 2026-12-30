import 'package:bfc/features/admin/admin_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('password suggestion names the missing requirement', () {
    expect(
      const AdminPasswordCheck('').suggestion,
      'Use at least 8 characters, with a letter and a number.',
    );
    expect(
      const AdminPasswordCheck('abc').suggestion,
      'Add 5 more characters and a number.',
    );
    expect(const AdminPasswordCheck('abcdefgh').suggestion, 'Add a number.');
    expect(const AdminPasswordCheck('12345678').suggestion, 'Add a letter.');
    expect(
      const AdminPasswordCheck('Kitchen1').suggestion,
      'Password meets the requirements.',
    );
  });

  testWidgets('password checklist updates while the admin types', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            return TextButton(
              onPressed: () {
                promptAdminForm(
                  context,
                  title: 'Create merchant',
                  fields: const [
                    AdminFormField(
                      key: 'password',
                      label: 'Temporary password',
                      obscure: true,
                      passwordRules: true,
                    ),
                  ],
                );
              },
              child: const Text('Open'),
            );
          },
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(
      find.text('Use at least 8 characters, with a letter and a number.'),
      findsOneWidget,
    );

    await tester.enterText(find.byType(TextField), 'abc');
    await tester.pump();
    expect(find.text('Add 5 more characters and a number.'), findsOneWidget);

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Create merchant'), findsOneWidget);
    expect(find.text('Add 5 more characters and a number.'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Kitchen1');
    await tester.pump();
    expect(find.text('Password meets the requirements.'), findsOneWidget);
    expect(find.text('8+ characters'), findsOneWidget);
    expect(find.text('Letter'), findsOneWidget);
    expect(find.text('Number'), findsOneWidget);
  });
}

import 'package:bonobos_gym/models/user_model.dart';
import 'package:bonobos_gym/screens/login_screen.dart';
import 'package:bonobos_gym/services/auth_service.dart';
import 'package:bonobos_gym/services/local_storage_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('user profile serialization preserves the phone number', () {
    final user = GymUserModel(
      uid: 'student-1',
      email: 'camila@example.com',
      displayName: 'Camila Alumna',
      phoneNumber: '+56912345678',
    );

    final restored = GymUserModel.fromMap(user.toMap());

    expect(restored.phoneNumber, '+56912345678');
  });

  testWidgets('registration requires phone and a confirmed strong password', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: LoginScreen(authService: AuthService(LocalStorageService())),
      ),
    );

    await tester.tap(find.text('Crear cuenta'));
    await tester.pumpAndSettle();

    final fields = find.byType(TextFormField);
    expect(fields, findsNWidgets(5));
    expect(
      find.text(
        'Mínimo 8 caracteres: letras y números, una mayúscula y un carácter especial.',
      ),
      findsOneWidget,
    );
    await tester.enterText(fields.at(0), 'Camila Alumna');
    await tester.enterText(fields.at(1), 'camila@example.com');
    await tester.enterText(fields.at(3), 'Password1!');
    await tester.enterText(fields.at(4), 'Password1!');

    expect(
      tester.widget<TextField>(find.byType(TextField).at(4)).obscureText,
      isTrue,
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('toggleConfirmationVisibility')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('toggleConfirmationVisibility')),
    );
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byType(TextField).at(4)).obscureText,
      isFalse,
    );

    Future<void> submitAndExpect(String message) async {
      await tester.ensureVisible(find.text('CREAR CUENTA'));
      await tester.tap(find.text('CREAR CUENTA'));
      await tester.pumpAndSettle();
      expect(find.text(message), findsOneWidget);
    }

    await submitAndExpect('Ingresa tu teléfono');

    await tester.enterText(fields.at(2), '+56912345678');
    await tester.enterText(fields.at(3), 'short');
    await tester.enterText(fields.at(4), 'short');
    await submitAndExpect('Mínimo 8 caracteres');

    await tester.enterText(fields.at(3), 'password1');
    await tester.enterText(fields.at(4), 'password1');
    await submitAndExpect(
      'Usa letras, números, una mayúscula y un carácter especial',
    );

    await tester.enterText(fields.at(3), 'Password1!');
    await tester.enterText(fields.at(4), 'Different1!');
    await submitAndExpect('Las contraseñas no coinciden');
  });
}

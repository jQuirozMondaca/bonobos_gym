import 'package:bonobos_gym/models/user_model.dart';
import 'package:bonobos_gym/services/auth_service.dart';
import 'package:bonobos_gym/services/local_storage_service.dart';
import 'package:bonobos_gym/widgets/student_profile_tab.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _ProfileAuthService extends AuthService {
  _ProfileAuthService(this.profile) : super(LocalStorageService());

  final GymUserModel profile;

  @override
  User? get currentFirebaseUser => null;

  @override
  Future<GymUserModel> updateStudentProfile({
    required String email,
    required String phoneNumber,
    required DateTime? birthDate,
    String? currentPassword,
    String? newPassword,
  }) async {
    return profile.copyWith(
      email: email,
      phoneNumber: phoneNumber,
      clearPhoneNumber: phoneNumber.isEmpty,
      birthDate: birthDate,
      clearBirthDate: birthDate == null,
    );
  }
}

void main() {
  testWidgets(
    'student profile editor includes contact, birth date, and key fields',
    (WidgetTester tester) async {
      final user = GymUserModel(
        uid: 'student-1',
        email: 'student@example.com',
        displayName: 'Camila Alumna',
        phoneNumber: '+56912345678',
        authProvider: 'password',
      );
      final authService = _ProfileAuthService(user);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StudentProfileTab(
              user: user,
              authService: authService,
              exercises: const [],
              sessionSetsByExercise: const {},
              savedLogsByExercise: const {},
              progressLogs: const [],
              totalBookedSlots: 0,
            ),
          ),
        ),
      );

      await tester.tap(find.text('EDITAR PERFIL'));
      await tester.pumpAndSettle();

      expect(find.text('EDITAR PERFIL'), findsNWidgets(2));
      expect(find.text('Correo electrónico'), findsOneWidget);
      expect(find.text('Teléfono'), findsOneWidget);
      expect(find.text('FECHA DE NACIMIENTO'), findsOneWidget);
      expect(find.text('Nueva contraseña'), findsOneWidget);
      expect(find.text('Repetir nueva contraseña'), findsOneWidget);
      expect(find.byType(TextFormField), findsNWidgets(5));

      await tester.enterText(find.byType(TextFormField).at(1), '+56987654321');
      await tester.tap(find.text('GUARDAR CAMBIOS'));
      await tester.pumpAndSettle();

      expect(find.text('EDITAR PERFIL'), findsOneWidget);
      expect(find.text('Perfil actualizado en Firebase ✓'), findsOneWidget);
    },
  );
}

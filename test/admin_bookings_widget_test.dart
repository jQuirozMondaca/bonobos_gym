import 'package:bonobos_gym/models/booking_model.dart';
import 'package:bonobos_gym/models/user_model.dart';
import 'package:bonobos_gym/models/workout_models.dart';
import 'package:bonobos_gym/screens/admin_home_screen.dart';
import 'package:bonobos_gym/services/auth_service.dart';
import 'package:bonobos_gym/services/gym_data_service.dart';
import 'package:bonobos_gym/services/local_storage_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _AdminGymDataService extends GymDataService {
  final List<GymUserModel> students;
  final List<GymBookingModel> bookings;

  _AdminGymDataService(
    super.localStorage, {
    required this.students,
    required this.bookings,
  });

  @override
  Future<void> initializeLegacyBookingCounts() async {}

  @override
  Future<List<GymUserModel>> getAllStudents() async => students;

  @override
  Future<List<WorkoutProgressLogModel>> getStudentProgressLogs(
    String studentUid,
  ) async => [];

  @override
  Future<List<GymBookingModel>> getBookingsForDate(DateTime date) async {
    return bookings
        .where(
          (booking) =>
              booking.bookingDate.year == date.year &&
              booking.bookingDate.month == date.month &&
              booking.bookingDate.day == date.day,
        )
        .toList();
  }
}

void main() {
  testWidgets('admin sees student reservations for the selected day', (
    WidgetTester tester,
  ) async {
    final today = DateTime.now();
    final student = GymUserModel(
      uid: 'student-1',
      email: 'student@example.com',
      displayName: 'Camila Alumna',
      phoneNumber: '+56912345678',
      birthDate: DateTime(today.year - 20, today.month, today.day),
    );
    final booking = GymBookingModel(
      id: 'student-1_slot_1',
      studentUid: student.uid,
      studentName: student.displayName,
      slotId: 'today_slot_1',
      slotRangeText: '09:00 - 10:40',
      bookingDate: DateTime(today.year, today.month, today.day),
      slotStartDateTime: DateTime(today.year, today.month, today.day, 9),
      createdAt: today,
      isSynced: true,
    );
    final localStorage = LocalStorageService();
    final gymDataService = _AdminGymDataService(
      localStorage,
      students: [student],
      bookings: [booking],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: AdminHomeScreen(
          adminUser: const GymUserModel(
            uid: 'admin-1',
            email: 'admin@example.com',
            displayName: 'Coach',
            role: UserRole.admin,
          ),
          authService: AuthService(localStorage),
          gymDataService: gymDataService,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('RESERVAS POR DÍA'), findsOneWidget);
    expect(find.text('ASIGNAR EJERCICIO'), findsNothing);
    expect(find.text('Camila Alumna'), findsOneWidget);
    expect(find.text('09:00 - 10:40'), findsOneWidget);

    await tester.tap(find.text('Ejercicios'));
    await tester.pumpAndSettle();

    expect(find.text('ASIGNAR EJERCICIO'), findsOneWidget);
    expect(find.text('RESERVAS POR DÍA'), findsNothing);

    await tester.tap(find.text('Reservas'));
    await tester.pumpAndSettle();

    expect(find.text('RESERVAS POR DÍA'), findsOneWidget);
    expect(find.text('ASIGNAR EJERCICIO'), findsNothing);

    await tester.tap(find.text('Socios'));
    await tester.pumpAndSettle();

    expect(find.text('SOCIOS'), findsOneWidget);
    await tester.tap(find.text('Camila Alumna'));
    await tester.pumpAndSettle();

    expect(find.text('PERFIL DEL SOCIO'), findsOneWidget);
    expect(find.text('+56912345678'), findsOneWidget);
    expect(find.text('student@example.com'), findsOneWidget);
    expect(find.text('20 años'), findsOneWidget);
  });
}

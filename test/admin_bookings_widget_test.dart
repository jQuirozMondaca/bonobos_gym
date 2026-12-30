import 'package:bonobos_gym/models/booking_model.dart';
import 'package:bonobos_gym/models/user_model.dart';
import 'package:bonobos_gym/models/workout_models.dart';
import 'package:bonobos_gym/core/constants/gym_schedule.dart';
import 'package:bonobos_gym/screens/admin_home_screen.dart';
import 'package:bonobos_gym/services/auth_service.dart';
import 'package:bonobos_gym/services/gym_data_service.dart';
import 'package:bonobos_gym/services/local_storage_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _AdminGymDataService extends GymDataService {
  final List<GymUserModel> students;
  final List<GymBookingModel> bookings;
  final bool rejectMemberDeletion;
  String? savedMembershipPlan;
  String? deletedStudentUid;
  final Set<String> suspendedClassIds = {};
  final Map<String, int> capacities = {};
  String? sentNotice;

  _AdminGymDataService(
    super.localStorage, {
    required this.students,
    required this.bookings,
    this.rejectMemberDeletion = false,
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
  Future<void> updateStudentMembershipPlan({
    required String studentUid,
    required String? membershipPlan,
  }) async {
    savedMembershipPlan = membershipPlan;
  }

  @override
  Future<void> deleteInactiveStudent(String studentUid) async {
    if (rejectMemberDeletion) throw const MemberHasActivityException();
    deletedStudentUid = studentUid;
  }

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

  @override
  Future<Set<String>> getSuspendedClassesForDate(DateTime date) async =>
      suspendedClassIds;

  @override
  Future<void> setClassSuspended({
    required DateTime date,
    String? slotId,
    required bool suspended,
  }) async {
    final id = slotId ?? GymSchedule.dateKey(date);
    if (suspended) {
      suspendedClassIds.add(id);
    } else {
      suspendedClassIds.remove(id);
    }
  }

  @override
  Future<Map<String, int>> getBookingCapacitiesForSlots(
    List<String> slotIds,
  ) async => {
    for (final id in slotIds)
      id: capacities[id] ?? GymSchedule.maxCapacityPerBlock,
  };

  @override
  Future<void> setBookingSlotCapacity({
    required String slotId,
    required int maxCapacity,
  }) async {
    capacities[slotId] = maxCapacity;
  }

  @override
  Future<void> sendMemberNotice({
    required String message,
    required String recipientId,
    required String author,
  }) async {
    sentNotice = '$recipientId:$message';
  }
}

void main() {
  testWidgets('coach can edit capacity and send a broadcast notice', (
    WidgetTester tester,
  ) async {
    final storage = LocalStorageService();
    final gymDataService = _AdminGymDataService(
      storage,
      students: const [],
      bookings: const [],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: AdminHomeScreen(
          adminUser: const GymUserModel(
            uid: 'coach-1',
            email: 'coach@example.com',
            displayName: 'Coach',
            role: UserRole.coach,
          ),
          authService: AuthService(storage),
          gymDataService: gymDataService,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final firstCapacitySlot = GymSchedule.getSlotsForDate(DateTime.now()).first;
    final increaseButton = find.byTooltip('Aumentar aforo').first;
    await tester.ensureVisible(increaseButton);
    await tester.tap(increaseButton);
    await tester.pumpAndSettle();
    expect(gymDataService.capacities[firstCapacitySlot.id], 13);

    await tester.tap(find.text('Info'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField),
      'El gimnasio abrirá más tarde.',
    );
    await tester.tap(find.text('ENVIAR AVISO'));
    await tester.pumpAndSettle();

    expect(gymDataService.sentNotice, 'todos:El gimnasio abrirá más tarde.');
  });

  testWidgets('individual notices require a searchable member selection', (
    WidgetTester tester,
  ) async {
    final storage = LocalStorageService();
    final student = GymUserModel(
      uid: 'student-1',
      email: 'camila@example.com',
      displayName: 'Camila Socia',
    );
    final gymDataService = _AdminGymDataService(
      storage,
      students: [student],
      bookings: const [],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: AdminHomeScreen(
          adminUser: const GymUserModel(
            uid: 'coach-1',
            email: 'coach@example.com',
            displayName: 'Coach',
            role: UserRole.coach,
          ),
          authService: AuthService(storage),
          gymDataService: gymDataService,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Info'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Socio específico'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.labelText == 'Mensaje',
      ),
      'Aviso personal',
    );
    tester.testTextInput.hide();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('ENVIAR AVISO'));
    await tester.tap(find.text('ENVIAR AVISO'));
    await tester.pumpAndSettle();
    expect(gymDataService.sentNotice, isNull);
    expect(
      find.text('Busca y selecciona un socio antes de enviar.'),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    await tester.tap(find.text('BUSCAR Y SELECCIONAR SOCIO'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == 'Buscar por nombre o correo',
      ),
      'camila@',
    );
    await tester.pumpAndSettle();
    expect(find.text('Camila Socia'), findsOneWidget);
    await tester.tap(find.text('Camila Socia'));
    await tester.pumpAndSettle();
    tester.testTextInput.hide();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('ENVIAR AVISO'));
    await tester.tap(find.text('ENVIAR AVISO'));
    await tester.pumpAndSettle();

    expect(gymDataService.sentNotice, 'student-1:Aviso personal');
  });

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
    expect(find.text('Sin plan asignado'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Plan mensual');
    await tester.ensureVisible(find.text('GUARDAR PLAN'));
    await tester.tap(find.text('GUARDAR PLAN'));
    await tester.pumpAndSettle();
    expect(gymDataService.savedMembershipPlan, 'Plan mensual');
    expect(find.text('Plan mensual'), findsNWidgets(2));

    await tester.ensureVisible(find.text('ELIMINAR SOCIO'));
    await tester.tap(find.text('ELIMINAR SOCIO'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ELIMINAR'));
    await tester.pumpAndSettle();

    expect(gymDataService.deletedStudentUid, student.uid);
    expect(find.text('Aún no hay socios registrados.'), findsOneWidget);
  });

  testWidgets('admin sees an empty state when there are no reservations', (
    WidgetTester tester,
  ) async {
    final localStorage = LocalStorageService();
    final gymDataService = _AdminGymDataService(
      localStorage,
      students: const [],
      bookings: const [],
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

    expect(
      find.text('No hay alumnos con horas reservadas para este día.'),
      findsOneWidget,
    );
    expect(
      find.textContaining('No se pudieron cargar las reservas'),
      findsNothing,
    );
  });

  testWidgets('admin cannot delete a member with activity', (
    WidgetTester tester,
  ) async {
    final localStorage = LocalStorageService();
    final student = GymUserModel(
      uid: 'student-1',
      email: 'student@example.com',
      displayName: 'Camila Alumna',
    );
    final gymDataService = _AdminGymDataService(
      localStorage,
      students: [student],
      bookings: const [],
      rejectMemberDeletion: true,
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
    await tester.tap(find.text('Socios'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(student.displayName));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('ELIMINAR SOCIO'));
    await tester.tap(find.text('ELIMINAR SOCIO'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ELIMINAR'));
    await tester.pumpAndSettle();

    expect(find.text('PERFIL DEL SOCIO'), findsOneWidget);
    expect(
      find.text(
        'No se puede eliminar al socio porque tiene reservas o registros de entrenamiento.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('admin can suspend a whole day and an individual block', (
    WidgetTester tester,
  ) async {
    final localStorage = LocalStorageService();
    final gymDataService = _AdminGymDataService(
      localStorage,
      students: const [],
      bookings: const [],
    );
    final today = DateTime.now();
    final dayKey = GymSchedule.dateKey(today);
    final firstSlot = GymSchedule.getSlotsForDate(today).first;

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

    await tester.tap(find.text('SUSPENDER DÍA'));
    await tester.pumpAndSettle();
    expect(gymDataService.suspendedClassIds, contains(dayKey));
    expect(find.text('REACTIVAR DÍA'), findsOneWidget);

    await tester.tap(find.text('REACTIVAR DÍA'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('Suspender bloque').first);
    await tester.tap(find.byTooltip('Suspender bloque').first);
    await tester.pumpAndSettle();
    expect(gymDataService.suspendedClassIds, contains(firstSlot.id));
  });
}

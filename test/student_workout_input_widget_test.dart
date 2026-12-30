import 'dart:async';

import 'package:bonobos_gym/models/booking_model.dart';
import 'package:bonobos_gym/models/member_notice_model.dart';
import 'package:bonobos_gym/models/user_model.dart';
import 'package:bonobos_gym/models/workout_models.dart';
import 'package:bonobos_gym/screens/student_home_screen.dart';
import 'package:bonobos_gym/services/auth_service.dart';
import 'package:bonobos_gym/services/chile_holiday_service.dart';
import 'package:bonobos_gym/services/gym_data_service.dart';
import 'package:bonobos_gym/services/local_storage_service.dart';
import 'package:bonobos_gym/services/rest_timer_notification_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _WorkoutDataService extends GymDataService {
  _WorkoutDataService(
    super.localStorage,
    this.exercise, {
    this.noRoutine = false,
  });

  final AssignedExerciseModel exercise;
  final bool noRoutine;
  final List<WorkoutProgressLogModel> drafts = [];
  final StreamController<List<AssignedExerciseModel>> assignedExercises =
      StreamController.broadcast();

  @override
  Future<int> syncPendingBookings() async => 0;

  @override
  Future<int> syncPendingWorkoutLogs() async => 0;

  @override
  Future<List<AssignedExerciseModel>> getExercisesForStudent(
    String studentUid,
  ) async => noRoutine ? [] : [exercise];

  @override
  Stream<List<AssignedExerciseModel>> watchExercisesForStudent(
    String studentUid,
  ) => assignedExercises.stream;

  @override
  Future<void> cacheAssignedExercises(
    List<AssignedExerciseModel> exercises, {
    String? studentUid,
  }) async {}

  @override
  Stream<List<MemberNoticeModel>> watchNoticesForStudent(String studentUid) =>
      Stream.value([]);

  @override
  Future<List<WorkoutProgressLogModel>> getStudentProgressLogs(
    String studentUid,
  ) async => [];

  @override
  Future<void> saveWorkoutSession(WorkoutSessionModel session) async {}

  @override
  WorkoutSessionModel? getWorkoutSession(String studentUid, DateTime date) =>
      null;

  @override
  Future<void> saveWorkoutDraft(WorkoutProgressLogModel log) async {
    drafts.add(log);
  }

  @override
  Future<List<GymBookingModel>> getBookingsForStudent(
    String studentUid,
  ) async => [];

  @override
  Future<Map<String, int>> getBookingCountsForSlots(
    List<String> slotIds,
  ) async => {};

  @override
  Future<Map<String, int>> getBookingCapacitiesForSlots(
    List<String> slotIds,
  ) async => {};

  @override
  Future<Set<String>> getSuspendedClassesForDate(DateTime date) async => {};
}

class _EmptyHolidayService extends ChileHolidayService {
  _EmptyHolidayService(super.localStorage);

  @override
  Future<Map<DateTime, String>> getHolidays(int year) async => {};
}

void main() {
  testWidgets('new members see an empty routine instead of sample exercises', (
    WidgetTester tester,
  ) async {
    final storage = LocalStorageService();
    final gymDataService = _WorkoutDataService(
      storage,
      AssignedExerciseModel(
        id: 'unused',
        studentUid: 'student-empty',
        name: 'No debe aparecer',
        muscleGroup: 'General',
        targetSets: 4,
        targetReps: '10',
        assignedDate: DateTime.now(),
      ),
      noRoutine: true,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: StudentHomeScreen(
          user: const GymUserModel(
            uid: 'student-empty',
            email: 'empty@example.com',
            displayName: 'Socio nuevo',
          ),
          authService: AuthService(storage),
          gymDataService: gymDataService,
          holidayService: _EmptyHolidayService(storage),
          timerNotificationService: RestTimerNotificationService(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Aún no tienes una rutina asignada. Tu entrenador la cargará pronto.',
      ),
      findsOneWidget,
    );
    expect(find.text('No debe aparecer'), findsNothing);
    expect(find.text('INICIAR RUTINA'), findsNothing);
  });

  testWidgets(
    'workout weight can be entered by keyboard and is saved locally',
    (WidgetTester tester) async {
      final storage = LocalStorageService();
      final exercise = AssignedExerciseModel(
        id: 'exercise-1',
        studentUid: 'student-1',
        name: 'Press banca',
        muscleGroup: 'Pecho',
        targetSets: 4,
        targetReps: '8',
        suggestedWeightKg: 50,
        assignedDate: DateTime.now(),
      );
      final gymDataService = _WorkoutDataService(storage, exercise);

      await tester.pumpWidget(
        MaterialApp(
          home: StudentHomeScreen(
            user: const GymUserModel(
              uid: 'student-1',
              email: 'student@example.com',
              displayName: 'Camila',
            ),
            authService: AuthService(storage),
            gymDataService: gymDataService,
            holidayService: _EmptyHolidayService(storage),
            timerNotificationService: RestTimerNotificationService(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final addedExercise = AssignedExerciseModel(
        id: 'exercise-2',
        studentUid: 'student-1',
        name: 'Remo',
        muscleGroup: 'Espalda',
        targetSets: 4,
        targetReps: '10',
        assignedDate: DateTime.now(),
      );
      gymDataService.assignedExercises.add([exercise, addedExercise]);
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView).first, const Offset(0, -700));
      await tester.pumpAndSettle();
      expect(find.text('Remo'), findsOneWidget);

      final weightInput = find
          .byWidgetPredicate(
            (widget) =>
                widget is TextField && widget.decoration?.labelText == 'KG',
          )
          .first;
      await tester.enterText(weightInput, '72.5');
      await tester.pumpAndSettle();

      expect(gymDataService.drafts, isNotEmpty);
      expect(gymDataService.drafts.last.sets.first.weightKg, 72.5);
      gymDataService.assignedExercises.add([]);
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Aún no tienes una rutina asignada. Tu entrenador la cargará pronto.',
        ),
        findsOneWidget,
      );
      expect(find.text('Press banca'), findsNothing);
      expect(find.text('Remo'), findsNothing);
      final yesterday = DateTime.now().subtract(const Duration(days: 1));
      gymDataService.assignedExercises.add([
        AssignedExerciseModel(
          id: 'yesterdays-exercise',
          studentUid: 'student-1',
          name: 'Rutina de ayer',
          muscleGroup: 'General',
          targetSets: 3,
          targetReps: '10',
          assignedDate: yesterday,
        ),
      ]);
      await tester.pumpAndSettle();
      expect(find.text('Rutina de ayer'), findsNothing);
      await gymDataService.assignedExercises.close();
    },
  );
}

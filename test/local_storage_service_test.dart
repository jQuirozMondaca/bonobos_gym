import 'dart:io';

import 'package:bonobos_gym/models/workout_models.dart';
import 'package:bonobos_gym/services/local_storage_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

void main() {
  late Directory tempDirectory;
  late LocalStorageService storage;

  setUp(() async {
    tempDirectory = await Directory.systemTemp.createTemp('bonobos-hive-test-');
    Hive.init(tempDirectory.path);
    await Future.wait([
      Hive.openBox<String>('bonobos_user_box'),
      Hive.openBox<String>('bonobos_exercises_box'),
      Hive.openBox<String>('bonobos_workout_logs_box'),
      Hive.openBox<String>('bonobos_workout_sessions_box'),
      Hive.openBox<String>('bonobos_bookings_box'),
      Hive.openBox<String>('bonobos_booking_cancellations_box'),
      Hive.openBox<String>('bonobos_holidays_box'),
    ]);
    storage = LocalStorageService();
  });

  tearDown(() async {
    await Hive.close();
    await tempDirectory.delete(recursive: true);
  });

  test(
    'saving one student routine preserves other students routines',
    () async {
      AssignedExerciseModel exercise(String id, String studentUid) {
        return AssignedExerciseModel(
          id: id,
          studentUid: studentUid,
          name: 'Sentadilla',
          muscleGroup: 'Piernas',
          targetSets: 3,
          targetReps: '10',
          assignedDate: DateTime(2026),
        );
      }

      await storage.saveAssignedExercises([exercise('a1', 'student-a')]);
      await storage.saveAssignedExercises([exercise('b1', 'student-b')]);
      await storage.saveAssignedExercises([exercise('a2', 'student-a')]);

      expect(
        storage.getAssignedExercises(studentUid: 'student-a').map((e) => e.id),
        ['a2'],
      );
      expect(
        storage.getAssignedExercises(studentUid: 'student-b').map((e) => e.id),
        ['b1'],
      );
    },
  );

  test('an empty remote routine clears the student routine cache', () async {
    final exercise = AssignedExerciseModel(
      id: 'stale-exercise',
      studentUid: 'student-a',
      name: 'Rutina vieja',
      muscleGroup: 'General',
      targetSets: 3,
      targetReps: '10',
      assignedDate: DateTime(2026),
    );
    await storage.saveAssignedExercises([exercise]);

    await storage.saveAssignedExercises([], studentUid: 'student-a');

    expect(storage.getAssignedExercises(studentUid: 'student-a'), isEmpty);
  });

  test('booking cancellation can be queued and removed', () async {
    await storage.addPendingBookingCancellation('booking-1', slotId: 'slot-1');
    expect(storage.getPendingBookingCancellations(), {'booking-1': 'slot-1'});

    await storage.removePendingBookingCancellation('booking-1');
    expect(storage.getPendingBookingCancellations(), isEmpty);
  });

  test('workout drafts and session times persist in local storage', () async {
    final startedAt = DateTime(2026, 5, 10, 8);
    final endedAt = DateTime(2026, 5, 10, 9, 15);
    final session = WorkoutSessionModel(
      studentUid: 'student-a',
      date: startedAt,
      startedAt: startedAt,
      endedAt: endedAt,
    );
    final log = WorkoutProgressLogModel(
      id: 'student-a_ex-1_2026_5_10',
      studentUid: 'student-a',
      exerciseId: 'ex-1',
      exerciseName: 'Press banca',
      date: startedAt,
      sets: const [
        SetLogEntry(setNumber: 4, weightKg: 60, reps: 8, completed: true),
      ],
      updatedAt: endedAt,
      sessionStartedAt: startedAt,
      sessionEndedAt: endedAt,
    );

    await storage.saveWorkoutSession(session);
    await storage.saveWorkoutLog(log);

    await Hive.close();
    Hive.init(tempDirectory.path);
    await Future.wait([
      Hive.openBox<String>('bonobos_workout_logs_box'),
      Hive.openBox<String>('bonobos_workout_sessions_box'),
    ]);
    storage = LocalStorageService();

    expect(storage.getWorkoutSession('student-a', startedAt)?.endedAt, endedAt);
    final restoredLog = storage.getWorkoutLogs(studentUid: 'student-a').single;
    expect(restoredLog.sessionStartedAt, startedAt);
    expect(restoredLog.sessionEndedAt, endedAt);
    expect(restoredLog.sets.single.weightKg, 60);
    expect(restoredLog.sets.single.reps, 8);
  });
}

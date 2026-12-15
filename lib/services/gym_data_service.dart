import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/booking_model.dart';
import '../models/user_model.dart';
import '../models/workout_models.dart';
import 'local_storage_service.dart';

class GymDataService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final LocalStorageService _localStorage;

  GymDataService(this._localStorage);

  Future<WorkoutProgressLogModel> saveWorkoutProgress(
    WorkoutProgressLogModel log,
  ) async {
    final updatedLog = log.copyWith(updatedAt: DateTime.now(), isSynced: false);
    await _localStorage.saveWorkoutLog(updatedLog);

    try {
      final syncedLog = updatedLog.copyWith(isSynced: true);
      await _firestore
          .collection('workout_logs')
          .doc(syncedLog.id)
          .set(syncedLog.toMap(), SetOptions(merge: true));

      await _localStorage.saveWorkoutLog(syncedLog);
      return syncedLog;
    } catch (_) {
      return updatedLog;
    }
  }

  Future<int> syncPendingWorkoutLogs() async {
    final pending = _localStorage.getUnsyncedWorkoutLogs();
    int syncedCount = 0;

    for (final log in pending) {
      try {
        final synced = log.copyWith(isSynced: true);
        await _firestore
            .collection('workout_logs')
            .doc(synced.id)
            .set(synced.toMap(), SetOptions(merge: true));
        await _localStorage.saveWorkoutLog(synced);
        syncedCount++;
      } catch (_) {
        break;
      }
    }
    return syncedCount;
  }

  Future<void> assignExerciseToStudent(AssignedExerciseModel exercise) async {
    await _firestore
        .collection('assigned_exercises')
        .doc(exercise.id)
        .set(exercise.toMap(), SetOptions(merge: true));

    final existing = _localStorage.getAssignedExercises(
      studentUid: exercise.studentUid,
    );
    final merged = [...existing.where((e) => e.id != exercise.id), exercise];
    await _localStorage.saveAssignedExercises(merged);
  }

  Future<List<AssignedExerciseModel>> getExercisesForStudent(
    String studentUid,
  ) async {
    try {
      final snapshot = await _firestore
          .collection('assigned_exercises')
          .where('studentUid', isEqualTo: studentUid)
          .get();

      final items = snapshot.docs
          .map((d) => AssignedExerciseModel.fromMap(d.data(), fallbackId: d.id))
          .toList();

      if (items.isNotEmpty) {
        await _localStorage.saveAssignedExercises(items);
        return items;
      }
      return _localStorage.getAssignedExercises(studentUid: studentUid);
    } catch (_) {
      return _localStorage.getAssignedExercises(studentUid: studentUid);
    }
  }

  Future<List<WorkoutProgressLogModel>> getStudentProgressLogs(
    String studentUid,
  ) async {
    try {
      final snapshot = await _firestore
          .collection('workout_logs')
          .where('studentUid', isEqualTo: studentUid)
          .get();

      final logs = snapshot.docs
          .map(
            (d) => WorkoutProgressLogModel.fromMap(d.data(), fallbackId: d.id),
          )
          .toList();
      logs.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return logs;
    } catch (_) {
      return _localStorage.getWorkoutLogs(studentUid: studentUid);
    }
  }

  Future<List<GymUserModel>> getAllStudents() async {
    final snapshot = await _firestore
        .collection('users')
        .where('role', isEqualTo: 'student')
        .get();

    return snapshot.docs
        .map((d) => GymUserModel.fromMap(d.data(), fallbackUid: d.id))
        .toList();
  }

  Future<List<GymBookingModel>> getBookingsForStudent(String studentUid) async {
    final local = _localStorage
        .getBookings()
        .where((b) => b.studentUid == studentUid)
        .toList();

    try {
      final snapshot = await _firestore
          .collection('bookings')
          .where('studentUid', isEqualTo: studentUid)
          .get();

      final remote = snapshot.docs
          .map((d) => GymBookingModel.fromMap(d.data(), fallbackId: d.id))
          .toList();

      for (final b in remote) {
        await _localStorage.saveBooking(b.copyWith(isSynced: true));
      }
      return remote.isNotEmpty ? remote : local;
    } catch (_) {
      return local;
    }
  }

  Future<GymBookingModel> createBooking(GymBookingModel booking) async {
    final localBooking = booking.copyWith(isSynced: false);
    await _localStorage.saveBooking(localBooking);

    try {
      final synced = localBooking.copyWith(isSynced: true);
      await _firestore
          .collection('bookings')
          .doc(synced.id)
          .set(synced.toMap());
      await _localStorage.saveBooking(synced);
      return synced;
    } catch (_) {
      return localBooking;
    }
  }

  Future<void> cancelBooking(String bookingId) async {
    await _localStorage.deleteBooking(bookingId);
    try {
      await _firestore.collection('bookings').doc(bookingId).delete();
    } catch (_) {}
  }
}

import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/constants/gym_schedule.dart';
import '../models/booking_model.dart';
import '../models/user_model.dart';
import '../models/workout_models.dart';
import 'local_storage_service.dart';

class GymDataService {
  final FirebaseFirestore? _firestoreOverride;
  final LocalStorageService _localStorage;

  GymDataService(this._localStorage, {FirebaseFirestore? firestore})
    : _firestoreOverride = firestore;

  FirebaseFirestore get _firestore =>
      _firestoreOverride ?? FirebaseFirestore.instance;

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

    final students = snapshot.docs
        .map((d) => GymUserModel.fromMap(d.data(), fallbackUid: d.id))
        .toList();
    students.sort(
      (a, b) =>
          a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()),
    );
    return students;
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
      final merged = <String, GymBookingModel>{
        for (final booking in remote)
          booking.id: booking.copyWith(isSynced: true),
        for (final booking in local.where((b) => !b.isSynced))
          booking.id: booking,
      };
      for (final bookingId
          in _localStorage.getPendingBookingCancellations().keys) {
        merged.remove(bookingId);
      }
      return merged.values.toList();
    } on FirebaseException catch (error) {
      if (!_isNetworkError(error)) rethrow;
      return local;
    }
  }

  Future<List<GymBookingModel>> getBookingsForDate(DateTime date) async {
    final startDate = _bookingDateKey(date);
    final endDate = _bookingDateKey(date.add(const Duration(days: 1)));
    final localBookings = _localStorage.getBookings().where(
      (booking) =>
          booking.bookingDate.year == date.year &&
          booking.bookingDate.month == date.month &&
          booking.bookingDate.day == date.day &&
          !booking.isSynced,
    );

    final snapshot = await _firestore
        .collection('bookings')
        .where('bookingDate', isGreaterThanOrEqualTo: startDate)
        .where('bookingDate', isLessThan: endDate)
        .get();

    final bookingsById = <String, GymBookingModel>{
      for (final document in snapshot.docs)
        document.id: GymBookingModel.fromMap(
          document.data(),
          fallbackId: document.id,
        ),
      for (final booking in localBookings) booking.id: booking,
    };
    final bookings = bookingsById.values.toList()
      ..sort((a, b) => a.slotStartDateTime.compareTo(b.slotStartDateTime));
    return bookings;
  }

  String _bookingDateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  Future<Map<String, int>> getBookingCountsForSlots(
    List<String> slotIds,
  ) async {
    final requestedSlots = slotIds.toSet();
    if (requestedSlots.isEmpty) return {};

    final counts = {for (final slotId in requestedSlots) slotId: 0};
    final ids = requestedSlots.toList();
    var remoteCountsLoaded = true;
    try {
      for (var start = 0; start < ids.length; start += 10) {
        final snapshot = await _firestore
            .collection('booking_slot_counts')
            .where(
              FieldPath.documentId,
              whereIn: ids.skip(start).take(10).toList(),
            )
            .get();
        for (final document in snapshot.docs) {
          counts[document.id] =
              (document.data()['reservedCount'] as num?)?.toInt() ?? 0;
        }
      }
    } on FirebaseException catch (error) {
      if (!_isNetworkError(error)) rethrow;
      remoteCountsLoaded = false;
    }

    if (remoteCountsLoaded) {
      for (final booking in _localStorage.getUnsyncedBookings()) {
        if (requestedSlots.contains(booking.slotId)) {
          counts[booking.slotId] = (counts[booking.slotId] ?? 0) + 1;
        }
      }
    } else {
      for (final booking in _localStorage.getBookings()) {
        if (requestedSlots.contains(booking.slotId)) {
          counts[booking.slotId] = (counts[booking.slotId] ?? 0) + 1;
        }
      }
    }

    for (final slotId
        in _localStorage.getPendingBookingCancellations().values) {
      if (requestedSlots.contains(slotId) && (counts[slotId] ?? 0) > 0) {
        counts[slotId] = counts[slotId]! - 1;
      }
    }
    return counts;
  }

  Future<void> initializeLegacyBookingCounts() async {
    final migrationRef = _firestore
        .collection('app_metadata')
        .doc('booking_counts_v1');
    final migration = await migrationRef.get();
    if (migration.exists) return;

    final snapshot = await _firestore.collection('bookings').get();
    final counts = <String, int>{};
    for (final document in snapshot.docs) {
      final slotId = document.data()['slotId'];
      if (slotId is String && slotId.isNotEmpty) {
        counts.update(
          slotId,
          (currentCount) => currentCount + 1,
          ifAbsent: () => 1,
        );
      }
    }

    final entries = counts.entries.toList();
    for (var start = 0; start < entries.length; start += 400) {
      final batch = _firestore.batch();
      for (final entry in entries.skip(start).take(400)) {
        batch.set(_firestore.collection('booking_slot_counts').doc(entry.key), {
          'reservedCount': entry.value,
        });
      }
      await batch.commit();
    }
    await migrationRef.set({'completedAt': FieldValue.serverTimestamp()});
  }

  Future<GymBookingModel> createBooking(GymBookingModel booking) async {
    try {
      final synced = await _createRemoteBooking(booking);
      await _localStorage.saveBooking(synced);
      return synced;
    } on FirebaseException catch (error) {
      if (!_isNetworkError(error)) rethrow;

      final pending = booking.copyWith(isSynced: false);
      await _localStorage.saveBooking(pending);
      return pending;
    }
  }

  Future<int> syncPendingBookings() async {
    var syncedCount = 0;

    for (final bookingId
        in _localStorage.getPendingBookingCancellations().keys) {
      try {
        await _cancelRemoteBooking(bookingId);
        await _localStorage.removePendingBookingCancellation(bookingId);
        syncedCount++;
      } on FirebaseException catch (error) {
        if (_isNetworkError(error)) return syncedCount;
        rethrow;
      }
    }

    for (final booking in _localStorage.getUnsyncedBookings()) {
      try {
        final synced = await _createRemoteBooking(booking);
        await _localStorage.saveBooking(synced);
        syncedCount++;
      } on FirebaseException catch (error) {
        if (_isNetworkError(error)) return syncedCount;
        rethrow;
      } on BookingCapacityExceededException {
        await _localStorage.deleteBooking(booking.id);
        rethrow;
      }
    }
    return syncedCount;
  }

  Future<bool> cancelBooking(String bookingId, {required String slotId}) async {
    try {
      await _cancelRemoteBooking(bookingId);
      await _localStorage.deleteBooking(bookingId);
      await _localStorage.removePendingBookingCancellation(bookingId);
      return true;
    } on FirebaseException catch (error) {
      if (!_isNetworkError(error)) rethrow;

      await _localStorage.deleteBooking(bookingId);
      await _localStorage.addPendingBookingCancellation(
        bookingId,
        slotId: slotId,
      );
      return false;
    }
  }

  Future<GymBookingModel> _createRemoteBooking(GymBookingModel booking) async {
    await _ensureBookingCountsInitialized();
    final bookingRef = _firestore.collection('bookings').doc(booking.id);
    final slotRef = _firestore
        .collection('booking_slot_counts')
        .doc(booking.slotId);

    return _firestore.runTransaction((transaction) async {
      final bookingSnapshot = await transaction.get(bookingRef);
      final countSnapshot = await transaction.get(slotRef);
      final savedCount =
          (countSnapshot.data()?['reservedCount'] as num?)?.toInt() ?? 0;

      if (bookingSnapshot.exists) {
        if (!countSnapshot.exists) {
          throw const BookingCountsNotInitializedException();
        }
        return GymBookingModel.fromMap(
          bookingSnapshot.data()!,
          fallbackId: booking.id,
        ).copyWith(isSynced: true);
      }

      if (!GymSchedule.hasAvailableSpot(
        currentReservedCount: savedCount,
        maxCapacity: GymSchedule.maxCapacityPerBlock,
      )) {
        throw const BookingCapacityExceededException();
      }

      final synced = booking.copyWith(isSynced: true);
      transaction.set(bookingRef, synced.toMap());
      transaction.set(slotRef, {'reservedCount': savedCount + 1});
      return synced;
    });
  }

  Future<void> _cancelRemoteBooking(String bookingId) async {
    await _ensureBookingCountsInitialized();
    final bookingRef = _firestore.collection('bookings').doc(bookingId);
    final initialBooking = await bookingRef.get();
    if (!initialBooking.exists) return;

    final booking = GymBookingModel.fromMap(
      initialBooking.data()!,
      fallbackId: bookingId,
    );
    final slotRef = _firestore
        .collection('booking_slot_counts')
        .doc(booking.slotId);

    await _firestore.runTransaction((transaction) async {
      final bookingSnapshot = await transaction.get(bookingRef);
      final countSnapshot = await transaction.get(slotRef);
      if (!bookingSnapshot.exists) return;
      if (!countSnapshot.exists) {
        throw const BookingCountsNotInitializedException();
      }

      final savedCount =
          (countSnapshot.data()?['reservedCount'] as num?)?.toInt() ?? 0;
      transaction.delete(bookingRef);
      transaction.set(slotRef, {
        'reservedCount': savedCount > 0 ? savedCount - 1 : 0,
      });
    });
  }

  bool _isNetworkError(FirebaseException error) {
    return const {
      'unavailable',
      'deadline-exceeded',
      'network-request-failed',
    }.contains(error.code);
  }

  Future<void> _ensureBookingCountsInitialized() async {
    final migration = await _firestore
        .collection('app_metadata')
        .doc('booking_counts_v1')
        .get();
    if (!migration.exists) {
      throw const BookingCountsNotInitializedException();
    }
  }
}

class BookingCapacityExceededException implements Exception {
  const BookingCapacityExceededException();

  @override
  String toString() => 'El bloque alcanzó su capacidad máxima.';
}

class BookingCountsNotInitializedException implements Exception {
  const BookingCountsNotInitializedException();

  @override
  String toString() =>
      'Abre la sección de administración para inicializar los conteos de reservas.';
}

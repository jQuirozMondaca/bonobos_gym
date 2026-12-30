import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/constants/gym_schedule.dart';
import '../models/booking_model.dart';
import '../models/member_notice_model.dart';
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
    } on FirebaseException catch (error) {
      if (!_isNetworkError(error)) rethrow;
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
      } on FirebaseException catch (error) {
        if (_isNetworkError(error)) break;
        rethrow;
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

  Stream<List<AssignedExerciseModel>> watchExercisesForStudent(
    String studentUid,
  ) {
    return _firestore
        .collection('assigned_exercises')
        .where('studentUid', isEqualTo: studentUid)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map(
                (document) => AssignedExerciseModel.fromMap(
                  document.data(),
                  fallbackId: document.id,
                ),
              )
              .toList(),
        );
  }

  Future<void> saveWorkoutDraft(WorkoutProgressLogModel log) =>
      _localStorage.saveWorkoutLog(log.copyWith(isSynced: false));

  Future<void> cacheAssignedExercises(
    List<AssignedExerciseModel> exercises, {
    String? studentUid,
  }) => _localStorage.saveAssignedExercises(
    exercises,
    studentUid: studentUid ?? exercises.firstOrNull?.studentUid,
  );

  Future<void> saveWorkoutSession(WorkoutSessionModel session) =>
      _localStorage.saveWorkoutSession(session);

  WorkoutSessionModel? getWorkoutSession(String studentUid, DateTime date) =>
      _localStorage.getWorkoutSession(studentUid, date);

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

      await _localStorage.saveAssignedExercises(items, studentUid: studentUid);
      return items;
    } on FirebaseException catch (error) {
      if (!_isNetworkError(error)) rethrow;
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
      final merged = <String, WorkoutProgressLogModel>{
        for (final log in logs) log.id: log.copyWith(isSynced: true),
        for (final log
            in _localStorage
                .getWorkoutLogs(studentUid: studentUid)
                .where((log) => !log.isSynced))
          log.id: log,
      };
      final result = merged.values.toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return result;
    } on FirebaseException catch (error) {
      if (!_isNetworkError(error)) rethrow;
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

  Future<void> sendMemberNotice({
    required String message,
    required String recipientId,
    required String author,
  }) async {
    final normalizedMessage = message.trim();
    if (normalizedMessage.isEmpty || normalizedMessage.length > 2000) {
      throw ArgumentError('El aviso debe tener entre 1 y 2000 caracteres.');
    }
    await _firestore.collection('avisos').add({
      'mensaje': normalizedMessage,
      'destinatarioId': recipientId,
      'fecha': FieldValue.serverTimestamp(),
      'autor': author,
      'leido': false,
    });
  }

  Stream<List<MemberNoticeModel>> watchNoticesForStudent(String studentUid) {
    return _firestore
        .collection('avisos')
        .where('destinatarioId', whereIn: [studentUid, 'todos'])
        .snapshots()
        .asyncMap((snapshot) async {
          final unreadNotices = <MemberNoticeModel>[];
          for (final document in snapshot.docs) {
            final receipt = await document.reference
                .collection('lecturas')
                .doc(studentUid)
                .get();
            if (receipt.data()?['leido'] != true) {
              unreadNotices.add(
                MemberNoticeModel.fromMap(document.id, document.data()),
              );
            }
          }
          unreadNotices.sort((a, b) => a.sentAt.compareTo(b.sentAt));
          return unreadNotices;
        });
  }

  Future<void> markNoticeAsRead({
    required String noticeId,
    required String studentUid,
  }) async {
    await _firestore
        .collection('avisos')
        .doc(noticeId)
        .collection('lecturas')
        .doc(studentUid)
        .set({'leido': true, 'fecha': FieldValue.serverTimestamp()});
  }

  Future<void> updateStudentMembershipPlan({
    required String studentUid,
    required String? membershipPlan,
  }) async {
    final normalizedPlan = membershipPlan?.trim();
    await _firestore.collection('users').doc(studentUid).update({
      'membershipPlan': normalizedPlan == null || normalizedPlan.isEmpty
          ? null
          : normalizedPlan,
    });
  }

  Future<void> deleteInactiveStudent(String studentUid) async {
    final userRef = _firestore.collection('users').doc(studentUid);
    final userSnapshot = await userRef.get(
      const GetOptions(source: Source.server),
    );
    if (!userSnapshot.exists || userSnapshot.data()?['role'] != 'student') {
      throw StateError('El socio no existe o no es una cuenta de alumno.');
    }

    final deletedUserRef = _firestore
        .collection('deleted_users')
        .doc(studentUid);
    await deletedUserRef.set({'deletedAt': FieldValue.serverTimestamp()});

    var userDeletionAttempted = false;
    try {
      final bookings = await _firestore
          .collection('bookings')
          .where('studentUid', isEqualTo: studentUid)
          .limit(1)
          .get(const GetOptions(source: Source.server));
      final workoutLogs = await _firestore
          .collection('workout_logs')
          .where('studentUid', isEqualTo: studentUid)
          .limit(1)
          .get(const GetOptions(source: Source.server));
      if (bookings.docs.isNotEmpty || workoutLogs.docs.isNotEmpty) {
        await deletedUserRef.delete();
        throw const MemberHasActivityException();
      }

      userDeletionAttempted = true;
      await userRef.delete();
    } on MemberHasActivityException {
      rethrow;
    } catch (error) {
      final deletionWasDenied =
          userDeletionAttempted &&
          error is FirebaseException &&
          error.code == 'permission-denied';
      if (!userDeletionAttempted || deletionWasDenied) {
        try {
          await deletedUserRef.delete();
        } catch (rollbackError) {
          throw StateError(
            'No se pudo eliminar al socio ni quitar la marca de bloqueo. '
            'Error: $error. Error al revertir: $rollbackError',
          );
        }
        throw StateError(
          'No se pudo eliminar al socio; se quitó la marca de bloqueo. '
          'Detalle: $error',
        );
      }

      throw StateError(
        'No se pudo finalizar el borrado; la ficha quedó bloqueada preventivamente. '
        'Reintenta cuando haya conexión. Detalle: $error',
      );
    }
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
    final localBookings = _localStorage.getBookings().where((booking) {
      return booking.bookingDate.year == date.year &&
          booking.bookingDate.month == date.month &&
          booking.bookingDate.day == date.day;
    });
    final cancelledIds = _localStorage
        .getPendingBookingCancellations()
        .keys
        .toSet();

    late final Map<String, GymBookingModel> bookingsById;
    try {
      final snapshot = await _firestore
          .collection('bookings')
          .where('bookingDate', isGreaterThanOrEqualTo: startDate)
          .where('bookingDate', isLessThan: endDate)
          .get();
      final remoteBookings = snapshot.docs
          .map(
            (document) => GymBookingModel.fromMap(
              document.data(),
              fallbackId: document.id,
            ),
          )
          .toList();
      for (final booking in remoteBookings) {
        await _localStorage.saveBooking(booking.copyWith(isSynced: true));
      }

      bookingsById = {
        for (final booking in remoteBookings)
          if (!cancelledIds.contains(booking.id)) booking.id: booking,
        for (final booking in localBookings)
          if (!booking.isSynced && !cancelledIds.contains(booking.id))
            booking.id: booking,
      };
    } on FirebaseException catch (error) {
      if (!_isNetworkError(error)) rethrow;
      bookingsById = {
        for (final booking in localBookings)
          if (!cancelledIds.contains(booking.id)) booking.id: booking,
      };
    }
    final bookings = bookingsById.values.toList()
      ..sort((a, b) => a.slotStartDateTime.compareTo(b.slotStartDateTime));
    return bookings;
  }

  Future<Set<String>> getSuspendedClassesForDate(DateTime date) async {
    final dateKey = GymSchedule.dateKey(date);
    final snapshot = await _firestore
        .collection('suspended_classes')
        .where('dateKey', isEqualTo: dateKey)
        .get();
    return {
      for (final document in snapshot.docs)
        (document.data()['slotId'] as String?)?.isNotEmpty == true
            ? document.id
            : dateKey,
    };
  }

  Future<void> setClassSuspended({
    required DateTime date,
    String? slotId,
    required bool suspended,
  }) async {
    final dateKey = GymSchedule.dateKey(date);
    final documentId = slotId ?? dateKey;
    final reference = _firestore
        .collection('suspended_classes')
        .doc(documentId);
    if (suspended) {
      await reference.set({
        'dateKey': dateKey,
        'slotId': slotId ?? '',
        'suspendedAt': FieldValue.serverTimestamp(),
      });
    } else {
      await reference.delete();
    }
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

  Future<Map<String, int>> getBookingCapacitiesForSlots(
    List<String> slotIds,
  ) async {
    final capacities = {
      for (final slotId in slotIds.toSet())
        slotId: GymSchedule.maxCapacityPerBlock,
    };
    final ids = capacities.keys.toList();
    try {
      for (var start = 0; start < ids.length; start += 10) {
        final snapshot = await _firestore
            .collection('booking_slot_capacities')
            .where(
              FieldPath.documentId,
              whereIn: ids.skip(start).take(10).toList(),
            )
            .get();
        for (final document in snapshot.docs) {
          final maxCapacity = document.data()['maxCapacity'];
          if (maxCapacity is num && maxCapacity > 0) {
            capacities[document.id] = maxCapacity.toInt();
          }
        }
      }
    } on FirebaseException catch (error) {
      if (!_isNetworkError(error)) rethrow;
    }
    return capacities;
  }

  Future<void> setBookingSlotCapacity({
    required String slotId,
    required int maxCapacity,
  }) async {
    if (maxCapacity < 1 || maxCapacity > 100) {
      throw ArgumentError.value(maxCapacity, 'maxCapacity', 'Debe ser 1-100.');
    }
    final countSnapshot = await _firestore
        .collection('booking_slot_counts')
        .doc(slotId)
        .get();
    final reservedCount =
        (countSnapshot.data()?['reservedCount'] as num?)?.toInt() ?? 0;
    if (maxCapacity < reservedCount) {
      throw StateError(
        'El aforo no puede quedar por debajo de las $reservedCount reservas existentes.',
      );
    }
    await _firestore.collection('booking_slot_capacities').doc(slotId).set({
      'maxCapacity': maxCapacity,
    });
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
      } on SlotSuspendedException {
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
    final capacityRef = _firestore
        .collection('booking_slot_capacities')
        .doc(booking.slotId);

    return _firestore.runTransaction((transaction) async {
      final bookingSnapshot = await transaction.get(bookingRef);
      final countSnapshot = await transaction.get(slotRef);
      final capacitySnapshot = await transaction.get(capacityRef);
      final dateKey = GymSchedule.dateKey(booking.bookingDate);
      final slotSuspension = await transaction.get(
        _firestore.collection('suspended_classes').doc(booking.slotId),
      );
      final dateSuspension = await transaction.get(
        _firestore.collection('suspended_classes').doc(dateKey),
      );
      final savedCount =
          (countSnapshot.data()?['reservedCount'] as num?)?.toInt() ?? 0;
      final maxCapacity =
          (capacitySnapshot.data()?['maxCapacity'] as num?)?.toInt() ??
          GymSchedule.maxCapacityPerBlock;

      if (slotSuspension.exists || dateSuspension.exists) {
        throw const SlotSuspendedException();
      }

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
        maxCapacity: maxCapacity,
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

class SlotSuspendedException implements Exception {
  const SlotSuspendedException();

  @override
  String toString() => 'Este bloque está suspendido por administración.';
}

class MemberHasActivityException implements Exception {
  const MemberHasActivityException();

  @override
  String toString() =>
      'No se puede eliminar al socio porque tiene reservas o registros de entrenamiento.';
}

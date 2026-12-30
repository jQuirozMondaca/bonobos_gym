import 'dart:convert';

import 'package:hive_flutter/hive_flutter.dart';

import '../models/booking_model.dart';
import '../models/user_model.dart';
import '../models/workout_models.dart';

/// Servicio de persistencia local en el equipo móvil usando Hive.
/// Permite guardar avances de entrenamiento, rutinas asignadas, reservas
/// y perfil de usuario sin depender de conexión inmediata a internet.
class LocalStorageService {
  static const String _userBoxName = 'bonobos_user_box';
  static const String _exercisesBoxName = 'bonobos_exercises_box';
  static const String _logsBoxName = 'bonobos_workout_logs_box';
  static const String _sessionsBoxName = 'bonobos_workout_sessions_box';
  static const String _bookingsBoxName = 'bonobos_bookings_box';
  static const String _bookingCancellationsBoxName =
      'bonobos_booking_cancellations_box';
  static const String _holidaysBoxName = 'bonobos_holidays_box';

  static const String _currentUserKey = 'current_user';

  /// Inicializa Hive y abre las cajas locales necesarias.
  Future<void> init() async {
    await Hive.initFlutter();
    await Future.wait([
      Hive.openBox<String>(_userBoxName),
      Hive.openBox<String>(_exercisesBoxName),
      Hive.openBox<String>(_logsBoxName),
      Hive.openBox<String>(_sessionsBoxName),
      Hive.openBox<String>(_bookingsBoxName),
      Hive.openBox<String>(_bookingCancellationsBoxName),
      Hive.openBox<String>(_holidaysBoxName),
    ]);
  }

  // ---------------------------------------------------------------------------
  // USUARIO EN CACHÉ LOCAL
  // ---------------------------------------------------------------------------

  Future<void> saveCurrentUser(GymUserModel? user) async {
    final box = Hive.box<String>(_userBoxName);
    if (user == null) {
      await box.delete(_currentUserKey);
      return;
    }
    await box.put(_currentUserKey, jsonEncode(user.toMap()));
  }

  GymUserModel? getCachedUser() {
    final box = Hive.box<String>(_userBoxName);
    final raw = box.get(_currentUserKey);
    if (raw == null || raw.isEmpty) return null;
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    return GymUserModel.fromMap(decoded);
  }

  Future<void> saveCachedChileHolidays(
    int year,
    Map<DateTime, String> holidays,
  ) async {
    final box = Hive.box<String>(_holidaysBoxName);
    final encoded = {
      for (final entry in holidays.entries)
        _formatDateKey(entry.key): entry.value,
    };
    await box.put('chile_$year', jsonEncode(encoded));
  }

  Map<DateTime, String>? getCachedChileHolidays(int year) {
    final raw = Hive.box<String>(_holidaysBoxName).get('chile_$year');
    if (raw == null) return null;

    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    return {
      for (final entry in decoded.entries)
        DateTime.parse(entry.key): entry.value as String,
    };
  }

  String _formatDateKey(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  // ---------------------------------------------------------------------------
  // EJERCICIOS ASIGNADOS POR ADMIN / COACH
  // ---------------------------------------------------------------------------

  Future<void> saveAssignedExercises(
    List<AssignedExerciseModel> exercises, {
    String? studentUid,
  }) async {
    final ownerUid = studentUid ?? exercises.firstOrNull?.studentUid;
    if (ownerUid == null) return;

    final box = Hive.box<String>(_exercisesBoxName);
    final previousForStudent = getAssignedExercises(studentUid: ownerUid);
    for (final exercise in previousForStudent) {
      await box.delete(exercise.id);
    }

    for (final exercise in exercises) {
      await box.put(exercise.id, jsonEncode(exercise.toMap()));
    }
  }

  List<AssignedExerciseModel> getAssignedExercises({String? studentUid}) {
    final box = Hive.box<String>(_exercisesBoxName);
    final list = box.values.map((raw) {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return AssignedExerciseModel.fromMap(map);
    }).toList();

    if (studentUid == null) return list;
    return list.where((e) => e.studentUid == studentUid).toList();
  }

  // ---------------------------------------------------------------------------
  // REGISTROS DE AVANCE DE ENTRENAMIENTO (PESOS Y REPETICIONES)
  // ---------------------------------------------------------------------------

  /// Guarda o actualiza un registro de avance localmente en el equipo.
  Future<void> saveWorkoutLog(WorkoutProgressLogModel log) async {
    final box = Hive.box<String>(_logsBoxName);
    await box.put(log.id, jsonEncode(log.toMap()));
  }

  List<WorkoutProgressLogModel> getWorkoutLogs({String? studentUid}) {
    final box = Hive.box<String>(_logsBoxName);
    final logs = box.values.map((raw) {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return WorkoutProgressLogModel.fromMap(map);
    }).toList();

    final filtered = studentUid == null
        ? logs
        : logs.where((l) => l.studentUid == studentUid).toList();

    filtered.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return filtered;
  }

  /// Devuelve únicamente los registros que aún no se han subido a Firebase.
  List<WorkoutProgressLogModel> getUnsyncedWorkoutLogs() {
    return getWorkoutLogs().where((log) => !log.isSynced).toList();
  }

  Future<void> saveWorkoutSession(WorkoutSessionModel session) async {
    final box = Hive.box<String>(_sessionsBoxName);
    await box.put(
      _workoutSessionKey(session.studentUid, session.date),
      jsonEncode(session.toMap()),
    );
  }

  WorkoutSessionModel? getWorkoutSession(String studentUid, DateTime date) {
    final raw = Hive.box<String>(_sessionsBoxName)
        .get(_workoutSessionKey(studentUid, date));
    if (raw == null) return null;
    return WorkoutSessionModel.fromMap(jsonDecode(raw) as Map<String, dynamic>);
  }

  String _workoutSessionKey(String studentUid, DateTime date) =>
      '${studentUid}_${_formatDateKey(date)}';

  // ---------------------------------------------------------------------------
  // RESERVAS DE HORARIOS
  // ---------------------------------------------------------------------------

  Future<void> saveBooking(GymBookingModel booking) async {
    final box = Hive.box<String>(_bookingsBoxName);
    await box.put(booking.id, jsonEncode(booking.toMap()));
  }

  Future<void> deleteBooking(String bookingId) async {
    final box = Hive.box<String>(_bookingsBoxName);
    await box.delete(bookingId);
  }

  List<GymBookingModel> getBookings() {
    final box = Hive.box<String>(_bookingsBoxName);
    return box.values.map((raw) {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return GymBookingModel.fromMap(map);
    }).toList();
  }

  List<GymBookingModel> getUnsyncedBookings() {
    return getBookings().where((b) => !b.isSynced).toList();
  }

  Future<void> addPendingBookingCancellation(
    String bookingId, {
    required String slotId,
  }) async {
    final box = Hive.box<String>(_bookingCancellationsBoxName);
    await box.put(bookingId, slotId);
  }

  Map<String, String> getPendingBookingCancellations() {
    final box = Hive.box<String>(_bookingCancellationsBoxName);
    return Map<String, String>.from(box.toMap());
  }

  Future<void> removePendingBookingCancellation(String bookingId) async {
    final box = Hive.box<String>(_bookingCancellationsBoxName);
    await box.delete(bookingId);
  }
}

import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../core/constants/gym_schedule.dart';
import '../core/theme/app_theme.dart';
import '../models/booking_model.dart';
import '../models/member_notice_model.dart';
import '../models/user_model.dart';
import '../models/workout_models.dart';
import '../services/alarm_sound_player.dart';
import '../services/auth_service.dart';
import '../services/chile_holiday_service.dart';
import '../services/gym_data_service.dart';
import '../services/push_notification_service.dart';
import '../services/rest_timer_countdown.dart';
import '../services/rest_timer_notification_service.dart';
import '../widgets/brand_widgets.dart';
import '../widgets/student_profile_tab.dart';

/// Pantalla principal para los alumnos de Bonobos Gym.
/// Integra:
/// 1) Registro de ejercicios, pesos y repeticiones (guardado local + Firebase).
/// 2) Cronómetro de descanso programable (90s, 120s, 180s) con alarma.
/// 3) Reserva de horarios por día con fecha (ej. "Lun 26"), aforo de 12 y
///    cancelación con mínimo 3 horas de anticipación.
/// 4) Perfil de usuario con foto (cámara/galería), estadísticas y cambio de clave.
class StudentHomeScreen extends StatefulWidget {
  final GymUserModel user;
  final AuthService authService;
  final GymDataService gymDataService;
  final ChileHolidayService holidayService;
  final RestTimerNotificationService timerNotificationService;
  final PushNotificationService? pushNotificationService;

  const StudentHomeScreen({
    super.key,
    required this.user,
    required this.authService,
    required this.gymDataService,
    required this.holidayService,
    required this.timerNotificationService,
    this.pushNotificationService,
  });

  @override
  State<StudentHomeScreen> createState() => _StudentHomeScreenState();
}

class _StudentHomeScreenState extends State<StudentHomeScreen>
    with WidgetsBindingObserver {
  static const int _setsPerExercise = 4;

  int _currentTabIndex = 0;

  // --- Estado de Rutina y Avances ---
  bool _loadingExercises = true;
  bool _loadingHolidays = true;
  List<AssignedExerciseModel> _exercises = [];
  List<WorkoutProgressLogModel> _allProgressLogs = [];
  WorkoutSessionModel? _workoutSession;
  StreamSubscription<List<AssignedExerciseModel>>? _exerciseSubscription;
  String? _exerciseStreamError;
  Map<DateTime, String> _holidaysByDate = {};
  String? _holidayError;
  // Mapa exerciseId -> lista de series editables del día
  final Map<String, List<SetLogEntry>> _sessionSetsByExercise = {};
  // Mapa exerciseId -> último registro guardado (para ver estado isSynced)
  final Map<String, WorkoutProgressLogModel> _savedLogsByExercise = {};

  // --- Estado del Cronómetro de Descanso ---
  Timer? _restTimer;
  Timer? _dayChangeTimer;
  DateTime? _timerDeadline;
  int _selectedPresetSeconds = 120;
  int _remainingSeconds = 120;
  bool _isTimerRunning = false;
  bool _isPreparingTimer = false;
  bool _alarmTriggered = false;
  bool _backgroundNotificationsEnabled = false;
  bool _backgroundNotificationIsExact = false;
  bool _wasInBackgroundDuringTimer = false;
  final AlarmSoundPlayer _alarmPlayer = AlarmSoundPlayer();

  // --- Estado de Horarios y Reservas ---
  String? _bookingError;
  late List<DateTime> _weekDays;
  // Conteos agregados por bloque; los datos personales se limitan a mis reservas.
  final Map<String, int> _slotBookingCounts = {};
  final Set<String> _myBookedSlotIds = {};
  final Set<String> _suspendedClassIds = {};
  final Map<String, int> _slotCapacities = {};
  StreamSubscription<List<MemberNoticeModel>>? _noticeSubscription;
  final Set<String> _handledNoticeIds = {};
  DateTime _routineDate = DateTime.now();
  int _routineLoadRequestId = 0;
  String? _noticeError;
  bool _showingNotice = false;
  List<MemberNoticeModel> _pendingNotices = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initWeekDays();
    _routineDate = _dateOnly(DateTime.now());
    _dayChangeTimer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => _refreshRoutineForCurrentDate(),
    );
    unawaited(_loadHolidays());
    _listenForAssignedExercises();
    _listenForNotices();
    unawaited(_initializePushNotifications());
    _loadInitialData();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _exerciseSubscription?.cancel();
    _noticeSubscription?.cancel();
    _dayChangeTimer?.cancel();
    _restTimer?.cancel();
    unawaited(_cancelTimerNotification());
    _alarmPlayer.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      if (_isTimerRunning) _wasInBackgroundDuringTimer = true;
      return;
    }

    if (state == AppLifecycleState.resumed) {
      _refreshRoutineForCurrentDate();
      final notificationWillHaveAlerted =
          _wasInBackgroundDuringTimer && _backgroundNotificationIsExact;
      _wasInBackgroundDuringTimer = false;
      _updateTimerFromClock(
        notificationWillHaveAlerted: notificationWillHaveAlerted,
      );
    }
  }

  DateTime _dateOnly(DateTime date) =>
      DateTime(date.year, date.month, date.day);

  void _refreshRoutineForCurrentDate() {
    final today = _dateOnly(DateTime.now());
    if (GymSchedule.dateKey(today) == GymSchedule.dateKey(_routineDate)) {
      return;
    }

    _routineDate = today;
    _weekDays = List.generate(7, (index) => today.add(Duration(days: index)));
    setState(() {
      _exercises = [];
      _sessionSetsByExercise.clear();
      _savedLogsByExercise.clear();
      _workoutSession = null;
      _loadingExercises = true;
    });
    unawaited(_loadHolidays());
    unawaited(_loadInitialData());
  }

  Future<void> _initializePushNotifications() async {
    final service = widget.pushNotificationService;
    if (service == null) return;
    try {
      await service.initializeForStudent(widget.user.uid);
    } catch (error) {
      if (mounted) setState(() => _noticeError = error.toString());
    }
  }

  void _listenForNotices() {
    _noticeSubscription = widget.gymDataService
        .watchNoticesForStudent(widget.user.uid)
        .listen(
          (notices) {
            if (!mounted) return;
            setState(() {
              _pendingNotices = notices;
              _noticeError = null;
            });
            _showNextNotice();
          },
          onError: (Object error) {
            if (mounted) setState(() => _noticeError = error.toString());
          },
        );
  }

  void _showNextNotice() {
    if (!mounted || _showingNotice) return;
    MemberNoticeModel? nextNotice;
    for (final notice in _pendingNotices) {
      if (_handledNoticeIds.add(notice.id)) {
        nextNotice = notice;
        break;
      }
    }
    if (nextNotice == null) return;

    _showingNotice = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Aviso del entrenador'),
          content: SingleChildScrollView(child: Text(nextNotice!.message)),
          actions: [
            TextButton(
              onPressed: () async {
                try {
                  await widget.gymDataService.markNoticeAsRead(
                    noticeId: nextNotice!.id,
                    studentUid: widget.user.uid,
                  );
                  if (dialogContext.mounted) {
                    Navigator.of(dialogContext).pop();
                  }
                } catch (error) {
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('No se pudo marcar el aviso: $error'),
                      ),
                    );
                  }
                }
              },
              child: const Text('ENTENDIDO'),
            ),
          ],
        ),
      );
      _showingNotice = false;
      _showNextNotice();
    });
  }

  /// Genera 7 días consecutivos a partir de hoy para mostrar "Lun 26", "Mar 27", etc.
  void _initWeekDays() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    _weekDays = List.generate(7, (i) => today.add(Duration(days: i)));
  }

  DateTime get _selectedBookingDay => _weekDays.first;

  String _formatSelectedBookingDate(DateTime date) {
    final dateText =
        '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
    return '${GymSchedule.formatDayWithDate(date)} · $dateText';
  }

  void _changeBookingDate(DateTime date) {
    final selectedDate = DateTime(date.year, date.month, date.day);
    setState(() {
      _weekDays = List.generate(
        7,
        (index) => selectedDate.add(Duration(days: index)),
      );
    });
    unawaited(_loadHolidays());
    unawaited(_loadBookings());
  }

  Future<void> _pickBookingDate() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: _selectedBookingDay,
      firstDate: today,
      lastDate: DateTime(2100),
    );
    if (pickedDate != null) _changeBookingDate(pickedDate);
  }

  Future<void> _loadHolidays() async {
    setState(() {
      _loadingHolidays = true;
      _holidayError = null;
    });
    try {
      final years = _weekDays.map((day) => day.year).toSet();
      final holidaysByYear = await Future.wait(
        years.map(widget.holidayService.getHolidays),
      );
      final holidays = <DateTime, String>{
        for (final yearHolidays in holidaysByYear) ...yearHolidays,
      };
      if (!mounted) return;
      setState(() {
        _holidaysByDate = holidays;
        _loadingHolidays = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingHolidays = false;
        _holidayError = error.toString();
      });
    }
  }

  String? _holidayNameFor(DateTime date) =>
      _holidaysByDate[DateTime(date.year, date.month, date.day)];

  /// Carga ejercicios asignados, intenta sincronizar pendientes y prepara series base.
  Future<void> _loadInitialData() async {
    final requestId = ++_routineLoadRequestId;
    final today = _dateOnly(DateTime.now());
    if (mounted) {
      setState(() {
        _loadingExercises = true;
        _exercises = [];
        _sessionSetsByExercise.clear();
        _savedLogsByExercise.clear();
        _workoutSession = null;
        _exerciseStreamError = null;
      });
    }

    List<AssignedExerciseModel> loaded = [];
    String? loadError;
    String? routineError;
    try {
      await widget.gymDataService.syncPendingBookings();
    } catch (error) {
      loadError = error.toString();
    }

    try {
      await widget.gymDataService.syncPendingWorkoutLogs();
      loaded = await widget.gymDataService.getExercisesForStudent(
        widget.user.uid,
      );
    } catch (error) {
      loadError ??= error.toString();
      routineError = error.toString();
    }

    final todayKey = GymSchedule.dateKey(today);
    final exercisesToUse = loaded
        .where(
          (exercise) => GymSchedule.dateKey(exercise.assignedDate) == todayKey,
        )
        .toList();
    List<WorkoutProgressLogModel> savedLogs = [];
    try {
      savedLogs = await widget.gymDataService.getStudentProgressLogs(
        widget.user.uid,
      );
    } catch (error) {
      loadError ??= error.toString();
      routineError ??= error.toString();
    }

    final dailyLogs = savedLogs
        .where((log) => GymSchedule.dateKey(log.date) == todayKey)
        .toList();
    final dailyLogsByExercise = {
      for (final log in dailyLogs) log.exerciseId: log,
    };
    final sessionSets = <String, List<SetLogEntry>>{};
    for (final ex in exercisesToUse) {
      final dailyLog = dailyLogsByExercise[ex.id];
      sessionSets[ex.id] = List.generate(
        _setsPerExercise,
        (index) => SetLogEntry(
          setNumber: index + 1,
          weightKg: dailyLog != null && index < dailyLog.sets.length
              ? dailyLog.sets[index].weightKg
              : ex.suggestedWeightKg,
          reps: dailyLog != null && index < dailyLog.sets.length
              ? dailyLog.sets[index].reps
              : _parseInitialReps(ex.targetReps),
          completed: dailyLog != null && index < dailyLog.sets.length
              ? dailyLog.sets[index].completed
              : false,
        ),
      );
    }

    final savedSession = widget.gymDataService.getWorkoutSession(
      widget.user.uid,
      today,
    );
    final logStartedAt = dailyLogs
        .map((log) => log.sessionStartedAt)
        .whereType<DateTime>()
        .firstOrNull;
    final logEndedAt = dailyLogs
        .map((log) => log.sessionEndedAt)
        .whereType<DateTime>()
        .firstOrNull;
    if (!mounted || requestId != _routineLoadRequestId) return;
    if (GymSchedule.dateKey(DateTime.now()) != todayKey) {
      _refreshRoutineForCurrentDate();
      return;
    }
    setState(() {
      _exercises = exercisesToUse;
      _allProgressLogs = savedLogs;
      _sessionSetsByExercise
        ..clear()
        ..addAll(sessionSets);
      _savedLogsByExercise.clear();
      _workoutSession =
          savedSession ??
          (logStartedAt == null
              ? null
              : WorkoutSessionModel(
                  studentUid: widget.user.uid,
                  date: today,
                  startedAt: logStartedAt,
                  endedAt: logEndedAt,
                ));
      _loadingExercises = false;
      _exerciseStreamError = routineError;
      for (final log in savedLogs) {
        if (GymSchedule.dateKey(log.date) == todayKey) {
          _savedLogsByExercise.putIfAbsent(log.exerciseId, () => log);
        }
      }
    });
    await _loadBookings();
    if (loadError != null && mounted) {
      setState(() => _bookingError = loadError);
    }
  }

  void _listenForAssignedExercises() {
    _exerciseSubscription = widget.gymDataService
        .watchExercisesForStudent(widget.user.uid)
        .listen(
          (items) => unawaited(_applyAssignedExercises(items)),
          onError: (Object error) {
            if (!mounted) return;
            setState(() => _exerciseStreamError = error.toString());
          },
        );
  }

  Future<void> _applyAssignedExercises(
    List<AssignedExerciseModel> assignedExercises,
  ) async {
    String? cacheError;
    try {
      await widget.gymDataService.cacheAssignedExercises(
        assignedExercises,
        studentUid: widget.user.uid,
      );
    } catch (error) {
      cacheError = error.toString();
    }
    if (!mounted) return;
    final todayKey = GymSchedule.dateKey(DateTime.now());
    final exercises = assignedExercises
        .where(
          (exercise) => GymSchedule.dateKey(exercise.assignedDate) == todayKey,
        )
        .toList();
    setState(() {
      final existingIds = exercises.map((exercise) => exercise.id).toSet();
      _sessionSetsByExercise.removeWhere(
        (exerciseId, _) => !existingIds.contains(exerciseId),
      );
      for (final exercise in exercises) {
        _sessionSetsByExercise.putIfAbsent(
          exercise.id,
          () => List.generate(
            _setsPerExercise,
            (index) => SetLogEntry(
              setNumber: index + 1,
              weightKg: exercise.suggestedWeightKg,
              reps: _parseInitialReps(exercise.targetReps),
            ),
          ),
        );
      }
      _exercises = exercises;
      _exerciseStreamError = cacheError;
    });
  }

  Future<void> _loadBookings() async {
    final slotIds = _weekDays
        .expand((day) => GymSchedule.getSlotsForDate(day))
        .map((slot) => slot.id)
        .toList();

    try {
      final bookings = await widget.gymDataService.getBookingsForStudent(
        widget.user.uid,
      );
      final counts = await widget.gymDataService.getBookingCountsForSlots(
        slotIds,
      );
      final capacities = await widget.gymDataService
          .getBookingCapacitiesForSlots(slotIds);
      final suspended = await widget.gymDataService.getSuspendedClassesForDate(
        _selectedBookingDay,
      );
      final mySlotIds = <String>{};
      for (final booking in bookings) {
        mySlotIds.add(booking.slotId);
      }

      if (!mounted) return;
      setState(() {
        _slotBookingCounts
          ..clear()
          ..addAll(counts);
        _slotCapacities
          ..clear()
          ..addAll(capacities);
        _myBookedSlotIds
          ..clear()
          ..addAll(mySlotIds);
        _suspendedClassIds
          ..clear()
          ..addAll(suspended);
        _bookingError = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _bookingError = error.toString());
    }
  }

  int _parseInitialReps(String targetReps) {
    final match = RegExp(r'\d+').firstMatch(targetReps);
    return match != null ? int.tryParse(match.group(0)!) ?? 10 : 10;
  }

  // ---------------------------------------------------------------------------
  // LÓGICA DE REGISTRO DE SERIES Y SINCRONIZACIÓN
  // ---------------------------------------------------------------------------

  void _updateSetValues({
    required String exerciseId,
    required int setIndex,
    double? weightKg,
    int? reps,
    bool? completed,
    int? exerciseRestSeconds,
  }) {
    if (_workoutSession?.endedAt != null) return;
    final currentList = _sessionSetsByExercise[exerciseId];
    if (currentList == null || setIndex >= currentList.length) return;

    final updatedItem = currentList[setIndex].copyWith(
      weightKg: weightKg,
      reps: reps,
      completed: completed,
    );

    setState(() {
      currentList[setIndex] = updatedItem;
    });
    _ensureWorkoutStarted();
    final exercise = _exercises.firstWhere((item) => item.id == exerciseId);
    unawaited(_saveWorkoutDraft(exercise));

    // Si el alumno marca la serie como completada, iniciamos el cronómetro de descanso
    if (completed == true) {
      _startTimer(seconds: exerciseRestSeconds ?? _selectedPresetSeconds);
    }
  }

  void _ensureWorkoutStarted() {
    if (_workoutSession != null) return;
    final now = DateTime.now();
    final session = WorkoutSessionModel(
      studentUid: widget.user.uid,
      date: DateTime(now.year, now.month, now.day),
      startedAt: now,
    );
    setState(() => _workoutSession = session);
    unawaited(_persistWorkoutSession(session));
  }

  Future<void> _persistWorkoutSession(WorkoutSessionModel session) async {
    try {
      await widget.gymDataService.saveWorkoutSession(session);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppTheme.dangerRed,
          content: Text('No se pudo guardar la sesión: $error'),
        ),
      );
    }
  }

  WorkoutProgressLogModel _buildProgressLog(
    AssignedExerciseModel exercise, {
    DateTime? endedAt,
  }) {
    final today = DateTime.now();
    final logId =
        '${widget.user.uid}_${exercise.id}_${today.year}_${today.month}_${today.day}';
    return WorkoutProgressLogModel(
      id: logId,
      studentUid: widget.user.uid,
      exerciseId: exercise.id,
      exerciseName: exercise.name,
      date: DateTime(today.year, today.month, today.day),
      sets: List.unmodifiable(_sessionSetsByExercise[exercise.id] ?? []),
      updatedAt: DateTime.now(),
      sessionStartedAt: _workoutSession?.startedAt,
      sessionEndedAt: endedAt ?? _workoutSession?.endedAt,
      isSynced: false,
    );
  }

  Future<void> _saveWorkoutDraft(AssignedExerciseModel exercise) async {
    try {
      final draft = _buildProgressLog(exercise);
      await widget.gymDataService.saveWorkoutDraft(draft);
      if (!mounted) return;
      setState(() {
        _savedLogsByExercise[exercise.id] = draft;
        _allProgressLogs = [
          draft,
          ..._allProgressLogs.where((log) => log.id != draft.id),
        ];
      });
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppTheme.dangerRed,
          content: Text('No se pudo guardar el avance del día: $error'),
        ),
      );
    }
  }

  Future<void> _saveExerciseProgress(AssignedExerciseModel exercise) async {
    _ensureWorkoutStarted();
    final log = _buildProgressLog(exercise);

    try {
      // Guarda en el equipo móvil y luego sincroniza con Firebase
      final saved = await widget.gymDataService.saveWorkoutProgress(log);

      if (!mounted) return;
      setState(() {
        _savedLogsByExercise[exercise.id] = saved;
        _allProgressLogs = [
          saved,
          ..._allProgressLogs.where((entry) => entry.id != saved.id),
        ];
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppTheme.surfaceDark,
          content: Text(
            saved.isSynced
                ? 'Guardado en equipo y sincronizado con Firebase ✓'
                : 'Guardado en el equipo (pendiente de sync con Firebase)',
            style: const TextStyle(color: AppTheme.textWhite),
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppTheme.dangerRed,
          content: Text('No se pudo guardar el avance: $error'),
        ),
      );
    }
  }

  Future<void> _finishWorkoutRoutine() async {
    final session = _workoutSession;
    if (session == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Inicia la rutina antes de finalizarla.')),
      );
      return;
    }
    if (session.endedAt != null) return;

    final endedAt = DateTime.now();
    final finishedSession = WorkoutSessionModel(
      studentUid: session.studentUid,
      date: session.date,
      startedAt: session.startedAt,
      endedAt: endedAt,
    );
    setState(() => _workoutSession = finishedSession);

    try {
      await widget.gymDataService.saveWorkoutSession(finishedSession);
      final logs = _exercises
          .map((exercise) => _buildProgressLog(exercise, endedAt: endedAt))
          .toList();
      for (final log in logs) {
        await widget.gymDataService.saveWorkoutDraft(log);
      }
      for (final exercise in _exercises) {
        final saved = await widget.gymDataService.saveWorkoutProgress(
          _buildProgressLog(exercise, endedAt: endedAt),
        );
        if (!mounted) return;
        setState(() {
          _savedLogsByExercise[exercise.id] = saved;
          _allProgressLogs = [
            saved,
            ..._allProgressLogs.where((entry) => entry.id != saved.id),
          ];
        });
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Rutina finalizada. Duración: ${_formatWorkoutDuration(endedAt.difference(session.startedAt))}.',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppTheme.dangerRed,
          content: Text('No se pudo finalizar la rutina: $error'),
        ),
      );
    }
  }

  String _formatWorkoutDuration(Duration duration) {
    final hours = duration.inHours.toString().padLeft(2, '0');
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    return '$hours:$minutes h';
  }

  // ---------------------------------------------------------------------------
  // LÓGICA DEL CRONÓMETRO DE DESCANSO (90s, 120s, 180s + ALARMA)
  // ---------------------------------------------------------------------------

  void _selectPreset(int seconds) {
    _restTimer?.cancel();
    _timerDeadline = null;
    _backgroundNotificationsEnabled = false;
    _backgroundNotificationIsExact = false;
    _wasInBackgroundDuringTimer = false;
    unawaited(_cancelTimerNotification());
    _alarmPlayer.stop();
    setState(() {
      _selectedPresetSeconds = seconds;
      _remainingSeconds = seconds;
      _isTimerRunning = false;
      _alarmTriggered = false;
    });
  }

  void _adjustSeconds(int delta) {
    _updateTimerFromClock();
    final next = (_remainingSeconds + delta).clamp(15, 600);
    final deadline = _isTimerRunning
        ? DateTime.now().add(Duration(seconds: next))
        : null;
    setState(() {
      _remainingSeconds = next;
      _alarmTriggered = false;
      if (deadline != null) _timerDeadline = deadline;
    });
    if (deadline != null && _backgroundNotificationsEnabled) {
      unawaited(_scheduleTimerNotification(deadline));
    }
  }

  Future<void> _startTimer({int? seconds}) async {
    if (_isPreparingTimer) return;
    _restTimer?.cancel();
    await _alarmPlayer.stop();
    if (!mounted) return;

    final durationSeconds =
        seconds ??
        (_remainingSeconds <= 0 ? _selectedPresetSeconds : _remainingSeconds);
    setState(() => _isPreparingTimer = true);

    var notificationStatus = RestTimerNotificationStatus.unsupported;
    Object? notificationError;
    try {
      notificationStatus = await widget.timerNotificationService
          .requestPermissions();
    } catch (error) {
      notificationError = error;
    }
    if (!mounted) return;

    final deadline = DateTime.now().add(Duration(seconds: durationSeconds));
    _timerDeadline = deadline;
    _backgroundNotificationsEnabled = false;
    _backgroundNotificationIsExact = false;
    setState(() {
      if (seconds != null) _selectedPresetSeconds = seconds;
      _remainingSeconds = durationSeconds;
      _isTimerRunning = true;
      _isPreparingTimer = false;
      _alarmTriggered = false;
    });

    _restTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _updateTimerFromClock(),
    );

    if (notificationStatus == RestTimerNotificationStatus.enabled ||
        notificationStatus == RestTimerNotificationStatus.approximate) {
      try {
        await widget.timerNotificationService.schedule(deadline);
        _backgroundNotificationsEnabled = true;
        _backgroundNotificationIsExact =
            notificationStatus == RestTimerNotificationStatus.enabled;
      } catch (error) {
        notificationError = error;
      }
    }

    if (!mounted) return;
    final message = notificationError != null
        ? 'No se pudo programar el aviso en segundo plano: $notificationError'
        : switch (notificationStatus) {
            RestTimerNotificationStatus.denied => 'Sin permiso de notificaciones. El cronómetro avisará al volver a la app.',
            RestTimerNotificationStatus.approximate => 'Aviso programado; Android podría retrasarlo sin permiso de alarma exacta.',
            RestTimerNotificationStatus.unsupported => 'Este dispositivo no admite avisos en segundo plano; el cronómetro seguirá contando.',
            RestTimerNotificationStatus.enabled => null,
          };
    if (message != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  void _updateTimerFromClock({bool notificationWillHaveAlerted = false}) {
    if (!_isTimerRunning || _timerDeadline == null) return;

    final seconds = RestTimerCountdown.secondsRemaining(
      _timerDeadline!,
      DateTime.now(),
    );
    if (seconds == 0) {
      _finishTimer(playAlarm: !notificationWillHaveAlerted);
    } else if (seconds != _remainingSeconds && mounted) {
      setState(() => _remainingSeconds = seconds);
    }
  }

  void _finishTimer({required bool playAlarm}) {
    _restTimer?.cancel();
    _timerDeadline = null;
    _backgroundNotificationsEnabled = false;
    _backgroundNotificationIsExact = false;
    if (!playAlarm) unawaited(_cancelTimerNotification());
    if (mounted) {
      setState(() {
        _remainingSeconds = 0;
        _isTimerRunning = false;
        _alarmTriggered = !playAlarm;
      });
    }
    if (playAlarm) unawaited(_triggerAlarm(repeatCount: 3));
  }

  Future<void> _scheduleTimerNotification(DateTime deadline) async {
    try {
      await widget.timerNotificationService.schedule(deadline);
    } catch (error) {
      _backgroundNotificationsEnabled = false;
      _backgroundNotificationIsExact = false;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo actualizar el aviso: $error')),
      );
    }
  }

  Future<void> _cancelTimerNotification() async {
    try {
      await widget.timerNotificationService.cancel();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo cancelar el aviso: $error')),
      );
    }
  }

  void _pauseTimer() {
    _updateTimerFromClock();
    if (!_isTimerRunning) return;
    _restTimer?.cancel();
    _timerDeadline = null;
    _backgroundNotificationsEnabled = false;
    _backgroundNotificationIsExact = false;
    unawaited(_cancelTimerNotification());
    setState(() {
      _isTimerRunning = false;
      _wasInBackgroundDuringTimer = false;
    });
  }

  void _resetTimer() {
    _restTimer?.cancel();
    _timerDeadline = null;
    _backgroundNotificationsEnabled = false;
    _backgroundNotificationIsExact = false;
    _wasInBackgroundDuringTimer = false;
    unawaited(_cancelTimerNotification());
    _alarmPlayer.stop();
    setState(() {
      _isTimerRunning = false;
      _alarmTriggered = false;
      _remainingSeconds = _selectedPresetSeconds;
    });
  }

  /// Dispara gorila.mp3, señal sonora del sistema y vibración al llegar a 0.
  Future<void> _triggerAlarm({int repeatCount = 1}) async {
    _restTimer?.cancel();
    _timerDeadline = null;
    _backgroundNotificationsEnabled = false;
    _backgroundNotificationIsExact = false;
    unawaited(_cancelTimerNotification());
    if (mounted) {
      setState(() {
        _remainingSeconds = 0;
        _isTimerRunning = false;
      });
    }
    if (!kIsWeb) {
      HapticFeedback.heavyImpact();
      SystemSound.play(SystemSoundType.alert);
    }
    try {
      await _alarmPlayer.playAlarm(
        assetPath: 'sounds/gorila.mp3',
        repeatCount: repeatCount,
      );
    } catch (_) {
      // Si falla el reproductor de audio, el sonido del sistema y vibración ya actuaron
    }

    if (!mounted) return;
    setState(() {
      _remainingSeconds = 0;
      _isTimerRunning = false;
      _alarmTriggered = true;
    });
  }

  String _formatCountdown(int totalSeconds) {
    final mins = (totalSeconds ~/ 60).toString().padLeft(2, '0');
    final secs = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  // ---------------------------------------------------------------------------
  // LÓGICA DE RESERVAS Y CANCELACIÓN (AFORO 12 / ANTICIPACIÓN 3 HORAS)
  // ---------------------------------------------------------------------------

  Future<void> _toggleSlotBooking(DateTime day, GymTimeSlot slot) async {
    final maxCapacity = _slotCapacities[slot.id] ?? slot.maxCapacity;
    final alreadyBooked = _myBookedSlotIds.contains(slot.id);
    if (_holidayNameFor(day) != null && !alreadyBooked) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No se puede reservar en un día festivo.'),
        ),
      );
      return;
    }
    if (!alreadyBooked &&
        (_suspendedClassIds.contains(GymSchedule.dateKey(day)) ||
            _suspendedClassIds.contains(slot.id))) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: AppTheme.dangerRed,
          content: Text('Este bloque fue suspendido por administración.'),
        ),
      );
      return;
    }
    final bookedCount = _slotBookingCounts[slot.id] ?? 0;

    if (alreadyBooked) {
      // Validar regla de cancelación mínima de 3 horas antes del bloque
      final allowed = GymSchedule.canCancelBooking(
        bookingDate: day,
        slot: slot,
      );
      if (!allowed) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: AppTheme.dangerRed,
            content: Text(
              'No puedes cancelar: faltan menos de 3 horas para el inicio del bloque.',
            ),
          ),
        );
        return;
      }

      try {
        final synced = await widget.gymDataService.cancelBooking(
          '${widget.user.uid}_${slot.id}',
          slotId: slot.id,
        );
        if (!mounted) return;
        setState(() {
          _myBookedSlotIds.remove(slot.id);
          _slotBookingCounts[slot.id] = (bookedCount - 1).clamp(0, maxCapacity);
        });
        if (!synced) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Cancelación guardada en el equipo y pendiente de sincronización.',
              ),
            ),
          );
        }
        await _loadBookings();
      } catch (error) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppTheme.dangerRed,
            content: Text('No se pudo cancelar la reserva: $error'),
          ),
        );
      }
      return;
    }

    if (!GymSchedule.hasAvailableSpot(
      currentReservedCount: bookedCount,
      maxCapacity: maxCapacity,
    )) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppTheme.dangerRed,
          content: Text(
            'Bloque completo: se alcanzó el aforo máximo de $maxCapacity personas.',
          ),
        ),
      );
      return;
    }

    final booking = GymBookingModel(
      id: '${widget.user.uid}_${slot.id}',
      studentUid: widget.user.uid,
      studentName: widget.user.displayName,
      slotId: slot.id,
      slotRangeText: slot.rangeText,
      bookingDate: day,
      slotStartDateTime: GymSchedule.slotStartDateTime(day, slot),
      createdAt: DateTime.now(),
      isSynced: false,
    );

    try {
      final savedBooking = await widget.gymDataService.createBooking(booking);
      if (!mounted) return;
      setState(() {
        _myBookedSlotIds.add(slot.id);
        _slotBookingCounts[slot.id] = bookedCount + 1;
      });
      if (!savedBooking.isSynced) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Reserva guardada en el equipo y pendiente de sincronización.',
            ),
          ),
        );
      }
      await _loadBookings();
    } on BookingCapacityExceededException {
      await _loadBookings();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: AppTheme.dangerRed,
          content: Text('Bloque completo: se alcanzó el aforo máximo.'),
        ),
      );
    } on SlotSuspendedException {
      await _loadBookings();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: AppTheme.dangerRed,
          content: Text('Este bloque fue suspendido por administración.'),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppTheme.dangerRed,
          content: Text('No se pudo reservar el bloque: $error'),
        ),
      );
    }
  }

  // ---------------------------------------------------------------------------
  // CONSTRUCCIÓN DE UI
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final pages = [
      _buildRoutineTab(),
      _buildTimerTab(),
      _buildScheduleTab(),
      StudentProfileTab(
        user: widget.user,
        authService: widget.authService,
        exercises: _exercises,
        sessionSetsByExercise: _sessionSetsByExercise,
        savedLogsByExercise: _savedLogsByExercise,
        progressLogs: _allProgressLogs,
        totalBookedSlots: _myBookedSlotIds.length,
      ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const BonobosLogoBadge(size: 46),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('BONOBOS GYM', style: TextStyle(fontSize: 15)),
                Text(
                  widget.user.displayName,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppTheme.acidLime,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Cerrar sesión',
            icon: const Icon(Icons.logout, color: AppTheme.textMuted),
            onPressed: () async {
              await widget.authService.signOut();
            },
          ),
        ],
      ),
      body: SafeArea(child: pages[_currentTabIndex]),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _currentTabIndex,
        backgroundColor: AppTheme.surfaceDark,
        selectedItemColor: AppTheme.acidLime,
        unselectedItemColor: AppTheme.textMuted,
        type: BottomNavigationBarType.fixed,
        onTap: (index) => setState(() => _currentTabIndex = index),
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.fitness_center),
            label: 'Rutina',
          ),
          BottomNavigationBarItem(icon: Icon(Icons.timer), label: 'Descanso'),
          BottomNavigationBarItem(
            icon: Icon(Icons.calendar_month),
            label: 'Reservas',
          ),
          BottomNavigationBarItem(icon: Icon(Icons.person), label: 'Perfil'),
        ],
      ),
    );
  }

  /// Pestaña 1: Registro de ejercicios, pesos y repeticiones.
  Widget _buildRoutineTab() {
    if (_loadingExercises) {
      return const Center(
        child: CircularProgressIndicator(color: AppTheme.acidLime),
      );
    }

    if (_exercises.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.fitness_center,
                size: 52,
                color: AppTheme.acidLime,
              ),
              const SizedBox(height: 16),
              Text(
                'Aún no tienes una rutina asignada. Tu entrenador la cargará pronto.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (_exerciseStreamError != null) ...[
                const SizedBox(height: 12),
                Text(
                  'No se pudo actualizar la rutina: $_exerciseStreamError',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppTheme.warningAmber),
                ),
              ],
              if (_noticeError != null) ...[
                const SizedBox(height: 12),
                Text(
                  'Avisos push no disponibles: $_noticeError',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppTheme.textMuted),
                ),
              ],
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: _exercises.length + 1,
      separatorBuilder: (_, _) => const SizedBox(height: 14),
      itemBuilder: (context, index) {
        if (index == 0) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'RUTINA DEL DÍA',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 4),
              Text(
                'Registra kilos y repeticiones. Se guarda en tu equipo y sincroniza con Firebase.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (_exerciseStreamError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'No se pudo actualizar la rutina en vivo: $_exerciseStreamError',
                    style: const TextStyle(color: AppTheme.warningAmber),
                  ),
                ),
              if (_noticeError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Avisos push no disponibles: $_noticeError',
                    style: const TextStyle(color: AppTheme.textMuted),
                  ),
                ),
              const SizedBox(height: 10),
              if (_workoutSession?.endedAt == null)
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: _workoutSession == null
                            ? () {
                                _ensureWorkoutStarted();
                              }
                            : _finishWorkoutRoutine,
                        icon: Icon(
                          _workoutSession == null
                              ? Icons.play_arrow
                              : Icons.flag_outlined,
                        ),
                        label: Text(
                          _workoutSession == null
                              ? 'INICIAR RUTINA'
                              : 'FINALIZAR RUTINA',
                        ),
                      ),
                    ),
                  ],
                )
              else
                Text(
                  'Rutina finalizada · Duración: ${_formatWorkoutDuration(_workoutSession!.endedAt!.difference(_workoutSession!.startedAt))}',
                  style: const TextStyle(
                    color: AppTheme.acidLime,
                    fontWeight: FontWeight.w700,
                  ),
                ),
            ],
          );
        }

        final exercise = _exercises[index - 1];
        final sets = _sessionSetsByExercise[exercise.id] ?? [];
        final lastLog = _savedLogsByExercise[exercise.id];

        return Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            exercise.name,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          Text(
                            '${exercise.muscleGroup} · Series: ${sets.length}x${exercise.targetReps} · Descanso: ${exercise.restSeconds}s',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    if (lastLog != null)
                      Icon(
                        lastLog.isSynced
                            ? Icons.cloud_done
                            : Icons.phone_android,
                        color: lastLog.isSynced
                            ? AppTheme.acidLime
                            : AppTheme.warningAmber,
                        size: 20,
                      ),
                  ],
                ),
                if (exercise.notes.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    exercise.notes,
                    style: const TextStyle(
                      color: AppTheme.acidLime,
                      fontSize: 12,
                    ),
                  ),
                ],
                const SizedBox(height: 12),

                // Filas de cada serie
                ...List.generate(sets.length, (sIdx) {
                  final s = sets[sIdx];
                  final isWarmupSet = index == 1 && sIdx < 3;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 54,
                          child: Text(
                            'S${s.setNumber}\n${isWarmupSet ? 'Aprox.' : 'Trabajo'}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 11,
                            ),
                          ),
                        ),
                        Expanded(
                          child: _WorkoutNumberField(
                            label: 'KG',
                            value: s.weightKg,
                            decimal: true,
                            maxValue: 500,
                            onChanged: (value) => _updateSetValues(
                              exerciseId: exercise.id,
                              setIndex: sIdx,
                              weightKg: value,
                            ),
                            enabled: _workoutSession?.endedAt == null,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _WorkoutNumberField(
                            label: 'REPS',
                            value: s.reps.toDouble(),
                            decimal: false,
                            maxValue: 100,
                            onChanged: (value) => _updateSetValues(
                              exerciseId: exercise.id,
                              setIndex: sIdx,
                              reps: value.toInt(),
                            ),
                            enabled: _workoutSession?.endedAt == null,
                          ),
                        ),
                        const SizedBox(width: 8),
                        InkWell(
                          onTap: _workoutSession?.endedAt != null
                              ? null
                              : () => _updateSetValues(
                                  exerciseId: exercise.id,
                                  setIndex: sIdx,
                                  completed: !s.completed,
                                  exerciseRestSeconds: exercise.restSeconds,
                                ),
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: s.completed
                                  ? AppTheme.acidLime
                                  : AppTheme.backgroundBlack,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: s.completed
                                    ? AppTheme.acidLime
                                    : AppTheme.borderDark,
                              ),
                            ),
                            child: Icon(
                              Icons.check,
                              color: s.completed
                                  ? AppTheme.backgroundBlack
                                  : AppTheme.textMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }),

                const SizedBox(height: 6),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _workoutSession?.endedAt != null
                        ? null
                        : () => _saveExerciseProgress(exercise),
                    icon: const Icon(Icons.save_outlined, size: 18),
                    label: const Text('GUARDAR AVANCE'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Pestaña 2: Cronómetro de descanso programable (90s, 120s, 180s) con alarma.
  Widget _buildTimerTab() {
    final presets = [90, 120, 180];

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Text(
              'CRONÓMETRO DE DESCANSO',
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            const SizedBox(height: 6),
            Text(
              'Selecciona 90s, 120s o 180s y programa tu descanso entre series.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 20),

            // Botones de tiempos programables
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: presets.map((sec) {
                final selected = _selectedPresetSeconds == sec;
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: ChoiceChip(
                    label: Text('${sec}s'),
                    selected: selected,
                    selectedColor: AppTheme.acidLime,
                    backgroundColor: AppTheme.surfaceDark,
                    onSelected: _isPreparingTimer
                        ? null
                        : (_) => _selectPreset(sec),
                    labelStyle: TextStyle(
                      color: selected
                          ? AppTheme.backgroundBlack
                          : AppTheme.textWhite,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                );
              }).toList(),
            ),

            const SizedBox(height: 28),

            // Reloj circular
            Container(
              width: 210,
              height: 210,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppTheme.surfaceDark,
                border: Border.all(
                  color: _alarmTriggered
                      ? AppTheme.warningAmber
                      : AppTheme.acidLime,
                  width: 4,
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    _formatCountdown(_remainingSeconds),
                    style: const TextStyle(
                      fontSize: 44,
                      fontWeight: FontWeight.w900,
                      color: AppTheme.textWhite,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _alarmTriggered
                        ? '¡TIEMPO CUMPLIDO!'
                        : (_isTimerRunning ? 'DESCANSANDO...' : 'LISTO'),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: _alarmTriggered
                          ? AppTheme.warningAmber
                          : AppTheme.acidLime,
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 24),

            // Ajuste rápido +/- 15 segundos
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                OutlinedButton(
                  onPressed: _isPreparingTimer
                      ? null
                      : () => _adjustSeconds(-15),
                  child: const Text('-15s'),
                ),
                const SizedBox(width: 12),
                OutlinedButton(
                  onPressed: _isPreparingTimer
                      ? null
                      : () => _adjustSeconds(15),
                  child: const Text('+15s'),
                ),
              ],
            ),

            const SizedBox(height: 18),

            // Controles principales
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ElevatedButton.icon(
                  onPressed: _isPreparingTimer
                      ? null
                      : _isTimerRunning
                      ? _pauseTimer
                      : () => _startTimer(),
                  icon: _isPreparingTimer
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(_isTimerRunning ? Icons.pause : Icons.play_arrow),
                  label: Text(
                    _isPreparingTimer
                        ? 'PREPARANDO...'
                        : _isTimerRunning
                        ? 'PAUSAR'
                        : 'INICIAR',
                  ),
                ),
                const SizedBox(width: 12),
                OutlinedButton.icon(
                  onPressed: _isPreparingTimer ? null : _resetTimer,
                  icon: const Icon(Icons.replay),
                  label: const Text('REINICIAR'),
                ),
              ],
            ),

            const SizedBox(height: 12),
            TextButton.icon(
              onPressed: _isPreparingTimer ? null : _triggerAlarm,
              icon: const Icon(Icons.alarm, color: AppTheme.acidLime),
              label: const Text(
                'Probar alarma de inicio/fin',
                style: TextStyle(color: AppTheme.acidLime),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Pestaña 3: Selección de reservas por día, aforo 12 y regla 3h.
  Widget _buildScheduleTab() {
    final selectedDay = _selectedBookingDay;
    final holidayName = _holidayNameFor(selectedDay);
    final slots = holidayName == null
        ? GymSchedule.getSlotsForDate(selectedDay)
        : <GymTimeSlot>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'RESERVAS',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 4),
              Text(
                '· Cancela hasta 3 hrs antelación.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  IconButton(
                    tooltip: 'Día anterior',
                    onPressed:
                        selectedDay.isAfter(
                          DateTime(
                            DateTime.now().year,
                            DateTime.now().month,
                            DateTime.now().day,
                          ),
                        )
                        ? () => _changeBookingDate(
                            selectedDay.subtract(const Duration(days: 1)),
                          )
                        : null,
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _pickBookingDate,
                      icon: const Icon(Icons.calendar_month),
                      label: Text(
                        _formatSelectedBookingDate(selectedDay),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Día siguiente',
                    onPressed: () => _changeBookingDate(
                      selectedDay.add(const Duration(days: 1)),
                    ),
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (_bookingError != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              'No se pudieron sincronizar todos los datos: $_bookingError',
              style: const TextStyle(color: AppTheme.warningAmber),
            ),
          ),
        const SizedBox(height: 12),

        // Lista de bloques del día seleccionado
        Expanded(
          child: _loadingHolidays
              ? const Center(child: CircularProgressIndicator())
              : _holidayError != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'No se pudieron cargar los feriados: $_holidayError',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: AppTheme.dangerRed),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: _loadHolidays,
                        child: const Text('REINTENTAR'),
                      ),
                    ],
                  ),
                )
              : holidayName != null
              ? Center(
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.event_busy,
                            color: AppTheme.dangerRed,
                            size: 36,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            holidayName,
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(color: AppTheme.dangerRed),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 4),
                          const Text('Día festivo: no hay turnos disponibles.'),
                        ],
                      ),
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                  itemCount: slots.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, idx) {
                    final slot = slots[idx];
                    final bookedCount = _slotBookingCounts[slot.id] ?? 0;
                    final maxCapacity =
                        _slotCapacities[slot.id] ?? slot.maxCapacity;
                    final isMine = _myBookedSlotIds.contains(slot.id);
                    final isSuspended =
                        _suspendedClassIds.contains(
                          GymSchedule.dateKey(selectedDay),
                        ) ||
                        _suspendedClassIds.contains(slot.id);
                    final isFull =
                        !GymSchedule.hasAvailableSpot(
                          currentReservedCount: bookedCount,
                          maxCapacity: maxCapacity,
                        ) ||
                        (isSuspended && !isMine);
                    final canCancelNow = GymSchedule.canCancelBooking(
                      bookingDate: selectedDay,
                      slot: slot,
                    );

                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${slot.label} · ${slot.rangeText}',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium,
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    isSuspended
                                        ? 'CLASE SUSPENDIDA'
                                        : 'Aforo: $bookedCount / $maxCapacity personas (${slot.durationMinutes} min)',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: isFull
                                          ? AppTheme.dangerRed
                                          : AppTheme.textMuted,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (isMine)
                              OutlinedButton(
                                onPressed: canCancelNow
                                    ? () =>
                                          _toggleSlotBooking(selectedDay, slot)
                                    : null,
                                style: OutlinedButton.styleFrom(
                                  backgroundColor: canCancelNow
                                      ? Colors.transparent
                                      : AppTheme.borderDark,
                                  disabledBackgroundColor: AppTheme.borderDark,
                                  side: BorderSide(
                                    color: canCancelNow
                                        ? AppTheme.dangerRed
                                        : AppTheme.borderDark,
                                  ),
                                ),
                                child: Text(
                                  canCancelNow ? 'CANCELAR' : 'ANULADO',
                                  style: TextStyle(
                                    color: canCancelNow
                                        ? AppTheme.dangerRed
                                        : AppTheme.textMuted,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12,
                                  ),
                                ),
                              )
                            else
                              ElevatedButton(
                                onPressed: isFull || isSuspended
                                    ? null
                                    : () =>
                                          _toggleSlotBooking(selectedDay, slot),
                                child: Text(
                                  isSuspended
                                      ? 'SUSPENDIDO'
                                      : isFull
                                      ? 'LLENO'
                                      : 'RESERVAR',
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _WorkoutNumberField extends StatefulWidget {
  final String label;
  final double value;
  final bool decimal;
  final bool enabled;
  final double maxValue;
  final ValueChanged<double> onChanged;

  const _WorkoutNumberField({
    required this.label,
    required this.value,
    required this.decimal,
    required this.enabled,
    required this.maxValue,
    required this.onChanged,
  });

  @override
  State<_WorkoutNumberField> createState() => _WorkoutNumberFieldState();
}

class _WorkoutNumberFieldState extends State<_WorkoutNumberField> {
  late final TextEditingController _controller;
  late final FocusNode _focusNode;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: _formatValue(widget.value));
    _focusNode = FocusNode();
  }

  @override
  void didUpdateWidget(covariant _WorkoutNumberField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_focusNode.hasFocus && oldWidget.value != widget.value) {
      _controller.text = _formatValue(widget.value);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  String _formatValue(double value) =>
      widget.decimal ? value.toStringAsFixed(1) : value.toInt().toString();

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _controller,
      focusNode: _focusNode,
      enabled: widget.enabled,
      keyboardType: TextInputType.numberWithOptions(decimal: widget.decimal),
      inputFormatters: [
        FilteringTextInputFormatter.allow(
          widget.decimal ? RegExp(r'^\d*\.?\d{0,1}') : RegExp(r'^\d*'),
        ),
      ],
      onChanged: (text) {
        final value = double.tryParse(text);
        if (value != null && value >= 0 && value <= widget.maxValue) {
          widget.onChanged(value);
        }
      },
      textAlign: TextAlign.center,
      decoration: InputDecoration(
        labelText: widget.label,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        suffixText: widget.label == 'KG' ? 'kg' : null,
      ),
      style: const TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w700,
        color: AppTheme.textWhite,
      ),
    );
  }
}

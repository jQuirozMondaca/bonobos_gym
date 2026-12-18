import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../core/constants/gym_schedule.dart';
import '../core/theme/app_theme.dart';
import '../models/booking_model.dart';
import '../models/user_model.dart';
import '../models/workout_models.dart';
import '../services/alarm_sound_player.dart';
import '../services/auth_service.dart';
import '../services/chile_holiday_service.dart';
import '../services/gym_data_service.dart';
import '../services/rest_timer_countdown.dart';
import '../services/rest_timer_notification_service.dart';
import '../widgets/brand_widgets.dart';
import '../widgets/student_profile_tab.dart';

/// Pantalla principal para los alumnos de Bonobos Gym.
/// Integra:
/// 1) Registro de ejercicios, pesos y repeticiones (guardado local + Firebase).
/// 2) Cronómetro de descanso programable (90s, 120s, 180s) con alarma.
/// 3) Reserva de horarios por día con fecha (ej. "Lun 26"), aforo de 15 y
///    cancelación con mínimo 3 horas de anticipación.
/// 4) Perfil de usuario con foto (cámara/galería), estadísticas y cambio de clave.
class StudentHomeScreen extends StatefulWidget {
  final GymUserModel user;
  final AuthService authService;
  final GymDataService gymDataService;
  final ChileHolidayService holidayService;
  final RestTimerNotificationService timerNotificationService;

  const StudentHomeScreen({
    super.key,
    required this.user,
    required this.authService,
    required this.gymDataService,
    required this.holidayService,
    required this.timerNotificationService,
  });

  @override
  State<StudentHomeScreen> createState() => _StudentHomeScreenState();
}

class _StudentHomeScreenState extends State<StudentHomeScreen>
    with WidgetsBindingObserver {
  int _currentTabIndex = 0;

  // --- Estado de Rutina y Avances ---
  bool _loadingExercises = true;
  bool _loadingHolidays = true;
  List<AssignedExerciseModel> _exercises = [];
  Map<DateTime, String> _holidaysByDate = {};
  String? _holidayError;
  // Mapa exerciseId -> lista de series editables del día
  final Map<String, List<SetLogEntry>> _sessionSetsByExercise = {};
  // Mapa exerciseId -> último registro guardado (para ver estado isSynced)
  final Map<String, WorkoutProgressLogModel> _savedLogsByExercise = {};

  // --- Estado del Cronómetro de Descanso ---
  Timer? _restTimer;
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
  int _selectedDayIndex = 0;
  // Conteos agregados por bloque; los datos personales se limitan a mis reservas.
  final Map<String, int> _slotBookingCounts = {};
  final Set<String> _myBookedSlotIds = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initWeekDays();
    unawaited(_loadHolidays());
    _loadInitialData();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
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
      final notificationWillHaveAlerted =
          _wasInBackgroundDuringTimer && _backgroundNotificationIsExact;
      _wasInBackgroundDuringTimer = false;
      _updateTimerFromClock(
        notificationWillHaveAlerted: notificationWillHaveAlerted,
      );
    }
  }

  /// Genera 7 días consecutivos a partir de hoy para mostrar "Lun 26", "Mar 27", etc.
  void _initWeekDays() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    _weekDays = List.generate(7, (i) => today.add(Duration(days: i)));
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
    if (mounted) setState(() => _loadingExercises = true);

    List<AssignedExerciseModel> loaded = [];
    String? loadError;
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
    }

    final exercisesToUse = loaded.isNotEmpty
        ? loaded
        : _defaultStarterExercises(widget.user.uid);
    List<WorkoutProgressLogModel> savedLogs = [];
    try {
      savedLogs = await widget.gymDataService.getStudentProgressLogs(
        widget.user.uid,
      );
    } catch (error) {
      loadError ??= error.toString();
    }

    for (final ex in exercisesToUse) {
      _sessionSetsByExercise[ex.id] = List.generate(
        ex.targetSets,
        (index) => SetLogEntry(
          setNumber: index + 1,
          weightKg: ex.suggestedWeightKg,
          reps: _parseInitialReps(ex.targetReps),
          completed: false,
        ),
      );
    }

    if (!mounted) return;
    setState(() {
      _exercises = exercisesToUse;
      _loadingExercises = false;
      for (final log in savedLogs) {
        _savedLogsByExercise.putIfAbsent(log.exerciseId, () => log);
      }
    });
    await _loadBookings();
    if (loadError != null && mounted) {
      setState(() => _bookingError = loadError);
    }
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
      final mySlotIds = <String>{};
      for (final booking in bookings) {
        mySlotIds.add(booking.slotId);
      }

      if (!mounted) return;
      setState(() {
        _slotBookingCounts
          ..clear()
          ..addAll(counts);
        _myBookedSlotIds
          ..clear()
          ..addAll(mySlotIds);
        _bookingError = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _bookingError = error.toString());
    }
  }

  List<AssignedExerciseModel> _defaultStarterExercises(String uid) {
    final now = DateTime.now();
    return [
      AssignedExerciseModel(
        id: 'ex_press_banca',
        studentUid: uid,
        name: 'Press Banca Plano',
        muscleGroup: 'Pecho',
        targetSets: 4,
        targetReps: '10',
        suggestedWeightKg: 60,
        restSeconds: 120,
        notes: 'Controla la bajada en 2 segundos.',
        assignedDate: now,
      ),
      AssignedExerciseModel(
        id: 'ex_sentadilla',
        studentUid: uid,
        name: 'Sentadilla en Barra',
        muscleGroup: 'Piernas',
        targetSets: 4,
        targetReps: '8',
        suggestedWeightKg: 80,
        restSeconds: 180,
        notes: 'Mantén torso firme y profundidad cómoda.',
        assignedDate: now,
      ),
      AssignedExerciseModel(
        id: 'ex_remo_polea',
        studentUid: uid,
        name: 'Remo en Polea Baja',
        muscleGroup: 'Espalda',
        targetSets: 3,
        targetReps: '12',
        suggestedWeightKg: 50,
        restSeconds: 90,
        notes: 'Aprieta escápulas al final de cada repetición.',
        assignedDate: now,
      ),
    ];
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

    // Si el alumno marca la serie como completada, iniciamos el cronómetro de descanso
    if (completed == true) {
      _startTimer(seconds: exerciseRestSeconds ?? _selectedPresetSeconds);
    }
  }

  Future<void> _saveExerciseProgress(AssignedExerciseModel exercise) async {
    final sets = _sessionSetsByExercise[exercise.id] ?? [];
    final today = DateTime.now();
    final logId =
        '${widget.user.uid}_${exercise.id}_${today.year}_${today.month}_${today.day}';

    final log = WorkoutProgressLogModel(
      id: logId,
      studentUid: widget.user.uid,
      exerciseId: exercise.id,
      exerciseName: exercise.name,
      date: today,
      sets: sets,
      updatedAt: DateTime.now(),
      isSynced: false,
    );

    // Guarda en el equipo móvil y luego sincroniza con Firebase
    final saved = await widget.gymDataService.saveWorkoutProgress(log);

    if (!mounted) return;
    setState(() {
      _savedLogsByExercise[exercise.id] = saved;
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
    HapticFeedback.heavyImpact();
    SystemSound.play(SystemSoundType.alert);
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
  // LÓGICA DE RESERVAS Y CANCELACIÓN (AFORO 15 / ANTICIPACIÓN 3 HORAS)
  // ---------------------------------------------------------------------------

  Future<void> _toggleSlotBooking(DateTime day, GymTimeSlot slot) async {
    final alreadyBooked = _myBookedSlotIds.contains(slot.id);
    if (_holidayNameFor(day) != null && !alreadyBooked) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No se puede reservar en un día festivo.'),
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
          _slotBookingCounts[slot.id] = (bookedCount - 1).clamp(
            0,
            slot.maxCapacity,
          );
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

    // Validar aforo máximo de 15 personas
    if (!GymSchedule.hasAvailableSpot(
      currentReservedCount: bookedCount,
      maxCapacity: slot.maxCapacity,
    )) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: AppTheme.dangerRed,
          content: Text(
            'Bloque completo: se alcanzó el aforo máximo de 15 personas.',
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
      body: Stack(
        children: [
          const GorillaWatermarkBackground(opacity: 0.06),
          SafeArea(child: pages[_currentTabIndex]),
        ],
      ),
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
            label: 'Horarios',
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
                            '${exercise.muscleGroup} · Meta: ${exercise.targetSets}x${exercise.targetReps} · Descanso: ${exercise.restSeconds}s',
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
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 54,
                          child: Text(
                            'Serie ${s.setNumber}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        Expanded(
                          child: _NumberAdjustBox(
                            label: 'KG',
                            valueText: s.weightKg.toStringAsFixed(1),
                            onDecrement: () => _updateSetValues(
                              exerciseId: exercise.id,
                              setIndex: sIdx,
                              weightKg: (s.weightKg - 2.5).clamp(0, 500),
                            ),
                            onIncrement: () => _updateSetValues(
                              exerciseId: exercise.id,
                              setIndex: sIdx,
                              weightKg: (s.weightKg + 2.5).clamp(0, 500),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _NumberAdjustBox(
                            label: 'REPS',
                            valueText: '${s.reps}',
                            onDecrement: () => _updateSetValues(
                              exerciseId: exercise.id,
                              setIndex: sIdx,
                              reps: (s.reps - 1).clamp(0, 100),
                            ),
                            onIncrement: () => _updateSetValues(
                              exerciseId: exercise.id,
                              setIndex: sIdx,
                              reps: (s.reps + 1).clamp(0, 100),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        InkWell(
                          onTap: () => _updateSetValues(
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
                    onPressed: () => _saveExerciseProgress(exercise),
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

  /// Pestaña 3: Selección de horarios por día con fecha, aforo 15 y regla 3h.
  Widget _buildScheduleTab() {
    final selectedDay = _weekDays[_selectedDayIndex];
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
                'HORARIOS',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 4),
              Text(
                'L-V 08:00–22:30 · S-D 09:00–14:00 · Bloques ~1:40h · Máx 15 cupos · Cancela hasta 3h antes.',
                style: Theme.of(context).textTheme.bodySmall,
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

        // Selector horizontal de días con formato "Lun 26"
        SizedBox(
          height: 62,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            scrollDirection: Axis.horizontal,
            itemCount: _weekDays.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, idx) {
              final day = _weekDays[idx];
              final isSelected = idx == _selectedDayIndex;
              final name = _holidayNameFor(day);
              final isHoliday = name != null;
              return Tooltip(
                message: name ?? GymSchedule.formatDayWithDate(day),
                child: GestureDetector(
                  onTap: () => setState(() => _selectedDayIndex = idx),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: isHoliday
                          ? AppTheme.dangerRed
                          : isSelected
                          ? AppTheme.acidLime
                          : AppTheme.surfaceDark,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isSelected && isHoliday
                            ? AppTheme.textWhite
                            : isSelected
                            ? AppTheme.acidLime
                            : isHoliday
                            ? AppTheme.dangerRed
                            : AppTheme.borderDark,
                        width: isSelected && isHoliday ? 2 : 1,
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          GymSchedule.formatDayWithDate(day),
                          style: TextStyle(
                            color: isHoliday
                                ? AppTheme.textWhite
                                : isSelected
                                ? AppTheme.backgroundBlack
                                : AppTheme.textWhite,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (isHoliday)
                          const Text(
                            'FERIADO',
                            style: TextStyle(
                              color: AppTheme.textWhite,
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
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
                    final isMine = _myBookedSlotIds.contains(slot.id);
                    final isFull = !GymSchedule.hasAvailableSpot(
                      currentReservedCount: bookedCount,
                      maxCapacity: slot.maxCapacity,
                    );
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
                                    'Aforo: $bookedCount / ${slot.maxCapacity} personas (${slot.durationMinutes} min)',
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
                                onPressed: isFull
                                    ? null
                                    : () =>
                                          _toggleSlotBooking(selectedDay, slot),
                                child: Text(isFull ? 'LLENO' : 'RESERVAR'),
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

/// Control compacto con botones `-` y `+` para ajustar kilos o repeticiones.
class _NumberAdjustBox extends StatelessWidget {
  final String label;
  final String valueText;
  final VoidCallback onDecrement;
  final VoidCallback onIncrement;

  const _NumberAdjustBox({
    required this.label,
    required this.valueText,
    required this.onDecrement,
    required this.onIncrement,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 40,
      decoration: BoxDecoration(
        color: AppTheme.backgroundBlack,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.borderDark),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          InkWell(
            onTap: onDecrement,
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 6),
              child: Icon(Icons.remove, size: 16, color: AppTheme.textMuted),
            ),
          ),
          Text(
            '$valueText $label',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
          ),
          InkWell(
            onTap: onIncrement,
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 6),
              child: Icon(Icons.add, size: 16, color: AppTheme.acidLime),
            ),
          ),
        ],
      ),
    );
  }
}

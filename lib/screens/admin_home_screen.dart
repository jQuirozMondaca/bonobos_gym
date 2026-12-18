import 'package:material_ui/material_ui.dart';

import '../core/constants/gym_schedule.dart';
import '../core/theme/app_theme.dart';
import '../models/booking_model.dart';
import '../models/user_model.dart';
import '../models/workout_models.dart';
import '../services/auth_service.dart';
import '../services/gym_data_service.dart';
import '../widgets/brand_widgets.dart';

/// Panel de administración / coach para Bonobos Gym.
/// Permite:
/// 1) Seleccionar un alumno.
/// 2) Revisar su progreso registrado (pesos, repeticiones y series).
/// 3) Crear y asignar nuevos ejercicios a su rutina.
class AdminHomeScreen extends StatefulWidget {
  final GymUserModel adminUser;
  final AuthService authService;
  final GymDataService gymDataService;

  const AdminHomeScreen({
    super.key,
    required this.adminUser,
    required this.authService,
    required this.gymDataService,
  });

  @override
  State<AdminHomeScreen> createState() => _AdminHomeScreenState();
}

class _AdminHomeScreenState extends State<AdminHomeScreen> {
  bool _loadingStudents = true;
  bool _loadingProgress = false;
  bool _loadingDailyBookings = true;
  bool _savingExercise = false;
  String? _loadError;
  String? _dailyBookingsError;

  List<GymUserModel> _students = [];
  GymUserModel? _selectedStudent;
  GymUserModel? _selectedMember;
  List<WorkoutProgressLogModel> _studentLogs = [];
  List<GymBookingModel> _dailyBookings = [];
  late DateTime _selectedBookingDate;
  int _dailyBookingsRequestId = 0;
  int _selectedAdminTab = 0;

  // Controladores del formulario para asignar ejercicios
  final _formKey = GlobalKey<FormState>();
  final _exerciseNameController = TextEditingController();
  final _muscleGroupController = TextEditingController(text: 'Piernas');
  final _setsController = TextEditingController(text: '4');
  final _repsController = TextEditingController(text: '10');
  final _weightController = TextEditingController(text: '40');
  final _notesController = TextEditingController();
  int _restSeconds = 120;

  @override
  void initState() {
    super.initState();
    final today = DateTime.now();
    _selectedBookingDate = DateTime(today.year, today.month, today.day);
    _loadStudents();
    _loadDailyBookings(_selectedBookingDate);
  }

  @override
  void dispose() {
    _exerciseNameController.dispose();
    _muscleGroupController.dispose();
    _setsController.dispose();
    _repsController.dispose();
    _weightController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  /// Carga la lista de alumnos desde Firestore y selecciona el primero disponible.
  Future<void> _loadStudents() async {
    setState(() {
      _loadingStudents = true;
      _loadError = null;
    });
    try {
      await widget.gymDataService.initializeLegacyBookingCounts();
      final students = await widget.gymDataService.getAllStudents();
      if (!mounted) return;
      setState(() {
        _students = students;
        _selectedStudent = students.isNotEmpty ? students.first : null;
        _loadingStudents = false;
      });
      if (_selectedStudent != null) {
        await _loadStudentProgress(_selectedStudent!.uid);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingStudents = false;
        _loadError = error.toString();
      });
    }
  }

  /// Consulta los registros de avance (series, kg y repeticiones) del alumno elegido.
  Future<void> _loadStudentProgress(String studentUid) async {
    setState(() => _loadingProgress = true);
    try {
      final logs = await widget.gymDataService.getStudentProgressLogs(
        studentUid,
      );
      if (!mounted) return;
      setState(() {
        _studentLogs = logs;
        _loadingProgress = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingProgress = false);
    }
  }

  Future<void> _loadDailyBookings(DateTime date) async {
    final requestId = ++_dailyBookingsRequestId;
    setState(() {
      _loadingDailyBookings = true;
      _dailyBookingsError = null;
    });

    try {
      final bookings = await widget.gymDataService.getBookingsForDate(date);
      if (!mounted || requestId != _dailyBookingsRequestId) return;
      setState(() {
        _dailyBookings = bookings;
        _loadingDailyBookings = false;
      });
    } catch (error) {
      if (!mounted || requestId != _dailyBookingsRequestId) return;
      setState(() {
        _dailyBookings = [];
        _loadingDailyBookings = false;
        _dailyBookingsError = error.toString();
      });
    }
  }

  void _changeBookingDate(DateTime date) {
    final selectedDate = DateTime(date.year, date.month, date.day);
    setState(() => _selectedBookingDate = selectedDate);
    _loadDailyBookings(selectedDate);
  }

  Future<void> _pickBookingDate() async {
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: _selectedBookingDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (pickedDate != null) _changeBookingDate(pickedDate);
  }

  Future<void> _refreshPanel() async {
    await Future.wait([
      _loadStudents(),
      _loadDailyBookings(_selectedBookingDate),
    ]);
  }

  String _formatSelectedBookingDate(DateTime date) {
    final dateText =
        '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
    return '${GymSchedule.formatDayWithDate(date)} · $dateText';
  }

  Widget _buildDailyBookingsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'RESERVAS POR DÍA',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: 'Día anterior',
                      onPressed: () => _changeBookingDate(
                        _selectedBookingDate.subtract(const Duration(days: 1)),
                      ),
                      icon: const Icon(Icons.chevron_left),
                    ),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _pickBookingDate,
                        icon: const Icon(Icons.calendar_month),
                        label: Text(
                          _formatSelectedBookingDate(_selectedBookingDate),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Día siguiente',
                      onPressed: () => _changeBookingDate(
                        _selectedBookingDate.add(const Duration(days: 1)),
                      ),
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
                if (_loadingDailyBookings)
                  const Padding(
                    padding: EdgeInsets.all(18),
                    child: CircularProgressIndicator(color: AppTheme.acidLime),
                  )
                else if (_dailyBookingsError != null)
                  Padding(
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      children: [
                        Text(
                          'No se pudieron cargar las reservas: $_dailyBookingsError',
                          style: const TextStyle(color: AppTheme.dangerRed),
                        ),
                        TextButton.icon(
                          onPressed: () =>
                              _loadDailyBookings(_selectedBookingDate),
                          icon: const Icon(Icons.refresh),
                          label: const Text('REINTENTAR'),
                        ),
                      ],
                    ),
                  )
                else if (_dailyBookings.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(14),
                    child: Text(
                      'No hay alumnos con horas reservadas para este día.',
                      style: TextStyle(color: AppTheme.textMuted),
                      textAlign: TextAlign.center,
                    ),
                  )
                else ...[
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(4, 8, 4, 10),
                      child: Text(
                        '${_dailyBookings.length} reservas registradas',
                        style: const TextStyle(
                          color: AppTheme.acidLime,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  ..._dailyBookings.map(
                    (booking) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.backgroundBlack,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppTheme.borderDark),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.access_time,
                              color: AppTheme.acidLime,
                              size: 20,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    booking.studentName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    booking.slotRangeText,
                                    style: const TextStyle(
                                      color: AppTheme.textMuted,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMembersTab() {
    final member = _selectedMember;
    if (member != null) {
      final phoneNumber = member.phoneNumber?.trim();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextButton.icon(
            onPressed: () => setState(() => _selectedMember = null),
            icon: const Icon(Icons.arrow_back),
            label: const Text('VOLVER A SOCIOS'),
            style: TextButton.styleFrom(alignment: Alignment.centerLeft),
          ),
          Text(
            'PERFIL DEL SOCIO',
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                children: [
                  _buildMemberDetail(
                    Icons.person_outline,
                    'Nombre',
                    member.displayName,
                  ),
                  _buildMemberDetail(
                    Icons.phone_outlined,
                    'Teléfono',
                    phoneNumber != null && phoneNumber.isNotEmpty
                        ? phoneNumber
                        : 'No informado',
                  ),
                  _buildMemberDetail(
                    Icons.email_outlined,
                    'Correo',
                    member.email,
                  ),
                  _buildMemberDetail(
                    Icons.cake_outlined,
                    'Fecha de nacimiento',
                    member.birthDate == null
                        ? 'No informada'
                        : _formatMemberDate(member.birthDate!),
                  ),
                  _buildMemberDetail(
                    Icons.cake_outlined,
                    'Edad',
                    member.age == null ? 'No disponible' : '${member.age} años',
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('SOCIOS', style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 12),
        if (_loadError != null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                'No se pudieron cargar los socios: $_loadError',
                style: const TextStyle(color: AppTheme.dangerRed),
              ),
            ),
          )
        else if (_students.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(14),
              child: Text(
                'Aún no hay socios registrados.',
                style: TextStyle(color: AppTheme.textMuted),
              ),
            ),
          )
        else
          ..._students.map(
            (student) => Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: const CircleAvatar(
                  backgroundColor: AppTheme.backgroundBlack,
                  child: Icon(Icons.person, color: AppTheme.acidLime),
                ),
                title: Text(
                  student.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => setState(() => _selectedMember = student),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildMemberDetail(IconData icon, String label, String value) {
    return ListTile(
      leading: Icon(icon, color: AppTheme.acidLime),
      title: Text(label, style: const TextStyle(color: AppTheme.textMuted)),
      subtitle: SelectableText(
        value,
        style: const TextStyle(color: AppTheme.textWhite),
      ),
    );
  }

  String _formatMemberDate(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';

  /// Asigna un nuevo ejercicio al alumno seleccionado en Firestore.
  Future<void> _assignExercise() async {
    final student = _selectedStudent;
    if (student == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Selecciona un alumno primero.')),
      );
      return;
    }

    if (!_formKey.currentState!.validate()) return;

    setState(() => _savingExercise = true);
    try {
      final sets = int.tryParse(_setsController.text.trim()) ?? 3;
      final weight = double.tryParse(_weightController.text.trim()) ?? 0;

      final exercise = AssignedExerciseModel(
        id: 'ex_${DateTime.now().millisecondsSinceEpoch}',
        studentUid: student.uid,
        name: _exerciseNameController.text.trim(),
        muscleGroup: _muscleGroupController.text.trim().isEmpty
            ? 'General'
            : _muscleGroupController.text.trim(),
        targetSets: sets.clamp(1, 12),
        targetReps: _repsController.text.trim(),
        suggestedWeightKg: weight.clamp(0, 500),
        restSeconds: _restSeconds,
        notes: _notesController.text.trim(),
        assignedDate: DateTime.now(),
      );

      await widget.gymDataService.assignExerciseToStudent(exercise);

      if (!mounted) return;
      _exerciseNameController.clear();
      _notesController.clear();

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppTheme.surfaceDark,
          content: Text(
            'Ejercicio asignado a ${student.displayName} ✓',
            style: const TextStyle(color: AppTheme.acidLime),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppTheme.dangerRed,
          content: Text('No se pudo asignar el ejercicio: $e'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _savingExercise = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const BonobosLogoBadge(size: 46),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'BONOBOS ADMIN / COACH',
                  style: TextStyle(fontSize: 14),
                ),
                Text(
                  widget.adminUser.displayName,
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
            tooltip: 'Actualizar panel',
            icon: const Icon(Icons.refresh, color: AppTheme.acidLime),
            onPressed: _refreshPanel,
          ),
          IconButton(
            tooltip: 'Cerrar sesión',
            icon: const Icon(Icons.logout, color: AppTheme.textMuted),
            onPressed: () async {
              await widget.authService.signOut();
            },
          ),
        ],
      ),
      body: SafeArea(
        child: _loadingStudents
            ? const Center(
                child: CircularProgressIndicator(color: AppTheme.acidLime),
              )
            : _selectedAdminTab == 0
            ? SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: _buildDailyBookingsSection(),
              )
            : _selectedAdminTab == 1
            ? SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 1. Selector de alumno
                    Text(
                      'ALUMNO SELECCIONADO',
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    const SizedBox(height: 8),
                    if (_loadError != null)
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Text(
                            'No se pudo cargar la administración: $_loadError',
                            style: const TextStyle(color: AppTheme.dangerRed),
                          ),
                        ),
                      )
                    else if (_students.isEmpty)
                      const Card(
                        child: Padding(
                          padding: EdgeInsets.all(14),
                          child: Text(
                            'Aún no hay alumnos registrados en Firestore.',
                            style: TextStyle(color: AppTheme.textMuted),
                          ),
                        ),
                      )
                    else
                      DropdownButtonFormField<GymUserModel>(
                        initialValue: _selectedStudent,
                        dropdownColor: AppTheme.surfaceDark,
                        isExpanded: true,
                        items: _students.map((student) {
                          return DropdownMenuItem<GymUserModel>(
                            value: student,
                            child: Text(
                              student.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          );
                        }).toList(),
                        onChanged: (student) {
                          if (student == null) return;
                          setState(() => _selectedStudent = student);
                          _loadStudentProgress(student.uid);
                        },
                      ),

                    const SizedBox(height: 22),

                    // 2. Formulario para crear y asignar rutina/ejercicio
                    Text(
                      'ASIGNAR EJERCICIO',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Form(
                          key: _formKey,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              TextFormField(
                                controller: _exerciseNameController,
                                decoration: const InputDecoration(
                                  labelText: 'Nombre del ejercicio (ej. Press militar)',
                                ),
                                validator: (val) =>
                                    (val == null || val.trim().isEmpty)
                                    ? 'Ingresa el nombre del ejercicio'
                                    : null,
                              ),
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextFormField(
                                      controller: _muscleGroupController,
                                      decoration: const InputDecoration(
                                        labelText: 'Grupo muscular',
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: TextFormField(
                                      controller: _weightController,
                                      keyboardType: TextInputType.number,
                                      decoration: const InputDecoration(
                                        labelText: 'Peso sugerido (kg)',
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextFormField(
                                      controller: _setsController,
                                      keyboardType: TextInputType.number,
                                      decoration: const InputDecoration(
                                        labelText: 'Series',
                                      ),
                                      validator: (val) {
                                        final n = int.tryParse(
                                          val?.trim() ?? '',
                                        );
                                        if (n == null || n < 1) {
                                          return 'Inválido';
                                        }
                                        return null;
                                      },
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: TextFormField(
                                      controller: _repsController,
                                      decoration: const InputDecoration(
                                        labelText: 'Reps (ej. 8-12)',
                                      ),
                                      validator: (val) =>
                                          (val == null || val.trim().isEmpty)
                                          ? 'Requerido'
                                          : null,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  const Text(
                                    'Descanso: ',
                                    style: TextStyle(
                                      color: AppTheme.textMuted,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  ...[90, 120, 180].map((sec) {
                                    final selected = _restSeconds == sec;
                                    return Padding(
                                      padding: const EdgeInsets.only(right: 6),
                                      child: ChoiceChip(
                                        label: Text('${sec}s'),
                                        selected: selected,
                                        selectedColor: AppTheme.acidLime,
                                        backgroundColor:
                                            AppTheme.backgroundBlack,
                                        labelStyle: TextStyle(
                                          color: selected
                                              ? AppTheme.backgroundBlack
                                              : AppTheme.textWhite,
                                          fontWeight: FontWeight.w700,
                                        ),
                                        onSelected: (_) =>
                                            setState(() => _restSeconds = sec),
                                      ),
                                    );
                                  }),
                                ],
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                controller: _notesController,
                                decoration: const InputDecoration(
                                  labelText:
                                      'Indicaciones / técnica (opcional)',
                                ),
                              ),
                              const SizedBox(height: 14),
                              ElevatedButton.icon(
                                onPressed: _savingExercise
                                    ? null
                                    : _assignExercise,
                                icon: const Icon(Icons.add_task),
                                label: Text(
                                  _savingExercise
                                      ? 'ASIGNANDO...'
                                      : 'ASIGNAR A ALUMNO',
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                    const SizedBox(height: 22),

                    // 3. Progreso registrado del alumno
                    Text(
                      'PROGRESO REGISTRADO',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),

                    if (_loadingProgress)
                      const Padding(
                        padding: EdgeInsets.all(16),
                        child: Center(
                          child: CircularProgressIndicator(
                            color: AppTheme.acidLime,
                          ),
                        ),
                      )
                    else if (_studentLogs.isEmpty)
                      const Card(
                        child: Padding(
                          padding: EdgeInsets.all(14),
                          child: Text(
                            'Sin registros de entrenamiento todavía para este alumno.',
                            style: TextStyle(color: AppTheme.textMuted),
                          ),
                        ),
                      )
                    else
                      ..._studentLogs.map((log) {
                        final summary = log.sets
                            .map(
                              (s) =>
                                  'S${s.setNumber}: ${s.weightKg}kg x ${s.reps}',
                            )
                            .join(' · ');
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Card(
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    log.exerciseName,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium,
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    summary,
                                    style: const TextStyle(
                                      color: AppTheme.acidLime,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }),
                  ],
                ),
              )
            : SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: _buildMembersTab(),
              ),
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _selectedAdminTab,
        backgroundColor: AppTheme.surfaceDark,
        selectedItemColor: AppTheme.acidLime,
        unselectedItemColor: AppTheme.textMuted,
        type: BottomNavigationBarType.fixed,
        onTap: (index) => setState(() => _selectedAdminTab = index),
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.calendar_month),
            label: 'Reservas',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.fitness_center),
            label: 'Ejercicios',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.groups_outlined),
            label: 'Socios',
          ),
        ],
      ),
    );
  }
}

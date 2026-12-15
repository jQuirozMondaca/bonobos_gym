import 'package:material_ui/material_ui.dart';

import '../core/theme/app_theme.dart';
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
  final VoidCallback onLogout;

  const AdminHomeScreen({
    super.key,
    required this.adminUser,
    required this.authService,
    required this.gymDataService,
    required this.onLogout,
  });

  @override
  State<AdminHomeScreen> createState() => _AdminHomeScreenState();
}

class _AdminHomeScreenState extends State<AdminHomeScreen> {
  bool _loadingStudents = true;
  bool _loadingProgress = false;
  bool _savingExercise = false;
  String? _loadError;

  List<GymUserModel> _students = [];
  GymUserModel? _selectedStudent;
  List<WorkoutProgressLogModel> _studentLogs = [];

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
    _loadStudents();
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
            const BonobosLogoBadge(size: 38, showSubtitle: false),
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
            tooltip: 'Actualizar alumnos',
            icon: const Icon(Icons.refresh, color: AppTheme.acidLime),
            onPressed: _loadStudents,
          ),
          IconButton(
            tooltip: 'Cerrar sesión',
            icon: const Icon(Icons.logout, color: AppTheme.textMuted),
            onPressed: () async {
              await widget.authService.signOut();
              widget.onLogout();
            },
          ),
        ],
      ),
      body: Stack(
        children: [
          const GorillaWatermarkBackground(opacity: 0.06),
          SafeArea(
            child: _loadingStudents
                ? const Center(
                    child: CircularProgressIndicator(color: AppTheme.acidLime),
                  )
                : SingleChildScrollView(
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
                                style: const TextStyle(
                                  color: AppTheme.dangerRed,
                                ),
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
                            items: _students.map((student) {
                              return DropdownMenuItem<GymUserModel>(
                                value: student,
                                child: Text(
                                  '${student.displayName} (${student.email})',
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
                                              (val == null ||
                                                  val.trim().isEmpty)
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
                                          padding: const EdgeInsets.only(
                                            right: 6,
                                          ),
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
                                            onSelected: (_) => setState(
                                              () => _restSeconds = sec,
                                            ),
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
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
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
                  ),
          ),
        ],
      ),
    );
  }
}

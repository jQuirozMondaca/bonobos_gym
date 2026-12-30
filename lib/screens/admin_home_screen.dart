import 'package:firebase_core/firebase_core.dart';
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
  bool _savingMemberPlan = false;
  bool _deletingMember = false;
  bool _updatingClassSuspension = false;
  bool _sendingNotice = false;
  String? _loadError;
  String? _dailyBookingsError;
  String? _bookingMigrationError;
  String? _studentProgressError;

  List<GymUserModel> _students = [];
  GymUserModel? _selectedStudent;
  GymUserModel? _selectedMember;
  List<WorkoutProgressLogModel> _studentLogs = [];
  List<GymBookingModel> _dailyBookings = [];
  Set<String> _suspendedClassIds = {};
  Map<String, int> _dailySlotCapacities = {};
  late DateTime _selectedBookingDate;
  int _dailyBookingsRequestId = 0;
  int _selectedAdminTab = 0;
  bool _noticeToEveryone = true;
  GymUserModel? _selectedNoticeStudent;

  // Controladores del formulario para asignar ejercicios
  final _formKey = GlobalKey<FormState>();
  final _exerciseNameController = TextEditingController();
  final _muscleGroupController = TextEditingController(text: 'Piernas');
  final _repsController = TextEditingController(text: '10');
  final _weightController = TextEditingController(text: '40');
  final _notesController = TextEditingController();
  final _memberPlanController = TextEditingController();
  final _noticeMessageController = TextEditingController();
  int _restSeconds = 120;

  @override
  void initState() {
    super.initState();
    final today = DateTime.now();
    _selectedBookingDate = DateTime(today.year, today.month, today.day);
    _loadStudents();
    _initializeBookingCounts();
    _loadDailyBookings(_selectedBookingDate);
  }

  @override
  void dispose() {
    _exerciseNameController.dispose();
    _muscleGroupController.dispose();
    _repsController.dispose();
    _weightController.dispose();
    _notesController.dispose();
    _memberPlanController.dispose();
    _noticeMessageController.dispose();
    super.dispose();
  }

  /// Carga la lista de alumnos desde Firestore y selecciona el primero disponible.
  Future<void> _loadStudents() async {
    setState(() {
      _loadingStudents = true;
      _loadError = null;
    });
    try {
      final students = await widget.gymDataService.getAllStudents();
      if (!mounted) return;
      setState(() {
        _students = students;
        _selectedStudent = students.isNotEmpty ? students.first : null;
        final selectedNoticeStudent = _selectedNoticeStudent;
        if (selectedNoticeStudent != null &&
            !students.any(
              (student) => student.uid == selectedNoticeStudent.uid,
            )) {
          _selectedNoticeStudent = null;
        }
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

  Future<void> _initializeBookingCounts() async {
    try {
      await widget.gymDataService.initializeLegacyBookingCounts();
      if (!mounted) return;
      setState(() => _bookingMigrationError = null);
    } catch (error) {
      if (!mounted) return;
      setState(() => _bookingMigrationError = _errorMessage(error));
    }
  }

  /// Consulta los registros de avance (series, kg y repeticiones) del alumno elegido.
  Future<void> _loadStudentProgress(String studentUid) async {
    setState(() {
      _loadingProgress = true;
      _studentProgressError = null;
    });
    try {
      final logs = await widget.gymDataService.getStudentProgressLogs(
        studentUid,
      );
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final from = _oneMonthAgo(today);
      final monthlyLogs = logs.where((log) {
        final logDay = DateTime(log.date.year, log.date.month, log.date.day);
        return !logDay.isBefore(from) && !logDay.isAfter(today);
      }).toList();
      if (!mounted) return;
      setState(() {
        _studentLogs = monthlyLogs;
        _loadingProgress = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingProgress = false;
        _studentProgressError = error.toString();
      });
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
      final suspended = await widget.gymDataService.getSuspendedClassesForDate(
        date,
      );
      final capacities = await widget.gymDataService
          .getBookingCapacitiesForSlots(
            GymSchedule.getSlotsForDate(date).map((slot) => slot.id).toList(),
          );
      if (!mounted || requestId != _dailyBookingsRequestId) return;
      setState(() {
        _dailyBookings = bookings;
        _suspendedClassIds = suspended;
        _dailySlotCapacities = capacities;
        _loadingDailyBookings = false;
      });
    } catch (error) {
      if (!mounted || requestId != _dailyBookingsRequestId) return;
      setState(() {
        _dailyBookings = [];
        _dailySlotCapacities = {};
        _loadingDailyBookings = false;
        _dailyBookingsError = _errorMessage(error);
      });
    }
  }

  Future<void> _changeBookingCapacity(GymTimeSlot slot, int delta) async {
    final currentCapacity = _dailySlotCapacities[slot.id] ?? slot.maxCapacity;
    final reservationCount = _dailyBookings
        .where((booking) => booking.slotId == slot.id)
        .length;
    final nextCapacity = currentCapacity + delta;
    if (nextCapacity < reservationCount || nextCapacity < 1) return;
    if (nextCapacity > 100) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('El aforo máximo permitido es 100.')),
      );
      return;
    }

    setState(() => _updatingClassSuspension = true);
    try {
      await widget.gymDataService.setBookingSlotCapacity(
        slotId: slot.id,
        maxCapacity: nextCapacity,
      );
      if (!mounted) return;
      setState(() => _dailySlotCapacities[slot.id] = nextCapacity);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppTheme.dangerRed,
          content: Text('No se pudo cambiar el aforo: ${_errorMessage(error)}'),
        ),
      );
    } finally {
      if (mounted) setState(() => _updatingClassSuspension = false);
    }
  }

  Future<void> _sendNotice() async {
    final message = _noticeMessageController.text.trim();
    if (message.isEmpty || _sendingNotice) return;
    final recipientId = _noticeToEveryone
        ? 'todos'
        : _selectedNoticeStudent?.uid;
    if (recipientId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Busca y selecciona un socio antes de enviar.'),
        ),
      );
      return;
    }
    setState(() => _sendingNotice = true);
    try {
      await widget.gymDataService.sendMemberNotice(
        message: message,
        recipientId: recipientId,
        author: widget.adminUser.displayName,
      );
      if (!mounted) return;
      _noticeMessageController.clear();
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Aviso enviado ✓')));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppTheme.dangerRed,
          content: Text('No se pudo enviar el aviso: ${_errorMessage(error)}'),
        ),
      );
    } finally {
      if (mounted) setState(() => _sendingNotice = false);
    }
  }

  String _errorMessage(Object error) {
    if (error is FirebaseException && error.code == 'permission-denied') {
      return 'Firestore denegó el acceso. Verifica que el rol del usuario sea '
          'admin, coach o entrenador y que las reglas estén desplegadas en el '
          'mismo proyecto Firebase de la aplicación.';
    }
    return error.toString();
  }

  Future<void> _chooseNoticeStudent() async {
    if (_students.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No hay socios para seleccionar.')),
      );
      return;
    }

    final student = await showDialog<GymUserModel>(
      context: context,
      builder: (_) => _StudentRecipientDialog(students: _students),
    );
    if (student == null || !mounted) return;
    setState(() {
      _selectedNoticeStudent = student;
      _noticeToEveryone = false;
    });
  }

  Widget _buildInfoTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'INFO Y AVISOS',
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: 8),
        const Text(
          'Envía información importante a todos los socios o a una persona específica.',
          style: TextStyle(color: AppTheme.textMuted),
        ),
        const SizedBox(height: 16),
        Text(
          '¿A quién va dirigido?',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            ChoiceChip(
              avatar: const Icon(Icons.groups_outlined, size: 18),
              label: const Text('Todo el grupo'),
              selected: _noticeToEveryone,
              selectedColor: AppTheme.acidLime,
              onSelected: (_) => setState(() => _noticeToEveryone = true),
            ),
            ChoiceChip(
              avatar: const Icon(Icons.person_search_outlined, size: 18),
              label: const Text('Socio específico'),
              selected: !_noticeToEveryone,
              selectedColor: AppTheme.acidLime,
              onSelected: (_) => setState(() => _noticeToEveryone = false),
            ),
          ],
        ),
        if (!_noticeToEveryone) ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _chooseNoticeStudent,
            icon: const Icon(Icons.search),
            label: Text(
              _selectedNoticeStudent == null
                  ? 'BUSCAR Y SELECCIONAR SOCIO'
                  : '${_selectedNoticeStudent!.displayName} · CAMBIAR',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (_selectedNoticeStudent != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                _selectedNoticeStudent!.email,
                style: const TextStyle(color: AppTheme.textMuted),
              ),
            ),
        ],
        const SizedBox(height: 14),
        TextField(
          controller: _noticeMessageController,
          minLines: 4,
          maxLines: 8,
          maxLength: 2000,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Mensaje',
            hintText: 'Escribe aquí el aviso para los socios...',
            alignLabelWithHint: true,
          ),
        ),
        const SizedBox(height: 8),
        ElevatedButton.icon(
          onPressed: _sendingNotice ? null : _sendNotice,
          icon: const Icon(Icons.send),
          label: Text(_sendingNotice ? 'ENVIANDO...' : 'ENVIAR AVISO'),
        ),
      ],
    );
  }

  DateTime _oneMonthAgo(DateTime today) {
    final firstOfMonth = DateTime(today.year, today.month, 1);
    final previousMonth = firstOfMonth.subtract(const Duration(days: 1));
    final day = today.day < previousMonth.day ? today.day : previousMonth.day;
    return DateTime(previousMonth.year, previousMonth.month, day);
  }

  Future<void> _setClassSuspended({
    String? slotId,
    required bool suspended,
  }) async {
    setState(() => _updatingClassSuspension = true);
    try {
      await widget.gymDataService.setClassSuspended(
        date: _selectedBookingDate,
        slotId: slotId,
        suspended: suspended,
      );
      await _loadDailyBookings(_selectedBookingDate);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppTheme.dangerRed,
          content: Text('No se pudo actualizar la clase: $error'),
        ),
      );
    } finally {
      if (mounted) setState(() => _updatingClassSuspension = false);
    }
  }

  Widget _buildClassSuspensionSection() {
    final dateKey = GymSchedule.dateKey(_selectedBookingDate);
    final wholeDaySuspended = _suspendedClassIds.contains(dateKey);
    final slots = GymSchedule.getSlotsForDate(_selectedBookingDate);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'CLASES DEL DÍA',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                OutlinedButton(
                  onPressed: _updatingClassSuspension
                      ? null
                      : () => _setClassSuspended(suspended: !wholeDaySuspended),
                  child: Text(
                    wholeDaySuspended ? 'REACTIVAR DÍA' : 'SUSPENDER DÍA',
                  ),
                ),
              ],
            ),
            if (wholeDaySuspended)
              const Text(
                'Todas las clases de esta fecha están suspendidas.',
                style: TextStyle(color: AppTheme.warningAmber),
              ),
            ...slots.map((slot) {
              final suspended =
                  wholeDaySuspended || _suspendedClassIds.contains(slot.id);
              final bookingCount = _dailyBookings
                  .where((booking) => booking.slotId == slot.id)
                  .length;
              final maxCapacity =
                  _dailySlotCapacities[slot.id] ?? slot.maxCapacity;
              return ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${slot.label} · ${slot.rangeText}'),
                subtitle: Text(
                  '${suspended ? 'Suspendido' : 'Activo'} · Aforo: $bookingCount / $maxCapacity',
                  style: TextStyle(
                    color: suspended
                        ? AppTheme.warningAmber
                        : AppTheme.textMuted,
                  ),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Reducir aforo',
                      onPressed:
                          _updatingClassSuspension ||
                              maxCapacity <= bookingCount ||
                              maxCapacity <= 1
                          ? null
                          : () => _changeBookingCapacity(slot, -1),
                      icon: const Icon(Icons.remove_circle_outline),
                    ),
                    IconButton(
                      tooltip: 'Aumentar aforo',
                      onPressed: _updatingClassSuspension || maxCapacity >= 100
                          ? null
                          : () => _changeBookingCapacity(slot, 1),
                      icon: const Icon(Icons.add_circle_outline),
                    ),
                    IconButton(
                      tooltip: suspended
                          ? 'Reactivar bloque'
                          : 'Suspender bloque',
                      onPressed: _updatingClassSuspension || wholeDaySuspended
                          ? null
                          : () => _setClassSuspended(
                              slotId: slot.id,
                              suspended: !suspended,
                            ),
                      icon: Icon(
                        suspended ? Icons.play_circle_outline : Icons.block,
                        color: suspended
                            ? AppTheme.acidLime
                            : AppTheme.dangerRed,
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
      ),
    );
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
        _buildClassSuspensionSection(),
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
                if (_bookingMigrationError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Column(
                      children: [
                        Text(
                          'No se pudieron inicializar los cupos de reservas: $_bookingMigrationError',
                          style: const TextStyle(color: AppTheme.dangerRed),
                        ),
                        TextButton.icon(
                          onPressed: _initializeBookingCounts,
                          icon: const Icon(Icons.refresh),
                          label: const Text('REINTENTAR'),
                        ),
                      ],
                    ),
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
                  _buildMemberDetail(
                    Icons.card_membership_outlined,
                    'Plan contratado',
                    member.membershipPlan?.isNotEmpty == true
                        ? member.membershipPlan!
                        : 'Sin plan asignado',
                  ),
                  if (widget.adminUser.isAdmin)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextField(
                            controller: _memberPlanController,
                            maxLength: 100,
                            decoration: const InputDecoration(
                              labelText: 'Plan contratado',
                              hintText: 'Ej.: Plan mensual, 3 veces por semana',
                            ),
                          ),
                          ElevatedButton.icon(
                            onPressed: _savingMemberPlan || _deletingMember
                                ? null
                                : _saveMemberPlan,
                            icon: const Icon(Icons.save_outlined),
                            label: Text(
                              _savingMemberPlan
                                  ? 'GUARDANDO...'
                                  : 'GUARDAR PLAN',
                            ),
                          ),
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            onPressed: _savingMemberPlan || _deletingMember
                                ? null
                                : _confirmDeleteMember,
                            icon: const Icon(Icons.delete_outline),
                            label: Text(
                              _deletingMember
                                  ? 'ELIMINANDO...'
                                  : 'ELIMINAR SOCIO',
                            ),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppTheme.dangerRed,
                            ),
                          ),
                        ],
                      ),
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
                onTap: () {
                  _memberPlanController.text = student.membershipPlan ?? '';
                  setState(() => _selectedMember = student);
                },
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

  Future<void> _saveMemberPlan() async {
    final member = _selectedMember;
    if (member == null) return;
    final planText = _memberPlanController.text.trim();
    final plan = planText.isEmpty ? null : planText;

    setState(() => _savingMemberPlan = true);
    try {
      await widget.gymDataService.updateStudentMembershipPlan(
        studentUid: member.uid,
        membershipPlan: plan,
      );
      final updatedMember = member.copyWith(
        membershipPlan: plan,
        clearMembershipPlan: plan == null,
      );
      if (!mounted) return;
      setState(() {
        _selectedMember = updatedMember;
        _students = _students
            .map(
              (student) => student.uid == member.uid ? updatedMember : student,
            )
            .toList();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Plan del socio actualizado ✓')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppTheme.dangerRed,
          content: Text('No se pudo guardar el plan: $error'),
        ),
      );
    } finally {
      if (mounted) setState(() => _savingMemberPlan = false);
    }
  }

  Future<void> _confirmDeleteMember() async {
    final member = _selectedMember;
    if (member == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Eliminar socio'),
        content: Text(
          'Se eliminará la ficha de ${member.displayName}. Solo se permite si no tiene reservas ni registros de entrenamiento. La cuenta de acceso quedará bloqueada y el historial se conserva.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('CANCELAR'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: AppTheme.dangerRed),
            child: const Text('ELIMINAR'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _deletingMember = true);
    try {
      await widget.gymDataService.deleteInactiveStudent(member.uid);
      if (!mounted) return;
      final remainingStudents = _students
          .where((student) => student.uid != member.uid)
          .toList();
      final selectedStudentWasDeleted = _selectedStudent?.uid == member.uid;
      setState(() {
        _students = remainingStudents;
        _selectedMember = null;
        if (selectedStudentWasDeleted) {
          _selectedStudent = remainingStudents.isEmpty
              ? null
              : remainingStudents.first;
          _studentLogs = [];
        }
      });
      if (selectedStudentWasDeleted && _selectedStudent != null) {
        await _loadStudentProgress(_selectedStudent!.uid);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Ficha del socio eliminada ✓')),
      );
    } on MemberHasActivityException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppTheme.dangerRed,
          content: Text(error.toString()),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppTheme.dangerRed,
          content: Text('No se pudo eliminar al socio: $error'),
        ),
      );
    } finally {
      if (mounted) setState(() => _deletingMember = false);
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
      final weight = double.tryParse(_weightController.text.trim()) ?? 0;

      final exercise = AssignedExerciseModel(
        id: 'ex_${DateTime.now().millisecondsSinceEpoch}',
        studentUid: student.uid,
        name: _exerciseNameController.text.trim(),
        muscleGroup: _muscleGroupController.text.trim().isEmpty
            ? 'General'
            : _muscleGroupController.text.trim(),
        targetSets: 4,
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
                              const Text(
                                '4 series por ejercicio · el primero incluye 3 de aproximación.',
                                style: TextStyle(color: AppTheme.textMuted),
                              ),
                              const SizedBox(height: 8),
                              TextFormField(
                                controller: _repsController,
                                decoration: const InputDecoration(
                                  labelText: 'Reps (ej. 8-12)',
                                ),
                                validator: (val) =>
                                    (val == null || val.trim().isEmpty)
                                    ? 'Requerido'
                                    : null,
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
                    else if (_studentProgressError != null)
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Text(
                            'No se pudo cargar el progreso: $_studentProgressError',
                            style: const TextStyle(color: AppTheme.dangerRed),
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
                        final bestSet = log.sets
                            .where(
                              (set) =>
                                  set.completed &&
                                  set.weightKg > 0 &&
                                  set.reps > 0,
                            )
                            .fold<SetLogEntry?>(
                              null,
                              (best, set) =>
                                  best == null ||
                                      set.weightKg > best.weightKg ||
                                      (set.weightKg == best.weightKg &&
                                          set.reps > best.reps)
                                  ? set
                                  : best,
                            );
                        final summary = bestSet == null
                            ? 'Sin series registradas'
                            : 'Máximo de la sesión: ${bestSet.weightKg.toStringAsFixed(1)} kg × ${bestSet.reps} reps';
                        final duration =
                            log.sessionStartedAt != null &&
                                log.sessionEndedAt != null
                            ? log.sessionEndedAt!.difference(
                                log.sessionStartedAt!,
                              )
                            : null;
                        final durationText = duration == null
                            ? 'Sesión en curso'
                            : 'Tiempo en gimnasio: ${duration.inHours.toString().padLeft(2, '0')}:${duration.inMinutes.remainder(60).toString().padLeft(2, '0')} h';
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
                                    '${_formatSelectedBookingDate(log.date)} · $summary',
                                    style: const TextStyle(
                                      color: AppTheme.acidLime,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    durationText,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall,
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
            : _selectedAdminTab == 2
            ? SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: _buildMembersTab(),
              )
            : SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: _buildInfoTab(),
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
          BottomNavigationBarItem(
            icon: Icon(Icons.campaign_outlined),
            label: 'Info',
          ),
        ],
      ),
    );
  }
}

class _StudentRecipientDialog extends StatefulWidget {
  final List<GymUserModel> students;

  const _StudentRecipientDialog({required this.students});

  @override
  State<_StudentRecipientDialog> createState() =>
      _StudentRecipientDialogState();
}

class _StudentRecipientDialogState extends State<_StudentRecipientDialog> {
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _searchController.text.trim().toLowerCase();
    final filteredStudents = widget.students.where((student) {
      return student.displayName.toLowerCase().contains(query) ||
          student.email.toLowerCase().contains(query);
    }).toList();
    final dialogHeight = (MediaQuery.sizeOf(context).height * 0.5)
        .clamp(200.0, 360.0)
        .toDouble();

    return AlertDialog(
      title: const Text('Seleccionar socio'),
      content: SizedBox(
        width: 420,
        height: dialogHeight,
        child: Column(
          children: [
            TextField(
              controller: _searchController,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Buscar por nombre o correo',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: filteredStudents.isEmpty
                  ? const Center(child: Text('No se encontraron socios.'))
                  : ListView.builder(
                      itemCount: filteredStudents.length,
                      itemBuilder: (context, index) {
                        final student = filteredStudents[index];
                        return ListTile(
                          leading: const CircleAvatar(
                            child: Icon(Icons.person_outline),
                          ),
                          title: Text(student.displayName),
                          subtitle: Text(
                            student.email,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () => Navigator.of(context).pop(student),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('CANCELAR'),
        ),
      ],
    );
  }
}

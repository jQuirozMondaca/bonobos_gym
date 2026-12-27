import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';

import '../core/theme/app_theme.dart';
import '../core/validation/password_policy.dart';
import '../models/user_model.dart';
import '../models/workout_models.dart';
import '../services/auth_service.dart';

class StudentProfileTab extends StatefulWidget {
  final GymUserModel user;
  final AuthService authService;
  final List<AssignedExerciseModel> exercises;
  final Map<String, List<SetLogEntry>> sessionSetsByExercise;
  final Map<String, WorkoutProgressLogModel> savedLogsByExercise;
  final List<WorkoutProgressLogModel> progressLogs;
  final int totalBookedSlots;

  const StudentProfileTab({
    super.key,
    required this.user,
    required this.authService,
    required this.exercises,
    required this.sessionSetsByExercise,
    required this.savedLogsByExercise,
    required this.progressLogs,
    required this.totalBookedSlots,
  });

  @override
  State<StudentProfileTab> createState() => _StudentProfileTabState();
}

class _StudentProfileTabState extends State<StudentProfileTab> {
  final ImagePicker _picker = ImagePicker();
  late GymUserModel _profile;
  String? _photoUrl;
  Uint8List? _localPhotoBytes;
  bool _uploadingPhoto = false;

  @override
  void initState() {
    super.initState();
    _profile = widget.user;
    _photoUrl =
        widget.user.photoUrl ??
        widget.authService.currentFirebaseUser?.photoURL;
  }

  Future<void> _pickImage(ImageSource source) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final picked = await _picker.pickImage(
        source: source,
        maxWidth: 800,
        maxHeight: 800,
        imageQuality: 85,
      );
      if (picked == null) return;

      final imageBytes = await picked.readAsBytes();
      setState(() {
        _localPhotoBytes = imageBytes;
        _uploadingPhoto = true;
      });

      final url = await widget.authService.updateProfilePhoto(
        imageBytes,
        contentType: picked.mimeType ?? 'image/jpeg',
      );
      if (!mounted) return;
      setState(() {
        _photoUrl = url;
        _uploadingPhoto = false;
      });

      messenger.showSnackBar(
        const SnackBar(
          backgroundColor: AppTheme.surfaceDark,
          content: Text(
            'Foto de perfil actualizada en Firebase ✓',
            style: TextStyle(color: AppTheme.textWhite),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _uploadingPhoto = false);
      messenger.showSnackBar(
        SnackBar(
          backgroundColor: AppTheme.dangerRed,
          content: Text('No se pudo actualizar la foto: $e'),
        ),
      );
    }
  }

  void _showPhotoSourceSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.surfaceDark,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            ListTile(
              leading: const Icon(Icons.camera_alt, color: AppTheme.acidLime),
              title: const Text(
                'Tomar foto con cámara',
                style: TextStyle(color: AppTheme.textWhite),
              ),
              onTap: () {
                Navigator.pop(ctx);
                _pickImage(ImageSource.camera);
              },
            ),
            ListTile(
              leading: const Icon(
                Icons.photo_library,
                color: AppTheme.acidLime,
              ),
              title: const Text(
                'Subir foto desde galería',
                style: TextStyle(color: AppTheme.textWhite),
              ),
              onTap: () {
                Navigator.pop(ctx);
                _pickImage(ImageSource.gallery);
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  void _showEditProfileDialog() {
    final messenger = ScaffoldMessenger.of(context);
    final formKey = GlobalKey<FormState>();
    final emailCtrl = TextEditingController(text: _profile.email);
    final phoneCtrl = TextEditingController(text: _profile.phoneNumber ?? '');
    final currentPassCtrl = TextEditingController();
    final newPassCtrl = TextEditingController();
    final repeatPassCtrl = TextEditingController();
    final firebaseUser = widget.authService.currentFirebaseUser;
    final firebaseEmail = firebaseUser?.email ?? _profile.email;
    final hasPasswordProvider =
        firebaseUser?.providerData.any(
          (info) => info.providerId == 'password',
        ) ??
        (_profile.authProvider == 'password');
    bool isSaving = false;
    bool obscureCurrent = true;
    bool obscureNew = true;
    bool obscureRepeat = true;
    DateTime? selectedBirthDate = _profile.birthDate;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    String formatDate(DateTime date) =>
        '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: AppTheme.surfaceDark,
          title: const Text(
            'EDITAR PERFIL',
            style: TextStyle(
              color: AppTheme.textWhite,
              fontWeight: FontWeight.w900,
              fontSize: 18,
            ),
          ),
          content: SingleChildScrollView(
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    style: const TextStyle(color: AppTheme.textWhite),
                    decoration: const InputDecoration(
                      labelText: 'Correo electrónico',
                      prefixIcon: Icon(Icons.email_outlined),
                    ),
                    validator: (value) {
                      final email = value?.trim() ?? '';
                      if (email.isEmpty || !email.contains('@')) {
                        return 'Ingresa un correo válido';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: phoneCtrl,
                    keyboardType: TextInputType.phone,
                    style: const TextStyle(color: AppTheme.textWhite),
                    decoration: const InputDecoration(
                      labelText: 'Teléfono',
                      prefixIcon: Icon(Icons.phone_outlined),
                    ),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: isSaving
                        ? null
                        : () async {
                            final selectedDate = selectedBirthDate;
                            final initialDate =
                                selectedDate != null &&
                                    !selectedDate.isAfter(today)
                                ? selectedDate
                                : DateTime(
                                    today.year - 18,
                                    today.month,
                                    today.day,
                                  );
                            final pickedDate = await showDatePicker(
                              context: dialogCtx,
                              initialDate: initialDate,
                              firstDate: DateTime(1900),
                              lastDate: today,
                            );
                            if (pickedDate != null) {
                              setDialogState(() {
                                selectedBirthDate = DateTime(
                                  pickedDate.year,
                                  pickedDate.month,
                                  pickedDate.day,
                                );
                              });
                            }
                          },
                    icon: const Icon(Icons.calendar_month),
                    label: Text(
                      selectedBirthDate == null
                          ? 'FECHA DE NACIMIENTO'
                          : 'NACIMIENTO: ${formatDate(selectedBirthDate!)}',
                    ),
                  ),
                  if (selectedBirthDate != null)
                    TextButton(
                      onPressed: isSaving
                          ? null
                          : () =>
                                setDialogState(() => selectedBirthDate = null),
                      child: const Text('QUITAR FECHA'),
                    ),
                  const SizedBox(height: 8),
                  const Divider(),
                  if (hasPasswordProvider) ...[
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'CAMBIAR CONTRASEÑA (OPCIONAL)',
                        style: TextStyle(
                          color: AppTheme.acidLime,
                          fontWeight: FontWeight.w800,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: currentPassCtrl,
                      obscureText: obscureCurrent,
                      style: const TextStyle(color: AppTheme.textWhite),
                      decoration: InputDecoration(
                        labelText: 'Contraseña actual',
                        helperText: 'Requerida solo para cambiar el correo o la contraseña.',
                        helperMaxLines: 2,
                        suffixIcon: IconButton(
                          icon: Icon(
                            obscureCurrent
                                ? Icons.visibility
                                : Icons.visibility_off,
                          ),
                          onPressed: () => setDialogState(
                            () => obscureCurrent = !obscureCurrent,
                          ),
                        ),
                      ),
                      validator: (value) {
                        final emailChanged =
                            emailCtrl.text.trim() != firebaseEmail;
                        final passwordChanged =
                            newPassCtrl.text.isNotEmpty ||
                            repeatPassCtrl.text.isNotEmpty;
                        if ((emailChanged || passwordChanged) &&
                            (value == null || value.isEmpty)) {
                          return 'Ingresa tu contraseña actual';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: newPassCtrl,
                      obscureText: obscureNew,
                      style: const TextStyle(color: AppTheme.textWhite),
                      decoration: InputDecoration(
                        labelText: 'Nueva contraseña',
                        helperText: PasswordPolicy.instructions,
                        helperMaxLines: 3,
                        errorMaxLines: 3,
                        suffixIcon: IconButton(
                          icon: Icon(
                            obscureNew
                                ? Icons.visibility
                                : Icons.visibility_off,
                          ),
                          onPressed: () =>
                              setDialogState(() => obscureNew = !obscureNew),
                        ),
                      ),
                      validator: (value) {
                        if (newPassCtrl.text.isEmpty &&
                            repeatPassCtrl.text.isEmpty) {
                          return null;
                        }
                        return PasswordPolicy.validate(value);
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: repeatPassCtrl,
                      obscureText: obscureRepeat,
                      style: const TextStyle(color: AppTheme.textWhite),
                      decoration: InputDecoration(
                        labelText: 'Repetir nueva contraseña',
                        suffixIcon: IconButton(
                          icon: Icon(
                            obscureRepeat
                                ? Icons.visibility
                                : Icons.visibility_off,
                          ),
                          onPressed: () => setDialogState(
                            () => obscureRepeat = !obscureRepeat,
                          ),
                        ),
                      ),
                      validator: (value) {
                        if (newPassCtrl.text.isEmpty &&
                            repeatPassCtrl.text.isEmpty) {
                          return null;
                        }
                        if (value != newPassCtrl.text) {
                          return 'Las contraseñas no coinciden';
                        }
                        return null;
                      },
                    ),
                  ] else
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        'La contraseña está administrada por Google.',
                        style: TextStyle(color: AppTheme.textMuted),
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: isSaving ? null : () => Navigator.pop(dialogCtx),
              child: const Text(
                'CANCELAR',
                style: TextStyle(color: AppTheme.textMuted),
              ),
            ),
            ElevatedButton(
              onPressed: isSaving
                  ? null
                  : () async {
                      if (!formKey.currentState!.validate()) return;
                      setDialogState(() => isSaving = true);
                      try {
                        final requestedEmail = emailCtrl.text.trim();
                        final updatedProfile = await widget.authService
                            .updateStudentProfile(
                              email: emailCtrl.text,
                              phoneNumber: phoneCtrl.text,
                              birthDate: selectedBirthDate,
                              currentPassword: currentPassCtrl.text,
                              newPassword: newPassCtrl.text.isEmpty
                                  ? null
                                  : newPassCtrl.text,
                            );
                        if (!dialogCtx.mounted || !mounted) return;
                        setState(() {
                          _profile = updatedProfile;
                          _photoUrl = updatedProfile.photoUrl ?? _photoUrl;
                        });
                        Navigator.pop(dialogCtx);
                        messenger.showSnackBar(
                          SnackBar(
                            backgroundColor: AppTheme.surfaceDark,
                            content: Text(
                              requestedEmail == updatedProfile.email
                                  ? 'Perfil actualizado en Firebase ✓'
                                  : 'Se envió un enlace de verificación a $requestedEmail. Confirma el correo para completar el cambio.',
                              style: const TextStyle(color: AppTheme.acidLime),
                            ),
                          ),
                        );
                      } catch (error) {
                        setDialogState(() => isSaving = false);
                        if (!mounted) return;
                        messenger.showSnackBar(
                          SnackBar(
                            backgroundColor: AppTheme.dangerRed,
                            content: Text(
                              'No se pudo actualizar el perfil: $error',
                            ),
                          ),
                        );
                      }
                    },
              child: isSaving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('GUARDAR CAMBIOS'),
            ),
          ],
        ),
      ),
    );
  }

  String _attendancePeriodText() {
    final dates = <DateTime>[
      if (_profile.createdAt != null) _profile.createdAt!,
      ...widget.savedLogsByExercise.values.map((l) => l.date),
    ]..sort();

    String fmt(DateTime d) =>
        '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

    if (dates.isEmpty) {
      return 'Desde ${fmt(DateTime.now())} · Activo';
    }
    if (dates.length == 1) {
      return 'Desde ${fmt(dates.first)} · Activo';
    }
    return '${fmt(dates.first)} — ${fmt(dates.last)}';
  }

  String _formatDate(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';

  SetLogEntry? _bestSetForExercise(AssignedExerciseModel ex) {
    final savedLog = widget.savedLogsByExercise[ex.id];
    if (savedLog == null) return null;
    final recordedSets =
        savedLog.sets
            .where((set) => set.completed && set.weightKg > 0 && set.reps > 0)
            .toList()
          ..sort((a, b) {
            final weightComparison = b.weightKg.compareTo(a.weightKg);
            return weightComparison != 0
                ? weightComparison
                : b.reps.compareTo(a.reps);
          });
    return recordedSets.isEmpty ? null : recordedSets.first;
  }

  DateTime _oneMonthAgo(DateTime today) {
    final firstOfMonth = DateTime(today.year, today.month, 1);
    final previousMonth = firstOfMonth.subtract(const Duration(days: 1));
    final day = today.day < previousMonth.day ? today.day : previousMonth.day;
    return DateTime(previousMonth.year, previousMonth.month, day);
  }

  String _sessionDurationText(WorkoutProgressLogModel log) {
    final startedAt = log.sessionStartedAt;
    final endedAt = log.sessionEndedAt;
    if (startedAt == null || endedAt == null) return 'Sesión en curso';
    final duration = endedAt.difference(startedAt);
    final hours = duration.inHours.toString().padLeft(2, '0');
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    return 'Tiempo en gimnasio: $hours:$minutes h';
  }

  @override
  Widget build(BuildContext context) {
    final phoneNumber = _profile.phoneNumber?.trim();
    final phoneText = phoneNumber == null || phoneNumber.isEmpty
        ? 'No informado'
        : phoneNumber;
    final birthDate = _profile.birthDate;
    final age = _profile.age;
    ImageProvider? avatarImage;
    if (_localPhotoBytes != null) {
      avatarImage = MemoryImage(_localPhotoBytes!);
    } else if (_photoUrl != null && _photoUrl!.isNotEmpty) {
      avatarImage = NetworkImage(_photoUrl!);
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('MI PERFIL', style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 16),

        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Stack(
                  alignment: Alignment.bottomRight,
                  children: [
                    CircleAvatar(
                      radius: 48,
                      backgroundColor: AppTheme.backgroundBlack,
                      backgroundImage: avatarImage,
                      child: avatarImage == null
                          ? const Icon(
                              Icons.person,
                              size: 48,
                              color: AppTheme.acidLime,
                            )
                          : null,
                    ),
                    InkWell(
                      onTap: _uploadingPhoto ? null : _showPhotoSourceSheet,
                      borderRadius: BorderRadius.circular(20),
                      child: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: const BoxDecoration(
                          color: AppTheme.acidLime,
                          shape: BoxShape.circle,
                        ),
                        child: _uploadingPhoto
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: AppTheme.backgroundBlack,
                                ),
                              )
                            : const Icon(
                                Icons.camera_alt,
                                size: 18,
                                color: AppTheme.backgroundBlack,
                              ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  _profile.displayName,
                  style: Theme.of(context).textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 4),
                Text(
                  _profile.email,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 4),
                Text(
                  'Teléfono: $phoneText',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 4),
                Text(
                  birthDate == null
                      ? 'Fecha de nacimiento: No informada'
                      : 'Nacimiento: ${_formatDate(birthDate)} · ${age == null ? 'Edad no disponible' : '$age años'}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _showEditProfileDialog,
                    icon: const Icon(
                      Icons.edit_outlined,
                      color: AppTheme.acidLime,
                    ),
                    label: const Text(
                      'EDITAR PERFIL',
                      style: TextStyle(
                        color: AppTheme.acidLime,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 16),

        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.event_available, color: AppTheme.acidLime),
                    const SizedBox(width: 8),
                    Text(
                      'PERIODO DE ASISTENCIA',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  _attendancePeriodText(),
                  style: const TextStyle(
                    color: AppTheme.textWhite,
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Sesiones guardadas: ${widget.savedLogsByExercise.length} · Bloques reservados: ${widget.totalBookedSlots}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 16),

        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.trending_up, color: AppTheme.acidLime),
                    const SizedBox(width: 8),
                    Text(
                      'PROGRESO EN PESO POR EJERCICIO',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (widget.exercises.isEmpty)
                  Text(
                    'Aún no hay ejercicios registrados.',
                    style: Theme.of(context).textTheme.bodySmall,
                  )
                else
                  ...widget.exercises.map((ex) {
                    final bestSet = _bestSetForExercise(ex);
                    final currentMax = bestSet?.weightKg;
                    final diff = currentMax == null
                        ? 0.0
                        : currentMax - ex.suggestedWeightKg;
                    final diffPrefix = diff > 0 ? '+' : '';

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  ex.name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.textWhite,
                                  ),
                                ),
                              ),
                              Text(
                                currentMax == null
                                    ? 'Sin sesión registrada'
                                    : '${currentMax.toStringAsFixed(1)} kg × ${bestSet!.reps} reps ($diffPrefix${diff.toStringAsFixed(1)} kg)',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12.5,
                                  color: currentMax == null
                                      ? AppTheme.textMuted
                                      : diff >= 0
                                      ? AppTheme.acidLime
                                      : AppTheme.warningAmber,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Peso inicial sugerido: ${ex.suggestedWeightKg.toStringAsFixed(1)} kg · ${ex.muscleGroup}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    );
                  }),
                const SizedBox(height: 6),
                Text(
                  'Sesión más reciente: ${widget.progressLogs.isEmpty ? 'sin datos' : _sessionDurationText(widget.progressLogs.first)}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'AVANCES DEL ÚLTIMO MES',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 10),
                ...(() {
                  final now = DateTime.now();
                  final today = DateTime(now.year, now.month, now.day);
                  final from = _oneMonthAgo(today);
                  final monthLogs = widget.progressLogs.where((log) {
                    final logDay = DateTime(
                      log.date.year,
                      log.date.month,
                      log.date.day,
                    );
                    return !logDay.isBefore(from) && !logDay.isAfter(today);
                  }).toList()..sort((a, b) => b.date.compareTo(a.date));
                  if (monthLogs.isEmpty) {
                    return [
                      Text(
                        'Sin avances registrados en el último mes.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ];
                  }
                  return monthLogs.map((log) {
                    final bestSet = log.sets
                        .where(
                          (set) =>
                              set.completed && set.weightKg > 0 && set.reps > 0,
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
                    final bestText = bestSet == null
                        ? 'Sin series registradas'
                        : '${bestSet.weightKg.toStringAsFixed(1)} kg × ${bestSet.reps} reps';
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        '${_formatDate(log.date)} · ${log.exerciseName}: $bestText',
                        style: const TextStyle(
                          color: AppTheme.textWhite,
                          fontSize: 12,
                        ),
                      ),
                    );
                  }).toList();
                })(),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

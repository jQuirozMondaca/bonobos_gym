import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';

import '../core/theme/app_theme.dart';
import '../models/user_model.dart';
import '../models/workout_models.dart';
import '../services/auth_service.dart';

class StudentProfileTab extends StatefulWidget {
  final GymUserModel user;
  final AuthService authService;
  final List<AssignedExerciseModel> exercises;
  final Map<String, List<SetLogEntry>> sessionSetsByExercise;
  final Map<String, WorkoutProgressLogModel> savedLogsByExercise;
  final int totalBookedSlots;

  const StudentProfileTab({
    super.key,
    required this.user,
    required this.authService,
    required this.exercises,
    required this.sessionSetsByExercise,
    required this.savedLogsByExercise,
    required this.totalBookedSlots,
  });

  @override
  State<StudentProfileTab> createState() => _StudentProfileTabState();
}

class _StudentProfileTabState extends State<StudentProfileTab> {
  final ImagePicker _picker = ImagePicker();
  String? _photoUrl;
  File? _localPhotoFile;
  bool _uploadingPhoto = false;

  @override
  void initState() {
    super.initState();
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

      final file = File(picked.path);
      setState(() {
        _localPhotoFile = file;
        _uploadingPhoto = true;
      });

      final url = await widget.authService.updateProfilePhoto(file);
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

  void _showChangePasswordDialog() {
    final messenger = ScaffoldMessenger.of(context);
    final formKey = GlobalKey<FormState>();
    final oldPassCtrl = TextEditingController();
    final newPassCtrl = TextEditingController();
    final repeatPassCtrl = TextEditingController();
    bool isSaving = false;
    bool obscureOld = true;
    bool obscureNew = true;
    bool obscureRepeat = true;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: AppTheme.surfaceDark,
          title: const Text(
            'CAMBIAR CLAVE',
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
                    controller: oldPassCtrl,
                    obscureText: obscureOld,
                    style: const TextStyle(color: AppTheme.textWhite),
                    decoration: InputDecoration(
                      labelText: 'Clave anterior',
                      suffixIcon: IconButton(
                        icon: Icon(
                          obscureOld ? Icons.visibility : Icons.visibility_off,
                        ),
                        onPressed: () =>
                            setDialogState(() => obscureOld = !obscureOld),
                      ),
                    ),
                    validator: (v) => (v == null || v.isEmpty)
                        ? 'Ingresa tu clave actual'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: newPassCtrl,
                    obscureText: obscureNew,
                    style: const TextStyle(color: AppTheme.textWhite),
                    decoration: InputDecoration(
                      labelText: 'Nueva clave',
                      suffixIcon: IconButton(
                        icon: Icon(
                          obscureNew ? Icons.visibility : Icons.visibility_off,
                        ),
                        onPressed: () =>
                            setDialogState(() => obscureNew = !obscureNew),
                      ),
                    ),
                    validator: (v) {
                      if (v == null || v.length < 6) {
                        return 'Mínimo 6 caracteres';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: repeatPassCtrl,
                    obscureText: obscureRepeat,
                    style: const TextStyle(color: AppTheme.textWhite),
                    decoration: InputDecoration(
                      labelText: 'Repetir nueva clave',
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
                    validator: (v) {
                      if (v != newPassCtrl.text) {
                        return 'Las claves nuevas no coinciden';
                      }
                      return null;
                    },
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
                        await widget.authService.changePassword(
                          currentPassword: oldPassCtrl.text.trim(),
                          newPassword: newPassCtrl.text.trim(),
                        );
                        if (!dialogCtx.mounted || !mounted) return;
                        Navigator.pop(dialogCtx);
                        messenger.showSnackBar(
                          const SnackBar(
                            backgroundColor: AppTheme.surfaceDark,
                            content: Text(
                              'Contraseña actualizada en Firebase ✓',
                              style: TextStyle(color: AppTheme.acidLime),
                            ),
                          ),
                        );
                      } catch (e) {
                        setDialogState(() => isSaving = false);
                        if (!mounted) return;
                        messenger.showSnackBar(
                          SnackBar(
                            backgroundColor: AppTheme.dangerRed,
                            content: Text('Error al cambiar clave: $e'),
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
                  : const Text('GUARDAR'),
            ),
          ],
        ),
      ),
    );
  }

  String _attendancePeriodText() {
    final dates = <DateTime>[
      if (widget.user.createdAt != null) widget.user.createdAt!,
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

  double _maxWeightForExercise(AssignedExerciseModel ex) {
    double maxKg = ex.suggestedWeightKg;

    final currentSets = widget.sessionSetsByExercise[ex.id] ?? [];
    for (final s in currentSets) {
      if (s.weightKg > maxKg) maxKg = s.weightKg;
    }

    final savedLog = widget.savedLogsByExercise[ex.id];
    if (savedLog != null) {
      for (final s in savedLog.sets) {
        if (s.weightKg > maxKg) maxKg = s.weightKg;
      }
    }

    return maxKg;
  }

  @override
  Widget build(BuildContext context) {
    ImageProvider? avatarImage;
    if (_localPhotoFile != null) {
      avatarImage = FileImage(_localPhotoFile!);
    } else if (_photoUrl != null && _photoUrl!.isNotEmpty) {
      avatarImage = NetworkImage(_photoUrl!);
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'PERFIL DE USUARIO',
          style: Theme.of(context).textTheme.headlineMedium,
        ),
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
                  widget.user.displayName,
                  style: Theme.of(context).textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 4),
                Text(
                  widget.user.email,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _showChangePasswordDialog,
                    icon: const Icon(
                      Icons.lock_reset,
                      color: AppTheme.acidLime,
                    ),
                    label: const Text(
                      'CAMBIAR CLAVE',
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
                    final currentMax = _maxWeightForExercise(ex);
                    final diff = currentMax - ex.suggestedWeightKg;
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
                                '${currentMax.toStringAsFixed(1)} kg ($diffPrefix${diff.toStringAsFixed(1)} kg)',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12.5,
                                  color: diff >= 0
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
              ],
            ),
          ),
        ),
      ],
    );
  }
}

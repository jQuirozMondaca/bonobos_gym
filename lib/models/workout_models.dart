/// Representa un ejercicio asignado por el admin/coach a un alumno.
class AssignedExerciseModel {
  final String id;
  final String studentUid;
  final String name;
  final String muscleGroup;
  final int targetSets;
  final String targetReps;
  final double suggestedWeightKg;
  final int restSeconds; // Ej: 90, 120 o 180 segundos
  final String notes;
  final DateTime assignedDate;

  const AssignedExerciseModel({
    required this.id,
    required this.studentUid,
    required this.name,
    required this.muscleGroup,
    required this.targetSets,
    required this.targetReps,
    this.suggestedWeightKg = 0,
    this.restSeconds = 120,
    this.notes = '',
    required this.assignedDate,
  });

  factory AssignedExerciseModel.fromMap(
    Map<String, dynamic> map, {
    String? fallbackId,
  }) {
    final rawDate = map['assignedDate'];
    DateTime parsedDate = DateTime.now();
    if (rawDate is DateTime) {
      parsedDate = rawDate;
    } else if (rawDate is String && rawDate.isNotEmpty) {
      parsedDate = DateTime.tryParse(rawDate) ?? DateTime.now();
    }

    return AssignedExerciseModel(
      id: (map['id'] as String?) ?? fallbackId ?? '',
      studentUid: (map['studentUid'] as String?) ?? '',
      name: (map['name'] as String?) ?? 'Ejercicio',
      muscleGroup: (map['muscleGroup'] as String?) ?? 'General',
      targetSets: (map['targetSets'] as num?)?.toInt() ?? 3,
      targetReps: (map['targetReps'] as String?) ?? '10-12',
      suggestedWeightKg: (map['suggestedWeightKg'] as num?)?.toDouble() ?? 0,
      restSeconds: (map['restSeconds'] as num?)?.toInt() ?? 120,
      notes: (map['notes'] as String?) ?? '',
      assignedDate: parsedDate,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'studentUid': studentUid,
      'name': name,
      'muscleGroup': muscleGroup,
      'targetSets': targetSets,
      'targetReps': targetReps,
      'suggestedWeightKg': suggestedWeightKg,
      'restSeconds': restSeconds,
      'notes': notes,
      'assignedDate': assignedDate.toIso8601String(),
    };
  }
}

/// Representa una serie registrada por el alumno (peso usado, repeticiones y estado).
class SetLogEntry {
  final int setNumber;
  final double weightKg;
  final int reps;
  final bool completed;

  const SetLogEntry({
    required this.setNumber,
    required this.weightKg,
    required this.reps,
    this.completed = false,
  });

  factory SetLogEntry.fromMap(Map<String, dynamic> map) {
    return SetLogEntry(
      setNumber: (map['setNumber'] as num?)?.toInt() ?? 1,
      weightKg: (map['weightKg'] as num?)?.toDouble() ?? 0,
      reps: (map['reps'] as num?)?.toInt() ?? 0,
      completed: (map['completed'] as bool?) ?? false,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'setNumber': setNumber,
      'weightKg': weightKg,
      'reps': reps,
      'completed': completed,
    };
  }

  SetLogEntry copyWith({
    int? setNumber,
    double? weightKg,
    int? reps,
    bool? completed,
  }) {
    return SetLogEntry(
      setNumber: setNumber ?? this.setNumber,
      weightKg: weightKg ?? this.weightKg,
      reps: reps ?? this.reps,
      completed: completed ?? this.completed,
    );
  }
}

/// Registro diario de avance del alumno para un ejercicio específico.
/// Se guarda primero en el equipo móvil y luego se sincroniza con Firebase.
class WorkoutProgressLogModel {
  final String id;
  final String studentUid;
  final String exerciseId;
  final String exerciseName;
  final DateTime date;
  final List<SetLogEntry> sets;
  final DateTime updatedAt;
  final DateTime? sessionStartedAt;
  final DateTime? sessionEndedAt;
  final bool isSynced;

  const WorkoutProgressLogModel({
    required this.id,
    required this.studentUid,
    required this.exerciseId,
    required this.exerciseName,
    required this.date,
    required this.sets,
    required this.updatedAt,
    this.sessionStartedAt,
    this.sessionEndedAt,
    this.isSynced = false,
  });

  factory WorkoutProgressLogModel.fromMap(
    Map<String, dynamic> map, {
    String? fallbackId,
  }) {
    final rawDate = map['date'];
    final DateTime parsedDate = rawDate is DateTime
        ? rawDate
        : (rawDate is String
              ? DateTime.tryParse(rawDate) ?? DateTime.now()
              : DateTime.now());

    final rawUpdated = map['updatedAt'];
    final DateTime parsedUpdated = rawUpdated is DateTime
        ? rawUpdated
        : (rawUpdated is String
              ? DateTime.tryParse(rawUpdated) ?? DateTime.now()
              : DateTime.now());

    final rawSets = (map['sets'] as List<dynamic>?) ?? [];
    final parsedSets = rawSets
        .whereType()
        .map((s) => SetLogEntry.fromMap(Map<String, dynamic>.from(s)))
        .toList();

    return WorkoutProgressLogModel(
      id: (map['id'] as String?) ?? fallbackId ?? '',
      studentUid: (map['studentUid'] as String?) ?? '',
      exerciseId: (map['exerciseId'] as String?) ?? '',
      exerciseName: (map['exerciseName'] as String?) ?? '',
      date: parsedDate,
      sets: parsedSets,
      updatedAt: parsedUpdated,
      sessionStartedAt: _parseOptionalDate(map['sessionStartedAt']),
      sessionEndedAt: _parseOptionalDate(map['sessionEndedAt']),
      isSynced: (map['isSynced'] as bool?) ?? false,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'studentUid': studentUid,
      'exerciseId': exerciseId,
      'exerciseName': exerciseName,
      'date': date.toIso8601String(),
      'sets': sets.map((s) => s.toMap()).toList(),
      'updatedAt': updatedAt.toIso8601String(),
      if (sessionStartedAt != null)
        'sessionStartedAt': sessionStartedAt!.toIso8601String(),
      if (sessionEndedAt != null)
        'sessionEndedAt': sessionEndedAt!.toIso8601String(),
      'isSynced': isSynced,
    };
  }

  WorkoutProgressLogModel copyWith({
    String? id,
    String? studentUid,
    String? exerciseId,
    String? exerciseName,
    DateTime? date,
    List<SetLogEntry>? sets,
    DateTime? updatedAt,
    DateTime? sessionStartedAt,
    DateTime? sessionEndedAt,
    bool? isSynced,
  }) {
    return WorkoutProgressLogModel(
      id: id ?? this.id,
      studentUid: studentUid ?? this.studentUid,
      exerciseId: exerciseId ?? this.exerciseId,
      exerciseName: exerciseName ?? this.exerciseName,
      date: date ?? this.date,
      sets: sets ?? this.sets,
      updatedAt: updatedAt ?? this.updatedAt,
      sessionStartedAt: sessionStartedAt ?? this.sessionStartedAt,
      sessionEndedAt: sessionEndedAt ?? this.sessionEndedAt,
      isSynced: isSynced ?? this.isSynced,
    );
  }
}

DateTime? _parseOptionalDate(dynamic value) {
  if (value is DateTime) return value;
  if (value is String && value.isNotEmpty) return DateTime.tryParse(value);
  return null;
}

class WorkoutSessionModel {
  final String studentUid;
  final DateTime date;
  final DateTime startedAt;
  final DateTime? endedAt;

  const WorkoutSessionModel({
    required this.studentUid,
    required this.date,
    required this.startedAt,
    this.endedAt,
  });

  factory WorkoutSessionModel.fromMap(Map<String, dynamic> map) {
    return WorkoutSessionModel(
      studentUid: map['studentUid'] as String,
      date: DateTime.parse(map['date'] as String),
      startedAt: DateTime.parse(map['startedAt'] as String),
      endedAt: map['endedAt'] is String
          ? DateTime.tryParse(map['endedAt'] as String)
          : null,
    );
  }

  Map<String, dynamic> toMap() => {
    'studentUid': studentUid,
    'date': date.toIso8601String(),
    'startedAt': startedAt.toIso8601String(),
    if (endedAt != null) 'endedAt': endedAt!.toIso8601String(),
  };
}

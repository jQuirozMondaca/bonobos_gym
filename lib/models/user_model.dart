/// Roles disponibles dentro de la aplicación de Bonobos Gym.
enum UserRole { student, admin, coach }

/// Modelo que representa a un usuario autenticado (alumno o administrador/coach).
class GymUserModel {
  final String uid;
  final String email;
  final String displayName;
  final String? phoneNumber;
  final DateTime? birthDate;
  final String? photoUrl;
  final String? membershipPlan;
  final UserRole role;
  final String authProvider; // Ej: 'password', 'google'
  final DateTime? createdAt;

  const GymUserModel({
    required this.uid,
    required this.email,
    required this.displayName,
    this.phoneNumber,
    this.birthDate,
    this.photoUrl,
    this.membershipPlan,
    this.role = UserRole.student,
    this.authProvider = 'password',
    this.createdAt,
  });

  bool get isAdmin => role == UserRole.admin;
  bool get isCoach => role == UserRole.admin || role == UserRole.coach;

  int? get age {
    final date = birthDate;
    if (date == null) return null;

    final today = DateTime.now();
    var years = today.year - date.year;
    if (today.month < date.month ||
        (today.month == date.month && today.day < date.day)) {
      years--;
    }
    return years >= 0 ? years : null;
  }

  /// Convierte el rol de enum a texto para guardar en Firestore o almacenamiento local.
  static String _roleToString(UserRole role) {
    return switch (role) {
      UserRole.admin => 'admin',
      UserRole.coach => 'coach',
      UserRole.student => 'student',
    };
  }

  /// Convierte un texto desde Firestore o almacenamiento local al enum UserRole.
  static UserRole _roleFromString(String? value) {
    if (value == 'admin') return UserRole.admin;
    if (value == 'coach' || value == 'entrenador') return UserRole.coach;
    return UserRole.student;
  }

  /// Crea una instancia desde un mapa (Firestore o base local).
  factory GymUserModel.fromMap(
    Map<String, dynamic> map, {
    String? fallbackUid,
  }) {
    final rawCreatedAt = map['createdAt'];
    DateTime? parsedDate;
    if (rawCreatedAt is DateTime) {
      parsedDate = rawCreatedAt;
    } else if (rawCreatedAt is String && rawCreatedAt.isNotEmpty) {
      parsedDate = DateTime.tryParse(rawCreatedAt);
    }
    final rawBirthDate = map['birthDate'];
    DateTime? parsedBirthDate;
    if (rawBirthDate is DateTime) {
      parsedBirthDate = rawBirthDate;
    } else if (rawBirthDate is String && rawBirthDate.isNotEmpty) {
      parsedBirthDate = DateTime.tryParse(rawBirthDate);
    }

    return GymUserModel(
      uid: (map['uid'] as String?) ?? fallbackUid ?? '',
      email: (map['email'] as String?) ?? '',
      displayName: (map['displayName'] as String?) ?? 'Alumno Bonobos',
      phoneNumber: map['phoneNumber'] as String?,
      birthDate: parsedBirthDate,
      photoUrl: map['photoUrl'] as String?,
      membershipPlan: map['membershipPlan'] as String?,
      role: _roleFromString(map['role'] as String?),
      authProvider: (map['authProvider'] as String?) ?? 'password',
      createdAt: parsedDate,
    );
  }

  /// Serializa el usuario a mapa para guardar en Firestore o caché local.
  Map<String, dynamic> toMap() {
    return {
      'uid': uid,
      'email': email,
      'displayName': displayName,
      'phoneNumber': phoneNumber,
      'birthDate': birthDate?.toIso8601String(),
      'photoUrl': photoUrl,
      'membershipPlan': membershipPlan,
      'role': _roleToString(role),
      'authProvider': authProvider,
      'createdAt': createdAt?.toIso8601String(),
    };
  }

  GymUserModel copyWith({
    String? uid,
    String? email,
    String? displayName,
    String? phoneNumber,
    DateTime? birthDate,
    bool clearBirthDate = false,
    bool clearPhoneNumber = false,
    String? photoUrl,
    String? membershipPlan,
    bool clearMembershipPlan = false,
    UserRole? role,
    String? authProvider,
    DateTime? createdAt,
  }) {
    return GymUserModel(
      uid: uid ?? this.uid,
      email: email ?? this.email,
      displayName: displayName ?? this.displayName,
      phoneNumber: clearPhoneNumber ? null : phoneNumber ?? this.phoneNumber,
      birthDate: clearBirthDate ? null : birthDate ?? this.birthDate,
      photoUrl: photoUrl ?? this.photoUrl,
      membershipPlan: clearMembershipPlan
          ? null
          : membershipPlan ?? this.membershipPlan,
      role: role ?? this.role,
      authProvider: authProvider ?? this.authProvider,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}

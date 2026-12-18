/// Roles disponibles dentro de la aplicación de Bonobos Gym.
enum UserRole { student, admin }

/// Modelo que representa a un usuario autenticado (alumno o administrador/coach).
class GymUserModel {
  final String uid;
  final String email;
  final String displayName;
  final String? phoneNumber;
  final String? photoUrl;
  final UserRole role;
  final String authProvider; // Ej: 'password', 'google'
  final DateTime? createdAt;

  const GymUserModel({
    required this.uid,
    required this.email,
    required this.displayName,
    this.phoneNumber,
    this.photoUrl,
    this.role = UserRole.student,
    this.authProvider = 'password',
    this.createdAt,
  });

  bool get isAdmin => role == UserRole.admin;

  /// Convierte el rol de enum a texto para guardar en Firestore o almacenamiento local.
  static String _roleToString(UserRole role) {
    return role == UserRole.admin ? 'admin' : 'student';
  }

  /// Convierte un texto desde Firestore o almacenamiento local al enum UserRole.
  static UserRole _roleFromString(String? value) {
    if (value == 'admin') return UserRole.admin;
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

    return GymUserModel(
      uid: (map['uid'] as String?) ?? fallbackUid ?? '',
      email: (map['email'] as String?) ?? '',
      displayName: (map['displayName'] as String?) ?? 'Alumno Bonobos',
      phoneNumber: map['phoneNumber'] as String?,
      photoUrl: map['photoUrl'] as String?,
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
      'photoUrl': photoUrl,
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
    String? photoUrl,
    UserRole? role,
    String? authProvider,
    DateTime? createdAt,
  }) {
    return GymUserModel(
      uid: uid ?? this.uid,
      email: email ?? this.email,
      displayName: displayName ?? this.displayName,
      phoneNumber: phoneNumber ?? this.phoneNumber,
      photoUrl: photoUrl ?? this.photoUrl,
      role: role ?? this.role,
      authProvider: authProvider ?? this.authProvider,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}

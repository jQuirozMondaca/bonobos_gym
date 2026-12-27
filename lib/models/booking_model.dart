/// Representa la reserva de un alumno en un bloque horario de Bonobos Gym.
class GymBookingModel {
  final String id;
  final String studentUid;
  final String studentName;
  final String slotId;
  final String slotRangeText; // Ej: "08:00 - 09:40"
  final DateTime bookingDate;
  final DateTime slotStartDateTime;
  final DateTime createdAt;
  final bool isSynced;

  const GymBookingModel({
    required this.id,
    required this.studentUid,
    required this.studentName,
    required this.slotId,
    required this.slotRangeText,
    required this.bookingDate,
    required this.slotStartDateTime,
    required this.createdAt,
    this.isSynced = false,
  });

  factory GymBookingModel.fromMap(
    Map<String, dynamic> map, {
    String? fallbackId,
  }) {
    DateTime parseDate(dynamic value) {
      if (value is DateTime) return value;
      if (value is String && value.isNotEmpty) {
        return DateTime.tryParse(value) ?? DateTime.now();
      }
      return DateTime.now();
    }

    return GymBookingModel(
      id: (map['id'] as String?) ?? fallbackId ?? '',
      studentUid: (map['studentUid'] as String?) ?? '',
      studentName: (map['studentName'] as String?) ?? 'Alumno',
      slotId: (map['slotId'] as String?) ?? '',
      slotRangeText: (map['slotRangeText'] as String?) ?? '',
      bookingDate: parseDate(map['bookingDate']),
      slotStartDateTime: parseDate(map['slotStartDateTime']),
      createdAt: parseDate(map['createdAt']),
      isSynced: (map['isSynced'] as bool?) ?? false,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'studentUid': studentUid,
      'studentName': studentName,
      'slotId': slotId,
      'slotRangeText': slotRangeText,
      'bookingDate': bookingDate.toIso8601String(),
      'bookingDateKey':
          '${bookingDate.year.toString().padLeft(4, '0')}-${bookingDate.month.toString().padLeft(2, '0')}-${bookingDate.day.toString().padLeft(2, '0')}',
      'slotStartDateTime': slotStartDateTime.toIso8601String(),
      'createdAt': createdAt.toIso8601String(),
      'isSynced': isSynced,
    };
  }

  GymBookingModel copyWith({
    String? id,
    String? studentUid,
    String? studentName,
    String? slotId,
    String? slotRangeText,
    DateTime? bookingDate,
    DateTime? slotStartDateTime,
    DateTime? createdAt,
    bool? isSynced,
  }) {
    return GymBookingModel(
      id: id ?? this.id,
      studentUid: studentUid ?? this.studentUid,
      studentName: studentName ?? this.studentName,
      slotId: slotId ?? this.slotId,
      slotRangeText: slotRangeText ?? this.slotRangeText,
      bookingDate: bookingDate ?? this.bookingDate,
      slotStartDateTime: slotStartDateTime ?? this.slotStartDateTime,
      createdAt: createdAt ?? this.createdAt,
      isSynced: isSynced ?? this.isSynced,
    );
  }
}

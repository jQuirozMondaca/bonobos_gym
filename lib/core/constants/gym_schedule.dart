/// Representa un bloque horario disponible en Bonobos Gym.
class GymTimeSlot {
  final String id;
  final String label;
  final int startMinutesFromMidnight;
  final int durationMinutes;
  final int maxCapacity;

  const GymTimeSlot({
    required this.id,
    required this.label,
    required this.startMinutesFromMidnight,
    required this.durationMinutes,
    required this.maxCapacity,
  });

  /// Calcula los minutos desde medianoche en que termina el bloque.
  int get endMinutesFromMidnight => startMinutesFromMidnight + durationMinutes;

  /// Formatea un valor de minutos desde medianoche como "HH:MM" (ej. 480 -> "08:00").
  static String formatMinutes(int totalMinutes) {
    final normalized = totalMinutes % (24 * 60);
    final hours = (normalized ~/ 60).toString().padLeft(2, '0');
    final minutes = (normalized % 60).toString().padLeft(2, '0');
    return '$hours:$minutes';
  }

  /// Texto legible del rango horario del bloque (ej. "08:00 - 09:40").
  String get rangeText =>
      '${formatMinutes(startMinutesFromMidnight)} - ${formatMinutes(endMinutesFromMidnight)}';
}

/// Reglas y utilidades de horarios, aforo y cancelaciones de Bonobos Gym.
class GymSchedule {
  // Capacidad máxima de alumnos por bloque horario.
  static const int maxCapacityPerBlock = 12;

  // Duración aproximada de cada bloque de entrenamiento: 1 hora 40 minutos (100 min).
  static const int blockDurationMinutes = 100;

  // Paso entre inicios de bloque para cubrir la franja horaria completa.
  static const int blockStepMinutes = 100;

  // Tiempo mínimo de anticipación requerido para cancelar una reserva (3 horas).
  static const Duration minimumCancellationNotice = Duration(hours: 3);

  // Lunes a viernes: 08:00 (480 min) a 22:30 (1350 min).
  static const int weekdayOpenMinutes = 8 * 60;
  static const int weekdayCloseMinutes = 22 * 60 + 30;

  // Sábado y domingo: 09:00 (540 min) a 14:00 (840 min).
  static const int weekendOpenMinutes = 9 * 60;
  static const int weekendCloseMinutes = 14 * 60;

  // Nombres abreviados de días en español (índice 1 = lunes .. 7 = domingo).
  static const Map<int, String> _shortDayNames = {
    DateTime.monday: 'Lun',
    DateTime.tuesday: 'Mar',
    DateTime.wednesday: 'Mié',
    DateTime.thursday: 'Jue',
    DateTime.friday: 'Vie',
    DateTime.saturday: 'Sáb',
    DateTime.sunday: 'Dom',
  };

  /// Formatea una fecha como "Lun 26" o "Dom 29".
  static String formatDayWithDate(DateTime date) {
    final dayName = _shortDayNames[date.weekday] ?? '';
    return '$dayName ${date.day}';
  }

  /// Indica si la fecha corresponde a sábado o domingo.
  static bool isWeekend(DateTime date) {
    return date.weekday == DateTime.saturday || date.weekday == DateTime.sunday;
  }

  /// Genera los bloques de ~1:40 hrs para una fecha dada.
  /// Si un bloque excede la hora de cierre, se ajusta o excluye según corresponda.
  static List<GymTimeSlot> getSlotsForDate(DateTime date) {
    final openMin = isWeekend(date) ? weekendOpenMinutes : weekdayOpenMinutes;
    final closeMin = isWeekend(date)
        ? weekendCloseMinutes
        : weekdayCloseMinutes;

    final List<GymTimeSlot> slots = [];
    int currentStart = openMin;
    int index = 1;

    while (currentStart < closeMin) {
      // Si restan menos de 100 min para el cierre, ajustamos la duración al cierre;
      // si ya superamos el cierre, detenemos el bucle.
      final remainingUntilClose = closeMin - currentStart;
      final duration = remainingUntilClose >= blockDurationMinutes
          ? blockDurationMinutes
          : remainingUntilClose;

      // Evitamos bloques residuales mínimos (por ejemplo, menores a 30 min).
      if (duration < 30) break;

      final dayKey =
          '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

      slots.add(
        GymTimeSlot(
          id: '${dayKey}_slot_$index',
          label: 'Bloque $index',
          startMinutesFromMidnight: currentStart,
          durationMinutes: duration,
          maxCapacity: maxCapacityPerBlock,
        ),
      );

      currentStart += blockStepMinutes;
      index++;
    }

    return slots;
  }

  /// Construye la fecha y hora exacta de inicio de un bloque en una fecha dada.
  static DateTime slotStartDateTime(DateTime date, GymTimeSlot slot) {
    final hours = slot.startMinutesFromMidnight ~/ 60;
    final minutes = slot.startMinutesFromMidnight % 60;
    return DateTime(date.year, date.month, date.day, hours, minutes);
  }

  /// Verifica si el alumno aún puede cancelar la reserva con al menos 3 horas de anticipación.
  static bool canCancelBooking({
    required DateTime bookingDate,
    required GymTimeSlot slot,
    DateTime? now,
  }) {
    final currentTime = now ?? DateTime.now();
    final startTime = slotStartDateTime(bookingDate, slot);
    final timeUntilStart = startTime.difference(currentTime);
    return timeUntilStart >= minimumCancellationNotice;
  }

  /// Verifica si aún quedan cupos disponibles según el aforo máximo de 12 personas.
  static bool hasAvailableSpot({
    required int currentReservedCount,
    int maxCapacity = maxCapacityPerBlock,
  }) {
    return currentReservedCount < maxCapacity;
  }

  static String dateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
}

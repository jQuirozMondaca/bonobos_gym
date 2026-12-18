import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'local_storage_service.dart';

class ChileHolidayService {
  final LocalStorageService _localStorage;
  final http.Client _client;

  ChileHolidayService(this._localStorage, {http.Client? client})
    : _client = client ?? http.Client();

  Future<Map<DateTime, String>> getHolidays(int year) async {
    final uri = Uri.https('date.nager.at', '/api/v3/PublicHolidays/$year/CL');

    try {
      final response = await _client
          .get(uri)
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) {
        throw StateError(
          'El servicio de feriados respondió con HTTP ${response.statusCode}.',
        );
      }

      final payload = jsonDecode(response.body);
      if (payload is! List) {
        throw const FormatException(
          'Respuesta inválida del servicio de feriados.',
        );
      }

      final holidays = <DateTime, String>{};
      for (final item in payload) {
        if (item is! Map<String, dynamic>) {
          throw const FormatException('Feriado con formato inválido.');
        }
        if (item['global'] != true ||
            item['types'] is! List ||
            !(item['types'] as List).contains('Public')) {
          continue;
        }

        final dateValue = item['date'];
        final name = item['localName'];
        if (dateValue is! String || name is! String || name.isEmpty) {
          throw const FormatException('Feriado sin fecha o nombre válido.');
        }

        final date = DateTime.parse(dateValue);
        holidays[DateTime(date.year, date.month, date.day)] = name;
      }

      await _localStorage.saveCachedChileHolidays(year, holidays);
      return holidays;
    } catch (error) {
      final cached = _localStorage.getCachedChileHolidays(year);
      if (cached != null) {
        debugPrint(
          'No se pudieron actualizar los feriados de Chile para $year; se usará la caché: $error',
        );
        return cached;
      }
      rethrow;
    }
  }
}

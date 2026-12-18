import 'dart:convert';
import 'dart:io';

import 'package:bonobos_gym/services/chile_holiday_service.dart';
import 'package:bonobos_gym/services/local_storage_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  late Directory tempDirectory;
  late LocalStorageService storage;

  setUp(() async {
    tempDirectory = await Directory.systemTemp.createTemp(
      'bonobos-holidays-test-',
    );
    Hive.init(tempDirectory.path);
    await Hive.openBox<String>('bonobos_holidays_box');
    storage = LocalStorageService();
  });

  tearDown(() async {
    await Hive.close();
    await tempDirectory.delete(recursive: true);
  });

  test('loads national public holidays and caches them', () async {
    final client = MockClient((request) async {
      expect(request.url.path, '/api/v3/PublicHolidays/2026/CL');
      return http.Response(
        jsonEncode([
          {
            'date': '2026-09-18',
            'localName': 'Independencia Nacional',
            'global': true,
            'types': ['Public'],
          },
          {
            'date': '2026-06-07',
            'localName': 'Feriado regional',
            'global': false,
            'types': ['Public'],
          },
        ]),
        200,
      );
    });

    final holidays = await ChileHolidayService(
      storage,
      client: client,
    ).getHolidays(2026);

    expect(holidays[DateTime(2026, 9, 18)], 'Independencia Nacional');
    expect(holidays.containsKey(DateTime(2026, 6, 7)), isFalse);
    expect(storage.getCachedChileHolidays(2026), holidays);
    client.close();
  });

  test('uses the saved holiday list when the service is unavailable', () async {
    final cached = {DateTime(2026, 9, 18): 'Independencia Nacional'};
    await storage.saveCachedChileHolidays(2026, cached);
    final client = MockClient(
      (_) async => http.Response('temporarily unavailable', 503),
    );

    final holidays = await ChileHolidayService(
      storage,
      client: client,
    ).getHolidays(2026);

    expect(holidays, cached);
    client.close();
  });
}

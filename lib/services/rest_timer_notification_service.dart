import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as timezone_data;
import 'package:timezone/timezone.dart' as timezone;

enum RestTimerNotificationStatus { enabled, approximate, denied, unsupported }

class RestTimerNotificationService {
  static const int _notificationId = 7301;
  static const String _channelId = 'rest_timer_gorila';

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  Future<void>? _initialization;
  AndroidScheduleMode _scheduleMode = AndroidScheduleMode.inexactAllowWhileIdle;

  Future<void> _initialize() async {
    timezone_data.initializeTimeZones();
    final localTimezone = await FlutterTimezone.getLocalTimezone();
    timezone.setLocalLocation(timezone.getLocation(localTimezone.identifier));

    final initialized = await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_notification'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
    );
    if (initialized == false) {
      throw StateError('No se pudo inicializar el servicio de notificaciones.');
    }
  }

  Future<void> _ensureInitialized() => _initialization ??= _initialize();

  Future<RestTimerNotificationStatus> requestPermissions() async {
    if (kIsWeb) return RestTimerNotificationStatus.unsupported;
    await _ensureInitialized();

    if (defaultTargetPlatform == TargetPlatform.android) {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (android == null) return RestTimerNotificationStatus.unsupported;

      final notificationsAllowed =
          await android.requestNotificationsPermission() ?? true;
      if (!notificationsAllowed) return RestTimerNotificationStatus.denied;

      final exactAlarmsAllowed =
          await android.requestExactAlarmsPermission() ?? true;
      _scheduleMode = exactAlarmsAllowed
          ? AndroidScheduleMode.exactAllowWhileIdle
          : AndroidScheduleMode.inexactAllowWhileIdle;
      return exactAlarmsAllowed
          ? RestTimerNotificationStatus.enabled
          : RestTimerNotificationStatus.approximate;
    }

    if (defaultTargetPlatform == TargetPlatform.iOS) {
      final ios = _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >();
      final notificationsAllowed =
          await ios?.requestPermissions(
            alert: true,
            badge: false,
            sound: true,
          ) ??
          false;
      return notificationsAllowed
          ? RestTimerNotificationStatus.enabled
          : RestTimerNotificationStatus.denied;
    }

    return RestTimerNotificationStatus.unsupported;
  }

  Future<void> schedule(DateTime fireAt) async {
    if (kIsWeb) {
      throw UnsupportedError(
        'Los navegadores no permiten programar notificaciones futuras.',
      );
    }
    await _ensureInitialized();
    await _plugin.zonedSchedule(
      id: _notificationId,
      title: 'Descanso terminado',
      body: '¡A seguir entrenando!',
      scheduledDate: timezone.TZDateTime.from(fireAt, timezone.local),
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          'Temporizador de descanso',
          channelDescription: 'Aviso cuando termina el descanso del ejercicio',
          importance: Importance.max,
          priority: Priority.high,
          enableVibration: true,
          vibrationPattern: Int64List.fromList([0, 650, 250, 650, 250, 650]),
          sound: RawResourceAndroidNotificationSound('gorila'),
        ),
        iOS: const DarwinNotificationDetails(
          presentAlert: true,
          presentBanner: true,
          presentList: true,
          presentSound: true,
          sound: 'gorila.mp3',
        ),
      ),
      androidScheduleMode: _scheduleMode,
    );
  }

  Future<void> cancel() async {
    if (kIsWeb) return;
    if (_initialization == null) return;
    await _ensureInitialized();
    await _plugin.cancel(id: _notificationId);
  }
}

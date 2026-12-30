import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart'
    show debugPrint, defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

class PushNotificationService {
  final FirebaseMessaging _messaging;
  final FirebaseFirestore _firestore;
  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();
  StreamSubscription<RemoteMessage>? _foregroundSubscription;
  StreamSubscription<String>? _tokenSubscription;
  String? _studentUid;
  bool _initialized = false;

  PushNotificationService({
    FirebaseMessaging? messaging,
    FirebaseFirestore? firestore,
  }) : _messaging = messaging ?? FirebaseMessaging.instance,
       _firestore = firestore ?? FirebaseFirestore.instance;

  Future<void> initializeForStudent(String studentUid) async {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      return;
    }
    _studentUid = studentUid;
    if (!_initialized) {
      final initialized = await _localNotifications.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          iOS: DarwinInitializationSettings(),
        ),
      );
      if (initialized == false) {
        throw StateError('No se pudo iniciar el servicio de avisos push.');
      }
      const channel = AndroidNotificationChannel(
        'coach_notices',
        'Avisos del entrenador',
        description: 'Avisos e información importante del gimnasio',
        importance: Importance.high,
      );
      await _localNotifications
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.createNotificationChannel(channel);
      _foregroundSubscription = FirebaseMessaging.onMessage.listen(
        _showForegroundNotification,
        onError: (Object error) {
          debugPrint('Error al recibir un aviso push: $error');
        },
      );
      _tokenSubscription = _messaging.onTokenRefresh.listen(
        _saveToken,
        onError: (Object error) {
          debugPrint('Error al actualizar el token push: $error');
        },
      );
      _initialized = true;
    }

    final permission = await _messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
    if (permission.authorizationStatus == AuthorizationStatus.denied) return;

    final token = await _messaging.getToken();
    if (token != null && token.isNotEmpty) await _saveToken(token);
  }

  Future<void> _saveToken(String token) async {
    final studentUid = _studentUid;
    if (studentUid == null || token.isEmpty) return;
    await _firestore
        .collection('users')
        .doc(studentUid)
        .collection('fcm_tokens')
        .doc(token)
        .set({'token': token, 'updatedAt': FieldValue.serverTimestamp()});
  }

  Future<void> _showForegroundNotification(RemoteMessage message) async {
    final notification = message.notification;
    if (notification == null) return;
    try {
      await _localNotifications.show(
        id: message.messageId.hashCode & 0x7fffffff,
        title: notification.title ?? 'Aviso del gimnasio',
        body: notification.body ?? '',
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'coach_notices',
            'Avisos del entrenador',
            channelDescription: 'Avisos e información importante del gimnasio',
            importance: Importance.high,
            priority: Priority.high,
          ),
          iOS: DarwinNotificationDetails(
            presentAlert: true,
            presentBadge: true,
            presentSound: true,
          ),
        ),
      );
    } catch (error) {
      debugPrint('No se pudo mostrar el aviso push en primer plano: $error');
    }
  }

  Future<void> dispose() async {
    await _foregroundSubscription?.cancel();
    await _tokenSubscription?.cancel();
  }
}

import 'package:cloud_firestore/cloud_firestore.dart';

class MemberNoticeModel {
  final String id;
  final String message;
  final String recipientId;
  final String author;
  final DateTime sentAt;

  const MemberNoticeModel({
    required this.id,
    required this.message,
    required this.recipientId,
    required this.author,
    required this.sentAt,
  });

  factory MemberNoticeModel.fromMap(String id, Map<String, dynamic> data) {
    final rawSentAt = data['fecha'];
    final sentAt = rawSentAt is Timestamp
        ? rawSentAt.toDate()
        : rawSentAt is DateTime
        ? rawSentAt
        : rawSentAt is String
        ? DateTime.tryParse(rawSentAt) ?? DateTime.now()
        : DateTime.now();
    return MemberNoticeModel(
      id: id,
      message: data['mensaje'] as String? ?? '',
      recipientId: data['destinatarioId'] as String? ?? '',
      author: data['autor'] as String? ?? 'Entrenador',
      sentAt: sentAt,
    );
  }
}

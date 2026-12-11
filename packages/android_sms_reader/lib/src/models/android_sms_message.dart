/// A model representing a single SMS message on Android.
class AndroidSMSMessage {
  /// The sender ID
  final String id;                // ✅ String au lieu de int (cohérent avec le Kotlin)

  /// The sender or receiver address (phone number) of the SMS message.
  final String address;

  /// The body/content of the SMS message.
  final String body;

  /// The timestamp of the message in milliseconds since epoch.
  final int date;

  /// The type of SMS (e.g., inbox, sent).
  final String type;

  /// Statut de lecture : true = lu, false = non lu.
  final bool isRead;              // ✅ AJOUTÉ

  /// Statut de visibilité : true = vu, false = non vu.
  final bool isSeen;              // ✅ AJOUTÉ

  /// ID de la conversation.
  final String threadId;          // ✅ AJOUTÉ

  AndroidSMSMessage({
    required this.id,
    required this.address,
    required this.body,
    required this.date,
    required this.type,
    this.isRead = true,           // ✅ AJOUTÉ
    this.isSeen = true,           // ✅ AJOUTÉ
    this.threadId = '',           // ✅ AJOUTÉ
  });

  factory AndroidSMSMessage.fromJson(Map<String, dynamic> json) =>
      AndroidSMSMessage(
        id:       json['id']?.toString() ?? '',
        address:  json['address'] ?? '',
        body:     json['body'] ?? '',
        date:     json['date'] ?? 0,
        type:     json['type'] ?? '',
        isRead:   (json['read'] ?? 1) == 1,     // ✅ AJOUTÉ — 0=non lu, 1=lu
        isSeen:   (json['seen'] ?? 1) == 1,     // ✅ AJOUTÉ
        threadId: json['threadId'] ?? '',        // ✅ AJOUTÉ
      );

  Map<String, dynamic> toJson() => {
        'id':       id,
        'address':  address,
        'body':     body,
        'date':     date,
        'type':     type,
        'read':     isRead ? 1 : 0,             // ✅ AJOUTÉ
        'seen':     isSeen ? 1 : 0,             // ✅ AJOUTÉ
        'threadId': threadId,                   // ✅ AJOUTÉ
      };
}
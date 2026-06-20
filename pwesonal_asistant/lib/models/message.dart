// lib/models/message.dart
import 'package:cloud_firestore/cloud_firestore.dart';

class Message {
  final String? id;
  final String content;
  final bool isUser;
  final String? userId;
  final DateTime timestamp;
  final String status;
  final int? localId; // SQLite ID
  final String? firestoreId;
  final bool synced;

  Message({
    this.id,
    required this.content,
    required this.isUser,
    this.userId,
    required this.timestamp,
    this.status = '',
    this.localId,
    this.firestoreId,
    this.synced = false,
  });

  // Convert Message object to Firestore Map
  Map<String, dynamic> toMap() {
    return {
      'content': content,
      'isUser': isUser,
      'userId': userId,
      'timestamp': timestamp,
      'status': status,
      'firestoreId': firestoreId, // store firestore ID if we have it
      // 'synced' is local-only, usually not sent to Firestore unless debugging
    };
  }

  // Convert to SQLite Map
  Map<String, dynamic> toSqlMap() {
    return {
      'content': content,
      'isUser': isUser ? 1 : 0,
      'userId': userId,
      'timestamp': timestamp.millisecondsSinceEpoch,
      'status': status,
      'synced': synced ? 1 : 0,
      'firestoreId': firestoreId,
      'role': isUser ? 'user' : 'assistant', // redundant but useful for queries
    };
  }

  // Convert Firestore Map (or document data) to Message object
  factory Message.fromMap(Map<String, dynamic> data, {String? id}) {
    // handle different timestamp shapes (Timestamp or DateTime or null)
    DateTime ts;
    final rawTs = data['timestamp'];
    if (rawTs is Timestamp) {
      ts = rawTs.toDate();
    } else if (rawTs is DateTime) {
      ts = rawTs;
    } else {
      ts = DateTime.now();
    }

    // Try to recover localId if the ID is numeric (our idempotent strategy)
    int? parsedLocalId;
    if (id != null) {
      parsedLocalId = int.tryParse(id);
    }

    return Message(
      id: id,
      content: (data['content'] ?? '') as String,
      isUser: (data['isUser'] ?? false) as bool,
      userId: data['userId'] as String?,
      timestamp: ts,
      status: (data['status'] ?? '') as String,
      firestoreId:
          id, // when reading from firestore, the doc ID is the firestoreId
      localId: parsedLocalId, // recovered local ID
      synced: true, // if it came from firestore, it is synced
    );
  }

  // From SQLite Map
  factory Message.fromSqlMap(Map<String, dynamic> data) {
    return Message(
      localId: data['id'] as int?,
      content: data['content'] as String,
      isUser: (data['isUser'] as int) == 1,
      userId: data['userId'] as String?,
      timestamp: DateTime.fromMillisecondsSinceEpoch(data['timestamp'] as int),
      status: (data['status'] ?? '') as String,
      firestoreId: data['firestoreId'] as String?,
      synced: (data['synced'] as int) == 1,
    );
  }

  // Optional helper: create Message from DocumentSnapshot
  factory Message.fromDoc(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;
    return Message.fromMap(data, id: doc.id);
  }
}

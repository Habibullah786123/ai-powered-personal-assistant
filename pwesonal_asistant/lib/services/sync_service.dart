import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'local_db_service.dart';
import '../models/message.dart';

class SyncService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final LocalDbService _localDb = LocalDbService();
  bool _isSyncing = false;

  // Key for shared preferences
  static const String _lastSyncKey = 'last_sync_timestamp';

  // Retry helper with exponential backoff
  Future<T> _retry<T>(
    Future<T> Function() operation, {
    int maxAttempts = 3,
  }) async {
    int attempts = 0;
    while (true) {
      try {
        attempts++;
        return await operation();
      } catch (e) {
        if (attempts >= maxAttempts) rethrow;
        final delay = Duration(seconds: 2 * attempts); // 2s, 4s, 6s...
        debugPrint(
          "⚠️ Sync: Operation failed ($e). Retrying in ${delay.inSeconds}s...",
        );
        await Future.delayed(delay);
      }
    }
  }

  // Internal: Upload pending messages
  Future<void> _uploadPending(String userId) async {
    debugPrint("🔄 Sync (Upload): Checking for pending messages...");
    try {
      await _retry(() async {
        // Get pending (synced = 0)
        final pending = await _localDb.getPendingMessages(userId);

        if (pending.isEmpty) {
          debugPrint("✅ Sync (Upload): No pending messages.");
          return;
        }

        debugPrint(
          "🔄 Sync (Upload): Found ${pending.length} pending messages.",
        );

        final batch = _firestore.batch();
        // Map localId -> generated DocRef
        final Map<int, DocumentReference> uploadMap = {};

        for (var msg in pending) {
          if (msg.localId == null) continue;

          // DETERMINISTIC ID: Use localId as the Firestore Document ID.
          // This ensures strict idempotency. If we upload twice, we just write to the same doc.
          final docId = msg.localId.toString();
          final docRef = _firestore.collection('messages').doc(docId);

          // Ensure we send the correct map
          final data = msg.toMap();
          data['userId'] = userId;
          data['firestoreId'] = docId; // Ensure firestoreId matches

          batch.set(docRef, data);
          uploadMap[msg.localId!] = docRef;
        }

        await batch.commit();

        // Mark as synced locally
        int markedCount = 0;
        for (var entry in uploadMap.entries) {
          await _localDb.markAsSynced(entry.key, entry.value.id);
          markedCount++;
        }

        debugPrint(
          "✅ Sync (Upload): Uploaded and marked $markedCount messages.",
        );
      });
    } catch (e) {
      debugPrint("❌ Sync (Upload) Failed after retries: $e");
    }
  }

  // Internal: Download new messages (Smart Sync)
  Future<void> _downloadNew(String userId) async {
    debugPrint("🔄 Sync (Download): Checking for new messages...");
    try {
      await _retry(() async {
        final prefs = await SharedPreferences.getInstance();
        final lastSyncMillis = prefs.getInt(_lastSyncKey) ?? 0;
        final lastSyncTime = DateTime.fromMillisecondsSinceEpoch(
          lastSyncMillis,
        );

        debugPrint("ℹ️ Sync (Download): Last sync was at $lastSyncTime");

        final snapshot =
            await _firestore
                .collection('messages')
                .where('userId', isEqualTo: userId)
                .where(
                  'timestamp',
                  isGreaterThan: Timestamp.fromDate(lastSyncTime),
                )
                .orderBy('timestamp', descending: false)
                .get();

        if (snapshot.docs.isEmpty) {
          debugPrint("✅ Sync (Download): No new messages from server.");
          return;
        }

        debugPrint(
          "🔄 Sync (Download): Found ${snapshot.docs.length} new messages.",
        );

        // compute maximum updatedAt first
        DateTime? maxTimestamp;
        for (var doc in snapshot.docs) {
          final data = doc.data();
          if (data['timestamp'] != null) {
            final ts = (data['timestamp'] as Timestamp).toDate();
            if (maxTimestamp == null || ts.isAfter(maxTimestamp)) {
              maxTimestamp = ts;
            }
          }
        }

        // persist early
        if (maxTimestamp != null) {
          await prefs.setInt(_lastSyncKey, maxTimestamp.millisecondsSinceEpoch);
          debugPrint(
            'ℹ️ Sync (Download): saving lastSyncAt = $maxTimestamp BEFORE processing',
          );
        }

        int newCount = 0;
        for (var doc in snapshot.docs) {
          final msg = Message.fromDoc(doc);
          await _localDb.upsertMessage(msg);
          newCount++;
        }

        debugPrint(
          "✅ Sync (Download): Processed $newCount messages. Updated lastSync to $maxTimestamp",
        );
      });
    } catch (e) {
      debugPrint("❌ Sync (Download) Failed after retries: $e");
    }
  }

  // Sync Now wrapper with Lock
  Future<void> syncNow(String userId) async {
    if (_isSyncing) {
      debugPrint("⚠️ Sync: Already in progress. Skipping.");
      return;
    }

    _isSyncing = true;
    try {
      // 1. Upload Messages
      await _uploadPending(userId);

      // 2. Upload Transactions
      await _uploadTransactions(userId);

      // 3. Upload Reminders
      await _uploadReminders(userId);

      // 4. Upload Notes
      await _uploadNotes(userId);

      // 5. Download Messages
      await _downloadNew(userId);

      debugPrint("✅ Sync: All data synced successfully!");
    } catch (e) {
      debugPrint("❌ Sync: General Error: $e");
    } finally {
      _isSyncing = false;
    }
  }

  // ==================== TRANSACTIONS SYNC ====================

  Future<void> _uploadTransactions(String userId) async {
    debugPrint("🔄 Sync (Transactions): Checking for pending...");
    try {
      final db = await _localDb.database;
      final pending = await db.query(
        'transactions',
        where: 'userId = ? AND synced = 0',
        whereArgs: [userId],
      );

      if (pending.isEmpty) {
        debugPrint("✅ Sync (Transactions): No pending.");
        return;
      }

      debugPrint("🔄 Sync (Transactions): Found ${pending.length} pending.");

      final batch = _firestore.batch();
      final List<int> uploadedIds = [];

      for (var txn in pending) {
        final localId = txn['id'] as int;
        final docId = 'txn_$localId';
        final docRef = _firestore
            .collection('users')
            .doc(userId)
            .collection('transactions')
            .doc(docId);

        final data = Map<String, dynamic>.from(txn);
        data['firestoreId'] = docId;
        data.remove('id'); // Don't upload local ID

        batch.set(docRef, data);
        uploadedIds.add(localId);
      }

      await batch.commit();

      // Mark as synced
      for (var id in uploadedIds) {
        await db.update(
          'transactions',
          {'synced': 1},
          where: 'id = ?',
          whereArgs: [id],
        );
      }

      debugPrint("✅ Sync (Transactions): Uploaded ${uploadedIds.length}");
    } catch (e) {
      debugPrint("❌ Sync (Transactions) Failed: $e");
    }
  }

  // ==================== REMINDERS SYNC ====================

  Future<void> _uploadReminders(String userId) async {
    debugPrint("🔄 Sync (Reminders): Checking for pending...");
    try {
      final db = await _localDb.database;
      final pending = await db.query(
        'reminders',
        where: 'userId = ? AND synced = 0',
        whereArgs: [userId],
      );

      if (pending.isEmpty) {
        debugPrint("✅ Sync (Reminders): No pending.");
        return;
      }

      debugPrint("🔄 Sync (Reminders): Found ${pending.length} pending.");

      final batch = _firestore.batch();
      final List<int> uploadedIds = [];

      for (var rem in pending) {
        final localId = rem['id'] as int;
        final docId = 'rem_$localId';
        final docRef = _firestore
            .collection('users')
            .doc(userId)
            .collection('reminders')
            .doc(docId);

        final data = Map<String, dynamic>.from(rem);
        data['firestoreId'] = docId;
        data.remove('id');

        batch.set(docRef, data);
        uploadedIds.add(localId);
      }

      await batch.commit();

      for (var id in uploadedIds) {
        await db.update(
          'reminders',
          {'synced': 1},
          where: 'id = ?',
          whereArgs: [id],
        );
      }

      debugPrint("✅ Sync (Reminders): Uploaded ${uploadedIds.length}");
    } catch (e) {
      debugPrint("❌ Sync (Reminders) Failed: $e");
    }
  }

  // ==================== NOTES SYNC ====================

  Future<void> _uploadNotes(String userId) async {
    debugPrint("🔄 Sync (Notes): Checking for pending...");
    try {
      final db = await _localDb.database;
      final pending = await db.query(
        'notes',
        where: 'userId = ? AND synced = 0',
        whereArgs: [userId],
      );

      if (pending.isEmpty) {
        debugPrint("✅ Sync (Notes): No pending.");
        return;
      }

      debugPrint("🔄 Sync (Notes): Found ${pending.length} pending.");

      final batch = _firestore.batch();
      final List<int> uploadedIds = [];

      for (var note in pending) {
        final localId = note['id'] as int;
        final docId = 'note_$localId';
        final docRef = _firestore
            .collection('users')
            .doc(userId)
            .collection('notes')
            .doc(docId);

        final data = Map<String, dynamic>.from(note);
        data['firestoreId'] = docId;
        data.remove('id');

        batch.set(docRef, data);
        uploadedIds.add(localId);
      }

      await batch.commit();

      for (var id in uploadedIds) {
        await db.update(
          'notes',
          {'synced': 1},
          where: 'id = ?',
          whereArgs: [id],
        );
      }

      debugPrint("✅ Sync (Notes): Uploaded ${uploadedIds.length}");
    } catch (e) {
      debugPrint("❌ Sync (Notes) Failed: $e");
    }
  }

  // ==================== RESTORE FROM CLOUD ====================
  // Call this on login to download all data to local DB

  Future<void> restoreFromCloud(String userId) async {
    debugPrint("☁️ Restoring all data from cloud for user: $userId");

    try {
      // 1. Restore Transactions
      final txnSnapshot =
          await _firestore
              .collection('users')
              .doc(userId)
              .collection('transactions')
              .get();

      if (txnSnapshot.docs.isNotEmpty) {
        debugPrint("☁️ Found ${txnSnapshot.docs.length} transactions in cloud");
        for (var doc in txnSnapshot.docs) {
          final data = doc.data();
          data['synced'] = 1;
          data['userId'] = userId;
          await _localDb.insertTransaction(data);
        }
      }

      // 2. Restore Reminders
      final remSnapshot =
          await _firestore
              .collection('users')
              .doc(userId)
              .collection('reminders')
              .get();

      if (remSnapshot.docs.isNotEmpty) {
        debugPrint("☁️ Found ${remSnapshot.docs.length} reminders in cloud");
        for (var doc in remSnapshot.docs) {
          final data = doc.data();
          data['synced'] = 1;
          data['userId'] = userId;
          await _localDb.insertReminder(data);
        }
      }

      // 3. Restore Notes
      final noteSnapshot =
          await _firestore
              .collection('users')
              .doc(userId)
              .collection('notes')
              .get();

      if (noteSnapshot.docs.isNotEmpty) {
        debugPrint("☁️ Found ${noteSnapshot.docs.length} notes in cloud");
        for (var doc in noteSnapshot.docs) {
          final data = doc.data();
          data['synced'] = 1;
          data['userId'] = userId;
          await _localDb.insertNote(data);
        }
      }

      debugPrint("✅ Cloud restore complete!");
    } catch (e) {
      debugPrint("❌ Cloud restore failed: $e");
    }
  }

  // ==================== DELETE ALL FROM CLOUD ====================
  // Delete all user data from Firestore

  Future<void> deleteAllFromCloud(String userId) async {
    debugPrint("🗑️ Deleting all cloud data for user: $userId");

    try {
      // 1. Delete Transactions
      final txnSnapshot =
          await _firestore
              .collection('users')
              .doc(userId)
              .collection('transactions')
              .get();

      for (var doc in txnSnapshot.docs) {
        await doc.reference.delete();
      }
      debugPrint(
        "🗑️ Deleted ${txnSnapshot.docs.length} transactions from cloud",
      );

      // 2. Delete Reminders
      final remSnapshot =
          await _firestore
              .collection('users')
              .doc(userId)
              .collection('reminders')
              .get();

      for (var doc in remSnapshot.docs) {
        await doc.reference.delete();
      }
      debugPrint("🗑️ Deleted ${remSnapshot.docs.length} reminders from cloud");

      // 3. Delete Notes
      final noteSnapshot =
          await _firestore
              .collection('users')
              .doc(userId)
              .collection('notes')
              .get();

      for (var doc in noteSnapshot.docs) {
        await doc.reference.delete();
      }
      debugPrint("🗑️ Deleted ${noteSnapshot.docs.length} notes from cloud");

      // 4. Delete Messages (from root messages collection)
      final msgSnapshot =
          await _firestore
              .collection('messages')
              .where('userId', isEqualTo: userId)
              .get();

      for (var doc in msgSnapshot.docs) {
        await doc.reference.delete();
      }
      debugPrint("🗑️ Deleted ${msgSnapshot.docs.length} messages from cloud");

      debugPrint("✅ Cloud delete complete!");
    } catch (e) {
      debugPrint("❌ Cloud delete failed: $e");
    }
  }
}

import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import '../models/message.dart';
import 'local_db_service.dart';
import 'sync_service.dart';

class MessageService {
  // Singleton pattern
  static final MessageService _instance = MessageService._internal();
  factory MessageService() => _instance;
  MessageService._internal();

  final LocalDbService _localDb = LocalDbService();
  final SyncService _syncService = SyncService();
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final NotificationServiceProxy _notificationService =
      NotificationServiceProxy(); // Init proxy

  // Cleanup stuck messages
  Future<void> cleanupStuckMessages() async {
    await _localDb.cleanupStuckMessages();
  }

  // Stream controller to notify UI of changes (Local Mode)
  final _messageStreamController = StreamController<List<Message>>.broadcast();

  // Test Connection
  Future<void> testConnection() async {
    final userId = FirebaseAuth.instance.currentUser?.uid;
    if (userId != null) {
      debugPrint("🔍 Testing Sync...");
      try {
        await _syncService.syncNow(userId);
        _refreshLocalStream(userId);
      } catch (e) {
        debugPrint("⚠️ Sync failed ($e), checking Firestore connection...");
      }
    }
  }

  // Send user message
  Future<bool> sendMessage(String text) async {
    debugPrint("📤 Sending message: \"$text\"");
    final userId = FirebaseAuth.instance.currentUser?.uid;
    if (userId == null) return false;

    // 1. Try Local First
    try {
      final message = Message(
        content: text,
        isUser: true,
        userId: userId,
        timestamp: DateTime.now(),
        synced: false,
      );

      await _localDb.insertMessage(message);
      _refreshLocalStream(userId);

      // Trigger background sync (debounced) - disabled per user request

      return true;
    } catch (e) {
      debugPrint("⚠️ Local DB failed: $e. Falling back to Firestore directly.");
      // 2. Fallback to Firestore Direct
      return _sendDirectToFirestore(text, userId, true);
    }
  }

  // Fallback: Send directly to Firestore
  Future<bool> _sendDirectToFirestore(
    String text,
    String userId,
    bool isUser,
  ) async {
    try {
      final message = Message(
        content: text,
        isUser: isUser,
        userId: userId,
        timestamp: DateTime.now(),
        synced: true, // It's cloud already
      );
      // Assuming 'messages' collection - check SyncService for actual path
      // SyncService uses 'users/$uid/messages'
      await _firestore.collection('messages').add(message.toMap());
      return true;
    } catch (e) {
      debugPrint("❌ Firestore Fallback failed: $e");
      return false;
    }
  }

  // Create typing indicator
  Future<dynamic> createTypingBotMessage() async {
    final userId = FirebaseAuth.instance.currentUser?.uid;
    if (userId == null) return null;

    try {
      final message = Message(
        content: '...',
        isUser: false,
        status: 'thinking',
        timestamp: DateTime.now(),
        userId: userId,
        synced: false,
      );

      final id = await _localDb.insertMessage(message);
      _refreshLocalStream(userId);
      return id; // Return local ID (int)
    } catch (e) {
      debugPrint("⚠️ Failed to create typing indicator: $e");
      return null;
    }
  }

  // Update bot message
  Future<bool> updateBotMessage(dynamic id, String text) async {
    final userId = FirebaseAuth.instance.currentUser?.uid;

    // Local Update
    if (id is int) {
      try {
        await _localDb.updateBotMessage(id, text, 'done');
        if (userId != null) _refreshLocalStream(userId);

        return true;
      } catch (e) {
        debugPrint(
          "⚠️ Local DB update failed: $e. Attempting to mark as error in place.",
        );
        // Try to at least mark the original message as error so it doesn't spin forever
        try {
          await _localDb.updateBotMessage(
            id,
            "Error generating response.",
            "error",
          );
        } catch (_) {}

        // Then send a new message as fallback
        if (userId != null) return _sendDirectToFirestore(text, userId, false);
        return false;
      }
    }
    // If id is null (fallback mode), just send new message
    else {
      if (userId != null) return _sendDirectToFirestore(text, userId, false);
      return false;
    }
  }

  // Send bot reply (Fallback method)
  Future<bool> sendBotReply(String text) async {
    final userId = FirebaseAuth.instance.currentUser?.uid;
    if (userId == null) return false;

    try {
      final message = Message(
        content: text,
        isUser: false,
        userId: userId,
        timestamp: DateTime.now(),
        synced: false,
      );
      await _localDb.insertMessage(message);
      _refreshLocalStream(userId);

      return true;
    } catch (e) {
      return _sendDirectToFirestore(text, userId, false);
    }
  }

  // Helper method for fallback bot response
  Future<String> getBotResponse(String userInput) async {
    await Future.delayed(const Duration(milliseconds: 500));
    return "Bot: I received your message: '$userInput'";
  }

  // 🔹 Stream messages: Union of Local Stream (if working) OR Firestore Stream (Fallback)
  Stream<List<Message>> getMessageStream() {
    final userId = FirebaseAuth.instance.currentUser?.uid;
    if (userId == null) return const Stream.empty();

    _refreshLocalStream(userId).catchError((e) {
      debugPrint(
        "⚠️ Stream Fallback: Switching to Firestore stream due to: $e",
      );

      _firestore
          .collection('messages')
          .where('userId', isEqualTo: userId)
          .orderBy('timestamp', descending: true)
          .snapshots()
          .listen((snapshot) {
            final messages =
                snapshot.docs.map((d) => Message.fromMap(d.data())).toList();
            _messageStreamController.add(messages);
          });
    });

    return _messageStreamController.stream;
  }

  Future<void> _refreshLocalStream(String userId) async {
    final messages = await _localDb.getMessages(userId);
    _messageStreamController.add(messages);
  }

  // 🔹 Get recent messages
  Future<List<Message>> getRecentMessages({int limit = 8}) async {
    final userId = FirebaseAuth.instance.currentUser?.uid;
    if (userId == null) return [];

    try {
      return await _localDb.getRecentMessages(userId, limit: limit);
    } catch (e) {
      // Fallback to Firestore
      final snap =
          await _firestore
              .collection('users')
              .doc(userId)
              .collection('messages')
              .orderBy('timestamp', descending: true)
              .limit(limit)
              .get();
      return snap.docs
          .map((d) => Message.fromMap(d.data()))
          .toList()
          .reversed
          .toList();
    }
  }

  // Sync Debounce Timer
  Timer? _syncDebounceTimer;

  // Trigger Debounced Sync
  void triggerSync() {
    final userId = FirebaseAuth.instance.currentUser?.uid;
    if (userId == null) return;

    if (_syncDebounceTimer?.isActive ?? false) {
      _syncDebounceTimer!.cancel();
    }

    debugPrint("⏳ Sync: Debouncing...");
    _syncDebounceTimer = Timer(const Duration(seconds: 2), () {
      debugPrint("🚀 Sync: Triggering sync now.");
      syncNow();
    });
  }

  // Force Sync Now (also cancels debounce if running)
  Future<void> syncNow() async {
    final userId = FirebaseAuth.instance.currentUser?.uid;
    if (userId != null) {
      // Cancel pending debounce to avoid double run
      if (_syncDebounceTimer?.isActive ?? false) {
        _syncDebounceTimer!.cancel();
      }
      await _syncService.syncNow(userId);
      await _refreshLocalStream(userId);
    }
  }

  // Delete All Data (Local + Firestore)
  Future<void> deleteAllChatHistory() async {
    final userId = FirebaseAuth.instance.currentUser?.uid;
    if (userId == null) return;

    // 1. Clear Local DB (Messages, Ledger, Reminders, Notes)
    await _localDb.deleteAllDataForUser(userId);

    // 2. Clear Firestore (All collections: transactions, reminders, notes, messages)
    await _syncService.deleteAllFromCloud(userId);

    // 3. Immediately emit empty list to clear UI
    _messageStreamController.add([]);

    // 4. Also refresh from DB (should be empty now)
    await _refreshLocalStream(userId);

    debugPrint("✅ All data deleted from local + cloud!");
  }

  // ==================== AI CONTEXT INJECTION ====================

  /// Get context string to inject into AI request
  Future<String> getContextForAI() async {
    final userId = FirebaseAuth.instance.currentUser?.uid;
    if (userId == null) return '';

    // Inject Current Date & Time
    final now = DateTime.now();
    final weekDays = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    final dayName = weekDays[now.weekday - 1];
    final dateStr =
        "${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')} ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}";

    final timeContext =
        "Current Date: $dateStr ($dayName)\n(Use this to resolve relative time like 'today', 'yesterday', 'tomorrow')\n";

    final dbContext = await _localDb.getContextForAI(userId);
    return "$timeContext\n$dbContext";
  }

  // ==================== COMMAND PROCESSOR ====================

  /// Parse and execute AI commands from response text
  /// Returns the cleaned reply text (without command tags)
  /// [userPrompt] is used to check if the user was ASKING a question vs COMMANDING actions
  Future<String> processAICommands(String aiReply, {String? userPrompt}) async {
    final userId = FirebaseAuth.instance.currentUser?.uid;
    if (userId == null) {
      debugPrint('❌ COMMAND PROCESSOR: No user logged in!');
      return aiReply;
    }

    // 🔍 DEBUG: Log raw AI response
    debugPrint('═══════════════════════════════════════════════════════');
    debugPrint('🔍 RAW AI RESPONSE:');
    debugPrint(aiReply);
    debugPrint('═══════════════════════════════════════════════════════');

    // HEURISTIC GUARDRAIL: Block commands if user is asking a question
    if (userPrompt != null) {
      final input = userPrompt.trim().toLowerCase();
      // Detect Questions
      final isQuestion =
          input.endsWith('?') ||
          input.startsWith('how') ||
          input.startsWith('what') ||
          input.startsWith('show') ||
          input.contains('?'); // Aggressive question check

      // Detect Explicit Commands (overrides question check)
      final isExplicitCommand =
          input.startsWith('buy') ||
          input.startsWith('sell') ||
          input.startsWith('add') ||
          input.startsWith('delete') ||
          input.startsWith('remove');

      if (isQuestion && !isExplicitCommand) {
        debugPrint('🛡️ COMMAND BLOCKED: User input detected as QUESTION.');
        debugPrint('💡 Input was: "$userPrompt"');
        debugPrint('💡 Preventing AI from executing writes during Q&A.');
        // Strip commands without executing
        return aiReply.replaceAll(RegExp(r'\[CMD:.*?\]'), '').trim();
      }

      // ═══════════════════════════════════════════════════════════════
      // 🔥 CLIENT-SIDE DELETE INTERCEPTOR
      // If user says delete/hata/remove + item name, execute DELETE directly
      // ═══════════════════════════════════════════════════════════════
      final deleteKeywords = [
        'delete',
        'hata',
        'remove',
        'nikal',
        'hataao',
        'delete karo',
        'hata do',
      ];
      final hasDeleteKeyword = deleteKeywords.any((kw) => input.contains(kw));

      // 🔥 IMPORTANT: Check if this is a NOTE or REMINDER delete first
      // If so, skip the generic transactions delete and let specific interceptors handle it
      final isNoteDelete = input.contains('note');
      final isReminderDelete =
          input.contains('reminder') || input.contains('yaad');

      if (hasDeleteKeyword && !isNoteDelete && !isReminderDelete) {
        debugPrint(
          '🔥 TRANSACTION DELETE INTERCEPTOR: User wants to delete transaction data',
        );
        // Extract item name (remove delete keywords and common words)
        String itemName = input;
        for (var kw in deleteKeywords) {
          itemName = itemName.replaceAll(kw, '');
        }
        // Remove common filler words
        final fillerWords = [
          'kar',
          'karo',
          'do',
          'de',
          'the',
          'all',
          'data',
          'details',
          'ki',
          'ka',
          'ke',
          'deta',
          'please',
          'plz',
        ];
        for (var filler in fillerWords) {
          itemName = itemName.replaceAll(RegExp('\\b$filler\\b'), '');
        }
        itemName = itemName.trim();

        if (itemName.isNotEmpty) {
          debugPrint('🔥 DELETING ITEM: "$itemName"');
          final db = await _localDb.database;
          final deleted = await db.delete(
            'transactions',
            where: 'userId = ? AND LOWER(itemName) = ?',
            whereArgs: [userId, itemName.toLowerCase()],
          );
          debugPrint(
            '✅ LOCAL DELETE: Deleted $deleted transactions for "$itemName"',
          );

          // 🔥 ALSO DELETE FROM FIRESTORE
          try {
            final snapshot =
                await _firestore
                    .collection('users')
                    .doc(userId)
                    .collection('transactions')
                    .get();
            for (var doc in snapshot.docs) {
              final data = doc.data();
              if ((data['itemName']?.toString().toLowerCase() ?? '') ==
                  itemName.toLowerCase()) {
                await doc.reference.delete();
                debugPrint('✅ FIRESTORE DELETE: Removed transaction ${doc.id}');
              }
            }
          } catch (e) {
            debugPrint('⚠️ Firestore delete failed: $e');
          }

          // Return AI's friendly response without executing its commands
          return aiReply.replaceAll(RegExp(r'\[CMD:.*?\]'), '').trim();
        }
      }

      // ═══════════════════════════════════════════════════════════════
      // 🔥 CLIENT-SIDE UPDATE INTERCEPTOR
      // If user says update/change/badal + price, execute UPDATE directly
      // ═══════════════════════════════════════════════════════════════
      final updateKeywords = ['update', 'change', 'badal', 'price', 'cost'];
      final hasUpdateKeyword = updateKeywords.any((kw) => input.contains(kw));

      if (hasUpdateKeyword) {
        debugPrint('🔥 UPDATE INTERCEPTOR: User wants to update something');
        // Try to extract price (look for numbers like 230k, 200000, etc.)
        final priceMatch = RegExp(r'(\d+)\s*k').firstMatch(input);
        final priceMatch2 = RegExp(r'(\d{4,})').firstMatch(input);

        int? newPrice;
        if (priceMatch != null) {
          newPrice = int.parse(priceMatch.group(1)!) * 1000;
        } else if (priceMatch2 != null) {
          newPrice = int.parse(priceMatch2.group(1)!);
        }

        if (newPrice != null) {
          // Try to extract item name
          String itemName = input;
          for (var kw in updateKeywords) {
            itemName = itemName.replaceAll(kw, '');
          }
          // Remove numbers and common fillers
          itemName = itemName
              .replaceAll(RegExp(r'\d+k?'), '')
              .replaceAll(RegExp(r'pkr'), '');
          final fillerWords = [
            'kar',
            'karo',
            'do',
            'de',
            'the',
            'ki',
            'ka',
            'ke',
            'se',
            'ko',
            'say',
            'to',
            'from',
          ];
          for (var filler in fillerWords) {
            itemName = itemName.replaceAll(RegExp('\\b$filler\\b'), '');
          }
          itemName = itemName.trim();

          if (itemName.isNotEmpty) {
            debugPrint('🔥 UPDATING ITEM: "$itemName" to price $newPrice');
            final db = await _localDb.database;
            final updated = await db.rawUpdate(
              'UPDATE transactions SET totalPrice = ?, pricePerUnit = ? WHERE userId = ? AND LOWER(itemName) = ?',
              [newPrice, newPrice, userId, itemName.toLowerCase()],
            );
            debugPrint(
              '✅ CLIENT-SIDE UPDATE: Updated $updated transactions for "$itemName" to $newPrice',
            );
            _syncService.syncNow(userId);
            return aiReply.replaceAll(RegExp(r'\[CMD:.*?\]'), '').trim();
          }
        }
      }

      // ═══════════════════════════════════════════════════════════════
      // 🔥 CLIENT-SIDE NOTES DELETE INTERCEPTOR
      // If user says delete note about X, find and delete the note
      // ═══════════════════════════════════════════════════════════════
      final isNoteOperation = input.contains('note');
      if (isNoteOperation && hasDeleteKeyword) {
        debugPrint('🔥 NOTE DELETE INTERCEPTOR: User wants to delete a note');
        // Extract what the note is about
        String noteKeyword = input;
        for (var kw in deleteKeywords) {
          noteKeyword = noteKeyword.replaceAll(kw, '');
        }
        noteKeyword = noteKeyword
            .replaceAll('note', '')
            .replaceAll('notes', '')
            .replaceAll('about', '');
        final fillerWords = [
          'kar',
          'karo',
          'do',
          'de',
          'the',
          'wala',
          'wali',
          'ki',
          'ka',
          'ke',
          'that',
          'this',
          'it',
          'last',
          'first',
          'wo',
          'ye',
          'yeh',
          'woh',
          's',
          'of',
          'for',
          'with',
          'my',
          'mera',
          'meri',
        ];
        for (var filler in fillerWords) {
          noteKeyword = noteKeyword.replaceAll(RegExp('\\b$filler\\b'), '');
        }
        noteKeyword = noteKeyword.trim();

        final db = await _localDb.database;

        // If no specific keyword, delete the MOST RECENT note
        if (noteKeyword.isEmpty) {
          debugPrint('🔥 No specific keyword - deleting MOST RECENT note');
          final notes = await db.query(
            'notes',
            where: 'userId = ?',
            whereArgs: [userId],
            orderBy: 'id DESC',
            limit: 1,
          );
          if (notes.isNotEmpty) {
            final noteId = notes.first['id'];
            final noteContent = notes.first['content']?.toString() ?? '';
            await db.delete('notes', where: 'id = ?', whereArgs: [noteId]);
            debugPrint('✅ LOCAL NOTE DELETE: Deleted note #$noteId');

            // Also delete from Firestore
            try {
              final snapshot =
                  await _firestore
                      .collection('users')
                      .doc(userId)
                      .collection('notes')
                      .get();
              for (var doc in snapshot.docs) {
                if (doc.data()['content']?.toString() == noteContent) {
                  await doc.reference.delete();
                  debugPrint('✅ FIRESTORE NOTE DELETE: Removed ${doc.id}');
                  break;
                }
              }
            } catch (e) {
              debugPrint('⚠️ Firestore note delete failed: $e');
            }
            return aiReply.replaceAll(RegExp(r'\[CMD:.*?\]'), '').trim();
          }
        }

        if (noteKeyword.isNotEmpty) {
          debugPrint('🔥 DELETING NOTE containing: "$noteKeyword"');
          final deleted = await db.delete(
            'notes',
            where: 'userId = ? AND LOWER(content) LIKE ?',
            whereArgs: [userId, '%${noteKeyword.toLowerCase()}%'],
          );
          debugPrint('✅ LOCAL NOTE DELETE: Deleted $deleted note(s)');

          // 🔥 ALSO DELETE FROM FIRESTORE
          try {
            final snapshot =
                await _firestore
                    .collection('users')
                    .doc(userId)
                    .collection('notes')
                    .get();
            for (var doc in snapshot.docs) {
              final data = doc.data();
              final content = data['content']?.toString().toLowerCase() ?? '';
              if (content.contains(noteKeyword.toLowerCase())) {
                await doc.reference.delete();
                debugPrint('✅ FIRESTORE NOTE DELETE: Removed note ${doc.id}');
              }
            }
          } catch (e) {
            debugPrint('⚠️ Firestore note delete failed: $e');
          }

          return aiReply.replaceAll(RegExp(r'\[CMD:.*?\]'), '').trim();
        }
      }

      // ═══════════════════════════════════════════════════════════════
      // 🔥 CLIENT-SIDE NOTES UPDATE INTERCEPTOR
      // If user says update/edit note X to Y, find and update the note
      // ═══════════════════════════════════════════════════════════════
      final noteUpdateKeywords = [
        'edit',
        'update',
        'change',
        'modify',
        'badal',
      ];
      final hasNoteUpdateKeyword = noteUpdateKeywords.any(
        (kw) => input.contains(kw),
      );
      if (isNoteOperation && hasNoteUpdateKeyword) {
        debugPrint('🔥 NOTE UPDATE INTERCEPTOR: User wants to update a note');

        // Try to find "to" pattern: "update note about bike to car purchased"
        if (input.contains(' to ')) {
          final parts = input.split(' to ');
          if (parts.length >= 2) {
            String oldPart = parts[0];
            String newContent = parts.sublist(1).join(' to ').trim();

            // Clean up old part to extract keyword
            for (var kw in noteUpdateKeywords) {
              oldPart = oldPart.replaceAll(kw, '');
            }
            oldPart = oldPart
                .replaceAll('note', '')
                .replaceAll('notes', '')
                .replaceAll('about', '');
            final fillerWords = [
              'kar',
              'karo',
              'do',
              'de',
              'the',
              'ki',
              'ka',
              'ke',
              'of',
              'for',
              'with',
              'my',
              'mera',
              'meri',
              'that',
              'this',
              'it',
              'last',
              'first',
              'wo',
              'ye',
              'yeh',
              'woh',
              's',
            ];
            for (var filler in fillerWords) {
              oldPart = oldPart.replaceAll(RegExp('\\b$filler\\b'), '');
            }
            oldPart = oldPart.trim();

            // LOGIC: If specific keyword found -> Update specific note
            // If NO keyword found (e.g. "update that note to..."), update MOST RECENT note

            if (oldPart.isEmpty) {
              debugPrint(
                '🔥 No specific keyword - UPDATING MOST RECENT NOTE to "$newContent"',
              );
              final db = await _localDb.database;
              final notes = await db.query(
                'notes',
                where: 'userId = ?',
                whereArgs: [userId],
                orderBy: 'id DESC',
                limit: 1,
              );
              if (notes.isNotEmpty) {
                final noteId = notes.first['id'];
                final oldContent = notes.first['content']?.toString() ?? '';

                await db.update(
                  'notes',
                  {
                    'content': newContent,
                    'updatedAt': DateTime.now().toIso8601String(),
                  },
                  where: 'id = ?',
                  whereArgs: [noteId],
                );
                debugPrint(
                  '✅ LOCAL NOTE UPDATE: Updated most recent note #$noteId',
                );

                // Firestore Update
                try {
                  final snapshot =
                      await _firestore
                          .collection('users')
                          .doc(userId)
                          .collection('notes')
                          .get();
                  for (var doc in snapshot.docs) {
                    if (doc.data()['content']?.toString() == oldContent) {
                      await doc.reference.update({
                        'content': newContent,
                        'updatedAt': DateTime.now().toIso8601String(),
                      });
                      debugPrint('✅ FIRESTORE NOTE UPDATE: Updated ${doc.id}');
                      break;
                    }
                  }
                } catch (e) {
                  debugPrint('⚠️ Firestore note update failed: $e');
                }
                return aiReply.replaceAll(RegExp(r'\[CMD:.*?\]'), '').trim();
              }
            } else if (newContent.isNotEmpty) {
              debugPrint('🔥 UPDATING NOTE: "$oldPart" → "$newContent"');
              final db = await _localDb.database;
              final updated = await db.rawUpdate(
                'UPDATE notes SET content = ?, updatedAt = ? WHERE userId = ? AND LOWER(content) LIKE ?',
                [
                  newContent,
                  DateTime.now().toIso8601String(),
                  userId,
                  '%${oldPart.toLowerCase()}%',
                ],
              );
              debugPrint('✅ LOCAL NOTE UPDATE: Updated $updated note(s)');

              // Also update in Firestore
              try {
                final snapshot =
                    await _firestore
                        .collection('users')
                        .doc(userId)
                        .collection('notes')
                        .get();
                for (var doc in snapshot.docs) {
                  final content =
                      doc.data()['content']?.toString().toLowerCase() ?? '';
                  if (content.contains(oldPart.toLowerCase())) {
                    await doc.reference.update({
                      'content': newContent,
                      'updatedAt': DateTime.now().toIso8601String(),
                    });
                    debugPrint('✅ FIRESTORE NOTE UPDATE: Updated ${doc.id}');
                    break;
                  }
                }
              } catch (e) {
                debugPrint('⚠️ Firestore note update failed: $e');
              }

              return aiReply.replaceAll(RegExp(r'\[CMD:.*?\]'), '').trim();
            }
          }
        }
      }

      // ═══════════════════════════════════════════════════════════════
      // 🔥 CLIENT-SIDE REMINDERS DELETE INTERCEPTOR
      // If user says delete reminder about X, find and delete it
      // ═══════════════════════════════════════════════════════════════
      final isReminderOperation =
          input.contains('reminder') || input.contains('yaad');
      if (isReminderOperation && hasDeleteKeyword) {
        debugPrint(
          '🔥 REMINDER DELETE INTERCEPTOR: User wants to delete a reminder',
        );
        String reminderKeyword = input;
        for (var kw in deleteKeywords) {
          reminderKeyword = reminderKeyword.replaceAll(kw, '');
        }
        reminderKeyword = reminderKeyword
            .replaceAll('reminder', '')
            .replaceAll('reminders', '')
            .replaceAll('yaad', '')
            .replaceAll('about', '');
        final fillerWords = [
          'kar',
          'karo',
          'do',
          'de',
          'the',
          'wala',
          'wali',
          'ki',
          'ka',
          'ke',
          'that',
          'this',
          'it',
          'last',
          'first',
          'wo',
          'ye',
          'yeh',
          'woh',
          's',
          'of',
          'for',
          'with',
          'my',
          'mera',
          'meri',
        ];
        for (var filler in fillerWords) {
          reminderKeyword = reminderKeyword.replaceAll(
            RegExp('\\b$filler\\b'),
            '',
          );
        }
        reminderKeyword = reminderKeyword.trim();

        final db = await _localDb.database;

        // If no specific keyword, delete the MOST RECENT reminder
        if (reminderKeyword.isEmpty) {
          debugPrint('🔥 No specific keyword - deleting MOST RECENT reminder');
          final reminders = await db.query(
            'reminders',
            where: 'userId = ?',
            whereArgs: [userId],
            orderBy: 'id DESC',
            limit: 1,
          );
          if (reminders.isNotEmpty) {
            final reminderId = reminders.first['id'];
            final reminderTitle = reminders.first['title']?.toString() ?? '';
            await db.delete(
              'reminders',
              where: 'id = ?',
              whereArgs: [reminderId],
            );
            debugPrint(
              '✅ LOCAL REMINDER DELETE: Deleted reminder #$reminderId',
            );

            // Also delete from Firestore
            try {
              final snapshot =
                  await _firestore
                      .collection('users')
                      .doc(userId)
                      .collection('reminders')
                      .get();
              for (var doc in snapshot.docs) {
                if (doc.data()['title']?.toString() == reminderTitle) {
                  await doc.reference.delete();
                  debugPrint('✅ FIRESTORE REMINDER DELETE: Removed ${doc.id}');
                  break;
                }
              }
            } catch (e) {
              debugPrint('⚠️ Firestore reminder delete failed: $e');
            }
            return aiReply.replaceAll(RegExp(r'\[CMD:.*?\]'), '').trim();
          }
        }

        if (reminderKeyword.isNotEmpty) {
          debugPrint('🔥 DELETING REMINDER containing: "$reminderKeyword"');
          final deleted = await db.delete(
            'reminders',
            where: 'userId = ? AND LOWER(title) LIKE ?',
            whereArgs: [userId, '%${reminderKeyword.toLowerCase()}%'],
          );
          debugPrint('✅ LOCAL REMINDER DELETE: Deleted $deleted reminder(s)');

          // 🔥 ALSO DELETE FROM FIRESTORE
          try {
            final snapshot =
                await _firestore
                    .collection('users')
                    .doc(userId)
                    .collection('reminders')
                    .get();
            for (var doc in snapshot.docs) {
              final data = doc.data();
              final title = data['title']?.toString().toLowerCase() ?? '';
              if (title.contains(reminderKeyword.toLowerCase())) {
                await doc.reference.delete();
                debugPrint(
                  '✅ FIRESTORE REMINDER DELETE: Removed reminder ${doc.id}',
                );
              }
            }
          } catch (e) {
            debugPrint('⚠️ Firestore reminder delete failed: $e');
          }

          return aiReply.replaceAll(RegExp(r'\[CMD:.*?\]'), '').trim();
        }
      }

      // ═══════════════════════════════════════════════════════════════
      // 🔥 CLIENT-SIDE REMINDERS UPDATE INTERCEPTOR
      // If user says update/edit reminder X to Y, find and update the reminder
      // ═══════════════════════════════════════════════════════════════
      final reminderUpdateKeywords = [
        'edit',
        'update',
        'change',
        'modify',
        'badal',
      ];
      final hasReminderUpdateKeyword = reminderUpdateKeywords.any(
        (kw) => input.contains(kw),
      );

      if (isReminderOperation && hasReminderUpdateKeyword) {
        debugPrint(
          '🔥 REMINDER UPDATE INTERCEPTOR: User wants to update a reminder',
        );

        // Try to find "to" pattern: "update reminder call mom to call dad"
        if (input.contains(' to ')) {
          final parts = input.split(' to ');
          if (parts.length >= 2) {
            String oldPart = parts[0];
            String newTitle = parts.sublist(1).join(' to ').trim();

            // Clean up old part to extract keyword
            for (var kw in reminderUpdateKeywords) {
              oldPart = oldPart.replaceAll(kw, '');
            }
            oldPart = oldPart
                .replaceAll('reminder', '')
                .replaceAll('reminders', '')
                .replaceAll('yaad', '')
                .replaceAll('about', '');
            final fillerWords = [
              'kar',
              'karo',
              'do',
              'de',
              'the',
              'ki',
              'ka',
              'ke',
              'of',
              'for',
              'with',
              'my',
              'mera',
              'meri',
              'that',
              'this',
              'it',
              'last',
              'first',
              'wo',
              'ye',
              'yeh',
              'woh',
              's',
            ];
            for (var filler in fillerWords) {
              oldPart = oldPart.replaceAll(RegExp('\\b$filler\\b'), '');
            }
            oldPart = oldPart.trim();

            if (oldPart.isEmpty) {
              debugPrint(
                '🔥 No specific keyword - UPDATING MOST RECENT REMINDER to "$newTitle"',
              );
              final db = await _localDb.database;
              final reminders = await db.query(
                'reminders',
                where: 'userId = ?',
                whereArgs: [userId],
                orderBy: 'id DESC',
                limit: 1,
              );
              if (reminders.isNotEmpty) {
                final reminderId = reminders.first['id'];
                final oldTitle = reminders.first['title']?.toString() ?? '';

                await db.update(
                  'reminders',
                  {'title': newTitle},
                  where: 'id = ?',
                  whereArgs: [reminderId],
                );
                debugPrint(
                  '✅ LOCAL REMINDER UPDATE: Updated most recent reminder #$reminderId',
                );

                // Firestore Update
                try {
                  final snapshot =
                      await _firestore
                          .collection('users')
                          .doc(userId)
                          .collection('reminders')
                          .get();
                  for (var doc in snapshot.docs) {
                    if (doc.data()['title']?.toString() == oldTitle) {
                      await doc.reference.update({'title': newTitle});
                      debugPrint(
                        '✅ FIRESTORE REMINDER UPDATE: Updated ${doc.id}',
                      );
                      break;
                    }
                  }
                } catch (e) {
                  debugPrint('⚠️ Firestore reminder update failed: $e');
                }
                return aiReply.replaceAll(RegExp(r'\[CMD:.*?\]'), '').trim();
              }
            } else if (newTitle.isNotEmpty) {
              debugPrint(
                '🔥 UPDATING REMINDER TITLE: "$oldPart" → "$newTitle"',
              );
              final db = await _localDb.database;
              final updated = await db.rawUpdate(
                'UPDATE reminders SET title = ? WHERE userId = ? AND LOWER(title) LIKE ?',
                [newTitle, userId, '%${oldPart.toLowerCase()}%'],
              );
              debugPrint(
                '✅ LOCAL REMINDER UPDATE: Updated $updated reminder(s)',
              );

              // Also update in Firestore
              try {
                final snapshot =
                    await _firestore
                        .collection('users')
                        .doc(userId)
                        .collection('reminders')
                        .get();
                for (var doc in snapshot.docs) {
                  final title =
                      doc.data()['title']?.toString().toLowerCase() ?? '';
                  if (title.contains(oldPart.toLowerCase())) {
                    await doc.reference.update({'title': newTitle});
                    debugPrint(
                      '✅ FIRESTORE REMINDER UPDATE: Updated ${doc.id}',
                    );
                    break;
                  }
                }
              } catch (e) {
                debugPrint('⚠️ Firestore reminder update failed: $e');
              }

              return aiReply.replaceAll(RegExp(r'\[CMD:.*?\]'), '').trim();
            }
          }
        }

        // ═══════════════════════════════════════════════════════════════
        // 🔥 REMINDER TIME UPDATE INTERCEPTOR
        // "update reminder call mom time set tomorrow at 6pm"
        // ═══════════════════════════════════════════════════════════════
        if (input.contains('time') || input.contains('set')) {
          debugPrint('🔥 REMINDER TIME UPDATE DETECTED');

          // Extract title (everything before "time" or "set")
          // rough heuristic: "update reminder [TITLE] time set [TIME]"
          String titlePart = input;
          for (var kw in reminderUpdateKeywords) {
            titlePart = titlePart.replaceAll(kw, '');
          }
          titlePart = titlePart
              .replaceAll('reminder', '')
              .replaceAll('reminders', '')
              .replaceAll('yaad', '')
              .replaceAll('about', '');

          final timeIndex = titlePart.indexOf('time');
          final setIndex = titlePart.indexOf('set');
          final splitIndex = (timeIndex != -1) ? timeIndex : setIndex;

          if (splitIndex != -1) {
            String reminderTitle = titlePart.substring(0, splitIndex);
            String timePart = titlePart.substring(
              splitIndex,
            ); // "time set tomorrow at 6pm"

            // Cleanup title
            final fillerWords = [
              'kar',
              'karo',
              'do',
              'de',
              'the',
              'ki',
              'ka',
              'ke',
              'of',
              'for',
              'with',
              'my',
              'mera',
              'meri',
            ];
            for (var filler in fillerWords) {
              reminderTitle = reminderTitle.replaceAll(
                RegExp('\\b$filler\\b'),
                '',
              );
            }
            reminderTitle = reminderTitle.trim();

            // Parse Time (Simple Heuristic for now)
            DateTime? newTime;
            final now = DateTime.now();

            // Check for "tomorrow" or "kal"
            if (timePart.contains('tomorrow') || timePart.contains('kal')) {
              newTime = DateTime(now.year, now.month, now.day + 1);
            }
            // Check for "today" or "aaj"
            else if (timePart.contains('today') || timePart.contains('aaj')) {
              newTime = DateTime(now.year, now.month, now.day);
            }
            // Default to next occurrence if no day specified?
            // For safety, let's default to 'tomorrow' if simple time update,
            // but user usually specifies day. If not found, maybe preserve existing day?
            // For now, default to tomorrow if input is ambiguous, or today if it's early.
            // Let's stick to requiring day keyword OR assumes today/tomorrow logic later.
            // If newTime is null, let's assume TODAY.
            newTime ??= DateTime(now.year, now.month, now.day);

            // Extract hour: "6pm", "6 pm", "18:00"
            // User might say "6 pm sy 5 pm" -> we want 5 pm (the destination)
            // Find ALL matches and take the LAST one.
            final hourRegex = RegExp(r'(\d{1,2})\s*(pm|am|:00)?');
            final matches = hourRegex.allMatches(timePart);

            if (matches.isNotEmpty) {
              final match =
                  matches
                      .last; // Take the LAST time mentioned ("5 pm" in "6 to 5")
              int hour = int.parse(match.group(1)!);
              final suffix = match.group(2) ?? '';

              if (suffix.contains('pm') && hour < 12) hour += 12;
              if (suffix.contains('am') && hour == 12) hour = 0;

              // Combine date and hour
              newTime = DateTime(
                newTime.year,
                newTime.month,
                newTime.day,
                hour,
                0,
              );

              // If existing time passed, and user didn't specify day, maybe they meant tomorrow?
              // (Ignoring for now to keep it simple)

              if (reminderTitle.isNotEmpty) {
                final isoTime = newTime.toIso8601String();
                debugPrint(
                  '🔥 UPDATING REMINDER TIME: "$reminderTitle" → $isoTime',
                );

                final db = await _localDb.database;
                final updated = await db.rawUpdate(
                  'UPDATE reminders SET dueTime = ? WHERE userId = ? AND LOWER(title) LIKE ?',
                  [isoTime, userId, '%${reminderTitle.toLowerCase()}%'],
                );
                debugPrint(
                  '✅ LOCAL REMINDER TIME UPDATE: Updated $updated reminder(s)',
                );

                // Firestore Update
                try {
                  final snapshot =
                      await _firestore
                          .collection('users')
                          .doc(userId)
                          .collection('reminders')
                          .get();
                  for (var doc in snapshot.docs) {
                    final t =
                        doc.data()['title']?.toString().toLowerCase() ?? '';
                    if (t.contains(reminderTitle.toLowerCase())) {
                      await doc.reference.update({'dueTime': isoTime});
                      debugPrint('✅ FIRESTORE REMINDER TIME UPDATE: ${doc.id}');
                      break;
                    }
                  }
                } catch (e) {
                  debugPrint('⚠️ Firestore time update failed: $e');
                }
                return aiReply.replaceAll(RegExp(r'\[CMD:.*?\]'), '').trim();
              }
            }
          }
        }
      }

      // ═══════════════════════════════════════════════════════════════
      // 🔥 CLIENT-SIDE REMINDERS COMPLETE INTERCEPTOR
      // If user says complete/done/mark done reminder about X
      // ═══════════════════════════════════════════════════════════════
      final completeKeywords = [
        'complete',
        'done',
        'hogaya',
        'ho gaya',
        'finished',
        'mark done',
      ];
      final hasCompleteKeyword = completeKeywords.any(
        (kw) => input.contains(kw),
      );
      if (isReminderOperation && hasCompleteKeyword) {
        debugPrint(
          '🔥 REMINDER COMPLETE INTERCEPTOR: User wants to mark reminder as done',
        );
        String reminderKeyword = input;
        for (var kw in completeKeywords) {
          reminderKeyword = reminderKeyword.replaceAll(kw, '');
        }
        reminderKeyword = reminderKeyword
            .replaceAll('reminder', '')
            .replaceAll('yaad', '')
            .replaceAll('about', '');
        final fillerWords = [
          'kar',
          'karo',
          'do',
          'de',
          'the',
          'wala',
          'wali',
          'ki',
          'ka',
          'ke',
          'mark',
          'as',
        ];
        for (var filler in fillerWords) {
          reminderKeyword = reminderKeyword.replaceAll(
            RegExp('\\b$filler\\b'),
            '',
          );
        }
        reminderKeyword = reminderKeyword.trim();

        if (reminderKeyword.isNotEmpty) {
          debugPrint('🔥 COMPLETING REMINDER containing: "$reminderKeyword"');
          final db = await _localDb.database;
          final updated = await db.rawUpdate(
            'UPDATE reminders SET isCompleted = 1 WHERE userId = ? AND LOWER(title) LIKE ?',
            [userId, '%${reminderKeyword.toLowerCase()}%'],
          );
          debugPrint(
            '✅ CLIENT-SIDE REMINDER COMPLETE: Marked $updated reminder(s) as done',
          );
          _syncService.syncNow(userId);
          return aiReply.replaceAll(RegExp(r'\[CMD:.*?\]'), '').trim();
        }
      }
    }

    // Check if response contains any CMD pattern
    if (!aiReply.contains('[CMD:')) {
      debugPrint('⚠️ NO COMMANDS FOUND in AI response!');
      debugPrint('💡 AI did NOT include any [CMD:...] tags');
      return aiReply;
    }

    // Regex to find all [CMD:ACTION|JSON] patterns
    final cmdRegex = RegExp(r'\[CMD:(\w+)\|(\{.*?\})\]');
    final matches = cmdRegex.allMatches(aiReply);

    debugPrint('📊 Found ${matches.length} command(s) in response');

    if (matches.isEmpty) {
      debugPrint(
        '⚠️ REGEX FAILED to match! Response has [CMD: but regex found nothing',
      );
      debugPrint('💡 Possible cause: Complex JSON breaking the pattern');
      return aiReply;
    }

    int successCount = 0;
    int failCount = 0;

    for (final match in matches) {
      final action = match.group(1);
      final jsonStr = match.group(2);

      debugPrint('───────────────────────────────────────────────────────');
      debugPrint('🎯 COMMAND: $action');
      debugPrint('📝 JSON STRING: $jsonStr');

      if (action == null || jsonStr == null) {
        debugPrint('❌ Skipping: action or json is null');
        failCount++;
        continue;
      }

      try {
        final data = _parseJson(jsonStr);
        data['userId'] = userId;

        debugPrint('✅ PARSED DATA: $data');

        switch (action) {
          // === TRANSACTION LEDGER (NEW - Primary) ===
          case 'BUY':
          case 'PURCHASE':
          case 'ADD':
            data['action'] = 'buy';
            await _handleTransaction(data, userId);
            break;
          case 'SELL':
          case 'SOLD':
          case 'REMOVE':
            data['action'] = 'sell';
            await _handleTransaction(data, userId);
            break;

          // === DELETE/UPDATE ITEMS ===
          case 'DELETE_ITEM':
            final itemName = data['itemName']?.toString() ?? '';
            if (itemName.isNotEmpty) {
              await _deleteItemFromLocalAndCloud(userId, itemName);
              successCount++;
            }
            break;

          case 'UPDATE_ITEM':
          case 'UPDATE_PRICE':
            final itemName = data['itemName']?.toString() ?? '';
            final newPrice = data['newPrice'];
            if (itemName.isNotEmpty && newPrice != null) {
              await _updateItemPrice(userId, itemName, newPrice);
              successCount++;
            }
            break;

          // === NOTES ===
          case 'ADD_NOTE':
            final content = data['content'] ?? '';
            if (content.toString().isNotEmpty) {
              await _localDb.insertNote({'userId': userId, 'content': content});
              debugPrint('✅ Note added: $content');

              // Sync to Firestore
              try {
                await _firestore
                    .collection('users')
                    .doc(userId)
                    .collection('notes')
                    .add({
                      'content': content,
                      'createdAt': DateTime.now().toIso8601String(),
                      'firestoreId': '',
                    });
              } catch (e) {
                debugPrint('⚠️ Firestore add note failed: $e');
              }
              successCount++;
            }
            break;

          case 'DELETE_NOTE':
            final keyword = data['keyword']?.toString() ?? '';
            if (keyword.isNotEmpty) {
              await _deleteNoteByKeyword(userId, keyword);
              successCount++;
            }
            break;

          case 'UPDATE_NOTE':
            final oldContent = data['oldContent']?.toString() ?? '';
            final newContent = data['newContent']?.toString() ?? '';
            if (oldContent.isNotEmpty && newContent.isNotEmpty) {
              await _updateNoteByKeyword(userId, oldContent, newContent);
              successCount++;
            }
            break;

          // === REMINDERS ===
          case 'ADD_REMINDER':
            final title = data['title'] ?? '';
            final dueTimeStr = data['dueTime'] ?? '';
            if (title.toString().isNotEmpty &&
                dueTimeStr.toString().isNotEmpty) {
              final dueTime = DateTime.parse(dueTimeStr);
              await _localDb.insertReminder({
                'userId': userId,
                'title': title,
                'dueTime': dueTime.toIso8601String(),
              });

              // Sync to Firestore
              try {
                await _firestore
                    .collection('users')
                    .doc(userId)
                    .collection('reminders')
                    .add({
                      'title': title,
                      'dueTime': dueTime.toIso8601String(),
                      'isCompleted': 0,
                      'createdAt': DateTime.now().toIso8601String(),
                    });
              } catch (e) {
                debugPrint('⚠️ Firestore add reminder failed: $e');
              }

              try {
                await _notificationService.scheduleReminder(
                  id: DateTime.now().millisecondsSinceEpoch % 100000,
                  title: 'Reminder: $title',
                  dueTime: dueTime,
                );
              } catch (e) {
                debugPrint('⚠️ Notification failed: $e');
              }
              debugPrint('✅ Reminder added: $title');
              successCount++;
            }
            break;

          case 'DELETE_REMINDER':
            final keyword = data['keyword']?.toString() ?? '';
            if (keyword.isNotEmpty) {
              await _deleteReminderByKeyword(userId, keyword);
              successCount++;
            }
            break;

          case 'UPDATE_REMINDER':
            final oldTitle = data['oldTitle']?.toString() ?? '';
            final newTitle = data['newTitle']?.toString() ?? '';
            if (oldTitle.isNotEmpty && newTitle.isNotEmpty) {
              await _updateReminderTitle(userId, oldTitle, newTitle);
              successCount++;
            }
            break;

          case 'UPDATE_REMINDER_TIME':
            final title = data['title']?.toString() ?? '';
            final newTimeSync = data['newTime']?.toString() ?? '';
            if (title.isNotEmpty && newTimeSync.isNotEmpty) {
              await _updateReminderTime(userId, title, newTimeSync);
              successCount++;
            }
            break;

          case 'COMPLETE_REMINDER':
            // existing logic if needed or reimplement
            final id =
                data['id']
                    as int?; // AI usually won't return ID unless we search first.
            // We generally prefer Update/Delete by keyword for AI.
            // Leaving this for legacy or if AI sends ID.
            if (id != null) {
              await _localDb.updateReminder(id, {'isCompleted': 1});
              debugPrint('✅ Reminder completed: $id');
              successCount++;
            }
            break;

          // === LEGACY INVENTORY (fallback) ===
          case 'ADD_INVENTORY':
            // Convert to transaction
            data['action'] = 'buy';
            data['itemName'] = data['name'] ?? 'Unknown';
            await _localDb.insertTransaction(data);
            break;
          case 'UPDATE_INVENTORY':
          case 'DELETE_INVENTORY':
            debugPrint('⚠️ Legacy inventory command - use BUY/SELL instead');
            break;
          default:
            debugPrint('❓ UNKNOWN COMMAND: $action');
            failCount++;
        }
        successCount++;
      } catch (e, stackTrace) {
        debugPrint('❌ COMMAND FAILED: $action');
        debugPrint('❌ ERROR: $e');
        debugPrint(
          '❌ STACK: ${stackTrace.toString().split('\n').take(3).join('\n')}',
        );
        failCount++;
      }
    }

    // 📊 Summary
    debugPrint('═══════════════════════════════════════════════════════');
    debugPrint('📊 COMMAND EXECUTION SUMMARY:');
    debugPrint('   ✅ Success: $successCount');
    debugPrint('   ❌ Failed: $failCount');
    debugPrint('═══════════════════════════════════════════════════════');

    // 🔄 Auto-sync after any successful commands
    if (successCount > 0) {
      debugPrint('🔄 Triggering auto-sync after commands...');
      _syncService.syncNow(userId); // Fire and forget
    }

    // Return reply without command tags
    return aiReply.replaceAll(cmdRegex, '').trim();
  }

  Map<String, dynamic> _parseJson(String jsonStr) {
    try {
      // 1. Try standard JSON decode first
      final result = jsonDecode(jsonStr) as Map<String, dynamic>;
      debugPrint('📋 JSON parsed successfully via jsonDecode');
      return result;
    } catch (e) {
      debugPrint('⚠️ jsonDecode failed: $e');
      debugPrint('💡 Trying manual parse fallback...');
      // 2. Fallback to manual parse if that fails (e.g. unquoted keys)
      return _manualParse(jsonStr);
    }
  }

  Map<String, dynamic> _manualParse(String jsonStr) {
    final Map<String, dynamic> result = {};
    try {
      final cleaned = jsonStr.replaceAll('{', '').replaceAll('}', '');
      final pairs = cleaned.split(',');
      for (final pair in pairs) {
        final colonIndex = pair.indexOf(':');
        if (colonIndex > 0) {
          final key = pair.substring(0, colonIndex).replaceAll('"', '').trim();
          var value = pair.substring(colonIndex + 1).replaceAll('"', '').trim();

          // Try to parse as number
          final numVal = num.tryParse(value);
          result[key] = numVal ?? value;
        }
      }
    } catch (e) {
      debugPrint('⚠️ Manual parse failed: $e');
    }
    return result;
  }

  // Helper to handle transactions with validation & deduplication
  Future<void> _handleTransaction(
    Map<String, dynamic> data,
    String userId,
  ) async {
    final qty = _parseToDouble(data['quantity']);
    final price = _parseToDouble(data['totalPrice']);
    final item = data['itemName'].toString().trim().toLowerCase();
    final action = data['action'].toString();

    // 1. Safety Check: Ignore Zero/Negative
    if (qty <= 0) {
      debugPrint('⚠️ Ignored Zero/Negative Quantity: $qty');
      return;
    }

    // 2. Deduplication Check: Look at recent transactions (last 10)
    final recentTx = await _localDb.getTransactions(userId, limit: 10);
    final isDuplicate = recentTx.any((tx) {
      final txItem = tx['itemName'].toString().toLowerCase();
      final txAction = tx['action'].toString();
      final txQty = (tx['quantity'] as num).toDouble();

      // Check content match
      if (txItem != item || txAction != action || txQty != qty) return false;

      // Check Time Window (2 minutes)
      final txDateStr = tx['createdAt'] as String?;
      if (txDateStr == null) return false;

      try {
        final txDate = DateTime.parse(txDateStr);
        final diff = DateTime.now().difference(txDate).inMinutes.abs();
        return diff < 2; // Block if created < 2 mins ago
      } catch (e) {
        return false;
      }
    });

    if (isDuplicate) {
      debugPrint(
        '🛡️ DUPLICATE BLOCKED: $action $qty $item (Created < 2 mins ago)',
      );
      return;
    }

    // 3. Save if valid
    data['createdAt'] = DateTime.now().toIso8601String();

    // 3. Save if valid
    data['quantity'] = qty;
    data['totalPrice'] = price;
    data['itemName'] = item; // Normalize name
    await _localDb.insertTransaction(data);
    debugPrint('✅ Transaction recorded: $action $item');
  }

  // Helper to ensure numeric values
  double _parseToDouble(dynamic value) {
    if (value == null) return 0.0;
    if (value is num) return value.toDouble();
    if (value is String) {
      // Remove non-numeric chars except dot
      final clean = value.replaceAll(RegExp(r'[^0-9.]'), '');
      return double.tryParse(clean) ?? 0.0;
    }
    return 0.0;
  }

  // ═══════════════════════════════════════════════════════════════
  // 🔥 AI COMMAND HELPER METHODS
  // ═══════════════════════════════════════════════════════════════

  Future<void> _deleteItemFromLocalAndCloud(
    String userId,
    String itemName,
  ) async {
    final db = await _localDb.database;
    final deleted = await db.delete(
      'transactions',
      where: 'userId = ? AND LOWER(itemName) = ?',
      whereArgs: [userId, itemName.toLowerCase()],
    );
    debugPrint('✅ LOCAL DELETE: Deleted $deleted transactions for "$itemName"');

    try {
      final snapshot =
          await _firestore
              .collection('users')
              .doc(userId)
              .collection('transactions')
              .get();
      for (var doc in snapshot.docs) {
        if ((doc.data()['itemName']?.toString().toLowerCase() ?? '') ==
            itemName.toLowerCase()) {
          await doc.reference.delete();
          debugPrint('✅ FIRESTORE DELETE: Removed transaction ${doc.id}');
        }
      }
    } catch (e) {
      debugPrint('⚠️ Firestore delete failed: $e');
    }
  }

  Future<void> _updateItemPrice(
    String userId,
    String itemName,
    dynamic newPrice,
  ) async {
    final db = await _localDb.database;
    final updated = await db.rawUpdate(
      'UPDATE transactions SET totalPrice = ?, pricePerUnit = ? WHERE userId = ? AND LOWER(itemName) = ?',
      [newPrice, newPrice, userId, itemName.toLowerCase()],
    );
    debugPrint('✅ LOCAL UPDATE: Updated $updated transactions for "$itemName"');

    try {
      final snapshot =
          await _firestore
              .collection('users')
              .doc(userId)
              .collection('transactions')
              .get();
      for (var doc in snapshot.docs) {
        if ((doc.data()['itemName']?.toString().toLowerCase() ?? '') ==
            itemName.toLowerCase()) {
          await doc.reference.update({
            'totalPrice': newPrice,
            'pricePerUnit': newPrice,
          });
          debugPrint('✅ FIRESTORE UPDATE: Updated transaction ${doc.id}');
        }
      }
    } catch (e) {
      debugPrint('⚠️ Firestore update failed: $e');
    }
  }

  Future<void> _deleteNoteByKeyword(String userId, String keyword) async {
    final db = await _localDb.database;
    final deleted = await db.delete(
      'notes',
      where: 'userId = ? AND LOWER(content) LIKE ?',
      whereArgs: [userId, '%${keyword.toLowerCase()}%'],
    );
    debugPrint('✅ LOCAL NOTE DELETE: Deleted $deleted note(s) for "$keyword"');

    try {
      final snapshot =
          await _firestore
              .collection('users')
              .doc(userId)
              .collection('notes')
              .get();
      for (var doc in snapshot.docs) {
        if ((doc.data()['content']?.toString().toLowerCase() ?? '').contains(
          keyword.toLowerCase(),
        )) {
          await doc.reference.delete();
          debugPrint('✅ FIRESTORE NOTE DELETE: ${doc.id}');
        }
      }
    } catch (e) {
      debugPrint('⚠️ Firestore note delete failed: $e');
    }
  }

  Future<void> _updateNoteByKeyword(
    String userId,
    String oldContent,
    String newContent,
  ) async {
    final db = await _localDb.database;
    final updated = await db.rawUpdate(
      'UPDATE notes SET content = ?, updatedAt = ? WHERE userId = ? AND LOWER(content) LIKE ?',
      [
        newContent,
        DateTime.now().toIso8601String(),
        userId,
        '%${oldContent.toLowerCase()}%',
      ],
    );
    debugPrint('✅ LOCAL NOTE UPDATE: Updated $updated note(s)');

    try {
      final snapshot =
          await _firestore
              .collection('users')
              .doc(userId)
              .collection('notes')
              .get();
      for (var doc in snapshot.docs) {
        if ((doc.data()['content']?.toString().toLowerCase() ?? '').contains(
          oldContent.toLowerCase(),
        )) {
          await doc.reference.update({
            'content': newContent,
            'updatedAt': DateTime.now().toIso8601String(),
          });
          debugPrint('✅ FIRESTORE NOTE UPDATE: ${doc.id}');
          break;
        }
      }
    } catch (e) {
      debugPrint('⚠️ Firestore note update failed: $e');
    }
  }

  Future<void> _deleteReminderByKeyword(String userId, String keyword) async {
    final db = await _localDb.database;
    final deleted = await db.delete(
      'reminders',
      where: 'userId = ? AND LOWER(title) LIKE ?',
      whereArgs: [userId, '%${keyword.toLowerCase()}%'],
    );
    debugPrint(
      '✅ LOCAL REMINDER DELETE: Deleted $deleted reminder(s) for "$keyword"',
    );

    try {
      final snapshot =
          await _firestore
              .collection('users')
              .doc(userId)
              .collection('reminders')
              .get();
      for (var doc in snapshot.docs) {
        if ((doc.data()['title']?.toString().toLowerCase() ?? '').contains(
          keyword.toLowerCase(),
        )) {
          await doc.reference.delete();
          debugPrint('✅ FIRESTORE REMINDER DELETE: ${doc.id}');
        }
      }
    } catch (e) {
      debugPrint('⚠️ Firestore reminder delete failed: $e');
    }
  }

  Future<void> _updateReminderTitle(
    String userId,
    String oldTitle,
    String newTitle,
  ) async {
    final db = await _localDb.database;
    final updated = await db.rawUpdate(
      'UPDATE reminders SET title = ? WHERE userId = ? AND LOWER(title) LIKE ?',
      [newTitle, userId, '%${oldTitle.toLowerCase()}%'],
    );
    debugPrint('✅ LOCAL REMINDER UPDATE: Updated $updated reminder(s)');

    try {
      final snapshot =
          await _firestore
              .collection('users')
              .doc(userId)
              .collection('reminders')
              .get();
      for (var doc in snapshot.docs) {
        if ((doc.data()['title']?.toString().toLowerCase() ?? '').contains(
          oldTitle.toLowerCase(),
        )) {
          await doc.reference.update({'title': newTitle});
          debugPrint('✅ FIRESTORE REMINDER UPDATE: ${doc.id}');
          break;
        }
      }
    } catch (e) {
      debugPrint('⚠️ Firestore reminder update failed: $e');
    }
  }

  Future<void> _updateReminderTime(
    String userId,
    String title,
    String newTimeIso,
  ) async {
    final db = await _localDb.database;
    final updated = await db.rawUpdate(
      'UPDATE reminders SET dueTime = ? WHERE userId = ? AND LOWER(title) LIKE ?',
      [newTimeIso, userId, '%${title.toLowerCase()}%'],
    );
    debugPrint('✅ LOCAL REMINDER TIME UPDATE: Updated $updated reminder(s)');

    try {
      final snapshot =
          await _firestore
              .collection('users')
              .doc(userId)
              .collection('reminders')
              .get();
      for (var doc in snapshot.docs) {
        if ((doc.data()['title']?.toString().toLowerCase() ?? '').contains(
          title.toLowerCase(),
        )) {
          await doc.reference.update({'dueTime': newTimeIso});
          debugPrint('✅ FIRESTORE REMINDER TIME UPDATE: ${doc.id}');
          break;
        }
      }
    } catch (e) {
      debugPrint('⚠️ Firestore reminder time update failed: $e');
    }
  }

  // Dispose resources
  void dispose() {
    _syncDebounceTimer?.cancel();
    _messageStreamController.close();
  }
}

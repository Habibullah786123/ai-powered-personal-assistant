import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import 'package:flutter/foundation.dart';
import '../models/message.dart';
import 'notification_service.dart';

/// Proxy class to avoid circular dependencies
class NotificationServiceProxy {
  final _service = NotificationService();

  Future<void> scheduleReminder({
    required int id,
    required String title,
    required DateTime dueTime,
  }) => _service.scheduleReminder(id: id, title: title, dueTime: dueTime);

  Future<void> cancelReminder(int id) => _service.cancelReminder(id);
}

class LocalDbService {
  static final LocalDbService _instance = LocalDbService._internal();
  static Database? _database;

  factory LocalDbService() => _instance;

  LocalDbService._internal();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB();
    return _database!;
  }

  Future<Database> _initDB() async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, 'chat.db');

    return await openDatabase(
      path,
      version: 5, // Upgraded to 5 to fix transactions.synced column
      onCreate: (db, version) async {
        // Messages table
        await db.execute('''
          CREATE TABLE messages (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            content TEXT,
            isUser INTEGER,
            role TEXT,
            timestamp INTEGER,
            synced INTEGER,
            firestoreId TEXT,
            userId TEXT,
            status TEXT
          )
        ''');

        // Inventory items (simplified - just tracks unique items)
        await db.execute('''
          CREATE TABLE inventory (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            quantity REAL DEFAULT 0,
            price REAL DEFAULT 0,
            type TEXT DEFAULT 'item',
            userId TEXT NOT NULL,
            synced INTEGER DEFAULT 0,
            createdAt TEXT,
            updatedAt TEXT
          )
        ''');

        // TRANSACTIONS LEDGER - records all buy/sell/add/remove actions
        await db.execute('''
          CREATE TABLE transactions (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            itemName TEXT NOT NULL,
            action TEXT NOT NULL,
            quantity REAL NOT NULL,
            pricePerUnit REAL DEFAULT 0,
            totalPrice REAL DEFAULT 0,
            notes TEXT,
            userId TEXT NOT NULL,
            synced INTEGER DEFAULT 0,
            firestoreId TEXT,
            createdAt TEXT NOT NULL
          )
        ''');

        // Reminders table
        await db.execute('''
          CREATE TABLE reminders (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            title TEXT NOT NULL,
            dueTime TEXT,
            isCompleted INTEGER DEFAULT 0,
            userId TEXT NOT NULL,
            synced INTEGER DEFAULT 0,
            createdAt TEXT
          )
        ''');

        // Notes table
        await db.execute('''
          CREATE TABLE notes (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            content TEXT NOT NULL,
            userId TEXT NOT NULL,
            synced INTEGER DEFAULT 0,
            createdAt TEXT,
            updatedAt TEXT
          )
        ''');
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute('''
            CREATE TABLE IF NOT EXISTS inventory (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              name TEXT NOT NULL,
              quantity REAL DEFAULT 0,
              price REAL DEFAULT 0,
              type TEXT DEFAULT 'item',
              userId TEXT NOT NULL,
              synced INTEGER DEFAULT 0,
              createdAt TEXT,
              updatedAt TEXT
            )
          ''');
          await db.execute('''
            CREATE TABLE IF NOT EXISTS reminders (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              title TEXT NOT NULL,
              dueTime TEXT,
              isCompleted INTEGER DEFAULT 0,
              userId TEXT NOT NULL,
              synced INTEGER DEFAULT 0,
              createdAt TEXT
            )
          ''');
          await db.execute('''
            CREATE TABLE IF NOT EXISTS notes (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              content TEXT NOT NULL,
              userId TEXT NOT NULL,
              synced INTEGER DEFAULT 0,
              createdAt TEXT,
              updatedAt TEXT
            )
          ''');
        }
        if (oldVersion < 3) {
          // Add transactions ledger table
          await db.execute('''
            CREATE TABLE IF NOT EXISTS transactions (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              itemName TEXT NOT NULL,
              action TEXT NOT NULL,
              quantity REAL NOT NULL,
              pricePerUnit REAL DEFAULT 0,
              totalPrice REAL DEFAULT 0,
              notes TEXT,
              userId TEXT NOT NULL,
              createdAt TEXT NOT NULL
            )
          ''');
        }
        if (oldVersion < 4) {
          // Add synced and firestoreId columns for sync support
          try {
            await db.execute(
              'ALTER TABLE transactions ADD COLUMN synced INTEGER DEFAULT 0',
            );
          } catch (e) {
            debugPrint('transactions.synced column may already exist: $e');
          }
          try {
            await db.execute(
              'ALTER TABLE transactions ADD COLUMN firestoreId TEXT',
            );
          } catch (e) {
            debugPrint('transactions.firestoreId column may already exist: $e');
          }
          try {
            await db.execute(
              'ALTER TABLE reminders ADD COLUMN firestoreId TEXT',
            );
          } catch (e) {
            debugPrint('reminders.firestoreId column may already exist: $e');
          }
          try {
            await db.execute('ALTER TABLE notes ADD COLUMN firestoreId TEXT');
          } catch (e) {
            debugPrint('notes.firestoreId column may already exist: $e');
          }
        }
        if (oldVersion < 5) {
          // Re-add synced column for transactions (fix for v4 bug)
          try {
            await db.execute(
              'ALTER TABLE transactions ADD COLUMN synced INTEGER DEFAULT 0',
            );
          } catch (e) {
            debugPrint('transactions.synced already exists (expected): $e');
          }
          try {
            await db.execute(
              'ALTER TABLE transactions ADD COLUMN firestoreId TEXT',
            );
          } catch (e) {
            debugPrint(
              'transactions.firestoreId already exists (expected): $e',
            );
          }
        }
      },
    );
  }

  // Insert a message
  Future<int> insertMessage(Message message) async {
    final db = await database;
    return await db.insert('messages', message.toSqlMap());
  }

  // Get messages for a user
  Future<List<Message>> getMessages(
    String userId, {
    int limit = 50,
    int offset = 0,
  }) async {
    final db = await database;
    final maps = await db.query(
      'messages',
      where: 'userId = ?',
      whereArgs: [userId],
      orderBy: 'timestamp DESC', // Newest first for reverse:true view
      // limit: limit, // Can implement paging if needed
      // offset: offset,
    );

    return maps.map((e) => Message.fromSqlMap(e)).toList();
  }

  // Get recent messages for AI context (newest first)
  Future<List<Message>> getRecentMessages(
    String userId, {
    int limit = 8,
  }) async {
    final db = await database;
    final maps = await db.query(
      'messages',
      where: 'userId = ? AND status != ? AND content != ?',
      whereArgs: [userId, 'thinking', '...'],
      orderBy: 'timestamp DESC',
      limit: limit,
    );

    // Return reversed (oldest -> newest) for the AI context window
    return maps.map((e) => Message.fromSqlMap(e)).toList().reversed.toList();
  }

  // Get pending messages to sync
  Future<List<Message>> getPendingMessages(String userId) async {
    final db = await database;
    final maps = await db.query(
      'messages',
      where: 'userId = ? AND synced = ? AND status != ?',
      whereArgs: [userId, 0, 'thinking'],
    );
    return maps.map((e) => Message.fromSqlMap(e)).toList();
  }

  // Update synced status
  Future<int> markAsSynced(int localId, String firestoreId) async {
    final db = await database;
    return await db.update(
      'messages',
      {'synced': 1, 'firestoreId': firestoreId},
      where: 'id = ?',
      whereArgs: [localId],
    );
  }

  // Update bot message content (for streaming or final update)
  Future<int> updateBotMessage(
    int localId,
    String content,
    String status,
  ) async {
    final db = await database;
    return await db.update(
      'messages',
      {'content': content, 'status': status},
      where: 'id = ?',
      whereArgs: [localId],
    );
  }

  // Upsert (Insert or Update if exists by firestoreId)
  Future<void> upsertMessage(Message message) async {
    final db = await database;

    // Check if exists by firestoreId
    // 1. Check if exists by local ID (if we recovered it from Firestore ID)
    if (message.localId != null) {
      final existingById = await db.query(
        'messages',
        where: 'id = ?',
        whereArgs: [message.localId],
      );
      if (existingById.isNotEmpty) {
        // Update existing record with server data
        await db.update(
          'messages',
          message.toSqlMap(),
          where: 'id = ?',
          whereArgs: [message.localId],
        );
        return;
      }
    }

    // 2. Check if exists by firestoreId (fallback)
    if (message.firestoreId != null) {
      final existing = await db.query(
        'messages',
        where: 'firestoreId = ?',
        whereArgs: [message.firestoreId],
      );

      if (existing.isNotEmpty) {
        // Update
        await db.update(
          'messages',
          message.toSqlMap(),
          where: 'firestoreId = ?',
          whereArgs: [message.firestoreId],
        );
        return;
      }
    }

    // Insert if not exists
    await db.insert('messages', message.toSqlMap());
  }

  // Delete all data (messages + inventory + reminders + notes) for specific user
  Future<void> clearAllMessages(String userId) async {
    final db = await database;
    await db.delete('messages', where: 'userId = ?', whereArgs: [userId]);
    await db.delete('inventory', where: 'userId = ?', whereArgs: [userId]);
    await db.delete('reminders', where: 'userId = ?', whereArgs: [userId]);
    await db.delete('notes', where: 'userId = ?', whereArgs: [userId]);
  }

  // Cleanup messages that were stuck in 'thinking' state (e.g. app crash)
  Future<void> cleanupStuckMessages() async {
    final db = await database;
    await db.update(
      'messages',
      {'content': 'Response interrupted.', 'status': 'error'},
      where: 'status = ?',
      whereArgs: ['thinking'],
    );
  }

  // ==================== INVENTORY CRUD ====================

  Future<int> insertInventoryItem(Map<String, dynamic> item) async {
    final db = await database;
    item['createdAt'] = DateTime.now().toIso8601String();
    item['updatedAt'] = DateTime.now().toIso8601String();
    return await db.insert('inventory', item);
  }

  Future<List<Map<String, dynamic>>> getInventory(String userId) async {
    final db = await database;
    return await db.query(
      'inventory',
      where: 'userId = ?',
      whereArgs: [userId],
      orderBy: 'updatedAt DESC',
    );
  }

  Future<int> updateInventoryItem(int id, Map<String, dynamic> updates) async {
    final db = await database;
    updates['updatedAt'] = DateTime.now().toIso8601String();
    return await db.update(
      'inventory',
      updates,
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<int> deleteInventoryItem(int id) async {
    final db = await database;
    return await db.delete('inventory', where: 'id = ?', whereArgs: [id]);
  }

  // ==================== REMINDERS CRUD ====================

  Future<int> insertReminder(Map<String, dynamic> reminder) async {
    final db = await database;
    reminder['createdAt'] = DateTime.now().toIso8601String();
    reminder['isCompleted'] = 0;
    final id = await db.insert('reminders', reminder);

    // Schedule notification if dueTime is set
    if (reminder['dueTime'] != null) {
      final dueTime = DateTime.tryParse(reminder['dueTime']);
      if (dueTime != null && dueTime.isAfter(DateTime.now())) {
        await _scheduleNotification(
          id,
          reminder['title'] ?? 'Reminder',
          dueTime,
        );
      }
    }
    return id;
  }

  Future<List<Map<String, dynamic>>> getReminders(String userId) async {
    final db = await database;
    return await db.query(
      'reminders',
      where: 'userId = ?',
      whereArgs: [userId],
      orderBy: 'dueTime ASC',
    );
  }

  Future<int> updateReminder(int id, Map<String, dynamic> updates) async {
    final db = await database;
    final result = await db.update(
      'reminders',
      updates,
      where: 'id = ?',
      whereArgs: [id],
    );

    // Re-schedule notification if dueTime changed
    if (updates['dueTime'] != null) {
      final dueTime = DateTime.tryParse(updates['dueTime']);
      if (dueTime != null && dueTime.isAfter(DateTime.now())) {
        await _scheduleNotification(
          id,
          updates['title'] ?? 'Reminder',
          dueTime,
        );
      }
    }

    // Cancel notification if completed
    if (updates['isCompleted'] == 1) {
      await _cancelNotification(id);
    }

    return result;
  }

  Future<int> deleteReminder(int id) async {
    final db = await database;
    await _cancelNotification(id);
    return await db.delete('reminders', where: 'id = ?', whereArgs: [id]);
  }

  // Helper to schedule notification
  Future<void> _scheduleNotification(
    int id,
    String title,
    DateTime dueTime,
  ) async {
    try {
      // Import dynamically to avoid circular dependency
      final notifService = _getNotificationService();
      await notifService.scheduleReminder(
        id: id,
        title: title,
        dueTime: dueTime,
      );
    } catch (e) {
      debugPrint('⚠️ Failed to schedule notification: $e');
    }
  }

  Future<void> _cancelNotification(int id) async {
    try {
      final notifService = _getNotificationService();
      await notifService.cancelReminder(id);
    } catch (e) {
      debugPrint('⚠️ Failed to cancel notification: $e');
    }
  }

  // Lazy getter for notification service
  dynamic _notificationService;
  dynamic _getNotificationService() {
    _notificationService ??= _createNotificationService();
    return _notificationService;
  }

  dynamic _createNotificationService() {
    // Late import to avoid issues
    return NotificationServiceProxy();
  }

  // ==================== NOTES CRUD ====================

  Future<int> insertNote(Map<String, dynamic> note) async {
    final db = await database;
    note['createdAt'] = DateTime.now().toIso8601String();
    note['updatedAt'] = DateTime.now().toIso8601String();
    return await db.insert('notes', note);
  }

  Future<List<Map<String, dynamic>>> getNotes(String userId) async {
    final db = await database;
    return await db.query(
      'notes',
      where: 'userId = ?',
      whereArgs: [userId],
      orderBy: 'updatedAt DESC',
    );
  }

  Future<int> updateNote(int id, Map<String, dynamic> updates) async {
    final db = await database;
    updates['updatedAt'] = DateTime.now().toIso8601String();
    return await db.update('notes', updates, where: 'id = ?', whereArgs: [id]);
  }

  Future<int> deleteNote(int id) async {
    final db = await database;
    return await db.delete('notes', where: 'id = ?', whereArgs: [id]);
  }

  /// Search notes by title or content (case-insensitive)
  Future<List<Map<String, dynamic>>> searchNotes(
    String userId,
    String query,
  ) async {
    final db = await database;
    final searchPattern = '%${query.toLowerCase()}%';
    return await db.rawQuery(
      '''
      SELECT * FROM notes 
      WHERE userId = ? 
        AND (LOWER(title) LIKE ? OR LOWER(content) LIKE ?)
      ORDER BY updatedAt DESC
      LIMIT 20
    ''',
      [userId, searchPattern, searchPattern],
    );
  }

  // ==================== TRANSACTIONS LEDGER ====================

  /// Add a transaction (buy, sell, add, remove)
  Future<int> insertTransaction(Map<String, dynamic> txn) async {
    final db = await database;
    txn['createdAt'] = DateTime.now().toIso8601String();
    return await db.insert('transactions', txn);
  }

  /// Get all transactions for a user
  Future<List<Map<String, dynamic>>> getTransactions(
    String userId, {
    int? limit,
    int? offset,
  }) async {
    final db = await database;
    return await db.query(
      'transactions',
      where: 'userId = ?',
      whereArgs: [userId],
      orderBy: 'createdAt DESC',
      limit: limit,
      offset: offset,
    );
  }

  /// Get transactions for a specific item
  Future<List<Map<String, dynamic>>> getItemTransactions(
    String userId,
    String itemName,
  ) async {
    final db = await database;
    return await db.query(
      'transactions',
      where: 'userId = ? AND LOWER(itemName) = LOWER(?)',
      whereArgs: [userId, itemName],
      orderBy: 'createdAt ASC',
    );
  }

  /// Calculate summary for an item from transaction ledger
  Future<Map<String, dynamic>> calculateItemSummary(
    String userId,
    String itemName,
  ) async {
    final txns = await getItemTransactions(userId, itemName);

    double totalBought = 0;
    double totalSold = 0;
    double totalCost = 0;
    double totalRevenue = 0;

    for (final txn in txns) {
      final action = (txn['action'] as String?)?.toLowerCase() ?? '';

      // Safely parse quantity - can be num or String
      final rawQty = txn['quantity'];
      double qty = 0;
      if (rawQty is num) {
        qty = rawQty.toDouble();
      } else if (rawQty is String) {
        qty = double.tryParse(rawQty) ?? 0;
      }

      // Safely parse totalPrice - can be num or String
      final rawPrice = txn['totalPrice'];
      double total = 0;
      if (rawPrice is num) {
        total = rawPrice.toDouble();
      } else if (rawPrice is String) {
        total = double.tryParse(rawPrice) ?? 0;
      }

      if (action == 'buy' || action == 'add' || action == 'purchase') {
        totalBought += qty;
        totalCost += total;
      } else if (action == 'sell' || action == 'remove' || action == 'sold') {
        totalSold += qty;
        totalRevenue += total;
      }
    }

    final remaining = totalBought - totalSold;
    final avgCost = totalBought > 0 ? totalCost / totalBought : 0;

    return {
      'itemName': itemName,
      'totalBought': totalBought,
      'totalSold': totalSold,
      'remaining': remaining,
      'totalCost': totalCost,
      'totalRevenue': totalRevenue,
      'profit': totalRevenue - (totalSold * avgCost),
      'avgCostPerUnit': avgCost,
    };
  }

  /// Get all unique item names from transactions
  Future<List<String>> getUniqueItems(String userId) async {
    final db = await database;
    final result = await db.rawQuery(
      'SELECT DISTINCT itemName FROM transactions WHERE userId = ?',
      [userId],
    );
    return result.map((r) => r['itemName'] as String).toList();
  }

  /// Get Monthly Financial Stats (Spent vs Earned)
  Future<Map<String, double>> getMonthlyStats(String userId) async {
    final now = DateTime.now();
    final startOfMonth = DateTime(now.year, now.month, 1);
    final endOfMonth = DateTime(now.year, now.month + 1, 0, 23, 59, 59);

    final db = await database;
    final txns = await db.query(
      'transactions',
      where: 'userId = ? AND createdAt BETWEEN ? AND ?',
      whereArgs: [
        userId,
        startOfMonth.toIso8601String(),
        endOfMonth.toIso8601String(),
      ],
    );

    double totalSpent = 0;
    double totalEarned = 0;

    for (final t in txns) {
      final action = (t['action'] as String?)?.toLowerCase() ?? '';
      final price = (t['totalPrice'] as num?)?.toDouble() ?? 0.0;

      if (action == 'buy' || action == 'add' || action == 'purchase') {
        totalSpent += price;
      } else if (action == 'sell' || action == 'remove' || action == 'sold') {
        totalEarned += price;
      }
    }

    return {
      'spent': totalSpent,
      'earned': totalEarned,
      'profit':
          totalEarned - totalSpent, // Simple cash flow profit (not margin)
    };
  }

  /// Delete a transaction
  Future<int> deleteTransaction(int id) async {
    final db = await database;
    return await db.delete('transactions', where: 'id = ?', whereArgs: [id]);
  }

  /// Update a transaction
  Future<int> updateTransaction(int id, Map<String, dynamic> data) async {
    final db = await database;
    data['synced'] = 0; // Mark as unsynced for re-upload
    return await db.update(
      'transactions',
      data,
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Search transactions by item name or action (case-insensitive)
  Future<List<Map<String, dynamic>>> searchTransactions(
    String userId,
    String query,
  ) async {
    final db = await database;
    final searchPattern = '%${query.toLowerCase()}%';
    return await db.rawQuery(
      '''
      SELECT * FROM transactions 
      WHERE userId = ? 
        AND (LOWER(itemName) LIKE ? OR LOWER(action) LIKE ?)
      ORDER BY createdAt DESC
      LIMIT 30
    ''',
      [userId, searchPattern, searchPattern],
    );
  }

  /// Get historical monthly stats for the last N months
  /// Returns a list of {month: 'Jan 2026', spent: X, earned: Y, profit: Z}
  Future<List<Map<String, dynamic>>> getHistoricalStats(
    String userId, {
    int months = 3,
  }) async {
    final db = await database;
    final results = <Map<String, dynamic>>[];
    final now = DateTime.now();

    for (int i = 0; i < months; i++) {
      final targetMonth = DateTime(now.year, now.month - i, 1);
      final startOfMonth = DateTime(targetMonth.year, targetMonth.month, 1);
      final endOfMonth = DateTime(
        targetMonth.year,
        targetMonth.month + 1,
        0,
        23,
        59,
        59,
      );

      final txns = await db.query(
        'transactions',
        where: 'userId = ? AND createdAt BETWEEN ? AND ?',
        whereArgs: [
          userId,
          startOfMonth.toIso8601String(),
          endOfMonth.toIso8601String(),
        ],
      );

      double totalSpent = 0;
      double totalEarned = 0;

      for (final t in txns) {
        final action = (t['action'] as String?)?.toLowerCase() ?? '';
        final price = (t['totalPrice'] as num?)?.toDouble() ?? 0.0;

        if (action == 'buy' || action == 'add' || action == 'purchase') {
          totalSpent += price;
        } else if (action == 'sell' || action == 'remove' || action == 'sold') {
          totalEarned += price;
        }
      }

      // Format month name
      final monthNames = [
        'Jan',
        'Feb',
        'Mar',
        'Apr',
        'May',
        'Jun',
        'Jul',
        'Aug',
        'Sep',
        'Oct',
        'Nov',
        'Dec',
      ];
      final monthLabel =
          '${monthNames[targetMonth.month - 1]} ${targetMonth.year}';

      results.add({
        'month': monthLabel,
        'spent': totalSpent,
        'earned': totalEarned,
        'profit': totalEarned - totalSpent,
      });
    }

    return results;
  }

  // ==================== RESET DATA ====================

  /// Delete ALL data for a user (Messages, Transactions, Reminders, Notes)
  Future<void> deleteAllDataForUser(String userId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('messages', where: 'userId = ?', whereArgs: [userId]);
      await txn.delete(
        'transactions',
        where: 'userId = ?',
        whereArgs: [userId],
      );
      await txn.delete('reminders', where: 'userId = ?', whereArgs: [userId]);
      await txn.delete('notes', where: 'userId = ?', whereArgs: [userId]);
      await txn.delete('inventory', where: 'userId = ?', whereArgs: [userId]);
    });
  }

  // ==================== AI CONTEXT FETCHER ====================

  /// Returns a concise string summary of user's data for AI context injection
  Future<String> getContextForAI(String userId) async {
    final db = await database;
    final StringBuffer ctx = StringBuffer();

    // Calculate FULL item summaries from transactions ledger (with costs!)
    final items = await getUniqueItems(userId);
    if (items.isNotEmpty) {
      ctx.writeln(
        '=== [INVENTORY & SPENDING BREAKDOWN] (Complete Financial Data) ===',
      );
      for (final itemName in items) {
        final summary = await calculateItemSummary(userId, itemName);
        final remaining = summary['remaining'] as double;
        final totalCost = summary['totalCost'] as double;
        final totalRevenue = summary['totalRevenue'] as double;
        final totalBought = summary['totalBought'] as double;
        final totalSold = summary['totalSold'] as double;
        final avgCost = summary['avgCostPerUnit'] as double;

        // Show all items with any activity (not just remaining)
        if (totalBought > 0 || totalSold > 0) {
          ctx.writeln(
            '- $itemName: Remaining ${remaining.toStringAsFixed(0)}, '
            'Bought ${totalBought.toStringAsFixed(0)} (Cost: ${totalCost.toStringAsFixed(0)} PKR), '
            'Sold ${totalSold.toStringAsFixed(0)} (Revenue: ${totalRevenue.toStringAsFixed(0)} PKR), '
            'Avg ${avgCost.toStringAsFixed(1)}/unit',
          );
        }
      }
      ctx.writeln('==========================================================');
    }

    // Active reminders
    final reminders = await db.query(
      'reminders',
      where: 'userId = ? AND isCompleted = 0',
      whereArgs: [userId],
      limit: 5,
    );
    if (reminders.isNotEmpty) {
      ctx.writeln('\n[ACTIVE REMINDERS]');
      for (final r in reminders) {
        ctx.writeln(
          '- ID:${r['id']} ${r['title']} (Due: ${r['dueTime'] ?? 'unset'})',
        );
      }
    }

    // Recent notes
    final notes = await db.query(
      'notes',
      where: 'userId = ?',
      whereArgs: [userId],
      limit: 5,
      orderBy: 'updatedAt DESC',
    );
    if (notes.isNotEmpty) {
      ctx.writeln('\n[USER NOTES] (May be outdated - verify with Inventory)');
      for (final n in notes) {
        final preview =
            (n['content'] as String).length > 50
                ? '${(n['content'] as String).substring(0, 50)}...'
                : n['content'];
        ctx.writeln('- ID:${n['id']} $preview');
      }
    }

    // Recent Transactions (for detailed spending queries)
    final recentTxns = await getTransactions(userId, limit: 15);
    if (recentTxns.isNotEmpty) {
      ctx.writeln('\n[RECENT TRANSACTIONS] (Latest 15)');
      for (final t in recentTxns) {
        final action = t['action'] as String? ?? 'unknown';
        final item = t['itemName'] as String? ?? 'unknown';
        final qty = (t['quantity'] as num?)?.toDouble() ?? 0;
        final price = (t['totalPrice'] as num?)?.toDouble() ?? 0;
        final date = t['createdAt'] as String? ?? '';
        final dateShort = date.length > 10 ? date.substring(0, 10) : date;

        ctx.writeln(
          '- $dateShort: ${action.toUpperCase()} $item x${qty.toStringAsFixed(0)} = ${price.toStringAsFixed(0)} PKR',
        );
      }
    }

    // Monthly Financial History (for comparison queries)
    final historicalStats = await getHistoricalStats(userId, months: 3);
    if (historicalStats.isNotEmpty) {
      ctx.writeln('\n[MONTHLY FINANCIAL HISTORY] (Use for comparisons)');
      for (final m in historicalStats) {
        ctx.writeln(
          '- ${m['month']}: Spent ${(m['spent'] as double).toStringAsFixed(0)}, '
          'Earned ${(m['earned'] as double).toStringAsFixed(0)}, '
          'Profit ${(m['profit'] as double).toStringAsFixed(0)}',
        );
      }
    }

    return ctx.toString();
  }
}

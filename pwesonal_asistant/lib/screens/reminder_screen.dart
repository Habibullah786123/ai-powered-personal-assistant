// lib/screens/reminder_screen.dart
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../services/local_db_service.dart';
import '../core/constants.dart';

class ReminderScreen extends StatefulWidget {
  const ReminderScreen({super.key});

  @override
  State<ReminderScreen> createState() => ReminderScreenState();
}

class ReminderScreenState extends State<ReminderScreen> {
  final LocalDbService _db = LocalDbService();
  List<Map<String, dynamic>> _reminders = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  void refresh() {
    _loadData();
  }

  Future<void> _loadData() async {
    final userId = FirebaseAuth.instance.currentUser?.uid;
    if (userId == null) return;
    final reminders = await _db.getReminders(userId);
    if (mounted) {
      setState(() {
        _reminders = reminders;
        _loading = false;
      });
    }
  }

  String _formatDueTime(String? isoDate) {
    if (isoDate == null || isoDate.isEmpty) return 'No time set';
    try {
      final dt = DateTime.parse(isoDate);
      final now = DateTime.now();
      final diff = dt.difference(now);

      if (diff.isNegative) {
        return 'Overdue: ${dt.day}/${dt.month} ${dt.hour}:${dt.minute.toString().padLeft(2, '0')}';
      } else if (diff.inDays == 0) {
        return 'Today ${dt.hour}:${dt.minute.toString().padLeft(2, '0')}';
      } else if (diff.inDays == 1) {
        return 'Tomorrow ${dt.hour}:${dt.minute.toString().padLeft(2, '0')}';
      } else {
        return '${dt.day}/${dt.month}/${dt.year} ${dt.hour}:${dt.minute.toString().padLeft(2, '0')}';
      }
    } catch (_) {
      return isoDate;
    }
  }

  Color _getStatusColor(Map<String, dynamic> r) {
    if (r['isCompleted'] == 1) return Colors.grey;
    if (r['dueTime'] == null) return AppColors.primary;
    try {
      final dt = DateTime.parse(r['dueTime']);
      if (dt.isBefore(DateTime.now())) return Colors.red;
      if (dt.difference(DateTime.now()).inHours < 24) return Colors.orange;
      return AppColors.primary;
    } catch (_) {
      return AppColors.primary;
    }
  }

  void _showAddEditDialog([Map<String, dynamic>? existing]) {
    final isEdit = existing != null;
    final titleCtrl = TextEditingController(text: existing?['title'] ?? '');
    DateTime? dueTime =
        existing?['dueTime'] != null
            ? DateTime.tryParse(existing!['dueTime'])
            : null;

    showDialog(
      context: context,
      builder:
          (ctx) => StatefulBuilder(
            builder:
                (ctx, setDialogState) => AlertDialog(
                  title: Text(isEdit ? 'Edit Reminder' : 'Add Reminder'),
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextField(
                        controller: titleCtrl,
                        decoration: const InputDecoration(labelText: 'Title'),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              dueTime == null
                                  ? 'No time set'
                                  : '${dueTime!.day}/${dueTime!.month} ${dueTime!.hour}:${dueTime!.minute.toString().padLeft(2, '0')}',
                            ),
                          ),
                          TextButton(
                            onPressed: () async {
                              final date = await showDatePicker(
                                context: ctx,
                                initialDate: dueTime ?? DateTime.now(),
                                firstDate: DateTime.now(),
                                lastDate: DateTime(2030),
                              );
                              if (date != null) {
                                final time = await showTimePicker(
                                  context: ctx,
                                  initialTime:
                                      dueTime != null
                                          ? TimeOfDay.fromDateTime(dueTime!)
                                          : TimeOfDay.now(),
                                );
                                if (time != null) {
                                  setDialogState(() {
                                    dueTime = DateTime(
                                      date.year,
                                      date.month,
                                      date.day,
                                      time.hour,
                                      time.minute,
                                    );
                                  });
                                }
                              }
                            },
                            child: const Text('Pick Time'),
                          ),
                        ],
                      ),
                    ],
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Cancel'),
                    ),
                    ElevatedButton(
                      onPressed: () async {
                        final userId = FirebaseAuth.instance.currentUser?.uid;
                        if (userId == null) return;

                        if (titleCtrl.text.trim().isEmpty) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Please enter a title'),
                            ),
                          );
                          return;
                        }
                        if (dueTime == null) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Please pick a time')),
                          );
                          return;
                        }

                        try {
                          final Map<String, dynamic> data = {
                            'title': titleCtrl.text.trim(),
                            'dueTime': dueTime!.toIso8601String(),
                            'userId': userId,
                          };

                          if (isEdit) {
                            await _db.updateReminder(existing['id'], data);
                          } else {
                            await _db.insertReminder(data);
                          }
                          if (ctx.mounted) Navigator.pop(ctx);
                          _loadData();
                        } catch (e) {
                          debugPrint('❌ Failed to save reminder: $e');
                          if (ctx.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('Failed to save: $e'),
                                backgroundColor: Colors.red,
                              ),
                            );
                          }
                        }
                      },
                      child: Text(isEdit ? 'Save' : 'Add'),
                    ),
                  ],
                ),
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Reminders'),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
      ),
      body:
          _loading
              ? const Center(child: CircularProgressIndicator())
              : _reminders.isEmpty
              ? const Center(child: Text('No reminders. Tap + to add.'))
              : ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: _reminders.length,
                itemBuilder: (ctx, i) {
                  final r = _reminders[i];
                  final isCompleted = r['isCompleted'] == 1;
                  final statusColor = _getStatusColor(r);

                  return Card(
                    child: ListTile(
                      onTap: () => _showAddEditDialog(r),
                      leading: Checkbox(
                        value: isCompleted,
                        activeColor: statusColor,
                        onChanged: (val) async {
                          await _db.updateReminder(r['id'], {
                            'isCompleted': val == true ? 1 : 0,
                          });
                          _loadData();
                        },
                      ),
                      title: Text(
                        r['title'] ?? 'Untitled',
                        style: TextStyle(
                          decoration:
                              isCompleted ? TextDecoration.lineThrough : null,
                          color: isCompleted ? Colors.grey : null,
                        ),
                      ),
                      subtitle: Text(
                        _formatDueTime(r['dueTime']),
                        style: TextStyle(
                          color: statusColor,
                          fontWeight:
                              statusColor == Colors.red
                                  ? FontWeight.bold
                                  : null,
                        ),
                      ),
                      trailing: IconButton(
                        icon: const Icon(Icons.delete, color: Colors.red),
                        onPressed: () async {
                          await _db.deleteReminder(r['id']);
                          _loadData();
                        },
                      ),
                    ),
                  );
                },
              ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _showAddEditDialog(),
        backgroundColor: AppColors.primary,
        child: const Icon(Icons.add, color: Colors.white),
      ),
    );
  }
}

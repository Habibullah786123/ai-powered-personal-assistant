// lib/screens/note_screen.dart
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../services/local_db_service.dart';
import '../core/constants.dart';

class NoteScreen extends StatefulWidget {
  const NoteScreen({super.key});

  @override
  State<NoteScreen> createState() => NoteScreenState();
}

class NoteScreenState extends State<NoteScreen> {
  final LocalDbService _db = LocalDbService();
  List<Map<String, dynamic>> _notes = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  /// Public method to refresh data from outside
  void refresh() {
    _loadData();
  }

  Future<void> _loadData() async {
    final userId = FirebaseAuth.instance.currentUser?.uid;
    if (userId == null) return;
    final notes = await _db.getNotes(userId);
    if (mounted) {
      setState(() {
        _notes = notes;
        _loading = false;
      });
    }
  }

  void _showAddDialog([Map<String, dynamic>? existing]) {
    final contentCtrl = TextEditingController(text: existing?['content'] ?? '');
    final isEdit = existing != null;

    showDialog(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: Text(isEdit ? 'Edit Note' : 'Add Note'),
            content: TextField(
              controller: contentCtrl,
              maxLines: 5,
              decoration: const InputDecoration(
                labelText: 'Content',
                border: OutlineInputBorder(),
              ),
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
                  if (isEdit) {
                    await _db.updateNote(existing['id'], {
                      'content': contentCtrl.text,
                    });
                  } else {
                    await _db.insertNote({
                      'content': contentCtrl.text,
                      'userId': userId,
                    });
                  }
                  Navigator.pop(ctx);
                  _loadData();
                },
                child: Text(isEdit ? 'Save' : 'Add'),
              ),
            ],
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notes'),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
      ),
      body:
          _loading
              ? const Center(child: CircularProgressIndicator())
              : _notes.isEmpty
              ? const Center(child: Text('No notes. Tap + to add.'))
              : ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: _notes.length,
                itemBuilder: (ctx, i) {
                  final note = _notes[i];
                  return Card(
                    child: ListTile(
                      onTap: () => _showAddDialog(note),
                      leading: const Icon(Icons.note, color: AppColors.primary),
                      title: Text(
                        note['content'] ?? '',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(note['updatedAt'] ?? ''),
                      trailing: IconButton(
                        icon: const Icon(Icons.delete, color: Colors.red),
                        onPressed: () async {
                          await _db.deleteNote(note['id']);
                          _loadData();
                        },
                      ),
                    ),
                  );
                },
              ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _showAddDialog(),
        backgroundColor: AppColors.primary,
        child: const Icon(Icons.add, color: Colors.white),
      ),
    );
  }
}

import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'sync_service.dart';

class AuthService {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final SyncService _syncService = SyncService();

  Stream<User?> get userChanges => _auth.userChanges();

  Future<User?> signUp(
    String email,
    String password, {
    String? name,
    String? phone,
  }) async {
    final res = await _auth.createUserWithEmailAndPassword(
      email: email,
      password: password,
    );

    // Store user profile in Firestore
    if (res.user != null) {
      await _firestore.collection('users').doc(res.user!.uid).set({
        'email': email,
        'name': name ?? '',
        'phone': phone ?? '',
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      // Update display name in Firebase Auth
      if (name != null && name.isNotEmpty) {
        await res.user!.updateDisplayName(name);
      }
    }

    return res.user;
  }

  Future<User?> signIn(String email, String password) async {
    final res = await _auth.signInWithEmailAndPassword(
      email: email,
      password: password,
    );

    // Restore all data from cloud on login
    if (res.user != null) {
      await _syncService.restoreFromCloud(res.user!.uid);
    }

    return res.user;
  }

  Future<void> signOut() async {
    await _auth.signOut();
  }

  // Get current user profile from Firestore
  Future<Map<String, dynamic>?> getUserProfile() async {
    final user = _auth.currentUser;
    if (user == null) return null;

    final doc = await _firestore.collection('users').doc(user.uid).get();
    return doc.data();
  }

  // Update user profile
  Future<void> updateProfile({String? name, String? phone}) async {
    final user = _auth.currentUser;
    if (user == null) return;

    final updates = <String, dynamic>{
      'updatedAt': FieldValue.serverTimestamp(),
    };

    if (name != null) {
      updates['name'] = name;
      await user.updateDisplayName(name);
    }
    if (phone != null) {
      updates['phone'] = phone;
    }

    await _firestore.collection('users').doc(user.uid).update(updates);
  }
}

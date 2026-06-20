// lib/screens/home_screen.dart
import 'package:flutter/material.dart';
import 'chat_screen.dart';
import 'data_screen.dart';
import 'reminder_screen.dart';
import 'note_screen.dart';
import '../core/constants.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _currentIndex = 0;

  // Keys to force refresh when tab changes
  final _dataScreenKey = GlobalKey<DataScreenState>();
  final _reminderScreenKey = GlobalKey<ReminderScreenState>();
  final _noteScreenKey = GlobalKey<NoteScreenState>();

  void _onTabChanged(int index) {
    setState(() => _currentIndex = index);

    // Refresh the target screen when switching to it
    switch (index) {
      case 1:
        _dataScreenKey.currentState?.refresh();
        break;
      case 2:
        _reminderScreenKey.currentState?.refresh();
        break;
      case 3:
        _noteScreenKey.currentState?.refresh();
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _currentIndex,
        children: [
          const ChatScreen(),
          DataScreen(key: _dataScreenKey),
          ReminderScreen(key: _reminderScreenKey),
          NoteScreen(key: _noteScreenKey),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          boxShadow: [
            BoxShadow(
              color: Colors.black.withAlpha(25),
              blurRadius: 10,
              offset: const Offset(0, -2),
            ),
          ],
        ),
        child: BottomNavigationBar(
          currentIndex: _currentIndex,
          onTap: _onTabChanged,
          type: BottomNavigationBarType.fixed,
          selectedItemColor: AppColors.primary,
          unselectedItemColor: Colors.grey,
          backgroundColor: Colors.white,
          elevation: 0,
          items: const [
            BottomNavigationBarItem(
              icon: Icon(Icons.chat_bubble_outline),
              activeIcon: Icon(Icons.chat_bubble),
              label: 'Chat',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.inventory_2_outlined),
              activeIcon: Icon(Icons.inventory_2),
              label: 'Data',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.alarm_outlined),
              activeIcon: Icon(Icons.alarm),
              label: 'Reminders',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.note_outlined),
              activeIcon: Icon(Icons.note),
              label: 'Notes',
            ),
          ],
        ),
      ),
    );
  }
}

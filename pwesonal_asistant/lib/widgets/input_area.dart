// lib/widgets/input_area.dart
import 'package:flutter/material.dart';
import '../core/constants.dart';
import '../services/voice_service.dart';

class InputArea extends StatefulWidget {
  final TextEditingController controller;
  final VoidCallback onSend;

  const InputArea({super.key, required this.controller, required this.onSend});

  @override
  State<InputArea> createState() => _InputAreaState();
}

class _InputAreaState extends State<InputArea> {
  final VoiceService _voice = VoiceService();
  bool _isListening = false;

  @override
  void initState() {
    super.initState();
    _voice.initialize();
  }

  void _toggleListening() async {
    if (_isListening) {
      await _voice.stopListening();
      setState(() => _isListening = false);
    } else {
      setState(() => _isListening = true);
      await _voice.startListening(
        onResult: (text) {
          widget.controller.text = text;
          widget.controller.selection = TextSelection.fromPosition(
            TextPosition(offset: text.length),
          );
        },
        onDone: () {
          setState(() => _isListening = false);
        },
      );
    }
  }

  // Handle send: stop mic + call parent onSend
  void _handleSend() async {
    // Stop listening if mic is on
    if (_isListening) {
      await _voice.stopListening();
      setState(() => _isListening = false);
    }

    // Check if there's text to send
    if (widget.controller.text.trim().isEmpty) return;

    // Call parent's onSend (it handles clearing)
    widget.onSend();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: Colors.grey.shade200)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 8,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: Row(
        children: [
          // Attachment Button

          // Message Input
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(25),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.05),
                    blurRadius: 4,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: TextField(
                controller: widget.controller,
                decoration: InputDecoration(
                  hintText:
                      _isListening ? 'Listening...' : 'Type your message...',
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 16,
                  ),
                  hintStyle: TextStyle(
                    color:
                        _isListening
                            ? AppColors.primary
                            : AppColors.textSecondary,
                  ),
                  suffixIcon: _buildMicButton(),
                ),
                maxLines: null,
                onSubmitted: (value) => _handleSend(),
              ),
            ),
          ),
          const SizedBox(width: 12),
          // Send Button
          Container(
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [AppColors.primary, AppColors.primaryDark],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.1),
                  blurRadius: 8,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: IconButton(
              icon: const Icon(Icons.send, color: Colors.white),
              onPressed: _handleSend,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMicButton() {
    return GestureDetector(
      onTap: _toggleListening,
      child: Container(
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: _isListening ? Colors.red : Colors.transparent,
          shape: BoxShape.circle,
        ),
        child: Icon(
          _isListening ? Icons.mic : Icons.mic_none,
          color: _isListening ? Colors.white : AppColors.textSecondary,
        ),
      ),
    );
  }
}

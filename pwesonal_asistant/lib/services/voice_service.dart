// lib/services/voice_service.dart
import 'package:flutter/foundation.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:flutter_tts/flutter_tts.dart';

class VoiceService {
  static final VoiceService _instance = VoiceService._internal();
  factory VoiceService() => _instance;
  VoiceService._internal();

  final SpeechToText _speech = SpeechToText();
  final FlutterTts _tts = FlutterTts();

  bool _isInitialized = false;
  bool _isListening = false;
  bool _isSpeaking = false;

  bool get isListening => _isListening;
  bool get isSpeaking => _isSpeaking;

  /// Initialize speech recognition
  Future<bool> initialize() async {
    if (_isInitialized) return true;

    try {
      _isInitialized = await _speech.initialize(
        onError: (error) => debugPrint('🎤 Speech error: $error'),
        onStatus: (status) => debugPrint('🎤 Speech status: $status'),
      );

      // Configure TTS
      await _tts.setLanguage('en-US');
      await _tts.setSpeechRate(0.5);
      await _tts.setVolume(1.0);
      await _tts.setPitch(1.0);

      debugPrint('🎤 Voice service initialized: $_isInitialized');
      return _isInitialized;
    } catch (e) {
      debugPrint('🎤 Voice init failed: $e');
      return false;
    }
  }

  /// Start listening and return transcribed text via callback
  Future<void> startListening({
    required Function(String text) onResult,
    Function()? onDone,
  }) async {
    if (!_isInitialized) {
      final ready = await initialize();
      if (!ready) {
        debugPrint('🎤 Speech not available');
        return;
      }
    }

    if (_isListening) return;

    _isListening = true;
    debugPrint('🎤 Started listening...');

    await _speech.listen(
      onResult: (result) {
        debugPrint('🎤 Heard: ${result.recognizedWords}');
        onResult(result.recognizedWords);

        if (result.finalResult) {
          _isListening = false;
          onDone?.call();
        }
      },
      listenFor: const Duration(seconds: 30),
      pauseFor: const Duration(seconds: 3),
      listenOptions: SpeechListenOptions(partialResults: true),
      localeId: 'en_US',
    );
  }

  /// Stop listening
  Future<void> stopListening() async {
    if (_isListening) {
      await _speech.stop();
      _isListening = false;
      debugPrint('🎤 Stopped listening');
    }
  }

  /// Speak text aloud
  Future<void> speak(String text) async {
    if (text.isEmpty) return;

    // Clean text for TTS (remove markdown, commands, etc.)
    String cleanText =
        text
            .replaceAll(RegExp(r'\[CMD:.*?\]'), '')
            .replaceAll(RegExp(r'[*_`]'), '')
            .trim();

    if (cleanText.isEmpty) return;

    _isSpeaking = true;
    debugPrint(
      '🔊 Speaking: ${cleanText.substring(0, cleanText.length.clamp(0, 50))}...',
    );

    await _tts.speak(cleanText);

    _tts.setCompletionHandler(() {
      _isSpeaking = false;
      debugPrint('🔊 Done speaking');
    });
  }

  /// Stop speaking
  Future<void> stopSpeaking() async {
    if (_isSpeaking) {
      await _tts.stop();
      _isSpeaking = false;
    }
  }

  /// Check if speech recognition is available
  Future<bool> isAvailable() async {
    if (!_isInitialized) await initialize();
    return _isInitialized;
  }

  /// Get available locales for speech recognition
  Future<List<String>> getLocales() async {
    if (!_isInitialized) await initialize();
    final locales = await _speech.locales();
    return locales.map((l) => l.localeId).toList();
  }
}

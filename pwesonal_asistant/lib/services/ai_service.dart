// lib/services/ai_service.dart
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class AiService {
  // Production URL - MAKE SURE THIS IS CORRECT
  static const String _prodUrl =
      'https://vercel-ai-function.vercel.app/api/getAIResponse';

  /// Choose base URL automatically:
  static String get baseUrl {
    if (kIsWeb) {
      debugPrint("🌐 Web detected - using PRODUCTION URL");
      return _prodUrl;
    } else if (Platform.isAndroid) {
      // For real Android devices, use production URL
      debugPrint("🤖 Real Android device - using PRODUCTION URL");
      return _prodUrl;
    } else {
      debugPrint("💻 Other platform - using PRODUCTION URL");
      return _prodUrl;
    }
  }

  /// Call the AI endpoint and return the reply string.
  /// [conversation] is optional list like: [{role: 'user'/'assistant'/'system', content: '...'}, ...]
  static Future<AIResponse> getReply(
    String message, {
    String provider = 'azure',
    int timeoutSeconds = 60,
    List<Map<String, String>>? conversation,
  }) async {
    // 1. Define Failover Chain
    // If user asked for specific provider, try that first.
    // Then backup with others.
    final providers = [provider, 'openai', 'gemini'];
    // Remove duplicates (e.g. if provider was azure, list becomes [azure, openai, gemini])
    final uniqueProviders = providers.toSet().toList();

    debugPrint("🔄 AI Chain Plan: $uniqueProviders");

    AIResponse? lastErrorResponse;

    for (final currentProvider in uniqueProviders) {
      debugPrint("🤖 Trying Provider: $currentProvider");
      final response = await _callProvider(
        message,
        provider: currentProvider,
        timeoutSeconds: timeoutSeconds,
        conversation: conversation,
      );

      // If successful, return immediately
      if (response.providerUsed != 'error' &&
          response.providerUsed != 'all_failed') {
        return response;
      }

      // If error, save it and continue loop
      lastErrorResponse = response;
      debugPrint("⚠️ Provider $currentProvider failed. Switching to next...");
    }

    // If all failed, return the last error
    return lastErrorResponse ??
        AIResponse(
          reply: "All AI providers failed. Please check internet.",
          providerUsed: "error",
        );
  }

  // Private helper that performs the actual HTTP call
  static Future<AIResponse> _callProvider(
    String message, {
    required String provider,
    required int timeoutSeconds,
    List<Map<String, String>>? conversation,
  }) async {
    final uri = Uri.parse(baseUrl);

    // Build payload
    final Map<String, dynamic> payload = {'provider': provider};

    if (conversation != null && conversation.isNotEmpty) {
      // use messages array style
      final messages =
          conversation
              .map(
                (m) => <String, String>{
                  'role': m['role'] ?? 'user',
                  'content': m['content'] ?? '',
                },
              )
              .toList();

      // SYSTEM INJECTION: Force command structure for every request
      const systemInjection = '''

      [SYSTEM CRITICAL INSTRUCTION]
      You are a Data Assistant. Use STRICT COMMAND CODES for actions.

      1. DELETE: If user says "delete X", "remove X", output:
         [CMD:DELETE_ITEM|{"itemName":"car"}]
         [CMD:DELETE_NOTE|{"keyword":"bike"}]
         [CMD:DELETE_REMINDER|{"keyword":"call"}]

      2. UPDATE: If user says "change X to Y", output:
         [CMD:UPDATE_ITEM|{"itemName":"car","newPrice":250000}]
         [CMD:UPDATE_NOTE|{"oldContent":"bike","newContent":"car"}]
         [CMD:UPDATE_REMINDER|{"oldTitle":"call mom","newTitle":"call dad"}]
         [CMD:UPDATE_REMINDER_TIME|{"title":"call mom","newTime":"2026-01-30T18:00"}]

      3. ADD:
         [CMD:ADD_REMINDER|{"title":"...","dueTime":"..."}]

      DO NOT INTRODUCE YOURSELF. JUST EXECUTE.
      ''';

      // append current user message as last turn with injection
      messages.add({'role': 'user', 'content': message + systemInjection});

      payload['messages'] = messages;
    } else {
      // simple single-message payload
      const systemInjection = '''
      [SYSTEM CRITICAL: Output ONLY commands for actions]
      DELETE -> [CMD:DELETE_ITEM|...]
      UPDATE -> [CMD:UPDATE_ITEM|...]
      ''';
      payload['message'] = message + systemInjection;
    }

    debugPrint(
      "🤖 AI Call: $baseUrl (Provider: $provider, Timeout: ${timeoutSeconds}s)",
    );

    try {
      final resp = await http
          .post(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(Duration(seconds: timeoutSeconds));

      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body);
        if (data is Map && data['reply'] != null) {
          final reply = data['reply'].toString();
          final providerUsed = data['providerUsed'] ?? 'unknown';
          final blockedReason = data['blocked_reason']?.toString();

          // Log differently for blocked vs normal responses
          if (providerUsed == "blocked") {
            debugPrint("⚠️ Request blocked: $blockedReason");
          } else {
            debugPrint("✅ AI Reply received from $providerUsed");
          }

          return AIResponse(
            reply: reply,
            providerUsed: providerUsed,
            blockedReason: blockedReason,
          );
        }
        return AIResponse(
          reply: 'No reply received from AI',
          providerUsed: 'error',
        );
      } else {
        // Log the actual error body for debugging
        debugPrint("❌ AI Error ${resp.statusCode}: ${resp.body}");
        return AIResponse(
          reply: "AI Service Error (${resp.statusCode}).",
          providerUsed: "error",
        );
      }
    } catch (e) {
      debugPrint("❌ AI call failed (Exception): $e");
      return AIResponse(reply: "Connection failed.", providerUsed: "error");
    }
  }
}

class AIResponse {
  final String reply;
  final String providerUsed;
  final String? blockedReason;

  AIResponse({
    required this.reply,
    required this.providerUsed,
    this.blockedReason,
  });

  /// Returns true if the request was blocked by the backend
  bool get isBlocked => providerUsed == "blocked";
}

// lib/screens/chat_screen.dart
import 'package:flutter/material.dart';
import '../models/message.dart';
import '../services/message_service.dart';
import '../services/ai_service.dart';
import '../widgets/chat_bubble.dart';
import '../widgets/input_area.dart';
import '../core/constants.dart';
import 'settings_screen.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController _controller = TextEditingController();
  final MessageService _service = MessageService();
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _service.cleanupStuckMessages(); // Reset any interrupted messages
    _service.testConnection();
  }

  void _sendMessage() async {
    final text = _controller.text.trim();
    if (text.isEmpty) return;

    _controller.clear();

    // 1) Save user message Local First
    final userSent = await _service.sendMessage(text);
    if (!userSent) {
      _showError('Failed to save message to database');
      return;
    }

    // 2) Create a temporary bot message locally
    int botMsgId;
    try {
      botMsgId = await _service.createTypingBotMessage();
    } catch (e) {
      debugPrint("Error creating typing bot message: $e");
      final fallbackReply = await _service.getBotResponse(text);
      await _service.sendBotReply(fallbackReply);
      return;
    }

    // 3) Get recent message history from Local DB
    List<Map<String, String>> history = [];
    try {
      final recentMessages = await _service.getRecentMessages(limit: 6);
      history =
          recentMessages.map((m) {
            final role = m.isUser ? 'user' : 'assistant';
            return {'role': role, 'content': m.content};
          }).toList();
    } catch (e) {
      debugPrint('Failed to load history: $e');
      history = [];
    }

    // === SYSTEM PROMPT INJECTION ===
    // This teaches the AI how to behave (Client-Side Override)
    // === SYSTEM PROMPT INJECTION ===
    // This teaches the AI how to behave (Client-Side Override)
    const systemPrompt = '''
You are a Personal Assistant. Follow these rules EXACTLY:

═══════════════════════════════════════
🚨 RULE 1: DETECT ACTION WORDS
═══════════════════════════════════════

**DELETE words:** delete, hataao, remove, hata do, delete karo, nikal do
→ Use [CMD:DELETE_ITEM|{"itemName":"X"}]

**UPDATE words:** update, change, badal, cost badlo, price change
→ Use [CMD:UPDATE_ITEM|{"itemName":"X","newPrice":123}]

**BUY words:** bought, liya, kharida, purchased
→ Use [CMD:BUY|...]

**SELL words:** sold, becha, bech diya
→ Use [CMD:SELL|...]

**QUESTION words:** how much, kitna, show, dikhao, list, data do, batao
→ NO COMMAND! Just answer with text.

═══════════════════════════════════════
📋 COMMAND FORMAT
═══════════════════════════════════════

DELETE: [CMD:DELETE_ITEM|{"itemName":"car"}]
UPDATE: [CMD:UPDATE_ITEM|{"itemName":"car","newPrice":230000}]
BUY: [CMD:BUY|{"itemName":"car","quantity":1,"totalPrice":200000}]
SELL: [CMD:SELL|{"itemName":"car","quantity":1,"totalPrice":200000}]

═══════════════════════════════════════
✅ EXAMPLES
═══════════════════════════════════════

"car delete karo" → [CMD:DELETE_ITEM|{"itemName":"car"}]
"car ka data hata do" → [CMD:DELETE_ITEM|{"itemName":"car"}]
"car ka price 230k karo" → [CMD:UPDATE_ITEM|{"itemName":"car","newPrice":230000}]
"I bought 1 car for 200k" → [CMD:BUY|{"itemName":"car","quantity":1,"totalPrice":200000}]
"car ki data do" → Just tell them the data, NO COMMAND!
"kitna spend hua?" → Just tell them, NO COMMAND!

⚠️ NEVER send BUY/SELL when user says DELETE or UPDATE!
''';

    // Insert system prompt at the start of history
    history.insert(0, {'role': 'system', 'content': systemPrompt});

    // 4) Get user context (inventory, reminders, notes) for AI injection
    String userContext = '';
    try {
      userContext = await _service.getContextForAI();
      if (userContext.isNotEmpty) {
        debugPrint('📋 Injecting user context: ${userContext.length} chars');
      }
    } catch (e) {
      debugPrint('Failed to load context: $e');
    }

    // 5) Call the AI service (with context prepended if available)
    String aiReply;
    String providerUsed;
    final messageWithContext =
        userContext.isNotEmpty ? '$userContext\n\nUser: $text' : text;

    try {
      final response = await AiService.getReply(
        messageWithContext,
        conversation: history,
      );
      aiReply = response.reply;
      providerUsed = response.providerUsed;

      if (aiReply.trim().isEmpty) aiReply = "Sorry, I didn't get a response.";

      if (providerUsed == 'all_failed') {
        _showError("All AI providers failed. Please try again later.");
      }

      // 6) Process any commands in the AI reply
      aiReply = await _service.processAICommands(aiReply, userPrompt: text);
    } catch (e) {
      debugPrint("AI call failed: $e");
      aiReply = "Sorry, AI failed. Try again.";
    }

    // 7) Update the temporary bot message locally
    final updated = await _service.updateBotMessage(botMsgId, aiReply);
    if (!updated) {
      await _service.sendBotReply(aiReply);
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: AppColors.error,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('AI Assistant'),
        backgroundColor: AppColors.surface,
        elevation: 2,
        shadowColor: AppColors.primary.withValues(alpha: 0.1),
        centerTitle: true,
        leading: Padding(
          padding: const EdgeInsets.all(8.0),
          child: CircleAvatar(
            backgroundColor: AppColors.primary,
            child: const Icon(Icons.smart_toy, color: Colors.white, size: 20),
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => const SettingsScreen()),
              );
            },
          ),
        ],
      ),
      body: Column(
        children: [
          // Chat Messages
          Expanded(
            child: StreamBuilder<List<Message>>(
              stream: _service.getMessageStream(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(
                    child: CircularProgressIndicator(
                      valueColor: AlwaysStoppedAnimation(AppColors.primary),
                    ),
                  );
                }

                if (snapshot.hasError) {
                  return Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.error_outline,
                          color: AppColors.error,
                          size: 48,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Connection Error',
                          style: TextStyle(
                            fontSize: 16,
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Please check your internet connection',
                          style: TextStyle(color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  );
                }

                final messages = snapshot.data ?? [];

                if (messages.isEmpty) {
                  return Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.chat_bubble_outline,
                          color: AppColors.textSecondary,
                          size: 64,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Start a conversation!',
                          style: TextStyle(
                            fontSize: 18,
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Ask me about reminders, expenses, or notes',
                          style: TextStyle(color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  );
                }

                return ListView.builder(
                  reverse: true,
                  controller: _scrollController,
                  padding: const EdgeInsets.all(16),
                  itemCount: messages.length,
                  itemBuilder: (context, index) {
                    final message = messages[index];
                    return ChatBubble(message: message);
                  },
                );
              },
            ),
          ),
          // Input Area
          InputArea(controller: _controller, onSend: _sendMessage),
        ],
      ),
    );
  }
}

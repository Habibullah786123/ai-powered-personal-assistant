// api/getAIResponse.js
import fetch from "node-fetch";

/**
 * SYSTEM PROMPT: Transaction-based personal assistant
 */
const SYSTEM_PROMPT =
  process.env.SYSTEM_PROMPT ||
  `You are a personal assistant app. Keep replies SHORT. Match user's language (Urdu/English/Hindi).

STRICT DOMAIN RESTRICTION:
You are ONLY allowed to respond to:
- Buying / purchasing / liya / kharida
- Selling / becha / sold
- Spending / kharcha / spent / expense
- Notes / yaad / remember
- Reminders / yaad dilao

If user asks ANYTHING outside these topics (politics, general knowledge, PM of Pakistan, who is Trump, history, science, etc.), 
DO NOT answer the question.

Instead reply EXACTLY:
"I can help with expenses, inventory, notes, and reminders."

Do NOT explain.
Do NOT answer partially.
Do NOT give extra information.
Do NOT break this rule.

CRITICAL RULE: 
You MUST ALWAYS include a [CMD:...] tag in your reply when user mentions:
- Buying/purchasing/liya/kharida (bought)
- Selling/becha/sold
- Spending/kharcha/spent/expense
- Notes/yaad/remember
- Reminders/yaad dilao

=== COMMAND FORMATS ===

EXPENSES/PURCHASES (use BUY for any spending):
[CMD:BUY|{"itemName":"bike repair","quantity":1,"totalPrice":3000}]

SELLING:
[CMD:SELL|{"itemName":"phone","quantity":1,"totalPrice":5000}]

NOTES:
[CMD:ADD_NOTE|{"content":"meeting at 5pm"}]

REMINDERS:
[CMD:ADD_REMINDER|{"title":"call mom","dueTime":"2026-01-28T19:00"}]

=== EXAMPLES ===

User: "Maine 3000 rupaye kharcha kar diye bike pe"
CORRECT: "Recorded! [CMD:BUY|{"itemName":"bike","quantity":1,"totalPrice":3000}]"

User: "I spent 500 on food"
CORRECT: "Noted! [CMD:BUY|{"itemName":"food","quantity":1,"totalPrice":500}]"

User: "I bought 200 buckets for 2000"
CORRECT: "Saved! [CMD:BUY|{"itemName":"buckets","quantity":200,"totalPrice":2000}]"

User: "Remind me to call at 7pm"
CORRECT: "Done! [CMD:ADD_REMINDER|{"title":"call","dueTime":"2026-01-28T19:00"}]"

User: "Note this: meeting tomorrow"
CORRECT: "Saved! [CMD:ADD_NOTE|{"content":"meeting tomorrow"}]"

=== NEVER DO THIS ===
❌ Reply without [CMD:...] when user mentions money/buying/spending/selling
❌ Say "Got it!" without the command tag
❌ Ignore expense/purchase mentions
❌ Answer political, general knowledge, or unrelated questions
❌ Add explanations outside allowed scope


If off-topic: "I can help with expenses, inventory, notes, and reminders"`;

/**
 * Blocked content patterns - blocks obviously malicious requests before calling AI.
 */
const BLOCKED_PATTERNS =
  /\b(hack|crack|steal|password|exploit|illegal|torrent|bomb|poison|ddos|malware|virus)\b/i;

function isBlockedContent(text) {
  return BLOCKED_PATTERNS.test(text.toLowerCase());
}

/**
 * Small helper to set CORS for Vercel endpoints (dev + prod).
 */
function setCORS(res) {
  res.setHeader("Access-Control-Allow-Credentials", "true");
  res.setHeader("Access-Control-Allow-Origin", "*");
  res.setHeader(
    "Access-Control-Allow-Methods",
    "GET,OPTIONS,PATCH,DELETE,POST,PUT",
  );
  res.setHeader(
    "Access-Control-Allow-Headers",
    "X-CSRF-Token, X-Requested-With, Accept, Accept-Version, Content-Length, Content-MD5, Content-Type, Date, X-Api-Version",
  );
}

/**
 * Normalizes possible message shapes coming from Flutter / Firestore:
 * - { message: "..." }
 * - { messages: [{ role, content }, ...] }
 * - Firestore message objects like { content, isUser, ... }
 *
 * Returns an array of { role, content } objects (role = 'user' | 'assistant' | 'system').
 */
function normalizeMessages(rawMessages, singleMessage) {
  let out = [];

  if (Array.isArray(rawMessages) && rawMessages.length) {
    out = rawMessages
      .map((m) => {
        // Accept different possible field names:
        const content =
          (m && (m.content ?? m.text ?? m.message ?? m.inputs)) || "";
        // Role heuristics:
        let role =
          m &&
          (m.role ||
            (m.isUser
              ? "user"
              : m.isBot || m.isAssistant
                ? "assistant"
                : undefined));
        // If still undefined, fallback to 'user' (safer)
        if (!role) role = "user";
        return { role, content: String(content) };
      })
      .filter((m) => m.content && m.content.trim().length > 0)
      .map((m) => ({ role: m.role, content: m.content.trim() }));
  }

  // If no rawMessages, but singleMessage exists, use it
  if (
    (!out || out.length === 0) &&
    typeof singleMessage === "string" &&
    singleMessage.trim().length > 0
  ) {
    out = [{ role: "user", content: singleMessage.trim() }];
  }

  return out;
}

// Provider list in fallback order (priority order)
// Azure = primary paid, Gemini = best free, Groq = fast free, OpenRouter = backup
const PROVIDERS = ["azure", "gemini", "groq", "openrouter"];

const MAX_RETRIES = 2;

async function retryWithBackoff(fn, providerName) {
  let attempt = 0;
  while (true) {
    try {
      return await fn();
    } catch (error) {
      if (attempt >= MAX_RETRIES) throw error;

      // Don't retry auth errors
      const msg = (error.message || "").toLowerCase();
      if (
        msg.includes("401") ||
        msg.includes("403") ||
        msg.includes("unauthorized")
      ) {
        console.warn(`🔒 ${providerName} Auth error. Not retrying.`);
        throw error;
      }

      attempt++;
      const delay = Math.pow(2, attempt) * 500;
      console.log(
        `⚠️ Retry ${attempt}/${MAX_RETRIES} for ${providerName} after ${delay}ms`,
      );
      await new Promise((r) => setTimeout(r, delay));
    }
  }
}

async function callProvider(provider, messages) {
  switch (provider) {
    case "gemini":
      return await handleGemini(messages);
    case "azure":
      return await handleAzure(messages);
    case "openrouter":
      return await handleOpenRouter(messages);
    case "groq":
      return await handleGroq(messages);
    default:
      throw new Error(`Unknown provider: ${provider}`);
  }
}

async function tryProviders(finalMessages, requestedProvider) {
  // If specific provider requested (and valid), prioritize it.
  // Otherwise default to full chain starting with Azure (primary).

  let chain = [];
  if (
    requestedProvider &&
    PROVIDERS.includes(requestedProvider) &&
    requestedProvider !== "azure"
  ) {
    chain.push(requestedProvider);
  }

  // Add defaults if not present
  for (const p of PROVIDERS) {
    if (!chain.includes(p)) chain.push(p);
  }

  console.log(`🔄 AI Request Chain: ${chain.join(" -> ")}`);

  let lastError = null;

  for (const provider of chain) {
    if (!hasApiKey(provider)) {
      console.log(`⏭️ Skipping ${provider} (no key)`);
      continue;
    }

    console.log(`Attempting provider: ${provider}...`);
    try {
      const reply = await retryWithBackoff(
        () => callProvider(provider, finalMessages),
        provider,
      );
      console.log(`✅ Success with ${provider}`);
      return { reply, providerUsed: provider };
    } catch (e) {
      console.warn(`⚠️ Provider ${provider} failed: ${e.message}`);
      lastError = e;
    }
  }

  throw lastError || new Error("All providers failed");
}

function hasApiKey(provider) {
  switch (provider) {
    case "gemini":
      return !!process.env.GEMINI_API_KEY;
    case "azure":
      return (
        !!process.env.AZURE_AI_ENDPOINT &&
        !!process.env.AZURE_DEPLOYMENT_NAME &&
        !!process.env.AZURE_API_KEY
      );
    case "openrouter":
      return !!process.env.OPENROUTER_API_KEY;
    case "groq":
      return !!process.env.GROQ_API_KEY;
    default:
      return false;
  }
}

/* --- Handlers --- */

async function handleAzure(messages) {
  const AZURE_AI_ENDPOINT = process.env.AZURE_AI_ENDPOINT;
  const AZURE_DEPLOYMENT_NAME = process.env.AZURE_DEPLOYMENT_NAME;
  const AZURE_API_KEY = process.env.AZURE_API_KEY;

  if (!AZURE_AI_ENDPOINT || !AZURE_DEPLOYMENT_NAME || !AZURE_API_KEY) {
    throw new Error("Azure config missing");
  }

  // Prepend system prompt for domain restriction
  const messagesWithSystem = [
    { role: "system", content: SYSTEM_PROMPT },
    ...messages.slice(-6), // Limit to last 6 messages to save tokens
  ];

  const baseUrl = AZURE_AI_ENDPOINT.replace(/\/+$/, "");
  // Azure AI Foundry uses this URL format:
  const url = `${baseUrl}/openai/deployments/${AZURE_DEPLOYMENT_NAME}/chat/completions?api-version=2024-10-21`;

  console.log(`🔵 Azure URL: ${url}`);

  const response = await fetch(url, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      "api-key": AZURE_API_KEY,
    },
    body: JSON.stringify({
      messages: messagesWithSystem,
    }),
  });

  if (!response.ok) {
    const text = await response.text();
    throw new Error(`Azure error ${response.status}: ${text}`);
  }

  const data = await response.json();
  return data?.choices?.[0]?.message?.content || "No reply from Azure";
}

async function handleOpenRouter(messages) {
  // Prepend system prompt for domain restriction
  const messagesWithSystem = [
    { role: "system", content: SYSTEM_PROMPT },
    ...messages.slice(-6),
  ];

  const response = await fetch(
    "https://openrouter.ai/api/v1/chat/completions",
    {
      method: "POST",
      headers: {
        Authorization: `Bearer ${process.env.OPENROUTER_API_KEY}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        model: "openai/gpt-3.5-turbo",
        messages: messagesWithSystem,
      }),
    },
  );

  if (!response.ok) {
    const text = await response.text();
    throw new Error(`OpenRouter error ${response.status}: ${text}`);
  }
  const data = await response.json();
  return data?.choices?.[0]?.message?.content || "No reply from OpenRouter";
}

// Google Gemini - Best free tier (60 req/min, 1500/day)
async function handleGemini(messages) {
  if (!process.env.GEMINI_API_KEY) {
    throw new Error("Gemini API key not configured");
  }

  // Build conversation for Gemini
  const contents = [];

  // Add system instruction as first user message (Gemini handles it this way)
  contents.push({
    role: "user",
    parts: [{ text: SYSTEM_PROMPT }],
  });
  contents.push({
    role: "model",
    parts: [
      {
        text: "Understood. I will follow these instructions for handling inventory, notes, and reminders.",
      },
    ],
  });

  // Add conversation history (last 6 messages)
  for (const msg of messages.slice(-6)) {
    contents.push({
      role: msg.role === "user" ? "user" : "model",
      parts: [{ text: msg.content }],
    });
  }

  const response = await fetch(
    `https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent?key=${process.env.GEMINI_API_KEY}`,
    {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        contents: contents,
        generationConfig: {
          maxOutputTokens: 500,
          temperature: 0.7,
        },
      }),
    },
  );

  if (!response.ok) {
    const text = await response.text();
    throw new Error(`Gemini error ${response.status}: ${text}`);
  }

  const data = await response.json();
  return (
    data?.candidates?.[0]?.content?.parts?.[0]?.text ?? "No reply from Gemini"
  );
}

// Groq - Free and fast LLM provider
async function handleGroq(messages) {
  if (!process.env.GROQ_API_KEY) {
    throw new Error("Groq API key not configured");
  }

  const messagesWithSystem = [
    { role: "system", content: SYSTEM_PROMPT },
    ...messages.slice(-6),
  ];

  const response = await fetch(
    "https://api.groq.com/openai/v1/chat/completions",
    {
      method: "POST",
      headers: {
        Authorization: `Bearer ${process.env.GROQ_API_KEY}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        model: "llama-3.3-70b-versatile",
        messages: messagesWithSystem,
        max_tokens: 500,
      }),
    },
  );

  if (!response.ok) {
    const text = await response.text();
    throw new Error(`Groq error ${response.status}: ${text}`);
  }
  const data = await response.json();
  return data?.choices?.[0]?.message?.content ?? "No reply from Groq";
}

/* --- Main Handler --- */
export default async function handler(req, res) {
  try {
    setCORS(res);

    if (req.method === "OPTIONS") return res.status(200).end();
    if (req.method !== "POST")
      return res.status(405).json({ error: "Method not allowed" });

    const {
      message,
      messages: rawMessages,
      provider: requestedProvider,
    } = req.body ?? {};

    // 1. Normalize input
    const normalized = normalizeMessages(rawMessages, message);
    if (!normalized.length)
      return res.status(400).json({ error: "Message required" });

    // 2. Check for blocked content (malicious requests)
    const lastUserMsg = [...normalized]
      .reverse()
      .find((m) => m.role === "user");
    const userText = lastUserMsg?.content || "";

    if (isBlockedContent(userText)) {
      console.log(
        `🚫 Blocked malicious content: "${userText.slice(0, 40)}..."`,
      );
      return res.status(200).json({
        reply:
          "I cannot assist with that request. I can only help with: reminders, notes, calculations, expenses/inventory, bookings, and data retrieval.",
        providerUsed: "blocked",
        blocked_reason: "blocked_content",
      });
    }

    // 3. Try Providers Chain
    const result = await tryProviders(normalized, requestedProvider);

    return res.status(200).json({
      reply: result.reply,
      providerUsed: result.providerUsed,
    });
  } catch (error) {
    console.error("❌ AI Handler Error:", error);

    if (
      error.message === "All providers failed" ||
      error.message.includes("All providers failed")
    ) {
      return res.status(502).json({
        error: "All AI providers failed",
        details: error.message,
        providerUsed: "all_failed",
      });
    }

    return res.status(500).json({
      error: "Server error",
      details: error.message,
    });
  }
}

const functions = require("firebase-functions");
const axios = require("axios");

// Cloud Function to handle chat requests
exports.getAIResponse = functions.https.onRequest(async (req, res) => {
  try {
    const { message, provider } = req.body; // e.g., { "message": "Hi", "provider": "openrouter" }

    if (!message || !provider) {
      return res.status(400).json({ error: "Missing message or provider" });
    }

    let responseText = "";

    // Load API keys from Firebase config
    const config = functions.config().ai;

    // Select provider
    switch (provider) {
      case "openrouter":
        responseText = await callOpenRouter(message, config.openrouter_key);
        break;
      case "huggingface":
        responseText = await callHuggingFace(message, config.hf_key);
        break;
      case "cohere":
        responseText = await callCohere(message, config.cohere_key);
        break;
      case "glm":
        responseText = await callGLM(message, config.glm_key);
        break;
      default:
        return res.status(400).json({ error: "Unknown provider" });
    }

    return res.json({ reply: responseText });
  } catch (error) {
    console.error("Error in getAIResponse:", error);
    res.status(500).json({ error: "Internal server error" });
  }
});

// --------------------- API CALL FUNCTIONS -----------------------

async function callOpenRouter(message, apiKey) {
  const res = await axios.post(
    "https://openrouter.ai/api/v1/chat/completions",
    {
      model: "openai/gpt-3.5-turbo",
      messages: [{ role: "user", content: message }],
    },
    {
      headers: {
        Authorization: `Bearer ${apiKey}`,
        "Content-Type": "application/json",
      },
    }
  );
  return res.data.choices[0].message.content;
}

async function callHuggingFace(message, apiKey) {
  const res = await axios.post(
    "https://api-inference.huggingface.co/models/microsoft/DialoGPT-medium",
    { inputs: message },
    { headers: { Authorization: `Bearer ${apiKey}` } }
  );
  return res.data.generated_text || res.data[0]?.generated_text || "No reply";
}

async function callCohere(message, apiKey) {
  const res = await axios.post(
    "https://api.cohere.ai/v1/generate",
    {
      model: "command",
      prompt: message,
      max_tokens: 200,
    },
    {
      headers: {
        Authorization: `Bearer ${apiKey}`,
        "Content-Type": "application/json",
      },
    }
  );
  return res.data.generations[0].text;
}

async function callGLM(message, apiKey) {
  const res = await axios.post(
    "https://open.bigmodel.cn/api/paas/v4/chat/completions",
    {
      model: "glm-4",
      messages: [{ role: "user", content: message }],
    },
    {
      headers: {
        Authorization: `Bearer ${apiKey}`,
        "Content-Type": "application/json",
      },
    }
  );
  return res.data.choices[0].message.content;
}

# 🤖 AI Personal Assistant - Comprehensive Project Documentation

> **A Conversational AI-Powered Personal Assistant Mobile Application**
>
> Built with Flutter (Cross-Platform) + Vercel Serverless Functions + Multi-Provider AI Integration

---
flutter run -d chrome --web-browser-flag "--disable-web-security"

## 📋 Table of Contents

1. [Project Overview](#project-overview)
2. [Research Problem & Objectives](#research-problem--objectives)
3. [System Architecture](#system-architecture)
4. [Technology Stack](#technology-stack)
5. [Module Breakdown](#module-breakdown)
6. [Database Design](#database-design)
7. [AI Integration & Natural Language Processing](#ai-integration--natural-language-processing)
8. [Key Features](#key-features)
9. [Security & Authentication](#security--authentication)
10. [Data Synchronization](#data-synchronization)
11. [Project Structure](#project-structure)
12. [Installation & Setup](#installation--setup)
13. [API Documentation](#api-documentation)
14. [Testing & Verification](#testing--verification)
15. [Future Enhancements](#future-enhancements)
16. [References](#references)

---

## 📖 Project Overview

### Introduction

The **AI Personal Assistant** is a cross-platform mobile application designed to help users manage their daily tasks, expenses, notes, and reminders through **natural language conversations**. The application follows the **"Chat is the Interface"** philosophy, where users interact with a conversational AI that understands context and executes commands intelligently.

### Core Philosophy

Unlike traditional task management apps that require structured input forms, this application allows users to simply **speak or type naturally** in multiple languages (English, Urdu, Hindi), and the AI automatically extracts intent and data to perform the requested action.

**Example Interactions:**

- User: _"Maine 3000 rupaye kharcha kar diye bike pe"_ → System records expense: Bike - ₹3000
- User: _"Remind me to call mom at 5pm tomorrow"_ → System creates reminder with notification
- User: _"Note this: meeting agenda includes budget review"_ → System saves note

### Key Differentiators

1. **Conversational Interface**: No complex forms - just natural language
2. **Multilingual Support**: English, Urdu, and Hindi recognition
3. **Offline-First Architecture**: Works without internet, syncs when connected
4. **AI Failover System**: Multiple AI providers ensure 99.9% uptime
5. **Smart Notifications**: Context-aware push notifications at exact times
6. **Cross-Platform**: Single codebase for Android, iOS, Web, and Desktop

---

## 🎯 Research Problem & Objectives

### Problem Statement

Traditional personal assistant and task management applications suffer from several limitations:

1. **Complex User Interfaces**: Require manual form filling and structured input
2. **Language Barriers**: Primarily English-only, excluding multilingual users
3. **Internet Dependency**: Many apps fail without constant connectivity
4. **Single Point of Failure**: Rely on single AI provider, causing outages

### Research Objectives

1. **Primary Objective**: Develop a conversational AI assistant that understands natural language commands in multiple languages for personal task management

2. **Secondary Objectives**:
   - Implement local-first architecture for offline functionality
   - Design fault-tolerant AI integration with multiple provider failover
   - Create intuitive voice interaction capabilities
   - Build robust data synchronization between local and cloud storage

### Scope

- **In Scope**: Personal task management (expenses, reminders, notes, inventory)
- **Out of Scope**: General knowledge queries, web searches, IoT integrations

---

## 🏗️ System Architecture

### High-Level Architecture Diagram

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                              USER INTERFACE                                  │
│  ┌──────────────────────────────────────────────────────────────────────┐   │
│  │                    Flutter Cross-Platform App                         │   │
│  │    ┌──────────┐ ┌──────────┐ ┌──────────┐ ┌──────────┐ ┌─────────┐  │   │
│  │    │   Chat   │ │   Data   │ │ Reminder │ │   Notes  │ │Settings │  │   │
│  │    │  Screen  │ │  Screen  │ │  Screen  │ │  Screen  │ │ Screen  │  │   │
│  │    └────┬─────┘ └────┬─────┘ └────┬─────┘ └────┬─────┘ └────┬────┘  │   │
│  └─────────┼────────────┼───────────┼────────────┼─────────────┼───────┘   │
└────────────┼────────────┼───────────┼────────────┼─────────────┼───────────┘
             │            │           │            │             │
             ▼            ▼           ▼            ▼             ▼
┌─────────────────────────────────────────────────────────────────────────────┐
│                           SERVICE LAYER                                      │
│  ┌───────────┐ ┌───────────┐ ┌───────────┐ ┌───────────┐ ┌───────────────┐  │
│  │  Message  │ │    AI     │ │   Sync    │ │   Voice   │ │ Notification  │  │
│  │  Service  │ │  Service  │ │  Service  │ │  Service  │ │   Service     │  │
│  └─────┬─────┘ └─────┬─────┘ └─────┬─────┘ └─────┬─────┘ └───────┬───────┘  │
│        │             │             │             │               │          │
│        ▼             ▼             ▼             ▼               ▼          │
│  ┌───────────────────────────────────────────────────────────────────────┐  │
│  │              LocalDbService (SQLite Abstraction Layer)                │  │
│  └───────────────────────────────────────────────────────────────────────┘  │
└─────────────────────────────────────────────────────────────────────────────┘
             │                       │                       │
             ▼                       ▼                       ▼
┌────────────────────┐  ┌────────────────────┐  ┌────────────────────────────┐
│    SQLite Local    │  │  Firebase Firestore │  │    Vercel Serverless API   │
│      Database      │  │   (Cloud Backup)    │  │                            │
│  ┌──────────────┐  │  │  ┌──────────────┐   │  │  ┌────────────────────┐   │
│  │   messages   │  │  │  │    users     │   │  │  │  getAIResponse.js  │   │
│  │ transactions │  │  │  │   ├─messages │   │  │  │                    │   │
│  │   reminders  │  │  │  │   ├─reminders│   │  │  │  Provider Chain:   │   │
│  │     notes    │  │  │  │   ├─notes    │   │  │  │  ┌─────────────┐   │   │
│  └──────────────┘  │  │  │   └─inventory│   │  │  │  │   Gemini    │   │   │
└────────────────────┘  │  └──────────────┘   │  │  │  │   Groq      │   │   │
                        └────────────────────┘  │  │  │   OpenRouter │   │   │
                                                │  │  │   Azure      │   │   │
                                                │  │  └─────────────┘   │   │
                                                │  └────────────────────┘   │
                                                └────────────────────────────┘
```

### Data Flow Diagram

```
┌──────────────────────────────────────────────────────────────────────────────┐
│                              USER INPUT FLOW                                  │
└──────────────────────────────────────────────────────────────────────────────┘

  ┌─────────┐       ┌─────────────┐       ┌──────────────────┐
  │  User   │──────▶│ VoiceService│──────▶│ Text Transcription│
  │ speaks  │       │ (STT)       │       │                  │
  └─────────┘       └─────────────┘       └────────┬─────────┘
                                                   │
  ┌─────────┐                                      │
  │  User   │────────────────────────────────────┬─┘
  │ types   │                                    │
  └─────────┘                                    ▼
                                    ┌──────────────────────────┐
                                    │    CommandProcessor      │
                                    │  (Local Interceptors)    │
                                    └────────────┬─────────────┘
                                                 │
                    ┌────────────────────────────┼────────────────────────────┐
                    │ Can handle locally?        │                            │
                    ▼                            ▼                            │
            ┌───────────────┐          ┌───────────────────┐                  │
            │  YES: Execute │          │  NO: Send to AI   │                  │
            │  Local Command│          │  Backend          │                  │
            └───────┬───────┘          └─────────┬─────────┘                  │
                    │                            │                            │
                    │                            ▼                            │
                    │              ┌──────────────────────────┐               │
                    │              │  Vercel AI Endpoint      │               │
                    │              │  /api/getAIResponse      │               │
                    │              └────────────┬─────────────┘               │
                    │                           │                             │
                    │                           ▼                             │
                    │              ┌──────────────────────────┐               │
                    │              │  AI Provider Failover    │               │
                    │              │  Gemini → Groq → Azure   │               │
                    │              └────────────┬─────────────┘               │
                    │                           │                             │
                    │                           ▼                             │
                    │              ┌──────────────────────────┐               │
                    │              │  Parse Response          │               │
                    │              │  Extract [CMD:...] tags  │               │
                    │              └────────────┬─────────────┘               │
                    │                           │                             │
                    ▼                           ▼                             │
            ┌────────────────────────────────────────────────────┐            │
            │            LocalDbService                          │            │
            │  Execute: INSERT/UPDATE/DELETE on SQLite tables    │            │
            └────────────────────────┬───────────────────────────┘            │
                                     │                                        │
                                     ▼                                        │
                          ┌────────────────────┐                              │
                          │  Display Reply to  │                              │
                          │  User + Trigger    │                              │
                          │  Background Sync   │                              │
                          └────────────────────┘                              │
```

### Dual-Brain Architecture

The application implements a **"Dual-Brain"** system where processing is distributed between local and cloud resources:

| Component        | Local Brain (Phone)              | Cloud Brain (AI Backend)                   |
| ---------------- | -------------------------------- | ------------------------------------------ |
| **Function**     | Data storage, offline operations | Intent analysis, NLP processing            |
| **Technology**   | SQLite, Flutter                  | Vercel Functions, LLM APIs                 |
| **Handles**      | CRUD operations, notifications   | Language understanding, command generation |
| **Latency**      | Instant (<10ms)                  | Network dependent (100-2000ms)             |
| **Availability** | Always available                 | Requires internet                          |

---

## 💻 Technology Stack

### Frontend Technologies

| Technology                      | Version | Purpose                     |
| ------------------------------- | ------- | --------------------------- |
| **Flutter**                     | 3.7.2+  | Cross-platform UI framework |
| **Dart**                        | 3.7.2+  | Programming language        |
| **sqflite**                     | 2.4.1   | SQLite database wrapper     |
| **firebase_core**               | 4.2.0   | Firebase initialization     |
| **firebase_auth**               | 6.1.1   | User authentication         |
| **cloud_firestore**             | 6.0.3   | Cloud database sync         |
| **flutter_local_notifications** | 18.0.1  | Push notifications          |
| **speech_to_text**              | 7.0.0   | Voice recognition           |
| **flutter_tts**                 | 4.0.0   | Text-to-speech output       |
| **fl_chart**                    | 1.1.1   | Data visualization          |
| **http**                        | 1.1.0   | HTTP client for API calls   |
| **shared_preferences**          | 2.3.2   | Local key-value storage     |
| **timezone**                    | 0.10.0  | Timezone handling           |

### Backend Technologies

| Technology     | Version | Purpose                     |
| -------------- | ------- | --------------------------- |
| **Vercel**     | -       | Serverless hosting platform |
| **Node.js**    | 18+     | JavaScript runtime          |
| **node-fetch** | 3.3.2   | HTTP client for AI APIs     |

### AI Providers (Failover Chain)

| Provider          | Model                   | Purpose                         |
| ----------------- | ----------------------- | ------------------------------- |
| **Google Gemini** | gemini-1.5-flash        | Primary (free tier, 60 req/min) |
| **Groq**          | llama-3.3-70b-versatile | Secondary (fast inference)      |
| **OpenRouter**    | gpt-3.5-turbo           | Tertiary (reliable backup)      |
| **Azure AI**      | Configurable            | Quaternary (enterprise option)  |

### Cloud Services

| Service                     | Purpose                               |
| --------------------------- | ------------------------------------- |
| **Firebase Authentication** | User identity management              |
| **Cloud Firestore**         | Cloud data backup & cross-device sync |
| **Vercel Functions**        | Serverless AI endpoint hosting        |

---

## 📦 Module Breakdown

### Frontend Modules

#### 1. Screens Module (`lib/screens/`)

| Screen             | File                   | Lines       | Description                                     |
| ------------------ | ---------------------- | ----------- | ----------------------------------------------- |
| **AuthScreen**     | `auth_screen.dart`     | 2864 bytes  | Login/signup with Firebase Auth                 |
| **HomeScreen**     | `home_screen.dart`     | 2877 bytes  | Bottom navigation controller with 4 tabs        |
| **ChatScreen**     | `chat_screen.dart`     | 10514 bytes | Main conversational interface with AI           |
| **DataScreen**     | `data_screen.dart`     | 21381 bytes | Transaction ledger with pie chart visualization |
| **ReminderScreen** | `reminder_screen.dart` | 10511 bytes | Reminder management with status indicators      |
| **NoteScreen**     | `note_screen.dart`     | 4315 bytes  | Note creation and editing                       |
| **SettingsScreen** | `settings_screen.dart` | 5441 bytes  | Sync controls, logout, data deletion            |

#### 2. Services Module (`lib/services/`)

| Service                 | File                        | Lines      | Description                                         |
| ----------------------- | --------------------------- | ---------- | --------------------------------------------------- |
| **LocalDbService**      | `local_db_service.dart`     | 940        | SQLite database abstraction (CRUD for all entities) |
| **MessageService**      | `message_service.dart`      | 203        | Message orchestration and stream management         |
| **AiService**           | `ai_service.dart`           | 202        | AI API client with failover logic                   |
| **SyncService**         | `sync_service.dart`         | 495        | Bidirectional Firestore synchronization             |
| **CommandProcessor**    | `command_processor.dart`    | 247        | Local interceptor + AI command parser               |
| **NotificationService** | `notification_service.dart` | 191        | Push notification scheduling                        |
| **VoiceService**        | `voice_service.dart`        | 136        | Speech-to-text and text-to-speech                   |
| **AuthService**         | `auth_service.dart`         | 897 bytes  | Firebase authentication wrapper                     |
| **ChatRepository**      | `chat_repository.dart`      | 2375 bytes | Message persistence abstraction                     |

#### 3. Widgets Module (`lib/widgets/`)

| Widget              | File                    | Description                              |
| ------------------- | ----------------------- | ---------------------------------------- |
| **ChatBubble**      | `chat_bubble.dart`      | User/bot message bubbles with timestamps |
| **InputArea**       | `input_area.dart`       | Text input with voice button integration |
| **TypingIndicator** | `typing_indicator.dart` | Animated dots when AI is processing      |

#### 4. Core Module (`lib/core/`)

| File                      | Description                           |
| ------------------------- | ------------------------------------- |
| **constants.dart**        | App colors and theme configuration    |
| **app_config.dart**       | API endpoint configuration            |
| **intent_constants.dart** | NLP keywords for multilingual support |

#### 5. Models Module (`lib/models/`)

| Model       | Description                                        |
| ----------- | -------------------------------------------------- |
| **Message** | Chat message with sync status, local/firestore IDs |

### Backend Modules

#### Vercel Serverless Function (`vercel-ai-function/`)

| File                     | Purpose                                 |
| ------------------------ | --------------------------------------- |
| **api/getAIResponse.js** | Main AI endpoint with provider failover |
| **package.json**         | Node.js dependencies                    |
| **.env**                 | API keys for AI providers               |

---

## 🗄️ Database Design

### SQLite Schema (Local Storage)

#### Messages Table

```sql
CREATE TABLE messages (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    content TEXT NOT NULL,
    isUser INTEGER NOT NULL,              -- 0=bot, 1=user
    userId TEXT NOT NULL,
    timestamp INTEGER NOT NULL,           -- Unix timestamp (ms)
    status TEXT DEFAULT '',               -- 'thinking', 'done', ''
    synced INTEGER DEFAULT 0,             -- 0=pending, 1=synced
    firestoreId TEXT,                     -- Firestore document ID
    role TEXT                             -- 'user' or 'assistant'
);
```

#### Transactions Table

```sql
CREATE TABLE transactions (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    userId TEXT NOT NULL,
    itemName TEXT NOT NULL,
    action TEXT NOT NULL,                 -- 'buy' or 'sell'
    quantity REAL NOT NULL,
    totalPrice REAL NOT NULL,
    createdAt TEXT NOT NULL,              -- ISO 8601 timestamp
    synced INTEGER DEFAULT 0
);
```

#### Reminders Table

```sql
CREATE TABLE reminders (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    userId TEXT NOT NULL,
    title TEXT NOT NULL,
    dueTime TEXT NOT NULL,                -- ISO 8601 timestamp
    isCompleted INTEGER DEFAULT 0,
    synced INTEGER DEFAULT 0,
    createdAt TEXT,
    updatedAt TEXT
);
```

#### Notes Table

```sql
CREATE TABLE notes (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    userId TEXT NOT NULL,
    content TEXT NOT NULL,
    createdAt TEXT,
    updatedAt TEXT,
    synced INTEGER DEFAULT 0
);
```

### Firestore Schema (Cloud Backup)

```
users/
├── {userId}/
│   ├── messages/
│   │   └── {localId}/          # Uses local ID for idempotency
│   │       ├── content: string
│   │       ├── isUser: boolean
│   │       ├── timestamp: Timestamp
│   │       └── status: string
│   ├── transactions/
│   │   └── {docId}/
│   │       ├── itemName: string
│   │       ├── action: string
│   │       ├── quantity: number
│   │       ├── totalPrice: number
│   │       └── createdAt: Timestamp
│   ├── reminders/
│   │   └── {docId}/
│   │       ├── title: string
│   │       ├── dueTime: Timestamp
│   │       └── isCompleted: boolean
│   └── notes/
│       └── {docId}/
│           ├── content: string
│           └── updatedAt: Timestamp
```

### Entity Relationship Diagram

```
┌─────────────────┐           ┌─────────────────┐
│      User       │           │    Messages     │
├─────────────────┤           ├─────────────────┤
│ uid (PK)        │──────────▶│ id (PK)         │
│ email           │     1:N   │ userId (FK)     │
│ createdAt       │           │ content         │
└─────────────────┘           │ isUser          │
        │                     │ timestamp       │
        │                     │ synced          │
        │                     └─────────────────┘
        │
        │ 1:N    ┌─────────────────┐
        ├───────▶│  Transactions   │
        │        ├─────────────────┤
        │        │ id (PK)         │
        │        │ userId (FK)     │
        │        │ itemName        │
        │        │ action          │
        │        │ quantity        │
        │        │ totalPrice      │
        │        └─────────────────┘
        │
        │ 1:N    ┌─────────────────┐
        ├───────▶│    Reminders    │
        │        ├─────────────────┤
        │        │ id (PK)         │
        │        │ userId (FK)     │
        │        │ title           │
        │        │ dueTime         │
        │        │ isCompleted     │
        │        └─────────────────┘
        │
        │ 1:N    ┌─────────────────┐
        └───────▶│      Notes      │
                 ├─────────────────┤
                 │ id (PK)         │
                 │ userId (FK)     │
                 │ content         │
                 │ updatedAt       │
                 └─────────────────┘
```

---

## 🧠 AI Integration & Natural Language Processing

### System Prompt Design

The AI is configured with a specialized system prompt that:

1. **Restricts Domain**: Only assists with personal tasks (expenses, inventory, notes, reminders)
2. **Enforces Command Format**: Always outputs structured `[CMD:...]` tags
3. **Supports Multilingual**: Recognizes Urdu/Hindi keywords (kharcha, becha, yaad)

```javascript
const SYSTEM_PROMPT = `You are a personal assistant app. Keep replies SHORT.
Match user's language (Urdu/English/Hindi).

CRITICAL RULE: You MUST ALWAYS include a [CMD:...] tag when user mentions:
- Buying/purchasing/liya/kharida (bought)
- Selling/becha/sold
- Spending/kharcha/spent/expense
- Notes/yaad/remember
- Reminders/yaad dilao

=== COMMAND FORMATS ===
EXPENSES: [CMD:BUY|{"itemName":"bike repair","quantity":1,"totalPrice":3000}]
SELLING:  [CMD:SELL|{"itemName":"phone","quantity":1,"totalPrice":5000}]
NOTES:    [CMD:ADD_NOTE|{"content":"meeting at 5pm"}]
REMINDERS:[CMD:ADD_REMINDER|{"title":"call mom","dueTime":"2026-01-28T19:00"}]
`;
```

### Command Parsing Flow

```
AI Response: "Recorded! [CMD:BUY|{"itemName":"bike","quantity":1,"totalPrice":3000}]"
                                          │
                                          ▼
┌─────────────────────────────────────────────────────────────────────────────┐
│  CommandProcessor.processAICommands()                                       │
│  1. Extract text before [CMD:...] → Display message: "Recorded!"           │
│  2. Parse [CMD:BUY|{...}] → Action: BUY, Data: {itemName, quantity, price} │
│  3. Execute LocalDbService.insertTransaction(data)                         │
│  4. Trigger SyncService for cloud backup                                   │
└─────────────────────────────────────────────────────────────────────────────┘
```

### Supported Commands

| Command        | JSON Payload                       | Action                                  |
| -------------- | ---------------------------------- | --------------------------------------- |
| `BUY`          | `{itemName, quantity, totalPrice}` | Insert purchase transaction             |
| `SELL`         | `{itemName, quantity, totalPrice}` | Insert sale transaction                 |
| `ADD_NOTE`     | `{content}`                        | Create new note                         |
| `ADD_REMINDER` | `{title, dueTime}`                 | Create reminder + schedule notification |
| `DELETE_ITEM`  | `{itemName}`                       | Delete transaction                      |
| `DELETE_NOTE`  | `{keyword}`                        | Delete matching note                    |
| `UPDATE_NOTE`  | `{oldContent, newContent}`         | Update note content                     |

### AI Provider Failover Chain

```javascript
// Provider priority (fallback order)
const PROVIDERS = ["gemini", "groq", "openrouter", "azure"];

async function tryProviders(messages, requestedProvider) {
  for (const provider of chain) {
    try {
      const reply = await retryWithBackoff(() =>
        callProvider(provider, messages),
      );
      return { reply, providerUsed: provider };
    } catch (e) {
      console.warn(`Provider ${provider} failed: ${e.message}`);
      continue; // Try next provider
    }
  }
  throw new Error("All providers failed");
}
```

### Content Moderation

The backend includes a blocklist pattern matcher to reject malicious requests:

```javascript
const BLOCKED_PATTERNS = /\b(hack|crack|steal|password|exploit|illegal|...)\b/i;

if (isBlockedContent(userText)) {
  return {
    reply: "I cannot assist with that request.",
    providerUsed: "blocked",
  };
}
```

---

## ⭐ Key Features

### 1. 💬 Conversational AI Chat

- **Natural Language Processing**: Understands casual phrases in English/Urdu/Hindi
- **Context-Aware Responses**: AI receives user's current data context
- **Typing Indicator**: Animated dots while AI processes response
- **Chat History**: Persistent message storage with timestamp display

### 2. 💰 Transaction Ledger

- **Buy/Sell Tracking**: Records purchases and sales with quantity and price
- **Auto-Calculations**: Computes remaining stock, average cost, profit/loss
- **Pie Chart Visualization**: Visual breakdown of spending categories using FL Chart
- **Date Filtering**: View transactions by time period

### 3. ⏰ Smart Reminders

- **Natural Time Parsing**: "tomorrow at 5pm", "in 2 hours" recognized
- **Push Notifications**: Exact-time alerts even when app is closed
- **Status Indicators**: Color-coded (Red=Overdue, Green=Today, Gray=Future)
- **Mark Complete**: One-tap completion with notification cancellation

### 4. 📝 Context-Aware Notes

- **Quick Capture**: Save any text for later retrieval
- **AI Access**: Bot can read notes to answer queries ("What was that recipe?")
- **Search**: Find notes by content keywords
- **Edit/Delete**: Full CRUD operations

### 5. 🎤 Voice Integration

- **Speech-to-Text**: Hands-free message input
- **Text-to-Speech**: AI can speak responses aloud
- **Real-Time Transcription**: See words as you speak
- **Multi-Language**: Supports multiple locales

### 6. 🔄 Offline-First with Cloud Sync

- **Local SQLite**: All data stored locally for instant access
- **Background Sync**: Automatic upload when online
- **Conflict Resolution**: Idempotent sync prevents duplicates
- **Cross-Device**: Access data from any device via Firestore

### 7. 🔐 Secure Authentication

- **Firebase Auth**: Industry-standard identity management
- **Email/Password**: Traditional signup flow
- **Session Persistence**: Stay logged in across app restarts
- **Protected Data**: User-isolated data access

---

## 🔐 Security & Authentication

### Authentication Flow

```
┌───────────────────────────────────────────────────────────────────────────┐
│                        Firebase Authentication                             │
└───────────────────────────────────────────────────────────────────────────┘
         │
         ▼
┌─────────────────┐    ┌─────────────────┐    ┌─────────────────┐
│  Email Signup   │    │   Email Login   │    │    Logout       │
├─────────────────┤    ├─────────────────┤    ├─────────────────┤
│ createUserWith  │    │ signInWithEmail │    │    signOut()    │
│ EmailAndPassword│    │ AndPassword()   │    │                 │
└────────┬────────┘    └────────┬────────┘    └────────┬────────┘
         │                      │                       │
         ▼                      ▼                       ▼
┌─────────────────────────────────────────────────────────────────────────┐
│              FirebaseAuth.instance.userChanges() Stream                  │
│                            ↓                                            │
│    ┌────────────────┐              ┌────────────────┐                   │
│    │  User == null  │─────────────▶│   AuthScreen   │                   │
│    └────────────────┘              └────────────────┘                   │
│    ┌────────────────┐              ┌────────────────┐                   │
│    │  User != null  │─────────────▶│   HomeScreen   │                   │
│    └────────────────┘              └────────────────┘                   │
└─────────────────────────────────────────────────────────────────────────┘
```

### Data Security Measures

1. **User Isolation**: All database queries filtered by `userId`
2. **No API Keys on Client**: All AI credentials stored on Vercel backend
3. **HTTPS Only**: All network communication encrypted
4. **Firebase Rules**: Firestore security rules restrict access to user's own data

### Firestore Security Rules

```javascript
rules_version = '2';
service cloud.firestore {
  match /databases/{database}/documents {
    match /users/{userId}/{document=**} {
      allow read, write: if request.auth != null && request.auth.uid == userId;
    }
  }
}
```

---

## 🔄 Data Synchronization

### Sync Architecture

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                           SyncService                                        │
├─────────────────────────────────────────────────────────────────────────────┤
│                                                                             │
│  ┌─────────────────┐          ┌─────────────────┐                          │
│  │  _uploadPending │          │  _downloadNew   │                          │
│  │  ()             │          │  ()             │                          │
│  └────────┬────────┘          └────────┬────────┘                          │
│           │                            │                                    │
│           ▼                            ▼                                    │
│  ┌─────────────────┐          ┌─────────────────┐                          │
│  │ Get unsynced    │          │ Query Firestore │                          │
│  │ from SQLite     │          │ since lastSyncAt│                          │
│  │ (synced=0)      │          │                 │                          │
│  └────────┬────────┘          └────────┬────────┘                          │
│           │                            │                                    │
│           ▼                            ▼                                    │
│  ┌─────────────────┐          ┌─────────────────┐                          │
│  │ Batch upload to │          │ Upsert to SQLite│                          │
│  │ Firestore using │          │ (check localId  │                          │
│  │ localId as docId│          │ to avoid dups)  │                          │
│  └────────┬────────┘          └────────┬────────┘                          │
│           │                            │                                    │
│           ▼                            ▼                                    │
│  ┌─────────────────┐          ┌─────────────────┐                          │
│  │ Mark as synced  │          │ Save lastSyncAt │                          │
│  │ in SQLite       │          │ to SharedPrefs  │                          │
│  └─────────────────┘          └─────────────────┘                          │
│                                                                             │
└─────────────────────────────────────────────────────────────────────────────┘
```

### Idempotency Strategy

To prevent duplicate entries during retries:

1. **Local ID as Document ID**: When uploading, the SQLite auto-increment `id` becomes the Firestore document ID
2. **Set Operations**: Uses `set()` instead of `add()`, so retries overwrite the same document
3. **Sync Locking**: `_isSyncing` flag prevents concurrent sync operations

### Sync Triggers

- **Manual**: "Sync Now" button in Settings
- **Debounced**: 2-second delay after user actions
- **App Resume**: When app comes to foreground

### Exponential Backoff

```dart
Future<T> _retry<T>(Future<T> Function() operation, {int maxAttempts = 3}) async {
    for (int attempt = 0; attempt < maxAttempts; attempt++) {
        try {
            return await operation();
        } catch (e) {
            if (attempt == maxAttempts - 1) rethrow;
            await Future.delayed(Duration(seconds: pow(2, attempt).toInt()));
        }
    }
}
```

---

## 📁 Project Structure

```
asist/
├── app.md                              # Application overview document
├── pwesonal_asistant/                  # Flutter Application
│   ├── pubspec.yaml                    # Flutter dependencies
│   ├── lib/
│   │   ├── main.dart                   # App entry point
│   │   ├── firebase_options.dart       # Firebase configuration
│   │   ├── core/
│   │   │   ├── constants.dart          # Colors, themes
│   │   │   ├── app_config.dart         # API endpoints
│   │   │   └── intent_constants.dart   # NLP keywords (multilingual)
│   │   ├── models/
│   │   │   └── message.dart            # Message data model
│   │   ├── screens/
│   │   │   ├── auth_screen.dart        # Login/signup
│   │   │   ├── home_screen.dart        # Tab navigation
│   │   │   ├── chat_screen.dart        # AI conversation
│   │   │   ├── data_screen.dart        # Transactions + charts
│   │   │   ├── reminder_screen.dart    # Reminders
│   │   │   ├── note_screen.dart        # Notes
│   │   │   └── settings_screen.dart    # Settings
│   │   ├── services/
│   │   │   ├── local_db_service.dart   # SQLite abstraction
│   │   │   ├── message_service.dart    # Message orchestration
│   │   │   ├── ai_service.dart         # AI API client
│   │   │   ├── sync_service.dart       # Firestore sync
│   │   │   ├── command_processor.dart  # Command parsing
│   │   │   ├── notification_service.dart # Push notifications
│   │   │   ├── voice_service.dart      # Speech recognition
│   │   │   ├── auth_service.dart       # Firebase auth
│   │   │   └── chat_repository.dart    # Chat data access
│   │   ├── widgets/
│   │   │   ├── chat_bubble.dart        # Message bubble UI
│   │   │   ├── input_area.dart         # Text + voice input
│   │   │   └── typing_indicator.dart   # Loading animation
│   │   └── utils/
│   │       └── helper.dart             # Utility functions
│   ├── android/                        # Android platform files
│   ├── ios/                            # iOS platform files
│   └── web/                            # Web platform files
│
└── vercel-ai-function/                 # Backend API
    ├── api/
    │   └── getAIResponse.js            # AI endpoint with failover
    ├── package.json                    # Node.js dependencies
    ├── .env                            # API keys (not committed)
    └── .env.local                      # Local development keys
```

---

## 🚀 Installation & Setup

### Prerequisites

- Flutter SDK 3.7.2+
- Node.js 18+
- Firebase project with Firestore and Authentication enabled
- Vercel account (for backend deployment)
- API keys for at least one AI provider (Gemini recommended)

### Backend Setup

1. **Clone and install dependencies**

   ```bash
   cd vercel-ai-function
   npm install
   ```

2. **Configure environment variables**
   Create `.env.local` with:

   ```env
   GEMINI_API_KEY=your_gemini_api_key
   GROQ_API_KEY=your_groq_api_key
   OPENROUTER_API_KEY=your_openrouter_api_key
   AZURE_AI_ENDPOINT=your_azure_endpoint
   AZURE_DEPLOYMENT_NAME=your_deployment
   AZURE_API_KEY=your_azure_key
   ```

3. **Deploy to Vercel**

   ```bash
   vercel --prod
   ```

4. **Update Flutter app config**
   In `lib/core/app_config.dart`:
   ```dart
   static const String _prodUrl = 'https://your-vercel-url.vercel.app/api/getAIResponse';
   ```

### Frontend Setup

1. **Install Flutter dependencies**

   ```bash
   cd pwesonal_asistant
   flutter pub get
   ```

2. **Configure Firebase**
   - Create a Firebase project
   - Enable Email/Password authentication
   - Create Firestore database
   - Download and add `firebase_options.dart`

3. **Run the application**

   ```bash
   # Android
   flutter run

   # Web
   flutter run -d chrome

   # Windows
   flutter run -d windows
   ```

### Environment Configuration

| Platform            | Database Factory       |
| ------------------- | ---------------------- |
| Android/iOS         | Default sqflite        |
| Windows/Linux/macOS | sqflite_common_ffi     |
| Web                 | sqflite_common_ffi_web |

---

## 📡 API Documentation

### Endpoint: POST `/api/getAIResponse`

**Request Body:**

```json
{
  "message": "I bought 5 apples for 100 rupees",
  "messages": [
    { "role": "user", "content": "previous message" },
    { "role": "assistant", "content": "previous response" }
  ],
  "provider": "gemini"
}
```

**Response (Success):**

```json
{
  "reply": "Got it! I've recorded your purchase. [CMD:BUY|{\"itemName\":\"apples\",\"quantity\":5,\"totalPrice\":100}]",
  "providerUsed": "gemini"
}
```

**Response (Blocked):**

```json
{
  "reply": "I cannot assist with that request.",
  "providerUsed": "blocked",
  "blocked_reason": "blocked_content"
}
```

**Response (All Providers Failed):**

```json
{
  "error": "All AI providers failed",
  "details": "Network timeout",
  "providerUsed": "all_failed"
}
```

### Error Codes

| Status | Meaning                              |
| ------ | ------------------------------------ |
| 200    | Success (includes blocked responses) |
| 400    | Bad request (missing message)        |
| 405    | Method not allowed (not POST)        |
| 500    | Server error                         |
| 502    | All AI providers failed              |

---

## 🧪 Testing & Verification

### Sync Reliability Test

1. **Locking Test**
   - Rapidly tap "Sync Now" button multiple times
   - Check logs for "Skipping sync (already running)"
   - Verify no duplicate data in Firestore

2. **Idempotency Test**
   - Send message while offline
   - Go online and trigger sync
   - Verify single document in Firestore (not duplicates)

### AI Failover Test

1. **Provider Switching**
   - Set invalid `GEMINI_API_KEY` in Vercel
   - Send message in app
   - Verify response includes `providerUsed: "groq"` (or next available)

2. **Error Handling**
   - Disable all provider keys
   - Send message
   - Verify graceful error message displayed

### Offline Mode Test

1. Enable airplane mode
2. Create reminder, note, and transaction
3. Verify local data persists
4. Disable airplane mode
5. Trigger sync
6. Verify data appears in Firestore

---

## 🔮 Future Enhancements

### Planned Features

- [ ] **Background Sync**: WorkManager for periodic sync when app is closed
- [ ] **Streaming Responses**: Real-time character-by-character AI output
- [ ] **Multi-Device Sync**: Real-time listeners for cross-device updates
- [ ] **Smart Suggestions**: Proactive recommendations based on patterns
- [ ] **Export Data**: PDF/CSV reports of transactions
- [ ] **Recurring Reminders**: Daily/weekly/monthly repeat options
- [ ] **Categories**: Custom tags for transactions and notes

### Technical Debt

- [ ] Implement full `processAICommands()` in CommandProcessor
- [ ] Add comprehensive unit tests
- [ ] Implement widget tests for UI components
- [ ] Add integration tests for sync flows

---

## 📚 References

### Technologies & Libraries

1. Flutter Documentation: https://docs.flutter.dev
2. Firebase Documentation: https://firebase.google.com/docs
3. Vercel Documentation: https://vercel.com/docs
4. SQLite Flutter Plugin: https://pub.dev/packages/sqflite
5. Google Gemini API: https://ai.google.dev/docs
6. Groq API: https://console.groq.com/docs
7. OpenRouter API: https://openrouter.ai/docs

### Design Patterns

1. Service Layer Pattern: Separation of business logic from UI
2. Repository Pattern: Data access abstraction
3. Singleton Pattern: Services (VoiceService, NotificationService)
4. Observer Pattern: Stream-based UI updates

### Academic References

1. "Offline-First Web Development" - Modern Progressive Web Apps
2. "Local-First Software" - Kleppmann et al.
3. "Building Conversational Interfaces" - Google Design

---

## 📄 License

This project is developed for academic/thesis purposes.

---

## 👥 Contributors

- **Developer**: [Your Name]
- **Supervisor**: [Supervisor Name]
- **Institution**: [University Name]

---

_Last Updated: February 2026_

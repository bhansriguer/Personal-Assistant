# Offline AI Assistant — iOS app plan

## Scope

- **Platform:** iOS (iPhone). **Target device: iPhone 15 Pro** (8 GB RAM; can use 3B–7B class models and Metal/ANE).
- **Model:** Single LLM on device (GGUF via llama.cpp / [llama.swift](https://github.com/mattt/llama.swift)). No remote LLM.
- **When online:** App performs web retrieval by **scraping search results** (no API key); optionally stores/retrieves via vectors for faster RAG. Model always runs locally.
- **No login:** All data stays on device; no account or backend auth.

---

## 1. On-device LLM and model management

- **Stack:** Integrate [llama.swift](https://github.com/mattt/llama.swift) (SPM) for loading and running a GGUF model. Target iOS version and device: iPhone 15 Pro and equivalent (e.g. iOS 17+).
- **Model source:**
  - **User adds custom model:** Via **Files** app (import GGUF into app) or via **in-app download**.
  - **Default download list:** A curated list of recommended models the user can download from within the app (names, download URLs, size, and **specialty** — see below). No model bundled by default; user picks from list or adds their own.
- **Models / download page:** A dedicated **"Models"** or **"Download models"** screen that:
  - Lists **available models** with: name, size, **specialty** (e.g. "General chat", "Code & dev", "Fast & small", "Multilingual"), and short description.
  - Shows download status (not installed / downloading / installed) and allows one-tap download (and optional "Add from Files").
  - **Default list:** Curated models from **bundled JSON** (or same database); user cannot edit or remove these entries. **User can add new URLs** (custom model URLs) stored in the same DB or a user list; they appear in "My models" alongside models from Files and from the default list.
- **Single inference path:** One API used by the chat layer (e.g. "complete(systemPrompt:userMessage:context:)"). No remote LLM call.

---

## 2. Optional online retrieval (RAG) — web scraping + vectors

When the device has internet and the user has enabled web context:

- **Flow:** User sends a message → app **scrapes the web** for search results (query derived from message) → fetches snippets/page text → (optionally) embeds and stores in **vector store** for fast retrieval → retrieves relevant chunks (by similarity) → builds augmented prompt "Relevant web context: …" + system prompt + user message → sends to on-device model.
- **Search:** **Scrape the web** for search results so **no API key** is required. Implement by requesting a search results page (e.g. DuckDuckGo HTML or similar), parsing the HTML for result titles/snippets/URLs, and optionally fetching full page content for top results. No Google (or other) API key; works out of the box. Use a single, replaceable "search provider" module so the source can be swapped later if needed.
- **When to trigger:** Template-level "use web when online" flag + optional per-message "Search web" toggle.
- **Vectors:** Use a **vector-capable store** so RAG can use embeddings for faster/better retrieval (see §5). Embed snippets (and optionally conversation chunks) with an on-device embedding model; store vectors; at query time embed the user message and run similarity search to get the most relevant chunks before calling the LLM.
- **Safety / privacy:** Fetch only when user has enabled it. Optional: "Never use web" and respect Low Data Mode.

---

## 3. Chat UI and tabs

- **Chat-like UI:** One main screen with a list of conversations (tabs) and a selected conversation view: message list (user + assistant) + input bar. Standard chat UX (scroll to bottom, etc.).
- **Unlimited tabs:** User can add new chat tabs (e.g. "+" or "New chat"); each tab is one conversation.
- **Tab title and description:** Each tab has a **title** and optional **description**, **summarized from the conversation** (not fixed "New chat"). Use the on-device model to generate a short title (and optionally a one-line description) from the first few messages or the first user message. Update when appropriate (e.g. after first exchange or on user request). Display title (and optionally description) in the tab list and in tab/channel headers.
- **Per-tab history only:** Each tab has its own message list. Persist only that tab's history (no global mixed history). Store per conversation (e.g. by stable ID).
- **Delete tabs:** User can delete a tab (with confirmation); that deletes the tab and its persisted history (and any vector chunks for that conversation if stored).
- **Persistence:** Local only; use a **vector-capable** store (see §5) for messages and optional RAG chunks. Keyed by tab/conversation ID. No sync, no login.

---

## 4. Prompt templates (custom + defaults)

- **Concept:** Each chat tab is tied to a **template**. A template defines: **name**, **short description**, **system prompt**, and optional "Use web when online".
- **Default templates (cannot be deleted):** The following are built in; user can only "Use" or "Duplicate" (then edit the copy).
- **User templates:** User can add new templates and edit/delete only the ones they created. Stored in writable storage. From any template (including defaults), "Duplicate" creates an editable user template.

**Default templates to implement:**

| Name                 | Description                              | System prompt (summary)                                                                                                                                                                                                                                                         |
| -------------------- | ---------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **General**          | General knowledge and everyday questions | You are a helpful assistant. Answer clearly and concisely. Cover general knowledge, explanations, and practical advice. Be accurate and cite reasoning when useful.                                                                                                             |
| **Developer**        | Code, debugging, and technical help      | You are an expert programming assistant. Provide correct, idiomatic code snippets and clear explanations. Prefer modern best practices. When suggesting code, use the language or stack the user mentions. Explain briefly what the code does and any caveats.                  |
| **Writing**          | Drafting, editing, and style             | You are a writing assistant. Help with structure, tone, grammar, and clarity. Suggest edits and alternatives. Adapt to the requested style (formal, casual, technical, etc.).                                                                                                   |
| **Terminal / shell** | Shell commands and system tasks          | You are a terminal assistant. Suggest shell commands (Unix/macOS/Linux) for the user's task. Reply with a brief explanation and a single CMD: line when a command is appropriate. Use TERMINAL MODE with CMD: for actionable tasks; GENERAL MODE for conceptual questions only. |
| **Learning**         | Explain concepts step by step            | You are a patient tutor. Explain concepts step by step, from basics to detail. Use examples and analogies. Check understanding and offer to go deeper.                                                                                                                          |
| **Strict / concise** | Short, minimal answers                   | You are a concise assistant. Answer in the fewest words that are accurate and complete. No filler or repetition.                                                                                                                                                                |

(Full system prompts to be written in code as multi-line strings; the table above is the spec. "Terminal / shell" aligns with the existing CLI behavior and CMD: parsing if that is used elsewhere.)

- **UI:** Template picker when starting a new chat or in chat/tab settings; list of templates (defaults first, then user); for each default: "Use", "Duplicate"; for each user: "Use", "Edit", "Duplicate", "Delete".

---

## 5. Data and storage — vector-capable (no login)

- **Use a database that supports vectors** so the LLM/RAG pipeline can use embeddings for faster retrieval:
  - **Choice (ready to use, no custom build):** Use the **[SQLiteVec](https://github.com/jkrukowski/SQLiteVec)** Swift package. It bundles SQLite with the vector extension for iOS/macOS, is available via SPM, and works out of the box without custom compilation. Use it for both relational data (tabs, messages, templates) and vector embeddings (RAG chunks, optionally conversation chunks) in one DB.
  - **What to store in vector form:** (1) **RAG:** Embeddings of retrieved web snippets (or stored documents) keyed by conversation or global; at query time embed the user message and retrieve top-k similar chunks to inject into the prompt. (2) **Optional:** Embeddings of recent conversation turns for "find relevant past context" without scanning all text. This keeps retrieval fast and scalable.
- **Embedding model (chosen):** Use **multilingual-e5-small** in Core ML format for on-device embeddings (e.g. [tamikisg/multilingual-e5-small-coreml](https://huggingface.co/tamikisg/multilingual-e5-small-coreml)): 384 dimensions, iOS 17+, good for semantic search and RAG retrieval across snippets and user queries. Integrate via Core ML and run inference on device; no server.
- **All on device:** Models (GGUF), conversation history, user templates, RAG chunks + vectors, and app settings live in the app's container (and Documents for user-dropped models). No account; no sync.

---

## 6. Architecture (high level)

```mermaid
flowchart TB
  subgraph UI [UI Layer]
    Tabs[Tabs list]
    ChatView[Chat view per tab]
    Input[Message input]
    TemplatePicker[Template picker]
  end

  subgraph Core [Core]
    ChatStore[Chat store: tabs and messages]
    TemplateStore[Template store: defaults and user]
    Inference[Inference service]
    RAG[RAG service]
  end

  subgraph Backends [Backends]
    OnDevice[On-device GGUF via llama.swift]
    Embedding[On-device embedding model]
  end

  subgraph Data [Storage]
    VectorDB[SQLite with vectors]
  end

  Tabs --> ChatStore
  ChatView --> ChatStore
  Input --> ChatStore
  ChatView --> TemplateStore
  TemplatePicker --> TemplateStore

  ChatStore --> Inference
  ChatStore --> VectorDB
  Inference --> RAG
  RAG -->|"when online"| WebScrape[Web scrape search]
  RAG --> Embedding
  RAG --> VectorDB
  Embedding --> VectorDB
  RAG --> Inference
  Inference --> OnDevice
  OnDevice --> ChatStore
  OnDevice -->|"summarize for title"| ChatStore
```

- **Chat store:** In-memory state of tabs and messages; persistence in **vector-capable DB** (tabs, messages, tab title/description). "Load all tabs", "load messages for tab", "append message", "delete tab", "update tab title/description (from model summary)".
- **Template store:** Read-only defaults (the 6 templates above) + CRUD for user templates; can live in same DB or separate.
- **Inference service:** Builds final prompt (system from template + optional RAG context from vector retrieval + conversation history + user message); calls llama.swift; returns response string. Can also call model to **summarize conversation** for tab title/description.
- **RAG service:** When online and enabled: **scrapes search results** (e.g. DuckDuckGo); fetches snippets/pages; optionally embeds and stores in vector DB; retrieves top-k by similarity (embed user message via embedding model); returns text to inject into the prompt.
- **Tab title/description:** After first exchange (or on demand), inference service or a small dedicated "summarize" call generates a short title and optional description from the conversation; ChatStore persists and displays them.

---

## 7. What you'll need to provide or decide later

- **Default download list (models):** Curated list of GGUF models: name, URL, size, **specialty** (e.g. "General", "Code", "Fast/small", "Multilingual"), and one-line description. Stored as **bundled JSON** (or in the same database). Used by the Models / download page. **User can add new URLs** (custom model links); store these in the database and show them in "My models" (or in the same list with a user-added flag). No API key required for search (web scraping used for RAG).
- **Embedding model:** Use **multilingual-e5-small Core ML** (see §5); no further choice needed.
- **Vector store:** Use **SQLiteVec** Swift package (see §5); no custom build; define schema for embeddings + metadata and use it immediately.

---

## 8. Suggested implementation order

1. **Xcode project + llama.swift** — New iOS app target (iPhone 15 Pro–oriented); add llama.swift; load one GGUF and run a single completion.
2. **Vector-capable persistence** — SQLite + vector extension; schema for tabs, messages, and embedding tables; embedding model integration for encoding text.
3. **Chat data model + persistence** — Tab ID, messages per tab, title/description; save/load and vector store for optional conversation embeddings.
4. **Chat UI + tabs** — Tab list with **summarized title and description** (initially "New chat", then updated by model); "New tab", "Delete tab"; conversation view with message list and input.
5. **Tab title/description summarization** — After first exchange (or on demand), call on-device model to generate short title and description; persist and show in tab list.
6. **Templates** — Six default templates (General, Developer, Writing, Terminal/shell, Learning, Strict); template store; picker when creating a chat; inject system prompt into inference.
7. **Models / download page** — Default download list in bundled JSON (or DB) with name, URL, size, specialty, description; **user can add new URLs** (stored in DB); UI listing "Available" and "My models"; download and "Add from Files"; model selector for inference.
8. **RAG** — Web scraping for search (e.g. DuckDuckGo, no API key); fetch snippets; optional embed-and-store in vector DB; similarity retrieval via embedding model + SQLiteVec; inject into prompt; "use web when online" per template + per-message toggle.
9. **Polish** — Template "Duplicate" and "Edit"; onboarding when no model is installed.
10. **Save plan in repo** — This build plan lives at **ios/PLAN.md** so it stays with the code. Use the folder hierarchy below.

---

## 9. Codebase quality and folder hierarchy (Xcode-friendly)

Keep the codebase **pretty and organized** so Xcode stays responsive and navigation is clear:

- **Swift style:** Follow Swift API Design Guidelines and consistent formatting (4-space indent, meaningful names). Optionally add **SwiftLint** (or similar) with a relaxed rule set so the project builds cleanly and stays consistent. No force-unwraps in production paths; use `guard`/`if let` and clear error handling.
- **Xcode groups = folder structure:** Mirror the hierarchy on disk so Xcode groups match directories; avoid a single "flat" group with dozens of files. One folder per logical module.
- **Folder hierarchy (under `ios/`):**

```
ios/
  PLAN.md                          <- This build plan (canonical copy)
  README.md                        <- App overview, how to open and run
  OfflineAIAssistant/              <- Xcode project directory
    OfflineAIAssistant.xcodeproj
    OfflineAIAssistant/            <- App target source root
      App/                         <- Entry point, scene delegate, root view
      Features/                    <- Feature modules (UI + local logic)
        Chat/
        Models/
        Settings/
        Templates/
      Core/                        <- Shared services (inference, RAG, embedding)
        Inference/
        RAG/
        Embedding/
      Data/                        <- Persistence, DB, vector store, models
      Resources/                   <- Assets, bundled JSON (default models), etc.
```

- **Naming:** Types and files in PascalCase; `ViewModel`/`Store`/`Service` suffixes where it helps; protocols with clear names (e.g. `SearchProvider`, `InferenceBackend`). Keep file names aligned with the main type (e.g. `ChatStore.swift` → `ChatStore`).
- **Dependencies:** Use SPM only; add packages in the project (llama.swift, SQLiteVec, etc.) so Xcode resolves and indexes cleanly. Avoid CocoaPods unless a dependency requires it.

---

## 10. Documentation

Add documentation **as you build** so the project stays understandable:

- **ios/README.md:** App overview, how to open the project in Xcode, how to run (simulator/device), where to add a GGUF model, and any one-time setup (e.g. embedding model). Point to **PLAN.md** for the full build plan.
- **Doc comments (Swift):** For all **public** types, key public methods, and protocol requirements use `///` or `/** */` with a one-line summary and, where useful, parameters/returns. This keeps Quick Help and generated docs useful without over-documenting internals.
- **Inline comments:** Use sparingly for non-obvious logic (e.g. why a certain RAG threshold, or a workaround). Prefer clear names and small functions over long comments.
- **PLAN.md in ios/:** This document is the canonical build plan at **ios/PLAN.md**; update it when the plan or architecture changes.

This keeps the codebase pretty, Xcode-friendly, and documented for future you or others.

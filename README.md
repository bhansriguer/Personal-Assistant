# Personal Assistant

An **offline-first** personal assistant iOS app: on-device LLM (GGUF via [llama.swift](https://github.com/mattt/llama.swift)), optional web retrieval for context, and local-only data. No account or backend.

## Features

- **On-device LLM** — Run GGUF models locally. Add models via **Models** (in-app download or “Add from Files”), then select one to chat.
- **Chat** — Multiple conversation tabs; tap a chat to open it. Message list + input bar; per-tab history persisted.
- **Prompt templates** — Choose a template when creating a chat (General, Developer, Writing, Terminal, Learning, Strict). Duplicate, edit, or delete user templates from the template picker.
- **Optional RAG** — Template “use web when online” and per-message **Search web** toggle. DuckDuckGo search (no API key) injects snippets into the prompt.
- **Privacy** — All data on device; no login.

See [Docs/PLAN.md](Docs/PLAN.md) for the full design and [Docs/PLAN_STATUS.md](Docs/PLAN_STATUS.md) for implementation status.

## Requirements

- **Xcode** 15+ (Swift 5, SwiftUI)
- **iOS** 17+ (iPhone; plan targets iPhone 15 Pro–class devices for 3B–7B models)
- **Apple Silicon** (device or simulator) recommended for on-device inference

## Getting started

1. Open **`Personal Assistant.xcodeproj`** in Xcode.
2. Build and run (⌘R) on a simulator or device.  
   SPM will resolve **LlamaSwift** and **SQLiteVec** on first build.
3. **Add a model:** Tap **Models** (toolbar), then download from the list or use **Add from Files** to import a GGUF. Select a model (checkmark) so the app can reply.
4. **Chat:** Use **+** to create a chat (pick a template), tap the chat to open it, type and send. Use the **Search web** toggle for this message if you want web context (when online).

## Project structure

```
Personal Assistant/
├── Personal Assistant/           # App source
│   ├── App/                      # RootView, app entry
│   ├── Core/
│   │   ├── Inference/            # LlamaBackend, InferenceService
│   │   └── RAG/                  # SearchProvider, RAGService
│   ├── Data/
│   │   ├── Database/             # DatabaseService (SQLiteVec)
│   │   └── Models/               # TabRecord, MessageRecord, etc.
│   ├── Features/
│   │   ├── Chat/                 # ChatView, ChatStore
│   │   ├── Models/               # ModelsView, ModelStore
│   │   └── Templates/            # TemplateStore, TemplatePickerSheet
│   ├── Resources/                # default_models.json, assets
│   └── Personal_AssistantApp.swift
├── Docs/
│   ├── PLAN.md
│   ├── PLAN_STATUS.md
│   └── ADDITIONAL_FEAT.md
└── README.md
```

## License

Private / personal use unless otherwise noted.

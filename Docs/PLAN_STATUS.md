# Plan status vs Docs/PLAN.md

## Implementation order (§8) — status

| # | Item | Status |
|---|------|--------|
| 1 | Xcode project + llama.swift | ✅ Done |
| 2 | Vector-capable persistence | ✅ Done (SQLiteVec; tabs, messages, models, user templates) |
| 3 | Chat data model + persistence | ✅ Done |
| 4 | Chat UI + tabs | ✅ Done (NavigationLink + selection so conversation + input show on iPhone) |
| 5 | Tab title/description summarization | ✅ Done |
| 6 | Templates | ✅ Done (6 defaults, picker, Duplicate / Edit / Delete for user; user templates in DB) |
| 7 | Models / download page | ✅ Done (bundled JSON, user URLs, download, Add from Files, model selector) |
| 8 | RAG | ✅ Done (DuckDuckGo scrape, context injection; per-message “Search web” toggle; template “use web when online”) |
| 9 | Polish | ✅ Done (delete-tab confirmation; onboarding when no model; template Edit/Delete) |
| 10 | Save plan in repo | ✅ Done (Docs/PLAN.md, this file) |

## Optional / not implemented

- **RAG with vectors:** Embedding model (e.g. multilingual-e5-small Core ML) + SQLiteVec vec0 table + similarity retrieval. Plan lists this as optional; current RAG uses raw snippets only.
- **Low Data Mode:** Respect “Never use web” / system Low Data Mode (plan §2).

## Summary

The project is **feature-complete** per the plan: on-device LLM, chat with tabs and persistence, templates (default + user with CRUD), Models screen (download + Add from Files), RAG (web scrape + context), delete confirmation, no-model onboarding, and per-message search toggle.

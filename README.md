# Secure Code: AI Security Gateway desktop app

Graduation project: **AI Security Gateway for Protecting Confidential Data in LLM Usage**.

Secure Code is **one self-contained Flutter desktop app** (macOS `.app`/`.dmg`, Windows `.exe` installer)
that works like Claude Code: a coding agent that reads, edits and runs your project. It keeps confidential data
on your computer. There is no backend, no server, no open port and nothing else to install. The protection layer, the
agent and its tools all run inside the app process.

```
  You ─► Secure Code app ──────────────────────────────────────────────► Anthropic API
         │ detect → policy (allow / mask / redact / block)          masked request
         │ hash-chained audit log                                   (placeholders only)
         │ built-in agent + tools (read/write/edit/glob/grep/bash)
         ◄─ restore placeholders for the screen and for local tool execution ◄─ answer
```

The conversation history is stored **masked**, exactly as the provider saw it. Real values are restored only on
screen and when a tool runs on your machine (so a file the agent writes contains the real value). Tool output is
masked again before it goes back to the model.

## Components

| Component | File | What |
|---|---|---|
| Detection engine | `app/lib/gateway/detectors.dart` | Regex + checksums (Luhn cards, IBAN mod-97), entropy secrets, API keys, private keys, JWT, passwords/connection strings (code-aware: ignores `os.environ[...]`, `process.env.X`), e-mail, phones (+998), passports, private IPs, internal hosts, names after context words (EN/UZ/RU), custom keywords |
| Policy engine | `app/lib/gateway/policy.dart` | Per-type action: allow / mask (reversible) / redact / block |
| Tokenization | `app/lib/gateway/masker.dart` | Session-consistent placeholders `[PERSON_1]`, memory-only vault, cache of already-scanned history |
| Streaming restore | `app/lib/gateway/stream_restorer.dart` | Restores placeholders split across stream chunks (`[PER` + `SON_1]`) |
| Protection layer | `app/lib/gateway/gateway.dart` | In-process protect/restore, previews, audit hooks |
| Audit | `app/lib/gateway/audit.dart` | Append-only JSONL with SHA-256 hash chain plus a tamper check; stores types/counts/actions, never values |
| Agent | `app/lib/agent/agent.dart` | Messages API tool loop (streaming, adaptive thinking, effort, prompt caching, refusal fallbacks) |
| API client | `app/lib/agent/anthropic_api.dart` | Raw HTTP + SSE, retries on 429/5xx |
| Tools | `app/lib/agent/tools.dart` | read_file, write_file, edit_file, glob, grep, bash; confined to the project folder; `.env`, keys, certs, credentials, `.ssh`, `.aws` always denied |
| UI | `app/lib/ui/` | Chat (pre-send scan, approvals), Protection dashboard (side-by-side "what the provider saw"), Audit, Settings/Policy |

## Design system

The UI follows the **MIIT UI kit** (PMI 2.0 tokens): indigo `#4a51dd` / navy `#122a6a` in light mode,
sky `#3fc5ff` in dark mode, Poppins (Latin) + Montserrat (Cyrillic) bundled in `app/assets/fonts/`, an 8/10/12 px radius
scale, 40 px controls, flat panels with hairline borders.

- `app/lib/ui/theme.dart`: the tokens (`Pmi` colours, `T` type scale and geometry) and the Material theme.
- `app/lib/ui/kit.dart`: **the only place widgets are defined**. Every screen is built from these configurable
  components: `KitPage`, `PageHeading`, `Panel`/`PanelTitle`, `Stat`, `EqualRow`, `MeterRow`, `StatusChip` (`Tone`),
  `Callout`, `KitButton` (`ButtonVariant`), `KitIconButton`, `ChipButton`, `ChipMenu`, `ActionTile`, `NavRow`, `Expandable`,
  `CodeBox`, `DiffBox`, `EmptyState`, `FormRow`, `KitTextField`, `KitSelect`, `KitSegmented`.
- Light, dark and system themes (toggle at the bottom of the sidebar).
- `test/ui_smoke_test.dart` renders every screen in both themes; `SCREENSHOTS=1 flutter test test/ui_smoke_test.dart --update-goldens`
  writes review PNGs to `app/test/screens/`.

## Run in IntelliJ IDEA / Android Studio

Open the **repository root** (`secure-code/`). Requires the **Flutter** and **Dart** plugins
(*Settings → Plugins*; restart IntelliJ after installing). The project module (`secure-code.iml`) points the
Dart SDK at your Flutter install.
Shared run configurations in `.run/` show up in the run menu:

| Configuration | What it does |
|---|---|
| Run macOS (debug) | `flutter run -d macos` with debugger and hot reload (needs Flutter plugin) |
| Run macOS (terminal, hot reload: r) | Same from IntelliJ's terminal; works without the Flutter plugin |
| Run Windows (debug) | `flutter run -d windows` (on Windows) |
| All tests | Runs `app/test` |
| Build macOS app (.app + .dmg) | Release build plus `dist/SecureCode-macOS.dmg` |
| Build Windows app (.exe installer) | Release build plus Inno Setup installer in `dist/` (on Windows) |
| Open built macOS app | Launches the release `.app` |

If IntelliJ asks for the Flutter SDK path, set it under *Settings → Languages & Frameworks → Flutter*.

## Build from the command line

```bash
cd app
flutter test
flutter build macos --release     # → app/build/macos/Build/Products/Release/Secure Code.app
flutter build windows --release   # on Windows → app/build/windows/x64/runner/Release/SecureCode.exe
```

## How to run the Windows .exe

A Windows `.exe` can only be compiled on Windows. You have three options:

1. **From GitHub (no Windows dev setup):** every push runs `.github/workflows/build.yml`. Open the repo →
   **Actions** → latest *Build desktop apps* run → **Artifacts** → download `windows`. It contains
   `SecureCode-Setup-x.y.z.exe` (installer) and `SecureCode-windows-portable.zip`.
   Push a tag (`git tag v0.1.0 && git push --tags`) to attach them to a GitHub Release.
2. **Install:** double-click `SecureCode-Setup-….exe`. The app is not code-signed yet, so Windows SmartScreen shows
   *"Windows protected your PC"*: click **More info → Run anyway**. Then start **Secure Code** from the Start menu.
3. **Portable / self-built:** unzip the portable zip (or build on Windows with `flutter build windows --release`)
   and run `SecureCode.exe`. Keep the whole folder together, because the `.exe` needs the DLLs and `data\` next to it.

Building on Windows requires Flutter plus Visual Studio 2022 with the *Desktop development with C++* workload.
The bash tool runs **PowerShell** commands on Windows.

## Two engines

| Engine | How it works | Protection | Use for |
|---|---|---|---|
| **Anthropic API key** (default) | Built-in agent and tools call the Messages API directly | Everything is masked: your messages, files the agent reads, command output | Real use, colleagues, production |
| **Claude Code subscription** | `ClaudeCodeService` runs your own official Claude Code CLI with its own sign-in (the app never sees the token), hardened as in claude-kit: inherited credentials removed, MCP servers and settings files ignored, sensitive files denied | Your messages are scanned, blocked or masked and answers restored; files Claude Code reads go to Anthropic unmasked | Personal testing on your own Pro/Max plan |

Anthropic allows subscription sign-ins only for your own use of Claude Code; anything offered to other users needs API keys
(see [Claude Code legal and compliance](https://code.claude.com/docs/en/legal-and-compliance)).
Real-login smoke test: `cd app && dart run tool/claude_code_smoke.dart`.

## First run

1. **Settings:** paste an Anthropic API key (stored in the app data folder; `chmod 600` on macOS), choose model,
   effort and approval mode.
2. **Chat:** pick a project folder and start working. The composer shows what will be masked *before* you send.
3. **Protection** shows what the provider actually received. **Audit** verifies the hash chain.

## Evaluation

A 1000-case labelled benchmark compares the built-in rules with two local PII models (GLiNER2-PII and OpenAI Privacy Filter).
Results and findings: [docs/evaluation.md](docs/evaluation.md). The same cases run as regression tests in `app/test/detector_benchmark_test.dart`.

## Limitations / future work

- Names are detected by context rules, not an NER model (Presidio/spaCy is future work).
- Images/PDFs are not scanned (the agent doesn't send them).
- The bash tool is not sandboxed: it is gated by approvals, and its output is masked before it reaches the model.
- Releases need code signing (Apple Developer ID + notarization, Windows Authenticode) for smooth installation.
- Policies are per machine. A central policy server for organisations is future work.

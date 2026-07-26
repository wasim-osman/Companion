# Companion

**On-device meeting transcription & AI notes for Apple Silicon.**

Companion records your meetings and — entirely on your Mac — transcribes both sides of a call, separates the other speakers by voice, and writes AI meeting notes (summary, decisions, action items). Nothing leaves your device.

> ⚠️ **Beta software.** This is an early beta (v0.1) and this build **expires on October 1, 2026**. Expect rough edges — don't rely on it as your only record of an important meeting.

---

## Features

- 🎙 **Both sides of the call** — captures your microphone *and* the other participants' system audio (works with Teams, Zoom, Meet, or in person; no bot joins the call).
- 📝 **Live transcription** — on-device via Apple's `SpeechAnalyzer`, streamed in real time.
- 🧑‍🤝‍🧑 **Speaker separation** — neural diarization (Core ML) labels the other voices *Speaker 1 / 2 / 3*; rename them with one click.
- ✨ **AI meeting notes** — summary, key points, decisions, and action items generated on-device with Apple Intelligence (FoundationModels), organised by topic.
- 💬 **Teams-aware** — a floating "Start transcribing" prompt when a Teams call begins, auto-names the meeting, drops your mic while you're muted, and auto-stops when the call ends.
- 📤 **Export** — transcript or notes as Markdown, Word (.docx), or plain text; export all meetings as JSON.
- 🌙 **Notion-style UI** — light/dark, resizable/collapsible sidebar.
- 🔒 **Private** — all transcription and note generation run on-device.

## Requirements

- Apple Silicon Mac (M1 or later)
- macOS 26 or later
- Apple Intelligence enabled (System Settings → Apple Intelligence & Siri)

## Install

Download `Companion-0.1.dmg` from the [Releases](../../releases) page, open it, and drag **Companion** to your Applications folder.

Because this build is **self-signed** (not notarized), the first launch needs:
**Right-click the app → Open → Open** (or System Settings → Privacy & Security → *Open Anyway*).

On first run, open **Settings (⌘,) → Permissions** and grant **Microphone**, **Screen Recording**, and **Accessibility**. The first time you generate notes or separate speakers, Companion downloads its on-device AI models (~100 MB) once (needs a network connection that first time only).

## Usage

1. **New meeting** (⌘N).
2. Press **Record**, or the purple **Teams** button for a Teams call.
3. Watch the live **Transcript**; add context under **Notes**.
4. Press **Stop** — Companion identifies the speakers, then writes the notes.
5. Rename a speaker with the ✏️ next to their name; export from the share menu.

## Build from source

```bash
git clone https://github.com/wasim-osman/Companion.git
cd Companion
bash build_app.sh        # builds & signs Companion.app
bash make_dmg.sh         # optional: builds a distributable .dmg
```

Swift Package Manager; no Xcode project required. Depends on [FluidAudio](https://github.com/FluidInference/FluidAudio) for Core ML diarization.

## Tech

SwiftUI · SpeechAnalyzer (Speech) · FoundationModels (Apple Intelligence) · ScreenCaptureKit · AVFoundation · Vision · FluidAudio (Core ML diarization).

## License

See [LICENSE](LICENSE). Proprietary evaluation beta — © 2026 Wasim Osman.

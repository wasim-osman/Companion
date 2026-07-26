╔══════════════════════════════════════════════════════════════╗
║   Companion — on-device meeting transcription & AI notes        ║
║   Version 0.1  ·  BETA SOFTWARE                                  ║
╚══════════════════════════════════════════════════════════════╝

⚠️  THIS IS BETA SOFTWARE
Companion is an early beta. Expect rough edges and occasional bugs.
Don't rely on it as your only record of an important meeting. Please
keep your own notes for anything critical.


WHAT IT IS
──────────
Companion records your meetings and, entirely on your Mac:
  • transcribes both sides of a call (your mic + the other participants)
  • separates the other speakers by voice (Speaker 1 / 2 / 3 — rename them)
  • writes AI meeting notes (summary, decisions, action items)
Everything runs on-device using Apple Intelligence — your audio and
transcripts do not leave your Mac.


REQUIREMENTS
────────────
  • Apple Silicon Mac (M1 or later)
  • macOS 26 or later
  • Apple Intelligence enabled (System Settings → Apple Intelligence & Siri)


INSTALL
───────
  1. Drag "Companion" onto the Applications folder in this window.
  2. The first time you open it, macOS may say it's from an
     unidentified developer (this build is self-signed).
     → Right-click the app → Open → Open.
     (or: System Settings → Privacy & Security → "Open Anyway")


FIRST RUN — GRANT PERMISSIONS
─────────────────────────────
Open Companion, press ⌘, (Settings) → Permissions, and grant:
  • Microphone       — records your voice
  • Screen Recording — captures the other participants' audio
  • Accessibility    — detects Teams meetings & names them
For each, if an old "Companion" entry exists, remove it and add this one.

Note: the first time you generate notes or separate speakers, Companion
downloads its on-device AI models (~100 MB) once. This needs an internet
connection that first time only; afterwards it works offline.


HOW TO USE
──────────
  1. Click "New meeting" (or press ⌘N).
  2. Press "Record" to capture any meeting, or press the purple "Teams"
     button to capture a Teams call only (auto-stops when the call ends;
     drops your mic while you're muted in Teams).
  3. Watch the live transcript under the Transcript tab. Type your own
     agenda/context under the Notes tab — the AI folds it into the notes.
  4. Press "Stop". Companion identifies the speakers, then generates the
     meeting notes automatically.
  5. Rename a speaker with the pencil icon next to their name.
  6. Export a transcript or the notes (Markdown / Word / plain text) from
     the share button, or right-click a meeting in the sidebar.

TIP: For a Teams meeting, if you're prompted, keep the meeting window open.


PRIVACY
───────
All transcription and note-generation happen on your Mac. Nothing is sent
to any server. (The one exception: the one-time AI model download above.)


Developed by Wasim Osman · 2026

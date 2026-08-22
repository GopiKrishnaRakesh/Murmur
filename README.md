<div align="center">

# Murmur 🎙️
**The Liquid-Glass, 100% On-Device AI Voice Agent for macOS**

*Think out loud at 150+ WPM. Auto-strips filler words, hesitations, and stutters in real-time — directly into any app you use.*

[![macOS](https://img.shields.io/badge/macOS-13.0%2B-black?style=flat-square&logo=apple)](https://apple.com)
[![Swift](https://img.shields.io/badge/Swift-5.9%2B-F05138?style=flat-square&logo=swift&logoColor=white)](https://swift.org)
[![Engine](https://img.shields.io/badge/AI%20Engine-Apple%20Neural%20Engine-purple?style=flat-square)](https://github.com/argmaxinc/WhisperKit)
[![Privacy](https://img.shields.io/badge/Privacy-100%25%20On--Device-success?style=flat-square)]()
[![License](https://img.shields.io/badge/License-MIT-blue?style=flat-square)](LICENSE)

<br />

<img src="docs/images/hero.jpg" alt="Murmur Hero Display" width="100%" />

</div>

---

## ✨ Features

- ⚡ **Universal System-Wide Hotkey** — Press `⌃⌥D` (Control + Option + D) anywhere. A floating liquid-glass HUD appears, listens, and types clean, punctuated text directly into whatever app is currently focused (Slack, VS Code, Notion, Google Docs, Apple Mail, etc.).
- 🧠 **Intelligent Filler & Stutter Removal** — Automatically removes hesitation sounds (*um, uh, er, hmm*), collapses stutters (*"th-th-that" → "that"*), removes repeated words, and can filter discourse padding (*"you know", "basically", "literally"*).
- 🎙️ **Two-Way Meeting & System Audio Recording** — Captures both your microphone and system audio (Zoom, Google Meet, Microsoft Teams, YouTube). Automatically generates executive summaries and action items.
- 🔒 **100% On-Device & Private** — Powered by OpenAI Whisper via [WhisperKit](https://github.com/argmaxinc/WhisperKit) running directly on the Apple Neural Engine. Zero telemetry, zero cloud data transfer, zero API fees.
- 🌊 **Liquid Glass SwiftUI Design** — Built natively for macOS with live audio waveforms, smooth animations, and light/dark theme support.
- ✈️ **Offline-First** — The Base model is bundled right inside the app bundle (~147MB), meaning Murmur works immediately on airplanes or subways with no network connection.

---

<img src="docs/images/features.jpg" alt="Murmur Key Features" width="100%" />

---

## 🚀 Quick Start (Development)

### Prerequisites
- macOS 13.0 or later (Optimized for Apple Silicon M1/M2/M3/M4)
- Xcode 15+ / Swift 5.9+

### Build & Run
Clone the repository and run the build script:

```bash
git clone https://github.com/GopiKrishnaRakesh/Murmur.git
cd Murmur
./build.sh run
```

This compiles Murmur, signs it with your local Apple Development identity, stages it at `./Murmur.app`, and launches it.

---

## ⚙️ First-Run Permissions

On initial launch, Murmur will guide you through:
1. **Microphone**: Needed to hear your voice.
2. **Accessibility**: Needed to insert text directly into other applications.
3. **Screen / System Audio Capture (Optional)**: Needed for two-way meeting recording.

---

## 📦 Bundled Offline Models

The **Whisper Base (en)** Core ML model and tokenizers are bundled inside `Resources/BundledModels/openai_whisper-base.en`, enabling instant offline dictation.

To switch to **Tiny** or **Small** models:
- Open Murmur Settings ▸ **AI Engine**.
- Select your preferred model (downloaded once and cached locally).

---

## 🛠️ Architecture

| Component / File | Responsibility |
| :--- | :--- |
| `main.swift` / `AppDelegate.swift` | App lifecycle, status bar item, popovers, floating HUD window |
| `AppState.swift` | Central observable state manager (engine, hotkeys, permissions, insertion) |
| `FillerFilter.swift` | Real-time heuristic & regex filter for hesitation sounds, stutters, and discourse fillers |
| `WhisperEngine.swift` | CoreML WhisperKit integration leveraging Apple Neural Engine |
| `MeetingRecorder.swift` | Manages dual-stream audio capture (mic + system) and rolling transcriptions |
| `TextInserter.swift` | Inserts processed text into active accessibility elements |
| `HotKeyManager.swift` | Global Carbon hotkey event tap |
| `SummaryService.swift` | On-device summarization using Apple Foundation Models (macOS 26+) or heuristics |
| `Theme.swift` | Liquid glass styling, palettes, and animated audio waveforms |

---

## 🤝 Contributing

Contributions, issues, and feature requests are welcome! Feel free to check the [issues page](https://github.com/GopiKrishnaRakesh/Murmur/issues).

---

## 📄 License

Distributed under the MIT License. See `LICENSE` for more information.

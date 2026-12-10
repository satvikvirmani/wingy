# Wingy

A little animated companion for your Mac. Wingy flies around your screen and reacts to what you do: headphones for music, popcorn for YouTube, a tiny laptop when you code, a nap when you step away.

[![Watch the 45-second Wingy video](https://raw.githubusercontent.com/satvikvirmani/wingy/main/docs/video/wingy.jpg)](https://satvikvirmani.github.io/wingy/video/wingy.mp4)

▶ [Watch the 45-second video](https://satvikvirmani.github.io/wingy/video/wingy.mp4)

**[Download Wingy with chat](https://github.com/satvikvirmani/wingy/releases/download/v1.0.0-full/Wingy-Full-1.0.0.zip)** · [Wingy Lite](https://github.com/satvikvirmani/wingy/releases/tag/v1.0.0) · [Website](https://satvikvirmani.github.io/wingy/)

This is the `chat-and-sound` branch: the full edition, with sound effects and a voice chat friend that runs on a local AI model.

Free, open source, for macOS 13 Ventura and later, universal (Apple silicon and Intel).

## Two editions

| | **Wingy Lite** (`main` branch) | **Wingy with chat** (this branch) |
|---|---|---|
| Reactions to apps, YouTube, music, idle | ✓ | ✓ |
| Sings along to Apple Music | ✓ | ✓ |
| Sound effects | | ✓ |
| Voice chat with a local AI (Ollama) | | ✓ |
| CPU while roaming | ~13–17% | ~20% (more while chatting) |
| Download | 340 KB | 500 KB, plus Ollama and a model if you use chat |

Pick Lite unless you want to talk to Wingy.

## What it reacts to

- **YouTube and video:** watches TV with popcorn and guesses the genre from the tab title: ramen for food, sunglasses for travel, a blanket for scary, and more.
- **Apple Music:** puts headphones on and sings the song's chorus line by line from synced lyrics.
- **Coding** (Xcode, VS Code, Terminal and others): opens its own tiny laptop and types along (it pretends to hit a bug, then cheers; it never touches your code).
- **Working, browsing, gaming, meetings, chat apps:** each has its own prop and pose.
- **Away from the keyboard:** gets drowsy after 30 seconds and falls asleep at 75. Move the mouse to wake it.

Drag it, click it, shake it, or call it over with ⌘W. Everything else is in the menu-bar icon: follow-my-screen, roam when idle, energy, size, sing along, open at login, hide.

## Sound and chat

- **Sound effects:** giggles, boings, a squeaky "yoo-hoo!". Synthesised on the fly, no audio files. Turn them on in the menu; they go quiet during meetings and soften while music plays.
- **Chat buddy:** Wingy listens to you and talks back, with a bit of attitude. Off by default.
  1. Install [Ollama](https://ollama.com) and open it.
  2. Pull a small, fast model: `ollama pull llama3.2:3b` (about 2 GB). Wingy picks llama3.2, gemma3, llama3.1, phi, mistral or qwen2.5 if you have them.
  3. Choose **Chat buddy (local AI) → Turn chat on** in Wingy's menu and allow the microphone and speech recognition.
  4. **Turn chat off (frees memory)** unloads the model. If your Mac feels slow, turn chat off or use Wingy Lite.

## Install

1. Download the zip from [Releases](https://github.com/satvikvirmani/wingy/releases) and unzip it.
2. Drag **Wingy.app** into Applications.
3. The first time, **right-click Wingy and choose Open**, then Open again. Wingy is signed ad hoc, not notarized, so a normal double-click is blocked by Gatekeeper. If macOS still refuses, run:
   ```bash
   xattr -dr com.apple.quarantine /Applications/Wingy.app
   ```
4. Allow **Automation** when macOS asks (once per browser and for Music), so Wingy can read the tab title or song. Find Wingy in the menu bar. Microphone and speech recognition are asked for only when you turn chat on.

To uninstall, choose Quit Wingy from its menu and drag the app to the Trash.

## Privacy

Wingy runs entirely on your Mac and stores nothing.

- **The app in front:** checked every two seconds and on each app switch.
- **The browser tab:** its address and title in Safari or Chrome, only with your Automation permission.
- **The song playing:** title, artist and position from Apple Music. The title and artist are the only data that ever leave your Mac, sent to [lrclib.net](https://lrclib.net) for lyrics. Turn off "Sing along" to stop that.
- **Chat edition only:** your voice is transcribed on the Mac, answered by Ollama on 127.0.0.1, and the conversation is wiped when chat stops.

## Build from source

You need macOS 13+ and Swift 5.9+ (Xcode or the Command Line Tools).

```bash
./build.sh --run        # build build/Wingy.app for this Mac and open it
./build.sh --release    # universal build, zipped to build/Wingy-Full-<version>.zip
./build.sh --without-chat   # leave the chat buddy (microphone, local AI) out entirely
```

## Layout

- `web/`: the character, an SVG rig (`wingy.js`) and its motion (`wingy.css`), shown in a transparent WebKit view.
- `mac/Sources/Wingy/`: the menu-bar app (window, movement, activity detection, lyrics, `ChatBuddy.swift`).
- `design/`: the motion sheet, every pose and reaction on one page.
- `build.sh`: build, run and package.

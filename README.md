# Wingy

A little animated companion for your Mac. Wingy flies around your screen and reacts to what you do: headphones for music, popcorn for YouTube, a tiny laptop when you code, a nap when you step away.

[![Watch the 45-second Wingy video](docs/video/wingy.jpg)](https://satvikvirmani.github.io/wingy/video/wingy.mp4)

▶ [Watch the 45-second video](https://satvikvirmani.github.io/wingy/video/wingy.mp4)

**[Download Wingy Lite](https://github.com/satvikvirmani/wingy/releases/download/v1.0.0/Wingy-Lite-1.0.0.zip)** · [Wingy with chat](https://github.com/satvikvirmani/wingy/releases/tag/v1.0.0-full) · [Website](https://satvikvirmani.github.io/wingy/)

Free, open source, for macOS 13 Ventura and later, universal (Apple silicon and Intel).

## Two editions

| | **Wingy Lite** (this branch, `main`) | **Wingy with chat** (`chat-and-sound` branch) |
|---|---|---|
| Reactions to apps, YouTube, music, idle | ✓ | ✓ |
| Sings along to Apple Music | ✓ | ✓ |
| Sound effects | | ✓ |
| Voice chat with a local AI (Ollama) | | ✓ |
| CPU while roaming | ~13–17% | ~33% |
| Download | 340 KB | ~350 KB, plus Ollama and a model if you use chat |

Pick Lite unless you want to talk to Wingy.

## What it reacts to

- **YouTube and video:** watches TV with popcorn and guesses the genre from the tab title: ramen for food, sunglasses for travel, a blanket for scary, and more.
- **Apple Music:** puts headphones on and sings the song's chorus line by line from synced lyrics.
- **Coding** (Xcode, VS Code, Terminal and others): opens its own tiny laptop and types along (it pretends to hit a bug, then cheers; it never touches your code).
- **Working, browsing, gaming, meetings, chat apps:** each has its own prop and pose.
- **Away from the keyboard:** gets drowsy after 30 seconds and falls asleep at 75. Move the mouse to wake it.

Drag it, click it, shake it, or call it over with ⌘W. Everything else is in the menu-bar icon: follow-my-screen, roam when idle, energy, size, sing along, open at login, hide.

## Install

1. Download the zip from [Releases](https://github.com/satvikvirmani/wingy/releases) and unzip it.
2. Drag **Wingy.app** into Applications.
3. The first time, **right-click Wingy and choose Open**, then Open again. Wingy is signed ad hoc, not notarized, so a normal double-click is blocked by Gatekeeper. If macOS still refuses, run:
   ```bash
   xattr -dr com.apple.quarantine /Applications/Wingy.app
   ```
4. Allow **Automation** when macOS asks (once per browser and for Music), so Wingy can read the tab title or song. Find Wingy in the menu bar.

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
./build.sh --release    # universal build, zipped to build/Wingy-Lite-<version>.zip
```

## Layout

- `web/`: the character, an SVG rig (`wingy.js`) and its motion (`wingy.css`), shown in a transparent WebKit view.
- `mac/Sources/Wingy/`: the menu-bar app (window, movement, activity detection, lyrics).
- `docs/`: the website, served by GitHub Pages.
- `build.sh`: build, run and package.

# Wingy

A little animated desktop companion for macOS. Wingy floats around your screen and reacts to what you're doing:

- **YouTube / video** — watches TV with popcorn, and reacts to the kind of video (food, travel, music, gaming, sports, comedy, scary, animals, learning)
- **Music** — puts headphones on and sings the chorus of the Apple Music song that's playing (synced lyrics from lrclib.net)
- **Coding, working, browsing, gaming, meetings, chatting**
- **Idle** — gets drowsy, then falls asleep

Drag it around, click it, shake it. Everything lives in the menu-bar icon.

This is the lightweight version. The `chat-and-sound` branch adds sound effects and an optional local-AI voice chat buddy.

## Build

Requires macOS 13+ and the Swift toolchain (Xcode or Command Line Tools).

```bash
./build.sh --run
```

The app is built to `build/Wingy.app`. macOS asks once for Automation permission per browser / Music app so Wingy can see which tab or song is playing; nothing leaves your Mac except the song title + artist sent to lrclib.net for lyrics (turn off "Sing along" to disable).

## Layout

- `web/` — the character: an SVG rig (`wingy.js`) and all its motion (`wingy.css`), shown in a transparent WebKit view
- `mac/Sources/Wingy/` — the menu-bar app: window, movement, activity detection, lyrics

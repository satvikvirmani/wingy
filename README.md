# Wingy

A little animated desktop companion for macOS. Wingy floats around your screen and reacts to what you're doing — watching YouTube, listening to music (headphones on, sings the chorus of Apple Music songs), coding, working, gaming, and falls asleep when you're idle.

This branch (`chat-and-sound`) is the full version with:
- **Sound effects** — giggles, boings, "yoo-hoo!", "yippee!"
- **Chat buddy** — optional, fully local voice chat using an [Ollama](https://ollama.com) model (on-device speech recognition, nothing sent or saved). Build without it using `./build.sh --without-chat`.

The `main` branch is the lightweight version without chat and sound.

## Build

Requires macOS 13+ and the Swift toolchain (Xcode or Command Line Tools).

```bash
./build.sh --run
```

The app is built to `build/Wingy.app` and lives in the menu bar.

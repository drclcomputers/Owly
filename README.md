<div align="center">

# Owly

**A pixel owl who lives on your Mac desktop, and an AI assistant when you need one.**

![Owly dancing on a window, climbing the Dock, getting punched, hanging upside down and swinging in a birdcage](docs/owly.gif)

</div>

Remember the desktop helpers of the 90s - Clippy (the best), BonziBuddy (actually that's not the best example... Owly is not a virus) or even Microsoft Bob (remember that yellow dog)? Owly is one of those, with better manners and a real brain. He walks along your windows, climbs the Dock, naps, and flies off-screen to bring you sticks. Ask him something and he'll chat, open apps, find files or set a timer.

There's no Dock icon, just a small owl in the menu bar.

## Features

- **Knows your desktop.** He stands on real windows, rides along when you drag them, and falls when you close them.
- **Fun to bother.** Punch him, throw him, pet him, hang him upside down or put him in a birdcage.
- **Private by default.** Chat runs on Apple's on-device model. Cloud models are optional and use your own API key.
- **Does things on your Mac.** He handles apps, files, timers, music, volume, the clipboard and more, and asks before anything risky.
- **Yours to style.** Twelve feather colours, including the whole rainbow, three sizes, and sounds you can switch off.
- **Native and small.** Swift, Core Animation and SwiftUI, with no third-party dependencies. The art and Owly's own sounds are generated in code.

## Skins

Right-click Owly and open **Feathers** to change his colour.

<div align="center">

![Owly's twelve skins: Cardinal, Barn, Canary, Forest, Bluebird, Indigo, Midnight, Snowy, Mint, Pink, Gray and Dark](docs/owly-skins.png)

</div>

## Requirements

| | Needs |
|---|---|
| Owly | macOS 14 or later |
| On-device AI | macOS 26 or later with Apple Intelligence turned on |
| Building | Xcode 16 or later (26 or later to include the on-device AI) |

Without Apple Intelligence, everything else still works, and chat can use an API key or a local server.

## Install

### Homebrew

```
brew install --cask drclcomputers/tap/owly
```

Owly isn't notarized by Apple, because that needs a paid developer account. The cask clears the quarantine flag macOS puts on downloads, so he opens without a warning. If you'd rather approve him yourself, use the download below.

### Download

1. Get `Owly.zip` from the [latest release](https://github.com/drclcomputers/Owly/releases/latest), unzip it and move Owly to your Applications folder.
2. Open him. macOS will block him the first time.
3. Go to **System Settings > Privacy & Security**, scroll down to **Security** and click **Open Anyway**.

### Build from source

1. Clone or download this repository.
2. Open `Owly.xcodeproj` in Xcode and press **Run** (⌘R).

You don't need a paid developer account. The project is set to *Sign to Run Locally*. If macOS keeps asking for the same permissions after each rebuild, pick your own team under **Signing & Capabilities**.

However you install him, no window opens: look for the owl on your desktop and in the menu bar.

## Playing with Owly

| Do this | What happens |
|---|---|
| Click him | A punch. Keep going and he gets dizzy, then cross |
| Drag him | Carries him. Let go while moving to throw him |
| Stroke the cursor back and forth over him | Pets him |
| Hold his head to a window's top edge and let go | He hangs upside down by his feet |
| Drop him on the cage | Locks him in. Double-click the cage to let him out |
| Drag the cage to a window's top edge | Hangs it there, swinging |
| Drop files on him | He takes them in his beak and opens the chat |
| Press **+** in the chat, or type `@` and part of a file name | Gives him files or folders |
| Press ⌃⌥O, or ⌥-click him | Opens the chat |
| Right-click him, or click the menu bar owl | Tricks, behaviour, cage, sounds, colours, size and settings |

## The assistant

By default, Owly uses Apple's on-device model. If a request looks too hard for it, or it gets stuck, he passes it to a cloud model, but only if you've set one up. Each reply shows which model answered. You can also choose on-device only or cloud only in Settings.

**Cloud options:** OpenRouter, Claude, OpenAI, or any OpenAI-compatible server, including local ones like Ollama and LM Studio.

**What he can do**

- Open apps, websites and files
- Find, read, write, move and trash files
- Set timers and report battery, disk space and uptime
- Control volume, music and dark mode
- Read and copy to the clipboard
- With a cloud model: read web pages, and run AppleScript or Terminal commands

### Privacy and safety

- API keys are stored in the macOS Keychain. Cloud requests go straight from your Mac to the provider you chose.
- When a cloud model answers, it receives your message and the recent conversation. For the strictest setup, choose **On-device only**.
- He shows you the details and asks before changing a file, running any script or command, or sending a cloud model your clipboard or a file you didn't hand him.
- After he reads outside text, such as a web page or file, he also confirms simple actions like opening a link. That guards against hidden instructions in the text.

> [!WARNING]
> Scripts and commands run with your permissions. Read them before you allow them.

## Good to know

- **Dock size:** he estimates how big the Dock is. If he misses its edges, adjust the sliders in Settings until the outline matches. Accessibility access gives him the exact position, but it's optional.
- **Dock placement:** the bottom, left and right all work. He ignores a Dock that hides automatically.
- **App Sandbox:** it's off on purpose. With it on, he couldn't reach your files or control other apps.
- **Timers:** they're lost if you quit Owly.
- **Full-screen apps:** he stays out of them, but the chat shortcut still works.

## Project structure

```
Owly/
├── App/       Startup, menus and preferences
├── Owl/       Pixel art, physics, tricks, cage and sounds
├── Desktop/   Finding windows and the Dock, mouse handling, drawing
├── AI/        Models, tools and approvals
└── UI/        Chat, speech bubble and settings
```

Good places to start tinkering:

- **Redraw the owl:** `Owl/Sprite.swift` holds him as ASCII grids, one character per pixel.
- **Change what he does:** `nextIdea` in `Owl/Engine.swift` sets how often he picks each trick.
- **Rewrite his jokes:** `Lines` in `Desktop/OwlController.swift`.
- **Change his personality:** `persona` in `AI/Assistant.swift`.
- **Teach him a new skill:** describe it in `AI/Tools.swift`, then carry it out in `AI/MacTools.swift`.

## Acknowledgements

- **This project was mainly built by Claude. I wanted to test the new Opus 5.6 model and see if it can fully design an assistant like this one with just a few prompts (only took ONE to produce a fully working version and another one to add the cage and sounds). My only touch in this project was the idea, name and some small bug fixes. Everything else was written and created by Claude, including the owl sprites.**

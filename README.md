# Owly

A pixel owl who lives on your Mac desktop. He walks on your windows, climbs the Dock, flies, naps, brings you sticks, and doubles as an AI assistant. No Dock icon, just a small owl in the menu bar.

## Run it

1. Open `Owly.xcodeproj` in Xcode.
2. Press Run (⌘R). There's no Dock icon and no window: look for the owl on your desktop and in the menu bar.

Needs macOS 14 or later. The on-device AI needs Xcode 26 or later to build, and macOS 26 or later with Apple Intelligence turned on. Everything else works without it.

## Playing with him

| Do this | He does this |
|---|---|
| Click | Gets punched. Keep going and he gets dizzy, then cross |
| Drag | Gets carried. Let go while moving to throw him |
| Stroke the cursor back and forth | Gets petted |
| Right-click, or the menu bar owl | Menu: chat, tricks, behaviour, feathers, size |
| Drop a file on him | Holds it in his beak and asks what to do with it |
| ⌃⌥O or ⌥-click | Opens the chat |

## The AI

**On-device first** (the default) uses Apple's model for free and privately. If a request looks too hard, or that model hands it off or fails, and you've added an API key, it goes to your cloud model instead. Each reply says which one answered. Settings also has on-device only and cloud only.

Providers: OpenRouter, Claude, OpenAI, or any OpenAI-compatible server (Ollama and LM Studio work without a key). Keys are stored in the macOS Keychain. You can type any model name; the greyed-out one is the default.

He can open apps, sites and files, find, read, write, move and trash files, set timers, check battery and disk space, change volume, music and dark mode, and use the clipboard. Cloud models can also read web pages, run AppleScript (Mail, Calendar, Notes…) and run Terminal commands.

**What he asks about first:** creating, replacing, moving or trashing a file, every script or command, and sending the cloud a file or your clipboard (unless you gave him the file yourself). Once he has read outside text, he also confirms simple things like opening a link, in case that text was trying to boss him around. Read scripts before you allow them: they run with your permissions.

## Good to know

- **Dock edges are estimated** unless you allow Accessibility in Settings. macOS doesn't share the exact position otherwise. He only climbs a visible Dock at the bottom of the screen.
- **Rebuilding can reset permissions.** The project is set to Sign to Run Locally, so macOS may ask again about the Keychain, Accessibility and Automation after a rebuild. Picking your own team under Signing & Capabilities (a free Apple Account works) mostly stops that.
- **Leave App Sandbox off**, or he can't reach your files, other apps or Terminal commands.
- **Timers live in memory** and are lost if you quit him.
- He stays out of full-screen apps, but the chat shortcut still works there.

## Changing him

| File | What's in it |
|---|---|
| `Owl/Sprite.swift` | The owl himself, as ASCII pixel grids, plus colour themes |
| `Owl/Engine.swift` | Physics, tricks and how often he picks each one (`nextIdea`) |
| `AI/Tools.swift` | What the AI may ask for |
| `AI/MacTools.swift` | How each of those is carried out, and what needs approval |
| `Desktop/OwlController.swift` | Mouse handling and his one-liners (`Lines`) |
| `AI/Assistant.swift` | His personality and the on-device or cloud decision |

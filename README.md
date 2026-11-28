# DebugRemake

> DebugPlus but better?!

A Balatro mod for **Steamodded** built for **Android**. It puts a floating icon on screen that opens a live log window and a cheat menu, so you can debug your mods and test runs without a PC or a console.

Author: **SenkuMC** | Version: **1.0.1**

---

## Why this mod exists

Debugging Balatro mods on a phone is painful. You can't see the console, crashes just close the game, and testing a joker means grinding a real run to reach the situation you need.

DebugRemake fixes that:

- See the game log live while you play.
- Get a plain-language explanation of errors, with the likely cause and fix.
- Keep the log of a crashed session and read it on the next launch.
- Cheat in resources, progress and cards to test things quickly.

---

## Features

### Floating icon
- Always on top, tap to open or close the window.
- Drag it anywhere. It can snap to the left or right edge.
- Fades when idle, lights up when something happens.
- Shows a red badge with the number of unseen errors and pulses when a new error comes in.

### Live log
- Captures `print()` and the Steamodded `send*Message` functions (trace, debug, info, warn, error, fatal).
- Filter by level: **ALL**, **INFO**, **WARN**, **ERR**.
- Repeated lines are merged into one line with a counter (for example `x676`) so spam doesn't flood the view.
- Errors are highlighted.
- Auto-scroll follows new lines. Scroll up to pause, tap the arrow button to jump back down.
- **Copy Log** copies the log to the clipboard so you can paste it anywhere.
- **Clear** empties the log.

### Automatic error analysis
Press **Analyze** to scan the log and get a report that includes:

- A title for each problem (nil index, nil call, arithmetic on a non-number, wrong argument, missing module, missing atlas, duplicate key, `loc_vars` errors, and more).
- Where it happened: file, line, variable and mod name when they can be found.
- Why it probably happened and how to fix it.
- The most frequent warnings.

**Copy Analysis** copies the full report, handy for sending to someone (or an AI assistant) together with the code of the broken file.

### Crash log recovery
If the game crashes, the last part of the log is saved to disk. On the next launch it is loaded back at the top of the log under a "previous session" marker, so you can see what went wrong.

### Cheats (in a run)
**Resources**
- Money, hands, discards, hand size, joker slots, consumable slots (adjustable with +/- buttons).

**Progress**
- Round and ante.
- **Win Round** and **Win Ante** buttons.

**Selected cards and jokers**
- Apply an enhancement, seal, edition, suit or rank to the selected playing cards.
- Apply an edition or a sticker (eternal, perishable, rental) to the selected jokers.
- Duplicate or delete the selection.

Enhancements, seals and editions come from the game's own pools, so modded ones show up too.

### Window and settings
- Move the window by its title bar and resize it from the edges and corners.
- **Settings** tab: icon size, log font size, UI scale, window opacity, idle icon opacity, max log lines, snap icon to edge, auto-open on error, capture `print()`, merge repeated logs.
- **Reset Position** puts the icon and window back to default.
- Settings are saved between sessions.
- A Steamodded **Config** tab with the main options is also available from the mods menu.

---

## Requirements

- Balatro with [Steamodded](https://github.com/Steamodded/smods)
- Android is the main target. The window also works on desktop, where **F8** toggles it.

Developed and checked against Balatro 1.0.1o and Steamodded v26.1002.0.

---

## Installation

1. Download the latest release zip.
2. Extract it so you have a `DebugRemake` folder.
3. Put the `DebugRemake` folder inside your Balatro `Mods` folder.
4. Start the game. The floating icon appears on the right side of the screen.

Folder layout:

```
Mods/
└── DebugRemake/
    ├── DebugRemake.json
    ├── main.lua
    ├── config.lua
    └── assets/
        ├── 1x/senku.png
        └── 2x/senku.png
```

---

## How to use

1. Tap the icon to open the window.
2. Use the tabs at the top: **Log**, **Cheats**, **Settings**.
3. In **Log**, filter by level, copy the log or press **Analyze**.
4. In **Cheats**, start or continue a run first. Outside a run the menu tells you it isn't available.
5. Tap the red **X** or the icon again to close.

---

## Notes

- Cheats change your current run. Use them on test runs, not on a profile you care about.
- The log is kept in memory, capped by the **Max log lines** setting.
- If the icon is in your way, drag it somewhere else or lower its size in Settings.

---

## Credits

Made by SenkuMC. Inspired by DebugPlus.

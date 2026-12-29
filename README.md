# Halves

Snap the focused window to the left or right half of the screen, and keep
pushing it across displays. A single Objective-C file with no dependencies
beyond the macOS SDK.

| Action     | Default     | Behaviour                                                       |
|------------|-------------|-----------------------------------------------------------------|
| `left`     | `cmd+left`  | Left half; if already there, right half of the display to the west |
| `right`    | `cmd+right` | Right half; if already there, left half of the display to the east |
| `maximize` | `cmd+up`    | Fill the display                                                 |
| `restore`  | `cmd+down`  | Return to the frame the window had before Halves first moved it |

## Build and install

```sh
make            # build and sign build/Halves.app
make run        # run it in the foreground
make install    # copy to ~/Applications and start at login (LaunchAgent)
make uninstall
make log        # follow its log
```

Signing uses the first "Apple Development" identity in your keychain
(override with `make IDENTITY="..."`). A stable signature keeps the
Accessibility permission across rebuilds; grant it once in System Settings ▸
Privacy & Security ▸ Accessibility.

## Configuration

`~/.config/halves/config.json`. It is read at launch; after editing it, choose
"Reload Config" in the menu bar. "Open Config…" creates it with the defaults if
it is missing.

```json
{
  "hotkeys": {
    "left": "cmd+left",
    "right": "cmd+right",
    "maximize": "cmd+up",
    "restore": "ctrl+alt+down"
  }
}
```

- Format: modifiers and a key joined by `+`, case-insensitive.
- Modifiers: `cmd`/`command`, `ctrl`/`control`, `alt`/`opt`/`option`, `shift`.
- Keys: `left right up down return enter tab space escape delete
  forwarddelete home end pageup pagedown f1`–`f20`, or any single character
  (`h`, `1`, `]`, `+`). Characters follow your keyboard layout.
- A missing action keeps its default; `null` or `""` disables it.

If the file is invalid, Halves keeps the hotkeys it had. Problems (bad JSON,
unknown keys, a hotkey another app already took, missing Accessibility access)
turn the menu bar icon into a warning triangle and are listed in its menu.

## Menu bar

Open Config…, Reload Config, Quit Halves. Quit stays quit until the next login
(the LaunchAgent only restarts Halves after a crash) or until you open
`~/Applications/Halves.app`.

# Halves

Snap the focused window to the left or right half of the screen, and keep
pushing it across displays. A few Objective-C files with no dependencies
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
make install    # copy to ~/Applications and start it from there
make restart    # quit and reopen the installed copy
make uninstall
make log        # follow its log
make test       # run the unit tests (needs Xcode)
make version    # print the version the build will get
```

The version comes from git, not from any file: a build on tag `v1.2.0` is
`1.2.0`, and later commits are `1.2.0-3-g<commit>` (plus `-dirty` with
uncommitted changes). To release, tag the commit `vX.Y.Z`. Building without
git, pass `make VERSION=1.2.3`.

To start Halves when you log in, choose "Start at Login" in its menu bar menu.
Do this from the installed copy: the login item remembers where the app was
when you turned it on. Turn it off before `make uninstall`, or System Settings
▸ General ▸ Login Items keeps an entry for the deleted app.

The menu bar icon and the app icon are drawn from `halves.svg` at build time by
`tools/render.m` (into `build/menubar.pdf` and `build/AppIcon.icns`); edit the
SVG and run `make` to update both.

Signing uses the first "Apple Development" identity in your keychain
(override with `make IDENTITY="..."`). A stable signature keeps the
Accessibility permission across rebuilds; grant it once in System Settings ▸
Privacy & Security ▸ Accessibility.

## Configuration

`~/.config/halves/config.json`. It is read at launch; after editing it, choose
"Reload Config" in the menu bar. "Open Config…" opens it in your default
plain-text editor (TextEdit unless you have changed it), and "Show Config in
Finder" reveals it. Both create it with the defaults if it is missing.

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

Open Config…, Show Config in Finder, Reload Config, Start at Login, About
Halves (version, copyright and license), Quit Halves. Start at Login can
also be switched off in System Settings ▸ General ▸ Login Items; the menu then
shows it as off there, and choosing it opens that page. Quit stays quit until
the next login (if Start at Login is on) or until you open
`~/Applications/Halves.app`. Halves is not restarted if it crashes.

## License

Copyright (C) 2026 Brandon Atkinson

Halves is free software: you can redistribute it and/or modify it under the
terms of the GNU General Public License as published by the Free Software
Foundation, either version 3 of the License, or (at your option) any later
version. See [LICENSE](LICENSE).

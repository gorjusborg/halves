// Copyright (C) 2026 Brandon Atkinson
// SPDX-License-Identifier: GPL-3.0-or-later
// Hotkey parsing.
//
// A hotkey is "mod+mod+key", case-insensitive, e.g. "cmd+left", "ctrl+alt+h",
// "cmd+shift+]", "f13". Named keys have fixed key codes. Single characters are
// looked up in layoutKeys (character -> key code for the current keyboard
// layout), so "cmd+h" means the key that types h on your layout, not the key
// where h sits on a US keyboard.

#import <Foundation/Foundation.h>

// On success sets *keyCode and *modifiers (Carbon cmdKey, optionKey, ...). On
// failure sets *error to a short description and returns NO.
BOOL ParseHotkey(NSString *spec, NSDictionary<NSString *, NSNumber *> *layoutKeys, UInt32 *keyCode,
                 UInt32 *modifiers, NSString **error);

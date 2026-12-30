// Copyright (C) 2026 Brandon Atkinson
// SPDX-License-Identifier: GPL-3.0-or-later
#import "hotkey.h"

#import <Carbon/Carbon.h>

static NSDictionary<NSString *, NSNumber *> *NamedKeys(void) {
    static NSDictionary *keys;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableDictionary *m = [@{
            @"left" : @(kVK_LeftArrow),
            @"right" : @(kVK_RightArrow),
            @"up" : @(kVK_UpArrow),
            @"down" : @(kVK_DownArrow),
            @"return" : @(kVK_Return),
            @"enter" : @(kVK_ANSI_KeypadEnter),
            @"tab" : @(kVK_Tab),
            @"space" : @(kVK_Space),
            @"escape" : @(kVK_Escape),
            @"esc" : @(kVK_Escape),
            @"delete" : @(kVK_Delete),
            @"backspace" : @(kVK_Delete),
            @"forwarddelete" : @(kVK_ForwardDelete),
            @"home" : @(kVK_Home),
            @"end" : @(kVK_End),
            @"pageup" : @(kVK_PageUp),
            @"pagedown" : @(kVK_PageDown),
        } mutableCopy];
        const int fkeys[] = {kVK_F1,  kVK_F2,  kVK_F3,  kVK_F4,  kVK_F5,  kVK_F6,  kVK_F7,
                             kVK_F8,  kVK_F9,  kVK_F10, kVK_F11, kVK_F12, kVK_F13, kVK_F14,
                             kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20};
        for (int i = 0; i < 20; i++) m[[NSString stringWithFormat:@"f%d", i + 1]] = @(fkeys[i]);
        keys = m;
    });
    return keys;
}

BOOL ParseHotkey(NSString *spec, NSDictionary<NSString *, NSNumber *> *layoutKeys, UInt32 *keyCode,
                 UInt32 *modifiers, NSString **error) {
    NSString *s = [[spec lowercaseString] stringByReplacingOccurrencesOfString:@" " withString:@""];
    NSString *keyName, *modPart;
    if ([s hasSuffix:@"++"] || [s isEqualToString:@"+"]) { // the "+" key itself
        keyName = @"+";
        modPart = [s substringToIndex:s.length - 1];
    } else {
        NSRange r = [s rangeOfString:@"+" options:NSBackwardsSearch];
        keyName = r.location == NSNotFound ? s : [s substringFromIndex:NSMaxRange(r)];
        modPart = r.location == NSNotFound ? @"" : [s substringToIndex:r.location];
    }

    UInt32 mods = 0;
    for (NSString *m in [modPart componentsSeparatedByString:@"+"]) {
        if (m.length == 0) continue;
        if ([m isEqualToString:@"cmd"] || [m isEqualToString:@"command"]) mods |= cmdKey;
        else if ([m isEqualToString:@"ctrl"] || [m isEqualToString:@"control"]) mods |= controlKey;
        else if ([m isEqualToString:@"alt"] || [m isEqualToString:@"opt"] || [m isEqualToString:@"option"]) mods |= optionKey;
        else if ([m isEqualToString:@"shift"]) mods |= shiftKey;
        else {
            *error = [NSString stringWithFormat:@"unknown modifier \"%@\"", m];
            return NO;
        }
    }

    NSNumber *code = NamedKeys()[keyName] ?: layoutKeys[keyName];
    if (!code) {
        *error = keyName.length ? [NSString stringWithFormat:@"unknown key \"%@\"", keyName] : @"missing key";
        return NO;
    }
    *keyCode = code.unsignedIntValue;
    *modifiers = mods;
    return YES;
}

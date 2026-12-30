// Copyright (C) 2026 Brandon Atkinson
// SPDX-License-Identifier: GPL-3.0-or-later
#import <Carbon/Carbon.h>
#import <XCTest/XCTest.h>

#import "hotkey.h"

@interface HotkeyTests : XCTestCase
@end

@implementation HotkeyTests {
    NSDictionary<NSString *, NSNumber *> *_layout;
    UInt32 _keyCode, _modifiers;
    NSString *_error;
}

- (void)setUp {
    // A fixed layout, so results don't depend on the machine's keyboard.
    _layout = @{@"h" : @4, @"]" : @30, @"+" : @24, @"1" : @18};
    _keyCode = _modifiers = 0xFFFF;
    _error = nil;
}

- (BOOL)parse:(NSString *)spec {
    UInt32 keyCode = 0, modifiers = 0;
    NSString *error = nil;
    BOOL ok = ParseHotkey(spec, _layout, &keyCode, &modifiers, &error);
    _keyCode = keyCode;
    _modifiers = modifiers;
    _error = error;
    return ok;
}

- (void)assertSpec:(NSString *)spec key:(UInt32)key mods:(UInt32)mods {
    XCTAssertTrue([self parse:spec], @"%@: %@", spec, _error);
    XCTAssertEqual(_keyCode, key, @"%@", spec);
    XCTAssertEqual(_modifiers, mods, @"%@", spec);
}

- (void)assertSpec:(NSString *)spec error:(NSString *)error {
    XCTAssertFalse([self parse:spec], @"%@", spec);
    XCTAssertEqualObjects(_error, error, @"%@", spec);
}

#pragma mark Valid

- (void)testDefaults {
    [self assertSpec:@"cmd+left" key:kVK_LeftArrow mods:cmdKey];
    [self assertSpec:@"cmd+right" key:kVK_RightArrow mods:cmdKey];
    [self assertSpec:@"cmd+up" key:kVK_UpArrow mods:cmdKey];
    [self assertSpec:@"cmd+down" key:kVK_DownArrow mods:cmdKey];
}

- (void)testIgnoresCaseAndSpaces {
    [self assertSpec:@"Cmd + Shift + Left" key:kVK_LeftArrow mods:cmdKey | shiftKey];
    [self assertSpec:@"F13" key:kVK_F13 mods:0];
}

- (void)testEveryModifierAndAlias {
    [self assertSpec:@"cmd+ctrl+alt+shift+h" key:4 mods:cmdKey | controlKey | optionKey | shiftKey];
    [self assertSpec:@"command+h" key:4 mods:cmdKey];
    [self assertSpec:@"control+h" key:4 mods:controlKey];
    [self assertSpec:@"opt+h" key:4 mods:optionKey];
    [self assertSpec:@"option+h" key:4 mods:optionKey];
}

- (void)testRepeatedModifierIsHarmless {
    [self assertSpec:@"cmd+cmd+h" key:4 mods:cmdKey];
}

- (void)testNamedKeys {
    [self assertSpec:@"return" key:kVK_Return mods:0];
    [self assertSpec:@"enter" key:kVK_ANSI_KeypadEnter mods:0];
    [self assertSpec:@"esc" key:kVK_Escape mods:0];
    [self assertSpec:@"escape" key:kVK_Escape mods:0];
    [self assertSpec:@"backspace" key:kVK_Delete mods:0];
    [self assertSpec:@"forwarddelete" key:kVK_ForwardDelete mods:0];
    [self assertSpec:@"pagedown" key:kVK_PageDown mods:0];
    [self assertSpec:@"f1" key:kVK_F1 mods:0];
    [self assertSpec:@"f20" key:kVK_F20 mods:0];
}

- (void)testLayoutCharacters {
    [self assertSpec:@"ctrl+alt+h" key:4 mods:controlKey | optionKey];
    [self assertSpec:@"cmd+shift+]" key:30 mods:cmdKey | shiftKey];
    [self assertSpec:@"cmd+1" key:18 mods:cmdKey];
}

- (void)testPlusKey {
    [self assertSpec:@"+" key:24 mods:0];
    [self assertSpec:@"cmd++" key:24 mods:cmdKey];
    [self assertSpec:@"cmd+shift++" key:24 mods:cmdKey | shiftKey];
    [self assertSpec:@"cmd + +" key:24 mods:cmdKey];
}

#pragma mark Invalid

- (void)testMissingKey {
    [self assertSpec:@"" error:@"missing key"];
    [self assertSpec:@"cmd+" error:@"missing key"];
    [self assertSpec:@"cmd+shift+" error:@"missing key"];
}

- (void)testUnknownModifier {
    [self assertSpec:@"hyper+h" error:@"unknown modifier \"hyper\""];
    [self assertSpec:@"cmd+fn+h" error:@"unknown modifier \"fn\""];
}

- (void)testUnknownKey {
    [self assertSpec:@"cmd+leftarrow" error:@"unknown key \"leftarrow\""];
    [self assertSpec:@"f21" error:@"unknown key \"f21\""];
    [self assertSpec:@"cmd+x" error:@"unknown key \"x\""]; // not in this layout
}

- (void)testModifierAloneIsNotAKey {
    [self assertSpec:@"cmd" error:@"unknown key \"cmd\""];
}

@end

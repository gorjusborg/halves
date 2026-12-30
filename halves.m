// Copyright (C) 2026 Brandon Atkinson
// SPDX-License-Identifier: GPL-3.0-or-later
// halves — snap the focused window to screen halves, across multiple displays.
//
//   left      left half; if already there, right half of the display to the west
//   right     right half; if already there, left half of the display to the east
//   maximize  fill the display
//   restore   restore the size/position the window had before it was first moved
//
// Hotkeys come from ~/.config/halves/config.json (see README.md), which is
// read at launch and again on Reload Config. A menu bar icon offers Open Config,
// Show Config in Finder, Reload Config, Start at Login, About and Quit, and
// turns into a warning when something is wrong.
//
// Frameworks only: AppKit (screens, menu bar, run loop), ApplicationServices
// (Accessibility), Carbon (global hotkeys, keyboard layout), ServiceManagement
// (login item), UniformTypeIdentifiers (finding the plain-text editor).

#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#import <Carbon/Carbon.h>
#import <ServiceManagement/ServiceManagement.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

#import "geometry.h"
#import "hotkey.h"

typedef NS_ENUM(UInt32, Action) {
    ActionLeft = 1,
    ActionRight,
    ActionMaximize,
    ActionRestore,
    ActionLast = ActionRestore,
};

static NSString *const kActionNames[] = {
    [ActionLeft] = @"left",
    [ActionRight] = @"right",
    [ActionMaximize] = @"maximize",
    [ActionRestore] = @"restore",
};

static NSString *const kDefaultHotkeys[] = {
    [ActionLeft] = @"cmd+left",
    [ActionRight] = @"cmd+right",
    [ActionMaximize] = @"cmd+up",
    [ActionRestore] = @"cmd+down",
};

static const OSType kHotKeySignature = 0x686C7673; // 'hlvs'

static const CGRect kLeftHalf = {{0.0, 0.0}, {0.5, 1.0}};
static const CGRect kRightHalf = {{0.5, 0.0}, {0.5, 1.0}};
static const CGRect kFull = {{0.0, 0.0}, {1.0, 1.0}};

// AXUIElement (window) -> NSValue(CGRect): window frame as a fraction of its
// display, captured the first time we touch the window. Keys compare via CFEqual.
static NSMapTable *gOriginalUnits;

static NSString *ConfigDir(void) { return [NSHomeDirectory() stringByAppendingPathComponent:@".config/halves"]; }
static NSString *ConfigPath(void) { return [ConfigDir() stringByAppendingPathComponent:@"config.json"]; }

#pragma mark - Geometry
//
// Accessibility uses global coordinates with the origin at the top-left of the
// primary display, y growing downward. AppKit uses the bottom-left, y upward.
// Everything below works in Accessibility coordinates.

static CGRect Flip(NSRect r) {
    CGFloat primaryHeight = NSScreen.screens.firstObject.frame.size.height;
    return CGRectMake(r.origin.x, primaryHeight - NSMaxY(r), r.size.width, r.size.height);
}

static CGRect FullFrame(NSScreen *s) { return Flip(s.frame); }
static CGRect UsableFrame(NSScreen *s) { return Flip(s.visibleFrame); }

static NSArray<NSValue *> *FullFrames(NSArray<NSScreen *> *screens) {
    NSMutableArray *frames = [NSMutableArray arrayWithCapacity:screens.count];
    for (NSScreen *s in screens) [frames addObject:[NSValue valueWithRect:FullFrame(s)]];
    return frames;
}

// The display the window overlaps most.
static NSScreen *ScreenForFrame(CGRect frame) {
    NSArray<NSScreen *> *screens = NSScreen.screens;
    NSUInteger i = IndexOfMostOverlap(frame, FullFrames(screens));
    return i == NSNotFound ? NSScreen.mainScreen : screens[i];
}

// The nearest display entirely to the west (direction < 0) or east (> 0).
static NSScreen *NeighborScreen(NSScreen *current, int direction) {
    NSArray<NSScreen *> *screens = NSScreen.screens;
    NSUInteger cur = [screens indexOfObjectIdenticalTo:current];
    if (cur == NSNotFound) return nil;
    NSUInteger i = IndexOfNeighbor(cur, FullFrames(screens), direction);
    return i == NSNotFound ? nil : screens[i];
}

#pragma mark - Accessibility

static id CopyAttribute(id element, CFStringRef attribute) {
    CFTypeRef value = NULL;
    if (AXUIElementCopyAttributeValue((__bridge AXUIElementRef)element, attribute, &value) != kAXErrorSuccess) {
        return nil;
    }
    return CFBridgingRelease(value);
}

static BOOL GetFrame(id window, CGRect *out) {
    id pos = CopyAttribute(window, kAXPositionAttribute);
    id size = CopyAttribute(window, kAXSizeAttribute);
    if (!pos || !size) return NO;
    CGPoint p;
    CGSize sz;
    if (!AXValueGetValue((__bridge AXValueRef)pos, kAXValueTypeCGPoint, &p)) return NO;
    if (!AXValueGetValue((__bridge AXValueRef)size, kAXValueTypeCGSize, &sz)) return NO;
    *out = (CGRect){p, sz};
    return YES;
}

static void SetSize(id window, CGSize size) {
    AXValueRef v = AXValueCreate(kAXValueTypeCGSize, &size);
    AXUIElementSetAttributeValue((__bridge AXUIElementRef)window, kAXSizeAttribute, v);
    CFRelease(v);
}

static void SetPosition(id window, CGPoint point) {
    AXValueRef v = AXValueCreate(kAXValueTypeCGPoint, &point);
    AXUIElementSetAttributeValue((__bridge AXUIElementRef)window, kAXPositionAttribute, v);
    CFRelease(v);
}

static void SetFrame(id app, id window, CGRect frame) {
    // Apps with "enhanced user interface" on (Chromium/Electron, when assistive
    // tech is detected) animate frame changes, so the following calls race
    // each other. Turn it off for the duration of the move.
    CFStringRef enhancedAttr = CFSTR("AXEnhancedUserInterface");
    id enhanced = CopyAttribute(app, enhancedAttr);
    BOOL wasEnhanced = enhanced && CFGetTypeID((__bridge CFTypeRef)enhanced) == CFBooleanGetTypeID() &&
                       CFBooleanGetValue((__bridge CFBooleanRef)enhanced);
    AXUIElementRef appRef = (__bridge AXUIElementRef)app;
    if (wasEnhanced) AXUIElementSetAttributeValue(appRef, enhancedAttr, kCFBooleanFalse);

    // Size, move, size again: an app may clamp the size to the display it is on
    // before the move, so the second resize applies the real target.
    SetSize(window, frame.size);
    SetPosition(window, frame.origin);
    SetSize(window, frame.size);

    if (wasEnhanced) AXUIElementSetAttributeValue(appRef, enhancedAttr, kCFBooleanTrue);
}

static void ForgetClosedWindows(void) {
    for (id window in [[gOriginalUnits keyEnumerator] allObjects]) {
        CFTypeRef role = NULL;
        AXError err = AXUIElementCopyAttributeValue((__bridge AXUIElementRef)window, kAXRoleAttribute, &role);
        if (role) CFRelease(role);
        if (err == kAXErrorInvalidUIElement) [gOriginalUnits removeObjectForKey:window];
    }
}

static void RememberOriginal(id window, CGRect frame, CGRect screen) {
    if ([gOriginalUnits objectForKey:window]) return;
    ForgetClosedWindows();
    [gOriginalUnits setObject:[NSValue valueWithRect:NSRectFromCGRect(ToUnit(frame, screen))] forKey:window];
}

#pragma mark - Actions

static void Perform(Action action) {
    NSRunningApplication *front = NSWorkspace.sharedWorkspace.frontmostApplication;
    if (!front) return;

    id app = CFBridgingRelease(AXUIElementCreateApplication(front.processIdentifier));
    AXUIElementSetMessagingTimeout((__bridge AXUIElementRef)app, 1.0);
    id window = CopyAttribute(app, kAXFocusedWindowAttribute);
    CGRect frame;
    if (!window || !GetFrame(window, &frame)) return;

    NSScreen *screen = ScreenForFrame(frame);
    CGRect usable = UsableFrame(screen);

    switch (action) {
        case ActionLeft:
        case ActionRight: {
            BOOL left = action == ActionLeft;
            CGRect here = FromUnit(left ? kLeftHalf : kRightHalf, usable);
            RememberOriginal(window, frame, usable);
            if (!Matches(frame, here)) {
                SetFrame(app, window, here);
            } else {
                NSScreen *next = NeighborScreen(screen, left ? -1 : 1);
                if (next) SetFrame(app, window, FromUnit(left ? kRightHalf : kLeftHalf, UsableFrame(next)));
            }
            break;
        }
        case ActionMaximize:
            RememberOriginal(window, frame, usable);
            SetFrame(app, window, FromUnit(kFull, usable));
            break;
        case ActionRestore: {
            NSValue *orig = [gOriginalUnits objectForKey:window];
            if (orig) {
                SetFrame(app, window, FromUnit(NSRectToCGRect(orig.rectValue), usable));
                [gOriginalUnits removeObjectForKey:window];
            }
            break;
        }
    }
}

#pragma mark - Hotkeys

// Character -> key code for the current (ASCII-capable) keyboard layout.
static NSDictionary<NSString *, NSNumber *> *LayoutKeys(void) {
    NSMutableDictionary *m = [NSMutableDictionary dictionary];
    TISInputSourceRef source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource();
    if (!source) return m;
    CFDataRef data = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData);
    if (data) {
        const UCKeyboardLayout *layout = (const UCKeyboardLayout *)CFDataGetBytePtr(data);
        // Ascending order, first match wins: main-row digits beat the keypad.
        for (UInt16 code = 0; code < 128; code++) {
            UInt32 deadKeys = 0;
            UniChar chars[4];
            UniCharCount length = 0;
            OSStatus err = UCKeyTranslate(layout, code, kUCKeyActionDisplay, 0, LMGetKbdType(),
                                          kUCKeyTranslateNoDeadKeysBit, &deadKeys, 4, &length, chars);
            if (err != noErr || length != 1 || chars[0] <= 0x20) continue;
            NSString *s = [[NSString stringWithCharacters:chars length:1] lowercaseString];
            if (!m[s]) m[s] = @(code);
        }
    }
    CFRelease(source);
    return m;
}

#pragma mark - Controller

static OSStatus OnHotKey(EventHandlerCallRef next, EventRef event, void *ctx) {
    (void)next;
    (void)ctx;
    EventHotKeyID hk;
    if (GetEventParameter(event, kEventParamDirectObject, typeEventHotKeyID, NULL, sizeof hk, NULL, &hk) == noErr &&
        hk.signature == kHotKeySignature && hk.id >= ActionLeft && hk.id <= ActionLast) {
        Perform((Action)hk.id);
    }
    return noErr;
}

// The app delegate: NSApplication runs the event loop and calls these methods
// at points in the app's life (launch finished, menu about to open, ...).
@interface Halves : NSObject <NSApplicationDelegate, NSMenuDelegate>
@end

@implementation Halves {
    NSStatusItem *_statusItem;
    EventHotKeyRef _hotKeys[ActionLast + 1];
    NSArray<NSString *> *_problems;
    BOOL _configLoaded;
    BOOL _trusted;
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    (void)notification;
    gOriginalUnits = [NSMapTable strongToStrongObjectsMapTable];
    _trusted = AXIsProcessTrusted();

    EventTypeSpec spec = {kEventClassKeyboard, kEventHotKeyPressed};
    InstallApplicationEventHandler(&OnHotKey, 1, &spec, NULL, NULL);

    _statusItem = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
    NSMenu *menu = [[NSMenu alloc] init];
    menu.autoenablesItems = NO;
    menu.delegate = self;
    _statusItem.menu = menu;

    [self loadConfig];

    // There is no public notification for Accessibility permission changes.
    __weak Halves *weakSelf = self;
    [NSTimer scheduledTimerWithTimeInterval:2.0
                                    repeats:YES
                                      block:^(NSTimer *t) {
                                          (void)t;
                                          [weakSelf checkTrust];
                                      }];
}

#pragma mark Config

- (void)loadConfig {
    NSData *data = [NSData dataWithContentsOfFile:ConfigPath()];
    NSMutableArray<NSString *> *problems = [NSMutableArray array];
    NSDictionary *hotkeys = @{};
    if (data) {
        NSError *jsonError;
        id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:&jsonError];
        if (![json isKindOfClass:NSDictionary.class]) {
            // Report it, but keep the hotkeys we already have.
            NSString *why = jsonError ? jsonError.localizedDescription : @"top level must be an object";
            [self reportProblems:@[ [NSString stringWithFormat:@"config.json is invalid: %@", why] ]];
            if (_configLoaded) return;
        } else {
            for (NSString *key in json) {
                if (![key isEqualToString:@"hotkeys"]) [problems addObject:[NSString stringWithFormat:@"unknown setting \"%@\"", key]];
            }
            id h = json[@"hotkeys"];
            if (h && ![h isKindOfClass:NSDictionary.class]) [problems addObject:@"\"hotkeys\" must be an object"];
            else if (h) hotkeys = h;
            for (NSString *name in hotkeys) {
                BOOL known = NO;
                for (Action a = ActionLeft; a <= ActionLast; a++) known |= [name isEqualToString:kActionNames[a]];
                if (!known) [problems addObject:[NSString stringWithFormat:@"unknown action \"%@\"", name]];
            }
        }
    }
    _configLoaded = YES;
    [self registerHotkeys:hotkeys problems:problems];
    [self reportProblems:problems];
}

- (void)registerHotkeys:(NSDictionary *)hotkeys problems:(NSMutableArray<NSString *> *)problems {
    for (Action a = ActionLeft; a <= ActionLast; a++) {
        if (_hotKeys[a]) UnregisterEventHotKey(_hotKeys[a]);
        _hotKeys[a] = NULL;
    }

    NSDictionary *layoutKeys = LayoutKeys();
    for (Action a = ActionLeft; a <= ActionLast; a++) {
        NSString *name = kActionNames[a];
        id spec = hotkeys[name] ?: kDefaultHotkeys[a];
        // null or "" disables the action.
        if (spec == NSNull.null || ([spec isKindOfClass:NSString.class] && [spec length] == 0)) continue;
        if (![spec isKindOfClass:NSString.class]) {
            [problems addObject:[NSString stringWithFormat:@"%@: expected a string like \"cmd+left\"", name]];
            continue;
        }

        UInt32 keyCode, modifiers;
        NSString *error;
        if (!ParseHotkey(spec, layoutKeys, &keyCode, &modifiers, &error)) {
            [problems addObject:[NSString stringWithFormat:@"%@: %@", name, error]];
            continue;
        }
        EventHotKeyID hk = {kHotKeySignature, a};
        OSStatus err = RegisterEventHotKey(keyCode, modifiers, hk, GetApplicationEventTarget(), 0, &_hotKeys[a]);
        if (err == eventHotKeyExistsErr) {
            [problems addObject:[NSString stringWithFormat:@"%@: %@ is already taken by another app", name, spec]];
        } else if (err != noErr) {
            [problems addObject:[NSString stringWithFormat:@"%@: could not register %@ (error %d)", name, spec, (int)err]];
        }
        if (err != noErr) _hotKeys[a] = NULL;
    }
}

- (void)reportProblems:(NSArray<NSString *> *)problems {
    _problems = [problems copy];
    for (NSString *p in _problems) NSLog(@"halves: %@", p);
    [self updateIcon];
}

#pragma mark Status item

- (void)checkTrust {
    BOOL trusted = AXIsProcessTrusted();
    if (trusted != _trusted) {
        _trusted = trusted;
        [self updateIcon];
    }
}

- (void)updateIcon {
    BOOL ok = _trusted && _problems.count == 0;
    // The logo, rendered from halves.svg into the bundle's Resources. The
    // system symbol stands in when the app is run outside its bundle.
    NSImage *image = ok ? [NSBundle.mainBundle imageForResource:@"menubar"] : nil;
    if (!image) {
        NSString *symbol = ok ? @"rectangle.split.2x1" : @"exclamationmark.triangle";
        image = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:@"Halves"];
    }
    image.accessibilityDescription = @"Halves";
    image.template = YES;
    _statusItem.button.image = image;
    _statusItem.button.toolTip = ok ? @"Halves" : @"Halves: needs attention";
}

- (NSMenuItem *)addItem:(NSString *)title action:(SEL)action key:(NSString *)key to:(NSMenu *)menu {
    NSMenuItem *item = [menu addItemWithTitle:title action:action keyEquivalent:key];
    item.target = self;
    item.enabled = action != NULL;
    return item;
}

- (void)menuNeedsUpdate:(NSMenu *)menu {
    [menu removeAllItems];
    _trusted = AXIsProcessTrusted();
    [self updateIcon];

    if (!_trusted) [self addItem:@"Grant Accessibility Access…" action:@selector(openAccessibility:) key:@"" to:menu];
    for (NSString *p in _problems) [self addItem:p action:NULL key:@"" to:menu];
    if (!_trusted || _problems.count) [menu addItem:NSMenuItem.separatorItem];

    [self addItem:@"Open Config…" action:@selector(openConfig:) key:@"," to:menu];
    [self addItem:@"Show Config in Finder" action:@selector(showConfig:) key:@"" to:menu];
    [self addItem:@"Reload Config" action:@selector(reloadConfig:) key:@"r" to:menu];
    [menu addItem:NSMenuItem.separatorItem];

    // Read the status each time: it can also be changed in System Settings.
    SMAppServiceStatus status = SMAppService.mainAppService.status;
    NSMenuItem *login = [self addItem:@"Start at Login" action:@selector(toggleStartAtLogin:) key:@"" to:menu];
    login.state = status == SMAppServiceStatusEnabled ? NSControlStateValueOn : NSControlStateValueOff;
    if (status == SMAppServiceStatusRequiresApproval) {
        // Registered, but the user switched it off in System Settings.
        login.title = @"Start at Login (Off in System Settings)…";
        login.state = NSControlStateValueMixed;
    }
    [menu addItem:NSMenuItem.separatorItem];

    [self addItem:@"About Halves" action:@selector(showAbout:) key:@"" to:menu];
    NSMenuItem *quit = [self addItem:@"Quit Halves" action:@selector(terminate:) key:@"q" to:menu];
    quit.target = NSApp;
}

// The standard About panel: icon, name and version from Info.plist, the
// copyright from NSHumanReadableCopyright, and the license notice below.
// The build version (CFBundleVersion) is left out: the Makefile derives it from
// the version, so it would only repeat part of it.
- (void)showAbout:(id)sender {
    (void)sender;
    NSMutableParagraphStyle *centered = [[NSMutableParagraphStyle alloc] init];
    centered.alignment = NSTextAlignmentCenter;
    NSDictionary *attrs = @{
        NSFontAttributeName : [NSFont systemFontOfSize:NSFont.smallSystemFontSize],
        NSForegroundColorAttributeName : NSColor.secondaryLabelColor,
        NSParagraphStyleAttributeName : centered,
    };
    NSMutableAttributedString *credits = [[NSMutableAttributedString alloc]
        initWithString:@"Halves is free software, licensed under the "
            attributes:attrs];
    NSMutableDictionary *link = [attrs mutableCopy];
    link[NSLinkAttributeName] = [NSURL URLWithString:@"https://www.gnu.org/licenses/gpl-3.0.html"];
    [credits appendAttributedString:[[NSAttributedString alloc] initWithString:@"GNU General Public License v3"
                                                                    attributes:link]];
    [credits appendAttributedString:[[NSAttributedString alloc]
                                        initWithString:@" or later. It comes with ABSOLUTELY NO WARRANTY. "
                                                       @"You may redistribute it under the terms of that license.\n\n"
                                            attributes:attrs]];
    link[NSLinkAttributeName] = [NSURL URLWithString:@"https://github.com/gorjusborg/halves"];
    [credits appendAttributedString:[[NSAttributedString alloc] initWithString:@"Source code" attributes:link]];

    // A menu bar app is never frontmost; bring it forward so the panel is visible.
    [NSApp activateIgnoringOtherApps:YES];
    [NSApp orderFrontStandardAboutPanelWithOptions:@{
        NSAboutPanelOptionCredits : credits,
        NSAboutPanelOptionVersion : @"",
    }];
}

- (void)openAccessibility:(id)sender {
    (void)sender;
    NSURL *url = [NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"];
    [NSWorkspace.sharedWorkspace openURL:url];
}

// The config file's URL, after writing one with the defaults if there is none.
- (NSURL *)ensureConfig {
    NSString *path = ConfigPath();
    if (![NSFileManager.defaultManager fileExistsAtPath:path]) {
        [NSFileManager.defaultManager createDirectoryAtPath:ConfigDir()
                                withIntermediateDirectories:YES
                                                 attributes:nil
                                                      error:nil];
        NSMutableString *json = [NSMutableString stringWithString:@"{\n  \"hotkeys\": {\n"];
        for (Action a = ActionLeft; a <= ActionLast; a++) {
            [json appendFormat:@"    \"%@\": \"%@\"%@\n", kActionNames[a], kDefaultHotkeys[a], a < ActionLast ? @"," : @""];
        }
        [json appendString:@"  }\n}\n"];
        [json writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
    }
    return [NSURL fileURLWithPath:path];
}

- (void)openConfig:(id)sender {
    (void)sender;
    NSURL *url = [self ensureConfig];
    // Open it in the plain-text editor rather than the app that claims .json,
    // which is Xcode wherever Xcode is installed.
    NSWorkspace *ws = NSWorkspace.sharedWorkspace;
    NSURL *editor = [ws URLForApplicationToOpenContentType:UTTypePlainText];
    if (editor) {
        [ws openURLs:@[ url ]
            withApplicationAtURL:editor
                   configuration:[NSWorkspaceOpenConfiguration configuration]
               completionHandler:nil];
    } else {
        [ws openURL:url];
    }
}

- (void)showConfig:(id)sender {
    (void)sender;
    [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[ [self ensureConfig] ]];
}

- (void)reloadConfig:(id)sender {
    (void)sender;
    [self loadConfig];
}

- (void)toggleStartAtLogin:(id)sender {
    (void)sender;
    SMAppService *service = SMAppService.mainAppService;
    if (service.status == SMAppServiceStatusRequiresApproval) {
        // Only the user can switch it back on, in System Settings.
        [SMAppService openSystemSettingsLoginItems];
        return;
    }
    NSError *error;
    BOOL ok = service.status == SMAppServiceStatusEnabled ? [service unregisterAndReturnError:&error]
                                                          : [service registerAndReturnError:&error];
    if (!ok) {
        NSLog(@"halves: could not change Start at Login: %@", error);
        // A menu bar app is never frontmost; bring it forward so the alert is visible.
        [NSApp activateIgnoringOtherApps:YES];
        [[NSAlert alertWithError:error] runModal];
    }
}

@end

int main(void) {
    @autoreleasepool {
        // One copy only: a second would find every hotkey already taken.
        NSString *bundleID = NSBundle.mainBundle.bundleIdentifier;
        if (bundleID) {
            for (NSRunningApplication *other in [NSRunningApplication runningApplicationsWithBundleIdentifier:bundleID]) {
                if (other.processIdentifier != getpid()) {
                    NSLog(@"halves: already running (pid %d)", other.processIdentifier);
                    return 0;
                }
            }
        }

        NSApplication *app = NSApplication.sharedApplication;
        app.activationPolicy = NSApplicationActivationPolicyAccessory;

        NSDictionary *opts = @{(__bridge id)kAXTrustedCheckOptionPrompt : @YES};
        if (!AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)opts)) {
            NSLog(@"halves: grant Accessibility access in System Settings > Privacy & Security");
        }

        // NSApp holds its delegate weakly; this local keeps it alive, since
        // [app run] does not return until the app quits.
        Halves *halves = [[Halves alloc] init];
        app.delegate = halves;
        [app run];
    }
    return 0;
}

// Copyright (C) 2026 Brandon Atkinson
// SPDX-License-Identifier: GPL-3.0-or-later
// Window and display geometry, free of AppKit and Accessibility so it can be
// tested. All frames are in Accessibility coordinates: global, origin at the
// top-left of the primary display, y growing downward.

#import <Foundation/Foundation.h>

// A frame as a fraction of a display's frame, and back (rounded to whole points).
CGRect ToUnit(CGRect r, CGRect screen);
CGRect FromUnit(CGRect unit, CGRect screen);

// Whether a window frame is close enough to a target to count as "already there".
BOOL Matches(CGRect a, CGRect b);

// Index of the display frame (NSValue rects) the window overlaps most, or
// NSNotFound if it overlaps none.
NSUInteger IndexOfMostOverlap(CGRect frame, NSArray<NSValue *> *screens);

// Index of the nearest display entirely to the west (direction < 0) or east
// (> 0) of screens[current], or NSNotFound if there is none.
NSUInteger IndexOfNeighbor(NSUInteger current, NSArray<NSValue *> *screens, int direction);

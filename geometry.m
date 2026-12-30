// Copyright (C) 2026 Brandon Atkinson
// SPDX-License-Identifier: GPL-3.0-or-later
#import "geometry.h"

// How close a window must be to a target frame to count as "already there".
// Size is looser because some apps (terminals, editors) resize in fixed steps.
static const CGFloat kOriginTolerance = 2.0;
static const CGFloat kSizeTolerance = 24.0;

CGRect ToUnit(CGRect r, CGRect s) {
    return CGRectMake((r.origin.x - s.origin.x) / s.size.width,
                      (r.origin.y - s.origin.y) / s.size.height,
                      r.size.width / s.size.width,
                      r.size.height / s.size.height);
}

CGRect FromUnit(CGRect u, CGRect s) {
    return CGRectMake(round(s.origin.x + u.origin.x * s.size.width),
                      round(s.origin.y + u.origin.y * s.size.height),
                      round(u.size.width * s.size.width),
                      round(u.size.height * s.size.height));
}

BOOL Matches(CGRect a, CGRect b) {
    return fabs(a.origin.x - b.origin.x) <= kOriginTolerance &&
           fabs(a.origin.y - b.origin.y) <= kOriginTolerance &&
           fabs(a.size.width - b.size.width) <= kSizeTolerance &&
           fabs(a.size.height - b.size.height) <= kSizeTolerance;
}

NSUInteger IndexOfMostOverlap(CGRect frame, NSArray<NSValue *> *screens) {
    NSUInteger best = NSNotFound;
    CGFloat bestArea = 0;
    for (NSUInteger i = 0; i < screens.count; i++) {
        CGRect overlap = CGRectIntersection(frame, screens[i].rectValue);
        CGFloat area = CGRectIsNull(overlap) ? 0 : overlap.size.width * overlap.size.height;
        if (area > bestArea) {
            bestArea = area;
            best = i;
        }
    }
    return best;
}

NSUInteger IndexOfNeighbor(NSUInteger current, NSArray<NSValue *> *screens, int direction) {
    CGRect cur = screens[current].rectValue;
    NSUInteger best = NSNotFound;
    CGFloat bestScore = CGFLOAT_MAX;
    for (NSUInteger i = 0; i < screens.count; i++) {
        if (i == current) continue;
        CGRect f = screens[i].rectValue;
        CGFloat gap = direction < 0 ? CGRectGetMinX(cur) - CGRectGetMaxX(f)
                                    : CGRectGetMinX(f) - CGRectGetMaxX(cur);
        if (gap < -1) continue; // not in that direction
        CGFloat score = gap + fabs(CGRectGetMidY(f) - CGRectGetMidY(cur));
        if (score < bestScore) {
            bestScore = score;
            best = i;
        }
    }
    return best;
}

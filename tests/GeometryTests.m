// Copyright (C) 2026 Brandon Atkinson
// SPDX-License-Identifier: GPL-3.0-or-later
#import <XCTest/XCTest.h>

#import "geometry.h"

// Frames are in Accessibility coordinates: y grows downward from the top of
// the primary display.
static NSValue *R(CGFloat x, CGFloat y, CGFloat w, CGFloat h) {
    return [NSValue valueWithRect:CGRectMake(x, y, w, h)];
}

@interface GeometryTests : XCTestCase
@end

@implementation GeometryTests

#pragma mark IndexOfMostOverlap

- (void)testWindowInsideOneDisplay {
    NSArray *screens = @[ R(0, 0, 1440, 900), R(1440, 0, 1920, 1080) ];
    XCTAssertEqual(IndexOfMostOverlap(CGRectMake(100, 100, 400, 300), screens), 0u);
    XCTAssertEqual(IndexOfMostOverlap(CGRectMake(2000, 100, 400, 300), screens), 1u);
}

- (void)testWindowStraddlingDisplaysPicksLargerOverlap {
    NSArray *screens = @[ R(0, 0, 1440, 900), R(1440, 0, 1920, 1080) ];
    XCTAssertEqual(IndexOfMostOverlap(CGRectMake(1340, 100, 400, 300), screens), 1u); // 100 vs 300 wide
    XCTAssertEqual(IndexOfMostOverlap(CGRectMake(1140, 100, 400, 300), screens), 0u); // 300 vs 100 wide
}

- (void)testWindowOffEveryDisplay {
    NSArray *screens = @[ R(0, 0, 1440, 900) ];
    XCTAssertEqual(IndexOfMostOverlap(CGRectMake(5000, 5000, 400, 300), screens), (NSUInteger)NSNotFound);
}

- (void)testWindowTouchingOnlyAnEdgeIsNotOverlap {
    NSArray *screens = @[ R(0, 0, 1440, 900) ];
    XCTAssertEqual(IndexOfMostOverlap(CGRectMake(1440, 0, 400, 300), screens), (NSUInteger)NSNotFound);
}

- (void)testNoDisplays {
    XCTAssertEqual(IndexOfMostOverlap(CGRectMake(0, 0, 400, 300), @[]), (NSUInteger)NSNotFound);
}

#pragma mark IndexOfNeighbor

- (void)testSingleDisplayHasNoNeighbors {
    NSArray *screens = @[ R(0, 0, 1440, 900) ];
    XCTAssertEqual(IndexOfNeighbor(0, screens, -1), (NSUInteger)NSNotFound);
    XCTAssertEqual(IndexOfNeighbor(0, screens, 1), (NSUInteger)NSNotFound);
}

- (void)testSideBySide {
    NSArray *screens = @[ R(0, 0, 1440, 900), R(1440, 0, 1920, 1080) ];
    XCTAssertEqual(IndexOfNeighbor(0, screens, 1), 1u);
    XCTAssertEqual(IndexOfNeighbor(1, screens, -1), 0u);
    XCTAssertEqual(IndexOfNeighbor(0, screens, -1), (NSUInteger)NSNotFound);
    XCTAssertEqual(IndexOfNeighbor(1, screens, 1), (NSUInteger)NSNotFound);
}

- (void)testDisplayLeftOfPrimaryHasNegativeX {
    NSArray *screens = @[ R(0, 0, 1440, 900), R(-1920, -180, 1920, 1080) ];
    XCTAssertEqual(IndexOfNeighbor(0, screens, -1), 1u);
    XCTAssertEqual(IndexOfNeighbor(1, screens, 1), 0u);
}

- (void)testThreeInARowPicksTheNearest {
    NSArray *screens = @[ R(0, 0, 1000, 800), R(1000, 0, 1000, 800), R(2000, 0, 1000, 800) ];
    XCTAssertEqual(IndexOfNeighbor(0, screens, 1), 1u);
    XCTAssertEqual(IndexOfNeighbor(1, screens, 1), 2u);
    XCTAssertEqual(IndexOfNeighbor(2, screens, -1), 1u);
    XCTAssertEqual(IndexOfNeighbor(1, screens, -1), 0u);
}

- (void)testDisplayAboveIsNotANeighbor {
    // Second display sits above the primary, horizontally overlapping it.
    NSArray *screens = @[ R(0, 0, 1440, 900), R(200, -1080, 1920, 1080) ];
    XCTAssertEqual(IndexOfNeighbor(0, screens, 1), (NSUInteger)NSNotFound);
    XCTAssertEqual(IndexOfNeighbor(0, screens, -1), (NSUInteger)NSNotFound);
}

- (void)testPrefersTheVerticallyAlignedDisplay {
    // Two displays to the east, stacked: the one level with the current wins.
    NSArray *screens = @[ R(0, 0, 1000, 800), R(1000, -800, 1000, 800), R(1000, 0, 1000, 800) ];
    XCTAssertEqual(IndexOfNeighbor(0, screens, 1), 2u);
}

- (void)testToleratesOnePointOfOverlap {
    // Arrangements can be off by a point; a 1pt overlap still counts as beside.
    NSArray *screens = @[ R(0, 0, 1000, 800), R(999, 0, 1000, 800) ];
    XCTAssertEqual(IndexOfNeighbor(0, screens, 1), 1u);
    XCTAssertEqual(IndexOfNeighbor(1, screens, -1), 0u);
}

- (void)testMoreThanOnePointOfOverlapIsNotBeside {
    NSArray *screens = @[ R(0, 0, 1000, 800), R(990, 0, 1000, 800) ];
    XCTAssertEqual(IndexOfNeighbor(0, screens, 1), (NSUInteger)NSNotFound);
}

@end

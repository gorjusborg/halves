// Copyright (C) 2026 Brandon Atkinson
// SPDX-License-Identifier: GPL-3.0-or-later
// render — build-time tool that turns halves.svg into the app's images.
//
//   render menubar <logo.svg> <out.pdf>      menu bar template image (vector PDF)
//   render appicon <logo.svg> <out.iconset>  app icon PNGs, 16–1024 px, for iconutil
//
// Uses only AppKit, which loads SVG directly. Not shipped in the app.

#import <AppKit/AppKit.h>

#pragma mark - Menu bar

// Menu bar icon size, and the height the logo is scaled to inside it.
static const CGFloat kMenuBarSize = 18.0;
static const CGFloat kMenuBarGlyph = 16.0;

// The bounding box of the opaque parts of the image, in image coordinates
// (origin bottom-left), found by rendering it at a high resolution.
static NSRect OpaqueBounds(NSImage *image) {
    const NSInteger px = 1024;
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                                    pixelsWide:px
                                                                    pixelsHigh:px
                                                                 bitsPerSample:8
                                                               samplesPerPixel:4
                                                                      hasAlpha:YES
                                                                      isPlanar:NO
                                                                colorSpaceName:NSDeviceRGBColorSpace
                                                                   bytesPerRow:0
                                                                  bitsPerPixel:0];
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
    [image drawInRect:NSMakeRect(0, 0, px, px)];
    [NSGraphicsContext restoreGraphicsState];

    NSInteger minX = px, minY = px, maxX = -1, maxY = -1;
    const unsigned char *data = rep.bitmapData;
    for (NSInteger y = 0; y < px; y++) {
        for (NSInteger x = 0; x < px; x++) {
            if (data[y * rep.bytesPerRow + x * 4 + 3] == 0) continue;
            if (x < minX) minX = x;
            if (x > maxX) maxX = x;
            if (y < minY) minY = y;
            if (y > maxY) maxY = y;
        }
    }
    if (maxX < 0) return (NSRect){NSZeroPoint, image.size};

    // Bitmap rows run top to bottom; image coordinates run bottom to top.
    CGFloat sx = image.size.width / px, sy = image.size.height / px;
    return NSMakeRect(minX * sx, (px - 1 - maxY) * sy, (maxX - minX + 1) * sx, (maxY - minY + 1) * sy);
}

static BOOL RenderMenuBar(NSImage *logo, NSString *outPath) {
    NSRect content = OpaqueBounds(logo);
    CGFloat scale = kMenuBarGlyph / MAX(content.size.width, content.size.height);
    NSSize size = NSMakeSize(content.size.width * scale, content.size.height * scale);
    NSRect dest = NSMakeRect((kMenuBarSize - size.width) / 2, (kMenuBarSize - size.height) / 2, size.width, size.height);

    CGRect page = CGRectMake(0, 0, kMenuBarSize, kMenuBarSize);
    NSMutableData *pdf = [NSMutableData data];
    CGDataConsumerRef consumer = CGDataConsumerCreateWithCFData((__bridge CFMutableDataRef)pdf);
    CGContextRef ctx = CGPDFContextCreate(consumer, &page, NULL);
    CGDataConsumerRelease(consumer);
    CGPDFContextBeginPage(ctx, NULL);
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:ctx flipped:NO];
    // Template images use only alpha, so the logo's color does not matter.
    [logo drawInRect:dest fromRect:content operation:NSCompositingOperationSourceOver fraction:1.0];
    [NSGraphicsContext restoreGraphicsState];
    CGPDFContextEndPage(ctx);
    CGPDFContextClose(ctx);
    CGContextRelease(ctx);
    return [pdf writeToFile:outPath atomically:YES];
}

#pragma mark - App icon

// Apple's macOS icon grid, on a 1024 canvas: an 824 rounded square, centered.
static const CGFloat kCanvas = 1024.0;
static const CGFloat kBodyInset = 100.0;
static const CGFloat kCornerRadius = 185.4;

static NSBitmapImageRep *RenderAppIcon(NSImage *logo, NSInteger px) {
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                                    pixelsWide:px
                                                                    pixelsHigh:px
                                                                 bitsPerSample:8
                                                               samplesPerPixel:4
                                                                      hasAlpha:YES
                                                                      isPlanar:NO
                                                                colorSpaceName:NSDeviceRGBColorSpace
                                                                   bytesPerRow:0
                                                                  bitsPerPixel:0];
    rep.size = NSMakeSize(px, px);
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
    NSGraphicsContext.currentContext.imageInterpolation = NSImageInterpolationHigh;

    // Work in 1024 canvas units whatever the output size.
    NSAffineTransform *t = [NSAffineTransform transform];
    [t scaleBy:px / kCanvas];
    [t concat];

    NSRect body = NSInsetRect(NSMakeRect(0, 0, kCanvas, kCanvas), kBodyInset, kBodyInset);
    NSBezierPath *shape = [NSBezierPath bezierPathWithRoundedRect:body xRadius:kCornerRadius yRadius:kCornerRadius];

    // Drop shadow under the body, as on Apple's own icons.
    [NSGraphicsContext saveGraphicsState];
    NSShadow *shadow = [[NSShadow alloc] init];
    shadow.shadowColor = [NSColor colorWithWhite:0 alpha:0.3];
    shadow.shadowOffset = NSMakeSize(0, -10);
    shadow.shadowBlurRadius = 20;
    [shadow set];
    [NSColor.blackColor setFill];
    [shape fill];
    [NSGraphicsContext restoreGraphicsState];

    // Dark gray at the top to black at the bottom. Angle 90 runs bottom to top.
    NSGradient *gradient = [[NSGradient alloc] initWithStartingColor:NSColor.blackColor
                                                         endingColor:[NSColor colorWithWhite:0.22 alpha:1]];
    [gradient drawInBezierPath:shape angle:90];

    // The logo's own canvas has its margins built in, so it fills the body.
    [logo drawInRect:body];

    [NSGraphicsContext restoreGraphicsState];
    return rep;
}

static BOOL RenderAppIconSet(NSImage *logo, NSString *dir) {
    [NSFileManager.defaultManager removeItemAtPath:dir error:nil];
    if (![NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil]) {
        return NO;
    }
    // The names and sizes iconutil expects.
    const NSInteger sizes[] = {16, 32, 128, 256, 512};
    for (size_t i = 0; i < sizeof sizes / sizeof sizes[0]; i++) {
        for (NSInteger scale = 1; scale <= 2; scale++) {
            NSInteger pt = sizes[i];
            NSString *name = scale == 1 ? [NSString stringWithFormat:@"icon_%ldx%ld.png", pt, pt]
                                        : [NSString stringWithFormat:@"icon_%ldx%ld@2x.png", pt, pt];
            NSData *png = [RenderAppIcon(logo, pt * scale) representationUsingType:NSBitmapImageFileTypePNG
                                                                        properties:@{}];
            if (![png writeToFile:[dir stringByAppendingPathComponent:name] atomically:YES]) return NO;
        }
    }
    return YES;
}

#pragma mark -

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc != 4) {
            fprintf(stderr, "usage: render menubar <logo.svg> <out.pdf>\n"
                            "       render appicon <logo.svg> <out.iconset>\n");
            return 2;
        }
        NSString *mode = @(argv[1]), *in = @(argv[2]), *out = @(argv[3]);
        NSImage *logo = [[NSImage alloc] initWithContentsOfFile:in];
        if (!logo || logo.size.width <= 0 || logo.size.height <= 0) {
            fprintf(stderr, "render: could not load %s\n", argv[2]);
            return 1;
        }
        BOOL ok;
        if ([mode isEqualToString:@"menubar"]) ok = RenderMenuBar(logo, out);
        else if ([mode isEqualToString:@"appicon"]) ok = RenderAppIconSet(logo, out);
        else {
            fprintf(stderr, "render: unknown mode %s\n", argv[1]);
            return 2;
        }
        if (!ok) {
            fprintf(stderr, "render: could not write %s\n", argv[3]);
            return 1;
        }
    }
    return 0;
}

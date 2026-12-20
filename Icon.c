// Build-time only, using an offscreen bitmap. No NSApplication or windows.
#include <CoreGraphics/CoreGraphics.h>
#include <ImageIO/ImageIO.h>
#include <stdio.h>
#include <string.h>

static void rounded(CGContextRef ctx, CGRect rect, CGFloat radius) {
  CGPathRef path = CGPathCreateWithRoundedRect(rect, radius, radius, NULL);
  CGContextAddPath(ctx, path);
  CGPathRelease(path);
}

static void paint(CGContextRef ctx, CGColorSpaceRef space, CGFloat colors[],
                  CGPoint from, CGPoint to) {
  CGGradientRef g = CGGradientCreateWithColorComponents(space, colors, NULL, 2);
  CGContextDrawLinearGradient(ctx, g, from, to,
                              kCGGradientDrawsBeforeStartLocation |
                                  kCGGradientDrawsAfterEndLocation);
  CGGradientRelease(g);
}

int main(void) {
  CGColorSpaceRef rgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
  for (int base = 16; base <= 512; base *= 2) {
    if (base == 64)
      continue;
    for (int scale = 1; scale <= 2; scale++) {
      size_t px = base * scale;
      CGContextRef c = CGBitmapContextCreate(NULL, px, px, 8, 0, rgb,
                                             kCGImageAlphaPremultipliedLast);
      CGContextScaleCTM(c, px / 1024., px / 1024.);
      CGContextSaveGState(c);
      CGContextSetShadow(c, CGSizeMake(0, -14), 24);
      rounded(c, CGRectMake(100, 100, 824, 824), 188);
      CGContextFillPath(c);
      CGContextRestoreGState(c);
      rounded(c, CGRectMake(100, 100, 824, 824), 188);
      CGContextClip(c);
      // Dark graphite, with a cool highlight along the upper edge.
      paint(c, rgb, (CGFloat[]){.195, .21, .245, 1, .034, .04, .065, 1},
            CGPointMake(400, 924), CGPointMake(570, 100));
      CGContextSaveGState(c);
      CGContextSetLineWidth(c, 6);
      rounded(c, CGRectMake(103, 103, 818, 818), 185);
      CGContextReplacePathWithStrokedPath(c);
      CGContextClip(c);
      paint(c, rgb, (CGFloat[]){1, 1, 1, .26, .72, .80, 1, .08},
            CGPointMake(512, 924), CGPointMake(512, 100));
      CGContextRestoreGState(c);
      CGContextSetLineCap(c, kCGLineCapRound);
      CGContextSetLineJoin(c, kCGLineJoinRound);
      CGContextSetLineWidth(c, px <= 32 ? 80 : 68);
      CGContextMoveToPoint(c, 512, 772);
      CGContextAddCurveToPoint(c, 578, 721, 680, 701, 735, 694);
      CGContextAddCurveToPoint(c, 753, 437, 665, 335, 512, 244);
      CGContextAddCurveToPoint(c, 359, 335, 271, 437, 289, 694);
      CGContextAddCurveToPoint(c, 344, 701, 446, 721, 512, 772);
      CGContextClosePath(c);
      CGContextReplacePathWithStrokedPath(c);
      CGPathRef shield = CGContextCopyPath(c);
      if (px >= 64) {
        CGContextSaveGState(c);
        CGColorRef glow = CGColorCreate(rgb, (CGFloat[]){.09, .49, 1, .34});
        CGContextSetShadowWithColor(c, CGSizeMake(0, -8), px * .045, glow);
        CGColorRelease(glow);
        CGContextSetRGBFillColor(c, .16, .43, .99, 1);
        CGContextFillPath(c);
        CGContextRestoreGState(c);
        CGContextAddPath(c, shield);
      }
      CGPathRelease(shield);
      CGContextSaveGState(c);
      CGContextClip(c);
      paint(c, rgb, (CGFloat[]){.32, .91, 1, 1, .24, .36, 1, 1},
            CGPointMake(400, 800), CGPointMake(595, 230));
      CGContextRestoreGState(c);
      CGContextSetLineWidth(c, px <= 32 ? 72 : 56);
      CGContextMoveToPoint(c, 312, 495);
      CGContextAddCurveToPoint(c, 460, 637, 529, 381, 710, 546);
      CGContextReplacePathWithStrokedPath(c);
      CGContextClip(c);
      paint(c, rgb, (CGFloat[]){.37, .88, 1, 1, .53, 1, .90, 1},
            CGPointMake(310, 485), CGPointMake(700, 545));
      char file[128];
      snprintf(file, sizeof(file), "build/Cove.iconset/icon_%dx%d%s.png", base,
               base, scale == 2 ? "@2x" : "");
      CFURLRef url = CFURLCreateFromFileSystemRepresentation(
          NULL, (const UInt8 *)file, strlen(file), false);
      CGImageDestinationRef dest =
          CGImageDestinationCreateWithURL(url, CFSTR("public.png"), 1, NULL);
      CGImageRef image = CGBitmapContextCreateImage(c);
      CGImageDestinationAddImage(dest, image, NULL);
      if (!CGImageDestinationFinalize(dest))
        return 1;
      CGImageRelease(image);
      CFRelease(dest);
      CFRelease(url);
      CGContextRelease(c);
    }
  }
  CGColorSpaceRelease(rgb);
}

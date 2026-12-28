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

int main(int argc, char **argv) {
  int white = argc > 1 && strcmp(argv[1], "white") == 0;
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
      paint(c, rgb, white ? (CGFloat[]){1,1,1,1,.88,.89,.88,1}
                          : (CGFloat[]){.225,.23,.225,1,.055,.061,.062,1},
            CGPointMake(400, 924), CGPointMake(570, 100));
      CGContextSaveGState(c);
      CGContextSetLineWidth(c, 6);
      rounded(c, CGRectMake(103, 103, 818, 818), 185);
      CGContextReplacePathWithStrokedPath(c);
      CGContextClip(c);
      paint(c, rgb, (CGFloat[]){1,1,1,.27,1,1,1,.055},
            CGPointMake(512, 924), CGPointMake(512, 100));
      CGContextRestoreGState(c);
      CGContextSetLineCap(c, kCGLineCapRound);
      CGContextSetLineWidth(c, px <= 32 ? 84 : 74);
      for (int row = -1; row <= 1; row++) {
        CGFloat y = 480 + row * 164;
        CGContextMoveToPoint(c, 256, y);
        for (int x = 256; x < 768; x += 256) {
          CGContextAddCurveToPoint(c, x+48,y, x+80,y+64, x+128,y+64);
          CGContextAddCurveToPoint(c, x+176,y+64, x+208,y, x+256,y);
        }
      }
      CGContextReplacePathWithStrokedPath(c);
      CGContextClip(c);
      paint(c, rgb, white ? (CGFloat[]){.21,.22,.21,1,.05,.06,.06,1}
                          : (CGFloat[]){1,.97,.67,1,1,.85,.30,1},
            CGPointMake(512, 774), CGPointMake(512, 296));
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

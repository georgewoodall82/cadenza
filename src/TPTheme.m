#import "TPTheme.h"

void TPAddRoundedRect(CGContextRef ctx, CGRect r, CGFloat radius) {
    CGFloat minx = CGRectGetMinX(r), midx = CGRectGetMidX(r), maxx = CGRectGetMaxX(r);
    CGFloat miny = CGRectGetMinY(r), midy = CGRectGetMidY(r), maxy = CGRectGetMaxY(r);
    CGContextMoveToPoint(ctx, minx, midy);
    CGContextAddArcToPoint(ctx, minx, miny, midx, miny, radius);
    CGContextAddArcToPoint(ctx, maxx, miny, maxx, midy, radius);
    CGContextAddArcToPoint(ctx, maxx, maxy, midx, maxy, radius);
    CGContextAddArcToPoint(ctx, minx, maxy, minx, midy, radius);
    CGContextClosePath(ctx);
}

static UIColor *sColors[8];
static NSMutableDictionary *sIconCache = nil;

static UIColor *TPRGB(int r, int g, int b) {
    return [UIColor colorWithRed:r / 255.0f green:g / 255.0f blue:b / 255.0f alpha:1.0f];
}

@implementation TPTheme

+ (void)initialize {
    if (self != [TPTheme class]) return;
    sColors[0] = [TPRGB(0, 0, 0) retain];          // background
    sColors[1] = [TPRGB(28, 28, 30) retain];       // surface
    sColors[2] = [TPRGB(44, 44, 46) retain];       // highlight
    sColors[3] = [TPRGB(38, 38, 40) retain];       // separator
    sColors[4] = [TPRGB(255, 255, 255) retain];    // primary text
    sColors[5] = [TPRGB(142, 142, 147) retain];    // secondary text
    sColors[6] = [TPRGB(99, 99, 102) retain];      // tertiary text
    sColors[7] = [TPRGB(250, 45, 72) retain];      // accent
    sIconCache = [[NSMutableDictionary alloc] init];
}

+ (UIColor *)background { return sColors[0]; }
+ (UIColor *)surface { return sColors[1]; }
+ (UIColor *)surfaceHighlight { return sColors[2]; }
+ (UIColor *)separator { return sColors[3]; }
+ (UIColor *)textPrimary { return sColors[4]; }
+ (UIColor *)textSecondary { return sColors[5]; }
+ (UIColor *)textTertiary { return sColors[6]; }
+ (UIColor *)accent { return sColors[7]; }

+ (UIFont *)font:(CGFloat)size {
    UIFont *f = [UIFont fontWithName:@"HelveticaNeue" size:size];
    return f ? f : [UIFont systemFontOfSize:size];
}
+ (UIFont *)boldFont:(CGFloat)size {
    UIFont *f = [UIFont fontWithName:@"HelveticaNeue-Bold" size:size];
    return f ? f : [UIFont boldSystemFontOfSize:size];
}
+ (UIFont *)lightFont:(CGFloat)size {
    UIFont *f = [UIFont fontWithName:@"HelveticaNeue-Light" size:size];
    return f ? f : [UIFont systemFontOfSize:size];
}

#pragma mark - icons

static void TPTriangle(CGContextRef c, CGFloat x1, CGFloat y1, CGFloat x2, CGFloat y2, CGFloat x3, CGFloat y3) {
    CGContextMoveToPoint(c, x1, y1);
    CGContextAddLineToPoint(c, x2, y2);
    CGContextAddLineToPoint(c, x3, y3);
    CGContextClosePath(c);
}

static void TPDrawIcon(TPIcon icon, CGContextRef c, CGFloat s, UIColor *color) {
    [color setFill];
    [color setStroke];
    CGContextSetLineCap(c, kCGLineCapRound);
    CGContextSetLineJoin(c, kCGLineJoinRound);
    switch (icon) {
        case TPIconPlay:
            CGContextSetLineWidth(c, s * 0.10f);
            TPTriangle(c, s * 0.24f, s * 0.14f, s * 0.24f, s * 0.86f, s * 0.86f, s * 0.5f);
            CGContextDrawPath(c, kCGPathFillStroke);
            break;
        case TPIconPause: {
            CGContextSetLineWidth(c, 1);
            CGRect a = CGRectMake(s * 0.18f, s * 0.14f, s * 0.22f, s * 0.72f);
            CGRect b = CGRectMake(s * 0.60f, s * 0.14f, s * 0.22f, s * 0.72f);
            TPAddRoundedRect(c, a, s * 0.05f);
            TPAddRoundedRect(c, b, s * 0.05f);
            CGContextFillPath(c);
            break;
        }
        case TPIconNext:
        case TPIconPrev: {
            CGContextSetLineWidth(c, s * 0.08f);
            if (icon == TPIconPrev) {
                CGContextTranslateCTM(c, s, 0);
                CGContextScaleCTM(c, -1, 1);
            }
            TPTriangle(c, s * 0.08f, s * 0.2f, s * 0.08f, s * 0.8f, s * 0.50f, s * 0.5f);
            TPTriangle(c, s * 0.48f, s * 0.2f, s * 0.48f, s * 0.8f, s * 0.90f, s * 0.5f);
            CGContextDrawPath(c, kCGPathFillStroke);
            break;
        }
        case TPIconShuffle: {
            CGContextSetLineWidth(c, s * 0.085f);
            CGContextMoveToPoint(c, s * 0.08f, s * 0.30f);
            CGContextAddLineToPoint(c, s * 0.32f, s * 0.30f);
            CGContextAddLineToPoint(c, s * 0.60f, s * 0.70f);
            CGContextAddLineToPoint(c, s * 0.74f, s * 0.70f);
            CGContextMoveToPoint(c, s * 0.08f, s * 0.70f);
            CGContextAddLineToPoint(c, s * 0.32f, s * 0.70f);
            CGContextAddLineToPoint(c, s * 0.60f, s * 0.30f);
            CGContextAddLineToPoint(c, s * 0.74f, s * 0.30f);
            CGContextStrokePath(c);
            TPTriangle(c, s * 0.72f, s * 0.16f, s * 0.94f, s * 0.30f, s * 0.72f, s * 0.44f);
            TPTriangle(c, s * 0.72f, s * 0.56f, s * 0.94f, s * 0.70f, s * 0.72f, s * 0.84f);
            CGContextFillPath(c);
            break;
        }
        case TPIconRepeat:
        case TPIconRepeatOne: {
            CGContextSetLineWidth(c, s * 0.085f);
            CGContextMoveToPoint(c, s * 0.14f, s * 0.56f);
            CGContextAddLineToPoint(c, s * 0.14f, s * 0.42f);
            CGContextAddArcToPoint(c, s * 0.14f, s * 0.28f, s * 0.28f, s * 0.28f, s * 0.13f);
            CGContextAddLineToPoint(c, s * 0.66f, s * 0.28f);
            CGContextMoveToPoint(c, s * 0.86f, s * 0.44f);
            CGContextAddLineToPoint(c, s * 0.86f, s * 0.58f);
            CGContextAddArcToPoint(c, s * 0.86f, s * 0.72f, s * 0.72f, s * 0.72f, s * 0.13f);
            CGContextAddLineToPoint(c, s * 0.34f, s * 0.72f);
            CGContextStrokePath(c);
            TPTriangle(c, s * 0.64f, s * 0.14f, s * 0.88f, s * 0.28f, s * 0.64f, s * 0.42f);
            TPTriangle(c, s * 0.36f, s * 0.58f, s * 0.12f, s * 0.72f, s * 0.36f, s * 0.86f);
            CGContextFillPath(c);
            if (icon == TPIconRepeatOne) {
                CGFloat fs = s * 0.34f;
                UIFont *f = [UIFont boldSystemFontOfSize:fs];
                NSString *one = @"1";
                CGSize sz = [one sizeWithFont:f];
                [one drawAtPoint:CGPointMake((s - sz.width) / 2, (s - sz.height) / 2 - s * 0.01f) withFont:f];
            }
            break;
        }
        case TPIconChevronDown:
            CGContextSetLineWidth(c, s * 0.11f);
            CGContextMoveToPoint(c, s * 0.14f, s * 0.36f);
            CGContextAddLineToPoint(c, s * 0.50f, s * 0.66f);
            CGContextAddLineToPoint(c, s * 0.86f, s * 0.36f);
            CGContextStrokePath(c);
            break;
        case TPIconChevronLeft:
            CGContextSetLineWidth(c, s * 0.11f);
            CGContextMoveToPoint(c, s * 0.64f, s * 0.14f);
            CGContextAddLineToPoint(c, s * 0.32f, s * 0.50f);
            CGContextAddLineToPoint(c, s * 0.64f, s * 0.86f);
            CGContextStrokePath(c);
            break;
        case TPIconChevronRight:
            CGContextSetLineWidth(c, s * 0.11f);
            CGContextMoveToPoint(c, s * 0.36f, s * 0.14f);
            CGContextAddLineToPoint(c, s * 0.68f, s * 0.50f);
            CGContextAddLineToPoint(c, s * 0.36f, s * 0.86f);
            CGContextStrokePath(c);
            break;
        case TPIconNote:
        case TPIconTabSongs: {
            CGContextAddEllipseInRect(c, CGRectMake(s * 0.14f, s * 0.58f, s * 0.36f, s * 0.28f));
            CGContextFillPath(c);
            CGContextFillRect(c, CGRectMake(s * 0.42f, s * 0.16f, s * 0.08f, s * 0.58f));
            CGContextMoveToPoint(c, s * 0.46f, s * 0.14f);
            CGContextAddQuadCurveToPoint(c, s * 0.68f, s * 0.28f, s * 0.80f, s * 0.46f);
            CGContextAddLineToPoint(c, s * 0.80f, s * 0.58f);
            CGContextAddQuadCurveToPoint(c, s * 0.70f, s * 0.42f, s * 0.46f, s * 0.38f);
            CGContextClosePath(c);
            CGContextFillPath(c);
            break;
        }
        case TPIconTabAlbums: {
            CGContextSetLineWidth(c, s * 0.075f);
            TPAddRoundedRect(c, CGRectMake(s * 0.12f, s * 0.12f, s * 0.76f, s * 0.76f), s * 0.12f);
            CGContextStrokePath(c);
            CGContextAddEllipseInRect(c, CGRectMake(s * 0.33f, s * 0.33f, s * 0.34f, s * 0.34f));
            CGContextFillPath(c);
            break;
        }
        case TPIconTabArtists: {
            CGContextAddEllipseInRect(c, CGRectMake(s * 0.33f, s * 0.10f, s * 0.34f, s * 0.34f));
            CGContextFillPath(c);
            CGContextSaveGState(c);
            CGContextClipToRect(c, CGRectMake(0, 0, s, s * 0.90f));
            CGContextAddEllipseInRect(c, CGRectMake(s * 0.14f, s * 0.52f, s * 0.72f, s * 0.72f));
            CGContextFillPath(c);
            CGContextRestoreGState(c);
            break;
        }
        case TPIconTabSettings: {
            CGContextSetLineWidth(c, s * 0.075f);
            CGFloat ys[3] = {0.24f, 0.50f, 0.76f};
            CGFloat xs[3] = {0.66f, 0.34f, 0.60f};
            for (int i = 0; i < 3; i++) {
                CGContextMoveToPoint(c, s * 0.10f, s * ys[i]);
                CGContextAddLineToPoint(c, s * 0.90f, s * ys[i]);
                CGContextStrokePath(c);
            }
            for (int i = 0; i < 3; i++) {
                CGRect k = CGRectMake(s * xs[i] - s * 0.11f, s * ys[i] - s * 0.11f, s * 0.22f, s * 0.22f);
                CGContextSetBlendMode(c, kCGBlendModeClear);
                CGContextFillEllipseInRect(c, CGRectInset(k, -s * 0.05f, -s * 0.05f));
                CGContextSetBlendMode(c, kCGBlendModeNormal);
                CGContextFillEllipseInRect(c, k);
            }
            break;
        }
        case TPIconSearch: {
            CGContextSetLineWidth(c, s * 0.10f);
            CGContextStrokeEllipseInRect(c, CGRectMake(s * 0.14f, s * 0.14f, s * 0.50f, s * 0.50f));
            CGContextMoveToPoint(c, s * 0.58f, s * 0.58f);
            CGContextAddLineToPoint(c, s * 0.86f, s * 0.86f);
            CGContextStrokePath(c);
            break;
        }
        case TPIconQueue: {
            CGContextSetLineWidth(c, s * 0.085f);
            for (int i = 0; i < 3; i++) {
                CGFloat y = s * (0.28f + 0.22f * i);
                CGContextMoveToPoint(c, s * (i == 0 ? 0.14f : 0.14f), y);
                CGContextAddLineToPoint(c, s * (i == 0 ? 0.86f : 0.86f), y);
                CGContextStrokePath(c);
            }
            break;
        }
    }
}

+ (UIImage *)icon:(TPIcon)icon size:(CGFloat)size color:(UIColor *)color {
    const CGFloat *comps = CGColorGetComponents(color.CGColor);
    size_t n = CGColorGetNumberOfComponents(color.CGColor);
    float r = comps[0], g = n >= 3 ? comps[1] : comps[0], b = n >= 3 ? comps[2] : comps[0];
    NSString *key = [NSString stringWithFormat:@"%d-%.0f-%.2f%.2f%.2f", (int)icon, size, r, g, b];
    UIImage *img = [sIconCache objectForKey:key];
    if (img) return img;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(size, size), NO, 0);
    CGContextRef c = UIGraphicsGetCurrentContext();
    TPDrawIcon(icon, c, size, color);
    img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    if (img) [sIconCache setObject:img forKey:key];
    return img;
}

+ (UIImage *)placeholderArtOfSize:(CGFloat)size {
    NSString *key = [NSString stringWithFormat:@"ph-%.0f", size];
    UIImage *img = [sIconCache objectForKey:key];
    if (img) return img;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(size, size), YES, 0);
    CGContextRef c = UIGraphicsGetCurrentContext();
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGFloat comps[8] = {0.20f, 0.20f, 0.23f, 1.0f, 0.11f, 0.11f, 0.13f, 1.0f};
    CGGradientRef grad = CGGradientCreateWithColorComponents(cs, comps, NULL, 2);
    CGContextDrawLinearGradient(c, grad, CGPointMake(0, 0), CGPointMake(size, size), 0);
    CGGradientRelease(grad);
    CGColorSpaceRelease(cs);
    CGFloat ns = size * 0.5f;
    UIImage *note = [TPTheme icon:TPIconNote size:ns color:[UIColor colorWithWhite:1.0f alpha:0.22f]];
    [note drawInRect:CGRectMake((size - ns) / 2, (size - ns) / 2, ns, ns)];
    img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    if (img) [sIconCache setObject:img forKey:key];
    return img;
}

+ (UIImage *)backgroundGradientWithColor:(UIColor *)tint size:(CGSize)size {
    if (!tint) tint = [UIColor colorWithWhite:0.25f alpha:1.0f];
    const CGFloat *cc = CGColorGetComponents(tint.CGColor);
    size_t n = CGColorGetNumberOfComponents(tint.CGColor);
    CGFloat r = cc[0], g = n >= 3 ? cc[1] : cc[0], b = n >= 3 ? cc[2] : cc[0];
    // darken so white text always stays readable
    CGFloat k = 0.55f;
    UIGraphicsBeginImageContextWithOptions(size, YES, 1.0f);
    CGContextRef c = UIGraphicsGetCurrentContext();
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGFloat comps[8] = {r * k, g * k, b * k, 1.0f, 0.0f, 0.0f, 0.0f, 1.0f};
    CGFloat locs[2] = {0.0f, 1.0f};
    CGGradientRef grad = CGGradientCreateWithColorComponents(cs, comps, locs, 2);
    CGContextDrawLinearGradient(c, grad, CGPointMake(0, 0), CGPointMake(0, size.height), 0);
    CGGradientRelease(grad);
    CGColorSpaceRelease(cs);
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

+ (UIImage *)bakedArt:(UIImage *)art size:(CGFloat)pt circle:(BOOL)circle radius:(CGFloat)radius scale:(CGFloat)scale {
    if (!art) art = [TPTheme placeholderArtOfSize:pt];       // before our own context is opened
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(pt, pt), NO, scale);
    CGContextRef c = UIGraphicsGetCurrentContext();
    CGRect r = CGRectMake(0, 0, pt, pt);
    if (circle) CGContextAddEllipseInRect(c, r);
    else TPAddRoundedRect(c, r, radius);
    CGContextClip(c);
    CGContextSetInterpolationQuality(c, kCGInterpolationHigh);
    [art drawInRect:r];
    UIImage *out = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return out;
}

+ (void)drawArt:(UIImage *)img inRect:(CGRect)r radius:(CGFloat)radius {
    CGContextRef c = UIGraphicsGetCurrentContext();
    CGContextSaveGState(c);
    if (radius > 0) {
        TPAddRoundedRect(c, r, radius);
        CGContextClip(c);
    }
    [img drawInRect:r];
    CGContextRestoreGState(c);
}
@end

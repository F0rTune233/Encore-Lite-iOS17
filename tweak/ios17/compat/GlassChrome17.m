#import <UIKit/UIKit.h>
#import <UIKit/UIGestureRecognizerSubclass.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include <stdatomic.h>
#include <unistd.h>

// GlassSurface17.swift owns the shared control / panel / cover policy.
extern int32_t encoreGlassBacking17(double width, double height);
extern void encoreMarkTabShelf17(UIView *shelf);
extern void encoreReapplyCornerConfiguration17(UIView *view);
extern void encoreRefreshBarBadge17(UIBarButtonItem *item);
extern void encoreSetVisualEffectRaw17(id host, id effect);
enum { EncoreGlassControl = 0, EncoreGlassCover = 2 };

extern void encoreWriterLayout17(NSObject *object);

static void encoreWriterLayoutClass17(NSString *name, Class base, SEL selector) {
    Class cls = NSClassFromString(name);
    if (!cls || cls == base || ![cls isSubclassOfClass:base]) return;
    Method method = class_getInstanceMethod(cls, selector);
    if (!method) return;
    void (*original)(id, SEL) = (void *)method_getImplementation(method);
    IMP replacement = imp_implementationWithBlock(^(NSObject *object) {
        original(object, selector);
        encoreWriterLayout17(object);
    });
    // An inherited method must stay intact on the UIKit superclass.
    class_replaceMethod(cls, selector, replacement, method_getTypeEncoding(method));
}

__attribute__((constructor))
static void encoreInstallWriter17(void) {
    if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.drakeet.writer"]) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        encoreWriterLayoutClass17(@"writer.ToolbarFormatIconView", UIView.class, @selector(layoutSubviews));
        encoreWriterLayoutClass17(@"writer.WriterViewController", UIViewController.class, @selector(viewDidLayoutSubviews));
    });
}

static char encoreDynamicCornerKey;
static _Atomic(uintptr_t) origViewLayoutSubviewsPtr;
static void encoreViewLayoutSubviews17(id self, SEL _cmd) {
    void (*orig)(id, SEL) = (void (*)(id, SEL))atomic_load_explicit(&origViewLayoutSubviewsPtr, memory_order_acquire);
    orig(self, _cmd);
    if (objc_getAssociatedObject(self, &encoreDynamicCornerKey)) {
        encoreReapplyCornerConfiguration17((UIView *)self);
    }
}

void encoreTrackCornerView17(void *viewPtr, BOOL dynamic) {
    if (!viewPtr) return;
    UIView *view = (__bridge UIView *)viewPtr;
    objc_setAssociatedObject(view, &encoreDynamicCornerKey, dynamic ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!dynamic) return;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Method m = class_getInstanceMethod(UIView.class, @selector(layoutSubviews));
        if (m) {
            atomic_store_explicit(&origViewLayoutSubviewsPtr, (uintptr_t)method_getImplementation(m), memory_order_release);
            method_setImplementation(m, (IMP)encoreViewLayoutSubviews17);
        }
    });
}

static _Atomic(uintptr_t) origBarItemSetCustomViewPtr;
static void encoreBarItemSetCustomView17(id self, SEL _cmd, UIView *view) {
    void (*orig)(id, SEL, UIView *) = (void (*)(id, SEL, UIView *))atomic_load_explicit(&origBarItemSetCustomViewPtr, memory_order_acquire);
    orig(self, _cmd, view);
    encoreRefreshBarBadge17((UIBarButtonItem *)self);
}

void encoreEnableBarBadge17(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Method m = class_getInstanceMethod(UIBarButtonItem.class, @selector(setCustomView:));
        if (m) {
            atomic_store_explicit(&origBarItemSetCustomViewPtr, (uintptr_t)method_getImplementation(m), memory_order_release);
            method_setImplementation(m, (IMP)encoreBarItemSetCustomView17);
        }
    });
}

UIVisualEffect *encoreGlassBlur(BOOL clear) {
    return [UIBlurEffect effectWithStyle:clear ? UIBlurEffectStyleSystemUltraThinMaterial : UIBlurEffectStyleSystemThinMaterial];
}

// Only the decorative layer belongs to us. Never clip, transform, recolor
// or change the hit testing of the host or any of its application views.
static char encoreGlassRimKey;

@interface EncoreGlassRim17 : UIView
@property (nonatomic, strong) UIColor *wash;
@property (nonatomic) BOOL clearGlass;
@property (nonatomic) BOOL prominentGlass;
@property (nonatomic) BOOL isContainer;
@property (nonatomic) CGFloat containerSpacing;
@property (nonatomic) BOOL suppressedContainerBlur;
@property (nonatomic) BOOL appliedDefaultCorner;
@property (nonatomic) CGFloat appliedCornerRadius;
@property (nonatomic, weak) UIVisualEffectView *host;
@property (nonatomic, strong) CAGradientLayer *edge;
@property (nonatomic, strong) CALayer *outline;
@property (nonatomic, strong) CAGradientLayer *highlight;
@property (nonatomic, strong) CAGradientLayer *reflection;
@property (nonatomic, strong) CAShapeLayer *bridges;
@property (nonatomic) BOOL retriedCorner;
@property (nonatomic, strong) UIGestureRecognizer *observer;
@end

// Stay in Possible until the touch ends. Recognizing a gesture here could
// cancel another recognizer or delay an application button's action.
@interface EncoreGlassPress17 : UIGestureRecognizer
@property (nonatomic, weak) EncoreGlassRim17 *rim;
@end

@implementation EncoreGlassPress17
- (BOOL)canPreventGestureRecognizer:(UIGestureRecognizer *)other { return NO; }
- (void)moveLight:(UITouch *)touch {
    EncoreGlassRim17 *rim = self.rim;
    if (!rim || CGRectIsEmpty(rim.bounds) || UIAccessibilityIsReduceMotionEnabled()) return;
    CGPoint p = [touch locationInView:rim];
    CGFloat x = p.x / rim.bounds.size.width, y = p.y / rim.bounds.size.height;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    rim.highlight.startPoint = CGPointMake(x, y);
    rim.highlight.endPoint = CGPointMake(x + 0.62, y + 1.25);
    [CATransaction commit];
}
- (void)showHighlight:(BOOL)down {
    [CATransaction begin];
    [CATransaction setDisableActions:UIAccessibilityIsReduceMotionEnabled()];
    [CATransaction setAnimationDuration:down ? 0.08 : 0.2];
    self.rim.highlight.opacity = down ? 0.2 : 0;
    [CATransaction commit];
}
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self moveLight:touches.anyObject];
    [self showHighlight:YES];
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self moveLight:touches.anyObject];
    [self showHighlight:CGRectContainsPoint(self.view.bounds, [touches.anyObject locationInView:self.view])];
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self showHighlight:NO];
    self.state = UIGestureRecognizerStateFailed;
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self showHighlight:NO];
    self.state = UIGestureRecognizerStateFailed;
}
- (void)reset {
    [super reset];
    [self showHighlight:NO];
}
@end

static void encoreGlassRects(UIView *view, UIView *root, int depth, NSMutableArray<NSValue *> *rects) {
    if (!view || depth > 5 || rects.count >= 24) return;
    for (UIView *sub in view.subviews) {
        if (sub.hidden || sub.alpha <= 0.01 || [sub isKindOfClass:EncoreGlassRim17.class]) continue;
        if ([sub isKindOfClass:UIVisualEffectView.class] && objc_getAssociatedObject(sub, &encoreGlassRimKey)) {
            CGRect rect = [sub convertRect:sub.bounds toView:root];
            if (!CGRectIsEmpty(rect) && CGRectIntersectsRect(rect, root.bounds)) {
                [rects addObject:[NSValue valueWithCGRect:rect]];
                if (rects.count >= 24) return;
            }
            continue;
        }
        encoreGlassRects(sub, root, depth + 1, rects);
    }
}

// The spacing specifies a merge distance. Keep the actual controls and
// hit targets stationary. Draw a narrow, curved waist in the gap only.
static UIBezierPath *encoreGlassBridges(NSArray<NSValue *> *rects, CGFloat spacing) {
    UIBezierPath *path = [UIBezierPath bezierPath];
    if (!(spacing > 0) || !isfinite(spacing)) return path;
    for (NSUInteger i = 0; i < rects.count; ++i) {
        for (NSUInteger j = i + 1; j < rects.count; ++j) {
            CGRect a = rects[i].CGRectValue, b = rects[j].CGRectValue;
            if (CGRectGetMidX(a) > CGRectGetMidX(b)) { CGRect t = a; a = b; b = t; }
            CGFloat gap = CGRectGetMinX(b) - CGRectGetMaxX(a);
            CGFloat h = MIN(a.size.height, b.size.height);
            if (gap < 0 || gap >= spacing || gap > h || h > 80 || h < 14 ||
                fabs(CGRectGetMidY(a)-CGRectGetMidY(b)) > h * 0.18) continue;
            CGFloat r = h * 0.37 * sqrt(1.0 - gap / spacing);
            CGFloat y = (CGRectGetMidY(a)+CGRectGetMidY(b)) / 2;
            CGFloat l = CGRectGetMaxX(a)-r*0.55, u = CGRectGetMinX(b)+r*0.55;
            [path moveToPoint:CGPointMake(l, y-r)];
            [path addQuadCurveToPoint:CGPointMake(u,y-r) controlPoint:CGPointMake((l+u)/2,y)];
            [path addLineToPoint:CGPointMake(u,y+r)];
            [path addQuadCurveToPoint:CGPointMake(l,y+r) controlPoint:CGPointMake((l+u)/2,y)];
            [path closePath];
        }
    }
    return path;
}

@implementation EncoreGlassRim17
+ (Class)layerClass { return CAGradientLayer.class; }
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.accessibilityElementsHidden = YES;
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        self.clipsToBounds = YES;
        self.opaque = NO;
        self.layer.backgroundColor = UIColor.systemBackgroundColor.CGColor;
        _edge = [CAGradientLayer layer];
        _outline = [CALayer layer];
        _outline.borderColor = UIColor.whiteColor.CGColor;
        _edge.mask = _outline;
        _reflection = [CAGradientLayer layer];
        _reflection.type = kCAGradientLayerRadial;
        _reflection.startPoint = CGPointMake(0.22, -0.14);
        _reflection.endPoint = CGPointMake(0.90, 0.61);
        [self.layer addSublayer:_reflection];
        _highlight = [CAGradientLayer layer];
        _highlight.type = kCAGradientLayerRadial;
        _highlight.startPoint = CGPointMake(0.5, 0.5);
        _highlight.endPoint = CGPointMake(1.12, 1.75);
        _highlight.colors = @[(id)UIColor.whiteColor.CGColor, (id)[UIColor.whiteColor colorWithAlphaComponent:0].CGColor];
        _highlight.opacity = 0;
        [self.layer addSublayer:_highlight];
        [self.layer addSublayer:_edge];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(transparencyChanged:)
             name:UIAccessibilityReduceTransparencyStatusDidChangeNotification object:nil];
    }
    return self;
}
- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}
- (void)transparencyChanged:(NSNotification *)note { [self setNeedsLayout]; }
static void encoreMaybeDumpGlassTree17(UIView *anchor) {
    NSString *docTrigger = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/encore-dump-glass"];
    BOOL triggered = (access("/private/var/tmp/encore-dump-glass", F_OK) == 0) ||
                     (access(docTrigger.fileSystemRepresentation, F_OK) == 0);
    if (!triggered) return;
    static CFTimeInterval lastDump = 0;
    CFTimeInterval now = CFAbsoluteTimeGetCurrent();
    if (now - lastDump < 2.0) return;
    lastDump = now;
    UIWindow *win = anchor.window;
    if (!win) return;
    NSMutableString *out = [NSMutableString stringWithFormat:@"=== Encore Glass Tree (%.1f) win=%.0fx%.0f ===\n",
        now, win.bounds.size.width, win.bounds.size.height];
    __block void (^walk)(UIView *, int) = nil;
    __weak __block void (^weakWalk)(UIView *, int) = nil;
    walk = ^(UIView *v, int depth) {
        if (!v || depth > 16 || out.length > 64000) return;
        NSString *cls = NSStringFromClass(v.class);
        CGRect f = [v convertRect:v.bounds toView:win];
        NSMutableString *extra = [NSMutableString string];
        if ([v isKindOfClass:UILabel.class]) {
            [extra appendString:@" label"];
        } else if ([v isKindOfClass:UIImageView.class]) {
            UIImage *img = ((UIImageView *)v).image;
            if (img) [extra appendFormat:@" img=%.0fx%.0f", img.size.width, img.size.height];
        } else if ([v isKindOfClass:UIButton.class]) {
            UIButton *b = (UIButton *)v;
            if (b.currentTitle.length || b.configuration.title.length) [extra appendString:@" hasTitle=1"];
            if (b.currentImage || b.configuration.image) [extra appendString:@" hasImg=1"];
        } else if ([v isKindOfClass:UIVisualEffectView.class]) {
            EncoreGlassRim17 *r = objc_getAssociatedObject(v, &encoreGlassRimKey);
            if (r) [extra appendFormat:@" glass(cont=%d,clr=%d,prom=%d)", r.isContainer, r.clearGlass, r.prominentGlass];
        }
        BOOL interesting = extra.length > 0 || [v isKindOfClass:UIStackView.class] ||
            [cls containsString:@"Toolbar"] || [cls containsString:@"NavigationBar"] ||
            [cls containsString:@"Glass"] || [cls containsString:@"Hosting"] ||
            [cls containsString:@"FormatIcon"] || [cls hasSuffix:@".Fab"] ||
            [cls containsString:@"DropShadow"] || [cls containsString:@"Popover"] ||
            [cls containsString:@"Background"];
        if (interesting || depth <= 5) {
            [out appendFormat:@"%*s%@ f=(%.1f,%.1f,%.1f,%.1f) r=%.1f clip=%d hid=%d a=%.2f subs=%lu%@\n",
                depth * 2, "", cls, f.origin.x, f.origin.y, f.size.width, f.size.height,
                v.layer.cornerRadius, v.clipsToBounds, v.isHidden, v.alpha, (unsigned long)v.subviews.count, extra];
        }
        void (^strongWalk)(UIView *, int) = weakWalk;
        for (UIView *sub in v.subviews) {
            if (strongWalk) strongWalk(sub, depth + 1);
        }
    };
    weakWalk = walk;
    walk(win, 0);
    NSString *docOut = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/encore-glass-tree.txt"];
    [out writeToFile:docOut atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    UIVisualEffectView *host = self.host;
    int32_t backing = encoreGlassBacking17(self.bounds.size.width, self.bounds.size.height);
    CGRect region = host.window ? host.window.safeAreaLayoutGuide.layoutFrame : CGRectZero;
    CGRect frame = [host convertRect:host.bounds toView:host.window];
    BOOL coversPage = backing == EncoreGlassCover && !CGRectIsEmpty(region) &&
        CGRectContainsRect(CGRectInset(frame, -2, -2), region);
    self.bridges.hidden = YES;
    if (self.isContainer && host && !coversPage) {
        // UIGlassContainerEffect is a transparent merge container whenever it
        // hosts child glass views (even tall top/bottom navigation bars >= 72pt).
        NSMutableArray<NSValue *> *children = [NSMutableArray array];
        encoreGlassRects(host.contentView, self, 0, children);
        if (children.count) {
            if (!self.suppressedContainerBlur) {
                self.suppressedContainerBlur = YES;
                encoreSetVisualEffectRaw17(host, nil);
            }
            if (self.appliedDefaultCorner) {
                self.appliedDefaultCorner = NO;
                if (fabs(host.layer.cornerRadius - self.appliedCornerRadius) <= 0.5) {
                    host.layer.cornerRadius = 0;
                    host.clipsToBounds = NO;
                }
            }
            [CATransaction begin];
            [CATransaction setDisableActions:YES];
            CAGradientLayer *wash = (CAGradientLayer *)self.layer;
            wash.backgroundColor = UIColor.clearColor.CGColor;
            wash.colors = nil;
            self.edge.hidden = self.highlight.hidden = self.reflection.hidden = YES;
            if (children.count > 1 && self.containerSpacing > 0) {
                if (!self.bridges) {
                    self.bridges = [CAShapeLayer layer];
                    [self.layer addSublayer:self.bridges];
                }
                self.bridges.frame = self.bounds;
                self.bridges.path = encoreGlassBridges(children, self.containerSpacing).CGPath;
                self.bridges.fillColor = [UIColor.secondarySystemBackgroundColor colorWithAlphaComponent:
                    UIAccessibilityIsReduceTransparencyEnabled() ? 1 : 0.7].CGColor;
                self.bridges.hidden = NO;
            }
            [CATransaction commit];
            encoreMaybeDumpGlassTree17(self);
            return;
        } else if (self.suppressedContainerBlur) {
            self.suppressedContainerBlur = NO;
            encoreSetVisualEffectRaw17(host, encoreGlassBlur(NO));
        }
    }
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    BOOL high = self.traitCollection.accessibilityContrast == UIAccessibilityContrastHigh;
    BOOL reduceTransparency = UIAccessibilityIsReduceTransparencyEnabled();
    BOOL cover = coversPage;
    if (backing == EncoreGlassCover) {
        UIWindow *win = host.window;
        if (!win || CGRectIsEmpty(self.bounds)) {
            cover = YES;
        } else {
            CGSize ws = win.bounds.size;
            CGSize hs = host.bounds.size;
            BOOL fillsWindow = (hs.width >= ws.width - 2.0 && hs.height >= ws.height - 2.0);
            BOOL hasExplicitCorner = (!self.appliedDefaultCorner && host.layer.cornerRadius > 0.5);
            cover = coversPage || (fillsWindow && !hasExplicitCorner);
        }
    }
    BOOL panel = (backing != EncoreGlassControl) && !cover;
    BOOL solid = cover || reduceTransparency;
    UIColor *ink = (dark || self.prominentGlass) ? UIColor.whiteColor : UIColor.blackColor;
    UIColor *base = [UIColor colorWithWhite:dark ? (panel ? 0.14 : 0.16) : 0.96 alpha:1];
    UIColor *tint = [self.wash resolvedColorWithTraitCollection:self.traitCollection];
    CGFloat amount = self.clearGlass ? 0.14 : 0.24;
    CAGradientLayer *wash = (CAGradientLayer *)self.layer;
    // Inside UIButton's _UISystemBackgroundView, UIKit owns the exact cornerStyle
    // (.capsule, .large, .medium). Never override host.layer.cornerRadius there.
    BOOL inSystemBg = host.superview && [NSStringFromClass(host.superview.class) containsString:@"Background"];
    if (inSystemBg && self.appliedDefaultCorner) {
        self.appliedDefaultCorner = NO;
        if (fabs(host.layer.cornerRadius - self.appliedCornerRadius) <= 0.5) {
            host.layer.cornerRadius = 0;
        }
    } else if (self.appliedDefaultCorner && host && fabs(host.layer.cornerRadius - self.appliedCornerRadius) > 0.5) {
        self.appliedDefaultCorner = NO;
    }
    CALayer *corners = nil;
    if (host.layer.cornerRadius > 0 && !self.appliedDefaultCorner) corners = host.layer;
    else if (host.superview.layer.cornerRadius > 0) corners = host.superview.layer;
    else if (host.superview.superview.layer.cornerRadius > 0 && inSystemBg) corners = host.superview.superview.layer;
    else corners = self.superview.layer;

    CGFloat radius = cover ? 0 : corners.cornerRadius;
    CACornerMask masked = corners.maskedCorners ?: (kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner | kCALayerMinXMaxYCorner | kCALayerMaxXMaxYCorner);
    CALayerCornerCurve curve = corners.cornerCurve ?: kCACornerCurveContinuous;
    if (inSystemBg) {
        if (radius <= 0 && !CGRectIsEmpty(self.bounds)) {
            radius = MIN(self.bounds.size.width, self.bounds.size.height) * 0.5;
            curve = kCACornerCurveContinuous;
            if (!self.retriedCorner) {
                self.retriedCorner = YES;
                __weak EncoreGlassRim17 *weakSelf = self;
                dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf setNeedsLayout]; });
            }
        }
    } else if (!cover && (radius <= 0 || self.appliedDefaultCorner) && host && host.layer.mask == nil && !CGRectIsEmpty(self.bounds)) {
        CGFloat half = MIN(self.bounds.size.width, self.bounds.size.height) * 0.5;
        radius = (backing == EncoreGlassControl) ? half : MIN(24.0, half);
        masked = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner | kCALayerMinXMaxYCorner | kCALayerMaxXMaxYCorner;
        curve = kCACornerCurveContinuous;
        self.appliedDefaultCorner = YES;
        self.appliedCornerRadius = radius;
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (cover && self.appliedDefaultCorner) {
        self.appliedDefaultCorner = NO;
        if (fabs(host.layer.cornerRadius - self.appliedCornerRadius) < 0.5) {
            host.layer.cornerRadius = 0;
            host.clipsToBounds = NO;
        }
    }
    if (host && !inSystemBg && !cover && radius > 0) {
        if (self.appliedDefaultCorner || host.layer.cornerRadius <= 0) {
            host.layer.cornerRadius = radius;
            host.layer.maskedCorners = masked;
            host.layer.cornerCurve = curve;
        }
        if (!host.clipsToBounds) host.clipsToBounds = YES;
    }
    wash.masksToBounds = YES;
    wash.cornerRadius = self.outline.cornerRadius = radius;
    wash.maskedCorners = self.outline.maskedCorners = masked;
    wash.cornerCurve = self.outline.cornerCurve = curve;
    self.edge.frame = self.outline.frame = self.highlight.frame = self.bounds;
    self.outline.borderWidth = high ? 1.5 : 0.85;
    self.reflection.frame = self.bounds;
    self.reflection.hidden = cover || reduceTransparency;
    self.reflection.colors = @[(id)[UIColor.whiteColor colorWithAlphaComponent:self.clearGlass ? 0.12 : 0.19].CGColor,
        (id)[UIColor.whiteColor colorWithAlphaComponent:0.0].CGColor];
    wash.startPoint = CGPointMake(0.5, 0);
    wash.endPoint = CGPointMake(0.5, 1);
    self.edge.startPoint = CGPointZero;
    self.edge.endPoint = CGPointMake(1, 1);
    CGFloat baseAlpha = solid ? 1.0
        : (panel ? (dark ? 0.78 : 0.84)
            : (self.prominentGlass ? 0.035 : (self.clearGlass ? 0.035 : (high ? 0.42 : 0.14))));
    wash.backgroundColor = [base colorWithAlphaComponent:baseAlpha].CGColor;
    CGFloat topSpec = self.prominentGlass ? 0.19 : (panel ? (dark ? 0.06 : 0.12) : (self.clearGlass ? 0.06 : 0.10));
    CGFloat botCaustic = self.prominentGlass ? 0.22 : (panel ? (dark ? 0.06 : 0.10) : (dark ? 0.10 : 0.16));
    wash.locations = @[@0, @0.23, @0.78, @1];
    wash.colors = (cover || reduceTransparency) ? nil : @[(id)[UIColor.whiteColor colorWithAlphaComponent:topSpec].CGColor,
                    (id)[tint ?: UIColor.whiteColor colorWithAlphaComponent:tint ? amount * CGColorGetAlpha(tint.CGColor) : 0.04].CGColor,
                    (id)[UIColor.blackColor colorWithAlphaComponent:dark ? 0.10 : 0.04].CGColor,
                    (id)[UIColor.whiteColor colorWithAlphaComponent:botCaustic].CGColor];
    id glint = (id)[UIColor.whiteColor colorWithAlphaComponent:self.prominentGlass ? 0.85 : (dark ? 0.64 : 0.88)].CGColor;
    id caustic = (id)[UIColor.whiteColor colorWithAlphaComponent:self.prominentGlass ? 0.45 : (dark ? 0.30 : 0.48)].CGColor;
    id shade = (id)[ink colorWithAlphaComponent:high ? 0.72 : (dark ? 0.24 : 0.20)].CGColor;
    self.edge.colors = @[glint, shade, (id)[ink colorWithAlphaComponent:0.05].CGColor, caustic, glint];
    self.edge.locations = @[@0, @0.23, @0.55, @0.87, @1];
    self.edge.hidden = self.highlight.hidden = cover;
    [CATransaction commit];
    encoreMaybeDumpGlassTree17(self);
}
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    [self setNeedsLayout];
}
@end

void encoreNudgeGlassRim17(void *viewPtr) {
    if (!viewPtr) return;
    UIView *view = (__bridge UIView *)viewPtr;
    EncoreGlassRim17 *rim = objc_getAssociatedObject(view, &encoreGlassRimKey);
    if (rim) [rim setNeedsLayout];
}

void encoreUpdateGlassRim(UIVisualEffectView *host, BOOL enabled, UIColor *color, BOOL clear, BOOL interactive, BOOL container, CGFloat spacing, BOOL prominent) {
    if (!host) return;
    EncoreGlassRim17 *rim = objc_getAssociatedObject(host, &encoreGlassRimKey);
    if (rim.observer && (!enabled || !interactive)) {
        [host removeGestureRecognizer:rim.observer];
        rim.observer = nil;
        rim.highlight.opacity = 0;
    }
    if (!enabled) {
        if (rim) {
            if (rim.appliedDefaultCorner && fabs(host.layer.cornerRadius - rim.appliedCornerRadius) <= 0.5) {
                host.layer.cornerRadius = 0;
                host.clipsToBounds = NO;
            }
            [rim removeFromSuperview];
            objc_setAssociatedObject(host, &encoreGlassRimKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    if (!rim) {
        rim = [[EncoreGlassRim17 alloc] initWithFrame:host.contentView.bounds];
        rim.host = host;
        rim.layer.zPosition = -1;
        objc_setAssociatedObject(host, &encoreGlassRimKey, rim, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (rim.superview != host.contentView) {
        rim.frame = host.contentView.bounds;
        [host.contentView addSubview:rim];
    }
    if (interactive && !rim.observer) {
        EncoreGlassPress17 *press = [[EncoreGlassPress17 alloc] initWithTarget:nil action:NULL];
        press.cancelsTouchesInView = NO;
        press.delaysTouchesBegan = NO;
        press.delaysTouchesEnded = NO;
        press.rim = rim;
        [host addGestureRecognizer:press];
        rim.observer = press;
    }
    rim.wash = [color isKindOfClass:UIColor.class] ? color : nil;
    rim.clearGlass = clear;
    rim.prominentGlass = prominent;
    rim.isContainer = container;
    rim.containerSpacing = spacing;
    [rim setNeedsLayout];
}

// ---- Presented Sheet & Popover luminous glass frame --------------------------------------------

static char encoreSheetRimKey;

@interface EncoreSheetRim17 : UIView
@property (nonatomic, strong) CAGradientLayer *edge;
@property (nonatomic, strong) CALayer *outline;
@property (nonatomic) CGFloat sheetCornerRadius;
@property (nonatomic) BOOL isPopover;
@end

@implementation EncoreSheetRim17
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.accessibilityElementsHidden = YES;
        self.backgroundColor = UIColor.clearColor;
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        self.layer.zPosition = 960;
        _edge = [CAGradientLayer layer];
        _edge.startPoint = CGPointZero;
        _edge.endPoint = CGPointMake(1, 1);
        _outline = [CALayer layer];
        _outline.borderColor = UIColor.whiteColor.CGColor;
        _edge.mask = _outline;
        [self.layer addSublayer:_edge];
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    UIView *host = self.superview;
    if (!host) return;
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    BOOL high = self.traitCollection.accessibilityContrast == UIAccessibilityContrastHigh;
    CGFloat radius = self.sheetCornerRadius;
    if (radius <= 0) radius = host.layer.cornerRadius;
    if (radius <= 0) {
        for (UIView *sub in host.subviews) {
            if (sub != self && sub.layer.cornerRadius > 0) { radius = sub.layer.cornerRadius; break; }
        }
    }
    if (radius <= 0) radius = self.isPopover ? 14.0 : 20.0;
    CACornerMask masked = host.layer.maskedCorners;
    if (!masked) {
        masked = self.isPopover
            ? (kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner | kCALayerMinXMaxYCorner | kCALayerMaxXMaxYCorner)
            : (kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner);
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.edge.frame = self.outline.frame = self.bounds;
    self.outline.cornerRadius = radius;
    self.outline.maskedCorners = masked;
    self.outline.cornerCurve = kCACornerCurveContinuous;
    self.outline.borderWidth = high ? 1.5 : 1.25;
    id glint = (id)[UIColor.whiteColor colorWithAlphaComponent:dark ? 0.50 : 0.65].CGColor;
    id caustic = (id)[UIColor.whiteColor colorWithAlphaComponent:dark ? 0.34 : 0.36].CGColor;
    id shade = (id)[(dark ? UIColor.whiteColor : UIColor.blackColor) colorWithAlphaComponent:high ? 0.60 : (dark ? 0.22 : 0.14)].CGColor;
    self.edge.colors = @[glint, shade, caustic, shade];
    [CATransaction commit];
}
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    [self setNeedsLayout];
}
@end

void encoreDecorateSheet17(id controllerObj) {
    if (![controllerObj isKindOfClass:UIPresentationController.class]) return;
    BOOL isSheet = [controllerObj isKindOfClass:UISheetPresentationController.class];
    BOOL isPopover = [controllerObj isKindOfClass:UIPopoverPresentationController.class];
    if (!isSheet && !isPopover) return;
    UIPresentationController *pres = (UIPresentationController *)controllerObj;
    UIView *presented = pres.presentedView;
    UIView *container = pres.containerView;
    if (!presented || !container || CGRectIsEmpty(presented.bounds)) return;
    CGFloat preferredRadius = 0;
    if (isSheet) {
        CGFloat r = ((UISheetPresentationController *)pres).preferredCornerRadius;
        if (r > 0 && r < 200) preferredRadius = r;
    }
    BOOL fullScreen = !isPopover && preferredRadius <= 0 &&
                      (presented.frame.size.width >= container.bounds.size.width - 2.0 &&
                       presented.frame.size.height >= container.bounds.size.height - 2.0 &&
                       presented.layer.cornerRadius <= 0.5);
    EncoreSheetRim17 *rim = objc_getAssociatedObject(presented, &encoreSheetRimKey);
    if (fullScreen) {
        if (rim) rim.hidden = YES;
        encoreMaybeDumpGlassTree17(presented);
        return;
    }
    if (!rim) {
        rim = [[EncoreSheetRim17 alloc] initWithFrame:presented.bounds];
        objc_setAssociatedObject(presented, &encoreSheetRimKey, rim, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    rim.isPopover = isPopover;
    rim.sheetCornerRadius = preferredRadius;
    rim.hidden = NO;
    if (rim.superview != presented) {
        rim.frame = presented.bounds;
        [presented addSubview:rim];
    }
    [rim setNeedsLayout];
    encoreMaybeDumpGlassTree17(presented);
}

// ---- UIKit UIScrollView edge effects (top/bottom/left/rightEdgeEffect) --------------------------

@interface EncoreScrollEdgeBar17 : UIView
@property (nonatomic) NSInteger edge;       // 0=top, 1=bottom, 2=left, 3=right
@property (nonatomic) NSInteger styleKind;  // 1=hard, 2=soft
@property (nonatomic, strong) CALayer *hairline;
@end

@implementation EncoreScrollEdgeBar17
+ (Class)layerClass { return CAGradientLayer.class; }
- (instancetype)initWithEdge:(NSInteger)edge {
    if ((self = [super initWithFrame:CGRectZero])) {
        _edge = edge;
        self.userInteractionEnabled = NO;
        self.accessibilityElementsHidden = YES;
        self.translatesAutoresizingMaskIntoConstraints = NO;
        self.layer.zPosition = 900;
        _hairline = [CALayer layer];
        [self.layer addSublayer:_hairline];
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    BOOL high = self.traitCollection.accessibilityContrast == UIAccessibilityContrastHigh;
    BOOL reduceTransparency = UIAccessibilityIsReduceTransparencyEnabled();
    UIColor *base = [UIColor colorWithWhite:dark ? 0.08 : 0.98 alpha:1];
    UIColor *ink = dark ? UIColor.whiteColor : UIColor.blackColor;
    CAGradientLayer *grad = (CAGradientLayer *)self.layer;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (self.edge == 0) { grad.startPoint = CGPointMake(0.5, 0); grad.endPoint = CGPointMake(0.5, 1); }
    else if (self.edge == 1) { grad.startPoint = CGPointMake(0.5, 1); grad.endPoint = CGPointMake(0.5, 0); }
    else if (self.edge == 2) { grad.startPoint = CGPointMake(0, 0.5); grad.endPoint = CGPointMake(1, 0.5); }
    else { grad.startPoint = CGPointMake(1, 0.5); grad.endPoint = CGPointMake(0, 0.5); }

    if (self.styleKind == 2) {
        CGFloat topAlpha = reduceTransparency ? 0.88 : (dark ? 0.72 : 0.80);
        grad.colors = @[(id)[base colorWithAlphaComponent:topAlpha].CGColor,
                        (id)[base colorWithAlphaComponent:topAlpha * 0.42].CGColor,
                        (id)[base colorWithAlphaComponent:0.0].CGColor];
        grad.locations = @[@0.0, @0.48, @1.0];
        self.hairline.hidden = YES;
    } else {
        grad.colors = @[(id)[base colorWithAlphaComponent:reduceTransparency ? 0.72 : 0.45].CGColor,
                        (id)[base colorWithAlphaComponent:0.0].CGColor];
        grad.locations = @[@0.0, @1.0];
        CGFloat t = high ? 1.0 : 0.5;
        self.hairline.hidden = NO;
        self.hairline.backgroundColor = [ink colorWithAlphaComponent:high ? 0.45 : (dark ? 0.22 : 0.14)].CGColor;
        CGRect b = self.bounds;
        if (self.edge == 0) self.hairline.frame = CGRectMake(0, 0, b.size.width, t);
        else if (self.edge == 1) self.hairline.frame = CGRectMake(0, b.size.height - t, b.size.width, t);
        else if (self.edge == 2) self.hairline.frame = CGRectMake(0, 0, t, b.size.height);
        else self.hairline.frame = CGRectMake(b.size.width - t, 0, t, b.size.height);
    }
    [CATransaction commit];
}
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    [self setNeedsLayout];
}
@end

void encoreUpdateScrollEdge17(id scrollObj, NSInteger edge, BOOL hidden, NSInteger styleKind) {
    if (![scrollObj isKindOfClass:UIScrollView.class] || edge < 0 || edge > 3) return;
    UIScrollView *scroll = (UIScrollView *)scrollObj;
    static char edgeKeys[4];
    EncoreScrollEdgeBar17 *bar = objc_getAssociatedObject(scroll, &edgeKeys[edge]);
    if (hidden || (styleKind != 1 && styleKind != 2)) {
        if (bar) {
            [bar removeFromSuperview];
            objc_setAssociatedObject(scroll, &edgeKeys[edge], nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    if (!bar) {
        bar = [[EncoreScrollEdgeBar17 alloc] initWithEdge:edge];
        objc_setAssociatedObject(scroll, &edgeKeys[edge], bar, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    bar.styleKind = styleKind;
    if (bar.superview != scroll) {
        [scroll addSubview:bar];
        UILayoutGuide *frame = scroll.frameLayoutGuide;
        BOOL vertical = (edge == 0 || edge == 1);
        CGFloat thickness = (styleKind == 2) ? (vertical ? 24 : 16) : 5;
        NSMutableArray<NSLayoutConstraint *> *c = [NSMutableArray array];
        if (edge == 0) {
            [c addObject:[bar.topAnchor constraintEqualToAnchor:frame.topAnchor]];
            [c addObject:[bar.leadingAnchor constraintEqualToAnchor:frame.leadingAnchor]];
            [c addObject:[bar.trailingAnchor constraintEqualToAnchor:frame.trailingAnchor]];
            [c addObject:[bar.heightAnchor constraintEqualToConstant:thickness]];
        } else if (edge == 1) {
            [c addObject:[bar.bottomAnchor constraintEqualToAnchor:frame.bottomAnchor]];
            [c addObject:[bar.leadingAnchor constraintEqualToAnchor:frame.leadingAnchor]];
            [c addObject:[bar.trailingAnchor constraintEqualToAnchor:frame.trailingAnchor]];
            [c addObject:[bar.heightAnchor constraintEqualToConstant:thickness]];
        } else if (edge == 2) {
            [c addObject:[bar.topAnchor constraintEqualToAnchor:frame.topAnchor]];
            [c addObject:[bar.bottomAnchor constraintEqualToAnchor:frame.bottomAnchor]];
            [c addObject:[bar.leadingAnchor constraintEqualToAnchor:frame.leadingAnchor]];
            [c addObject:[bar.widthAnchor constraintEqualToConstant:thickness]];
        } else {
            [c addObject:[bar.topAnchor constraintEqualToAnchor:frame.topAnchor]];
            [c addObject:[bar.bottomAnchor constraintEqualToAnchor:frame.bottomAnchor]];
            [c addObject:[bar.trailingAnchor constraintEqualToAnchor:frame.trailingAnchor]];
            [c addObject:[bar.widthAnchor constraintEqualToConstant:thickness]];
        }
        [NSLayoutConstraint activateConstraints:c];
    }
    [bar setNeedsLayout];
}

// ---- UITabBarController bottom accessory shelf --------------------------------------------------

static char encoreTabShelfKey;

@interface EncoreTabShelf17 : UIView <UIGestureRecognizerDelegate>
@property (nonatomic, weak) UITabBarController *tabs;
@property (nonatomic, strong) UIView *content;
@property (nonatomic, strong) UIPanGestureRecognizer *scrollPan;
@property (nonatomic) BOOL translates;
@property (nonatomic) BOOL minimized;
@property (nonatomic) BOOL pendingAnimated;
@property (nonatomic) BOOL installed;
// CGPoint stores (original bottom, bottom we applied). If the app replaces
// the value while visible, never subtract our old height from its new inset.
@property (nonatomic, strong) NSMapTable<UIViewController *, NSValue *> *insets;
- (void)installIfLoaded;
- (void)syncBarVisibility;
- (void)refreshMinimizeBehavior;
@end

static NSInteger encoreTabMinimizeMode(UITabBarController *tabs) {
    if (!tabs) return 0;
    SEL sel = sel_registerName("tabBarMinimizeBehavior");
    if (![tabs respondsToSelector:sel]) return 0;
    return ((NSInteger (*)(id, SEL))objc_msgSend)(tabs, sel);
}

static _Atomic(uintptr_t) origTabBarLayoutPtr;
static void encoreTabBarLayoutSubviews17(id self, SEL _cmd) {
    void (*orig)(id, SEL) = (void (*)(id, SEL))atomic_load_explicit(&origTabBarLayoutPtr, memory_order_acquire);
    orig(self, _cmd);
    EncoreTabShelf17 *shelf = objc_getAssociatedObject(self, &encoreTabShelfKey);
    if (!shelf) return;
    if (!shelf.installed) [shelf installIfLoaded];
    else [shelf syncBarVisibility];
}

static void encoreEnableTabBarLayoutHook17(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Method m = class_getInstanceMethod(UITabBarController.class, @selector(viewDidLayoutSubviews));
        if (m) {
            atomic_store_explicit(&origTabBarLayoutPtr, (uintptr_t)method_getImplementation(m), memory_order_release);
            method_setImplementation(m, (IMP)encoreTabBarLayoutSubviews17);
        }
    });
}

@implementation EncoreTabShelf17
- (void)detachPan {
    if (self.scrollPan) {
        [self.scrollPan.view removeGestureRecognizer:self.scrollPan];
        self.scrollPan = nil;
    }
}
- (void)updatePanAttachment {
    NSInteger mode = encoreTabMinimizeMode(self.tabs);
    BOOL needPan = (mode == 2 || mode == 3) && self.installed && self.tabs.isViewLoaded;
    if (!needPan) {
        [self detachPan];
        if (self.minimized) [self setMinimizedState:NO animated:YES];
        return;
    }
    if (!self.scrollPan) {
        UIView *root = self.tabs.view;
        UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleScrollPan:)];
        pan.cancelsTouchesInView = NO;
        pan.delaysTouchesBegan = NO;
        pan.delaysTouchesEnded = NO;
        pan.delegate = self;
        [root addGestureRecognizer:pan];
        self.scrollPan = pan;
    }
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return YES;
}
- (void)setMinimizedState:(BOOL)collapsed animated:(BOOL)animated {
    if (self.minimized == collapsed) return;
    self.minimized = collapsed;
    self.userInteractionEnabled = !collapsed;
    self.accessibilityElementsHidden = collapsed;
    void (^apply)(void) = ^{
        self.alpha = collapsed ? 0.0 : 1.0;
        self.transform = collapsed ? CGAffineTransformMakeTranslation(0, 18) : CGAffineTransformIdentity;
    };
    if (animated && !UIAccessibilityIsReduceMotionEnabled()) {
        [UIView animateWithDuration:0.22 delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:apply completion:nil];
    } else {
        apply();
    }
}
- (void)refreshMinimizeBehavior {
    [self updatePanAttachment];
}
- (void)handleScrollPan:(UIPanGestureRecognizer *)pan {
    NSInteger mode = encoreTabMinimizeMode(self.tabs);
    if (mode != 2 && mode != 3) {
        if (self.minimized) [self setMinimizedState:NO animated:YES];
        return;
    }
    if (pan.state != UIGestureRecognizerStateChanged) return;
    CGPoint delta = [pan translationInView:pan.view];
    if (fabs(delta.y) < 28 || fabs(delta.y) < fabs(delta.x) * 1.5) return;
    // delta.y < 0 means dragging finger up (scrolling content down).
    BOOL scrollingDown = delta.y < 0;
    BOOL shouldMinimize = (mode == 2) ? scrollingDown : !scrollingDown;
    [self setMinimizedState:shouldMinimize animated:YES];
    [pan setTranslation:CGPointZero inView:pan.view];
}
- (void)dealloc {
    [self detachPan];
}
- (void)reserve:(CGFloat)height {
    NSArray *children = height > 0 ? self.tabs.viewControllers : nil;
    for (UIViewController *child in self.insets.keyEnumerator.allObjects) {
        if ([children containsObject:child]) continue;
        UIEdgeInsets value = child.additionalSafeAreaInsets;
        CGPoint saved = [self.insets objectForKey:child].CGPointValue;
        [self.insets removeObjectForKey:child];
        if (value.bottom != saved.y) continue;
        value.bottom = saved.x;
        child.additionalSafeAreaInsets = value;
    }
    for (UIViewController *child in children) {
        UIEdgeInsets value = child.additionalSafeAreaInsets;
        NSValue *previous = [self.insets objectForKey:child];
        CGFloat original = previous && previous.CGPointValue.y == value.bottom
                         ? previous.CGPointValue.x : value.bottom;
        if (value.bottom == original + height) continue;
        value.bottom = original + height;
        [self.insets setObject:[NSValue valueWithCGPoint:CGPointMake(original, value.bottom)] forKey:child];
        child.additionalSafeAreaInsets = value;
    }
}
- (void)syncBarVisibility {
    UITabBarController *controller = self.tabs;
    if (!controller || !controller.isViewLoaded || !self.superview) return;
    UIView *root = controller.view;
    UITabBar *bar = controller.tabBar;
    BOOL offscreen = !CGRectIntersectsRect(root.bounds, bar.frame);
    BOOL barHidden = !bar || bar.hidden || bar.alpha < 0.01 || offscreen;
    if (self.hidden != barHidden) self.hidden = barHidden;
    [self reserve:barHidden ? 0 : CGRectGetHeight(self.bounds) + 12];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    [self syncBarVisibility];
}
- (void)installIfLoaded {
    UITabBarController *controller = self.tabs;
    if (self.installed || !controller || !controller.isViewLoaded) return;
    if (objc_getAssociatedObject(controller, &encoreTabShelfKey) != self) return;
    UIView *root = controller.view;
    UITabBar *bar = controller.tabBar;
    UIView *content = self.content;
    if (![bar isDescendantOfView:root] || [root isDescendantOfView:content] || [bar isDescendantOfView:content]) return;
    self.installed = YES;
    UIVisualEffectView *glass = [[UIVisualEffectView alloc] initWithEffect:encoreGlassBlur(NO)];
    glass.clipsToBounds = YES;
    glass.layer.cornerCurve = kCACornerCurveContinuous;
    glass.layer.cornerRadius = 22;
    encoreUpdateGlassRim(glass, YES, nil, NO, NO, NO, 0, NO);
    self.translatesAutoresizingMaskIntoConstraints = NO;
    encoreMarkTabShelf17(self);
    [root addSubview:self];
    glass.frame = self.bounds;
    glass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self addSubview:glass];
    self.translates = content.translatesAutoresizingMaskIntoConstraints;
    content.translatesAutoresizingMaskIntoConstraints = NO;
    [glass.contentView addSubview:content];
    NSLayoutConstraint *preferred = [self.heightAnchor constraintEqualToConstant:44];
    preferred.priority = UILayoutPriorityDefaultLow - 1;
    NSLayoutConstraint *minimum = [self.heightAnchor constraintGreaterThanOrEqualToConstant:44];
    minimum.priority = 999;
    [NSLayoutConstraint activateConstraints:@[
        [self.leadingAnchor constraintEqualToAnchor:root.safeAreaLayoutGuide.leadingAnchor constant:12],
        [self.trailingAnchor constraintEqualToAnchor:root.safeAreaLayoutGuide.trailingAnchor constant:-12],
        [self.bottomAnchor constraintEqualToAnchor:bar.topAnchor constant:-6],
        preferred, minimum,
        [content.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],
        [content.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
        [content.heightAnchor constraintEqualToAnchor:self.heightAnchor],
    ]];
    NSLayoutConstraint *width = [content.widthAnchor constraintEqualToAnchor:self.widthAnchor constant:-24];
    width.priority = 999;
    width.active = YES;
    [self updatePanAttachment];
    [self syncBarVisibility];
    if (self.pendingAnimated && !UIAccessibilityIsReduceMotionEnabled() && !self.hidden) {
        self.transform = CGAffineTransformMakeTranslation(0, 8);
        [UIView animateWithDuration:0.22 animations:^{ self.transform = CGAffineTransformIdentity; }];
    }
}
- (void)detach {
    [self detachPan];
    self.installed = NO;
    [self removeFromSuperview];
    [self reserve:0];
    if ([self.content isDescendantOfView:self]) {
        [self.content removeFromSuperview];
        self.content.translatesAutoresizingMaskIntoConstraints = self.translates;
    }
}
@end

void encoreRefreshTabMinimize17(id controller) {
    if (!controller) return;
    EncoreTabShelf17 *shelf = objc_getAssociatedObject(controller, &encoreTabShelfKey);
    [shelf refreshMinimizeBehavior];
}

void encoreSetTabBarMinimize17(void *viewPtr, NSInteger behavior) {
    if (!viewPtr) return;
    UIResponder *r = (__bridge UIView *)viewPtr;
    UITabBarController *tabs = nil;
    while (r) {
        if ([r isKindOfClass:UITabBarController.class]) { tabs = (UITabBarController *)r; break; }
        if ([r isKindOfClass:UIViewController.class]) {
            UITabBarController *t = ((UIViewController *)r).tabBarController;
            if (t) { tabs = t; break; }
        }
        r = r.nextResponder;
    }
    if (!tabs) return;
    SEL setter = sel_registerName("setTabBarMinimizeBehavior:");
    if ([tabs respondsToSelector:setter]) {
        ((void (*)(id, SEL, NSInteger))objc_msgSend)(tabs, setter, behavior);
    }
}

void encoreDisplayTabAccessory(UITabBarController *tabs, UIView *content, BOOL animated) {
    EncoreTabShelf17 *old = objc_getAssociatedObject(tabs, &encoreTabShelfKey);
    if (old.content == content && old.superview) return;
    [old detach];
    objc_setAssociatedObject(tabs, &encoreTabShelfKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (![content isKindOfClass:UIView.class]) return;
    encoreEnableTabBarLayoutHook17();
    EncoreTabShelf17 *shelf = [EncoreTabShelf17 new];
    shelf.tabs = tabs;
    shelf.insets = NSMapTable.weakToStrongObjectsMapTable;
    shelf.content = content;
    shelf.pendingAnimated = animated;
    objc_setAssociatedObject(tabs, &encoreTabShelfKey, shelf, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (tabs.isViewLoaded) [shelf installIfLoaded];
}

// ---- UINavigationItem two-line subtitle view ---------------------------------------------------

@interface EncoreNavTitleStack17 : UIStackView
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@end

@implementation EncoreNavTitleStack17
- (instancetype)init {
    if ((self = [super initWithFrame:CGRectZero])) {
        self.axis = UILayoutConstraintAxisVertical;
        self.alignment = UIStackViewAlignmentCenter;
        self.distribution = UIStackViewDistributionFill;
        self.spacing = 0;

        _titleLabel = [UILabel new];
        UIFontDescriptor *desc = [[UIFontDescriptor preferredFontDescriptorWithTextStyle:UIFontTextStyleSubheadline]
            fontDescriptorWithSymbolicTraits:UIFontDescriptorTraitBold];
        _titleLabel.font = desc ? [UIFont fontWithDescriptor:desc size:0] : [UIFont boldSystemFontOfSize:15];
        _titleLabel.adjustsFontForContentSizeCategory = YES;
        _titleLabel.textColor = UIColor.labelColor;
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _titleLabel.textAlignment = NSTextAlignmentCenter;

        _subtitleLabel = [UILabel new];
        _subtitleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleCaption1];
        _subtitleLabel.adjustsFontForContentSizeCategory = YES;
        _subtitleLabel.textColor = UIColor.secondaryLabelColor;
        _subtitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _subtitleLabel.textAlignment = NSTextAlignmentCenter;

        [self addArrangedSubview:_titleLabel];
        [self addArrangedSubview:_subtitleLabel];
    }
    return self;
}
@end

void encoreUpdateNavSubtitle17(id itemObj, NSString *subtitle, NSAttributedString *attributedSubtitle) {
    if (![itemObj isKindOfClass:UINavigationItem.class]) return;
    UINavigationItem *item = (UINavigationItem *)itemObj;
    BOOL hasSub = (attributedSubtitle.length > 0) || (subtitle.length > 0);
    UIView *existing = item.titleView;
    if (!hasSub) {
        if ([existing isKindOfClass:EncoreNavTitleStack17.class]) item.titleView = nil;
        return;
    }
    if (existing && ![existing isKindOfClass:EncoreNavTitleStack17.class]) return;
    EncoreNavTitleStack17 *stack = [existing isKindOfClass:EncoreNavTitleStack17.class]
        ? (EncoreNavTitleStack17 *)existing
        : [EncoreNavTitleStack17 new];
    NSString *title = item.title ?: @"";
    stack.titleLabel.text = title;
    stack.titleLabel.hidden = (title.length == 0);
    if (attributedSubtitle.length > 0) {
        stack.subtitleLabel.attributedText = attributedSubtitle;
    } else {
        stack.subtitleLabel.attributedText = nil;
        stack.subtitleLabel.text = subtitle;
    }
    [stack sizeToFit];
    if (item.titleView != stack) item.titleView = stack;
}

void encoreSetNavSubtitle17(void *itemPtr, const char *utf8) {
    if (!itemPtr) return;
    id item = (__bridge id)itemPtr;
    SEL sel = sel_registerName("setSubtitle:");
    if (![item respondsToSelector:sel]) return;
    NSString *value = utf8 ? [NSString stringWithUTF8String:utf8] : nil;
    ((void (*)(id, SEL, NSString *))objc_msgSend)(item, sel, value);
}

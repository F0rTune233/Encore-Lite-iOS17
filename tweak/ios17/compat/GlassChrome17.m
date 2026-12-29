#import <UIKit/UIKit.h>
#import <UIKit/UIGestureRecognizerSubclass.h>
#import <objc/runtime.h>

// GlassSurface17.swift owns the shared control / panel / cover policy.
extern int32_t encoreGlassBacking17(double width, double height);
enum { EncoreGlassControl = 0, EncoreGlassCover = 2 };

UIVisualEffect *encoreGlassBlur(BOOL clear) {
    return [UIBlurEffect effectWithStyle:clear ? UIBlurEffectStyleSystemUltraThinMaterial : UIBlurEffectStyleSystemThinMaterial];
}

// Only the decorative layer belongs to us. Never clip, transform, recolor
// or change the hit testing of the host or any of its application views.
@interface EncoreGlassRim17 : UIView
@property (nonatomic, strong) UIColor *wash;
@property (nonatomic) BOOL clearGlass;
@property (nonatomic, weak) UIVisualEffectView *host;
@property (nonatomic, strong) CAGradientLayer *edge;
@property (nonatomic, strong) CALayer *outline;
@property (nonatomic, strong) CALayer *highlight;
@property (nonatomic, strong) UIGestureRecognizer *observer;
@end

// Stay in Possible until the touch ends. Recognizing a gesture here could
// cancel another recognizer or delay an application button's action.
@interface EncoreGlassPress17 : UIGestureRecognizer
@property (nonatomic, weak) EncoreGlassRim17 *rim;
@end

@implementation EncoreGlassPress17
- (BOOL)canPreventGestureRecognizer:(UIGestureRecognizer *)other { return NO; }
- (void)showHighlight:(BOOL)down {
    [CATransaction begin];
    [CATransaction setDisableActions:UIAccessibilityIsReduceMotionEnabled()];
    [CATransaction setAnimationDuration:down ? 0.08 : 0.2];
    self.rim.highlight.opacity = down ? 0.2 : 0;
    [CATransaction commit];
}
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self showHighlight:YES];
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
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
        _highlight = [CALayer layer];
        _highlight.backgroundColor = UIColor.whiteColor.CGColor;
        _highlight.opacity = 0;
        [self.layer addSublayer:_highlight];
        [self.layer addSublayer:_edge];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(transparencyChanged:)
             name:UIAccessibilityReduceTransparencyStatusDidChangeNotification object:nil];
    }
    return self;
}
- (void)transparencyChanged:(NSNotification *)note { [self setNeedsLayout]; }
- (void)layoutSubviews {
    [super layoutSubviews];
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    BOOL high = self.traitCollection.accessibilityContrast == UIAccessibilityContrastHigh;
    int32_t backing = encoreGlassBacking17(self.bounds.size.width, self.bounds.size.height);
    BOOL cover = backing == EncoreGlassCover;
    BOOL solid = backing != EncoreGlassControl || UIAccessibilityIsReduceTransparencyEnabled();
    UIColor *ink = dark ? UIColor.whiteColor : UIColor.blackColor;
    UIColor *base = [UIColor colorWithWhite:dark ? 0.16 : 0.96 alpha:1];
    UIColor *tint = [self.wash resolvedColorWithTraitCollection:self.traitCollection];
    CGFloat amount = self.clearGlass ? 0.14 : 0.24;
    CAGradientLayer *wash = (CAGradientLayer *)self.layer;
    CALayer *corners = self.host.layer.cornerRadius > 0 ? self.host.layer : self.superview.layer;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    wash.cornerRadius = self.outline.cornerRadius = cover ? 0 : corners.cornerRadius;
    wash.maskedCorners = self.outline.maskedCorners = corners.maskedCorners;
    wash.cornerCurve = self.outline.cornerCurve = corners.cornerCurve;
    self.edge.frame = self.outline.frame = self.highlight.frame = self.bounds;
    self.outline.borderWidth = high ? 1.5 : 1;
    wash.startPoint = self.edge.startPoint = CGPointZero;
    wash.endPoint = self.edge.endPoint = CGPointMake(1, 1);
    wash.backgroundColor = [base colorWithAlphaComponent:solid ? 1 : (self.clearGlass ? 0.035 : (high ? 0.42 : 0.16))].CGColor;
    wash.colors = cover ? nil : @[(id)[UIColor.whiteColor colorWithAlphaComponent:self.clearGlass ? 0.10 : 0.18].CGColor,
                    (id)[tint ?: UIColor.whiteColor colorWithAlphaComponent:tint ? amount * CGColorGetAlpha(tint.CGColor) : 0.015].CGColor,
                    (id)[UIColor.blackColor colorWithAlphaComponent:dark ? 0.09 : 0.045].CGColor];
    id glint = (id)[UIColor.whiteColor colorWithAlphaComponent:dark ? 0.58 : 0.82].CGColor;
    id shade = (id)[ink colorWithAlphaComponent:high ? 0.70 : 0.23].CGColor;
    self.edge.colors = @[glint, shade, glint, shade];
    self.edge.hidden = self.highlight.hidden = cover;
    [CATransaction commit];
}
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    [self setNeedsLayout];
}
@end

void encoreUpdateGlassRim(UIVisualEffectView *host, BOOL enabled, UIColor *color, BOOL clear, BOOL interactive) {
    static char key;
    if (!host) return;
    EncoreGlassRim17 *rim = objc_getAssociatedObject(host, &key);
    if (rim.observer && (!enabled || !interactive)) {
        [host removeGestureRecognizer:rim.observer];
        rim.observer = nil;
        rim.highlight.opacity = 0;
    }
    if (!enabled) {
        if (rim) {
            [rim removeFromSuperview];
            objc_setAssociatedObject(host, &key, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    if (!rim) {
        rim = [[EncoreGlassRim17 alloc] initWithFrame:host.contentView.bounds];
        rim.host = host;
        objc_setAssociatedObject(host, &key, rim, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (rim.superview != host.contentView) {
        rim.frame = host.contentView.bounds;
        [host.contentView insertSubview:rim atIndex:0];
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
    rim.wash = color;
    rim.clearGlass = clear;
    [rim setNeedsLayout];
}

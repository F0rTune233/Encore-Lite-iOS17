#import <UIKit/UIKit.h>
#import <UIKit/UIGestureRecognizerSubclass.h>
#import <objc/runtime.h>
#import <objc/message.h>

// GlassSurface17.swift owns the shared control / panel / cover policy.
extern int32_t encoreGlassBacking17(double width, double height);
extern void encoreMarkTabShelf17(UIView *shelf);
extern void encoreReapplyCornerConfiguration17(UIView *view);
extern void encoreRefreshBarBadge17(UIBarButtonItem *item);
enum { EncoreGlassControl = 0, EncoreGlassCover = 2 };

static void (*origViewLayoutSubviews17)(id, SEL);
static void encoreViewLayoutSubviews17(id self, SEL _cmd) {
    origViewLayoutSubviews17(self, _cmd);
    encoreReapplyCornerConfiguration17((UIView *)self);
}

void encoreEnableCornerLayout17(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Method m = class_getInstanceMethod(UIView.class, @selector(layoutSubviews));
        if (m) origViewLayoutSubviews17 = (void *)method_setImplementation(m, (IMP)encoreViewLayoutSubviews17);
    });
}

static void (*origBarItemSetCustomView17)(id, SEL, UIView *);
static void encoreBarItemSetCustomView17(id self, SEL _cmd, UIView *view) {
    origBarItemSetCustomView17(self, _cmd, view);
    encoreRefreshBarBadge17((UIBarButtonItem *)self);
}

void encoreEnableBarBadge17(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Method m = class_getInstanceMethod(UIBarButtonItem.class, @selector(setCustomView:));
        if (m) origBarItemSetCustomView17 = (void *)method_setImplementation(m, (IMP)encoreBarItemSetCustomView17);
    });
}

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
    wash.startPoint = CGPointMake(0.5, 0);
    wash.endPoint = CGPointMake(0.5, 1);
    self.edge.startPoint = CGPointZero;
    self.edge.endPoint = CGPointMake(1, 1);
    wash.backgroundColor = [base colorWithAlphaComponent:solid ? 1 : (self.clearGlass ? 0.035 : (high ? 0.42 : 0.14))].CGColor;
    wash.colors = cover ? nil : @[(id)[UIColor.whiteColor colorWithAlphaComponent:self.clearGlass ? 0.14 : 0.24].CGColor,
                    (id)[tint ?: UIColor.whiteColor colorWithAlphaComponent:tint ? amount * CGColorGetAlpha(tint.CGColor) : 0.04].CGColor,
                    (id)[UIColor.blackColor colorWithAlphaComponent:dark ? 0.10 : 0.04].CGColor,
                    (id)[UIColor.whiteColor colorWithAlphaComponent:dark ? 0.10 : 0.16].CGColor];
    id glint = (id)[UIColor.whiteColor colorWithAlphaComponent:dark ? 0.64 : 0.88].CGColor;
    id caustic = (id)[UIColor.whiteColor colorWithAlphaComponent:dark ? 0.28 : 0.48].CGColor;
    id shade = (id)[ink colorWithAlphaComponent:high ? 0.72 : 0.22].CGColor;
    self.edge.colors = @[glint, shade, caustic, shade];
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

static void *EncoreTabBarVisibilityContext = &EncoreTabBarVisibilityContext;
static char encoreTabShelfKey;

@interface EncoreTabShelf17 : UIView <UIGestureRecognizerDelegate>
@property (nonatomic, weak) UITabBarController *tabs;
@property (nonatomic, strong) UITabBar *observedBar;
@property (nonatomic, strong) UIView *content;
@property (nonatomic, strong) UIPanGestureRecognizer *scrollPan;
@property (nonatomic) BOOL translates;
@property (nonatomic) BOOL minimized;
// CGPoint stores (original bottom, bottom we applied). If the app replaces
// the value while visible, never subtract our old height from its new inset.
@property (nonatomic, strong) NSMapTable<UIViewController *, NSValue *> *insets;
- (void)refreshMinimizeBehavior;
@end

static NSInteger encoreTabMinimizeMode(UITabBarController *tabs) {
    if (!tabs) return 0;
    SEL sel = sel_registerName("tabBarMinimizeBehavior");
    if (![tabs respondsToSelector:sel]) return 0;
    return ((NSInteger (*)(id, SEL))objc_msgSend)(tabs, sel);
}

@implementation EncoreTabShelf17
- (void)stopObservingBar {
    if (self.scrollPan) {
        [self.scrollPan.view removeGestureRecognizer:self.scrollPan];
        self.scrollPan = nil;
    }
    if (!self.observedBar) return;
    [self.observedBar removeObserver:self forKeyPath:@"hidden" context:EncoreTabBarVisibilityContext];
    [self.observedBar removeObserver:self forKeyPath:@"alpha" context:EncoreTabBarVisibilityContext];
    self.observedBar = nil;
}
- (void)startObservingBar:(UITabBar *)bar inRoot:(UIView *)root {
    [self stopObservingBar];
    if (bar) {
        self.observedBar = bar;
        [bar addObserver:self forKeyPath:@"hidden" options:0 context:EncoreTabBarVisibilityContext];
        [bar addObserver:self forKeyPath:@"alpha" options:0 context:EncoreTabBarVisibilityContext];
    }
    if (root) {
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
    void (^apply)(void) = ^{
        self.alpha = collapsed ? 0.0 : 1.0;
        self.transform = collapsed ? CGAffineTransformMakeTranslation(0, 18) : CGAffineTransformIdentity;
    };
    if (animated && !UIAccessibilityIsReduceMotionEnabled()) {
        [UIView animateWithDuration:0.22 delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:apply completion:nil];
    } else {
        apply();
    }
    [self syncBarVisibility];
}
- (void)refreshMinimizeBehavior {
    NSInteger mode = encoreTabMinimizeMode(self.tabs);
    if (mode != 2 && mode != 3 && self.minimized) {
        [self setMinimizedState:NO animated:YES];
    }
}
- (void)handleScrollPan:(UIPanGestureRecognizer *)pan {
    NSInteger mode = encoreTabMinimizeMode(self.tabs);
    if (mode != 2 && mode != 3) {
        if (self.minimized) [self setMinimizedState:NO animated:YES];
        return;
    }
    if (pan.state != UIGestureRecognizerStateChanged) return;
    CGFloat dy = [pan translationInView:pan.view].y;
    if (fabs(dy) < 24) return;
    // dy < 0 means dragging finger up (scrolling content down).
    BOOL scrollingDown = dy < 0;
    BOOL shouldMinimize = (mode == 2) ? scrollingDown : !scrollingDown;
    [self setMinimizedState:shouldMinimize animated:YES];
    [pan setTranslation:CGPointZero inView:pan.view];
}
- (void)dealloc {
    [self stopObservingBar];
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
    UITabBar *bar = self.tabs.tabBar;
    BOOL barHidden = !bar || bar.hidden || bar.alpha < 0.01;
    if (self.hidden != barHidden) self.hidden = barHidden;
    BOOL reserveSpace = !barHidden && !self.minimized;
    if (self.superview) [self reserve:reserveSpace ? CGRectGetHeight(self.bounds) + 12 : 0];
}
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object
                        change:(NSDictionary<NSKeyValueChangeKey, id> *)change context:(void *)context {
    if (context == EncoreTabBarVisibilityContext) {
        [self syncBarVisibility];
        return;
    }
    [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    [self syncBarVisibility];
}
- (void)detach {
    [self stopObservingBar];
    [self removeFromSuperview];
    [self reserve:0];
    if ([self.content isDescendantOfView:self]) {
        [self.content removeFromSuperview];
        self.content.translatesAutoresizingMaskIntoConstraints = self.translates;
    }
}
@end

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
    EncoreTabShelf17 *shelf = objc_getAssociatedObject(tabs, &encoreTabShelfKey);
    [shelf refreshMinimizeBehavior];
}

void encoreDisplayTabAccessory(UITabBarController *tabs, UIView *content, BOOL animated) {
    EncoreTabShelf17 *old = objc_getAssociatedObject(tabs, &encoreTabShelfKey);
    if (old.content == content && old.superview) return;
    [old detach];
    objc_setAssociatedObject(tabs, &encoreTabShelfKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (![content isKindOfClass:UIView.class]) return;
    EncoreTabShelf17 *shelf = [EncoreTabShelf17 new];
    shelf.tabs = tabs;
    shelf.insets = NSMapTable.weakToStrongObjectsMapTable;
    shelf.content = content;
    objc_setAssociatedObject(tabs, &encoreTabShelfKey, shelf, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    // Avoid re-entering loadView if the accessory was set during construction.
    __weak UITabBarController *owner = tabs;
    void (^install)(void) = ^{
        UITabBarController *controller = owner;
        if (!controller || objc_getAssociatedObject(controller, &encoreTabShelfKey) != shelf) return;
        UIView *root = controller.view;
        UITabBar *bar = controller.tabBar;
        if (objc_getAssociatedObject(controller, &encoreTabShelfKey) != shelf ||
            ![bar isDescendantOfView:root] || [root isDescendantOfView:content] ||
            [bar isDescendantOfView:content]) return;
        UIVisualEffectView *glass = [[UIVisualEffectView alloc] initWithEffect:encoreGlassBlur(NO)];
        glass.clipsToBounds = YES;
        glass.layer.cornerCurve = kCACornerCurveContinuous;
        glass.layer.cornerRadius = 22;
        encoreUpdateGlassRim(glass, YES, nil, NO, NO);
        shelf.translatesAutoresizingMaskIntoConstraints = NO;
        encoreMarkTabShelf17(shelf);
        [root addSubview:shelf];
        glass.frame = shelf.bounds;
        glass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [shelf addSubview:glass];
        shelf.translates = content.translatesAutoresizingMaskIntoConstraints;
        content.translatesAutoresizingMaskIntoConstraints = NO;
        [glass.contentView addSubview:content];
        NSLayoutConstraint *preferred = [shelf.heightAnchor constraintEqualToConstant:44];
        preferred.priority = UILayoutPriorityDefaultLow - 1;
        NSLayoutConstraint *minimum = [shelf.heightAnchor constraintGreaterThanOrEqualToConstant:44];
        minimum.priority = 999;
        [NSLayoutConstraint activateConstraints:@[
            [shelf.leadingAnchor constraintEqualToAnchor:root.safeAreaLayoutGuide.leadingAnchor constant:12],
            [shelf.trailingAnchor constraintEqualToAnchor:root.safeAreaLayoutGuide.trailingAnchor constant:-12],
            [shelf.bottomAnchor constraintEqualToAnchor:bar.topAnchor constant:-6],
            preferred, minimum,
            [content.centerXAnchor constraintEqualToAnchor:shelf.centerXAnchor],
            [content.centerYAnchor constraintEqualToAnchor:shelf.centerYAnchor],
            [content.heightAnchor constraintEqualToAnchor:shelf.heightAnchor],
        ]];
        NSLayoutConstraint *width = [content.widthAnchor constraintEqualToAnchor:shelf.widthAnchor constant:-24];
        width.priority = 999;
        width.active = YES;
        [shelf startObservingBar:bar inRoot:root];
        [shelf syncBarVisibility];
        if (animated && !UIAccessibilityIsReduceMotionEnabled() && !shelf.hidden) {
            shelf.transform = CGAffineTransformMakeTranslation(0, 8);
            [UIView animateWithDuration:0.22 animations:^{ shelf.transform = CGAffineTransformIdentity; }];
        }
    };
    if (tabs.isViewLoaded) install();
    else dispatch_async(dispatch_get_main_queue(), install);
}

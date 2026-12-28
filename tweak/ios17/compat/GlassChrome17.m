#import <UIKit/UIKit.h>
#import <objc/runtime.h>

UIVisualEffect *encoreGlassBlur(BOOL clear) {
    return [UIBlurEffect effectWithStyle:clear ? UIBlurEffectStyleSystemUltraThinMaterial : UIBlurEffectStyleSystemThinMaterial];
}

// Only the glass fallback gets this view. Leave the host layer, clipping,
// accessibility and all of the application's controls alone.
@interface EncoreGlassRim17 : UIView
@property (nonatomic, strong) UIColor *wash;
@property (nonatomic) BOOL opaqueBacking;
@property (nonatomic, weak) UIVisualEffectView *host;
@end

@implementation EncoreGlassRim17
- (void)layoutSubviews {
    [super layoutSubviews];
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    BOOL high = self.traitCollection.accessibilityContrast == UIAccessibilityContrastHigh;
    UIColor *ink = dark ? UIColor.whiteColor : UIColor.blackColor;
    self.layer.cornerRadius = MAX(self.host.layer.cornerRadius, self.superview.layer.cornerRadius);
    self.layer.cornerCurve = self.host.layer.cornerCurve;
    self.layer.borderWidth = high ? 1.5 : 1;
    self.layer.borderColor = [ink colorWithAlphaComponent:high ? 0.55 : (dark ? 0.32 : 0.16)].CGColor;
    if (self.opaqueBacking) {
        // Keep a pure glass control present even over a uniform backdrop.
        self.backgroundColor = dark ? [UIColor colorWithWhite:0.16 alpha:1] : [UIColor colorWithWhite:0.96 alpha:1];
    } else {
        self.backgroundColor = [(self.wash ?: UIColor.whiteColor) colorWithAlphaComponent:self.wash ? 0.14 : (dark ? 0.09 : 0.18)];
    }
}
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    [self setNeedsLayout];
}
@end

void encoreUpdateGlassRim(UIVisualEffectView *host, BOOL enabled, UIColor *color, BOOL opaqueBacking) {
    static char key;
    if (!host) return;
    EncoreGlassRim17 *rim = objc_getAssociatedObject(host, &key);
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
        rim.userInteractionEnabled = NO;
        rim.accessibilityElementsHidden = YES;
        rim.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        objc_setAssociatedObject(host, &key, rim, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (rim.superview != host.contentView) [host.contentView insertSubview:rim atIndex:0];
    rim.wash = color;
    rim.opaqueBacking = opaqueBacking;
    [rim setNeedsLayout];
}

// Do not install a navigation delegate or touch an app's own animator.
// UIKit asks for a fresh origin for presentation and dismissal. Cells can
// move, become invisible or be reused between these two calls.
#import "ZoomGeometry17.h"

RUNTIME(UIZoomTransitionSourceViewProviderContext)
@interface EncoreZoomSource17 : NSObject
@property(nonatomic, strong) UIViewController *sourceViewController, *zoomedViewController;
@end
@implementation EncoreZoomSource17
@end

@interface EncoreZoomAnimator17 : NSObject <UIViewControllerAnimatedTransitioning>
@property(nonatomic) BOOL entering;
@property(nonatomic, strong) EncoreZoomOptions *options;
@property(nonatomic, weak) UIView *origin;
@end

@implementation EncoreZoomAnimator17
- (NSTimeInterval)transitionDuration:(id<UIViewControllerContextTransitioning>)context {
    if (!context.isAnimated) return 0;
    return UIAccessibilityIsReduceMotionEnabled() ? 0.18 : (_entering ? 0.40 : 0.32);
}
- (void)animateTransition:(id<UIViewControllerContextTransitioning>)context {
    BOOL entering = _entering;
    UIView *container = context.containerView;
    UIView *from = [context viewForKey:UITransitionContextFromViewKey];
    UIView *to = [context viewForKey:UITransitionContextToViewKey];
    UIViewController *vc = [context viewControllerForKey:entering ? UITransitionContextToViewControllerKey
                                                                  : UITransitionContextFromViewControllerKey];
    UIView *target = entering ? to : from;
    if (!target || !container) { [context completeTransition:NO]; return; }
    BOOL inserted = to && !to.superview;
    if (entering) {
        CGRect finalFrame = [context finalFrameForViewController:vc];
        if (encoreZoomRect17(finalFrame)) to.frame = finalFrame;
        [container addSubview:to];
    } else if (inserted) {
        [container insertSubview:to belowSubview:from];
    }
    [target layoutIfNeeded];
    CGAffineTransform resting = target.transform, start = resting;
    CGFloat alpha = target.alpha;
    UIView *origin = _origin;
    if (origin.window && origin.window == container.window && !origin.hidden &&
        !UIAccessibilityIsReduceMotionEnabled() && CGAffineTransformIsIdentity(resting)) {
        CGRect alignment = vc.view.bounds;
        CGRect (^provider)(id) = _options.alignmentRectProvider;
        if (provider) {
            EncoreZoomAlignmentContext *info = [EncoreZoomAlignmentContext new];
            info.sourceView = origin;
            info.zoomedViewController = vc;
            CGRect requested = provider(info);
            if (encoreZoomRect17(requested)) alignment = requested;
        }
        CGRect source = [origin convertRect:origin.bounds toView:container];
        if (CGRectIntersectsRect(container.bounds, source)) {
            start = encoreZoomMap17(source, [vc.view convertRect:alignment toView:container],
                                   [target convertPoint:CGPointMake(CGRectGetMidX(target.bounds), CGRectGetMidY(target.bounds)) toView:container]);
        }
    }
    UIView *shade = nil;
    if (_options.dimmingColor || _options.dimmingVisualEffect) {
        shade = _options.dimmingVisualEffect ? [[UIVisualEffectView alloc] initWithEffect:_options.dimmingVisualEffect] : [UIView new];
        shade.userInteractionEnabled = NO;
        shade.backgroundColor = _options.dimmingColor;
        shade.frame = container.bounds;
        if (target.superview == container) [container insertSubview:shade belowSubview:target];
    }
    shade.alpha = entering ? 0 : 1;
    if (entering) { target.transform = start; target.alpha = 0; }
    [UIView animateWithDuration:[self transitionDuration:context] delay:0
        usingSpringWithDamping:0.9 initialSpringVelocity:0
        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionCurveEaseInOut
        animations:^{
            target.transform = entering ? resting : start;
            target.alpha = entering ? alpha : 0;
            shade.alpha = entering ? 1 : 0;
        } completion:^(BOOL finished) {
            BOOL cancelled = context.transitionWasCancelled;
            [shade removeFromSuperview];
            if (cancelled && inserted) [to removeFromSuperview];
            if (!cancelled && !entering) [from removeFromSuperview];
            target.transform = resting;
            target.alpha = alpha;
            [context completeTransition:!cancelled];
        }];
}
@end

@implementation EncoreTransition (Zoom17)
- (id<UIViewControllerAnimatedTransitioning>)animatorFrom17:(UIViewController *)source
                                                      zoom:(UIViewController *)zoom entering:(BOOL)entering {
    if (!self.sourceProvider || !source || !zoom) return nil;
    switch (zoom.modalPresentationStyle) {
        case UIModalPresentationFullScreen:
        case UIModalPresentationOverFullScreen:
        case UIModalPresentationCurrentContext:
        case UIModalPresentationOverCurrentContext: break;
        default: return nil; // Preserve native detents, popovers, custom and adaptive presentations.
    }
    EncoreZoomSource17 *context = [EncoreZoomSource17 new];
    context.sourceViewController = source;
    context.zoomedViewController = zoom;
    id (^provider)(id) = self.sourceProvider;
    id result = provider(context);
    UIView *origin = [result isKindOfClass:UIBarButtonItem.class] ? [(UIBarButtonItem *)result customView] : result;
    if (![origin isKindOfClass:UIView.class] || !origin.window || origin.hidden) return nil;
    EncoreZoomAnimator17 *animator = [EncoreZoomAnimator17 new];
    animator.entering = entering;
    animator.options = self.zoomOptions;
    animator.origin = origin;
    return animator;
}
- (id<UIViewControllerAnimatedTransitioning>)animationControllerForPresentedController:(UIViewController *)presented
    presentingController:(UIViewController *)presenting sourceController:(UIViewController *)source {
    return [self animatorFrom17:source ?: presenting zoom:presented entering:YES];
}
- (id<UIViewControllerAnimatedTransitioning>)animationControllerForDismissedController:(UIViewController *)dismissed {
    return [self animatorFrom17:dismissed.presentingViewController zoom:dismissed entering:NO];
}
@end

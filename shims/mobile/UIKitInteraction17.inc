// Native iOS 17 alternatives for newer UIKit selectors. Installed only
// when UIKit doesn't implement the selector, before the generic table.
static void impact17(UIImpactFeedbackGenerator *g, SEL cmd, CGPoint location) {
    [g impactOccurred];
}
static void impactIntensity17(UIImpactFeedbackGenerator *g, SEL cmd, CGFloat intensity, CGPoint location) {
    [g impactOccurredWithIntensity:intensity];
}
static void selection17(UISelectionFeedbackGenerator *g, SEL cmd, CGPoint location) {
    [g selectionChanged];
}
static void notification17(UINotificationFeedbackGenerator *g, SEL cmd, UINotificationFeedbackType type, CGPoint location) {
    [g notificationOccurred:type];
}
static CADisplayLink *sceneLink17(UIWindowScene *scene, SEL cmd, id target, SEL selector) {
    // Leave run-loop registration and invalidation with the caller.
    return [scene.screen displayLinkWithTarget:target selector:selector]
        ?: [CADisplayLink displayLinkWithTarget:target selector:selector];
}

// Configuration objects are copied and updated before being applied. Only
// observe those paths after a client explicitly sets the new property.
static char listAlphaKey17, savedAlphaKey17;
static CGFloat listAlpha17(id configuration, SEL cmd) {
    NSNumber *value = objc_getAssociatedObject(configuration, &listAlphaKey17);
    return value ? value.doubleValue : 1;
}
static void copyListAlpha17(id source, id result) {
    NSNumber *value = objc_getAssociatedObject(source, &listAlphaKey17);
    if (value && result && source != result)
        objc_setAssociatedObject(result, &listAlphaKey17, value, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static void applyListAlpha17(UIView *view, id configuration) {
    if (!view) return;
    NSNumber *value = objc_getAssociatedObject(configuration, &listAlphaKey17);
    NSArray<NSNumber *> *previous = objc_getAssociatedObject(view, &savedAlphaKey17);
    if (!value && !previous) return;
    CGFloat original = view.alpha;
    if (previous && fabs(original - previous.lastObject.doubleValue) < 0.00001)
        original = previous.firstObject.doubleValue;
    CGFloat adjusted = value ? original * value.doubleValue : original;
    objc_setAssociatedObject(view, &savedAlphaKey17, value ? @[@(original), @(adjusted)] : nil,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    view.alpha = adjusted;
}

static void installListAlpha17(void) {
    Class cls = objc_getClass("UIListContentConfiguration");
    SEL copy = @selector(copyWithZone:);
    Method method = class_getInstanceMethod(cls, copy);
    if (method) {
        // copyWithZone: returns +1. Pass it through without ARC rebalancing
        // the original implementation's ownership convention.
        void *(*original)(id, SEL, NSZone *) = (void *)method_getImplementation(method);
        IMP replacement = imp_implementationWithBlock(^void *(id config, NSZone *zone) {
            void *result = original(config, copy, zone);
            copyListAlpha17(config, (__bridge id)result);
            return result;
        });
        class_replaceMethod(cls, copy, replacement, method_getTypeEncoding(method));
    }
    SEL update = sel_registerName("updatedConfigurationForState:");
    method = class_getInstanceMethod(cls, update);
    if (method) {
        id (*original)(id, SEL, id) = (void *)method_getImplementation(method);
        IMP replacement = imp_implementationWithBlock(^id(id config, id state) {
            id result = original(config, update, state);
            copyListAlpha17(config, result);
            return result;
        });
        class_replaceMethod(cls, update, replacement, method_getTypeEncoding(method));
    }
    SEL make = sel_registerName("makeContentView");
    method = class_getInstanceMethod(cls, make);
    if (method) {
        id (*original)(id, SEL) = (void *)method_getImplementation(method);
        IMP replacement = imp_implementationWithBlock(^id(id config) {
            UIView *result = original(config, make);
            applyListAlpha17(result, config);
            return result;
        });
        class_replaceMethod(cls, make, replacement, method_getTypeEncoding(method));
    }
    Class content = objc_getClass("UIListContentView");
    SEL set = sel_registerName("setConfiguration:");
    method = class_getInstanceMethod(content, set);
    if (method) {
        void (*original)(id, SEL, id) = (void *)method_getImplementation(method);
        IMP replacement = imp_implementationWithBlock(^(UIView *view, id config) {
            original(view, set, config);
            applyListAlpha17(view, config);
        });
        class_replaceMethod(content, set, replacement, method_getTypeEncoding(method));
    }
}

static void setListAlpha17(id configuration, SEL cmd, CGFloat alpha) {
    if (!isfinite(alpha)) return;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ installListAlpha17(); });
    objc_setAssociatedObject(configuration, &listAlphaKey17, @(MIN(1, MAX(0, alpha))),
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

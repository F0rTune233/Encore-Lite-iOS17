// UIKit 26 Liquid Glass & navigation/scroll edge effect fallbacks on iOS 17.0.
// Avoids importing <UIKit/UIKit.h> so our class implementations never collide with
// iPhoneOS 26 SDK header declarations while still inheriting from the real UIVisualEffect.
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <objc/runtime.h>
#import <objc/message.h>

@interface UIVisualEffect : NSObject <NSCopying, NSSecureCoding>
@end

__attribute__((visibility("default")))
@interface UIGlassEffect : UIVisualEffect
@property (nonatomic, getter=isInteractive) BOOL interactive;
@property (nonatomic, copy, nullable) id tintColor;
@property (nonatomic) NSInteger style;
+ (instancetype)effectWithStyle:(NSInteger)style;
@end

@implementation UIGlassEffect
+ (instancetype)effectWithStyle:(NSInteger)style {
    UIGlassEffect *e = [[self alloc] init];
    e.style = style;
    return e;
}
- (id)copyWithZone:(NSZone *)zone {
    UIGlassEffect *copy = [[[self class] allocWithZone:zone] init];
    copy.interactive = self.interactive;
    copy.tintColor = self.tintColor;
    copy.style = self.style;
    return copy;
}
@end

__attribute__((visibility("default")))
@interface UIGlassContainerEffect : UIVisualEffect
@property (nonatomic) CGFloat spacing;
@end

@implementation UIGlassContainerEffect
- (id)copyWithZone:(NSZone *)zone {
    UIGlassContainerEffect *copy = [[[self class] allocWithZone:zone] init];
    copy.spacing = self.spacing;
    return copy;
}
@end

__attribute__((visibility("default")))
@interface UIScrollEdgeEffectStyle : NSObject <NSCopying>
@property (class, nonatomic, readonly) UIScrollEdgeEffectStyle *automaticStyle;
@property (class, nonatomic, readonly) UIScrollEdgeEffectStyle *hardStyle;
@property (class, nonatomic, readonly) UIScrollEdgeEffectStyle *softStyle;
@end

@implementation UIScrollEdgeEffectStyle
+ (UIScrollEdgeEffectStyle *)automaticStyle { static UIScrollEdgeEffectStyle *s; static dispatch_once_t o; dispatch_once(&o, ^{ s = [self new]; }); return s; }
+ (UIScrollEdgeEffectStyle *)hardStyle { static UIScrollEdgeEffectStyle *s; static dispatch_once_t o; dispatch_once(&o, ^{ s = [self new]; }); return s; }
+ (UIScrollEdgeEffectStyle *)softStyle { static UIScrollEdgeEffectStyle *s; static dispatch_once_t o; dispatch_once(&o, ^{ s = [self new]; }); return s; }
- (id)copyWithZone:(NSZone *)zone { return self; }
@end

__attribute__((visibility("default")))
@interface UIScrollEdgeEffect : NSObject
@property (nonatomic, getter=isHidden) BOOL hidden;
@property (nonatomic, strong) UIScrollEdgeEffectStyle *style;
@end

@implementation UIScrollEdgeEffect
- (instancetype)init {
    if ((self = [super init])) _style = UIScrollEdgeEffectStyle.automaticStyle;
    return self;
}
@end

__attribute__((visibility("default")))
@interface UIScrollEdgeElementContainerInteraction : NSObject
@property (nonatomic, weak, nullable) id scrollView;
@property (nonatomic) NSUInteger edge;
@property (nonatomic, weak, readonly, nullable) id view;
@end

@implementation UIScrollEdgeElementContainerInteraction
- (void)willMoveToView:(id)view {}
- (void)didMoveToView:(id)view { _view = view; }
@end

__attribute__((visibility("default")))
@interface UITabAccessory : NSObject
@property (nonatomic, strong, readonly) id contentView;
- (instancetype)initWithContentView:(id)contentView;
@end

@implementation UITabAccessory
- (instancetype)initWithContentView:(id)contentView {
    if ((self = [super init])) _contentView = contentView;
    return self;
}
@end

// ---- UIVisualEffectView graceful fallback for UIGlassEffect / UIGlassContainerEffect ------------

extern id encoreGlassBlur(BOOL clear);
extern void encoreUpdateGlassRim(id host, BOOL enabled, id color, BOOL clear, BOOL interactive);

static id encoreSanitizeEffect(id effect) {
    if ([effect isKindOfClass:UIGlassEffect.class]) {
        return encoreGlassBlur(((UIGlassEffect *)effect).style == 1);
    }
    if ([effect isKindOfClass:[UIGlassContainerEffect class]]) {
        return encoreGlassBlur(NO);
    }
    return effect;
}

static void encoreApplyGlass(id host, id effect) {
    if ([effect isKindOfClass:UIGlassEffect.class]) {
        UIGlassEffect *glass = (UIGlassEffect *)effect;
        encoreUpdateGlassRim(host, YES, glass.tintColor, glass.style == 1, glass.isInteractive);
    } else {
        // A container may be the only material behind a menu's action rows.
        encoreUpdateGlassRim(host, [effect isKindOfClass:UIGlassContainerEffect.class], nil, NO, NO);
    }
}

static id (*origVisualInit)(id, SEL, id);
static id encoreVisualInit(id self, SEL _cmd, id effect) {
    id host = origVisualInit(self, _cmd, encoreSanitizeEffect(effect));
    encoreApplyGlass(host, effect);
    return host;
}

static void (*origVisualSetEffect)(id, SEL, id);
static void encoreVisualSetEffect(id self, SEL _cmd, id effect) {
    origVisualSetEffect(self, _cmd, encoreSanitizeEffect(effect));
    encoreApplyGlass(self, effect);
}

static void addBoolProp(Class cls, const char *getterName, const char *setterName) {
    if (!cls) return;
    SEL g = sel_registerName(getterName), s = sel_registerName(setterName);
    if (!class_getInstanceMethod(cls, g)) {
        class_addMethod(cls, g, imp_implementationWithBlock(^BOOL(id self) {
            return [objc_getAssociatedObject(self, g) boolValue];
        }), "B@:");
    }
    if (!class_getInstanceMethod(cls, s)) {
        class_addMethod(cls, s, imp_implementationWithBlock(^(id self, BOOL v) {
            objc_setAssociatedObject(self, g, @(v), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }), "v@:B");
    }
}

static void addIntProp(Class cls, const char *getterName, const char *setterName) {
    if (!cls) return;
    SEL g = sel_registerName(getterName), s = sel_registerName(setterName);
    if (!class_getInstanceMethod(cls, g)) {
        class_addMethod(cls, g, imp_implementationWithBlock(^NSInteger(id self) {
            return [objc_getAssociatedObject(self, g) integerValue];
        }), "q@:");
    }
    if (!class_getInstanceMethod(cls, s)) {
        class_addMethod(cls, s, imp_implementationWithBlock(^(id self, NSInteger v) {
            objc_setAssociatedObject(self, g, @(v), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }), "v@:q");
    }
}

extern void encoreDisplayTabAccessory(id controller, id content, BOOL animated);
extern NSInteger encoreTabEnvironment17(id traits);

static void setAccessory(id controller, UITabAccessory *item, BOOL animated) {
    SEL key = sel_registerName("bottomAccessory");
    objc_setAssociatedObject(controller, key, item, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    encoreDisplayTabAccessory(controller, item.contentView, animated);
}

static void addLazyEdgeEffect(Class cls, const char *getterName) {
    if (!cls) return;
    SEL g = sel_registerName(getterName);
    if (!class_getInstanceMethod(cls, g)) {
        class_addMethod(cls, g, imp_implementationWithBlock(^id(id self) {
            UIScrollEdgeEffect *e = objc_getAssociatedObject(self, g);
            if (!e) {
                e = [UIScrollEdgeEffect new];
                objc_setAssociatedObject(self, g, e, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            return e;
        }), "@@:");
    }
}

__attribute__((constructor))
static void installLiquidGlassUIKit26(void) {
    Class vev = objc_getClass("UIVisualEffectView");
    if (vev) {
        Method mInit = class_getInstanceMethod(vev, sel_registerName("initWithEffect:"));
        if (mInit) origVisualInit = (void *)method_setImplementation(mInit, (IMP)encoreVisualInit);
        Method mSet = class_getInstanceMethod(vev, sel_registerName("setEffect:"));
        if (mSet) origVisualSetEffect = (void *)method_setImplementation(mSet, (IMP)encoreVisualSetEffect);
    }

    Class sv = objc_getClass("UIScrollView");
    addLazyEdgeEffect(sv, "topEdgeEffect");
    addLazyEdgeEffect(sv, "bottomEdgeEffect");
    addLazyEdgeEffect(sv, "leftEdgeEffect");
    addLazyEdgeEffect(sv, "rightEdgeEffect");

    Class bbi = objc_getClass("UIBarButtonItem");
    addBoolProp(bbi, "hidesSharedBackground", "setHidesSharedBackground:");
    addBoolProp(bbi, "sharesBackground", "setSharesBackground:");

    Class traits = objc_getClass("UITraitCollection");
    SEL environment = sel_registerName("tabAccessoryEnvironment");
    if (traits && !class_getInstanceMethod(traits, environment)) {
        class_addMethod(traits, environment, imp_implementationWithBlock(^NSInteger(id self) {
            return encoreTabEnvironment17(self);
        }), "q@:");
    }

    Class tbc = objc_getClass("UITabBarController");
    addIntProp(tbc, "tabBarMinimizeBehavior", "setTabBarMinimizeBehavior:");
    SEL key = sel_registerName("bottomAccessory");
    SEL setter = sel_registerName("setBottomAccessory:");
    SEL setAnim = sel_registerName("setBottomAccessory:animated:");
    if (!tbc || class_getInstanceMethod(tbc, key) || class_getInstanceMethod(tbc, setter)
             || class_getInstanceMethod(tbc, setAnim)) return;
    class_addMethod(tbc, key, imp_implementationWithBlock(^id(id self) {
        return objc_getAssociatedObject(self, key);
    }), "@@:");
    class_addMethod(tbc, setter, imp_implementationWithBlock(^(id self, id v) {
        setAccessory(self, v, NO);
    }), "v@:@");
    class_addMethod(tbc, setAnim, imp_implementationWithBlock(^(id self, id v, BOOL animated) {
        setAccessory(self, v, animated);
    }), "v@:@B");
}

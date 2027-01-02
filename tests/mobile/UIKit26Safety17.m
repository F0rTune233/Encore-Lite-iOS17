// Host unit test for tweak/ios17/compat/UIKitControls26.m.
// Compile & run on macOS:
//   xcrun clang -fobjc-arc -fblocks -Wall -Werror -framework Foundation -framework CoreGraphics \
//     tests/mobile/UIKit26Safety17.m -o "$RUNNER_TEMP/check-uikit26-safety"
//   "$RUNNER_TEMP/check-uikit26-safety"
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include <assert.h>
#include <math.h>
#include <stdio.h>

#define ENCORE_UIKIT26_SAFETY_TEST 1

// ---- Minimal Foundation-only UIKit mocks ---------------------------------------------------------

NS_ASSUME_NONNULL_BEGIN

@interface UIVisualEffect : NSObject <NSCopying, NSSecureCoding>
@end
@implementation UIVisualEffect
+ (BOOL)supportsSecureCoding { return YES; }
- (nullable instancetype)initWithCoder:(NSCoder *)coder { return [super init]; }
- (void)encodeWithCoder:(NSCoder *)coder {}
- (id)copyWithZone:(nullable NSZone *)zone { return [[[self class] allocWithZone:zone] init]; }
@end

@interface UIColor : NSObject <NSCopying, NSSecureCoding>
@property (nonatomic) CGFloat r, g, b, a;
+ (instancetype)colorWithRed:(CGFloat)r green:(CGFloat)g blue:(CGFloat)b alpha:(CGFloat)a;
- (instancetype)initWithRed:(CGFloat)r green:(CGFloat)g blue:(CGFloat)b alpha:(CGFloat)a;
@end
@implementation UIColor
+ (BOOL)supportsSecureCoding { return YES; }
+ (instancetype)colorWithRed:(CGFloat)r green:(CGFloat)g blue:(CGFloat)b alpha:(CGFloat)a {
    return [[self alloc] initWithRed:r green:g blue:b alpha:a];
}
- (instancetype)initWithRed:(CGFloat)r green:(CGFloat)g blue:(CGFloat)b alpha:(CGFloat)a {
    if ((self = [super init])) { _r = r; _g = g; _b = b; _a = a; }
    return self;
}
- (nullable instancetype)initWithCoder:(NSCoder *)coder {
    return [self initWithRed:[coder decodeDoubleForKey:@"r"]
                       green:[coder decodeDoubleForKey:@"g"]
                        blue:[coder decodeDoubleForKey:@"b"]
                       alpha:[coder decodeDoubleForKey:@"a"]];
}
- (void)encodeWithCoder:(NSCoder *)coder {
    [coder encodeDouble:_r forKey:@"r"];
    [coder encodeDouble:_g forKey:@"g"];
    [coder encodeDouble:_b forKey:@"b"];
    [coder encodeDouble:_a forKey:@"a"];
}
- (id)copyWithZone:(nullable NSZone *)zone {
    return [[[self class] allocWithZone:zone] initWithRed:_r green:_g blue:_b alpha:_a];
}
- (BOOL)isEqual:(nullable id)other {
    if (self == other) return YES;
    if (![other isKindOfClass:UIColor.class]) return NO;
    UIColor *o = other;
    return _r == o.r && _g == o.g && _b == o.b && _a == o.a;
}
- (NSUInteger)hash { return @(_r).hash ^ @(_g).hash ^ @(_b).hash ^ @(_a).hash; }
@end

static NSInteger gMainRebuilds = 0, gMainRevalidates = 0;
static NSInteger gContextRebuilds = 0, gContextRevalidates = 0;

@interface UIMenuSystem : NSObject
@property (class, nonatomic, readonly) UIMenuSystem *mainSystem;
@property (class, nonatomic, readonly) UIMenuSystem *contextSystem;
@property (nonatomic) BOOL isContext;
- (void)setNeedsRebuild;
- (void)setNeedsRevalidate;
@end
@implementation UIMenuSystem
+ (UIMenuSystem *)mainSystem {
    static UIMenuSystem *s;
    static dispatch_once_t o;
    dispatch_once(&o, ^{ s = [UIMenuSystem new]; });
    return s;
}
+ (UIMenuSystem *)contextSystem {
    static UIMenuSystem *s;
    static dispatch_once_t o;
    dispatch_once(&o, ^{ s = [UIMenuSystem new]; s.isContext = YES; });
    return s;
}
- (void)setNeedsRebuild {
    if (self.isContext) gContextRebuilds++;
    else gMainRebuilds++;
}
- (void)setNeedsRevalidate {
    if (self.isContext) gContextRevalidates++;
    else gMainRevalidates++;
}
@end

@interface UIGestureRecognizer : NSObject
@end
@implementation UIGestureRecognizer
@end

@interface UINavigationController : NSObject
@property (nonatomic, strong, nullable) UIGestureRecognizer *interactivePopGestureRecognizer;
@end
@implementation UINavigationController
@end

@interface UILayoutGuide : NSObject
@property (nonatomic, copy) NSString *tag;
@end
@implementation UILayoutGuide
@end

@interface UIView : NSObject
@property (nonatomic, strong, nullable) UILayoutGuide *safeAreaLayoutGuide;
@end
@implementation UIView
@end

@interface UITabBarController : NSObject
@property (nonatomic, strong, nullable) UIView *view;
@end
@implementation UITabBarController
@end

@interface UIBarButtonItemAppearance : NSObject <NSCopying>
@property (nonatomic, copy) NSString *label;
@end
@implementation UIBarButtonItemAppearance
- (id)copyWithZone:(nullable NSZone *)zone {
    UIBarButtonItemAppearance *c = [UIBarButtonItemAppearance new];
    c.label = [self.label copy];
    return c;
}
@end

@interface UIToolbarAppearance : NSObject
@property (nonatomic, strong, nullable) UIBarButtonItemAppearance *doneButtonAppearance;
@end
@implementation UIToolbarAppearance
@end

@interface UIScreen : NSObject
@property (class, nonatomic, readonly) UIScreen *mainScreen;
@property (nonatomic, strong) id coordinateSpace;
@end
@implementation UIScreen
+ (UIScreen *)mainScreen {
    static UIScreen *s;
    static dispatch_once_t o;
    dispatch_once(&o, ^{
        s = [UIScreen new];
        s.coordinateSpace = @"MainScreenCoordinateSpace";
    });
    return s;
}
@end

@interface UIWindowSceneGeometry : NSObject
@end
@implementation UIWindowSceneGeometry
@end

@interface UIBarButtonItem : NSObject
@property (nonatomic) NSInteger systemItem;
@property (nonatomic) CGFloat width;
- (instancetype)initWithBarButtonSystemItem:(NSInteger)item target:(nullable id)target action:(nullable SEL)action;
@end
@implementation UIBarButtonItem
- (instancetype)initWithBarButtonSystemItem:(NSInteger)item target:(nullable id)target action:(nullable SEL)action {
    if ((self = [super init])) _systemItem = item;
    return self;
}
@end

@interface UIBarButtonItemGroup : NSObject
@property (nonatomic, copy) NSArray *barButtonItems;
- (instancetype)initWithBarButtonItems:(NSArray *)items representativeItem:(nullable id)rep;
@end
@implementation UIBarButtonItemGroup
- (instancetype)initWithBarButtonItems:(NSArray *)items representativeItem:(nullable id)rep {
    if ((self = [super init])) _barButtonItems = [items copy];
    return self;
}
@end

@interface UIImageSymbolConfiguration : NSObject
+ (instancetype)unspecifiedConfiguration;
@end
@implementation UIImageSymbolConfiguration
+ (instancetype)unspecifiedConfiguration {
    static UIImageSymbolConfiguration *s;
    static dispatch_once_t o;
    dispatch_once(&o, ^{ s = [UIImageSymbolConfiguration new]; });
    return s;
}
@end

@interface UIDeferredMenuElement : NSObject
@property (nonatomic) BOOL cached;
+ (instancetype)elementWithProvider:(void (^)(void (^)(NSArray *)))provider;
+ (instancetype)elementWithUncachedProvider:(void (^)(void (^)(NSArray *)))provider;
@end
@implementation UIDeferredMenuElement
+ (instancetype)elementWithProvider:(void (^)(void (^)(NSArray *)))provider {
    UIDeferredMenuElement *e = [UIDeferredMenuElement new];
    e.cached = YES;
    return e;
}
+ (instancetype)elementWithUncachedProvider:(void (^)(void (^)(NSArray *)))provider {
    UIDeferredMenuElement *e = [UIDeferredMenuElement new];
    e.cached = NO;
    return e;
}
@end

@interface UIResponder : NSObject
@property (nonatomic, strong, nullable) UIResponder *nextResponder;
@end
@implementation UIResponder
@end

@interface UIMenu : NSObject
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic, copy) NSArray *children;
@property (nonatomic) NSUInteger options;
+ (instancetype)menuWithTitle:(NSString *)title image:(nullable id)image identifier:(nullable NSString *)identifier
                      options:(NSUInteger)options children:(NSArray *)children;
@end
@implementation UIMenu
+ (instancetype)menuWithTitle:(NSString *)title image:(nullable id)image identifier:(nullable NSString *)identifier
                      options:(NSUInteger)options children:(NSArray *)children {
    UIMenu *m = [UIMenu new];
    m.identifier = identifier ?: @"";
    m.options = options;
    m.children = children ?: @[];
    return m;
}
@end

@interface UIAction : NSObject
@property (nonatomic, copy) NSString *identifier;
+ (instancetype)actionWithIdentifier:(NSString *)identifier;
@end
@implementation UIAction
+ (instancetype)actionWithIdentifier:(NSString *)identifier {
    UIAction *a = [UIAction new];
    a.identifier = identifier;
    return a;
}
@end

@interface UICommand : NSObject
@property (nonatomic) SEL action;
@property (nonatomic, strong, nullable) id propertyList;
+ (instancetype)commandWithAction:(SEL)action propertyList:(nullable id)plist;
@end
@implementation UICommand
+ (instancetype)commandWithAction:(SEL)action propertyList:(nullable id)plist {
    UICommand *c = [UICommand new];
    c.action = action;
    c.propertyList = plist;
    return c;
}
@end

@interface _UIMenuBuilder : NSObject
@property (nonatomic, strong) NSMutableDictionary<NSString *, UIMenu *> *menus;
@property (nonatomic, strong) NSMutableArray<NSString *> *log;
- (nullable UIMenu *)menuForIdentifier:(NSString *)identifier;
- (void)replaceChildrenOfMenuForIdentifier:(NSString *)identifier fromChildrenBlock:(NSArray *(^)(NSArray *))block;
- (void)insertSiblingMenu:(UIMenu *)menu beforeMenuForIdentifier:(NSString *)identifier;
- (void)insertSiblingMenu:(UIMenu *)menu afterMenuForIdentifier:(NSString *)identifier;
- (void)replaceMenuForIdentifier:(NSString *)identifier withMenu:(UIMenu *)menu;
- (void)removeMenuForIdentifier:(NSString *)identifier;
@end
@implementation _UIMenuBuilder
- (instancetype)init {
    if ((self = [super init])) {
        _menus = [NSMutableDictionary dictionary];
        _log = [NSMutableArray array];
    }
    return self;
}
- (nullable UIMenu *)menuForIdentifier:(NSString *)identifier { return _menus[identifier]; }
- (void)replaceChildrenOfMenuForIdentifier:(NSString *)identifier fromChildrenBlock:(NSArray *(^)(NSArray *))block {
    UIMenu *m = _menus[identifier];
    if (!m) return;
    m.children = block(m.children);
    [_log addObject:[NSString stringWithFormat:@"replaceChildren:%@", identifier]];
}
- (void)insertSiblingMenu:(UIMenu *)menu beforeMenuForIdentifier:(NSString *)identifier {
    [_log addObject:[NSString stringWithFormat:@"before:%@:%lu", identifier, (unsigned long)menu.children.count]];
}
- (void)insertSiblingMenu:(UIMenu *)menu afterMenuForIdentifier:(NSString *)identifier {
    [_log addObject:[NSString stringWithFormat:@"after:%@:%lu", identifier, (unsigned long)menu.children.count]];
}
- (void)replaceMenuForIdentifier:(NSString *)identifier withMenu:(UIMenu *)menu {
    _menus[identifier] = menu;
    [_log addObject:[NSString stringWithFormat:@"replaceMenu:%@", identifier]];
}
- (void)removeMenuForIdentifier:(NSString *)identifier {
    [_menus removeObjectForKey:identifier];
    [_log addObject:[NSString stringWithFormat:@"removeMenu:%@", identifier]];
}
@end

NS_ASSUME_NONNULL_END

#import "../../tweak/ios17/compat/UIKitControls26.m"

// Model the system class without its newer factory.
@implementation UIColorEffect
@end
@interface NativeEffect17 : UIColorEffect
@end
@implementation NativeEffect17
+ (instancetype)effectWithColor:(id)color { return [self new]; }
@end

// Responder subclass overriding providerForDeferredMenuElement: to verify chain walk.
NS_ASSUME_NONNULL_BEGIN
@interface TestProviderResponder : UIResponder
@property (nonatomic, strong, nullable) UIDeferredMenuElementProvider *customProvider;
@end
@implementation TestProviderResponder
- (nullable id)providerForDeferredMenuElement:(id)element { return self.customProvider; }
@end
NS_ASSUME_NONNULL_END

static id _Nullable simulateNilStub(id self, SEL _cmd) { return nil; }
static id _Nullable simulateNilArgStub(id self, SEL _cmd, CGFloat x) { return nil; }
static CGFloat simulateZeroDoubleStub(id self, SEL _cmd) { return 0.0; }

static void checkColorEffect(void) {
    UIColor *red = [UIColor colorWithRed:0.9 green:0.2 blue:0.1 alpha:1.0];
    IMP native = class_getMethodImplementation(object_getClass(NativeEffect17.class), @selector(effectWithColor:));
    encoreAddClassMethodIfMissing(NativeEffect17.class, "effectWithColor:", (IMP)encoreColorEffectFactory17, "@@:@");
    assert(native == class_getMethodImplementation(object_getClass(NativeEffect17.class), @selector(effectWithColor:)));
    assert([[NativeEffect17 effectWithColor:red] isMemberOfClass:NativeEffect17.class]);
    UIColorEffect *effect = [UIColorEffect effectWithColor:red];
    assert([effect isKindOfClass:UIVisualEffect.class]);
    assert([effect.color isEqual:red]);

    UIColorEffect *copied = [effect copy];
    assert(copied != effect && [effect isEqual:copied] && effect.hash == copied.hash);

    NSError *err = nil;
    NSData *data = [NSKeyedArchiver archivedDataWithRootObject:effect requiringSecureCoding:YES error:&err];
    assert(data && !err);
    UIColorEffect *restored = [NSKeyedUnarchiver unarchivedObjectOfClass:UIColorEffect.class fromData:data error:&err];
    assert(restored && !err && [restored isEqual:effect] && [restored.color isEqual:red]);

    UIColorEffect *empty = [UIColorEffect effectWithColor:nil];
    assert(![empty isEqual:effect]);
    NSData *emptyData = [NSKeyedArchiver archivedDataWithRootObject:empty requiringSecureCoding:YES error:&err];
    assert(emptyData && !err);
    UIColorEffect *emptyRestored = [NSKeyedUnarchiver unarchivedObjectOfClass:UIColorEffect.class fromData:emptyData error:&err];
    assert(emptyRestored && !err && emptyRestored.color == nil && [emptyRestored isEqual:empty]);
    puts("Verified UIColorEffect copy, equality, and NSSecureCoding round-trip");
}

static void checkMenuAndSceneClasses(void) {
    UIMainMenuSystemConfiguration *cfg = [UIMainMenuSystemConfiguration _compatibilityConfiguration];
    assert(cfg.findingConfiguration != nil);
    cfg.documentPreference = 1;
    cfg.findingConfiguration.style = 3;
    UIMainMenuSystemConfiguration *cfgCopy = [cfg copy];
    assert(cfgCopy != cfg && cfgCopy.documentPreference == 1);
    assert(cfgCopy.findingConfiguration != cfg.findingConfiguration && cfgCopy.findingConfiguration.style == 3);

    UIMainMenuSystem *mainMenu = [UIMainMenuSystem sharedSystem];
    assert(mainMenu == [UIMainMenuSystem sharedSystem]);
    assert([mainMenu isKindOfClass:UIMenuSystem.class]);
    [mainMenu setBuildConfiguration:cfg buildHandler:^(id builder) {}];
    assert(gMainRebuilds == 1);
    [mainMenu setNeedsRebuild];
    [mainMenu setNeedsRevalidate];
    assert(gMainRebuilds == 2 && gMainRevalidates == 1);

    UIContextMenuSystem *ctxMenu = [UIContextMenuSystem sharedSystem];
    assert(ctxMenu == [UIContextMenuSystem sharedSystem]);
    assert([ctxMenu isKindOfClass:UIMenuSystem.class]);
    [ctxMenu setNeedsRebuild];
    [ctxMenu setNeedsRevalidate];
    assert(gContextRebuilds == 1 && gContextRevalidates == 1);

    UISceneWindowingControlStyle *autoStyle = [UISceneWindowingControlStyle automaticStyle];
    UISceneWindowingControlStyle *minStyle = [UISceneWindowingControlStyle minimalStyle];
    UISceneWindowingControlStyle *uniStyle = [UISceneWindowingControlStyle unifiedStyle];
    assert(autoStyle && minStyle && uniStyle);
    assert(autoStyle == [UISceneWindowingControlStyle automaticStyle]);
    assert(![autoStyle isEqual:minStyle] && ![minStyle isEqual:uniStyle] && ![autoStyle isEqual:uniStyle]);
    assert([autoStyle copy] == autoStyle);

    __block BOOL invoked = NO;
    UIDeferredMenuElementProvider *prov = [UIDeferredMenuElementProvider providerWithElementProvider:^(void (^completion)(NSArray *)) {
        invoked = YES;
        completion(@[]);
    }];
    assert(prov.elementProvider != nil);
    prov.elementProvider(^(NSArray *items) { assert(items.count == 0); });
    assert(invoked);

    id focusElem = ((id (*)(id, SEL, id, BOOL))objc_msgSend)(
        UIDeferredMenuElement.class, sel_registerName("elementUsingFocusWithIdentifier:shouldCacheItems:"), @"focus.id", YES);
    assert(focusElem != nil && ((UIDeferredMenuElement *)focusElem).cached == YES);
    id focusId = ((id (*)(id, SEL))objc_msgSend)(focusElem, sel_registerName("identifier"));
    assert([focusId isEqual:@"focus.id"]);

    UIResponder *leaf = [UIResponder new];
    UIResponder *mid = [UIResponder new];
    TestProviderResponder *root = [TestProviderResponder new];
    root.customProvider = prov;
    leaf.nextResponder = mid;
    mid.nextResponder = root;
    id foundProv = ((id (*)(id, SEL, id))objc_msgSend)(leaf, sel_registerName("providerForDeferredMenuElement:"), focusElem);
    assert(foundProv == prov);
    UIResponder *orphan = [UIResponder new];
    assert(((id (*)(id, SEL, id))objc_msgSend)(orphan, sel_registerName("providerForDeferredMenuElement:"), focusElem) == nil);
    puts("Verified UIMainMenuSystem, UIContextMenuSystem, UISceneWindowingControlStyle, and deferred menu elements");
}

static void checkNonNullGetterFixes(void) {
    // 1. UINavigationController.interactiveContentPopGestureRecognizer
    UINavigationController *nav = [UINavigationController new];
    UIGestureRecognizer *pop = [UIGestureRecognizer new];
    nav.interactivePopGestureRecognizer = pop;
    id gotPop = ((id (*)(id, SEL))objc_msgSend)(nav, sel_registerName("interactiveContentPopGestureRecognizer"));
    assert(gotPop == pop);

    UINavigationController *navNoPop = [UINavigationController new];
    id fallbackPop1 = ((id (*)(id, SEL))objc_msgSend)(navNoPop, sel_registerName("interactiveContentPopGestureRecognizer"));
    id fallbackPop2 = ((id (*)(id, SEL))objc_msgSend)(navNoPop, sel_registerName("interactiveContentPopGestureRecognizer"));
    assert([fallbackPop1 isKindOfClass:UIGestureRecognizer.class] && fallbackPop1 == fallbackPop2);

    // 2. UITabBarController.contentLayoutGuide
    UITabBarController *tabs = [UITabBarController new];
    UIView *v = [UIView new];
    UILayoutGuide *safe = [UILayoutGuide new];
    safe.tag = @"safe";
    v.safeAreaLayoutGuide = safe;
    tabs.view = v;
    id gotGuide = ((id (*)(id, SEL))objc_msgSend)(tabs, sel_registerName("contentLayoutGuide"));
    assert(gotGuide == safe);

    UITabBarController *tabsNoView = [UITabBarController new];
    id fallbackGuide1 = ((id (*)(id, SEL))objc_msgSend)(tabsNoView, sel_registerName("contentLayoutGuide"));
    id fallbackGuide2 = ((id (*)(id, SEL))objc_msgSend)(tabsNoView, sel_registerName("contentLayoutGuide"));
    assert([fallbackGuide1 isKindOfClass:UILayoutGuide.class] && fallbackGuide1 == fallbackGuide2);

    // 3. UIToolbarAppearance.prominentButtonAppearance (+ setter)
    UIToolbarAppearance *toolbar = [UIToolbarAppearance new];
    UIBarButtonItemAppearance *done = [UIBarButtonItemAppearance new];
    done.label = @"done";
    toolbar.doneButtonAppearance = done;
    UIBarButtonItemAppearance *prom = ((id (*)(id, SEL))objc_msgSend)(toolbar, sel_registerName("prominentButtonAppearance"));
    assert(prom != nil && prom != done && [prom.label isEqualToString:@"done"]);
    UIBarButtonItemAppearance *custom = [UIBarButtonItemAppearance new];
    custom.label = @"custom";
    ((void (*)(id, SEL, id))objc_msgSend)(toolbar, sel_registerName("setProminentButtonAppearance:"), custom);
    UIBarButtonItemAppearance *prom2 = ((id (*)(id, SEL))objc_msgSend)(toolbar, sel_registerName("prominentButtonAppearance"));
    assert(prom2 != nil && [prom2.label isEqualToString:@"custom"]);

    // 4. UIColor HDR/SDR getters
    UIColor *c = [UIColor colorWithRed:0.1 green:0.2 blue:0.3 alpha:1.0];
    assert(((id (*)(id, SEL))objc_msgSend)(c, sel_registerName("standardDynamicRangeColor")) == c);
    assert(((id (*)(id, SEL, CGFloat))objc_msgSend)(c, sel_registerName("colorByApplyingContentHeadroom:"), 2.0) == c);
    assert(fabs(((CGFloat (*)(id, SEL))objc_msgSend)(c, sel_registerName("linearExposure")) - 1.0) < 0.0001);

    // 5. UIWindowSceneGeometry.coordinateSpace
    UIWindowSceneGeometry *geom = [UIWindowSceneGeometry new];
    id space = ((id (*)(id, SEL))objc_msgSend)(geom, sel_registerName("coordinateSpace"));
    assert([space isEqual:@"MainScreenCoordinateSpace"]);
    puts("Verified all 6 non-null UIKit 26 getter replacements");
}

static void checkFactoriesAndMenuBuilder(void) {
    UIBarButtonItem *fixed = ((id (*)(id, SEL))objc_msgSend)(UIBarButtonItem.class, sel_registerName("fixedSpaceItem"));
    assert(fixed != nil && fixed.systemItem == 6 && fabs(fixed.width - 12.0) < 0.0001);

    UIBarButtonItemGroup *grp = ((id (*)(id, SEL))objc_msgSend)(UIBarButtonItemGroup.class, sel_registerName("groupWithFixedSpace"));
    assert(grp != nil && grp.barButtonItems.count == 1);

    id sc1 = ((id (*)(id, SEL, NSInteger))objc_msgSend)(
        UIImageSymbolConfiguration.class, sel_registerName("configurationWithColorRenderingMode:"), 1);
    id sc2 = ((id (*)(id, SEL, NSInteger))objc_msgSend)(
        UIImageSymbolConfiguration.class, sel_registerName("configurationWithVariableValueMode:"), 2);
    assert(sc1 == [UIImageSymbolConfiguration unspecifiedConfiguration] && sc2 == sc1);

    UIColor *ec1 = ((id (*)(id, SEL, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat))objc_msgSend)(
        UIColor.class, sel_registerName("colorWithRed:green:blue:alpha:exposure:"), 0.2, 0.4, 0.6, 0.8, 1.5);
    assert(ec1 != nil && fabs(ec1.r - 0.2) < 0.0001 && fabs(ec1.a - 0.8) < 0.0001);
    UIColor *ec2 = ((id (*)(id, SEL, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat))objc_msgSend)(
        UIColor.class, sel_registerName("colorWithRed:green:blue:alpha:linearExposure:"), 0.3, 0.5, 0.7, 0.9, 2.0);
    assert(ec2 != nil && fabs(ec2.g - 0.5) < 0.0001);

    void *rawColor = ((void *(*)(Class, SEL))objc_msgSend)(UIColor.class, sel_registerName("alloc"));
    UIColor *ec3 = (__bridge_transfer UIColor *)((void *(*)(void *, SEL, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat))objc_msgSend)(
        rawColor, sel_registerName("initWithRed:green:blue:alpha:exposure:"), 0.1, 0.2, 0.3, 0.4, 1.2);
    assert(ec3 != nil && fabs(ec3.b - 0.3) < 0.0001);

    // UIMenuBuilder 26 methods
    _UIMenuBuilder *builder = [_UIMenuBuilder new];
    UIAction *a1 = [UIAction actionWithIdentifier:@"act.1"];
    UICommand *cmd1 = [UICommand commandWithAction:@selector(description) propertyList:@"p1"];
    UIMenu *sub = [UIMenu menuWithTitle:@"Sub" image:nil identifier:@"sub.menu" options:0 children:@[a1, cmd1]];
    UIMenu *root = [UIMenu menuWithTitle:@"Root" image:nil identifier:@"com.apple.menu.root" options:0 children:@[sub]];
    builder.menus[@"com.apple.menu.root"] = root;
    builder.menus[@"sub.menu"] = sub;

    UIAction *a0 = [UIAction actionWithIdentifier:@"act.0"];
    UIAction *a2 = [UIAction actionWithIdentifier:@"act.2"];
    ((void (*)(id, SEL, id, id))objc_msgSend)(builder, sel_registerName("insertElements:atStartOfMenuForIdentifier:"), @[a0], @"sub.menu");
    assert(sub.children.firstObject == a0);
    ((void (*)(id, SEL, id, id))objc_msgSend)(builder, sel_registerName("insertElements:atEndOfMenuForIdentifier:"), @[a2], @"sub.menu");
    assert(sub.children.lastObject == a2);

    UIAction *beforeAct = [UIAction actionWithIdentifier:@"act.before"];
    ((void (*)(id, SEL, id, id))objc_msgSend)(builder, sel_registerName("insertElements:beforeActionForIdentifier:"), @[beforeAct], @"act.1");
    assert([sub.children indexOfObject:beforeAct] + 1 == [sub.children indexOfObject:a1]);

    ((void (*)(id, SEL, id))objc_msgSend)(builder, sel_registerName("removeActionForIdentifier:"), @"act.1");
    assert(![sub.children containsObject:a1]);

    UIAction *afterCmd = [UIAction actionWithIdentifier:@"act.afterCmd"];
    ((void (*)(id, SEL, id, SEL, id))objc_msgSend)(
        builder, sel_registerName("insertElements:afterCommandForAction:propertyList:"), @[afterCmd], @selector(description), @"p1");
    assert([sub.children indexOfObject:cmd1] + 1 == [sub.children indexOfObject:afterCmd]);

    ((void (*)(id, SEL, SEL, id))objc_msgSend)(
        builder, sel_registerName("removeCommandForAction:propertyList:"), @selector(description), @"p1");
    assert(![sub.children containsObject:cmd1]);

    ((void (*)(id, SEL, id, id))objc_msgSend)(builder, sel_registerName("insertElements:beforeMenuForIdentifier:"), @[a0], @"sub.menu");
    ((void (*)(id, SEL, id, id))objc_msgSend)(builder, sel_registerName("insertElements:afterMenuForIdentifier:"), @[a2], @"sub.menu");
    ((void (*)(id, SEL, id, id))objc_msgSend)(builder, sel_registerName("replaceMenuForIdentifier:withElements:"), @"sub.menu", @[a0]);
    assert(builder.menus[@"sub.menu"] != nil);
    ((void (*)(id, SEL, id, id))objc_msgSend)(builder, sel_registerName("replaceMenuForIdentifier:withElements:"), @"sub.menu", @[]);
    assert(builder.menus[@"sub.menu"] == nil);
    puts("Verified UIKit 26 factories and UIMenuBuilder 26 bridging");
}

int main(void) {
    @autoreleasepool {
        // Simulate UIKitSelectors.m nil/zero stubs installed beforehand to prove overrides win.
        class_addMethod(UINavigationController.class, sel_registerName("interactiveContentPopGestureRecognizer"), (IMP)simulateNilStub, "@@:");
        class_addMethod(UITabBarController.class, sel_registerName("contentLayoutGuide"), (IMP)simulateNilStub, "@@:");
        class_addMethod(UIToolbarAppearance.class, sel_registerName("prominentButtonAppearance"), (IMP)simulateNilStub, "@@:");
        class_addMethod(UIColor.class, sel_registerName("standardDynamicRangeColor"), (IMP)simulateNilStub, "@@:");
        class_addMethod(UIColor.class, sel_registerName("colorByApplyingContentHeadroom:"), (IMP)simulateNilArgStub, "@@:d");
        class_addMethod(UIColor.class, sel_registerName("linearExposure"), (IMP)simulateZeroDoubleStub, "d@:");
        class_addMethod(UIWindowSceneGeometry.class, sel_registerName("coordinateSpace"), (IMP)simulateNilStub, "@@:");

        encoreInstallUIKitControls26Impl();
        encoreInstallUIKitControls26FallbacksImpl();

        checkColorEffect();
        checkMenuAndSceneClasses();
        checkNonNullGetterFixes();
        checkFactoriesAndMenuBuilder();
    }
    return 0;
}

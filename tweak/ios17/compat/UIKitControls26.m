// UIKit 26 non-null getter crash fixes, class factories, UIColorEffect, and Menu/Scene classes on iOS 17.0.
// Avoids importing <UIKit/UIKit.h> so our class implementations never collide with
// iPhoneOS 26 SDK header declarations while still inheriting from the real UIKit base classes.
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <objc/runtime.h>
#import <objc/message.h>

NS_ASSUME_NONNULL_BEGIN

#ifndef ENCORE_UIKIT26_SAFETY_TEST
@interface UIVisualEffect : NSObject <NSCopying, NSSecureCoding>
@end

@interface UIMenuSystem : NSObject
@property (class, nonatomic, readonly) UIMenuSystem *mainSystem;
@property (class, nonatomic, readonly) UIMenuSystem *contextSystem;
- (void)setNeedsRebuild;
- (void)setNeedsRevalidate;
@end
#endif

// ---- iOS 26.1 UIColorEffect ----------------------------------------------------------------------

// The iOS 17 UIKit binary already owns UIColorEffect. Prefer its factory
// and renderer, including when the implementation is inherited.
@interface UIColorEffect : UIVisualEffect
@end
@interface UIColorEffect (EncoreColorAPI)
@property (nonatomic, readonly, nullable) id color;
+ (instancetype)effectWithColor:(nullable id)color;
- (instancetype)initWithColor:(nullable id)color;
@end

@interface EncoreColorEffect17 : UIColorEffect
@property (nonatomic, copy, nullable) id color;
@end
@implementation EncoreColorEffect17
+ (BOOL)supportsSecureCoding { return YES; }

- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    [coder encodeObject:_color forKey:@"encore.color"];
}

- (nullable instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [super initWithCoder:coder])) {
        Class colorClass = NSClassFromString(@"UIColor");
        if (colorClass) {
            _color = [coder decodeObjectOfClass:colorClass forKey:@"encore.color"];
        }
    }
    return self;
}

- (id)copyWithZone:(nullable NSZone *)zone {
    EncoreColorEffect17 *copy = [[[self class] allocWithZone:zone] init];
    copy.color = self.color;
    return copy;
}

- (BOOL)isEqual:(nullable id)other {
    if (self == other) return YES;
    if (![other isKindOfClass:EncoreColorEffect17.class]) return NO;
    UIColorEffect *o = (UIColorEffect *)other;
    return (self.color == o.color) || [self.color isEqual:o.color];
}

- (NSUInteger)hash {
    return [self.color hash] ^ (NSUInteger)0x434f4c52u;
}

@end

static id encoreColorEffectFactory17(Class cls, SEL cmd, id _Nullable color) {
    if (class_getInstanceMethod(cls, @selector(initWithColor:))) {
        return [(UIColorEffect *)[cls alloc] initWithColor:color];
    }
    EncoreColorEffect17 *effect = [[EncoreColorEffect17 alloc] init];
    effect.color = color;
    return effect;
}

// ---- iOS 26.0 Menu System & Scene classes --------------------------------------------------------

__attribute__((visibility("default")))
@interface UIMenuSystemFindElementGroupConfiguration : NSObject <NSCopying>
@property (nonatomic) NSInteger style;
@end

@implementation UIMenuSystemFindElementGroupConfiguration
- (id)copyWithZone:(nullable NSZone *)zone {
    UIMenuSystemFindElementGroupConfiguration *copy = [[[self class] allocWithZone:zone] init];
    copy.style = self.style;
    return copy;
}
@end

__attribute__((visibility("default")))
@interface UIMainMenuSystemConfiguration : NSObject <NSCopying>
@property (nonatomic) NSInteger newScenePreference;
@property (nonatomic) NSInteger documentPreference;
@property (nonatomic) NSInteger printingPreference;
@property (nonatomic) NSInteger findingPreference;
@property (nonatomic) NSInteger toolbarPreference;
@property (nonatomic) NSInteger sidebarPreference;
@property (nonatomic) NSInteger inspectorPreference;
@property (nonatomic) NSInteger textFormattingPreference;
@property (nonatomic, strong, readonly) UIMenuSystemFindElementGroupConfiguration *findingConfiguration;
+ (instancetype)_compatibilityConfiguration;
@end

@implementation UIMainMenuSystemConfiguration {
    UIMenuSystemFindElementGroupConfiguration *_findingConfiguration;
}

- (instancetype)init {
    if ((self = [super init])) {
        _findingConfiguration = [[UIMenuSystemFindElementGroupConfiguration alloc] init];
    }
    return self;
}

- (UIMenuSystemFindElementGroupConfiguration *)findingConfiguration {
    if (!_findingConfiguration) {
        _findingConfiguration = [[UIMenuSystemFindElementGroupConfiguration alloc] init];
    }
    return _findingConfiguration;
}

+ (instancetype)_compatibilityConfiguration {
    return [[self alloc] init];
}

- (id)copyWithZone:(nullable NSZone *)zone {
    UIMainMenuSystemConfiguration *copy = [[[self class] allocWithZone:zone] init];
    copy.newScenePreference = self.newScenePreference;
    copy.documentPreference = self.documentPreference;
    copy.printingPreference = self.printingPreference;
    copy.findingPreference = self.findingPreference;
    copy.toolbarPreference = self.toolbarPreference;
    copy.sidebarPreference = self.sidebarPreference;
    copy.inspectorPreference = self.inspectorPreference;
    copy.textFormattingPreference = self.textFormattingPreference;
    copy->_findingConfiguration = [self.findingConfiguration copyWithZone:zone];
    return copy;
}
@end

static id _Nullable encoreNativeMenuSystem(SEL selector) {
    Class cls = objc_getClass("UIMenuSystem");
    if (!cls || ![cls respondsToSelector:selector]) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(cls, selector);
}

static void encoreForwardMenuSelector(id _Nullable target, SEL selector) {
    if (target && [target respondsToSelector:selector]) {
        ((void (*)(id, SEL))objc_msgSend)(target, selector);
    }
}

__attribute__((visibility("default")))
@interface UIMainMenuSystem : UIMenuSystem
@property (class, nonatomic, readonly) UIMainMenuSystem *sharedSystem;
- (void)setBuildConfiguration:(UIMainMenuSystemConfiguration *)configuration
                 buildHandler:(nullable void (^)(id builder))buildHandler;
- (void)__setBuildConfiguration:(UIMainMenuSystemConfiguration *)configuration
                   buildHandler:(nullable void (^)(id builder))buildHandler;
- (void)_setOverrideBuildConfiguration:(UIMainMenuSystemConfiguration *)configuration
                  overrideBuildHandler:(nullable void (^)(id builder))handler;
@end

@implementation UIMainMenuSystem {
    UIMainMenuSystemConfiguration *_Nullable _configuration;
    void (^_Nullable _buildHandler)(id);
}

+ (UIMainMenuSystem *)sharedSystem {
    static UIMainMenuSystem *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        shared = [[UIMainMenuSystem alloc] init];
    });
    return shared;
}

- (void)setBuildConfiguration:(UIMainMenuSystemConfiguration *)configuration
                 buildHandler:(nullable void (^)(id builder))buildHandler {
    _configuration = [configuration copy];
    _buildHandler = [buildHandler copy];
    [self setNeedsRebuild];
}

- (void)__setBuildConfiguration:(UIMainMenuSystemConfiguration *)configuration
                   buildHandler:(nullable void (^)(id builder))buildHandler {
    [self setBuildConfiguration:configuration buildHandler:buildHandler];
}

- (void)_setOverrideBuildConfiguration:(UIMainMenuSystemConfiguration *)configuration
                  overrideBuildHandler:(nullable void (^)(id builder))handler {
    [self setBuildConfiguration:configuration buildHandler:handler];
}

- (void)setNeedsRebuild {
    encoreForwardMenuSelector(encoreNativeMenuSystem(sel_registerName("mainSystem")),
                              sel_registerName("setNeedsRebuild"));
}

- (void)setNeedsRevalidate {
    encoreForwardMenuSelector(encoreNativeMenuSystem(sel_registerName("mainSystem")),
                              sel_registerName("setNeedsRevalidate"));
}
@end

__attribute__((visibility("default")))
@interface UIContextMenuSystem : UIMenuSystem
@property (class, nonatomic, readonly) UIContextMenuSystem *sharedSystem;
@end

@implementation UIContextMenuSystem

+ (UIContextMenuSystem *)sharedSystem {
    static UIContextMenuSystem *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        shared = [[UIContextMenuSystem alloc] init];
    });
    return shared;
}

- (void)setNeedsRebuild {
    encoreForwardMenuSelector(encoreNativeMenuSystem(sel_registerName("contextSystem")),
                              sel_registerName("setNeedsRebuild"));
}

- (void)setNeedsRevalidate {
    encoreForwardMenuSelector(encoreNativeMenuSystem(sel_registerName("contextSystem")),
                              sel_registerName("setNeedsRevalidate"));
}
@end

__attribute__((visibility("default")))
@interface UISceneWindowingControlStyle : NSObject <NSCopying>
@property (class, nonatomic, readonly) UISceneWindowingControlStyle *automaticStyle;
@property (class, nonatomic, readonly) UISceneWindowingControlStyle *minimalStyle;
@property (class, nonatomic, readonly) UISceneWindowingControlStyle *unifiedStyle;
@end

@implementation UISceneWindowingControlStyle {
    NSInteger _kind;
}

- (instancetype)initWithKind:(NSInteger)kind {
    if ((self = [super init])) {
        _kind = kind;
    }
    return self;
}

+ (UISceneWindowingControlStyle *)automaticStyle {
    static UISceneWindowingControlStyle *style;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ style = [[self alloc] initWithKind:0]; });
    return style;
}

+ (UISceneWindowingControlStyle *)minimalStyle {
    static UISceneWindowingControlStyle *style;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ style = [[self alloc] initWithKind:1]; });
    return style;
}

+ (UISceneWindowingControlStyle *)unifiedStyle {
    static UISceneWindowingControlStyle *style;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ style = [[self alloc] initWithKind:2]; });
    return style;
}

- (id)copyWithZone:(nullable NSZone *)zone { return self; }

- (BOOL)isEqual:(nullable id)other {
    if (self == other) return YES;
    if (![other isKindOfClass:UISceneWindowingControlStyle.class]) return NO;
    return _kind == ((UISceneWindowingControlStyle *)other)->_kind;
}

- (NSUInteger)hash { return (NSUInteger)_kind ^ (NSUInteger)0x57435354u; }
@end

__attribute__((visibility("default")))
@interface UIDeferredMenuElementProvider : NSObject
@property (nonatomic, copy, readonly) void (^elementProvider)(void (^completion)(NSArray *elements));
+ (instancetype)providerWithElementProvider:(void (^)(void (^completion)(NSArray *elements)))elementProvider;
- (instancetype)initWithElementProvider:(void (^)(void (^completion)(NSArray *elements)))elementProvider;
@end

@implementation UIDeferredMenuElementProvider

+ (instancetype)providerWithElementProvider:(void (^)(void (^completion)(NSArray *elements)))elementProvider {
    return [[self alloc] initWithElementProvider:elementProvider];
}

- (instancetype)initWithElementProvider:(void (^)(void (^completion)(NSArray *elements)))elementProvider {
    if ((self = [super init])) {
        _elementProvider = [elementProvider copy];
    }
    return self;
}
@end

__attribute__((visibility("default")))
@interface UIMenuDisplayPreferences : NSObject <NSCopying, NSSecureCoding>
@property (nonatomic) NSInteger maximumNumberOfTitleLines;
@end

@implementation UIMenuDisplayPreferences
+ (BOOL)supportsSecureCoding { return YES; }
- (instancetype)init {
    if ((self = [super init])) {
        _maximumNumberOfTitleLines = 0;
    }
    return self;
}
- (nullable instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [super init])) {
        _maximumNumberOfTitleLines = [coder decodeIntegerForKey:@"maximumNumberOfTitleLines"];
    }
    return self;
}
- (void)encodeWithCoder:(NSCoder *)coder {
    [coder encodeInteger:_maximumNumberOfTitleLines forKey:@"maximumNumberOfTitleLines"];
}
- (id)copyWithZone:(nullable NSZone *)zone {
    UIMenuDisplayPreferences *copy = [[[self class] allocWithZone:zone] init];
    copy.maximumNumberOfTitleLines = _maximumNumberOfTitleLines;
    return copy;
}
@end

// ---- Non-null getter crash fixes -----------------------------------------------------------------

static char encorePopRecognizerKey;
static char encoreContentGuideFallbackKey;
static char encoreProminentButtonAppearanceKey;
static char encoreDeferredIdentifierKey;

static id encoreInteractiveContentPopGesture(id self, SEL _cmd) {
    SEL popSel = sel_registerName("interactivePopGestureRecognizer");
    if ([self respondsToSelector:popSel]) {
        id pop = ((id (*)(id, SEL))objc_msgSend)(self, popSel);
        if (pop) return pop;
    }
    id fallback = objc_getAssociatedObject(self, &encorePopRecognizerKey);
    if (!fallback) {
        Class gr = objc_getClass("UIGestureRecognizer");
        if (gr) {
            fallback = [[gr alloc] init];
            objc_setAssociatedObject(self, &encorePopRecognizerKey, fallback, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
    return fallback;
}

static id encoreTabContentLayoutGuideFallback(id self) {
    SEL viewSel = sel_registerName("view");
    SEL safeSel = sel_registerName("safeAreaLayoutGuide");
    if ([self respondsToSelector:viewSel]) {
        id view = ((id (*)(id, SEL))objc_msgSend)(self, viewSel);
        if (view && [view respondsToSelector:safeSel]) {
            id guide = ((id (*)(id, SEL))objc_msgSend)(view, safeSel);
            if (guide) return guide;
        }
    }
    id fallback = objc_getAssociatedObject(self, &encoreContentGuideFallbackKey);
    if (!fallback) {
        Class lg = objc_getClass("UILayoutGuide");
        if (lg) {
            fallback = [[lg alloc] init];
            objc_setAssociatedObject(self, &encoreContentGuideFallbackKey, fallback, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
    return fallback;
}

static id encoreProminentButtonAppearance(id self, SEL _cmd) {
    id stored = objc_getAssociatedObject(self, &encoreProminentButtonAppearanceKey);
    if (stored) return stored;
    SEL doneSel = sel_registerName("doneButtonAppearance");
    if ([self respondsToSelector:doneSel]) {
        id done = ((id (*)(id, SEL))objc_msgSend)(self, doneSel);
        if (done) {
            stored = [done respondsToSelector:@selector(copy)] ? [done copy] : done;
        }
    }
    if (!stored) {
        Class itemAppearance = objc_getClass("UIBarButtonItemAppearance");
        if (itemAppearance) {
            stored = [[itemAppearance alloc] init];
        }
    }
    if (stored) {
        objc_setAssociatedObject(self, &encoreProminentButtonAppearanceKey, stored, OBJC_ASSOCIATION_COPY_NONATOMIC);
    }
    return stored;
}

static void encoreSetProminentButtonAppearance(id self, SEL _cmd, id _Nullable appearance) {
    objc_setAssociatedObject(self, &encoreProminentButtonAppearanceKey, appearance, OBJC_ASSOCIATION_COPY_NONATOMIC);
}

static id encoreStandardDynamicRangeColor(id self, SEL _cmd) { return self; }
static id encoreColorByApplyingHeadroom(id self, SEL _cmd, CGFloat headroom) { return self; }
static CGFloat encoreLinearExposure(id self, SEL _cmd) { return 1.0; }

static id _Nullable encoreWindowSceneGeometryCoordinateSpaceFallback(id self) {
    Class appCls = objc_getClass("UIApplication");
    Class sceneCls = objc_getClass("UIWindowScene");
    SEL sharedSel = sel_registerName("sharedApplication");
    SEL scenesSel = sel_registerName("connectedScenes");
    SEL geomSel = sel_registerName("effectiveGeometry");
    SEL spaceSel = sel_registerName("coordinateSpace");
    if (appCls && sceneCls && [appCls respondsToSelector:sharedSel]) {
        id app = ((id (*)(id, SEL))objc_msgSend)(appCls, sharedSel);
        if (app && [app respondsToSelector:scenesSel]) {
            id scenes = ((id (*)(id, SEL))objc_msgSend)(app, scenesSel);
            if ([scenes conformsToProtocol:@protocol(NSFastEnumeration)]) {
                for (id scene in scenes) {
                    if ([scene isKindOfClass:sceneCls] && [scene respondsToSelector:geomSel] && [scene respondsToSelector:spaceSel]) {
                        id geom = ((id (*)(id, SEL))objc_msgSend)(scene, geomSel);
                        if (geom == self) {
                            id space = ((id (*)(id, SEL))objc_msgSend)(scene, spaceSel);
                            if (space) return space;
                        }
                    }
                }
            }
        }
    }
    Class screenCls = objc_getClass("UIScreen");
    SEL mainSel = sel_registerName("mainScreen");
    if (screenCls && [screenCls respondsToSelector:mainSel]) {
        id screen = ((id (*)(id, SEL))objc_msgSend)(screenCls, mainSel);
        if (screen && [screen respondsToSelector:spaceSel]) {
            return ((id (*)(id, SEL))objc_msgSend)(screen, spaceSel);
        }
    }
    return nil;
}

// ---- Missing UIKit 26 class factories & initializers ---------------------------------------------

static id encoreBarButtonFixedSpaceItem(Class self, SEL _cmd) {
    void *allocated = ((void *(*)(Class, SEL))objc_msgSend)(self, sel_registerName("alloc"));
    void *initialized = ((void *(*)(void *, SEL, NSInteger, __unsafe_unretained id _Nullable, SEL _Nullable))objc_msgSend)(
        allocated, sel_registerName("initWithBarButtonSystemItem:target:action:"), 6 /* FixedSpace */, nil, (SEL)NULL);
    id item = (__bridge_transfer id)initialized;
    SEL setWidthSel = sel_registerName("setWidth:");
    if (item && [item respondsToSelector:setWidthSel]) {
        ((void (*)(id, SEL, CGFloat))objc_msgSend)(item, setWidthSel, 12.0);
    }
    return item;
}

static id encoreBarButtonGroupWithFixedSpace(Class self, SEL _cmd) {
    Class bbi = objc_getClass("UIBarButtonItem");
    id fixedItem = nil;
    SEL fixedSel = sel_registerName("fixedSpaceItem");
    if (bbi && [bbi respondsToSelector:fixedSel]) {
        fixedItem = ((id (*)(id, SEL))objc_msgSend)(bbi, fixedSel);
    }
    NSArray *items = fixedItem ? @[fixedItem] : @[];
    void *allocated = ((void *(*)(Class, SEL))objc_msgSend)(self, sel_registerName("alloc"));
    void *initialized = ((void *(*)(void *, SEL, __unsafe_unretained id, __unsafe_unretained id _Nullable))objc_msgSend)(
        allocated, sel_registerName("initWithBarButtonItems:representativeItem:"), items, nil);
    return (__bridge_transfer id)initialized;
}

static id encoreSymbolConfigUnspecified(Class self, SEL _cmd, NSInteger mode) {
    SEL unspec = sel_registerName("unspecifiedConfiguration");
    if ([self respondsToSelector:unspec]) {
        return ((id (*)(id, SEL))objc_msgSend)(self, unspec);
    }
    return [[self alloc] init];
}

static id encoreColorWithExposure(Class self, SEL _cmd, CGFloat r, CGFloat g, CGFloat b, CGFloat a, CGFloat exposure) {
    return ((id (*)(id, SEL, CGFloat, CGFloat, CGFloat, CGFloat))objc_msgSend)(
        self, sel_registerName("colorWithRed:green:blue:alpha:"), r, g, b, a);
}

static void *encoreColorInitWithExposure(void *self, SEL _cmd, CGFloat r, CGFloat g, CGFloat b, CGFloat a, CGFloat exposure) {
    return ((void *(*)(void *, SEL, CGFloat, CGFloat, CGFloat, CGFloat))objc_msgSend)(
        self, sel_registerName("initWithRed:green:blue:alpha:"), r, g, b, a);
}

// ---- UIDeferredMenuElement & UIResponder focus deferred menus ------------------------------------

static id _Nullable encoreDeferredUsingFocus(Class self, SEL _cmd, NSString * _Nullable identifier, BOOL shouldCacheItems) {
    SEL factory = shouldCacheItems
        ? sel_registerName("elementWithProvider:")
        : sel_registerName("elementWithUncachedProvider:");
    if (![self respondsToSelector:factory]) {
        factory = sel_registerName("elementWithProvider:");
    }
    id element = nil;
    if ([self respondsToSelector:factory]) {
        void (^provider)(void (^ _Nullable)(NSArray *)) = ^(void (^ _Nullable completion)(NSArray *)) {
            if (completion) completion(@[]);
        };
        element = ((id (*)(id, SEL, id))objc_msgSend)(self, factory, provider);
    }
    if (element && identifier) {
        objc_setAssociatedObject(element, &encoreDeferredIdentifierKey, [identifier copy], OBJC_ASSOCIATION_COPY_NONATOMIC);
    }
    return element;
}

static id _Nullable encoreDeferredIdentifier(id self, SEL _cmd) {
    return objc_getAssociatedObject(self, &encoreDeferredIdentifierKey);
}

static id _Nullable encoreResponderProviderForDeferred(id self, SEL _cmd, id element) {
    SEL nextSel = sel_registerName("nextResponder");
    if (![self respondsToSelector:nextSel]) return nil;
    id next = ((id (*)(id, SEL))objc_msgSend)(self, nextSel);
    while (next) {
        IMP imp = class_getMethodImplementation(object_getClass(next), _cmd);
        if (imp && imp != (IMP)encoreResponderProviderForDeferred) {
            return ((id (*)(id, SEL, id))objc_msgSend)(next, _cmd, element);
        }
        next = [next respondsToSelector:nextSel] ? ((id (*)(id, SEL))objc_msgSend)(next, nextSel) : nil;
    }
    return nil;
}

// ---- UIMenuBuilder 26 bridging -------------------------------------------------------------------

static id _Nullable encoreWrapElementsAsMenu(NSArray * _Nullable elements) {
    Class menuCls = objc_getClass("UIMenu");
    if (!menuCls) return nil;
    if (elements.count == 1 && [elements.firstObject isKindOfClass:menuCls]) {
        return elements.firstObject;
    }
    SEL factory = sel_registerName("menuWithTitle:image:identifier:options:children:");
    if (![menuCls respondsToSelector:factory]) return nil;
    return ((id (*)(id, SEL, id, id _Nullable, id _Nullable, NSUInteger, id))objc_msgSend)(
        menuCls, factory, @"", nil, nil, 1 /* UIMenuOptionsDisplayInline */, elements ?: @[]);
}

static void encoreMenuInsertAtStart(id self, SEL _cmd, NSArray * _Nullable elements, NSString * _Nullable identifier) {
    SEL replaceSel = sel_registerName("replaceChildrenOfMenuForIdentifier:fromChildrenBlock:");
    if (!elements.count || !identifier || ![self respondsToSelector:replaceSel]) return;
    NSArray *copy = [elements copy];
    ((void (*)(id, SEL, id, id))objc_msgSend)(self, replaceSel, identifier, ^NSArray *(NSArray * _Nullable children) {
        return [copy arrayByAddingObjectsFromArray:children ?: @[]];
    });
}

static void encoreMenuInsertAtEnd(id self, SEL _cmd, NSArray * _Nullable elements, NSString * _Nullable identifier) {
    SEL replaceSel = sel_registerName("replaceChildrenOfMenuForIdentifier:fromChildrenBlock:");
    if (!elements.count || !identifier || ![self respondsToSelector:replaceSel]) return;
    NSArray *copy = [elements copy];
    ((void (*)(id, SEL, id, id))objc_msgSend)(self, replaceSel, identifier, ^NSArray *(NSArray * _Nullable children) {
        return [(children ?: @[]) arrayByAddingObjectsFromArray:copy];
    });
}

static void encoreMenuInsertBefore(id self, SEL _cmd, NSArray * _Nullable elements, NSString * _Nullable identifier) {
    SEL insertSel = sel_registerName("insertSiblingMenu:beforeMenuForIdentifier:");
    if (!elements.count || !identifier || ![self respondsToSelector:insertSel]) return;
    id menu = encoreWrapElementsAsMenu(elements);
    if (menu) ((void (*)(id, SEL, id, id))objc_msgSend)(self, insertSel, menu, identifier);
}

static void encoreMenuInsertAfter(id self, SEL _cmd, NSArray * _Nullable elements, NSString * _Nullable identifier) {
    SEL insertSel = sel_registerName("insertSiblingMenu:afterMenuForIdentifier:");
    if (!elements.count || !identifier || ![self respondsToSelector:insertSel]) return;
    id menu = encoreWrapElementsAsMenu(elements);
    if (menu) ((void (*)(id, SEL, id, id))objc_msgSend)(self, insertSel, menu, identifier);
}

static void encoreMenuReplaceWithElements(id self, SEL _cmd, NSString * _Nullable identifier, NSArray * _Nullable elements) {
    if (!identifier) return;
    if (!elements.count) {
        SEL removeSel = sel_registerName("removeMenuForIdentifier:");
        if ([self respondsToSelector:removeSel]) {
            ((void (*)(id, SEL, id))objc_msgSend)(self, removeSel, identifier);
        }
        return;
    }
    SEL replaceSel = sel_registerName("replaceMenuForIdentifier:withMenu:");
    if (![self respondsToSelector:replaceSel]) return;
    id menu = encoreWrapElementsAsMenu(elements);
    if (menu) ((void (*)(id, SEL, id, id))objc_msgSend)(self, replaceSel, identifier, menu);
}

static NSString * _Nullable encoreFindParentMenuIdentifier(id _Nullable menu, BOOL (^predicate)(id element)) {
    SEL childrenSel = sel_registerName("children");
    SEL identSel = sel_registerName("identifier");
    Class menuCls = objc_getClass("UIMenu");
    if (!menu || ![menu respondsToSelector:childrenSel]) return nil;
    NSArray *children = ((id (*)(id, SEL))objc_msgSend)(menu, childrenSel);
    for (id child in children) {
        if (predicate(child)) {
            return [menu respondsToSelector:identSel] ? ((id (*)(id, SEL))objc_msgSend)(menu, identSel) : nil;
        }
        if (menuCls && [child isKindOfClass:menuCls]) {
            NSString *nested = encoreFindParentMenuIdentifier(child, predicate);
            if (nested) return nested;
        }
    }
    return nil;
}

typedef NS_ENUM(NSInteger, EncoreMenuMutateMode) {
    EncoreMenuMutateBefore = 0,
    EncoreMenuMutateAfter = 1,
    EncoreMenuMutateReplace = 2,
    EncoreMenuMutateRemove = 3,
};

static void encoreMutateMatchingElement(id builder, EncoreMenuMutateMode mode, NSArray * _Nullable elements,
                                        BOOL (^predicate)(id element)) {
    SEL menuSel = sel_registerName("menuForIdentifier:");
    SEL replaceSel = sel_registerName("replaceChildrenOfMenuForIdentifier:fromChildrenBlock:");
    if (![builder respondsToSelector:menuSel] || ![builder respondsToSelector:replaceSel]) return;
    id root = ((id (*)(id, SEL, id))objc_msgSend)(builder, menuSel, @"com.apple.menu.root");
    if (!root) return;
    NSString *parentID = encoreFindParentMenuIdentifier(root, predicate);
    if (!parentID) return;
    NSArray *inserted = [elements copy] ?: @[];
    ((void (*)(id, SEL, id, id))objc_msgSend)(builder, replaceSel, parentID, ^NSArray *(NSArray *children) {
        NSMutableArray *result = [NSMutableArray arrayWithCapacity:children.count + inserted.count];
        for (id child in children) {
            if (!predicate(child)) {
                [result addObject:child];
                continue;
            }
            if (mode == EncoreMenuMutateBefore) {
                [result addObjectsFromArray:inserted];
                [result addObject:child];
            } else if (mode == EncoreMenuMutateAfter) {
                [result addObject:child];
                [result addObjectsFromArray:inserted];
            } else if (mode == EncoreMenuMutateReplace) {
                [result addObjectsFromArray:inserted];
            }
            // EncoreMenuMutateRemove drops `child`.
        }
        return result;
    });
}

static BOOL (^encoreActionMatcher(NSString *identifier))(id) {
    Class actionCls = objc_getClass("UIAction");
    SEL identSel = sel_registerName("identifier");
    NSString *target = [identifier copy];
    return ^BOOL(id element) {
        if (!actionCls || ![element isKindOfClass:actionCls] || ![element respondsToSelector:identSel]) return NO;
        id eid = ((id (*)(id, SEL))objc_msgSend)(element, identSel);
        return [eid isEqual:target];
    };
}

static BOOL (^encoreCommandMatcher(SEL action, id _Nullable propertyList))(id) {
    Class cmdCls = objc_getClass("UICommand");
    SEL actionSel = sel_registerName("action");
    SEL plistSel = sel_registerName("propertyList");
    return ^BOOL(id element) {
        if (!cmdCls || ![element isKindOfClass:cmdCls] || ![element respondsToSelector:actionSel]) return NO;
        SEL elemAction = ((SEL (*)(id, SEL))objc_msgSend)(element, actionSel);
        if (elemAction != action) return NO;
        id elemPlist = [element respondsToSelector:plistSel] ? ((id (*)(id, SEL))objc_msgSend)(element, plistSel) : nil;
        return (elemPlist == propertyList) || [elemPlist isEqual:propertyList];
    };
}

static void encoreMenuInsertBeforeAction(id self, SEL _cmd, NSArray * _Nullable elements, NSString * _Nullable identifier) {
    if (!elements.count || !identifier) return;
    encoreMutateMatchingElement(self, EncoreMenuMutateBefore, elements, encoreActionMatcher(identifier));
}

static void encoreMenuInsertAfterAction(id self, SEL _cmd, NSArray * _Nullable elements, NSString * _Nullable identifier) {
    if (!elements.count || !identifier) return;
    encoreMutateMatchingElement(self, EncoreMenuMutateAfter, elements, encoreActionMatcher(identifier));
}

static void encoreMenuReplaceAction(id self, SEL _cmd, NSString * _Nullable identifier, NSArray * _Nullable elements) {
    if (!identifier) return;
    encoreMutateMatchingElement(self, EncoreMenuMutateReplace, elements, encoreActionMatcher(identifier));
}

static void encoreMenuRemoveAction(id self, SEL _cmd, NSString * _Nullable identifier) {
    if (!identifier) return;
    encoreMutateMatchingElement(self, EncoreMenuMutateRemove, nil, encoreActionMatcher(identifier));
}

static void encoreMenuInsertBeforeCommand(id self, SEL _cmd, NSArray * _Nullable elements, SEL _Nullable action, id _Nullable plist) {
    if (!elements.count || !action) return;
    encoreMutateMatchingElement(self, EncoreMenuMutateBefore, elements, encoreCommandMatcher(action, plist));
}

static void encoreMenuInsertAfterCommand(id self, SEL _cmd, NSArray * _Nullable elements, SEL _Nullable action, id _Nullable plist) {
    if (!elements.count || !action) return;
    encoreMutateMatchingElement(self, EncoreMenuMutateAfter, elements, encoreCommandMatcher(action, plist));
}

static void encoreMenuReplaceCommand(id self, SEL _cmd, SEL _Nullable action, id _Nullable plist, NSArray * _Nullable elements) {
    if (!action) return;
    encoreMutateMatchingElement(self, EncoreMenuMutateReplace, elements, encoreCommandMatcher(action, plist));
}

static void encoreMenuRemoveCommand(id self, SEL _cmd, SEL _Nullable action, id _Nullable plist) {
    if (!action) return;
    encoreMutateMatchingElement(self, EncoreMenuMutateRemove, nil, encoreCommandMatcher(action, plist));
}

static void encoreInstallMenuBuilderMethods26(Class _Nullable cls) {
    if (!cls) return;
    const struct { const char *name; IMP imp; const char *types; } entries[] = {
        {"insertElements:atStartOfMenuForIdentifier:", (IMP)encoreMenuInsertAtStart, "v@:@@"},
        {"insertElements:atEndOfMenuForIdentifier:", (IMP)encoreMenuInsertAtEnd, "v@:@@"},
        {"insertElements:beforeMenuForIdentifier:", (IMP)encoreMenuInsertBefore, "v@:@@"},
        {"insertElements:afterMenuForIdentifier:", (IMP)encoreMenuInsertAfter, "v@:@@"},
        {"replaceMenuForIdentifier:withElements:", (IMP)encoreMenuReplaceWithElements, "v@:@@"},
        {"insertElements:beforeActionForIdentifier:", (IMP)encoreMenuInsertBeforeAction, "v@:@@"},
        {"insertElements:afterActionForIdentifier:", (IMP)encoreMenuInsertAfterAction, "v@:@@"},
        {"replaceActionForIdentifier:withElements:", (IMP)encoreMenuReplaceAction, "v@:@@"},
        {"removeActionForIdentifier:", (IMP)encoreMenuRemoveAction, "v@:@"},
        {"insertElements:beforeCommandForAction:propertyList:", (IMP)encoreMenuInsertBeforeCommand, "v@:@:@"},
        {"insertElements:afterCommandForAction:propertyList:", (IMP)encoreMenuInsertAfterCommand, "v@:@:@"},
        {"replaceCommandForAction:propertyList:withElements:", (IMP)encoreMenuReplaceCommand, "v@::@@"},
        {"removeCommandForAction:propertyList:", (IMP)encoreMenuRemoveCommand, "v@::@"},
    };
    for (size_t i = 0; i < sizeof(entries) / sizeof(*entries); i++) {
        SEL sel = sel_registerName(entries[i].name);
        if (!class_getInstanceMethod(cls, sel)) {
            class_addMethod(cls, sel, entries[i].imp, entries[i].types);
        }
    }
}

// ---- Installation --------------------------------------------------------------------------------

static void encoreAddClassMethodIfMissing(Class _Nullable cls, const char *name, IMP imp, const char *types) {
    if (!cls) return;
    SEL sel = sel_registerName(name);
    if (!class_getClassMethod(cls, sel)) {
        class_addMethod(object_getClass(cls), sel, imp, types);
    }
}

static void encoreAddInstanceMethodIfMissing(Class _Nullable cls, const char *name, IMP imp, const char *types) {
    if (!cls) return;
    SEL sel = sel_registerName(name);
    if (!class_getInstanceMethod(cls, sel)) {
        class_addMethod(cls, sel, imp, types);
    }
}

static void encoreWrapNonNullGetter(Class _Nullable cls, const char *name, id _Nullable (^fallback)(id self)) {
    if (!cls) return;
    SEL sel = sel_registerName(name);
    Method existing = class_getInstanceMethod(cls, sel);
    IMP origImp = existing ? method_getImplementation(existing) : NULL;
    id _Nullable (^copiedFallback)(id) = [fallback copy];
    IMP replacement = imp_implementationWithBlock(^id _Nullable(id self) {
        if (origImp) {
            id result = ((id (*)(id, SEL))origImp)(self, sel);
            if (result) return result;
        }
        return copiedFallback(self);
    });
    class_replaceMethod(cls, sel, replacement, "@@:");
}

static void encoreInstallUIKitControls26Impl(void) {
    encoreAddClassMethodIfMissing(objc_getClass("UIColorEffect"), "effectWithColor:",
                                  (IMP)encoreColorEffectFactory17, "@@:@");
    // Non-null getter crash fixes that override UIKitSelectorTable.inc nil stubs.
    Class nav = objc_getClass("UINavigationController");
    if (nav) {
        class_replaceMethod(nav, sel_registerName("interactiveContentPopGestureRecognizer"),
                            (IMP)encoreInteractiveContentPopGesture, "@@:");
    }

    Class toolbarApp = objc_getClass("UIToolbarAppearance");
    if (toolbarApp) {
        class_replaceMethod(toolbarApp, sel_registerName("prominentButtonAppearance"),
                            (IMP)encoreProminentButtonAppearance, "@@:");
        class_replaceMethod(toolbarApp, sel_registerName("setProminentButtonAppearance:"),
                            (IMP)encoreSetProminentButtonAppearance, "v@:@");
    }

    Class color = objc_getClass("UIColor");
    if (color) {
        class_replaceMethod(color, sel_registerName("standardDynamicRangeColor"),
                            (IMP)encoreStandardDynamicRangeColor, "@@:");
        class_replaceMethod(color, sel_registerName("colorByApplyingContentHeadroom:"),
                            (IMP)encoreColorByApplyingHeadroom, "@@:d");
        class_replaceMethod(color, sel_registerName("linearExposure"),
                            (IMP)encoreLinearExposure, "d@:");

        encoreAddClassMethodIfMissing(color, "colorWithRed:green:blue:alpha:exposure:",
                                      (IMP)encoreColorWithExposure, "@@:ddddd");
        encoreAddClassMethodIfMissing(color, "colorWithRed:green:blue:alpha:linearExposure:",
                                      (IMP)encoreColorWithExposure, "@@:ddddd");
        encoreAddInstanceMethodIfMissing(color, "initWithRed:green:blue:alpha:exposure:",
                                         (IMP)encoreColorInitWithExposure, "@@:ddddd");
        encoreAddInstanceMethodIfMissing(color, "initWithRed:green:blue:alpha:linearExposure:",
                                         (IMP)encoreColorInitWithExposure, "@@:ddddd");
    }

    // Missing UIKit 26 class factories.
    encoreAddClassMethodIfMissing(objc_getClass("UIBarButtonItem"), "fixedSpaceItem",
                                  (IMP)encoreBarButtonFixedSpaceItem, "@@:");
    encoreAddClassMethodIfMissing(objc_getClass("UIBarButtonItemGroup"), "groupWithFixedSpace",
                                  (IMP)encoreBarButtonGroupWithFixedSpace, "@@:");

    Class symConfig = objc_getClass("UIImageSymbolConfiguration");
    encoreAddClassMethodIfMissing(symConfig, "configurationWithColorRenderingMode:",
                                  (IMP)encoreSymbolConfigUnspecified, "@@:q");
    encoreAddClassMethodIfMissing(symConfig, "configurationWithVariableValueMode:",
                                  (IMP)encoreSymbolConfigUnspecified, "@@:q");

    // Deferred menu elements & responder chain lookup.
    Class deferred = objc_getClass("UIDeferredMenuElement");
    encoreAddClassMethodIfMissing(deferred, "elementUsingFocusWithIdentifier:shouldCacheItems:",
                                  (IMP)encoreDeferredUsingFocus, "@@:@B");
    encoreAddInstanceMethodIfMissing(deferred, "identifier",
                                     (IMP)encoreDeferredIdentifier, "@@:");

    Class responder = objc_getClass("UIResponder");
    if (responder) {
        class_replaceMethod(responder, sel_registerName("providerForDeferredMenuElement:"),
                            (IMP)encoreResponderProviderForDeferred, "@@:@");
    }

    // UIMenuBuilder 26 methods on UIKit's concrete builder class.
    encoreInstallMenuBuilderMethods26(objc_getClass("_UIMenuBuilder"));
}

static void encoreInstallUIKitControls26FallbacksImpl(void) {
    // Wrap existing implementations (such as GlassChrome17's encoreContentGuide17 / encoreSpace17)
    // so dynamic geometry tracking is preserved while guaranteeing a non-null fallback even if
    // UIKitSelectors.m installed a nil stub or a scene geometry is detached.
    encoreWrapNonNullGetter(objc_getClass("UITabBarController"), "contentLayoutGuide", ^id _Nullable(id self) {
        return encoreTabContentLayoutGuideFallback(self);
    });
    encoreWrapNonNullGetter(objc_getClass("UIWindowSceneGeometry"), "coordinateSpace", ^id _Nullable(id self) {
        return encoreWindowSceneGeometryCoordinateSpaceFallback(self);
    });
}

#ifndef ENCORE_UIKIT26_SAFETY_TEST
__attribute__((constructor(200)))
static void installUIKitControls26(void) {
    if (NSProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26) return;
    encoreInstallUIKitControls26Impl();
}

__attribute__((constructor))
static void installUIKitControls26Fallbacks(void) {
    if (NSProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26) return;
    encoreInstallUIKitControls26FallbacksImpl();
}
#endif

NS_ASSUME_NONNULL_END

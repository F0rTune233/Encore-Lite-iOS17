// Controls slice: UIButton.Configuration.glass() / prominentGlass() / clearGlass() / prominentClearGlass().
//
// iOS 16's libswiftUIKit (re-exported by EncoreModern16) already owns the UIButton.Configuration struct: a
// single reference to an `ObjCImplWrapper<UIButtonConfiguration, _>` object, with the UIButtonConfiguration at
// offset 16. UIButton.Configuration is nested in an extension of an ObjC class, so it cannot be declared in the
// stub module (@_originallyDefinedIn is top-level only), and declaring a second copy in the seam would split the
// type's identity. These four iOS 26 factories are therefore written against the Swift calling convention
// directly: they call the overlay's own plain()/gray()/filled()/tinted() (found by symbol name) to obtain a
// genuine overlay value and then make it capsule shaped, which is what glass controls look like.
//
//   glass() -> gray()   prominentGlass() -> filled()   clearGlass() -> plain()   prominentClearGlass() -> tinted()
//
// Result convention: UIButton.Configuration is a non-frozen struct, so Swift returns it through the indirect
// result register (x8, swift_indirect_result); the static methods take no other argument (thin metatype).
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import <objc/runtime.h>

#if ENCORE_SYSTEM >= 17 && defined(ENCORE_IOS26)
extern UIVisualEffect *encoreGlassBlur(BOOL clear);

static UIButtonConfiguration *decorateGlass(UIButtonConfiguration *config, BOOL clear, BOOL prominent) {
    config.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    UIBackgroundConfiguration *background = config.background;
    background.visualEffect = encoreGlassBlur(clear);
    if (!prominent) background.backgroundColor = UIColor.clearColor;
    background.strokeWidth = 1;
    background.strokeColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
        BOOL dark = traits.userInterfaceStyle == UIUserInterfaceStyleDark;
        BOOL high = traits.accessibilityContrast == UIAccessibilityContrastHigh;
        return [(dark || prominent ? UIColor.whiteColor : UIColor.blackColor)
                colorWithAlphaComponent:high ? 0.65 : (dark || prominent ? 0.38 : 0.18)];
    }];
    config.background = background;
    return config;
}

// ObjC clients message the metaclass directly, bypassing the Swift factories.
static id encoreGlassButtonFactory(Class cls, SEL selector) {
    BOOL clear = selector == sel_registerName("clearGlassButtonConfiguration") ||
                 selector == sel_registerName("prominentClearGlassButtonConfiguration");
    BOOL prominent = selector == sel_registerName("prominentGlassButtonConfiguration") ||
                     selector == sel_registerName("prominentClearGlassButtonConfiguration");
    UIButtonConfiguration *config = prominent
        ? (clear ? [cls tintedButtonConfiguration] : [cls filledButtonConfiguration])
        : (clear ? [cls plainButtonConfiguration] : [cls grayButtonConfiguration]);
    return decorateGlass(config, clear, prominent);
}

__attribute__((constructor))
static void installGlassButtonFactories(void) {
    Class meta = object_getClass(UIButtonConfiguration.class);
    const char *names[] = {"glassButtonConfiguration", "clearGlassButtonConfiguration",
                           "prominentGlassButtonConfiguration", "prominentClearGlassButtonConfiguration"};
    for (unsigned i = 0; i < sizeof(names) / sizeof(*names); i++) {
        SEL selector = sel_registerName(names[i]);
        if (!class_getInstanceMethod(meta, selector))
            class_addMethod(meta, selector, (IMP)encoreGlassButtonFactory, "@@:");
    }
}
#endif

typedef void (*EncoreConfigurationFactory)(void *__attribute__((swift_indirect_result)) result) __attribute__((swiftcall));

static void encoreCapsuleConfiguration(void *result, const char *overlaySymbol, BOOL clear, BOOL prominent) {
    EncoreConfigurationFactory factory = (EncoreConfigurationFactory)dlsym(RTLD_DEFAULT, overlaySymbol);
    if (!factory) {
        // The overlay is always present next to UIKit on iOS 16; without it there is nothing sensible to return.
        *(void **)result = NULL;
        return;
    }
    factory(result);
    // Field `impl` of the wrapper object (16-byte Swift object header, then the UIButtonConfiguration).
    void *wrapper = *(void **)result;
    if (!wrapper) return;
    id impl = (__bridge id)*(void **)((char *)wrapper + 16);
    if (![impl isKindOfClass:[UIButtonConfiguration class]]) return;
    UIButtonConfiguration *config = impl;
#if ENCORE_SYSTEM >= 17 && defined(ENCORE_IOS26)
    decorateGlass(config, clear, prominent);
#else
    config.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
#endif
}

#define ENCORE_GLASS_FACTORY(function, mangledName, overlaySymbol, clear, prominent)                            \
    __attribute__((swiftcall, visibility("default"), used))                                                     \
    void function(void *__attribute__((swift_indirect_result)) result) __asm__("_" mangledName);                \
    __attribute__((swiftcall))                                                                                  \
    void function(void *__attribute__((swift_indirect_result)) result) {                                         \
        encoreCapsuleConfiguration(result, overlaySymbol, clear, prominent);                                      \
    }

// Sym: Swift names of the iOS 27 factories; second string: the iOS 16 overlay factory they are built on.
ENCORE_GLASS_FACTORY(encoreConfigurationGlass, "$sSo8UIButtonC5UIKitE13ConfigurationV5glassAEyFZ",
                     "$sSo8UIButtonC5UIKitE13ConfigurationV4grayAEyFZ", NO, NO)
ENCORE_GLASS_FACTORY(encoreConfigurationProminentGlass, "$sSo8UIButtonC5UIKitE13ConfigurationV14prominentGlassAEyFZ",
                     "$sSo8UIButtonC5UIKitE13ConfigurationV6filledAEyFZ", NO, YES)
ENCORE_GLASS_FACTORY(encoreConfigurationClearGlass, "$sSo8UIButtonC5UIKitE13ConfigurationV10clearGlassAEyFZ",
                     "$sSo8UIButtonC5UIKitE13ConfigurationV5plainAEyFZ", YES, NO)
ENCORE_GLASS_FACTORY(encoreConfigurationProminentClearGlass, "$sSo8UIButtonC5UIKitE13ConfigurationV19prominentClearGlassAEyFZ",
                     "$sSo8UIButtonC5UIKitE13ConfigurationV6tintedAEyFZ", YES, YES)

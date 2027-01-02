// Framework symbols iOS 26 added that patched apps import directly. The patcher would otherwise
// leave these weak, and a missing data constant or C function is a NULL read or call, not a value
// the app can test for.
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#import <QuartzCore/CAMetalLayer.h>
#import <objc/runtime.h>
#include <stdint.h>

// WebKit's Source/WebKit/UIProcess/API/Cocoa/WKWebsiteDataRecord.mm defines this exact string.
// iOS 17's WebKit does not know the type, so data-store queries match no records and removal is
// a no-op: the right degradation for Screen Time data that this system does not keep there.
extern NSString *const c_WKWebsiteDataTypeScreenTime __asm__("_WKWebsiteDataTypeScreenTime");
__attribute__((visibility("default"))) NSString *const c_WKWebsiteDataTypeScreenTime = @"WKWebsiteDataTypeScreenTime";

// libSystem's os/security_config.h (iOS 26) returns the current process's bitmask of
// OS_SECURITY_CONFIG_HARDENED_HEAP (1), _TPRO (2) and _MTE (4). Processes on iOS 17 do not have
// those security configurations, so "none" is the truthful answer and callers get a value rather
// than a call through NULL. (There is no getter for the other process on iOS 17 either.)
uint64_t os_security_config_get(void);
__attribute__((visibility("default"))) uint64_t os_security_config_get(void) { return 0; }

// Exported string constants absent from iOS 17.0.
#define ENCORE_STR_CONST(name, value) \
    extern NSString *const c_##name __asm__("_" #name); \
    __attribute__((visibility("default"))) NSString *const c_##name = value

// QuartzCore constants from the upstream 0.6.x System26 backport. Clients
// pass these strings to CALayer even when the device only displays SDR.
ENCORE_STR_CONST(CADynamicRangeAutomatic, @"automatic");
ENCORE_STR_CONST(CADynamicRangeStandard, @"standard");
ENCORE_STR_CONST(CADynamicRangeConstrainedHigh, @"constrainedHigh");
ENCORE_STR_CONST(CADynamicRangeHigh, @"high");

// UIKit 26.0 string constants
ENCORE_STR_CONST(UIActionNewFromPasteboard, @"com.apple.action.newFromPasteboard");
ENCORE_STR_CONST(UIMenuFindPanel, @"com.apple.menu.find-panel");
ENCORE_STR_CONST(UIMenuNewItem, @"com.apple.menu.new-item");
ENCORE_STR_CONST(UIDocumentDidMoveToWritableLocationNotification, @"UIDocumentDidMoveToWritableLocationNotification");
ENCORE_STR_CONST(UIDocumentDidMoveToWritableLocationOldURLKey, @"UIDocumentDidMoveToWritableLocationOldURLKey");
ENCORE_STR_CONST(UIWindowSceneSessionRoleAssistiveAccessApplication, @"UIWindowSceneSessionRoleAssistiveAccessApplication");

// Foundation 26.0 URL ubiquitous sync keys
ENCORE_STR_CONST(NSURLUbiquitousItemIsSyncPausedKey, @"NSURLUbiquitousItemIsSyncPausedKey");
ENCORE_STR_CONST(NSURLUbiquitousItemSupportedSyncControlsKey, @"NSURLUbiquitousItemSupportedSyncControlsKey");

// Foundation 26.0 calendar identifiers (standard ICU calendar IDs)
ENCORE_STR_CONST(NSCalendarIdentifierBangla, @"bangla");
ENCORE_STR_CONST(NSCalendarIdentifierDangi, @"dangi");
ENCORE_STR_CONST(NSCalendarIdentifierGujarati, @"gujarati");
ENCORE_STR_CONST(NSCalendarIdentifierKannada, @"kannada");
ENCORE_STR_CONST(NSCalendarIdentifierMalayalam, @"malayalam");
ENCORE_STR_CONST(NSCalendarIdentifierMarathi, @"marathi");
ENCORE_STR_CONST(NSCalendarIdentifierOdia, @"odia");
ENCORE_STR_CONST(NSCalendarIdentifierTamil, @"tamil");
ENCORE_STR_CONST(NSCalendarIdentifierTelugu, @"telugu");
ENCORE_STR_CONST(NSCalendarIdentifierVietnamese, @"vietnamese");
ENCORE_STR_CONST(NSCalendarIdentifierVikram, @"vikram");

#undef ENCORE_STR_CONST

// StoreKit 26.5 resilient enum case tag for Product.PurchaseError.paymentMethodBindingConfigurationRequired.
// iOS 17.0 defines 8 no-payload cases (tags 0..7), so tag 8 never false-matches any native error.
extern const uint32_t c_SKPurchaseErrorPaymentMethodBinding
    __asm__("_$s8StoreKit7ProductV13PurchaseErrorO41paymentMethodBindingConfigurationRequiredyA2EmFWC");
__attribute__((visibility("default"), used))
const uint32_t c_SKPurchaseErrorPaymentMethodBinding = 8;

// StoreKit 18.4 resilient enum case tag for StoreKitError.unsupported.
// iOS 17.0 defines 2 payload cases + 4 no-payload cases (tags 0..5), so tag 6 never false-matches native cases.
extern const uint32_t c_SKStoreKitErrorUnsupported
    __asm__("_$s8StoreKit0aB5ErrorO11unsupportedyA2CmFWC");
__attribute__((visibility("default"), used))
const uint32_t c_SKStoreKitErrorUnsupported = 6;

// Accessibility / UIKit 18 Assistive Access query.
BOOL AXAssistiveAccessEnabled(void);
__attribute__((visibility("default"))) BOOL AXAssistiveAccessEnabled(void) { return NO; }

// MARK: - QuartzCore CALayer iOS 26 properties

static char encoreLayerPreference;
static char encoreLayerHeadroom;

static NSString *encoreReadLayerRange(CALayer *layer, SEL selector) {
    (void)selector;
    NSString *value = objc_getAssociatedObject(layer, &encoreLayerPreference);
    if (value) return value;
    if ([layer isKindOfClass:CAMetalLayer.class] && ((CAMetalLayer *)layer).wantsExtendedDynamicRangeContent)
        return c_CADynamicRangeHigh;
    return c_CADynamicRangeAutomatic;
}

static void encoreWriteLayerRange(CALayer *layer, SEL selector, NSString *value) {
    (void)selector;
    // Only Metal layers expose an EDR switch on this target. Automatic
    // restores the application's initial choice. There is no separate
    // constrained-high setting on 17.0.
    static char originalEDR;
    if ([layer isKindOfClass:CAMetalLayer.class]) {
        CAMetalLayer *metal = (CAMetalLayer *)layer;
        NSNumber *original = objc_getAssociatedObject(metal, &originalEDR);
        if (!value || [value isEqual:c_CADynamicRangeAutomatic]) {
            if (original) metal.wantsExtendedDynamicRangeContent = original.boolValue;
            objc_setAssociatedObject(metal, &originalEDR, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        } else {
            if (!original) objc_setAssociatedObject(metal, &originalEDR,
                @(metal.wantsExtendedDynamicRangeContent), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            metal.wantsExtendedDynamicRangeContent = [value isEqual:c_CADynamicRangeHigh] ||
                                                     [value isEqual:c_CADynamicRangeConstrainedHigh];
        }
    }
    objc_setAssociatedObject(layer, &encoreLayerPreference, value, OBJC_ASSOCIATION_COPY_NONATOMIC);
}

static CGFloat encoreReadLayerHeadroom(CALayer *layer, SEL selector) {
    (void)selector;
    NSNumber *stored = objc_getAssociatedObject(layer, &encoreLayerHeadroom);
    return stored ? (CGFloat)stored.doubleValue : (CGFloat)0.0;
}

static void encoreWriteLayerHeadroom(CALayer *layer, SEL selector, CGFloat headroom) {
    (void)selector;
    objc_setAssociatedObject(layer, &encoreLayerHeadroom, @(headroom), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// MARK: - Foundation 26.0–26.4 ObjC selectors

static char encoreUltraConstrainedRequestKey;
static char encoreUltraConstrainedConfigKey;
static char encoreEarlyDataConfigKey;
static char encoreRepeatedDayKey;

static BOOL encoreIsIOSAppOnVision(id self, SEL _cmd) {
    (void)self; (void)_cmd;
    return NO;
}

static BOOL encoreRequestAllowsUltraConstrained(id self, SEL _cmd) {
    (void)_cmd;
    NSNumber *stored = objc_getAssociatedObject(self, &encoreUltraConstrainedRequestKey);
    return stored ? stored.boolValue : YES;
}

static void encoreRequestSetAllowsUltraConstrained(id self, SEL _cmd, BOOL value) {
    (void)_cmd;
    objc_setAssociatedObject(self, &encoreUltraConstrainedRequestKey, @(value), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static BOOL encoreConfigAllowsUltraConstrained(id self, SEL _cmd) {
    (void)_cmd;
    NSNumber *stored = objc_getAssociatedObject(self, &encoreUltraConstrainedConfigKey);
    return stored ? stored.boolValue : YES;
}

static void encoreConfigSetAllowsUltraConstrained(id self, SEL _cmd, BOOL value) {
    (void)_cmd;
    objc_setAssociatedObject(self, &encoreUltraConstrainedConfigKey, @(value), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static BOOL encoreConfigEnablesEarlyData(id self, SEL _cmd) {
    (void)_cmd;
    NSNumber *stored = objc_getAssociatedObject(self, &encoreEarlyDataConfigKey);
    return stored ? stored.boolValue : NO;
}

static void encoreConfigSetEnablesEarlyData(id self, SEL _cmd, BOOL value) {
    (void)_cmd;
    objc_setAssociatedObject(self, &encoreEarlyDataConfigKey, @(value), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static BOOL encoreDateComponentsIsRepeatedDay(id self, SEL _cmd) {
    (void)_cmd;
    NSNumber *stored = objc_getAssociatedObject(self, &encoreRepeatedDayKey);
    return stored ? stored.boolValue : NO;
}

static void encoreDateComponentsSetRepeatedDay(id self, SEL _cmd, BOOL value) {
    (void)_cmd;
    objc_setAssociatedObject(self, &encoreRepeatedDayKey, @(value), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static NSError *encoreUbiquitousSyncUnsupportedError(void) {
    return [NSError errorWithDomain:NSCocoaErrorDomain
                               code:NSFeatureUnsupportedError
                           userInfo:@{NSLocalizedDescriptionKey: @"Ubiquitous item sync controls require iOS 26"}];
}

static void encorePauseSync(id self, SEL _cmd, NSURL *url, void (^completionHandler)(NSError * _Nullable)) {
    (void)self; (void)_cmd; (void)url;
    if (completionHandler) completionHandler(encoreUbiquitousSyncUnsupportedError());
}

static void encoreResumeSync(id self, SEL _cmd, NSURL *url, NSInteger behavior,
                             void (^completionHandler)(NSError * _Nullable)) {
    (void)self; (void)_cmd; (void)url; (void)behavior;
    if (completionHandler) completionHandler(encoreUbiquitousSyncUnsupportedError());
}

static void encoreFetchLatestRemoteVersion(id self, SEL _cmd, NSURL *url,
                                           void (^completionHandler)(id _Nullable, NSError * _Nullable)) {
    (void)self; (void)_cmd; (void)url;
    if (completionHandler) completionHandler(nil, encoreUbiquitousSyncUnsupportedError());
}

static void encoreUploadLocalVersion(id self, SEL _cmd, NSURL *url, NSInteger policy,
                                     void (^completionHandler)(id _Nullable, NSError * _Nullable)) {
    (void)self; (void)_cmd; (void)url; (void)policy;
    if (completionHandler) completionHandler(nil, encoreUbiquitousSyncUnsupportedError());
}

__attribute__((constructor))
static void encoreInstallFrameworkSelectors26(void) {
    @autoreleasepool {
        // QuartzCore CALayer
        Class layerCls = CALayer.class;
        SEL rangeGet = sel_registerName("preferredDynamicRange");
        SEL rangeSet = sel_registerName("setPreferredDynamicRange:");
        if (!class_getInstanceMethod(layerCls, rangeGet) && !class_getInstanceMethod(layerCls, rangeSet)) {
            class_addMethod(layerCls, rangeGet, (IMP)encoreReadLayerRange, "@@:");
            class_addMethod(layerCls, rangeSet, (IMP)encoreWriteLayerRange, "v@:@");
        }
        SEL headroomGet = sel_registerName("contentsHeadroom");
        SEL headroomSet = sel_registerName("setContentsHeadroom:");
        if (!class_getInstanceMethod(layerCls, headroomGet) && !class_getInstanceMethod(layerCls, headroomSet)) {
#if CGFLOAT_IS_DOUBLE
            class_addMethod(layerCls, headroomGet, (IMP)encoreReadLayerHeadroom, "d@:");
            class_addMethod(layerCls, headroomSet, (IMP)encoreWriteLayerHeadroom, "v@:d");
#else
            class_addMethod(layerCls, headroomGet, (IMP)encoreReadLayerHeadroom, "f@:");
            class_addMethod(layerCls, headroomSet, (IMP)encoreWriteLayerHeadroom, "v@:f");
#endif
        }

        // Foundation 26.0–26.4 selectors (class_addMethod leaves native OS implementations intact)
        class_addMethod(NSProcessInfo.class, sel_registerName("isiOSAppOnVision"),
                        (IMP)encoreIsIOSAppOnVision, "B@:");

        class_addMethod(NSURLRequest.class, sel_registerName("allowsUltraConstrainedNetworkAccess"),
                        (IMP)encoreRequestAllowsUltraConstrained, "B@:");
        class_addMethod(NSMutableURLRequest.class, sel_registerName("setAllowsUltraConstrainedNetworkAccess:"),
                        (IMP)encoreRequestSetAllowsUltraConstrained, "v@:B");

        class_addMethod(NSURLSessionConfiguration.class, sel_registerName("allowsUltraConstrainedNetworkAccess"),
                        (IMP)encoreConfigAllowsUltraConstrained, "B@:");
        class_addMethod(NSURLSessionConfiguration.class, sel_registerName("setAllowsUltraConstrainedNetworkAccess:"),
                        (IMP)encoreConfigSetAllowsUltraConstrained, "v@:B");
        class_addMethod(NSURLSessionConfiguration.class, sel_registerName("enablesEarlyData"),
                        (IMP)encoreConfigEnablesEarlyData, "B@:");
        class_addMethod(NSURLSessionConfiguration.class, sel_registerName("setEnablesEarlyData:"),
                        (IMP)encoreConfigSetEnablesEarlyData, "v@:B");

        class_addMethod(NSDateComponents.class, sel_registerName("isRepeatedDay"),
                        (IMP)encoreDateComponentsIsRepeatedDay, "B@:");
        class_addMethod(NSDateComponents.class, sel_registerName("setRepeatedDay:"),
                        (IMP)encoreDateComponentsSetRepeatedDay, "v@:B");

        class_addMethod(NSFileManager.class,
                        sel_registerName("pauseSyncForUbiquitousItemAtURL:completionHandler:"),
                        (IMP)encorePauseSync, "v@:@@?");
        class_addMethod(NSFileManager.class,
                        sel_registerName("resumeSyncForUbiquitousItemAtURL:withBehavior:completionHandler:"),
                        (IMP)encoreResumeSync, "v@:@q@?");
        class_addMethod(NSFileManager.class,
                        sel_registerName("fetchLatestRemoteVersionOfItemAtURL:completionHandler:"),
                        (IMP)encoreFetchLatestRemoteVersion, "v@:@@?");
        class_addMethod(NSFileManager.class,
                        sel_registerName("uploadLocalVersionOfUbiquitousItemAtURL:withConflictResolutionPolicy:completionHandler:"),
                        (IMP)encoreUploadLocalVersion, "v@:@q@?");
    }
}

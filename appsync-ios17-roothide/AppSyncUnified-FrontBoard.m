// AppSync Unified FrontBoard trust hook for iOS 17.0 (Dopamine-RootHide, arm64/arm64e)
// Based on Karen/akemin-dayo's AppSync Unified (GPL-3.0).
// Uses pure Objective-C runtime method swizzling (zero Substrate/Logos link dependency).
// Create /private/var/tmp/appsync.off to temporarily disable hooking without uninstalling.
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <objc/runtime.h>
#include <os/log.h>
#include <unistd.h>

static BOOL appsyncDisabled(void) {
    return access("/private/var/tmp/appsync.off", F_OK) == 0;
}

__attribute__((constructor))
static void appsync_frontboard_init(void) {
    @autoreleasepool {
        if (appsyncDisabled()) return;
        dlopen("/System/Library/PrivateFrameworks/FrontBoardServices.framework/FrontBoardServices", RTLD_LAZY);
        Class cls = objc_getClass("FBSSignatureValidationService");
        if (!cls) return;
        SEL sel = sel_registerName("trustStateForApplication:");
        Method m = class_getInstanceMethod(cls, sel);
        if (!m) return;
        __block IMP orig = NULL;
        orig = method_setImplementation(m, imp_implementationWithBlock(^NSUInteger(id self, id app) {
            if (appsyncDisabled() && orig) {
                return ((NSUInteger (*)(id, SEL, id))orig)(self, sel, app);
            }
            // 8 == FBSApplicationTrustStateTrusted (iOS 14–18+)
            return 8;
        }));
        os_log(OS_LOG_DEFAULT, "AppSyncUnified-FrontBoard: hooked -[FBSSignatureValidationService trustStateForApplication:]");
    }
}

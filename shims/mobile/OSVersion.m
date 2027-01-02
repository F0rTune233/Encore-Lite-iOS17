// Rewritten apps that require a newer iOS often gate their UI on the OS
// version they read at runtime ("Update iOS to use ..."), sometimes requiring
// the latest point release of their minimum major version. When the app's
// MinimumOSVersion is above this device's version, answer the version queries
// made from the app's own code with the latest real release of that major line
// (17.7, 18.7, 26.7, 27.2); other majors keep <major>.9.9. A fictitious 18.9.9
// was treated as an unknown OS by server-driven onboarding: Google's TOS/OOBE
// update gate then kept asking for it on every launch. Runtime checks for
// features of later majors (e.g. iOS 26 APIs) still fail, as they would on a
// real device at that major. Calls from system frameworks still see the real
// version. Compiler availability checks (#available) must stay truthful: some
// apps' statically linked checks read sysctl kern.osproductversion, so that and
// uname() are deliberately left alone.
//
// Troubleshooting override: /private/var/tmp/encore-osversion-<bundle id>
// or Documents/encore-osversion.txt in the app, containing a version such as 18.0.
// Native queries and WKWebView User-Agent iOS tokens follow the reported version.
#import <Foundation/Foundation.h>
#include "../common/RequiredVersion.h"

static BOOL versionAtLeast(NSOperatingSystemVersion current, NSOperatingSystemVersion required) {
    if (current.majorVersion != required.majorVersion) return current.majorVersion > required.majorVersion;
    if (current.minorVersion != required.minorVersion) return current.minorVersion > required.minorVersion;
    return current.patchVersion >= required.patchVersion;
}

static NSOperatingSystemVersion parseVersion(NSString *text) {
    NSArray<NSString *> *parts = [text componentsSeparatedByString:@"."];
    return (NSOperatingSystemVersion){
        parts.count > 0 ? parts[0].integerValue : 0,
        parts.count > 1 ? parts[1].integerValue : 0,
        parts.count > 2 ? parts[2].integerValue : 0
    };
}

// The latest real release of a major line, for servers and apps that compare against one.
static NSString *latestVersion(NSInteger major) {
    if (major == 17) return @"17.7";
    if (major == 18) return @"18.7";
    if (major == 26) return @"26.7";
    if (major == 27) return @"27.2";
    return [NSString stringWithFormat:@"%ld.9.9", (long)major];
}

static NSString *formatVersion(NSOperatingSystemVersion v) {
    return v.patchVersion
        ? [NSString stringWithFormat:@"%ld.%ld.%ld", (long)v.majorVersion, (long)v.minorVersion, (long)v.patchVersion]
        : [NSString stringWithFormat:@"%ld.%ld", (long)v.majorVersion, (long)v.minorVersion];
}

static BOOL selectReportedVersion(NSOperatingSystemVersion host,
                                  NSString *minimum,
                                  NSString *override,
                                  NSOperatingSystemVersion *outTarget) {
    if (!minimum.length && !override.length) return NO;
    NSOperatingSystemVersion minimumVer = minimum.length ? parseVersion(minimum) : (NSOperatingSystemVersion){0, 0, 0};
    NSOperatingSystemVersion target = (NSOperatingSystemVersion){0, 0, 0};
    if (override.length) {
        target = parseVersion(override);
    } else if (minimumVer.majorVersion > 0) {
        target = parseVersion(latestVersion(minimumVer.majorVersion));
        if (!versionAtLeast(target, minimumVer)) target = minimumVer;
    }
    if (target.majorVersion <= 0) return NO;
    if (!override.length && versionAtLeast(host, minimumVer)) return NO;
    if (versionAtLeast(host, target)) return NO;
    if (outTarget) *outTarget = target;
    return YES;
}

// WebKit constructs WKWebView's default User-Agent inside WebKit.framework using the real
// host OS version ("CPU iPhone OS 17_0 like Mac OS X"), so web views that parse
// navigator.userAgent (such as Notion's Classic WebView Editor) still see the old OS and
// show unsupported-OS banners. Bump any older iOS version token before " like Mac OS X"
// to match the reported version, leaving desktop/custom non-iOS UAs untouched.
static NSString *rewriteUserAgent(NSString *ua, NSOperatingSystemVersion target) {
    if (![ua isKindOfClass:NSString.class] || !ua.length || target.majorVersion <= 0) return ua;
    NSRange like = [ua rangeOfString:@" like Mac OS X"];
    if (like.location == NSNotFound || like.location < 4) return ua;
    NSUInteger start = like.location;
    while (start > 0) {
        unichar c = [ua characterAtIndex:start - 1];
        if ((c >= '0' && c <= '9') || c == '_') start--;
        else break;
    }
    if (start == like.location || start < 3) return ua;
    if (![[ua substringWithRange:NSMakeRange(start - 3, 3)] isEqualToString:@"OS "]) return ua;
    NSString *ver = [ua substringWithRange:NSMakeRange(start, like.location - start)];
    NSOperatingSystemVersion uaVer = parseVersion([ver stringByReplacingOccurrencesOfString:@"_" withString:@"."]);
    if (uaVer.majorVersion <= 0 || versionAtLeast(uaVer, target)) return ua;
    NSString *replacement = [formatVersion(target) stringByReplacingOccurrencesOfString:@"." withString:@"_"];
    return [ua stringByReplacingCharactersInRange:NSMakeRange(start, like.location - start) withString:replacement];
}

#ifndef ENCORE_TEST_OSVERSION
#import <UIKit/UIKit.h>
#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <objc/message.h>
#include <objc/runtime.h>
#include <string.h>
#include "CompatLibrary.h"

static NSOperatingSystemVersion reported;
static NSString *reportedString;

static BOOL calledFromApp(const void *address) {
    Dl_info info;
    if (!dladdr(address, &info) || !info.dli_fname) return NO;
    return strstr(info.dli_fname, "/containers/Bundle/Application/") != NULL && !encoreIsEmbedded(info.dli_fname);
}

static IMP originalVersion, originalVersionString, originalAtLeast, originalSystemVersion;

static NSOperatingSystemVersion appVersion(id self, SEL _cmd) {
    if (calledFromApp(__builtin_return_address(0))) return reported;
    return ((NSOperatingSystemVersion (*)(id, SEL))originalVersion)(self, _cmd);
}

static NSString *appVersionString(id self, SEL _cmd) {
    NSString *real = ((NSString * (*)(id, SEL))originalVersionString)(self, _cmd);
    if (!calledFromApp(__builtin_return_address(0))) return real;
    NSRange build = [real rangeOfString:@" (Build"];
    NSString *suffix = build.location == NSNotFound ? @"" : [real substringFromIndex:build.location];
    return [NSString stringWithFormat:@"Version %@%@", reportedString, suffix];
}

static BOOL appAtLeast(id self, SEL _cmd, NSOperatingSystemVersion v) {
    if (!calledFromApp(__builtin_return_address(0)))
        return ((BOOL (*)(id, SEL, NSOperatingSystemVersion))originalAtLeast)(self, _cmd, v);
    return versionAtLeast(reported, v);
}

static NSString *appSystemVersion(id self, SEL _cmd) {
    if (calledFromApp(__builtin_return_address(0))) return reportedString;
    return ((NSString * (*)(id, SEL))originalSystemVersion)(self, _cmd);
}

static IMP replace(Class cls, SEL sel, IMP imp) {
    Method m = class_getInstanceMethod(cls, sel);
    return m ? method_setImplementation(m, imp) : NULL;
}

static IMP originalWKInit, originalWKSetCustomUA, originalWKCustomUA;
static BOOL wkHooked;
static char autoUAKey;

static void applyRewrittenDefaultUA(id webView) {
    if (!originalWKSetCustomUA) return;
    SEL uaSel = sel_registerName("_userAgent");
    if (![webView respondsToSelector:uaSel]) return;
    NSString *base = ((id (*)(id, SEL))objc_msgSend)(webView, uaSel);
    NSString *fixed = rewriteUserAgent(base, reported);
    if (fixed && ![fixed isEqualToString:base]) {
        ((void (*)(id, SEL, id))originalWKSetCustomUA)(webView, sel_registerName("setCustomUserAgent:"), fixed);
        objc_setAssociatedObject(webView, &autoUAKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

// Keep raw void* for initWithFrame:configuration: so ARC does not alter the +1/ns_consumes_self retain balance.
static void *wkInitWithFrame(void *selfPtr, SEL _cmd, CGRect frame, void *configuration) {
    void *obj = ((void *(*)(void *, SEL, CGRect, void *))originalWKInit)(selfPtr, _cmd, frame, configuration);
    if (!obj) return NULL;
    @autoreleasepool {
        id selfObj = (__bridge id)obj;
        NSString *cur = originalWKCustomUA ? ((id (*)(id, SEL))originalWKCustomUA)(selfObj, sel_registerName("customUserAgent")) : nil;
        if (!cur.length) applyRewrittenDefaultUA(selfObj);
    }
    return obj;
}

static NSString *wkCustomUserAgent(id self, SEL _cmd) {
    if (objc_getAssociatedObject(self, &autoUAKey)) return nil;
    return ((NSString *(*)(id, SEL))originalWKCustomUA)(self, _cmd);
}

static void wkSetCustomUserAgent(id self, SEL _cmd, NSString *ua) {
    if (ua.length) {
        objc_setAssociatedObject(self, &autoUAKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        ((void (*)(id, SEL, id))originalWKSetCustomUA)(self, _cmd, rewriteUserAgent(ua, reported));
        return;
    }
    objc_setAssociatedObject(self, &autoUAKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    ((void (*)(id, SEL, id))originalWKSetCustomUA)(self, _cmd, ua);
    applyRewrittenDefaultUA(self);
}

static void installWKWebViewHooks(void) {
    if (wkHooked) return;
    Class wk = objc_getClass("WKWebView");
    if (!wk) return;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        originalWKCustomUA = replace(wk, sel_registerName("customUserAgent"), (IMP)wkCustomUserAgent);
        originalWKSetCustomUA = replace(wk, sel_registerName("setCustomUserAgent:"), (IMP)wkSetCustomUserAgent);
        originalWKInit = replace(wk, sel_registerName("initWithFrame:configuration:"), (IMP)wkInitWithFrame);
        wkHooked = YES;
    });
}

static void onImageAdded(const struct mach_header *mh, intptr_t vmaddr_slide) {
    (void)mh; (void)vmaddr_slide;
    if (!wkHooked) installWKWebViewHooks();
}

static NSString *readOverrideVersion(NSString *bundleID) {
    NSString *home = NSHomeDirectory();
    NSArray<NSString *> *paths = @[
        [home stringByAppendingPathComponent:@"Documents/encore-osversion.txt"],
        [@"/private/var/tmp/encore-osversion-" stringByAppendingString:bundleID ?: @""],
    ];
    for (NSString *path in paths) {
        NSString *text = [[NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL]
                          stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (text.length) return text;
    }
    return nil;
}

__attribute__((constructor))
static void installReportedVersion(void) {
    NSString *bundleID = NSBundle.mainBundle.bundleIdentifier;
    NSString *minimum = encoreRequiredVersion(NSBundle.mainBundle.infoDictionary);
    NSString *override = readOverrideVersion(bundleID);
    NSProcessInfo *process = NSProcessInfo.processInfo;
    NSOperatingSystemVersion target = {0, 0, 0};
    if (selectReportedVersion(process.operatingSystemVersion, minimum, override, &target) &&
        ![process isOperatingSystemAtLeastVersion:target]) {
        reported = target;
        reportedString = formatVersion(target);
        Class processClass = NSProcessInfo.class;
        originalVersion = replace(processClass, @selector(operatingSystemVersion), (IMP)appVersion);
        originalVersionString = replace(processClass, @selector(operatingSystemVersionString), (IMP)appVersionString);
        originalAtLeast = replace(processClass, @selector(isOperatingSystemAtLeastVersion:), (IMP)appAtLeast);
        originalSystemVersion = replace(UIDevice.class, @selector(systemVersion), (IMP)appSystemVersion);
        installWKWebViewHooks();
        if (!wkHooked) _dyld_register_func_for_add_image(onImageAdded);
    }
}
#endif

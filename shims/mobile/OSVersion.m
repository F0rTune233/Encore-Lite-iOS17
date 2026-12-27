// Rewritten apps that require a newer iOS often gate their UI on the OS
// version they read at runtime ("Update iOS to use ..."), sometimes requiring
// the latest point release of their minimum major version. When the app's
// MinimumOSVersion is above this device's version, answer the version queries
// made from the app's own code with the newest release of that major line,
// <major>.9.9. Runtime checks for features of later majors (e.g. iOS 26 APIs)
// still fail, as they would on a real device at that major. Calls from system
// frameworks still see the real version. Compiler availability checks
// (#available) must stay truthful: some apps' statically linked checks read
// sysctl kern.osproductversion, so that and uname() are deliberately left alone.
//
// Troubleshooting override: /private/var/tmp/encore-osversion-<bundle id>
// containing a version such as 18.0.
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#include <dlfcn.h>
#include <objc/message.h>
#include <objc/runtime.h>
#include <string.h>
#include "CompatLibrary.h"
#include "../common/RequiredVersion.h"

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
    if (reported.majorVersion != v.majorVersion) return reported.majorVersion > v.majorVersion;
    if (reported.minorVersion != v.minorVersion) return reported.minorVersion > v.minorVersion;
    return reported.patchVersion >= v.patchVersion;
}

static NSString *appSystemVersion(id self, SEL _cmd) {
    if (calledFromApp(__builtin_return_address(0))) return reportedString;
    return ((NSString * (*)(id, SEL))originalSystemVersion)(self, _cmd);
}

static IMP replace(Class cls, SEL sel, IMP imp) {
    Method m = class_getInstanceMethod(cls, sel);
    return m ? method_setImplementation(m, imp) : NULL;
}

static NSString *webUAUnderscore, *webUADot, *webUADefault;
static IMP origWebInit, origWebInitCoder, origWebSetUA;

static NSString *rewriteWebUA(NSString *ua, NSString *appName) {
    if (!ua.length) {
        return appName.length ? [webUADefault stringByAppendingFormat:@" %@", appName] : webUADefault;
    }
    static NSRegularExpression *osRe, *verRe;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        osRe = [NSRegularExpression regularExpressionWithPattern:@"OS [0-9]+_[0-9]+(?:_[0-9]+)?" options:0 error:nil];
        verRe = [NSRegularExpression regularExpressionWithPattern:@"Version/[0-9]+(?:\\.[0-9]+)+" options:0 error:nil];
    });
    NSMutableString *out = [ua mutableCopy];
    if (osRe) [osRe replaceMatchesInString:out options:0 range:NSMakeRange(0, out.length) withTemplate:[@"OS " stringByAppendingString:webUAUnderscore]];
    if (verRe) [verRe replaceMatchesInString:out options:0 range:NSMakeRange(0, out.length) withTemplate:[@"Version/" stringByAppendingString:webUADot]];
    return out;
}

static void applyWebUA(id self, id config) {
    if (!self || !origWebSetUA) return;
    SEL appSel = sel_registerName("applicationNameForUserAgent");
    NSString *appName = [config respondsToSelector:appSel] ? ((NSString *(*)(id, SEL))objc_msgSend)(config, appSel) : nil;
    SEL uaSel = sel_registerName("customUserAgent");
    NSString *existing = [self respondsToSelector:uaSel] ? ((NSString *(*)(id, SEL))objc_msgSend)(self, uaSel) : nil;
    ((void (*)(id, SEL, NSString *))origWebSetUA)(self, sel_registerName("setCustomUserAgent:"), rewriteWebUA(existing, appName));
}

static id encoreWebInit(id self, SEL _cmd, CGRect frame, id config) {
    self = ((id (*)(id, SEL, CGRect, id))origWebInit)(self, _cmd, frame, config);
    applyWebUA(self, config);
    return self;
}

static id encoreWebInitCoder(id self, SEL _cmd, NSCoder *coder) {
    self = ((id (*)(id, SEL, NSCoder *))origWebInitCoder)(self, _cmd, coder);
    SEL cfgSel = sel_registerName("configuration");
    id config = [self respondsToSelector:cfgSel] ? ((id (*)(id, SEL))objc_msgSend)(self, cfgSel) : nil;
    applyWebUA(self, config);
    return self;
}

static void encoreWebSetUA(id self, SEL _cmd, NSString *ua) {
    ((void (*)(id, SEL, NSString *))origWebSetUA)(self, _cmd, rewriteWebUA(ua, nil));
}

static void installWebViewUserAgent(NSOperatingSystemVersion target) {
    dlopen("/System/Library/Frameworks/WebKit.framework/WebKit", RTLD_LAZY);
    Class wk = objc_getClass("WKWebView");
    if (!wk) return;
    webUAUnderscore = target.patchVersion
        ? [NSString stringWithFormat:@"%ld_%ld_%ld", (long)target.majorVersion, (long)target.minorVersion, (long)target.patchVersion]
        : [NSString stringWithFormat:@"%ld_%ld", (long)target.majorVersion, (long)target.minorVersion];
    webUADot = target.patchVersion
        ? [NSString stringWithFormat:@"%ld.%ld.%ld", (long)target.majorVersion, (long)target.minorVersion, (long)target.patchVersion]
        : [NSString stringWithFormat:@"%ld.%ld", (long)target.majorVersion, (long)target.minorVersion];
    BOOL isPad = UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad;
    webUADefault = isPad
        ? [NSString stringWithFormat:@"Mozilla/5.0 (iPad; CPU OS %@ like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/%@ Mobile/15E148 Safari/604.1", webUAUnderscore, webUADot]
        : [NSString stringWithFormat:@"Mozilla/5.0 (iPhone; CPU iPhone OS %@ like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/%@ Mobile/15E148 Safari/604.1", webUAUnderscore, webUADot];
    origWebSetUA = replace(wk, sel_registerName("setCustomUserAgent:"), (IMP)encoreWebSetUA);
    origWebInit = replace(wk, sel_registerName("initWithFrame:configuration:"), (IMP)encoreWebInit);
    origWebInitCoder = replace(wk, sel_registerName("initWithCoder:"), (IMP)encoreWebInitCoder);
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
    BOOL autoClaudeWebUA = [bundleID isEqualToString:@"com.anthropic.claude"];
    if (!minimum && !override.length && !autoClaudeWebUA) return;
    NSOperatingSystemVersion target = minimum ? (NSOperatingSystemVersion){[minimum componentsSeparatedByString:@"."][0].integerValue, 9, 9}
                                              : (NSOperatingSystemVersion){0, 0, 0};
    if (override.length) {
        NSArray<NSString *> *parts = [override componentsSeparatedByString:@"."];
        target = (NSOperatingSystemVersion){parts[0].integerValue,
            parts.count > 1 ? parts[1].integerValue : 0, parts.count > 2 ? parts[2].integerValue : 0};
    }
    NSProcessInfo *process = NSProcessInfo.processInfo;
    if ((override.length || target.majorVersion > process.operatingSystemVersion.majorVersion) &&
        target.majorVersion != 0 && ![process isOperatingSystemAtLeastVersion:target]) {
        reported = target;
        reportedString = target.patchVersion
            ? [NSString stringWithFormat:@"%ld.%ld.%ld", (long)target.majorVersion, (long)target.minorVersion, (long)target.patchVersion]
            : [NSString stringWithFormat:@"%ld.%ld", (long)target.majorVersion, (long)target.minorVersion];
        Class processClass = NSProcessInfo.class;
        originalVersion = replace(processClass, @selector(operatingSystemVersion), (IMP)appVersion);
        originalVersionString = replace(processClass, @selector(operatingSystemVersionString), (IMP)appVersionString);
        originalAtLeast = replace(processClass, @selector(isOperatingSystemAtLeastVersion:), (IMP)appAtLeast);
        originalSystemVersion = replace(UIDevice.class, @selector(systemVersion), (IMP)appSystemVersion);
    }
    if (override.length) {
        installWebViewUserAgent(target);
    } else if (autoClaudeWebUA) {
        // Claude Artifacts check WKWebView's Safari User-Agent for >= 26.2 while native UI stays on 18.9.9.
        installWebViewUserAgent((NSOperatingSystemVersion){26, 2, 0});
    }
}

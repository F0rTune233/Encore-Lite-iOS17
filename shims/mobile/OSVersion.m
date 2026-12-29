// Rewritten apps that require a newer iOS often gate their UI on the OS
// version they read at runtime ("Update iOS to use ..."), sometimes requiring
// the latest point release of their minimum major version. When the app's
// MinimumOSVersion is above this device's version, answer the version queries
// made from the app's own code with the latest real release of that major line
// (18.7, 26.7, 27.2); other majors keep <major>.9.9. A fictitious 18.9.9 was
// treated as an unknown OS by server-driven onboarding: Google's TOS/OOBE
// update gate then kept asking for it on every launch. Runtime checks for features of later majors (e.g. iOS 26 APIs)
// still fail, as they would on a real device at that major. Calls from system
// frameworks still see the real version. Compiler availability checks
// (#available) must stay truthful: some apps' statically linked checks read
// sysctl kern.osproductversion, so that and uname() are deliberately left alone.
//
// Troubleshooting override: /private/var/tmp/encore-osversion-<bundle id>
// or Documents/encore-osversion.txt in the app, containing a version such as 18.0.
// These overrides apply only to native queries. WebKit keeps its own settings.
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#include <dlfcn.h>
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
    if (major == 18) return @"18.7";
    if (major == 26) return @"26.7";
    if (major == 27) return @"27.2";
    return [NSString stringWithFormat:@"%ld.9.9", (long)major];
}

__attribute__((constructor))
static void installReportedVersion(void) {
    NSString *bundleID = NSBundle.mainBundle.bundleIdentifier;
    NSString *minimum = encoreRequiredVersion(NSBundle.mainBundle.infoDictionary);
    NSString *override = readOverrideVersion(bundleID);
    if (!minimum && !override.length) return;
    NSInteger major = minimum ? [minimum componentsSeparatedByString:@"."][0].integerValue : 0;
    NSOperatingSystemVersion target = parseVersion(override.length ? override : latestVersion(major));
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
}

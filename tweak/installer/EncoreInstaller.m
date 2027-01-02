// EncoreInstaller: let iOS 16 download and install apps that require iOS 17 or 18, and iOS 17.0 those that require 18.
//
// Loaded into installd and its helpers, where the installer compares an app's minimum version with the system's, and
// into appstored, where the App Store tells Apple which version to send. Apps from Apple are left alone. Also loaded into
// the App Store and TestFlight for their local compatibility checks.
// Compatibility is always on in the iOS 17 packages: there is no switch. The store versions chosen below are always
// reported, each app download according to its minimum iOS.
// Built with ENCORE_SYSTEM=17, an app that works on this iOS is not replaced by a version that needs a newer one unless the
// control app allowed it for this app within the last day (kAllowed, followed by its identifier). The iOS 26 extended build
// installs those updates too and adapts them afterwards, like the package for iOS 18; there is no hold there. It bundles
// hermes v5, so apps that require iOS 26 or 27 need no saved FairPlay credential; a signed-in App Store account is still
// required when encore-patch decrypts them.
#import "../AppleApps.h"
#import "../DecryptDayMode.h"
#import "../../shims/common/SystemVersion.h"
#import <Foundation/Foundation.h>
#include <dispatch/dispatch.h>
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <notify.h>
#include <objc/message.h>
#include <objc/runtime.h>
#include <os/log.h>
#include <sqlite3.h>
#include <sys/param.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

// The newest version whose apps iOS 16 can decrypt: apps that require iOS 26 come only with newer FairPlay data.
static NSString *const kVersion = @"18.7", *const kBuild = @"22H20";
// The real OS this extended package runs on. A compatible app is fetched as iOS 17.0, not as the spoofed store OS.
#ifdef ENCORE_IOS26
static NSString *const kLegacyVersion = @"17.0", *const kLegacyBuild = @"21A329";
#endif

#ifndef ENCORE_SYSTEM
#define ENCORE_SYSTEM 16
#endif
static BOOL enabled(void) {
#if ENCORE_SYSTEM >= 17
    return YES;                         // the compatibility switch was removed
#else
    return access("/private/var/tmp/encore-installer.off", F_OK) != 0;
#endif
}
static BOOL sValidationHooked;
static void recordInstallerAction(NSString *line);
static BOOL isAppStoreProcess(void) {
    const char *name = getprogname();
    return name && !strcmp(name, "AppStore");
}
static BOOL isStoreDaemonProcess(void) {
    const char *name = getprogname();
    return name && (!strcmp(name, "appstored") || !strcmp(name, "appstorecomponentsd") || !strcmp(name, "itunesstored"));
}
#if ENCORE_SYSTEM >= 17 && !defined(ENCORE_IOS26)
static NSString *const kAllowed = @"/private/var/tmp/encore-update.";
static BOOL installs(void) { return YES; }
static NSString *storeVersion(void) { return kVersion; }
static NSString *storeBuild(void) { return kBuild; }
static NSString *pageVersion(void) { return storeVersion(); }
#else
// The iOS 26 extended build always reports these: hermes v5 is bundled, so iOS 26 and 27 apps need no saved credential
// (a signed-in App Store account is still required when encore-patch decrypts them). The iOS 16 build reports them for
// decrypt.day downloads, as before.
// A real pair: 24B156 is the build of iOS 27.2.1 (not 27.2). Apple's store sees the version and build together.
static NSString *const kNewestVersion = @"27.2.1", *const kNewestBuild = @"24B156";
// Apps from decrypt.day (tweak/store) are installed with the version spoof off.
static BOOL installs(void) { return enabled() || ELDecryptDay() != ELDecryptDayOff; }

// What Apple is told when an app is asked for, nil for the truth. The iOS 26 extended build always reports the newest
// version: hermes v5 is bundled and opens apps that require iOS 26 or 27 with no saved credential. In that build the
// store daemons keep the iOS 18 baseline for update lists, and each buy is routed to the version its app needs; the
// iOS 16 build reports the newest version only for decrypt.day downloads.
#ifdef ENCORE_IOS26
// A single-app buy names the app; Apple then uses the reported version to pick both the package and the app-thinning
// variant. appstored caches its Device/productVersion, so App Store announces the chosen version over Darwin notify
// just before the buy request. appstored uses it for the next download, then falls back to the iOS 18.7 baseline.
// Darwin notifications carry no app identity. Ambiguous overlapping versions
// may not override the baseline. Never use them to route an identified request.
static NSMutableDictionary<NSString *, NSDate *> *downloadExpirations;
static void pruneDownloadVersions(void) {
    for (NSString *version in downloadExpirations.allKeys)
        if (downloadExpirations[version].timeIntervalSinceNow <= 0) [downloadExpirations removeObjectForKey:version];
}
static NSString *buildForVersion(NSString *version) {
    if ([version isEqual:kNewestVersion]) return kNewestBuild;
    if ([version isEqual:kVersion]) return kBuild;
    if ([version isEqual:kLegacyVersion]) return kLegacyBuild;
    return nil;
}
static void noteDownloadVersion(NSString *version) {
    if (!version.length) return;
    @synchronized ([NSNull null]) {
        if (!downloadExpirations) downloadExpirations = [NSMutableDictionary dictionary];
        pruneDownloadVersions();
        downloadExpirations[version] = [NSDate dateWithTimeIntervalSinceNow:90];
    }
    recordInstallerAction([NSString stringWithFormat:@"%@ download-version %@\n", NSDate.date, version]);
}
static void clearDownloadVersion(void) {
    @synchronized ([NSNull null]) { [downloadExpirations removeAllObjects]; }
}
static NSString *activeDownloadVersion(void) {
    @synchronized ([NSNull null]) {
        pruneDownloadVersions();
        return downloadExpirations.count == 1 ? downloadExpirations.allKeys.firstObject : nil;
    }
}
static void listenForDownloadVersions(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        for (NSString *version in @[kLegacyVersion, kVersion, kNewestVersion]) {
            int token = 0;
            NSString *name = [@"dev.px86.encore.download." stringByAppendingString:version];
            notify_register_dispatch(name.UTF8String, &token, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^(int t) {
                noteDownloadVersion(version);
            });
        }
    });
}
static void announceDownloadVersion(NSString *version) {
    if (!version.length) return;
    // The store daemons choose the version too (the purchase may be started by appstored rather than App Store.app);
    // keep it in this process as well. App Store.app and the download executor appstored also wake the other daemons.
    noteDownloadVersion(version);
    const char *name = getprogname();
    if (isAppStoreProcess() || (name && !strcmp(name, "appstored")))
        notify_post([@"dev.px86.encore.download." stringByAppendingString:version].UTF8String);
}
// The extended build always tells the App Store the newest system: hermes v5 is bundled, so apps that require iOS 26
// or 27 are decrypted and patched by encore-patch after the App Store installs them, with no saved FairPlay credential
// (a signed-in App Store account is still required at decrypt time). Store daemons keep the active download version
// or the iOS 18 baseline for update lists; the per-app routing below selects the version for purchases and downloads.
static NSString *storeVersion(void) {
    if (isStoreDaemonProcess()) {
        NSString *active = activeDownloadVersion();
        return active.length ? active : kVersion;      // update lists stay on the iOS 18 baseline
    }
    return kNewestVersion;
}
static NSString *storeBuild(void) {
    if (isStoreDaemonProcess()) {
        NSString *active = activeDownloadVersion();
        return active.length ? buildForVersion(active) : kBuild;
    }
    return kNewestBuild;
}
// What the App Store's pages are told, which decide whether there is a button to tap.
static NSString *pageVersion(void) { return kNewestVersion; }
#else
static BOOL asksForNewest(void) { return ELDecryptDay() == ELDecryptDayAll; }
static NSString *storeVersion(void) { return asksForNewest() ? kNewestVersion : enabled() ? kVersion : nil; }
static NSString *storeBuild(void) { return asksForNewest() ? kNewestBuild : enabled() ? kBuild : nil; }
// What the App Store's pages are told, which decide whether there is a button to tap.
static NSString *pageVersion(void) { return ELDecryptDay() != ELDecryptDayOff ? kNewestVersion : enabled() ? kVersion : nil; }
#endif
#endif

static IMP hook(Class cls, const char *name, id block) {
    Method m = cls ? class_getInstanceMethod(cls, sel_registerName(name)) : NULL;
    return m ? method_setImplementation(m, imp_implementationWithBlock(block)) : NULL;
}

// ------------------------------------------------------------------------------------------------- installing

static BOOL thirdParty(id bundle) {
    SEL s = @selector(identifier);
    NSString *identifier = [bundle respondsToSelector:s] ? ((id (*)(id, SEL))objc_msgSend)(bundle, s) : nil;
    return [identifier isKindOfClass:NSString.class] && identifier.length && !ELAppleIdentifier(identifier);
}

// The installer also compares with 2.9.9 to recognize old Apple Watch layouts. That answer has to stay as it is.
static BOOL watchLayoutTest(id version) { return [[version description] isEqual:@"2.9.9"]; }

#if ENCORE_SYSTEM >= 17 && !defined(ENCORE_IOS26)
// Whether the app is installed in a version that works on this iOS, which a newer one would replace. What cannot be read counts as one.
static BOOL replacesWorking(id bundle) {
    SEL find = sel_registerName("appBundleContainerWithIdentifier:createIfNeeded:created:error:"), where = sel_registerName("containerURL");
    Class containers = objc_getClass("MIBundleContainer");
    if (![containers respondsToSelector:find]) return YES;
    NSString *identifier = ((id (*)(id, SEL))objc_msgSend)(bundle, @selector(identifier));
    id container = ((id (*)(id, SEL, id, BOOL, BOOL *, NSError **))objc_msgSend)(containers, find, identifier, NO, NULL, NULL);
    if (!container) return NO;
    NSURL *folder = [container respondsToSelector:where] ? ((id (*)(id, SEL))objc_msgSend)(container, where) : nil;
    if (![folder isKindOfClass:NSURL.class]) return YES;
    for (NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:folder.path error:nil]) {
        if (![name.pathExtension isEqual:@"app"]) continue;
        NSString *app = [folder.path stringByAppendingPathComponent:name];
        NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:[app stringByAppendingPathComponent:@"Info.plist"]];
        // What the App Store shows while it downloads a new app is one without a program, and says nothing of a version.
        NSString *program = info[@"CFBundleExecutable"];
        if ([program isKindOfClass:NSString.class] && access([app stringByAppendingPathComponent:program].fileSystemRepresentation, F_OK) && errno == ENOENT) return NO;
        id minimum = info[@"MinimumOSVersion"];
        if (![minimum isKindOfClass:NSString.class]) return YES;
        NSArray<NSString *> *parts = [minimum componentsSeparatedByString:@"."];
        NSInteger (^part)(NSUInteger) = ^NSInteger(NSUInteger i) { return i < parts.count ? parts[i].integerValue : 0; };
        return [NSProcessInfo.processInfo isOperatingSystemAtLeastVersion:(NSOperatingSystemVersion){part(0), part(1), part(2)}];
    }
    return NO;                          // a folder without an app: it is being installed
}
static BOOL kept(id bundle) {
    struct stat st; NSString *file = [kAllowed stringByAppendingString:((id (*)(id, SEL))objc_msgSend)(bundle, @selector(identifier))];
    if (!lstat(file.fileSystemRepresentation, &st) && S_ISREG(st.st_mode) && time(NULL) - st.st_mtime < 24 * 3600) return NO;
    if (!replacesWorking(bundle)) return NO;
    os_log(OS_LOG_DEFAULT, "EncoreInstaller: a working app is kept: the new version needs a newer iOS");
    return YES;
}
#else
static BOOL kept(id bundle) { return NO; }
#endif

static NSString *installerBundleString(id bundle, const char *name) {
    SEL selector = sel_registerName(name);
    if (!bundle || ![bundle respondsToSelector:selector]) return @"?";
    id value = ((id (*)(id, SEL))objc_msgSend)(bundle, selector);
    if ([value isKindOfClass:NSString.class]) return value;
    return value ? [value description] : @"?";
}
static BOOL allow(BOOL answer, id bundle, id version, NSError *__autoreleasing *error) {
    const BOOL third = thirdParty(bundle);
    BOOL result = answer;
    if (!answer && !watchLayoutTest(version) && installs() && third && !kept(bundle)) {
        if (error) *error = nil;
        result = YES;
    }
    // Leave a trace of every third-party validation so an update that fails before or inside this hook can be told
    // apart in Export Logs. No install decision is changed by this line.
    if (third) recordInstallerAction([NSString stringWithFormat:@"%@ install-check bundle=%@ minimum=%@ os=%@ answer=%d result=%d enabled=%d store=%@\n",
        NSDate.date, installerBundleString(bundle, "identifier"), installerBundleString(bundle, "minimumOSVersion"),
        version ?: @"-", (int)answer, (int)result, (int)enabled(), storeVersion() ?: @"-"]);
    return result;
}

// Whether no app has the identifier of this extension.
static BOOL leftBehind(id bundle) {
    SEL parent = sel_registerName("parentBundleID"), find = sel_registerName("appBundleContainerWithIdentifier:createIfNeeded:created:error:");
    Class containers = objc_getClass("MIBundleContainer");
    if (![containers respondsToSelector:find] || !thirdParty(bundle)) return NO;
    if (![bundle respondsToSelector:parent] || ![((id (*)(id, SEL))objc_msgSend)(bundle, parent) length]) return NO;
    NSMutableArray *names = [NSMutableArray arrayWithObject:((id (*)(id, SEL))objc_msgSend)(bundle, @selector(identifier))];
    SEL signedAs = sel_registerName("codeInfoIdentifier");
    NSString *other = [bundle respondsToSelector:signedAs] ? ((id (*)(id, SEL))objc_msgSend)(bundle, signedAs) : nil;
    if (other.length) [names addObject:other];
    for (NSString *name in names)
        if (((id (*)(id, SEL, id, BOOL, BOOL *, NSError **))objc_msgSend)(containers, find, name, NO, NULL, NULL)) return NO;
    return YES;
}

static void hookInstaller(void) {
    dlopen("/System/Library/PrivateFrameworks/InstalledContentLibrary.framework/InstalledContentLibrary", RTLD_LAZY);
    Class bundle = objc_getClass("MIBundle");
    typedef NSError *__autoreleasing *Error;
    {
        SEL s = sel_registerName("isApplicableToOSVersion:error:");
        __block IMP old = NULL;
        old = hook(bundle, sel_getName(s), ^BOOL(id self, id os, Error error) {
            return allow(((BOOL (*)(id, SEL, id, Error))old)(self, s, os, error), self, os, error);
        });
    }
    {
        SEL s = sel_registerName("isMinimumOSVersion:applicableToOSVersion:error:");
        __block IMP old = NULL;
        old = hook(bundle, sel_getName(s), ^BOOL(id self, id minimum, id os, Error error) {
            return allow(((BOOL (*)(id, SEL, id, id, Error))old)(self, s, minimum, os, error), self, os, error);
        });
    }
    {
        SEL s = sel_registerName("_isMinimumOSVersion:applicableToOSVersion:requiredOS:error:");
        __block IMP old = NULL;
        old = hook(bundle, sel_getName(s), ^BOOL(id self, id minimum, id os, unsigned long long required, Error error) {
            return allow(((BOOL (*)(id, SEL, id, id, unsigned long long, Error))old)(self, s, minimum, os, required, error), self, os, error);
        });
    }
    {   // Extension points that iOS 16 does not know.
        SEL s = sel_registerName("validateBundleMetadataWithError:");
        __block IMP old = NULL;
        old = hook(objc_getClass("MIExtensionKitBundle"), sel_getName(s), ^BOOL(id self, Error error) {
            return allow(((BOOL (*)(id, SEL, Error))old)(self, s, error), self, nil, error);
        });
    }
    {   // An extension whose identifier "is already installed" as an app. The system asks for a data folder of that name, and a program of the
        // extension that was once started by itself leaves one behind: then the app could not be installed again (ChatGPT, issue 5). Only an
        // app that is really there counts.
        SEL s = sel_registerName("hasNoConflictsWithOtherInstalledEntitiesForSigningInfo:error:");
        __block IMP old = NULL;
        old = hook(objc_getClass("MIExecutableBundle"), sel_getName(s), ^BOOL(id self, id signing, Error error) {
            NSError *why = nil;
            if (((BOOL (*)(id, SEL, id, Error))old)(self, s, signing, &why)) return YES;
            if (error) *error = why;
            if (why.code != 81 || ![why.domain isEqual:@"MIInstallerErrorDomain"]) return NO;
            return leftBehind(self) ? allow(NO, self, nil, error) : NO;
        });
    }
    {   // The same on iOS 17, which also says for whom. Passed on as it is, whatever it is.
        SEL s = sel_registerName("hasNoConflictsWithOtherInstalledEntitiesForSigningInfo:forPersona:error:");
        __block IMP old = NULL;
        old = hook(objc_getClass("MIExecutableBundle"), sel_getName(s), ^BOOL(id self, id signing, uintptr_t persona, Error error) {
            NSError *why = nil;
            if (((BOOL (*)(id, SEL, id, uintptr_t, Error))old)(self, s, signing, persona, &why)) return YES;
            if (error) *error = why;
            if (why.code != 81 || ![why.domain isEqual:@"MIInstallerErrorDomain"]) return NO;
            return leftBehind(self) ? allow(NO, self, nil, error) : NO;
        });
    }
    {   // iOS 17 validates the minimum OS through this method too, for the app and its extensions. Point it at the
        // version the store is told; leave the build version and its migration record alone.
        SEL s = sel_registerName("currentOSVersionForValidationUsingPlatform:withError:");
        __block IMP old = NULL;
        old = hook(objc_getClass("MIBundle"), sel_getName(s), ^id(id self, NSUInteger *platform, NSError **error) {
            NSString *version = storeVersion();
            if (version.length) {
                if (platform) *platform = 1;                 // MIPlatformiOS
                return version;
            }
            return ((id (*)(id, SEL, NSUInteger *, NSError **))old)(self, s, platform, error);
        });
        sValidationHooked = old != NULL;
    }
}

// ----------------------------------------------------------------------------------------------- downloading

// The request that asks for an app names the system version in its body.
static NSString *sRealVersion, *sRealBuild;      // before the hook
static BOOL sPagesHooked, sStoreHooked, sUserAgentHooked, sClientInfoHooked;
static BOOL sAppStoredDeviceHooked, sSSDeviceHooked, sRequestHeaderHooked;
static BOOL sMutableRequestHooked, sBuyBodyHooked, sPurchaseHooked;
static BOOL protectedStoreHost(NSURL *url) {
    NSString *host = url.host.lowercaseString;
    return host.length && ([host isEqual:@"bag.itunes.apple.com"] || [host isEqual:@"apps.mzstatic.com"] || [host hasSuffix:@".mzstatic.com"]);
}
static NSString *agentWithVersion(NSString *agent, NSString *version, NSString *build) {
    if (!agent.length || !version.length) return agent;
    NSString *now = [agent stringByReplacingOccurrencesOfString:@"(?<![A-Za-z])iOS/[0-9.]+" withString:[@"iOS/" stringByAppendingString:version]
                                                      options:NSRegularExpressionSearch range:NSMakeRange(0, agent.length)];
    if (build.length) now = [now stringByReplacingOccurrencesOfString:@"(?<![A-Za-z])build/[0-9A-Za-z]+" withString:[@"build/" stringByAppendingString:build]
                                                           options:NSRegularExpressionSearch range:NSMakeRange(0, now.length)];
    return now;
}
static NSString *clientInfoWithVersion(NSString *header, NSString *version, NSString *build) {
    if (!header.length || !version.length) return header;
    NSRange start = [header rangeOfString:@"<iPhone OS;"];
    if (start.location == NSNotFound) return header;
    NSRange rest = NSMakeRange(NSMaxRange(start), header.length - NSMaxRange(start));
    NSRange close = [header rangeOfString:@">" options:0 range:rest];
    if (close.location == NSNotFound) return header;
    NSRange inside = NSMakeRange(NSMaxRange(start), close.location - NSMaxRange(start));
    NSRange sep = [header rangeOfString:@";" options:0 range:inside];
    if (sep.location == NSNotFound) return header;
    NSString *oldBuild = [header substringWithRange:NSMakeRange(NSMaxRange(sep), close.location - NSMaxRange(sep))];
    NSString *replacement = [NSString stringWithFormat:@"<iPhone OS;%@;%@>", version, build.length ? build : oldBuild];
    return [header stringByReplacingCharactersInRange:NSMakeRange(start.location, close.location - start.location + 1) withString:replacement];
}
#ifdef ENCORE_IOS26
static void rewriteStoreRequestField(NSMutableURLRequest *request, NSString *field, NSString **value);
#endif
static void rewriteStoreRequestHeaders(NSMutableURLRequest *request) {
    if (protectedStoreHost(request.URL)) return;
#ifdef ENCORE_IOS26
    // A buyProduct request names one app, which may need another version than the App Store page reports. Route it the
    // same way as the request hook, or this later rewrite would put the page version back into its headers.
    for (NSString *field in @[@"User-Agent", @"X-MMe-Client-Info"]) {
        NSString *value = [request valueForHTTPHeaderField:field];
        if (!value.length) continue;
        NSString *now = value;
        rewriteStoreRequestField(request, field, &now);
        if (now.length && ![now isEqual:value]) [request setValue:now forHTTPHeaderField:field];
    }
#else
    NSString *version = storeVersion(), *build = storeBuild();
    if (!version.length) return;
    NSString *agent = [request valueForHTTPHeaderField:@"User-Agent"];
    if (agent.length) {
        NSString *now = agentWithVersion(agent, version, build);
        if (![now isEqual:agent]) [request setValue:now forHTTPHeaderField:@"User-Agent"];
    }
    NSString *info = [request valueForHTTPHeaderField:@"X-MMe-Client-Info"];
    if (info.length) {
        NSString *now = clientInfoWithVersion(info, version, build);
        if (![now isEqual:info]) [request setValue:now forHTTPHeaderField:@"X-MMe-Client-Info"];
    }
#endif
}
// A request also names the system in its User-Agent ("... iOS/16.4 ... build/20E247 ..."). appstored composes that text once and keeps it, so after
// the switch was changed it went on asking as before. (px86 0.5.1.)
static NSURLRequest *withAgentVersion(NSURLRequest *request, NSString *version, NSString *build) {
    if (protectedStoreHost(request.URL)) return request;         // bag/JetPack must stay on the real OS
    NSString *agent = [request valueForHTTPHeaderField:@"User-Agent"];
    if (!agent.length || !version.length) return request;
    NSString *now = agentWithVersion(agent, version, build);
    if ([now isEqual:agent]) return request;
    NSMutableURLRequest *copy = [request mutableCopy];
    [copy setValue:now forHTTPHeaderField:@"User-Agent"];
    return copy;
}
#ifdef ENCORE_IOS26
static NSString *valueForKeys(NSDictionary *dictionary, NSArray<NSString *> *keys) {
    if (![dictionary isKindOfClass:NSDictionary.class]) return nil;
    for (NSString *key in keys) {
        id value = dictionary[key];
        if ([value isKindOfClass:NSString.class] && [value length]) return value;
        if ([value isKindOfClass:NSNumber.class]) return [value stringValue];
    }
    return nil;
}
static NSDictionary<NSString *, NSString *> *queryParameters(NSString *text) {
    NSMutableDictionary<NSString *, NSString *> *out = [NSMutableDictionary dictionary];
    for (NSString *part in [text componentsSeparatedByString:@"&"]) {
        NSRange equal = [part rangeOfString:@"="];
        if (equal.location == NSNotFound) continue;
        NSString *key = [part substringToIndex:equal.location];
        NSString *value = [part substringFromIndex:NSMaxRange(equal)];
        out[key] = [value stringByRemovingPercentEncoding] ?: value;
    }
    return out;
}
static NSDictionary<NSString *, NSString *> *buyParameters(NSDictionary *body) {
    id raw = body[@"buyParameters"] ?: body[@"buyParams"];
    if ([raw isKindOfClass:NSDictionary.class]) {
        NSMutableDictionary<NSString *, NSString *> *out = [NSMutableDictionary dictionary];
        for (id key in raw) {
            if (![key isKindOfClass:NSString.class]) continue;
            id value = raw[key];
            if ([value isKindOfClass:NSString.class]) out[key] = value;
            else if ([value isKindOfClass:NSNumber.class]) out[key] = [value stringValue];
        }
        return out;
    }
    NSString *text = nil;
    if ([raw isKindOfClass:NSString.class]) text = raw;
    else if ([raw isKindOfClass:NSData.class]) text = [[NSString alloc] initWithData:raw encoding:NSUTF8StringEncoding];
    return text.length ? queryParameters(text) : nil;
}
// Latest App Store minimum for a buy request. The public lookup service is the same one the control app already uses for
// Apps You Can Update; the answer is cached for this process. It runs only in the App Store and its store daemons.
// A lookup can warm subsequent requests, but a URLRequest setter must never wait for it.
static NSString *latestMinimumFor(NSString *track, NSString *bundle) {
    if (!track.length && !bundle.length) return nil;
    static NSCache<NSString *, NSArray *> *cache;
    static NSMutableSet<NSString *> *pending;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cache = [NSCache new]; cache.countLimit = 256;
        pending = [NSMutableSet set];
    });
    NSString *region = NSLocale.currentLocale.countryCode;
    if (region.length != 2) return nil;
    NSString *field = track.length ? @"id" : @"bundleId", *identifier = track.length ? track : bundle;
    NSString *key = [NSString stringWithFormat:@"%@:%@:%@", region, field, identifier];
    @synchronized (pending) {
        NSArray *entry = [cache objectForKey:key];
        if (entry && [entry[1] timeIntervalSinceNow] > 0) return [entry[0] length] ? entry[0] : nil;
        if ([pending containsObject:key] || pending.count >= 8) return nil;
        [pending addObject:key];
    }
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSURLComponents *url = [NSURLComponents componentsWithString:@"https://itunes.apple.com/lookup"];
        url.queryItems = @[[NSURLQueryItem queryItemWithName:field value:identifier],
                           [NSURLQueryItem queryItemWithName:@"country" value:region],
                           [NSURLQueryItem queryItemWithName:@"entity" value:@"software"]];
        if (!url.URL) { @synchronized (pending) { [pending removeObject:key]; } return; }
        NSURLSessionConfiguration *config = NSURLSessionConfiguration.ephemeralSessionConfiguration;
        config.timeoutIntervalForResource = 4;
        NSURLSession *session = [NSURLSession sessionWithConfiguration:config];
        [[session dataTaskWithURL:url.URL completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            NSString *minimum = nil;
            NSDictionary *answer = !error && data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
            NSArray *results = [answer isKindOfClass:NSDictionary.class] && [answer[@"results"] isKindOfClass:NSArray.class] ? answer[@"results"] : nil;
            for (NSDictionary *app in results) {
                if (![app isKindOfClass:NSDictionary.class]) continue;
                id found = app[track.length ? @"trackId" : @"bundleId"];
                if ([found isKindOfClass:NSNumber.class]) found = [found stringValue];
                if (![identifier isEqual:found]) continue;
                id value = app[@"minimumOsVersion"];
                if ([value isKindOfClass:NSString.class] && ELVersionNumber(value)) { minimum = value; break; }
            }
            @synchronized (pending) {
                [cache setObject:@[minimum ?: @"", [NSDate dateWithTimeIntervalSinceNow:minimum ? 900 : 10]] forKey:key];
                [pending removeObject:key];
            }
        }] resume];
        [session finishTasksAndInvalidate];
    });
    return nil;
}
static NSString *installedMinimumFor(NSString *track, NSString *bundle) {
    static NSDictionary<NSString *, NSString *> *map; static time_t when;
    NSString *key = track.length ? [@"id:" stringByAppendingString:track] : bundle.length ? [@"bundle:" stringByAppendingString:bundle] : nil;
    if (!key) return nil;
    @synchronized ([NSNull null]) {
        if (map && time(NULL) - when < 60) return map[key];
    }
    NSMutableDictionary<NSString *, NSString *> *found = [NSMutableDictionary dictionary];
    Class workspaceClass = NSClassFromString(@"LSApplicationWorkspace");
    id workspace = workspaceClass ? ((id (*)(id, SEL))objc_msgSend)(workspaceClass, sel_registerName("defaultWorkspace")) : nil;
    SEL all = sel_registerName("allInstalledApplications");
    if (workspace && [workspace respondsToSelector:all]) {
        NSArray *apps = ((id (*)(id, SEL))objc_msgSend)(workspace, all);
        for (id proxy in apps) {
            NSString *identifier = nil; NSURL *url = nil; NSDictionary *metadata = nil;
            if ([proxy respondsToSelector:@selector(bundleIdentifier)]) identifier = ((id (*)(id, SEL))objc_msgSend)(proxy, @selector(bundleIdentifier));
            if ([proxy respondsToSelector:@selector(bundleURL)]) url = ((id (*)(id, SEL))objc_msgSend)(proxy, @selector(bundleURL));
            SEL meta = sel_registerName("iTunesMetadata");
            if ([proxy respondsToSelector:meta]) metadata = ((id (*)(id, SEL))objc_msgSend)(proxy, meta);
            NSString *item = metadata ? valueForKeys(metadata, @[@"itemId"]) : nil;
            NSString *minimum = nil;
            if ([url isKindOfClass:NSURL.class]) {
                NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:[url.path stringByAppendingPathComponent:@"Info.plist"]];
                minimum = valueForKeys(info, @[@"MinimumOSVersion"]);
                if (!item.length) {
                    NSDictionary *extra = [NSDictionary dictionaryWithContentsOfFile:[[url.path stringByDeletingLastPathComponent] stringByAppendingPathComponent:@"iTunesMetadata.plist"]];
                    item = valueForKeys(extra, @[@"itemId"]);
                }
            }
            if (!minimum.length) continue;
            if ([identifier isKindOfClass:NSString.class] && identifier.length) found[[@"bundle:" stringByAppendingString:identifier]] = minimum;
            if (item.length) found[[@"id:" stringByAppendingString:item]] = minimum;
        }
    }
    @synchronized ([NSNull null]) { map = found; when = time(NULL); }
    return found[key];
}
static NSString *minimumForBuy(NSDictionary *body, NSString **trackOut, NSString **bundleOut) {
    NSDictionary *params = buyParameters(body);
    // appAdamId names the app itself; salableAdamId is the app for an app purchase, but an in-app purchase's product.
    NSArray<NSString *> *trackKeys = @[@"appAdamId", @"salableAdamId", @"adamId", @"itemId", @"trackId"];
    NSArray<NSString *> *bundleKeys = @[@"appBundleId", @"softwareVersionBundleId", @"bundleID", @"bundleId", @"bundleIdentifier"];
    NSArray<NSString *> *minimumKeys = @[@"minimumOSVersion", @"minimumOsVersion", @"minOsVersion", @"appMinimumOSVersion"];
    NSString *track = valueForKeys(body, trackKeys) ?: valueForKeys(params, trackKeys);
    NSString *bundle = valueForKeys(body, bundleKeys) ?: valueForKeys(params, bundleKeys);
    NSString *minimum = valueForKeys(body, minimumKeys) ?: valueForKeys(params, minimumKeys);
    if (!minimum.length) minimum = latestMinimumFor(track, bundle);
    if (!minimum.length) minimum = installedMinimumFor(track, bundle);
    if (trackOut) *trackOut = track;
    if (bundleOut) *bundleOut = bundle;
    return minimum;
}
static id objectValueForSelector(id object, SEL selector) {
    if (!object) return nil;
    Method method = class_getInstanceMethod(object_getClass(object), selector);
    if (!method) return nil;
    char type[64] = {0};
    method_getReturnType(method, type, sizeof(type));
    if (type[0] != '@') return nil;                 // never call a scalar getter as if it returned an object
    return ((id (*)(id, SEL))objc_msgSend)(object, selector);
}
static NSString *objectValueForKeys(id object, NSArray<NSString *> *keys) {
    if ([object isKindOfClass:NSDictionary.class]) return valueForKeys(object, keys);
    for (NSString *key in keys) {
        id value = objectValueForSelector(object, NSSelectorFromString(key));
        if ([value isKindOfClass:NSString.class] && [value length]) return value;
        if ([value isKindOfClass:NSNumber.class]) return [value stringValue];
    }
    return nil;
}
static NSString *versionForMinimum(NSString *minimum);
static NSString *chosenVersionForMinimum(NSString *minimum);
static id purchaseBuyParameters(id purchase) {
    if ([purchase isKindOfClass:NSDictionary.class]) return purchase[@"buyParameters"] ?: purchase[@"buyParams"];
    for (NSString *key in @[@"buyParameters", @"buyParams"]) {
        id value = objectValueForSelector(purchase, NSSelectorFromString(key));
        if (value) return value;
    }
    return nil;
}
// A purchase started by appstored names the app in its ASDPurchase (bundleID/itemID/buyParameters). Pick the store
// version before it builds its StoreServices request, so the purchase and the download that follows use the same OS.
static NSString *chosenVersionForPurchase(id purchase, NSString **trackOut, NSString **bundleOut, NSString **minimumOut) {
    NSString *track = objectValueForKeys(purchase, @[@"itemID", @"itemId", @"adamId", @"trackId"]);
    NSString *bundle = objectValueForKeys(purchase, @[@"bundleID", @"bundleId", @"bundleIdentifier"]);
    NSMutableDictionary *routing = [NSMutableDictionary dictionary];
    id raw = purchaseBuyParameters(purchase);
    if (raw) routing[@"buyParameters"] = raw;
    if (track.length) routing[@"appAdamId"] = track;
    if (bundle.length) routing[@"appBundleId"] = bundle;
    NSString *minimum = minimumForBuy(routing, &track, &bundle);
    NSString *chosen = chosenVersionForMinimum(minimum);
    if (trackOut) *trackOut = track;
    if (bundleOut) *bundleOut = bundle;
    if (minimumOut) *minimumOut = minimum;
    return chosen;
}
static BOOL smartBuyRouting(void) { return isAppStoreProcess() || isStoreDaemonProcess(); }
// Which store version fetches an app: the real iOS 17.0 for apps that work on it, 18.7 for iOS 18 apps, and 27.2.1 for
// apps that require iOS 26 or 27. hermes v5 is bundled, so no saved FairPlay credential is needed (a signed-in App
// Store account is still required when encore-patch decrypts them). Apps that require more than 27.2.1: nil.
static NSString *versionForMinimum(NSString *minimum) {
    if (!minimum.length) return nil;
    const uint32_t required = ELVersionNumber(minimum);
    if (!required) return nil;
    if (required <= ELVersionNumber(kLegacyVersion)) return kLegacyVersion;
    if (required <= ELVersionNumber(kVersion)) return kVersion;
    if (required <= ELVersionNumber(kNewestVersion)) return kNewestVersion;
    return nil;
}
// A buy/purchase without a usable minimum (Apple's lookup has not answered yet, or the value is malformed) routes to the
// newest version: hermes is bundled, so a 26+ app can be opened. A known minimum above kNewestVersion stays rejected.
static NSString *chosenVersionForMinimum(NSString *minimum) {
    NSString *chosen = versionForMinimum(minimum);
    if (chosen.length) return chosen;                 // the app's minimum selects 17.0, 18.7 or 27.2.1
    if (ELVersionNumber(minimum)) return nil;         // a known minimum above 27.2.1 stays rejected
    return kNewestVersion;                            // no usable minimum: hermes opens a 26+ app anyway
}
static NSString *chosenVersionForStoreRequest(NSURLRequest *request, NSString **trackOut, NSString **bundleOut, NSString **minimumOut) {
    NSString *url = request.URL.absoluteString ?: @"";
    if (![url containsString:@"buyProduct"] || ![url containsString:@"buy.itunes.apple.com"]) return nil;
    NSDictionary *body = nil;
    if (request.HTTPBody) {
        NSPropertyListFormat format = NSPropertyListXMLFormat_v1_0;
        body = [NSPropertyListSerialization propertyListWithData:request.HTTPBody options:0 format:&format error:nil];
    }
    NSMutableDictionary *routing = [body isKindOfClass:NSDictionary.class] ? [body mutableCopy] : [NSMutableDictionary dictionary];
    NSDictionary *query = request.URL.query.length ? queryParameters(request.URL.query) : nil;
    for (NSString *key in query) if (!routing[key]) routing[key] = query[key];
    NSString *minimum = minimumForBuy(routing, trackOut, bundleOut);
    if (minimumOut) *minimumOut = minimum;
    return chosenVersionForMinimum(minimum);
}
static const void *kBuyRouteLogged = &kBuyRouteLogged;
static BOOL isField(NSString *field, NSString *name) { return [field isKindOfClass:NSString.class] && [field caseInsensitiveCompare:name] == NSOrderedSame; }
static void logBuyRoute(NSMutableURLRequest *request, NSString *track, NSString *bundle, NSString *minimum, NSString *chosen, NSString *where) {
    if (objc_getAssociatedObject(request, kBuyRouteLogged)) return;
    objc_setAssociatedObject(request, kBuyRouteLogged, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    recordInstallerAction([NSString stringWithFormat:@"%@ buy-route(%@) track=%@ bundle=%@ minimum=%@ chosen=%@ store=%@\n",
        NSDate.date, where, track ?: @"?", bundle ?: @"?", minimum ?: @"?", chosen ?: @"(none)", storeVersion() ?: @"-"]);
}
// Rewrite the User-Agent and X-MMe-Client-Info of requests built in a store process. StoreServices names the system in
// these headers (and appstored builds the buyProduct request itself); the AMSURLSession hooks do not see those requests.
static void rewriteStoreRequestField(NSMutableURLRequest *request, NSString *field, NSString **value) {
    NSString *text = *value;
    if (!request || !field.length || ![text isKindOfClass:NSString.class]) return;
    NSURL *url = request.URL;
    if (!url || protectedStoreHost(url)) return;
    NSString *host = url.host.lowercaseString;
    if (!(host.length && ([host isEqual:@"apple.com"] || [host hasSuffix:@".apple.com"]))) return;
    if (isField(field, @"Content-Length")) {
        // The body may have been rewritten after the original length was computed; keep the header in step.
        NSData *body = request.HTTPBody;
        if (body.length && [url.absoluteString containsString:@"buyProduct"]) *value = [NSString stringWithFormat:@"%lu", (unsigned long)body.length];
        return;
    }
    if (!isField(field, @"User-Agent") && !isField(field, @"X-MMe-Client-Info")) return;
    NSString *version = storeVersion(), *build = storeBuild();
    if ([url.absoluteString containsString:@"buyProduct"] && [url.absoluteString containsString:@"buy.itunes.apple.com"]) {
        NSString *track = nil, *bundle = nil, *minimum = nil;
        NSString *chosen = chosenVersionForStoreRequest(request, &track, &bundle, &minimum);
        if (chosen.length) {
            version = chosen; build = buildForVersion(chosen);
            announceDownloadVersion(chosen);
            logBuyRoute(request, track, bundle, minimum, chosen, @"header");
        }
    }
    if (isField(field, @"User-Agent")) *value = agentWithVersion(text, version, build);
    else *value = clientInfoWithVersion(text, version, build);
}
static NSData *rewriteStoreRequestBody(NSMutableURLRequest *request, NSData *body, NSString **chosenOut) {
    NSString *url = request.URL.absoluteString ?: @"";
    if (![url containsString:@"buyProduct"] || ![url containsString:@"buy.itunes.apple.com"] || !body) return body;
    NSPropertyListFormat format = NSPropertyListXMLFormat_v1_0;
    NSMutableDictionary *dictionary = [NSPropertyListSerialization propertyListWithData:body options:NSPropertyListMutableContainers format:&format error:nil];
    if (![dictionary isKindOfClass:NSDictionary.class]) return body;
    NSMutableDictionary *routing = [dictionary mutableCopy];
    NSDictionary *query = request.URL.query.length ? queryParameters(request.URL.query) : nil;
    for (NSString *key in query) if (!routing[key]) routing[key] = query[key];
    NSString *track = nil, *bundle = nil, *minimum = nil;
    minimum = minimumForBuy(routing, &track, &bundle);
    NSString *chosen = chosenVersionForMinimum(minimum);
    if (!chosen.length) return body;
    if (chosenOut) *chosenOut = chosen;
    BOOL changed = NO;
    for (NSString *key in @[@"osVersion", @"mtOsVersion"]) {
        id existing = dictionary[key];
        if (existing && ![existing isEqual:chosen]) { dictionary[key] = chosen; changed = YES; }
    }
    NSString *build = buildForVersion(chosen);
    for (NSString *key in @[@"osBuildNumber", @"mtOsBuildNumber"]) {
        id existing = dictionary[key];
        if (existing && build.length && ![existing isEqual:build]) { dictionary[key] = build; changed = YES; }
    }
    if (!changed) return body;
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:dictionary format:format options:0 error:nil];
    logBuyRoute(request, track, bundle, minimum, chosen, @"body");
    return data ?: body;
}
static void rewriteStoreRequestHeadersAndBody(NSMutableURLRequest *request) {
    if (!request.URL) return;
    for (NSString *field in @[@"User-Agent", @"X-MMe-Client-Info"]) {
        NSString *value = [request valueForHTTPHeaderField:field];
        if (!value.length) continue;
        NSString *now = value;
        rewriteStoreRequestField(request, field, &now);
        if (now.length && ![now isEqual:value]) [request setValue:now forHTTPHeaderField:field];
    }
    NSData *body = request.HTTPBody;
    if (!body.length) return;
    NSString *chosen = nil;
    NSData *data = rewriteStoreRequestBody(request, body, &chosen);
    if (chosen.length) announceDownloadVersion(chosen);
    if (data != body) {
        request.HTTPBody = data;
        if ([request valueForHTTPHeaderField:@"Content-Length"].length)
            [request setValue:[NSString stringWithFormat:@"%lu", (unsigned long)data.length] forHTTPHeaderField:@"Content-Length"];
    }
}
static void hookPurchaseRequests(void) {
    Class request = objc_getClass("NSMutableURLRequest");
    if (!request) return;
    SEL setValue = sel_registerName("setValue:forHTTPHeaderField:");
    __block IMP oldValue = NULL;
    oldValue = hook(request, sel_getName(setValue), ^void(id self, id value, id field) {
        if ([value isKindOfClass:NSString.class] && [field isKindOfClass:NSString.class]) {
            NSString *text = value;
            rewriteStoreRequestField(self, field, &text);
            value = text;
        }
        ((void (*)(id, SEL, id, id))oldValue)(self, setValue, value, field);
    });
    SEL addValue = sel_registerName("addValue:forHTTPHeaderField:");
    __block IMP oldAdd = NULL;
    oldAdd = hook(request, sel_getName(addValue), ^void(id self, id value, id field) {
        if ([value isKindOfClass:NSString.class] && [field isKindOfClass:NSString.class]) {
            NSString *text = value;
            rewriteStoreRequestField(self, field, &text);
            value = text;
        }
        ((void (*)(id, SEL, id, id))oldAdd)(self, addValue, value, field);
    });
    sMutableRequestHooked = oldValue != NULL || oldAdd != NULL;
    SEL setBody = sel_registerName("setHTTPBody:");
    __block IMP oldBody = NULL;
    oldBody = hook(request, sel_getName(setBody), ^void(id self, id body) {
        NSData *data = body; NSString *chosen = nil;
        if ([body isKindOfClass:NSData.class]) data = rewriteStoreRequestBody(self, body, &chosen);
        if (chosen.length) announceDownloadVersion(chosen);
        ((void (*)(id, SEL, id))oldBody)(self, setBody, data);
        if (data != body && [self valueForHTTPHeaderField:@"Content-Length"].length)
            [self setValue:[NSString stringWithFormat:@"%lu", (unsigned long)data.length] forHTTPHeaderField:@"Content-Length"];
    });
    sBuyBodyHooked = oldBody != NULL;
    // StoreServices may assign the whole header dictionary, or the headers and body before the URL. Recheck the
    // request once each of those pieces is in place; the per-field hooks above only see their own order.
    SEL setAll = sel_registerName("setAllHTTPHeaderFields:");
    __block IMP oldAll = NULL;
    oldAll = hook(request, sel_getName(setAll), ^void(id self, id fields) {
        ((void (*)(id, SEL, id))oldAll)(self, setAll, fields);
        rewriteStoreRequestHeadersAndBody(self);
    });
    SEL setURL = sel_registerName("setURL:");
    __block IMP oldURL = NULL;
    oldURL = hook(request, sel_getName(setURL), ^void(id self, id url) {
        ((void (*)(id, SEL, id))oldURL)(self, setURL, url);
        rewriteStoreRequestHeadersAndBody(self);
    });
    sMutableRequestHooked = sMutableRequestHooked || oldAll != NULL || oldURL != NULL;
}
static void routePurchase(id purchase) {
    NSString *track = nil, *bundle = nil, *minimum = nil;
    NSString *chosen = chosenVersionForPurchase(purchase, &track, &bundle, &minimum);
    if (!chosen.length) return;
    announceDownloadVersion(chosen);
    recordInstallerAction([NSString stringWithFormat:@"%@ purchase-route track=%@ bundle=%@ minimum=%@ chosen=%@\n",
        NSDate.date, track ?: @"?", bundle ?: @"?", minimum ?: @"?", chosen]);
}
static void hookPurchases(void) {
    Class service = objc_getClass("PurchaseService");
    if (!service) return;
    for (NSString *name in @[@"startPurchase:withReplyHandler:", @"processPurchase:withReplyHandler:"]) {
        SEL selector = sel_registerName(name.UTF8String);
        if (!class_getInstanceMethod(service, selector)) continue;
        __block IMP old = NULL;
        old = hook(service, sel_getName(selector), ^void(id self, id purchase, id reply) {
            @autoreleasepool { routePurchase(purchase); }
            ((void (*)(id, SEL, id, id))old)(self, selector, purchase, reply);
        });
        sPurchaseHooked = sPurchaseHooked || old != NULL;
    }
}
#endif

static NSURLRequest *withStoreVersion(NSURLRequest *request) {
    NSString *url = request.URL.absoluteString, *version = storeVersion(), *build = storeBuild();
    const BOOL buy = request.HTTPBody && [url containsString:@"buyProduct"] && [url containsString:@"buy.itunes.apple.com"];
    NSPropertyListFormat format = NSPropertyListXMLFormat_v1_0;
    NSMutableDictionary *body = buy ? [NSPropertyListSerialization propertyListWithData:request.HTTPBody options:NSPropertyListMutableContainers format:&format error:nil] : nil;
    if (![body isKindOfClass:NSDictionary.class]) return withAgentVersion(request, version ?: sRealVersion, build ?: sRealBuild);
#ifdef ENCORE_IOS26
    if (smartBuyRouting()) {
        NSString *track = nil, *bundle = nil, *minimum = nil, *chosen = nil;
        NSMutableDictionary *routing = [body mutableCopy];
        NSDictionary *query = request.URL.query.length ? queryParameters(request.URL.query) : nil;
        for (NSString *key in query) if (!routing[key]) routing[key] = query[key];
        minimum = minimumForBuy(routing, &track, &bundle);
        chosen = chosenVersionForMinimum(minimum);
        if (chosen.length) { version = chosen; build = buildForVersion(chosen); announceDownloadVersion(chosen); }
        recordInstallerAction([NSString stringWithFormat:@"%@ buy-route track=%@ bundle=%@ minimum=%@ chosen=%@ store=%@ bodyKeys=%@\n",
            NSDate.date, track ?: @"?", bundle ?: @"?", minimum ?: @"?", chosen ?: @"(none)",
            version ?: @"-", [[body.allKeys sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@","]]);
    }
#endif
    request = withAgentVersion(request, version ?: sRealVersion, build ?: sRealBuild);
    if (!version.length) return request;
    BOOL changed = NO;
    for (NSString *key in @[@"osVersion", @"mtOsVersion"]) {
        id existing = body[key];
        if (existing && ![existing isEqual:version]) { body[key] = version; changed = YES; }
    }
    for (NSString *key in @[@"osBuildNumber", @"mtOsBuildNumber"]) {
        id existing = body[key];
        if (existing && build.length && ![existing isEqual:build]) { body[key] = build; changed = YES; }
    }
    NSData *data = changed ? [NSPropertyListSerialization dataWithPropertyList:body format:format options:0 error:nil] : nil;
    if (!data) return request;
    NSMutableURLRequest *copy = [request mutableCopy];
    copy.HTTPBody = data;
    [copy setValue:[NSString stringWithFormat:@"%lu", (unsigned long)data.length] forHTTPHeaderField:@"Content-Length"];
    return copy;
}

// iOS 17 sends a request another way: dataTaskPromiseWithRequest: and all others end in the first of these two, and none of them passes the methods that
// iOS 15 and 16 use (read from AppleMediaServices of 17.2.1). The headers can be made in between, so the iOS in them is also set right at the end.
static void hookActivity(Class session) {
    {
        SEL s = sel_registerName("dataTaskWithRequest:signpostID:activity:completionHandler:");
        __block IMP old = NULL;
        old = hook(session, sel_getName(s), ^id(id self, NSURLRequest *request, unsigned long long signpost, id activity, id handler) {
            return ((id (*)(id, SEL, id, unsigned long long, id, id))old)(self, s, withStoreVersion(request), signpost, activity, handler);
        });
    }
    SEL s = sel_registerName("_taskFromSession:request:activity:");
    __block IMP old = NULL;
    old = hook(object_getClass(session), sel_getName(s), ^id(id self, id from, NSURLRequest *request, id activity) {
        if ([request isKindOfClass:NSURLRequest.class]) request = withStoreVersion(request);
        return ((id (*)(id, SEL, id, id, id))old)(self, s, from, request, activity);
    });
}

static void hookStore(void) {
    dlopen("/System/Library/PrivateFrameworks/AppleMediaServices.framework/AppleMediaServices", RTLD_LAZY);
    dlopen("/System/Library/PrivateFrameworks/AppStoreDaemon.framework/AppStoreDaemon", RTLD_LAZY);
    dlopen("/System/Library/PrivateFrameworks/StoreServices.framework/StoreServices", RTLD_LAZY);
    dlopen("/System/Library/PrivateFrameworks/AppleAccount.framework/AppleAccount", RTLD_LAZY);
    dlopen("/System/Library/PrivateFrameworks/iTunesStore.framework/iTunesStore", RTLD_LAZY);
    Class device = object_getClass(objc_getClass("AMSDevice")), session = objc_getClass("AMSURLSession");
    BOOL installed = NO;
    for (NSString *name in @[@"productVersion", @"buildVersion"]) {
        SEL s = NSSelectorFromString(name); const BOOL build = [name isEqual:@"buildVersion"];
        NSString *real = [objc_getClass("AMSDevice") respondsToSelector:s] ? ((id (*)(id, SEL))objc_msgSend)(objc_getClass("AMSDevice"), s) : nil;
        if (build) sRealBuild = [real copy]; else sRealVersion = [real copy];
        __block IMP old = NULL;
        old = hook(device, sel_getName(s), ^id(id self) {
            NSString *newer = build ? storeBuild() : storeVersion();
            return newer ?: ((id (*)(id, SEL))old)(self, s);
        });
        installed = installed || old != NULL;
    }
    {
        Class agentClass = objc_getClass("AMSUserAgent");
        if (agentClass) {
            Class meta = object_getClass(agentClass);
            SEL cached = sel_registerName("cachedUserAgentForBundleIdentifier:");
            __block IMP old = NULL;
            old = hook(meta, sel_getName(cached), ^id(id self, id bundle) {
                if (storeVersion().length) return nil;          // do not keep a User-Agent with the real OS
                return ((id (*)(id, SEL, id))old)(self, cached, bundle);
            });
            sUserAgentHooked = old != NULL;
            SEL cache = sel_registerName("cacheUserAgent:forBundleIdentifier:");
            __block IMP oldCache = NULL;
            oldCache = hook(meta, sel_getName(cache), ^void(id self, id userAgent, id bundle) {
                if (storeVersion().length) return;
                ((void (*)(id, SEL, id, id))oldCache)(self, cache, userAgent, bundle);
            });
        }
    }
    {
        Class infoClass = objc_getClass("AADeviceInfo");
        if (infoClass) {
            SEL s = sel_registerName("clientInfoHeader"); __block IMP old = NULL;
            old = hook(infoClass, sel_getName(s), ^id(id self) {
                NSString *orig = ((id (*)(id, SEL))old)(self, s);
                NSString *version = storeVersion(), *build = storeBuild();
                return version.length && orig.length ? clientInfoWithVersion(orig, version, build) : orig;
            });
            sClientInfoHooked = old != NULL;
        }
    }
#ifdef ENCORE_IOS26
    if (isStoreDaemonProcess()) {
        // The purchase and its download may be run by appstored/appstorecomponentsd/itunesstored, not App Store.app. Their
        // StoreServices code asks Device and SSDevice (and in some paths ISDevice) for the system version.
        for (NSString *className in @[@"Device", @"SSDevice", @"ISDevice"]) {
            Class cls = objc_getClass(className.UTF8String);
            if (!cls) continue;
            for (NSString *name in @[@"productVersion", @"buildVersion"]) {
                SEL s = NSSelectorFromString(name); const BOOL build = [name isEqual:@"buildVersion"];
                __block IMP old = NULL;
                old = hook(cls, sel_getName(s), ^id(id self) {
                    NSString *version = build ? storeBuild() : storeVersion();
                    return version.length ? version : ((id (*)(id, SEL))old)(self, s);
                });
                if ([className isEqual:@"Device"]) sAppStoredDeviceHooked = sAppStoredDeviceHooked || old != NULL;
                else sSSDeviceHooked = sSSDeviceHooked || old != NULL;
            }
        }
    }
    hookPurchaseRequests();
    if (isStoreDaemonProcess()) hookPurchases();
#else
    if (!strcmp(getprogname(), "appstored")) {
        Class appDevice = objc_getClass("Device");
        if (appDevice) {
            SEL s = sel_registerName("productVersion"); __block IMP old = NULL;
            old = hook(appDevice, sel_getName(s), ^id(id self) {
                NSString *version = storeVersion();
                return version.length ? version : ((id (*)(id, SEL))old)(self, s);
            });
            sAppStoredDeviceHooked = old != NULL;
        }
    }
    if (!strcmp(getprogname(), "itunesstored")) {
        Class legacy = objc_getClass("SSDevice");
        if (legacy) {
            SEL s = sel_registerName("productVersion"); __block IMP old = NULL;
            old = hook(legacy, sel_getName(s), ^id(id self) {
                NSString *version = storeVersion();
                return version.length ? version : ((id (*)(id, SEL))old)(self, s);
            });
            sSSDeviceHooked = old != NULL;
        }
    }
#endif
    if (!strcmp(getprogname(), "AppStore")) {
        Class request = objc_getClass("NSMutableURLRequest");
        if (request) {
            SEL ua = sel_registerName("ams_addUserAgentHeaderFromClient:"); __block IMP oldUA = NULL;
            oldUA = hook(request, sel_getName(ua), ^void(id self, id client) {
                ((void (*)(id, SEL, id))oldUA)(self, ua, client);
                rewriteStoreRequestHeaders(self);
            });
            SEL info = sel_registerName("ams_addMMeClientInfoAndDeviceHeaders"); __block IMP oldInfo = NULL;
            oldInfo = hook(request, sel_getName(info), ^void(id self) {
                ((void (*)(id, SEL))oldInfo)(self, info);
                rewriteStoreRequestHeaders(self);
            });
            sRequestHeaderHooked = oldUA != NULL || oldInfo != NULL;
        }
    }
    {
        SEL s = sel_registerName("dataTaskWithRequest:completionHandler:");
        __block IMP old = NULL;
        old = hook(session, sel_getName(s), ^id(id self, NSURLRequest *request, id handler) {
            return ((id (*)(id, SEL, id, id))old)(self, s, withStoreVersion(request), handler);
        });
    }
    {
        SEL s = sel_registerName("dataTaskWithRequest:");
        __block IMP old = NULL;
        old = hook(session, sel_getName(s), ^id(id self, NSURLRequest *request) {
            return ((id (*)(id, SEL, id))old)(self, s, withStoreVersion(request));
        });
    }
    hookActivity(session);
    sStoreHooked = installed;
}

// ------------------------------------------------------------------------------------------------- list of updates

// appstored keeps the updates it was given, and tells Apple that those are installed. Apple then has nothing newer to send, and what it does not
// send stays: after the version appstored reports for update lists changes (for example from a list an older package saved), updates for the other
// iOS version were offered for good, however often the list was asked for. So the updates that wait are forgotten when the version that Apple is
// told has changed. Not those that are being installed (another state), nor what was installed (1). (px86/Encore-Lite 0.5.7.)
static int forgetUpdates(const char *path) {
    sqlite3 *db = NULL; int forgotten = -1;
    if (sqlite3_open_v2(path, &db, SQLITE_OPEN_READWRITE, NULL) == SQLITE_OK) {
        sqlite3_busy_timeout(db, 3000);
        for (NSString *table in @[@"app_updates", @"mapi_app_update"]) {        // the second has what the newer kind of request brings
            NSString *sql = [NSString stringWithFormat:@"DELETE FROM %@ WHERE update_state = 0", table];
            if (sqlite3_exec(db, sql.UTF8String, NULL, NULL, NULL) == SQLITE_OK) forgotten = MAX(forgotten, 0) + sqlite3_changes(db);
        }
    }
    sqlite3_close(db);
    return forgotten;                   // -1: it is not the one with the updates
}
static void forgetOldUpdates(void) {
    NSString *const key = @"EncoreLiteListVersion", *now = storeVersion() ?: sRealVersion;
    @synchronized (key) {
        if (!now.length || [[NSUserDefaults.standardUserDefaults stringForKey:key] isEqual:now]) return;
        int forgotten = -1; char path[MAXPATHLEN];
        // Its folder has a different name on every phone, but appstored has it open.
        for (int fd = 3; fd < 512 && forgotten < 0; fd++)
            if (!fcntl(fd, F_GETPATH, path) && strstr(path, "/Persistence/") && !strcmp(path + strlen(path) - 3, ".db")) forgotten = forgetUpdates(path);
        os_log(OS_LOG_DEFAULT, "EncoreInstaller: the store is told iOS %{public}@ now, %d waiting updates forgotten", now, forgotten);
        if (forgotten >= 0) [NSUserDefaults.standardUserDefaults setObject:now forKey:key];
    }
}
// Whoever asks for a new list: the App Store the first, the control app the second.
static void hookUpdates(void) {
    for (NSArray<NSString *> *place in @[@[@"UpdatesService", @"reloadFromServerWithReplyHandler:"], @[@"SoftwareUpdateListener", @"reloadFromServerWithCompletionBlock:"]]) {
        SEL s = NSSelectorFromString(place[1]);
        __block IMP old = NULL;
        old = hook(NSClassFromString(place[0]), sel_getName(s), ^(id self, id reply) {
            @autoreleasepool {
#ifdef ENCORE_IOS26
                clearDownloadVersion();       // a list must always be fetched at the 18.7 baseline
#endif
                forgetOldUpdates();
            }
            ((void (*)(id, SEL, id))old)(self, s, reply);
        });
    }
    {   // iOS 17's App Store asks here, with the apps of the account.
        SEL s = sel_registerName("executeQueryForUpdatesReloadingFromServer:withReplyHandler:");
        __block IMP old = NULL;
        old = hook(objc_getClass("LibraryService"), sel_getName(s), ^(id self, BOOL reload, id reply) {
            if (reload) @autoreleasepool {
#ifdef ENCORE_IOS26
                clearDownloadVersion();       // a list must always be fetched at the 18.7 baseline
#endif
                forgetOldUpdates();
            }
            ((void (*)(id, SEL, BOOL, id))old)(self, s, reload, reply);
        });
    }
}

// ------------------------------------------------------------------------------------------------- store pages

static NSInteger number(id value) {     // a JSValue
    SEL s = sel_registerName("toInt32");
    if ([value respondsToSelector:s]) return ((int32_t (*)(id, SEL))objc_msgSend)(value, s);
    return [value respondsToSelector:@selector(integerValue)] ? [value integerValue] : NSIntegerMax;
}

// The scripts behind the store's pages ask the host whether the system is new enough for an app, and put a banner on its
// page when it is not. Only they get the newer answer: the App Store's own code goes on seeing the real version.
static void hookPages(void) {
    dlopen("/System/Library/PrivateFrameworks/JetEngine.framework/JetEngine", RTLD_LAZY);
    SEL s = sel_registerName("isOSAtLeast:::");
    __block IMP old = NULL;
    old = hook(objc_getClass("JetEngine.JSHostObject"), sel_getName(s), ^BOOL(id self, id major, id minor, id patch) {
        if (((BOOL (*)(id, SEL, id, id, id))old)(self, s, major, minor, patch)) return YES;
        NSArray<NSString *> *newest = [pageVersion() componentsSeparatedByString:@"."];
        if (newest.count < 2) return NO;
        const NSInteger wantedMajor = number(major), wantedMinor = number(minor), wantedPatch = number(patch);
        const NSInteger newestMajor = newest[0].integerValue, newestMinor = newest[1].integerValue;
        const NSInteger newestPatch = newest.count > 2 ? newest[2].integerValue : 0;
        if (wantedMajor != newestMajor) return wantedMajor < newestMajor;
        if (wantedMinor != newestMinor) return wantedMinor < newestMinor;
        return wantedPatch <= newestPatch;
    });
    sPagesHooked = old != NULL;
}

// What the App Store's processes were actually given. The control app includes this file in Export Logs.
// App Store/appstored/installd may not be allowed to write /private/var/tmp, so each process writes to a
// single cached path in its own Caches directory (the root daemon collects those for Export Logs).
static NSString *installerStatusName(void) {
    const char *process = getprogname(); NSMutableString *name = [NSMutableString string];
    for (const char *p = process ?: "process"; *p; p++)
        if ((*p >= 'A' && *p <= 'Z') || (*p >= 'a' && *p <= 'z') || (*p >= '0' && *p <= '9') || *p == '.' || *p == '_') [name appendFormat:@"%c", *p];
        else [name appendString:@"_"];
    return [NSString stringWithFormat:@"encore-installer-status-%@.log", name];
}
static void recordInstallerAction(NSString *line) {
    os_log(OS_LOG_DEFAULT, "EncoreInstaller: %{private}@", line);
    static NSString *path;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *dir = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject;
        if (dir.length) path = [dir stringByAppendingPathComponent:installerStatusName()];
    });
    if (!path) return;
    @synchronized (path) {
        int fd = open(path.fileSystemRepresentation, O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK, 0600);
        if (fd < 0) return;
        struct stat st;
        if (!fstat(fd, &st) && S_ISREG(st.st_mode) && st.st_uid == geteuid() && st.st_nlink == 1 && !fchmod(fd, 0600)) {
            if (st.st_size > 262144) (void)ftruncate(fd, 0);
            const char *text = line.UTF8String;
            size_t left = text ? strlen(text) : 0;
            while (left) {
                ssize_t n = write(fd, text, left);
                if (n < 0 && errno == EINTR) continue;
                if (n <= 0) break;
                text += n; left -= (size_t)n;
            }
        }
        close(fd);
    }
}
static void reportState(const char *where) {
    NSString *line = [NSString stringWithFormat:@"%@ %s uid=%d enabled=%d page=%@ store=%@ pagesHook=%d storeHook=%d uaHook=%d aaHook=%d devHook=%d ssHook=%d reqHook=%d mreqHook=%d bodyHook=%d purchaseHook=%d validationHook=%d os=%@\n",
        NSDate.date, where, (int)getuid(), enabled(),
        pageVersion() ?: @"-", storeVersion() ?: @"-", sPagesHooked, sStoreHooked,
        sUserAgentHooked, sClientInfoHooked, sAppStoredDeviceHooked, sSSDeviceHooked, sRequestHeaderHooked,
        sMutableRequestHooked, sBuyBodyHooked, sPurchaseHooked, sValidationHooked,
        NSProcessInfo.processInfo.operatingSystemVersionString];
    recordInstallerAction(line);
}

// ------------------------------------------------------------------------------------------------- TestFlight

// Only TestFlight and its bundled frameworks should see the newer OS. UIKit and other system
// callers still need the real version, as do compiler availability checks.
static BOOL testFlightCaller(const void *address) {
    Dl_info info;
    return dladdr(address, &info) && info.dli_fname &&
        (strstr(info.dli_fname, "/TestFlight.app/") || strstr(info.dli_fname, "/TestFlightCore.framework/")) && enabled();
}

static const NSOperatingSystemVersion betaOS = {18, 7, 0};
static IMP realOS, realOSString, realAtLeast, realDeviceVersion;

static NSOperatingSystemVersion betaVersion(id self, SEL cmd) {
    if (testFlightCaller(__builtin_return_address(0))) return betaOS;
    return ((NSOperatingSystemVersion (*)(id, SEL))realOS)(self, cmd);
}

static NSString *betaVersionString(id self, SEL cmd) {
    if (testFlightCaller(__builtin_return_address(0))) return @"Version 18.7 (Build 22H20)";
    return ((NSString *(*)(id, SEL))realOSString)(self, cmd);
}

static BOOL betaAtLeast(id self, SEL cmd, NSOperatingSystemVersion wanted) {
    if (!testFlightCaller(__builtin_return_address(0)))
        return ((BOOL (*)(id, SEL, NSOperatingSystemVersion))realAtLeast)(self, cmd, wanted);
    if (wanted.majorVersion != betaOS.majorVersion) return wanted.majorVersion < betaOS.majorVersion;
    if (wanted.minorVersion != betaOS.minorVersion) return wanted.minorVersion < betaOS.minorVersion;
    return wanted.patchVersion <= betaOS.patchVersion;
}

static NSString *betaDeviceVersion(id self, SEL cmd) {
    if (testFlightCaller(__builtin_return_address(0))) return @"18.7";
    return ((NSString *(*)(id, SEL))realDeviceVersion)(self, cmd);
}

// Use direct IMPs so the return address above belongs to the caller, not a block trampoline.
static IMP replaceVersion(Class cls, SEL selector, IMP replacement) {
    Method method = cls ? class_getInstanceMethod(cls, selector) : NULL;
    return method ? method_setImplementation(method, replacement) : NULL;
}

static void hookTestFlight(void) {
    Class process = object_getClass(NSProcessInfo.processInfo);
    realOS = replaceVersion(process, @selector(operatingSystemVersion), (IMP)betaVersion);
    realOSString = replaceVersion(process, @selector(operatingSystemVersionString), (IMP)betaVersionString);
    realAtLeast = replaceVersion(process, @selector(isOperatingSystemAtLeastVersion:), (IMP)betaAtLeast);
    realDeviceVersion = replaceVersion(objc_getClass("UIDevice"), sel_registerName("systemVersion"), (IMP)betaDeviceVersion);

    dlopen("/System/Library/PrivateFrameworks/AppleMediaServices.framework/AppleMediaServices", RTLD_LAZY);
    Class device = object_getClass(objc_getClass("AMSDevice"));
    for (NSArray *pair in @[@[@"productVersion", @"18.7"], @[@"buildVersion", @"22H20"]]) {
        SEL s = NSSelectorFromString(pair[0]);
        NSString *value = pair[1];
        __block IMP old = NULL;
        old = hook(device, sel_getName(s), ^id(id self) { return enabled() ? value : ((id (*)(id, SEL))old)(self, s); });
    }
}

#ifdef ENCORE_IOS26
// The App Store process itself also asks UIKit and Foundation how new the system is (the page script is not the only
// check on iOS 17). Its own code sees the same 27.2.1 that the pages and the buy requests carry; hermes v5 is bundled,
// so no saved FairPlay credential is needed (a signed-in App Store account is still required when encore-patch decrypts
// a 26+ app). It is the App Store process only; apps and other daemons are untouched.
static const NSOperatingSystemVersion appStoreOS = {27, 2, 1};
static IMP realStoreOS, realStoreOSString, realStoreAtLeast, realStoreDeviceVersion;
static BOOL appStoreReportsNewer(const void *caller) {
    Dl_info info;
    return caller && dladdr(caller, &info) && info.dli_fname && strstr(info.dli_fname, "/AppStore.app/") &&
           [pageVersion() isEqual:kNewestVersion];
}
static NSOperatingSystemVersion appStoreVersion(id self, SEL cmd) {
    if (appStoreReportsNewer(__builtin_return_address(0))) return appStoreOS;
    return ((NSOperatingSystemVersion (*)(id, SEL))realStoreOS)(self, cmd);
}
static NSString *appStoreVersionString(id self, SEL cmd) {
    if (appStoreReportsNewer(__builtin_return_address(0))) return [NSString stringWithFormat:@"Version %@ (Build %@)", kNewestVersion, kNewestBuild];
    return ((NSString *(*)(id, SEL))realStoreOSString)(self, cmd);
}
static BOOL appStoreAtLeast(id self, SEL cmd, NSOperatingSystemVersion wanted) {
    if (!appStoreReportsNewer(__builtin_return_address(0))) return ((BOOL (*)(id, SEL, NSOperatingSystemVersion))realStoreAtLeast)(self, cmd, wanted);
    if (wanted.majorVersion != appStoreOS.majorVersion) return wanted.majorVersion < appStoreOS.majorVersion;
    if (wanted.minorVersion != appStoreOS.minorVersion) return wanted.minorVersion < appStoreOS.minorVersion;
    return wanted.patchVersion <= appStoreOS.patchVersion;
}
static NSString *appStoreDeviceVersion(id self, SEL cmd) {
    if (appStoreReportsNewer(__builtin_return_address(0))) return kNewestVersion;
    return ((NSString *(*)(id, SEL))realStoreDeviceVersion)(self, cmd);
}
static void hookAppStoreVersion(void) {
    Class process = object_getClass(NSProcessInfo.processInfo);
    realStoreOS = replaceVersion(process, @selector(operatingSystemVersion), (IMP)appStoreVersion);
    realStoreOSString = replaceVersion(process, @selector(operatingSystemVersionString), (IMP)appStoreVersionString);
    realStoreAtLeast = replaceVersion(process, @selector(isOperatingSystemAtLeastVersion:), (IMP)appStoreAtLeast);
    realStoreDeviceVersion = replaceVersion(objc_getClass("UIDevice"), sel_registerName("systemVersion"), (IMP)appStoreDeviceVersion);
}
#endif

__attribute__((constructor)) static void start(void) {
    // Nothing at all while the App Store is still being loaded: EncoreStore.m says why.
    if (!strcmp(getprogname(), "AppStore")) {
        dispatch_async(dispatch_get_main_queue(), ^{
            const NSInteger major = NSProcessInfo.processInfo.operatingSystemVersion.majorVersion;
            if (major == 16
#ifdef ENCORE_IOS26
                || major == 17
#endif
            ) {
                hookPages();
#ifdef ENCORE_IOS26
                // The App Store's own code also asks AppleMediaServices how new the phone is; without this, iOS 26 apps
                // still show their banner and a download is refused even when the page script thinks the system is new.
                hookStore();
                hookAppStoreVersion();
#endif
                reportState("AppStore");
            }
        });
        return;
    }
    @autoreleasepool {
        // iOS 17.0 has the same methods with the same types, except the one about conflicts, which hook() then leaves out.
        const NSInteger major = NSProcessInfo.processInfo.operatingSystemVersion.majorVersion;
        if (major != 16 && major != 17) return;
        if (!strcmp(getprogname(), "TestFlight")) {
            if (major == 16 && [NSBundle.mainBundle.bundleIdentifier isEqual:@"com.apple.TestFlight"]) hookTestFlight();
            return;
        }
        const char *process = getprogname();
        const BOOL storeDaemon = !strcmp(process, "appstored") || !strcmp(process, "appstorecomponentsd") || !strcmp(process, "itunesstored");
        if (strcmp(process, "appstorecomponentsd") && strcmp(process, "itunesstored")) hookInstaller();
        if (storeDaemon) {
#ifdef ENCORE_IOS26
            listenForDownloadVersions();
#endif
            hookStore();
        }
        if (!strcmp(process, "appstored")) hookUpdates();
        reportState(process);
        os_log(OS_LOG_DEFAULT, "EncoreInstaller: loaded in %{public}s", process);
    }
}

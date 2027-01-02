// Encore Lite: the app that controls Encore Lite on the phone.
//
//   App Store compatibility   always on: EncoreInstaller reports the store versions it chooses for each app (no switch)
//   Update patches automatically   while off, patched apps wait for the user after an update of Encore Lite
//   Apps                      those that need a newer iOS and what became of them, with Patch and Restore for each
//   Live Log                  what encore-patch and its decryption helper write, as they write it
//   Credentials               the gear at the top right lists and manages the saved FairPlay credentials, which are only
//                             for apps below iOS 26. iOS 26+ apps are decrypted automatically by the bundled hermes
//                             decryptor, with the signed-in App Store account (the first use may need network)
//   Stored Files              the App Store files that encore-patch keeps to restore an app, and its temporary folders
//   Clear Logs                empties those logs
//   Recent Crashes            what ended the listed apps, from the crash reports
//   Export Logs               one zip of Encore's logs and the crash reports that concern it
//
// It runs as mobile and changes no app itself. encore-patch says what there is in files (report in patcher/main.mm) and does what this
#import <UIKit/UIKit.h>
#import <UserNotifications/UserNotifications.h>
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/utsname.h>
#include <unistd.h>
#include <zlib.h>
#import "../Localization.h"
#import "../FairPlayCredentials.h"
#include <dlfcn.h>
#include <objc/message.h>

static void presentCredentials(UIViewController *from);       // CredentialsController, below

// Built with ENCORE_SYSTEM=17 for the package of iOS 17.0 (tweak/ios17): there an app is patched only when somebody asks here.
#ifndef ENCORE_SYSTEM
#define ENCORE_SYSTEM 16
#endif
static const BOOL kOnlyAsked = ENCORE_SYSTEM >= 17;

// For the standard iOS 17 build: a working app is only replaced by a version for a newer iOS if it has a file of its name, for a day
// (installer/EncoreInstaller.m). The iOS 26 extended build installs those updates automatically and adapts them afterwards.
static NSString *allowedFile(NSString *identifier) { return [@"/private/var/tmp/encore-update." stringByAppendingString:identifier]; }
static NSString *const kExports = @"/private/var/tmp/encore-exports";       // exportApp in patcher/main.mm
static NSString *const kCrashes = @"/private/var/mobile/Library/Logs/CrashReporter";
static NSString *const kChoices = @"/private/var/tmp/encore-choices";       // read by serveRequests in patcher/main.mm

// ---- places -----------------------------------------------------------------

// The daemon's logs and state are in the jailbreak's folder: none on rootful, /var/jb on rootless, and on RootHide one with a new name
// after each jailbreak. This app is in it (<root>/Applications/EncoreLite.app), so it knows the name.
static NSString *rootHideRoot(void) {
    NSString *path = NSBundle.mainBundle.bundlePath, *below = @"/Applications/EncoreLite.app";
    return [path containsString:@"/.jbroot-"] && [path hasSuffix:below] ? [path substringToIndex:path.length - below.length] : nil;
}
static BOOL rootless(void) { struct stat st; return !rootHideRoot() && !stat("/var/jb", &st) && S_ISDIR(st.st_mode); }
static NSString *jailbreakPath(NSString *path) { return [(rootHideRoot() ?: rootless() ? @"/var/jb" : @"") stringByAppendingString:path]; }
static NSString *jailbreakName(void) { return rootHideRoot() ? @"RootHide" : rootless() ? @"rootless" : @"rootful"; }
static NSString *stateFolder(void) {                    // kState in patcher/main.mm
#ifdef ENCORE_TEST_STATE
    return @ENCORE_TEST_STATE;
#else
    return rootless() ? @"/var/root/Library/encore-lite" : jailbreakPath(@"/var/lib/encore-lite");
#endif
}
static BOOL openApp(NSString *identifier) {
    id workspace = ((id (*)(id, SEL))objc_msgSend)(NSClassFromString(@"LSApplicationWorkspace"), NSSelectorFromString(@"defaultWorkspace"));
    return ((BOOL (*)(id, SEL, id))objc_msgSend)(workspace, NSSelectorFromString(@"openApplicationWithBundleID:"), identifier);
}
static NSString *stateFile(NSString *name) { return [stateFolder() stringByAppendingPathComponent:name]; }
static NSArray<NSString *> *logFiles(void) { return @[jailbreakPath(@"/var/log/encore-patch.log"), jailbreakPath(@"/var/log/encore-decrypt.log"), @"/private/var/tmp/encore-installer-status.log"]; }

static NSString *packageVersion(void) {
    static NSString *version; static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *status = [NSString stringWithContentsOfFile:jailbreakPath(@"/var/lib/dpkg/status") encoding:NSUTF8StringEncoding error:nil];
        for (NSString *package in [status componentsSeparatedByString:@"\n\n"]) {
            NSArray *lines = [package componentsSeparatedByString:@"\n"];
            if (![lines containsObject:kOnlyAsked ? @"Package: dev.px86.encore-lite17" : @"Package: dev.px86.encore-lite"]) continue;
            for (NSString *line in lines) if ([line hasPrefix:@"Version: "]) version = [line substringFromIndex:9];
        }
        version = version ?: NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"];
    });
    return version;
}

// ---- what encore-patch says -------------------------------------------------

#include "CrashDetails.h"
static NSArray<NSDictionary *> *appList(void) { return [NSArray arrayWithContentsOfFile:stateFile(@"status.plist")]; }
static NSDictionary *workingNow(void) {
    NSDictionary *w = [NSDictionary dictionaryWithContentsOfFile:stateFile(@"working.plist")];
    pid_t pid = [w[@"pid"] intValue];
    return pid > 0 && !(kill(pid, 0) && errno == ESRCH) ? w : nil;          // left behind by a run that was cut off
}
// nil, or why it could not be asked.
static NSString *ask(NSString *identifier, NSString *action) {
    NSString *folder = kChoices, *path = [folder stringByAppendingPathComponent:identifier];
    mkdir(folder.fileSystemRepresentation, 0777);                       // encore-patch makes it; in case it has not run yet
    NSString *temporary = [folder stringByAppendingPathComponent:[@"." stringByAppendingString:identifier]]; NSError *error;
    if (![action writeToFile:temporary atomically:NO encoding:NSUTF8StringEncoding error:&error]) return error.localizedDescription;
    return rename(temporary.fileSystemRepresentation, path.fileSystemRepresentation) ? @(strerror(errno)) : nil;
}

// launchd starts encore-patch when something changes in that folder. It writes a new list then: it may have missed an app.
static void askForList(void) {
    NSString *file = [kChoices stringByAppendingPathComponent:@".list"];
    mkdir(kChoices.fileSystemRepresentation, 0777);
    int fd = open(file.fileSystemRepresentation, O_CREAT | O_WRONLY | O_CLOEXEC | O_NOFOLLOW, 0644);
    if (fd >= 0) { close(fd); unlink(file.fileSystemRepresentation); }
}

// While this file exists encore-patch leaves patched apps as they are until asked (kManual there). It watches the folder, so a change
// starts it.
static NSString *manualFile(void) { return [kChoices stringByAppendingPathComponent:@".manual"]; }
static BOOL updatesByItself(void) { return !kOnlyAsked && access(manualFile().fileSystemRepresentation, F_OK) != 0; }

// Takes the requests that have ended out of `asked`, and says why the last of them failed. nil if none ended, "" without a failure.
static NSString *settle(NSMutableDictionary<NSString *, NSDate *> *asked) {
    if (!asked.count) return nil;
    NSDictionary *results = [NSDictionary dictionaryWithContentsOfFile:stateFile(@"result.plist")]; NSString *said = nil;
    for (NSString *identifier in asked.allKeys) {
        NSDictionary *result = results[identifier];
        NSDate *ended = [result isKindOfClass:NSDictionary.class] ? result[@"date"] : nil;
        // The file has whole seconds.
        if (![ended isKindOfClass:NSDate.class] || ended.timeIntervalSince1970 < floor(asked[identifier].timeIntervalSince1970)) continue;
        [asked removeObjectForKey:identifier];
        if (text(result[@"error"]).length || !said) said = text(result[@"error"]);
    }
    return ELReason(said);
}

// ---- permission for the network ---------------------------------------------
// (px86 Encore-Lite 0.5.4.) iOS keeps for each app whether it may use Wi-Fi and mobile data. Some iPhones, such as those
// made for mainland China, start with "no" and ask when an app is opened, but never for one that a jailbreak installed:
// this app could not reach the App Store. And iOS forgets the answer each time the app is registered, which every update
// of the package does, and Sileo once more after it. So this app allows itself both when it is opened for the first time
// after that. What is chosen in Settings later stays.
static NSString *const kMayUse = @"kCTCellularDataUsagePolicyAlwaysAllow";
static CFTypeRef telephony(void) {
    void *handle = dlopen("/System/Library/Frameworks/CoreTelephony.framework/CoreTelephony", RTLD_LAZY);
    if (!handle) return NULL;
    CFTypeRef (*connect)(CFAllocatorRef, void *, void *) = dlsym(handle, "_CTServerConnectionCreate");
    return connect ? connect(NULL, NULL, NULL) : NULL;
}
static NSDictionary *networkPolicy(void) {
    CFTypeRef server = telephony(); CFDictionaryRef policy = NULL;         // first: it loads the library
    int64_t (*copy)(CFTypeRef, CFStringRef, CFDictionaryRef *) = dlsym(RTLD_DEFAULT, "_CTServerConnectionCopyCellularUsagePolicy");
    if (server && copy) copy(server, (__bridge CFStringRef)NSBundle.mainBundle.bundleIdentifier, &policy);
    if (server) CFRelease(server);
    return CFBridgingRelease(policy);
}
static NSString *networkState(void) {                   // for the logs
    NSDictionary *policy = networkPolicy();
    if (!policy) return @"unknown";
    NSString *(^say)(NSString *) = ^(NSString *key) { return [policy[key] isEqual:kMayUse] ? @"allowed" : [NSString stringWithFormat:@"blocked (%@)", policy[key]]; };
    return [NSString stringWithFormat:@"Wi-Fi %@, mobile data %@", say(@"kCTWiFiDataUsagePolicy"), say(@"kCTCellularDataUsagePolicy")];
}
// Says whether it gave the permission just now.
static BOOL allowNetwork(void) {
    NSString *const key = @"networkAllowed", *identifier = NSBundle.mainBundle.bundleIdentifier;
    id proxy = ((id (*)(id, SEL, id))objc_msgSend)(NSClassFromString(@"LSApplicationProxy"), NSSelectorFromString(@"applicationProxyForIdentifier:"), identifier);
    NSDate *registered = [proxy respondsToSelector:NSSelectorFromString(@"registeredDate")] ? [proxy valueForKey:@"registeredDate"] : nil;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if (registered && [[defaults objectForKey:key] isEqual:registered]) return NO;
    CFTypeRef server = telephony();
    int64_t (*set)(CFTypeRef, CFStringRef, CFDictionaryRef) = dlsym(RTLD_DEFAULT, "_CTServerConnectionSetCellularUsagePolicy");
    const BOOL done = server && set && !set(server, (__bridge CFStringRef)identifier,
                                            (__bridge CFDictionaryRef)@{@"kCTCellularDataUsagePolicy": kMayUse, @"kCTWiFiDataUsagePolicy": kMayUse});
    if (server) CFRelease(server);
    if (done && registered) [defaults setObject:registered forKey:key];         // otherwise again next time
    return done;
}

// ---- files as switches ------------------------------------------------------

// App Store compatibility has no switch: the installer always chooses each app's store version. Only the update
// permission file (allowedFile, standard build) and the manual-updates marker are still files.
static NSString *setSwitch(NSString *file, BOOL on) {
    if (on) return unlink(file.fileSystemRepresentation) && errno != ENOENT ? @(strerror(errno)) : nil;
    int fd = open(file.fileSystemRepresentation, O_CREAT | O_WRONLY | O_CLOEXEC | O_NOFOLLOW, 0644);
    if (fd < 0) return @(strerror(errno));
    close(fd); return nil;
}

// ---- zip writer -------------------------------------------------------------
@interface Zip : NSObject
- (void)add:(NSString *)name data:(NSData *)data;
- (NSData *)finish;
@end
@implementation Zip {
    NSMutableData *_out;
    NSMutableArray *_central;
}
- (instancetype)init { if ((self = [super init])) { _out = [NSMutableData data]; _central = [NSMutableArray array]; } return self; }
static void put16(NSMutableData *d, uint16_t v) { [d appendBytes:&v length:2]; }
static void put32(NSMutableData *d, uint32_t v) { [d appendBytes:&v length:4]; }
- (void)add:(NSString *)name data:(NSData *)data {
    NSData *nameData = [name dataUsingEncoding:NSUTF8StringEncoding];
    if (!nameData.length || nameData.length > UINT16_MAX) return;
    if (!data) data = [NSData data];
    uint32_t crc = (uint32_t)crc32(0, data.bytes, (uInt)data.length);
    // deflate (raw) with libz; fall back to stored if init fails or deflate overflows
    int method = 0; NSData *body = data;
    NSMutableData *comp = [NSMutableData dataWithLength:data.length + 64];
    z_stream s = {0};
    if (comp && deflateInit2(&s, Z_BEST_COMPRESSION, Z_DEFLATED, -15, 8, Z_DEFAULT_STRATEGY) == Z_OK) {
        s.next_in = (Bytef *)data.bytes; s.avail_in = (uInt)data.length;
        s.next_out = (Bytef *)comp.mutableBytes; s.avail_out = (uInt)comp.length;
        if (deflate(&s, Z_FINISH) == Z_STREAM_END) { comp.length = s.total_out; method = 8; body = comp; }
        deflateEnd(&s);
    }
    uint32_t offset = (uint32_t)_out.length;
    put32(_out, 0x04034b50); put16(_out, 20); put16(_out, 0); put16(_out, method);
    put16(_out, 0); put16(_out, 0x21); put32(_out, crc);
    put32(_out, (uint32_t)body.length); put32(_out, (uint32_t)data.length);
    put16(_out, (uint16_t)nameData.length); put16(_out, 0);
    [_out appendData:nameData]; [_out appendData:body];
    NSMutableData *c = [NSMutableData data];
    put32(c, 0x02014b50); put16(c, 20); put16(c, 20); put16(c, 0); put16(c, method);
    put16(c, 0); put16(c, 0x21); put32(c, crc);
    put32(c, (uint32_t)body.length); put32(c, (uint32_t)data.length);
    put16(c, (uint16_t)nameData.length); put16(c, 0); put16(c, 0); put16(c, 0); put16(c, 0);
    put32(c, 0); put32(c, offset); [c appendData:nameData];
    [_central addObject:c];
}
- (NSData *)finish {
    uint32_t start = (uint32_t)_out.length, size = 0;
    for (NSData *c in _central) { [_out appendData:c]; size += (uint32_t)c.length; }
    put32(_out, 0x06054b50); put16(_out, 0); put16(_out, 0);
    put16(_out, (uint16_t)_central.count); put16(_out, (uint16_t)_central.count);
    put32(_out, size); put32(_out, start); put16(_out, 0);
    return _out;
}
@end

// ---- logs -------------------------------------------------------------------

// A crash report is a line of JSON about it, then JSON with the rest.
static NSDictionary *reportHead(NSData *report) {
    const char *end = report.length ? memchr(report.bytes, '\n', report.length) : NULL;
    if (!end) return nil;
    NSDictionary *head = [NSJSONSerialization JSONObjectWithData:[report subdataWithRange:NSMakeRange(0, (NSUInteger)(end - (const char *)report.bytes))] options:0 error:nil];
    return [head isKindOfClass:NSDictionary.class] ? head : nil;
}
static NSString *processOf(NSDictionary *head) { return text(head[@"app_name"]).length ? text(head[@"app_name"]) : text(head[@"name"]); }
// The listed app the report is about, or one of whose extensions it is about.
static NSDictionary *appOf(NSDictionary *head, NSArray<NSDictionary *> *apps) {
    NSString *identifier = text(head[@"bundleID"]);
    for (NSDictionary *app in apps) {
        NSString *own = text(app[@"id"]);
        if (own.length && ([identifier isEqual:own] || [identifier hasPrefix:[own stringByAppendingString:@"."]])) return app;
    }
    return nil;
}
// Crash reports of the listed apps and their extensions, and of what Encore is part of. Not those of other apps: the zip gets shared.
static BOOL concerns(NSData *report, NSArray<NSDictionary *> *apps) {
    NSDictionary *head = reportHead(report);
    if (!head) return NO;
    if ([@[@"encore-patch", @"decrypt", @"EncoreLite", @"SpringBoard", @"installd", @"appstored", @"AppStore"] containsObject:processOf(head)]) return YES;
    if ([text(head[@"bug_type"]) isEqual:@"298"]) return YES;        // memory was short: that also ends encore-patch
    NSString *identifier = text(head[@"bundleID"]);
    if (!apps) return identifier.length && ![identifier hasPrefix:@"com.apple."];      // encore-patch has not made its list: it may be the problem
    return appOf(head, apps) != nil;
}
// The reports of the last week, the newest first.
static NSArray<NSDictionary *> *recentReports(void) {
    NSMutableArray<NSDictionary *> *reports = [NSMutableArray array]; NSFileManager *fm = NSFileManager.defaultManager;
    for (NSString *name in [fm contentsOfDirectoryAtPath:kCrashes error:nil]) {
        if (![name.pathExtension isEqual:@"ips"]) continue;
        // Reports of battery and disk use are no crashes and would take the place of some.
        if ([name containsString:@"_resource-"] && ![name hasPrefix:@"decrypt."] && ![name hasPrefix:@"encore-patch."]) continue;
        NSString *path = [kCrashes stringByAppendingPathComponent:name];
        NSDate *date = [fm attributesOfItemAtPath:path error:nil].fileModificationDate;
        if (date.timeIntervalSinceNow > -7 * 86400 && date) [reports addObject:@{@"path": path, @"date": date}];
    }
    [reports sortUsingDescriptors:@[[NSSortDescriptor sortDescriptorWithKey:@"date" ascending:NO]]];
    return reports;
}

// ---- crashes ----------------------------------------------------------------

// What ended the process, in a line or two, and then where: the frames of the thread that did.
static NSString *causeOf(NSData *report, NSString **frames) {
    NSDictionary *body = reportBody(report);
    NSArray *images = list(body[@"usedImages"]);
    NSArray *stack = list(body[@"lastExceptionBacktrace"]);          // where an Objective-C exception was thrown
    if (!stack.count) stack = list(dictionary(entry(list(body[@"threads"]), body[@"faultingThread"]))[@"frames"]);
    NSMutableString *lines = [NSMutableString string]; NSUInteger number = 0;
    for (id each in stack) {
        NSDictionary *frame = dictionary(each), *image = dictionary(entry(images, frame[@"imageIndex"]));
        NSString *symbol = text(frame[@"symbol"]);
        [lines appendFormat:@"%2lu  %@  %@\n", (unsigned long)number, text(image[@"name"]).length ? text(image[@"name"]) : @"???",
            symbol.length ? symbol : [NSString stringWithFormat:@"+%#llx", [frame[@"imageOffset"] unsignedLongLongValue]]];
        if (++number == 20) break;
    }
    if (frames) *frames = lines;
    // Something dyld missed, then what a library said as it gave up, then the kind of fault.
    NSDictionary *termination = dictionary(body[@"termination"]), *exception = dictionary(body[@"exception"]);
    NSString *privacy = privacyDetail(termination);
    if (privacy) return privacy;
    if ([text(termination[@"namespace"]) isEqual:@"DYLD"]) {
        NSArray *reasons = list(termination[@"reasons"]).count ? list(termination[@"reasons"]) : list(termination[@"details"]);
        NSString *first = text(reasons.firstObject);
        return first.length ? [NSString stringWithFormat:@"%@: %@", text(termination[@"indicator"]), first] : text(termination[@"indicator"]);
    }
    for (id said in dictionary(body[@"asi"]).allValues) {
        NSString *first = text(list(said).firstObject);
        if (first.length && ![first hasPrefix:@"abort() called"]) return first;
    }
    NSString *type = text(exception[@"type"]), *signal = text(exception[@"signal"]);
    if (type.length) return signal.length ? [NSString stringWithFormat:@"%@ (%@)", type, signal] : type;
    return text(termination[@"indicator"]).length ? text(termination[@"indicator"]) : EL(@"crashes.unknown");
}
// Those of the listed apps: app, process, date, path and cause.
static NSArray<NSDictionary *> *crashes(NSArray<NSDictionary *> *apps) {
    NSMutableArray *out = [NSMutableArray array];
    for (NSDictionary *report in recentReports()) @autoreleasepool {
        NSData *data = [NSData dataWithContentsOfFile:report[@"path"] options:NSDataReadingMappedIfSafe error:nil];
        NSDictionary *head = data ? reportHead(data) : nil, *app = head ? appOf(head, apps) : nil;
        if (!app || ![text(head[@"bug_type"]) isEqual:@"309"]) continue;       // 309: a crash
        [out addObject:@{@"name": text(app[@"name"]), @"process": processOf(head), @"date": report[@"date"], @"path": report[@"path"], @"cause": causeOf(data, NULL)}];
        if (out.count == 50) break;
    }
    return out;
}
// What the system's installer said about installs that failed: such an app never gets to encore-patch, so its logs do not name it.
static NSString *const kInstaller = @"/private/var/installd/Library/Logs/MobileInstallation";
static NSData *failedInstalls(void) {
    NSMutableArray<NSString *> *failed = [NSMutableArray array];
    for (NSString *name in @[@"mobile_installation.log.1", @"mobile_installation.log.0"]) @autoreleasepool {
        NSData *data = [NSData dataWithContentsOfFile:[kInstaller stringByAppendingPathComponent:name]];
        NSString *log = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] ?: [[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding] : nil;
        for (NSString *line in [log componentsSeparatedByString:@"\n"]) {
            if (![line containsString:@"ErrorDomain"] && ![line containsString:@" failed"] && ![line containsString:@"Install Failed"]) continue;
            [failed addObject:line.length > 1500 ? [line substringToIndex:1500] : line];
        }
    }
    if (failed.count > 100) [failed removeObjectsInRange:NSMakeRange(0, failed.count - 100)];
    return failed.count ? [[failed componentsJoinedByString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding] : nil;
}

// ---- logs, exported ---------------------------------------------------------

static NSString *const kZip = @"EncoreLite-logs-";
// Export only Encore's installer logs.
static void collectDiagnostics(void) {
    const char *path = "/private/var/tmp/encore-installer-status.log";
    struct stat before;
    BOOL had = !stat(path, &before);
    if (ask(@"encore-status", @"collect-logs")) return;
    for (int round = 0; round < 80; round++) {
        struct stat now;
        if (!stat(path,&now) && (!had || now.st_ino != before.st_ino ||
            now.st_mtime != before.st_mtime || now.st_size != before.st_size)) return;
        usleep(100000);
    }
}
static void removeZips(void) {
    for (NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:NSTemporaryDirectory() error:nil])
        if ([name hasPrefix:kZip] && [name.pathExtension isEqual:@"zip"]) unlink([NSTemporaryDirectory() stringByAppendingPathComponent:name].fileSystemRepresentation);
}
static NSURL *exportLogs(void) {
    collectDiagnostics();
    Zip *zip = [Zip new]; NSArray *apps = appList(); struct utsname machine; uname(&machine);
    NSMutableString *summary = [NSMutableString stringWithFormat:@"Encore Lite %@\nDate: %@\nModel: %s\niOS: %@\nApp Store compatibility: %@\nAutomatic updates: %@\nJailbreak: %@\nNetwork: %@\n",
        packageVersion(), NSDate.date, machine.machine, UIDevice.currentDevice.systemVersion, @"always on", updatesByItself() ? @"on" : @"off", jailbreakName(), networkState()];
    NSDictionary *space = [NSFileManager.defaultManager attributesOfFileSystemForPath:NSHomeDirectory() error:nil];
    if (space[NSFileSystemFreeSize]) [summary appendFormat:@"Storage: %@ free of %@\n",
        [NSByteCountFormatter stringFromByteCount:[space[NSFileSystemFreeSize] longLongValue] countStyle:NSByteCountFormatterCountStyleFile],
        [NSByteCountFormatter stringFromByteCount:[space[NSFileSystemSize] longLongValue] countStyle:NSByteCountFormatterCountStyleFile]];
    NSDictionary *active = workingNow();
    NSDate *started = active[@"stepStarted"];
    if (active && [started isKindOfClass:NSDate.class])
        [summary appendFormat:@"Current stage: %@ (%.0f s)\n", active[@"step"], MAX(0.0, -started.timeIntervalSinceNow)];
    void (^add)(NSString *, NSString *) = ^(NSString *path, NSString *folder) {
        NSError *error; NSData *data = [NSData dataWithContentsOfFile:path options:0 error:&error];
        [summary appendFormat:@"%@: %@\n", path.lastPathComponent, data ? @"found" : error.localizedDescription];
        if (data) [zip add:[folder stringByAppendingPathComponent:path.lastPathComponent] data:data];
    };
    for (NSString *path in logFiles()) add(path, @"logs");
    add(@"/private/var/tmp/encore-launch.plist", @"state");
    add(stateFile(@"decrypting.log"), @"logs");
    for (NSString *name in @[@"status.plist", @"working.plist", @"result.plist", @"failures.plist", @"skip.plist", @"versions.plist", @"installed-apps.plist"])
        add(stateFile(name), @"state");
    NSData *failed = failedInstalls();
    [summary appendFormat:@"Installer log: %@\n", access([kInstaller stringByAppendingPathComponent:@"mobile_installation.log.0"].fileSystemRepresentation, R_OK) ? @(strerror(errno)) : failed ? @"has failed installs" : @"no failed installs"];
    if (failed) [zip add:@"logs/failed-installs.log" data:failed];
    for (NSDictionary *app in apps) {
        NSString *identifier = text(app[@"id"]);
        NSData *record = [NSData dataWithContentsOfFile:stateFile([NSString stringWithFormat:@"apps/%@/record.plist", identifier])];
        if (record) [zip add:[NSString stringWithFormat:@"state/apps/%@.plist", identifier] data:record];
    }
    // The newest 40 of the last week.
    NSArray<NSDictionary *> *reports = recentReports();
    int count = 0, cellular = 0;
    for (NSDictionary *report in reports) @autoreleasepool {
        NSString *name = [report[@"path"] lastPathComponent];
        BOOL isCellular = [name hasPrefix:@"CommCenter-"] || [name hasPrefix:@"CommCenter."];
        if (count == 40 && !isCellular) continue;
        NSData *data = [NSData dataWithContentsOfFile:report[@"path"] options:NSDataReadingMappedIfSafe error:nil];
        if (isCellular) {
            // Count only the known signal-loss stack. Never share a CommCenter report.
            if ([processOf(reportHead(data)) isEqual:@"CommCenter"] && cellularFailure(reportBody(data))) cellular++;
            continue;
        }
        if (data && concerns(data, apps)) { [zip add:[@"crashes" stringByAppendingPathComponent:[report[@"path"] lastPathComponent]] data:data]; count++; }
    }
    [summary appendFormat:@"Crash reports: %d\n", count];
    if (cellular) [summary appendFormat:@"CommCenter strlen / NEPathEventObserver crashes in the last week: %d\n", cellular];
    [zip add:@"summary.txt" data:[summary dataUsingEncoding:NSUTF8StringEncoding]];
    NSDateFormatter *format = [NSDateFormatter new];
    format.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"]; format.dateFormat = @"yyyy-MM-dd-HHmm";
    NSString *name = [NSString stringWithFormat:@"%@%@.zip", kZip, [format stringFromDate:NSDate.date]];
    NSURL *url = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:name]];
    return [[zip finish] writeToURL:url atomically:YES] ? url : nil;
}

// ---- the live log -----------------------------------------------------------

// Hands out the lines that were added to a file since the last time. The file may not exist yet, and may be replaced.
@interface Tail : NSObject
- (instancetype)initWithPath:(NSString *)path last:(off_t)bytes;      // start that far from the end
- (NSArray<NSString *> *)lines;
@property (nonatomic) BOOL shortened;       // the file lost lines: what follows starts near its end again
@end
@implementation Tail { NSString *_path; off_t _at; ino_t _file; BOOL _cut; }
- (instancetype)initWithPath:(NSString *)path last:(off_t)bytes {
    if ((self = [super init])) {
        struct stat st; _path = path;
        if (!stat(path.fileSystemRepresentation, &st)) { _file = st.st_ino; _at = MAX(st.st_size - bytes, 0); _cut = _at > 0 && bytes; }
    }
    return self;
}
- (NSArray<NSString *> *)lines {
    int fd = open(_path.fileSystemRepresentation, O_RDONLY | O_CLOEXEC); struct stat st;
    if (fd < 0) return @[];
    if (fstat(fd, &st)) { close(fd); return @[]; }
    if (st.st_ino != _file) { _file = st.st_ino; _at = 0; _cut = NO; }
    if (st.st_size < _at) { _at = MAX(st.st_size - (64 << 10), 0); _cut = _at > 0; _shortened = YES; }
    // At most this much at once: the rest comes with the next call.
    NSMutableData *data = [NSMutableData dataWithLength:(NSUInteger)MIN(st.st_size - _at, 256 << 10)];
    ssize_t got = pread(fd, data.mutableBytes, data.length, _at); close(fd);
    if (got <= 0) return @[];
    const char *bytes = data.bytes; ssize_t whole = got;
    while (whole && bytes[whole - 1] != '\n') whole--;             // a line that is still being written waits
    if (!whole && got < 256 << 10) return @[];
    if (!whole) whole = got;
    _at += whole; data.length = (NSUInteger)whole;
    NSString *string = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] ?: [[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding];
    NSMutableArray *lines = [[string componentsSeparatedByString:@"\n"] mutableCopy];
    if ([lines.lastObject length] == 0) [lines removeLastObject];
    if (_cut && lines.count) [lines removeObjectAtIndex:0];         // began in the middle
    _cut = NO;
    return lines;
}
@end

// The helper writes `[HH:MM:SS] @evt event=... level=... msg="..." key=value`.
static NSString *readable(NSString *line) {
    NSString *stamp = @"";
    if ([line hasPrefix:@"["] && [line rangeOfString:@"] @evt "].location == 9) {
        stamp = [line substringToIndex:11]; line = [line substringFromIndex:11];
    }
    NSString *indent = [stamp stringByAppendingString:@"    "];
    if (![line hasPrefix:@"@evt "]) return [indent stringByAppendingString:line];
    NSRange message = [line rangeOfString:@" msg=\""];
    if (message.location == NSNotFound) return [indent stringByAppendingString:[line substringFromIndex:5]];
    NSString *rest = [line substringFromIndex:NSMaxRange(message)]; NSMutableString *out = [NSMutableString stringWithString:indent];
    NSUInteger i = 0;
    for (; i < rest.length && [rest characterAtIndex:i] != '"'; i++) {
        if ([rest characterAtIndex:i] == '\\' && i + 1 < rest.length) i++;
        [out appendFormat:@"%C", [rest characterAtIndex:i]];
    }
    if (i + 1 < rest.length) [out appendString:[rest substringFromIndex:i + 1]];
    return out;
}

@interface LogController : UIViewController
@end
@implementation LogController {
    UITextView *_text;
    Tail *_patch, *_decrypt;
    NSTimer *_timer;
    BOOL _paused;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = EL(@"logs.live");
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    _text = [[UITextView alloc] initWithFrame:self.view.bounds];
    _text.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _text.editable = NO; _text.alwaysBounceVertical = YES;
    _text.textContainerInset = UIEdgeInsetsMake(12, 8, 12, 8);
    [self.view addSubview:_text];
    _patch = [[Tail alloc] initWithPath:logFiles().firstObject last:64 << 10];
    // Of a decryption that has ended encore-patch's own log says enough.
    _decrypt = [[Tail alloc] initWithPath:stateFile(@"decrypting.log") last:[workingNow()[@"step"] isEqual:@"Decrypting"] ? 64 << 10 : 0];
    [self showButton];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(update) name:UIApplicationDidBecomeActiveNotification object:nil];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [_timer invalidate];
    _timer = [NSTimer timerWithTimeInterval:0.5 target:self selector:@selector(update) userInfo:nil repeats:YES];
    [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes];
    [self update];
}
- (void)viewDidAppear:(BOOL)animated { [super viewDidAppear:animated]; [self toEnd]; }
- (void)viewDidDisappear:(BOOL)animated { [super viewDidDisappear:animated]; [_timer invalidate]; _timer = nil; }
- (void)showButton {
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:_paused ? EL(@"logs.resume") : EL(@"logs.pause") style:UIBarButtonItemStylePlain target:self action:@selector(toggle)];
}
// What is written meanwhile is not lost: the files are read on from where this stopped.
- (void)toggle { _paused = !_paused; [self showButton]; if (!_paused) { [self update]; [self toEnd]; } }
- (void)toEnd {
    [_text layoutIfNeeded];
    if (_text.text.length) [_text scrollRangeToVisible:NSMakeRange(_text.text.length - 1, 1)];
}
- (void)update {
    if (_paused) return;
    NSMutableArray<NSString *> *lines = [[_patch lines] mutableCopy];
    if (_patch.shortened) { _text.text = @""; _patch.shortened = NO; }          // by encore-patch, or cleared
    for (NSString *line in [_decrypt lines]) [lines addObject:readable(line)];
    if (!lines.count) {
        if (!_text.text.length) [self show:EL(@"logs.empty") color:UIColor.secondaryLabelColor];
        return;
    }
    // Stay where the user scrolled to, unless that is the end.
    BOOL atEnd = _text.contentOffset.y + _text.bounds.size.height - _text.adjustedContentInset.bottom >= _text.contentSize.height - 40;
    [self show:[[lines componentsJoinedByString:@"\n"] stringByAppendingString:@"\n"] color:UIColor.labelColor];
    if (atEnd) {
        NSTextStorage *all = _text.textStorage;
        if (all.length > 300000) {          // keep the newer part, from the start of a line
            NSRange end = [all.string rangeOfString:@"\n" options:0 range:NSMakeRange(all.length - 200000, 200000)];
            if (end.location != NSNotFound) [all deleteCharactersInRange:NSMakeRange(0, NSMaxRange(end))];
        }
        [self toEnd];
    }
}
- (void)show:(NSString *)string color:(UIColor *)color {
    [_text.textStorage appendAttributedString:[[NSAttributedString alloc] initWithString:string attributes:@{
        NSFontAttributeName: [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular], NSForegroundColorAttributeName: color}]];
}
@end

// ---- stored files -----------------------------------------------------------

static NSString *const kTemporary = @"/private/var/tmp", *const kClean = @"temporary-files";
static NSString *sizeText(unsigned long long bytes) { return [NSByteCountFormatter stringFromByteCount:(long long)bytes countStyle:NSByteCountFormatterCountStyleFile]; }

@interface StoredController : UITableViewController
@end
@implementation StoredController {
    NSArray<NSDictionary *> *_kept;             // entries of status.plist
    NSArray<NSString *> *_temporary;            // names in kTemporary
    NSMutableDictionary<NSString *, NSDate *> *_asked;
    BOOL _busy;                                 // encore-patch is at work, and may need its temporary folder
    NSTimer *_timer;
}
- (instancetype)init {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) _asked = [NSMutableDictionary dictionary];
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad]; self.title = EL(@"files.stored");
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:EL(@"delete.all") style:UIBarButtonItemStylePlain target:self action:@selector(confirmDeletingAll)];
    self.navigationItem.rightBarButtonItem.tintColor = UIColor.systemRedColor;
}
// What "Delete All" asks for: each app with files, and what a cut-off run left, if none is at work.
- (NSArray<NSString *> *)deletable {
    NSMutableArray *keys = [[_kept valueForKey:@"id"] mutableCopy] ?: [NSMutableArray array];
    if (_temporary.count && !_busy) [keys addObject:kClean];
    [keys removeObjectsInArray:_asked.allKeys];
    return keys;
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [_timer invalidate];
    _timer = [NSTimer scheduledTimerWithTimeInterval:1 target:self selector:@selector(refresh) userInfo:nil repeats:YES];
    [self refresh];
}
- (void)viewDidDisappear:(BOOL)animated { [super viewDidDisappear:animated]; [_timer invalidate]; _timer = nil; }
- (void)refresh {
    NSArray *kept = [appList() filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"kept > 0"]];
    kept = [kept sortedArrayUsingDescriptors:@[[NSSortDescriptor sortDescriptorWithKey:@"kept" ascending:NO]]] ?: @[];
    NSArray *names = [NSFileManager.defaultManager contentsOfDirectoryAtPath:kTemporary error:nil];
    names = [names filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"SELF BEGINSWITH 'encore-patch-'"]] ?: @[];
    BOOL busy = workingNow() != nil; NSString *error = settle(_asked);
    BOOL changed = error || busy != _busy || ![kept isEqual:_kept] || ![names isEqual:_temporary];
    _kept = kept; _temporary = names; _busy = busy;
    self.navigationItem.rightBarButtonItem.enabled = [self deletable].count > 0;
    if (changed) [self.tableView reloadData];
    if (error.length) [self tell:EL(@"error.operation") because:error];
}
- (void)tell:(NSString *)title because:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"ok") style:UIAlertActionStyleDefault handler:nil]];
    [(self.presentedViewController ?: self) presentViewController:alert animated:YES completion:nil];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return 2; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return MAX((NSInteger)(section ? _temporary.count : _kept.count), 1); }
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
    if (section) return EL(@"files.temporary");
    unsigned long long all = 0; for (NSDictionary *app in _kept) all += [app[@"kept"] unsignedLongLongValue];
    return all ? [NSString stringWithFormat:EL(@"files.size"), sizeText(all)] : EL(@"files.originals");
}
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    return section ? EL(@"files.temporary.hint")
        : kOnlyAsked ? EL(@"files.originals.hint17") : EL(@"files.originals.hint");
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)at {
    UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:@"stored"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"stored"];
    cell.accessoryView = nil; cell.accessoryType = UITableViewCellAccessoryNone; cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    UIListContentConfiguration *content = [UIListContentConfiguration valueCellConfiguration]; NSString *key = kClean;
    if (at.row >= (NSInteger)(at.section ? _temporary.count : _kept.count)) {
        content.text = EL(@"files.empty"); content.textProperties.color = UIColor.secondaryLabelColor;
        cell.selectionStyle = UITableViewCellSelectionStyleNone; key = nil;
    } else if (at.section) {
        content.text = _temporary[at.row]; content.secondaryText = _busy ? EL(@"files.inUse") : EL(@"files.left");
    } else {
        NSDictionary *app = _kept[at.row]; key = app[@"id"];
        content.text = app[@"name"]; content.secondaryText = sizeText([app[@"kept"] unsignedLongLongValue]);
    }
    if (key && _asked[key]) {
        UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        [spinner startAnimating]; cell.accessoryView = spinner;
    }
    cell.contentConfiguration = content;
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)at {
    [table deselectRowAtIndexPath:at animated:YES];
    if (at.row >= (NSInteger)(at.section ? _temporary.count : _kept.count)) return;
    NSDictionary *app = at.section ? nil : _kept[at.row]; NSString *key = app ? app[@"id"] : kClean;
    if (_asked[key]) return;
    NSString *folder = app ? stateFile([NSString stringWithFormat:@"apps/%@/originals", key]) : [kTemporary stringByAppendingPathComponent:_temporary[at.row]];
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:app ? app[@"name"] : _temporary[at.row] message:folder preferredStyle:UIAlertControllerStyleActionSheet];
    if (app) [sheet addAction:[UIAlertAction actionWithTitle:EL(@"files.view") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [self list:app]; }]];
    [sheet addAction:[UIAlertAction actionWithTitle:EL(@"files.filza") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [self openInFilza:folder]; }]];
    if (app || !_busy)
        [sheet addAction:[UIAlertAction actionWithTitle:EL(@"files.delete") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) { [self confirmDeleting:app]; }]];
    [sheet addAction:[UIAlertAction actionWithTitle:EL(@"cancel") style:UIAlertActionStyleCancel handler:nil]];
    UITableViewCell *cell = [table cellForRowAtIndexPath:at];
    sheet.popoverPresentationController.sourceView = cell; sheet.popoverPresentationController.sourceRect = cell.bounds;
    [self presentViewController:sheet animated:YES completion:nil];
}
- (void)list:(NSDictionary *)app {
    NSArray *files = [NSDictionary dictionaryWithContentsOfFile:stateFile([NSString stringWithFormat:@"apps/%@/record.plist", app[@"id"]])][@"files"];
    UIViewController *page = [UIViewController new]; UITextView *view = [UITextView new];
    view.editable = NO; view.font = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular]; view.textContainerInset = UIEdgeInsetsMake(12, 8, 12, 8);
    view.text = files.count ? [files componentsJoinedByString:@"\n"] : EL(@"files.unreadable");
    page.view = view; page.title = app[@"name"];
    [self.navigationController pushViewController:page animated:YES];
}
- (void)openInFilza:(NSString *)folder {
    NSURL *url = [NSURL URLWithString:[@"filza://view" stringByAppendingString:[folder stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLPathAllowedCharacterSet]]];
    [UIApplication.sharedApplication openURL:url options:@{} completionHandler:^(BOOL opened) {
        if (!opened) [self tell:EL(@"files.filza.error") because:EL(@"files.filza.hint")];
    }];
}
- (void)askToDelete:(NSArray<NSString *> *)keys {
    NSString *error = nil;
    for (NSString *key in keys) {
        NSDate *now = NSDate.date;
        if ((error = ask(key, [key isEqual:kClean] ? @"clean" : @"discard"))) break;
        _asked[key] = now;
    }
    self.navigationItem.rightBarButtonItem.enabled = [self deletable].count > 0;
    [self.tableView reloadData];
    if (error) [self tell:EL(@"error.request") because:error];
}
- (void)confirmDeletingAll {
    // Only what the question is about, should the lists change meanwhile.
    NSArray *keys = [self deletable]; NSUInteger count = 0; unsigned long long bytes = 0;
    for (NSDictionary *app in _kept) if ([keys containsObject:app[@"id"]]) { count++; bytes += [app[@"kept"] unsignedLongLongValue]; }
    if (!keys.count) return;
    if (!count) { [self confirmDeleting:nil]; return; }
    NSString *what = count == 1 ? EL(@"files.oneApp") : [NSString stringWithFormat:EL(@"files.appCount"), (unsigned long)count];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:EL(@"files.delete.title"), what]
        message:[NSString stringWithFormat:kOnlyAsked ? EL(@"files.delete.allWarning17") : EL(@"files.delete.allWarning"), sizeText(bytes)]
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"delete.all") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) { [self askToDelete:keys]; }]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)confirmDeleting:(NSDictionary *)app {
    NSString *key = app ? app[@"id"] : kClean;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:app ? [NSString stringWithFormat:EL(@"files.delete.title"), app[@"name"]] : EL(@"files.delete.temporary")
        message:app ? (kOnlyAsked ? EL(@"files.delete.warning17") : EL(@"files.delete.warning"))
                    : EL(@"files.delete.left") preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"delete") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        [self askToDelete:@[key]];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
@end

// ---- crash reports ---------------------------------------------------------------
// One report: what it says in short, then all of it.
@interface CrashReport : UIViewController
@property (nonatomic, copy) NSDictionary *crash;
@end
@implementation CrashReport
- (void)viewDidLoad {
    [super viewDidLoad]; self.title = self.crash[@"name"];
    UITextView *view = [UITextView new];
    view.editable = NO; view.alwaysBounceVertical = YES; view.textContainerInset = UIEdgeInsetsMake(12, 8, 12, 8);
    view.font = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular];
    view.text = EL(@"crashes.reading");
    self.view = view;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAction target:self action:@selector(share)];
    NSDictionary *crash = self.crash;
    __weak UITextView *weakView = view;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSData *data = [NSData dataWithContentsOfFile:crash[@"path"] options:NSDataReadingMappedIfSafe error:nil];
        NSString *frames = @"";
        NSString *cause = data ? causeOf(data, &frames) : crash[@"cause"];
        NSString *all = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
        NSString *rendered = [NSString stringWithFormat:@"%@\n%@\n\n%@\n\n%@\n%@\n%@", crash[@"process"],
            [NSDateFormatter localizedStringFromDate:crash[@"date"] dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterMediumStyle],
            cause, frames, EL(@"crashes.full"), all ?: EL(@"crashes.gone")];
        dispatch_async(dispatch_get_main_queue(), ^{ weakView.text = rendered; });
    });
}
- (void)share {
    // A copy: what the report is handed to cannot open it where it is.
    NSString *copy = [NSTemporaryDirectory() stringByAppendingPathComponent:[self.crash[@"path"] lastPathComponent]];
    unlink(copy.fileSystemRepresentation);
    if (![NSFileManager.defaultManager copyItemAtPath:self.crash[@"path"] toPath:copy error:nil]) return;
    UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[[NSURL fileURLWithPath:copy]] applicationActivities:nil];
    share.popoverPresentationController.barButtonItem = self.navigationItem.rightBarButtonItem;
    share.completionWithItemsHandler = ^(UIActivityType type, BOOL completed, NSArray *items, NSError *error) {
        if (completed || !type) unlink(copy.fileSystemRepresentation);
    };
    [self presentViewController:share animated:YES completion:nil];
}
@end

@interface CrashController : UITableViewController
@end
@implementation CrashController {
    NSArray<NSDictionary *> *_crashes;           // nil while they are read
}
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad { [super viewDidLoad]; self.title = EL(@"crashes"); }
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSArray *found = crashes(appList());
        dispatch_async(dispatch_get_main_queue(), ^{ self->_crashes = found; [self.tableView reloadData]; });
    });
}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return MAX((NSInteger)_crashes.count, 1); }
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    return EL(@"crashes.hint");
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)at {
    UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:@"crash"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"crash"];
    cell.accessoryType = UITableViewCellAccessoryNone; cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
    if (!_crashes.count) {
        content.text = _crashes ? EL(@"crashes.none") : EL(@"crashes.reading"); content.textProperties.color = UIColor.secondaryLabelColor;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else {
        NSDictionary *crash = _crashes[at.row];
        content.text = crash[@"name"];
        content.secondaryText = [NSString stringWithFormat:@"%@\n%@",
            [NSDateFormatter localizedStringFromDate:crash[@"date"] dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterShortStyle], crash[@"cause"]];
        content.secondaryTextProperties.color = UIColor.secondaryLabelColor; content.secondaryTextProperties.numberOfLines = 3;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    cell.contentConfiguration = content;
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)at {
    [table deselectRowAtIndexPath:at animated:YES];
    if (!_crashes.count) return;
    CrashReport *page = [CrashReport new]; page.crash = _crashes[at.row];
    [self.navigationController pushViewController:page animated:YES];
}
@end

// ---- the screen -------------------------------------------------------------

@interface UIImage (Private)
+ (UIImage *)_applicationIconImageForBundleIdentifier:(NSString *)identifier format:(int)format scale:(CGFloat)scale;
@end
static NSURL *appBundleURL(NSString *identifier) {
    id proxy = ((id (*)(id, SEL, id))objc_msgSend)(NSClassFromString(@"LSApplicationProxy"), NSSelectorFromString(@"applicationProxyForIdentifier:"), identifier);
    SEL bundle = NSSelectorFromString(@"bundleURL");
    id url = proxy && [proxy respondsToSelector:bundle] ? ((id (*)(id, SEL))objc_msgSend)(proxy, bundle) : nil;
    if (![url isKindOfClass:NSURL.class]) {
        NSDictionary *record = [NSDictionary dictionaryWithContentsOfFile:stateFile([NSString stringWithFormat:@"apps/%@/record.plist", identifier])];
        NSString *path = text(record[@"path"]);
        if (path.length) url = [NSURL fileURLWithPath:path];
    }
    return [url isKindOfClass:NSURL.class] ? url : nil;
}
// The private icon API asks for the screen's scale; an app that only ships @2x icons (Pure Writer) can come back
// blank. Prefer the icon file in the app bundle when there is one, then fall back to the private API and its variants.
static UIImage *bundleIcon(NSString *identifier) {
    NSURL *url = appBundleURL(identifier); if (!url) return nil;
    NSString *folder = url.path;
    NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:[folder stringByAppendingPathComponent:@"Info.plist"]];
    if (![info isKindOfClass:NSDictionary.class]) return nil;
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    for (NSString *key in @[@"CFBundleIcons", @"CFBundleIcons~ipad"]) {
        NSDictionary *icons = [info[key] isKindOfClass:NSDictionary.class] ? info[key] : nil;
        NSDictionary *primary = [icons[@"CFBundlePrimaryIcon"] isKindOfClass:NSDictionary.class] ? icons[@"CFBundlePrimaryIcon"] : nil;
        NSString *iconName = text(primary[@"CFBundleIconName"]);
        if (iconName.length) [names addObject:iconName];
        for (id file in primary[@"CFBundleIconFiles"]) if ([file isKindOfClass:NSString.class] && [file length]) [names addObject:file];
    }
    NSString *legacy = text(info[@"CFBundleIconFile"]);
    if (legacy.length) [names addObject:legacy];
    NSBundle *bundle = [NSBundle bundleWithURL:url];
    for (NSString *name in names) {
        if ([name.pathExtension length]) {
            UIImage *image = [UIImage imageWithContentsOfFile:[folder stringByAppendingPathComponent:name]];
            if (image) return image;
        } else {
            for (NSString *suffix in @[@"@3x", @"@2x", @""]) {
                UIImage *image = [UIImage imageWithContentsOfFile:[folder stringByAppendingPathComponent:[NSString stringWithFormat:@"%@%@.png", name, suffix]]];
                if (image) return image;
            }
        }
        if (bundle) {
            UIImage *image = [UIImage imageNamed:name inBundle:bundle compatibleWithTraitCollection:nil];
            if (image) return image;
        }
    }
    for (NSString *file in @[@"AppIcon60x60@3x.png", @"AppIcon60x60@2x.png", @"AppIcon76x76@2x~ipad.png", @"Icon@3x.png", @"Icon@2x.png", @"Icon.png"]) {
        UIImage *image = [UIImage imageWithContentsOfFile:[folder stringByAppendingPathComponent:file]];
        if (image) return image;
    }
    return nil;
}
static NSCache<NSString *, UIImage *> *sharedIconCache(void) {
    static NSCache<NSString *, UIImage *> *cache; static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSCache new]; cache.countLimit = 128; });
    return cache;
}
static UIImage *iconOf(NSString *identifier) {
    if (!identifier.length) return [UIImage systemImageNamed:@"app.dashed"];
    NSCache<NSString *, UIImage *> *cache = sharedIconCache();
    UIImage *cached = [cache objectForKey:identifier];
    if (cached) return cached;
    UIImage *icon = bundleIcon(identifier);
    if (!icon && [UIImage respondsToSelector:@selector(_applicationIconImageForBundleIdentifier:format:scale:)])
        for (NSNumber *scale in @[@(UIScreen.mainScreen.scale), @2, @1]) {
            icon = [UIImage _applicationIconImageForBundleIdentifier:identifier format:0 scale:scale.doubleValue];
            if (icon) break;
        }
    icon = icon ?: [UIImage systemImageNamed:@"app.dashed"];
    if (icon) [cache setObject:icon forKey:identifier];
    return icon;
}

// ---- installed apps with a version for a newer iOS ----------------------------

static NSString *const kNewerChanged = @"EncoreNewerChanged";
static NSString *const kCredentialsChanged = @"EncoreCredentialsChanged";
static NSComparisonResult compareVersions(NSString *one, NSString *two) {
    NSArray<NSString *> *a = [one componentsSeparatedByString:@"."], *b = [two componentsSeparatedByString:@"."];
    for (NSUInteger i = 0; i < MAX(a.count, b.count); i++) {
        const NSInteger x = i < a.count ? a[i].integerValue : 0, y = i < b.count ? b[i].integerValue : 0;
        if (x != y) return x < y ? NSOrderedAscending : NSOrderedDescending;
    }
    return NSOrderedSame;
}

// The App Store's update list is fetched as iOS 18.7, so it no longer names apps whose next version needs a newer iOS.
// Those are found here instead: every installed App Store app is asked about through Apple's public lookup service.
// Only versions above the update-list baseline (iOS 18.7) are kept. Nothing is installed by this.
static NSString *const kUpdateBaseline = @"18.7";

// Apple's storefront numbers (the first part of X-Apple-Store-Front), as country:number. The App Store's metadata
// next to each app says which storefront it was bought in; apps from different Apple IDs can differ.
static NSString *countryForStorefront(NSString *storefront) {
    static NSDictionary<NSString *, NSString *> *byNumber; static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *const table = @"us:143441 fr:143442 de:143443 gb:143444 at:143445 be:143446 fi:143447 gr:143448 ie:143449 it:143450 lu:143451 nl:143452 pt:143453 es:143454 ca:143455 se:143456 no:143457 dk:143458 ch:143459 au:143460 nz:143461 jp:143462 hk:143463 sg:143464 cn:143465 kr:143466 in:143467 mx:143468 ru:143469 tw:143470 vn:143471 za:143472 my:143473 ph:143474 th:143475 id:143476 pk:143477 pl:143478 sa:143479 tr:143480 ae:143481 hu:143482 cl:143483 np:143484 pa:143485 lk:143486 ro:143487 mv:143488 cz:143489 il:143491 ua:143492 kw:143493 hr:143494 cr:143495 sk:143496 lb:143497 qa:143498 si:143499 rs:143500 co:143501 ve:143502 br:143503 gt:143504 ar:143505 sv:143506 pe:143507 do:143508 ec:143509 hn:143510 jm:143511 ni:143512 py:143513 uy:143514 mo:143515 eg:143516 kz:143517 ee:143518 lv:143519 lt:143520 mt:143521 md:143523 am:143524 bw:143525 bg:143526 ci:143527 jo:143528 ke:143529 mk:143530 mg:143531 ml:143532 mu:143533 ne:143534 sn:143535 tn:143536 ug:143537 ai:143538 bs:143539 ag:143540 bb:143541 bm:143542 vg:143543 ky:143544 dm:143545 gd:143546 ms:143547 kn:143548 lc:143549 vc:143550 tt:143551 tc:143552 gy:143553 sr:143554 bz:143555 bo:143556 cy:143557 is:143558 bh:143559 bn:143560 ng:143561 om:143562 dz:143563 ao:143564 by:143565 uz:143566 ly:143567 az:143568 mm:143570 ye:143571 tz:143572 gh:143573 cm:143574 al:143575 bj:143576 bt:143577 bf:143578 kh:143579 cv:143580 td:143581 cg:143582 fj:143583 gm:143584 gw:143585 kg:143586 la:143587 lr:143588 mw:143589 mr:143590 fm:143591 mn:143592 mz:143593 na:143594 pw:143595 pg:143597 st:143598 sc:143599 sl:143600 sb:143601 sz:143602 tj:143603 tm:143604 zw:143605 nr:143606 to:143608 vu:143609 af:143610 ba:143612 cd:143613 ga:143614 ge:143615 iq:143617 me:143619 ma:143620 rw:143621 zm:143622 xk:143624";
        NSMutableDictionary<NSString *, NSString *> *map = [NSMutableDictionary dictionary];
        for (NSString *pair in [table componentsSeparatedByString:@" "]) {
            NSArray<NSString *> *parts = [pair componentsSeparatedByString:@":"];
            if (parts.count == 2) map[parts[1]] = parts[0];
        }
        byNumber = map;
    });
    return storefront.length ? byNumber[storefront] : nil;
}
static NSString *countryOfApp(NSDictionary *app) {
    NSString *code = countryForStorefront(text(app[@"storefront"]));
    if (code.length) return code;
    // Older metadata may have no storefront number; its age-rating region is usually the same country.
    NSString *region = text(app[@"region"]).lowercaseString;
    return region.length == 2 ? region : @"us";
}
static NSString *stateStamp(NSString *path) {
    struct stat st; if (stat(path.fileSystemRepresentation, &st)) return nil;
    return [NSString stringWithFormat:@"%lld:%lld:%llu", (long long)st.st_mtime, (long long)st.st_size, (unsigned long long)st.st_ino];
}

@interface NewerVersions : NSObject
@property (nonatomic, readonly) NSArray<NSDictionary *> *apps;      // id, name, version, minimum, installed, track; nil before the first answer
@property (nonatomic, readonly) BOOL loading;
@property (nonatomic, readonly) NSString *error;
+ (instancetype)shared;
- (void)load:(BOOL)again;
@end
@implementation NewerVersions { NSArray<NSDictionary *> *_apps; NSDate *_when; NSObject *_run; NSString *_installedStamp; NSInteger _misses; }
// Hide what has been updated since the answer: versions.plist has the version installed now.
- (NSArray<NSDictionary *> *)apps {
    NSDictionary *notes = [NSDictionary dictionaryWithContentsOfFile:stateFile(@"versions.plist")];
    return [_apps filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *app, NSDictionary *bindings) {
        NSString *now = text(notes[app[@"id"]][@"now"][@"version"]);
        if (!now.length) now = text(app[@"installed"]);
        return !now.length || compareVersions(app[@"version"], now) == NSOrderedDescending;
    }]];
}
+ (instancetype)shared { static NewerVersions *one; static dispatch_once_t once; dispatch_once(&once, ^{ one = [self new]; }); return one; }
- (void)changed { [NSNotificationCenter.defaultCenter postNotificationName:kNewerChanged object:nil]; }
- (void)end:(NSObject *)run apps:(NSArray *)apps error:(NSString *)error {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self->_run != run) return;
        self->_run = nil; self->_loading = NO; self->_error = error;
        if (apps) { self->_apps = apps; self->_when = NSDate.date; }
        [self changed];
    });
}
- (void)load:(BOOL)again {
    NSString *path = stateFile(@"installed-apps.plist");
    NSArray *installed = [NSArray arrayWithContentsOfFile:path];
    NSString *stamp = stateStamp(path);
    if (![installed isKindOfClass:NSArray.class] || !stamp.length) {
        // The root daemon writes this list; on the first launch after an update it may not have run yet.
        if (_loading) return;               // already waiting for the daemon
        askForList();
        if (_misses++ < 15) {
            _loading = YES; _error = nil; [self changed];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [self load:YES]; });
        } else {
            _misses = 0;
            [self end:nil apps:nil error:EL(@"newer.notready")];
        }
        return;
    }
    _misses = 0;
    if (!again && (_loading || (_when && _when.timeIntervalSinceNow > -1800 && [stamp isEqual:_installedStamp]))) return;
    NSObject *run = _run = [NSObject new];
    _installedStamp = stamp; _loading = YES; _error = nil; [self changed];
    [self lookUp:installed run:run];
}
- (void)lookUp:(NSArray *)installed run:(NSObject *)run {
    NSMutableDictionary<NSString *, NSDictionary *> *byTrack = [NSMutableDictionary dictionary];
    for (NSDictionary *app in installed) {
        if (![app isKindOfClass:NSDictionary.class]) continue;
        NSString *identifier = text(app[@"id"]), *track = text(app[@"track"]), *version = text(app[@"version"]);
        if (!identifier.length || !track.length || track.longLongValue <= 0 || !version.length) continue;
        byTrack[track] = @{@"id": identifier, @"name": text(app[@"name"]), @"version": version, @"country": countryOfApp(app)};
    }
    NSMutableDictionary<NSString *, NSMutableArray<NSString *> *> *byCountry = [NSMutableDictionary dictionary];
    for (NSString *track in byTrack) {
        NSString *code = byTrack[track][@"country"];
        if (!byCountry[code]) byCountry[code] = [NSMutableArray array];
        [byCountry[code] addObject:track];
    }
    NSMutableArray *found = [NSMutableArray array]; __block NSError *failed = nil; dispatch_group_t group = dispatch_group_create();
    // Whether an update needs a newer iOS is measured against the 18.7 update-list baseline: what the App Store's own
    // list already offers needs no entry here. Apps needing iOS 26+ are offered only by the extended build: its bundled
    // hermes decryptor handles them with the signed-in App Store account (the first use may need network), without a
    // saved credential. The standard build cannot decrypt or install them.
#ifdef ENCORE_IOS26
    const BOOL offers26 = YES;
#else
    const BOOL offers26 = NO;
#endif
    NSURLSessionConfiguration *config = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    config.timeoutIntervalForRequest = 15; config.timeoutIntervalForResource = 30;
    NSURLSession *session = [NSURLSession sessionWithConfiguration:config];
    for (NSString *code in byCountry) for (NSUInteger i = 0; i < byCountry[code].count; i += 50) {
        NSArray *some = [byCountry[code] subarrayWithRange:NSMakeRange(i, MIN(50, byCountry[code].count - i))];
        NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"https://itunes.apple.com/lookup?entity=software&country=%@&id=%@", code, [some componentsJoinedByString:@","]]];
        if (!url) { failed = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorBadURL userInfo:nil]; continue; }
        dispatch_group_enter(group);
        [[session dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            NSDictionary *answer = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
            NSArray *results = [answer isKindOfClass:NSDictionary.class] && [answer[@"results"] isKindOfClass:NSArray.class] ? answer[@"results"] : nil;
            @synchronized (found) {
                if (!results) failed = error ?: [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorBadServerResponse userInfo:nil];
                for (NSDictionary *app in results) {
                    if (![app isKindOfClass:NSDictionary.class]) continue;
                    id rawTrack = app[@"trackId"];
                    NSString *track = [rawTrack isKindOfClass:NSString.class] ? rawTrack : [rawTrack isKindOfClass:NSNumber.class] ? [rawTrack stringValue] : nil;
                    if (!track.length) continue;
                    NSDictionary *known = byTrack[track];
                    NSString *identifier = text(app[@"bundleId"]), *latest = text(app[@"version"]), *minimum = text(app[@"minimumOsVersion"]);
                    if (!known || !latest.length || !minimum.length) continue;
                    if (identifier.length && ![identifier isEqual:known[@"id"]]) continue;
                    if (compareVersions(latest, known[@"version"]) != NSOrderedDescending) continue;         // already installed
                    if (compareVersions(minimum, kUpdateBaseline) != NSOrderedDescending) continue;         // the normal update list has it
                    if (minimum.integerValue >= 26 && !offers26) continue;
                    NSString *name = text(app[@"trackName"]); if (!name.length) name = known[@"name"];
                    [found addObject:@{@"id": known[@"id"], @"track": track, @"name": name, @"version": latest, @"minimum": minimum, @"installed": known[@"version"]}];
                }
            }
            dispatch_group_leave(group);
        }] resume];
    }
    dispatch_group_notify(group, dispatch_get_main_queue(), ^{
        [session finishTasksAndInvalidate];
        // Half a list would look like all of it.
        if (failed) { [self end:run apps:nil error:failed.localizedDescription]; return; }
        [self end:run apps:[found sortedArrayUsingDescriptors:@[[NSSortDescriptor sortDescriptorWithKey:@"name" ascending:YES selector:@selector(localizedCaseInsensitiveCompare:)]]] error:nil];
    });
}
@end

// What encore-patch wrote down about the versions of an app: now, before (the latest first), name, track.
static NSDictionary<NSString *, NSDictionary *> *versionNotes(void) { return [NSDictionary dictionaryWithContentsOfFile:stateFile(@"versions.plist")] ?: @{}; }
static NSString *versionName(NSDictionary *version) {
    if (!text(version[@"version"]).length) return @"?";
    return text(version[@"store"]).length ? [NSString stringWithFormat:EL(@"versions.id"), version[@"version"], version[@"store"]] : version[@"version"];
}
static NSString *dayOf(NSDate *date) { return [date isKindOfClass:NSDate.class] ? [NSDateFormatter localizedStringFromDate:date dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterNoStyle] : @""; }

// The versions that apps had before they were updated.
@interface VersionsController : UITableViewController
+ (NSArray<NSDictionary *> *)updated;
@end
@implementation VersionsController { NSArray<NSDictionary *> *_apps; }
+ (NSArray<NSDictionary *> *)updated {
    NSDictionary *notes = versionNotes(); NSMutableArray *out = [NSMutableArray array];
    NSString *system = UIDevice.currentDevice.systemVersion;
    NSArray *newer = appList();
    for (NSString *identifier in notes) if ([notes[identifier][@"before"] count]) {
        NSString *minimum = text(notes[identifier][@"now"][@"minimum"]);
        BOOL needsNewer = minimum.length ? compareVersions(minimum, system) == NSOrderedDescending : NO;
        if (!minimum.length) for (NSDictionary *app in newer) if ([app[@"id"] isEqual:identifier]) needsNewer = YES;
        if (!needsNewer) continue;                  // normal updates are not Encore's Previous Versions
        NSMutableDictionary *app = [notes[identifier] mutableCopy]; app[@"id"] = identifier; [out addObject:app];
    }
    return [out sortedArrayUsingComparator:^(NSDictionary *a, NSDictionary *b) { return [b[@"before"][0][@"until"] compare:a[@"before"][0][@"until"]]; }];
}
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad { [super viewDidLoad]; self.title = EL(@"versions"); }
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; _apps = VersionsController.updated; [self.tableView reloadData]; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return MAX((NSInteger)_apps.count, 1); }
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section { return EL(@"versions.footer"); }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)at {
    UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:@"version"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"version"];
    cell.accessoryType = UITableViewCellAccessoryNone; cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
    if (!_apps.count) {
        content.text = EL(@"versions.none"); content.textProperties.color = UIColor.secondaryLabelColor; cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else {
        NSDictionary *app = _apps[at.row], *last = app[@"before"][0];
        content.text = text(app[@"name"]); content.secondaryText = [NSString stringWithFormat:EL(@"versions.row"), last[@"version"], app[@"now"][@"version"], dayOf(last[@"until"])];
        content.secondaryTextProperties.color = UIColor.secondaryLabelColor;
        content.image = iconOf(app[@"id"]);
        content.imageProperties.maximumSize = content.imageProperties.reservedLayoutSize = CGSizeMake(36, 36);
        content.imageProperties.tintColor = UIColor.tertiaryLabelColor;
        content.imageProperties.cornerRadius = 8;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    cell.contentConfiguration = content;
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)at {
    [table deselectRowAtIndexPath:at animated:YES];
    if (at.row >= (NSInteger)_apps.count) return;
    NSDictionary *app = _apps[at.row];
    NSMutableString *message = [NSMutableString stringWithFormat:EL(@"versions.now"), versionName(app[@"now"])];
    for (NSDictionary *version in app[@"before"]) [message appendFormat:EL(@"versions.before"), versionName(version), dayOf(version[@"until"])];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:text(app[@"name"]) message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"versions.copy") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        UIPasteboard.generalPasteboard.string = [NSString stringWithFormat:@"%@\n%@\nApp Store ID %@\n%@", app[@"name"], app[@"id"], text(app[@"track"]), message];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"ok") style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}
@end

@interface NewerController : UITableViewController
@end
@implementation NewerController { NSDictionary *_notes; NSArray<NSDictionary *> *_apps; }
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad]; self.title = EL(@"newer.row");
    self.refreshControl = [UIRefreshControl new];
    [self.refreshControl addTarget:self action:@selector(again) forControlEvents:UIControlEventValueChanged];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(changed) name:kNewerChanged object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(changed) name:UIApplicationDidBecomeActiveNotification object:nil];
    [NewerVersions.shared load:NO];
}
- (void)again { [NewerVersions.shared load:YES]; }
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [NewerVersions.shared load:NO]; [self changed]; }
- (void)changed { _notes = versionNotes(); _apps = NewerVersions.shared.apps; if (!NewerVersions.shared.loading) [self.refreshControl endRefreshing]; [self.tableView reloadData]; }
// The version installed now, with its App Store number when versions.plist has one.
- (NSString *)have:(NSDictionary *)app {
    NSDictionary *now = _notes[app[@"id"]][@"now"];
    if ([now isKindOfClass:NSDictionary.class] && text(now[@"version"]).length) return versionName(now);
    NSString *installed = text(app[@"installed"]);
    return installed.length ? installed : @"?";
}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return MAX((NSInteger)_apps.count, 1); }
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section { return _apps.count ? EL(@"newer.header") : nil; }
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section { return NewerVersions.shared.error ?: EL(@"newer.footer"); }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)at {
    UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:@"newer"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"newer"];
    cell.accessoryType = UITableViewCellAccessoryNone; cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration]; NSArray *apps = _apps;
    if (!apps.count) {
        content.text = NewerVersions.shared.loading ? EL(@"newer.loading") : apps ? EL(@"newer.none") : EL(@"newer.failed");
        content.textProperties.color = UIColor.secondaryLabelColor; cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else {
        NSDictionary *app = apps[at.row];
        content.text = app[@"name"]; content.textProperties.numberOfLines = 1;
        content.secondaryText = [NSString stringWithFormat:EL(@"newer.needs"), [self have:app], app[@"version"], app[@"minimum"]];
        content.secondaryTextProperties.color = UIColor.secondaryLabelColor;
        content.image = iconOf(app[@"id"]);
        content.imageProperties.maximumSize = content.imageProperties.reservedLayoutSize = CGSizeMake(36, 36);
        content.imageProperties.tintColor = UIColor.tertiaryLabelColor;
        content.imageProperties.cornerRadius = 8;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    cell.contentConfiguration = content;
    return cell;
}
- (void)openStore:(NSDictionary *)app {
    [UIApplication.sharedApplication openURL:[NSURL URLWithString:[@"itms-apps://apps.apple.com/app/id" stringByAppendingString:app[@"track"]]] options:@{} completionHandler:nil];
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)at {
    [table deselectRowAtIndexPath:at animated:YES];
    if (at.row >= (NSInteger)_apps.count) return;
    NSDictionary *app = _apps[at.row];
    NSString *warning = [NSString stringWithFormat:EL(@"newer.warning"), [self have:app], app[@"version"], app[@"minimum"]];
#if defined(ENCORE_IOS26)
    if ([app[@"minimum"] integerValue] >= 27)
        warning = [NSString stringWithFormat:@"%@\n\n%@", EL(@"newer.minimum27"), warning];
#endif
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:EL(@"newer.ask"), app[@"name"]]
        message:warning preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"newer.open") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        // The install hook keeps working apps as they are, unless the update was started here.
        NSString *file = allowedFile(app[@"id"]);
        unlink(file.fileSystemRepresentation);          // its age counts
        NSString *error = setSwitch(file, NO);
        [self.tableView reloadData];
        if (!error) { [self openStore:app]; return; }
        UIAlertController *said = [UIAlertController alertControllerWithTitle:EL(@"error.setting") message:error preferredStyle:UIAlertControllerStyleAlert];
        [said addAction:[UIAlertAction actionWithTitle:EL(@"ok") style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:said animated:YES completion:nil];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"cancel") style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}
@end

enum { SectionNewer, SectionUpdates, SectionAppsOlder, SectionApps26, SectionFiles, SectionLogs, SectionCount };
static const NSInteger kFirstOther = kOnlyAsked ? SectionLogs : SectionFiles;       // of the second tab; those before it are on the home tab

static NSString *const kClear = @"logs";    // a request without an app
// Both tabs: the home one, and with `troubleshooting` the one with the stored files and the logs.
@interface EncoreController : UITableViewController
@property (nonatomic) BOOL troubleshooting;
@end
@implementation EncoreController {
    NSArray<NSDictionary *> *_apps;             // nil until encore-patch has made a list
    NSArray<NSDictionary *> *_olderApps;
    NSArray<NSDictionary *> *_apps26;
    NSUInteger _updatedCount;
    NSDictionary *_working;
    NSMutableDictionary<NSString *, NSDate *> *_asked;      // and when
    UISwitch *_updates;
    UILabel *_versionLabel;
    NSMutableSet<NSString *> *_offered;         // exported files the share sheet was opened for
    NSTimer *_timer;
    BOOL _exporting;
}
- (instancetype)init {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) { _asked = [NSMutableDictionary dictionary]; _offered = [NSMutableSet set]; _olderApps = @[]; _apps26 = @[]; }
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.title = _troubleshooting ? EL(@"troubleshooting") : @"Encore Lite";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    UIBarButtonItem *gear = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"gearshape"] style:UIBarButtonItemStylePlain target:self action:@selector(openCredentials)];
    gear.accessibilityLabel = EL(@"cred.title");
    self.navigationItem.rightBarButtonItem = gear;
    _updates = [UISwitch new];
    [_updates addTarget:self action:@selector(switchedUpdates) forControlEvents:UIControlEventValueChanged];

    if (!_troubleshooting) {
        self.refreshControl = [UIRefreshControl new];
        [self.refreshControl addTarget:self action:@selector(pullToRefresh) forControlEvents:UIControlEventValueChanged];
        UIImageView *mark = [[UIImageView alloc] initWithImage:[[UIImage imageNamed:@"mark"] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]];
        mark.tintColor = UIColor.labelColor; mark.contentMode = UIViewContentModeScaleAspectFit;
        UILabel *version = [UILabel new];
        version.text = [NSString stringWithFormat:kOnlyAsked ? EL(@"version17") : EL(@"version"), packageVersion()];
        version.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
        version.adjustsFontForContentSizeCategory = YES;
        version.numberOfLines = 0;
        version.textColor = UIColor.secondaryLabelColor;
        version.textAlignment = NSTextAlignmentCenter;
        _versionLabel = version;
        UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, 124)];
        mark.frame = CGRectMake(0, 12, 320, 72); version.frame = CGRectMake(16, 92, 288, 20);
        mark.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        version.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        [header addSubview:mark]; [header addSubview:version];
        self.tableView.tableHeaderView = header;
    }

    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(resume) name:UIApplicationDidBecomeActiveNotification object:nil];
    [center addObserver:self selector:@selector(pause) name:UIApplicationWillResignActiveNotification object:nil];
    [center addObserver:self.tableView selector:@selector(reloadData) name:kNewerChanged object:nil];
    [center addObserver:self.tableView selector:@selector(reloadData) name:kCredentialsChanged object:nil];
    [self resume];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UIView *header = self.tableView.tableHeaderView;
    if (!header || !_versionLabel) return;
    CGFloat width = self.tableView.bounds.size.width;
    if (width <= 0) return;
    CGSize labelSize = [_versionLabel sizeThatFits:CGSizeMake(MAX(120, width - 32), CGFLOAT_MAX)];
    CGFloat labelHeight = ceil(MAX(20, labelSize.height));
    CGFloat targetHeight = 92 + labelHeight + 12;
    if (fabs(header.frame.size.height - targetHeight) > 0.5 || fabs(_versionLabel.frame.size.height - labelHeight) > 0.5) {
        _versionLabel.frame = CGRectMake(16, 92, MAX(120, width - 32), labelHeight);
        CGRect f = header.frame; f.size.width = width; f.size.height = targetHeight; header.frame = f;
        self.tableView.tableHeaderView = header;
    }
}
- (void)pullToRefresh {
    if (kOnlyAsked) { askForList(); [NewerVersions.shared load:YES]; }
    [self refresh];
    [self.refreshControl endRefreshing];
}
- (void)resume {
    [self pause];
    _timer = [NSTimer scheduledTimerWithTimeInterval:1 target:self selector:@selector(refresh) userInfo:nil repeats:YES];
    _updates.on = updatesByItself();
    if (kOnlyAsked && !_troubleshooting) askForList();
    if (kOnlyAsked && !_troubleshooting) [NewerVersions.shared load:NO];
    [self refresh];
}
- (void)pause { [_timer invalidate]; _timer = nil; }

- (void)rebuildAppBuckets {
    NSMutableArray<NSDictionary *> *older = [NSMutableArray array];
    NSMutableArray<NSDictionary *> *modern = [NSMutableArray array];
    for (NSDictionary *app in _apps) {
        const NSInteger major = [text(app[@"minimum"]) integerValue];
        if (major >= 26) [modern addObject:app];
        else [older addObject:app];
    }
    _olderApps = older;
    _apps26 = modern;
}

- (void)refresh {
    NSArray *apps = appList(); NSDictionary *working = workingNow();
    NSUInteger updatedCount = (kOnlyAsked && !_troubleshooting) ? VersionsController.updated.count : 0;
    BOOL changed = !(apps == _apps || [apps isEqual:_apps]) || !(working == _working || [working isEqual:_working]) || updatedCount != _updatedCount;
    NSString *error = settle(_asked);
    if (error) changed = YES;
    if (error.length) [self tell:EL(@"error.operation") because:error];
    _apps = apps; _working = working; _updatedCount = updatedCount;
    if (changed) { [self rebuildAppBuckets]; [self.tableView reloadData]; }
    [self offerExports];
}
- (void)tell:(NSString *)title because:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"ok") style:UIAlertActionStyleDefault handler:nil]];
    UIViewController *top = self.tabBarController ?: self;          // the other tab may be in front
    [(top.presentedViewController ?: top) presentViewController:alert animated:YES completion:nil];
}
- (void)switchedUpdates {
    NSString *error = setSwitch(manualFile(), _updates.on);
    if (error) { [_updates setOn:updatesByItself() animated:YES]; [self tell:EL(@"error.setting") because:error]; }
    [self.tableView reloadData];
}

// What a row says about an app.
- (NSString *)describe:(NSDictionary *)app color:(UIColor **)color {
    NSString *identifier = app[@"id"], *state = text(app[@"state"]);
    *color = UIColor.secondaryLabelColor;
    if ([_working[@"id"] isEqual:identifier]) {
        NSString *step = text(_working[@"step"]);
        if ([step isEqual:@"Updating"]) return EL(@"step.updating");
        if ([step isEqual:@"Preparing"]) return EL(@"step.preparing");
        if ([step isEqual:@"Checking"]) return EL(@"step.checking");
        if ([step isEqual:@"Signing"]) return EL(@"step.signing");
        if ([step isEqual:@"Installing"]) return EL(@"step.installing");
        if ([step isEqual:@"Exporting"]) return EL(@"step.exporting");
        if ([step isEqual:@"Patching"]) return EL(@"step.patching");
        if ([step isEqual:@"Decrypting"]) return EL(@"step.decrypting");
        if ([step isEqual:@"Restoring"]) return EL(@"step.restoring");
        return [step stringByAppendingString:@"…"];
    }
    if (_asked[identifier]) return _working ? EL(@"status.busy") : _asked[identifier].timeIntervalSinceNow > -30 ? EL(@"starting") : EL(@"status.service");
    if ([state isEqual:@"patched"]) { *color = UIColor.systemGreenColor; return EL(@"status.patched"); }
    if ([state isEqual:@"outdated"]) {
        const BOOL failed = app[@"reason"] != nil;
        *color = failed ? UIColor.systemRedColor : UIColor.systemOrangeColor;
        return failed ? EL(@"status.updateFailed") : _updates.on ? EL(@"status.updateWaiting") : EL(@"status.updateAvailable");
    }
    if ([state isEqual:@"failed"]) { *color = UIColor.systemRedColor; return [NSString stringWithFormat:EL(@"status.failed"), ELReason(text(app[@"reason"]))]; }
    if ([state isEqual:@"changed"]) { *color = UIColor.systemOrangeColor; return EL(@"status.changed"); }
    return @{@"waiting": kOnlyAsked ? EL(@"status.notPatched") : EL(@"status.waiting"), @"restored": EL(@"status.restored"), @"elsewhere": EL(@"status.elsewhere"), @"runs": EL(@"status.runs"),
             @"unsupported": [NSString stringWithFormat:EL(@"status.unsupported"), text(app[@"minimum"])]}[state] ?: EL(@"status.unreadable");
}
- (NSInteger)kind:(NSInteger)section { return _troubleshooting ? kFirstOther + section : section; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return _troubleshooting ? SectionCount - kFirstOther : kFirstOther; }
- (NSArray<NSDictionary *> *)appsForSection:(NSInteger)section {
    return section == SectionApps26 ? _apps26 : _olderApps;
}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)index {
    const NSInteger section = [self kind:index];
    if (section == SectionAppsOlder) return _apps.count ? (NSInteger)[self appsForSection:section].count : 1;
    if (section == SectionApps26) return (NSInteger)[self appsForSection:section].count;
    if (section == SectionUpdates) return kOnlyAsked ? [self updatable].count > 0 : _updates.on ? 1 : 2;
    if (section == SectionLogs) return 4;
    if (section == SectionNewer) return kOnlyAsked ? 2 : 0;
    return 1;
}
// A section without rows takes no room.
- (CGFloat)tableView:(UITableView *)table heightForHeaderInSection:(NSInteger)index { return [self tableView:table numberOfRowsInSection:index] ? UITableViewAutomaticDimension : CGFLOAT_MIN; }
- (CGFloat)tableView:(UITableView *)table heightForFooterInSection:(NSInteger)index { return [self tableView:table numberOfRowsInSection:index] ? UITableViewAutomaticDimension : CGFLOAT_MIN; }
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)index {
    const NSInteger section = [self kind:index];
    if (section == SectionAppsOlder) return EL(@"apps17to18");
    if (section == SectionApps26) return EL(@"apps26");
    if (section == SectionFiles) return kOnlyAsked ? EL(@"storage") : EL(@"files");
    if (section == SectionLogs) return EL(@"logs");
    return nil;
}
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)index {
    const NSInteger section = [self kind:index];
    if (section == SectionLogs) return EL(@"logs.hint");
    if (section == SectionNewer) return kOnlyAsked ? EL(@"newer.hint") : nil;
    if (section == SectionFiles) return kOnlyAsked ? EL(@"storage.hint") : nil;
    if (section == SectionAppsOlder) return kOnlyAsked ? EL(@"apps.hint17") : _apps.count ? EL(@"apps.hint") : nil;
    if (section == SectionApps26) {
        // One hint under the first list, not one under each.
        const BOOL olderShown = [self appsForSection:SectionAppsOlder].count > 0 || !_apps.count;
        return olderShown ? nil : kOnlyAsked ? EL(@"apps.hint17") : EL(@"apps.hint");
    }
    if (section == SectionUpdates) return kOnlyAsked ? nil : _updates.on ? EL(@"updates.on")
        : EL(@"updates.off");
    return nil;
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)at {
    UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:@"encore"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"encore"];
    cell.accessoryView = nil; cell.accessoryType = UITableViewCellAccessoryNone;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    const NSInteger kind = [self kind:at.section];
    UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
    if (kind == SectionUpdates && (kOnlyAsked || at.row == 1)) {
        const NSUInteger count = [self updatable].count;
        content.text = count ? [NSString stringWithFormat:EL(@"updates.all.count"), (unsigned long)count] : EL(@"updates.all");
        content.textProperties.color = count ? self.view.tintColor : UIColor.secondaryLabelColor;
        if (count) cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    } else if (kind == SectionUpdates) {
        content.text = EL(@"updates");
        cell.accessoryView = _updates;
    } else if (kind == SectionNewer && at.row == 1) {
        content = [UIListContentConfiguration valueCellConfiguration];
        content.text = EL(@"versions"); content.secondaryText = [NSString stringWithFormat:@"%lu", (unsigned long)_updatedCount];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    } else if (kind == SectionNewer) {
        NewerVersions *newer = NewerVersions.shared;
        content = [UIListContentConfiguration valueCellConfiguration];
        content.text = EL(@"newer.row"); content.secondaryText = newer.apps ? [NSString stringWithFormat:@"%lu", (unsigned long)newer.apps.count] : newer.loading ? EL(@"newer.loading") : nil;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    } else if (kind == SectionFiles) {
        unsigned long long all = 0; for (NSDictionary *app in _apps) all += [app[@"kept"] unsignedLongLongValue];
        content = [UIListContentConfiguration valueCellConfiguration];
        content.text = kOnlyAsked ? EL(@"storage.free") : EL(@"files.stored"); content.secondaryText = all ? sizeText(all) : nil;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    } else if (kind == SectionLogs && at.row == 0) {
        content.text = EL(@"logs.live");
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    } else if (kind == SectionLogs && at.row == 1) {
        content.text = EL(@"crashes");
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    } else if (kind == SectionLogs && at.row == 3) {
        content.text = _asked[kClear] ? EL(@"logs.clearing") : EL(@"logs.clear");
        content.textProperties.color = _asked[kClear] ? UIColor.secondaryLabelColor : UIColor.systemRedColor;
        if (_asked[kClear]) {
            UIActivityIndicatorView *busy = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
            [busy startAnimating]; cell.accessoryView = busy;
        } else cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    } else if (kind == SectionLogs) {
        content.text = _exporting ? EL(@"logs.collecting") : EL(@"logs.export");
        content.textProperties.color = _exporting ? UIColor.secondaryLabelColor : self.view.tintColor;
        if (_exporting) {
            UIActivityIndicatorView *busy = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
            [busy startAnimating]; cell.accessoryView = busy;
        } else cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    } else if (kind == SectionAppsOlder && !_apps.count) {
        content.text = _apps ? EL(@"apps.empty") : EL(@"apps.searching");
        content.textProperties.color = UIColor.secondaryLabelColor;
    } else if (kind == SectionAppsOlder || kind == SectionApps26) {
        NSDictionary *app = [self appsForSection:kind][at.row]; NSString *identifier = app[@"id"]; UIColor *color;
        content.text = app[@"name"];
        content.secondaryText = [self describe:app color:&color];
        content.secondaryTextProperties.color = color; content.secondaryTextProperties.numberOfLines = 2;
        content.image = iconOf(identifier);
        content.imageProperties.maximumSize = content.imageProperties.reservedLayoutSize = CGSizeMake(36, 36);
        content.imageProperties.tintColor = UIColor.tertiaryLabelColor;
        content.imageProperties.cornerRadius = 8;
        if ([_working[@"id"] isEqual:identifier] || _asked[identifier]) {
            UIActivityIndicatorView *busy = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
            [busy startAnimating]; cell.accessoryView = busy;
        } else cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    } else {
        content.text = _apps ? EL(@"apps.empty") : EL(@"apps.searching");
        content.textProperties.color = UIColor.secondaryLabelColor;
    }
    cell.contentConfiguration = content;
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)at {
    [table deselectRowAtIndexPath:at animated:YES];
    UITableViewCell *cell = [table cellForRowAtIndexPath:at];
    const NSInteger kind = [self kind:at.section];
    if (kind == SectionLogs && at.row == 0) [self.navigationController pushViewController:[LogController new] animated:YES];
    if (kind == SectionNewer) [self.navigationController pushViewController:at.row == 1 ? [VersionsController new] : [NewerController new] animated:YES];
    if (kind == SectionFiles) [self.navigationController pushViewController:[StoredController new] animated:YES];
    if (kind == SectionLogs && at.row == 1) [self.navigationController pushViewController:[CrashController new] animated:YES];
    if (kind == SectionLogs && at.row == 2 && !_exporting) [self exportFrom:cell];
    if (kind == SectionLogs && at.row == 3 && !_asked[kClear]) [self confirmClearing];
    if (kind == SectionUpdates && (kOnlyAsked || at.row == 1) && [self updatable].count) [self confirmUpdatingAll];
    if ((kind == SectionAppsOlder || kind == SectionApps26) && _apps.count) {
        NSArray<NSDictionary *> *group = [self appsForSection:kind];
        if (at.row < (NSInteger)group.count) [self choose:group[at.row] from:cell];
    }
}

- (void)openCredentials { presentCredentials(self); }

// The apps with an older patch that have not been asked about yet, one whose update failed among them.
- (NSArray<NSString *> *)updatable {
    NSMutableArray<NSString *> *found = [NSMutableArray array];
    for (NSDictionary *app in _apps) {
        NSString *identifier = app[@"id"];
        if ([text(app[@"state"]) isEqual:@"outdated"] && !_asked[identifier] && ![_working[@"id"] isEqual:identifier]) [found addObject:identifier];
    }
    return found;
}
- (void)confirmUpdatingAll {
    const NSUInteger count = [self updatable].count;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:EL(@"updates.all.title")
        message:count == 1 ? EL(@"updates.all.one")
            : [NSString stringWithFormat:EL(@"updates.all.many"), (unsigned long)count]
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"updates.all.confirm") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [self updateAll]; }]];
    [self presentViewController:alert animated:YES completion:nil];
}
// encore-patch takes the requests one after the other.
- (void)updateAll {
    for (NSString *identifier in [self updatable]) {
        NSDate *now = NSDate.date;
        NSString *error = ask(identifier, @"adapt");
        if (error) { [self tell:EL(@"error.request") because:error]; break; }
        _asked[identifier] = now;
    }
    [self.tableView reloadData];
}

- (void)choose:(NSDictionary *)app from:(UIView *)cell {
    NSString *identifier = app[@"id"], *state = text(app[@"state"]); UIColor *color;
    if ([_working[@"id"] isEqual:identifier] || _asked[identifier]) return;
    NSMutableString *message = [NSMutableString stringWithFormat:EL(@"apps.version"), text(app[@"version"]), text(app[@"minimum"]), [self describe:app color:&color]];
    if ([app[@"date"] isKindOfClass:NSDate.class])
        [message appendFormat:EL(@"apps.lastPatch"), [NSDateFormatter localizedStringFromDate:app[@"date"] dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterShortStyle]];
    NSDictionary *last = kOnlyAsked ? [versionNotes()[identifier][@"before"] firstObject] : nil;
    if (last) [message appendFormat:EL(@"versions.before"), versionName(last), dayOf(last[@"until"])];
    if ([state isEqual:@"outdated"]) {
        if (app[@"reason"]) [message appendFormat:@"\n%@", ELReason(text(app[@"reason"]))];
        [message appendString:EL(@"apps.oldPatch")];
    }
    if (app[@"reason"] && [app[@"tries"] intValue] < 3 && (_updates.on || [state isEqual:@"failed"])) [message appendString:EL(@"apps.retry")];
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:app[@"name"] message:message preferredStyle:UIAlertControllerStyleActionSheet];
    if ([@[@"patched", @"outdated", @"runs"] containsObject:state])
        [sheet addAction:[UIAlertAction actionWithTitle:EL(@"apps.open") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { openApp(identifier); }]];
    if ([@[@"waiting", @"restored", @"failed"] containsObject:state])
        [sheet addAction:[UIAlertAction actionWithTitle:EL(@"apps.patch") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [self ask:identifier to:@"adapt"]; }]];
    if ([state isEqual:@"patched"] && [app[@"libraries"] boolValue])         // not on rootful: all apps share the package's
        [sheet addAction:[UIAlertAction actionWithTitle:EL(@"apps.libraries") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [self ask:identifier to:@"libraries"]; }]];
    if ([state isEqual:@"outdated"])
        [sheet addAction:[UIAlertAction actionWithTitle:EL(@"apps.update") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [self ask:identifier to:@"adapt"]; }]];
    if ([app[@"restorable"] boolValue])
        [sheet addAction:[UIAlertAction actionWithTitle:EL(@"apps.restore") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) { [self confirmRestoring:app]; }]];
    if (!kOnlyAsked && [@[@"patched", @"outdated", @"waiting", @"restored", @"failed"] containsObject:state])     // not on iOS 17: see exportApp
        [sheet addAction:[UIAlertAction actionWithTitle:EL(@"export") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [self confirmExporting:app]; }]];
    NSString *exported = [self exportedFile:identifier];
    if (exported) [sheet addAction:[UIAlertAction actionWithTitle:EL(@"export.share") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [self shareExport:exported]; }]];
    // For an app that runs without Encore Lite: nothing to put back, only not to patch it.
    if (!kOnlyAsked && [@[@"waiting", @"failed"] containsObject:state])
        [sheet addAction:[UIAlertAction actionWithTitle:EL(@"apps.skip") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [self ask:identifier to:@"leave"]; }]];
    [sheet addAction:[UIAlertAction actionWithTitle:EL(@"cancel") style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = cell; sheet.popoverPresentationController.sourceRect = cell.bounds;
    [self presentViewController:sheet animated:YES completion:nil];
}
- (void)confirmRestoring:(NSDictionary *)app {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:EL(@"restore.title"), app[@"name"]]
        message:EL(@"restore.warning") preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"restore") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) { [self ask:app[@"id"] to:@"leave"]; }]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)confirmExporting:(NSDictionary *)app {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:EL(@"export.title"), app[@"name"]]
        message:EL(@"export.hint") preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"export.confirm") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [self ask:app[@"id"] to:@"export"]; }]];
    [self presentViewController:alert animated:YES completion:nil];
}
// What encore-patch made for this app, if it is still there. It removes such files after a day.
- (NSString *)exportedFile:(NSString *)identifier {
    NSDictionary *result = [NSDictionary dictionaryWithContentsOfFile:stateFile(@"result.plist")][identifier];
    NSString *file = [result isKindOfClass:NSDictionary.class] && [result[@"action"] isEqual:@"export"] ? text(result[@"file"]) : @"";
    return [file.stringByDeletingLastPathComponent isEqual:kExports] && !access(file.fileSystemRepresentation, R_OK) ? file : nil;
}
- (void)offerExports {
    if (_troubleshooting || !self.view.window || self.presentedViewController || self.tabBarController.presentedViewController) return;
    for (NSString *identifier in [NSDictionary dictionaryWithContentsOfFile:stateFile(@"result.plist")]) {
        NSString *file = [self exportedFile:identifier];
        if (!file || [_offered containsObject:file] || _asked[identifier]) continue;
        [self shareExport:file];
        return;
    }
}
- (void)shareExport:(NSString *)file {
    [_offered addObject:file];
    UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[[NSURL fileURLWithPath:file]] applicationActivities:nil];
    share.popoverPresentationController.sourceView = self.view;
    share.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1, 1);
    share.completionWithItemsHandler = ^(UIActivityType type, BOOL completed, NSArray *items, NSError *error) {
        if (completed) unlink(file.fileSystemRepresentation);       // it can have a gigabyte
    };
    [self presentViewController:share animated:YES completion:nil];
}
- (void)ask:(NSString *)identifier to:(NSString *)action {
    if ([action isEqual:@"export"]) { NSString *old = [self exportedFile:identifier]; if (old) { unlink(old.fileSystemRepresentation); [_offered removeObject:old]; } }
    NSDate *now = NSDate.date;
    NSString *error = ask(identifier, action);
    if (error) { [self tell:EL(@"error.request") because:error]; return; }
    _asked[identifier] = now;
    [self.tableView reloadData];
}
- (void)confirmClearing {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:EL(@"logs.clear.title")
        message:[EL(@"logs.clear.warning") stringByAppendingString:_working ? EL(@"logs.clear.wait") : @""]
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"logs.clear.confirm") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) { [self ask:kClear to:@"clear-logs"]; }]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)exportFrom:(UIView *)cell {
    _exporting = YES; [self.tableView reloadData];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSURL *url = exportLogs();
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_exporting = NO; [self.tableView reloadData];
            if (!url) { [self tell:EL(@"logs.export.error") because:nil]; return; }
            UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[url] applicationActivities:nil];
            share.popoverPresentationController.sourceView = self.view;
            share.popoverPresentationController.sourceRect = [self.view convertRect:cell.bounds fromView:cell];
            share.completionWithItemsHandler = ^(UIActivityType type, BOOL completed, NSArray *items, NSError *error) {
                if (completed || !type) removeZips();       // not when one of several ways was cancelled: the sheet is still there
            };
            [self presentViewController:share animated:YES completion:nil];
        });
    });
}
@end

// ---- credentials ----------------------------------------------------------------------------------------------
// The gear at the top right lists and manages the 16-byte FairPlay credentials kept in FairPlayCredentials.h's list.
// They are used only for apps below iOS 26: the root daemon (encore-patch) reads the same file and decrypts with the
// matching credential while it patches such an app. iOS 26+ apps ignore the list: the bundled hermes decryptor decrypts
// them with the signed-in App Store account, without any saved credential (the first use may need network).
// Earlier builds kept one credential.bin in /private/var/tmp/encore-fairplay, or credential-retrieval left one in Documents.
// While the list does not exist those files still decide (FairPlayCredentials.h); once credentials.plist exists, even as
// an empty list, it is the truth, so removing the last credential cannot bring an old file back.
static void migrateLegacyCredential(void) {
    if (ELFairPlayReadCredentialList() == nil) {
        NSArray<NSDictionary *> *legacy = ELFairPlayLegacyCredentials();
        if (legacy.count) {
            NSString *error = nil;
            if (!ELFairPlayWriteCredentialList(legacy, &error)) NSLog(@"Encore Lite: could not migrate credential.bin: %@", error);
        }
    }
}
static NSString *fairplayTrimmed(id value) { return [text(value) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]; }
static NSString *fairplayDisplayName(NSDictionary *entry, NSUInteger index) {
    NSString *label = fairplayTrimmed(entry[@"label"]);
    return label.length ? label : [NSString stringWithFormat:EL(@"cred.defaultName"), (unsigned long)(index + 1)];
}
// The first four bytes tell two credentials apart without showing a credential that could be used.
static NSString *fairplayFingerprint(NSData *credential) {
    const uint8_t *bytes = credential.bytes;
    if (credential.length != 16 || !bytes) return @"";
    return [NSString stringWithFormat:@"%02X%02X%02X%02X…", bytes[0], bytes[1], bytes[2], bytes[3]];
}
// 32 hex digits (with optional spaces, colons or dashes) or base64 of 16 bytes.
static NSData *credentialFromText(NSString *input) {
    if (![input isKindOfClass:NSString.class]) return nil;
    NSString *trimmed = [input stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!trimmed.length) return nil;
    NSString *lower = trimmed.lowercaseString;
    if ([lower hasPrefix:@"0x"]) lower = [lower substringFromIndex:2];
    NSString *clean = [[lower componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@" :-"]] componentsJoinedByString:@""];
    clean = [clean stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSCharacterSet *hex = [NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef"];
    if (clean.length == 32 && [clean rangeOfCharacterFromSet:hex.invertedSet].location == NSNotFound) {
        NSMutableData *out = [NSMutableData dataWithLength:16]; uint8_t *bytes = out.mutableBytes;
        for (NSUInteger i = 0; i < 16; i++) {
            unsigned int value = 0; [[NSScanner scannerWithString:[clean substringWithRange:NSMakeRange(i * 2, 2)]] scanHexInt:&value];
            bytes[i] = (uint8_t)value;
        }
        return out;
    }
    NSData *decoded = [[NSData alloc] initWithBase64EncodedString:trimmed options:NSDataBase64DecodingIgnoreUnknownCharacters];
    return decoded.length == 16 ? decoded : nil;
}
// ---- credential list ------------------------------------------------------------------------------------------
// The gear on the Home screen opens this list. Every change is written through FairPlayCredentials.h, so
// encore-patch sees it at once: it reads the same credentials.plist for apps below iOS 26.

@interface CredentialsController : UITableViewController <UIDocumentPickerDelegate>
@end
@implementation CredentialsController {
    NSArray<NSDictionary *> *_credentials;
    NSInteger _picking;                                      // 1: a credential file
}
- (instancetype)init {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) _picking = 0;
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.title = EL(@"cred.title");
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(finish)];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(reload) name:kCredentialsChanged object:nil];
    [self reload];
}
- (void)finish { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)reload {
    NSArray<NSDictionary *> *list = ELFairPlayCredentials();
    if (!(list == _credentials || [list isEqual:_credentials])) { _credentials = list; [self.tableView reloadData]; }
}
- (void)changed {
    // Saved credentials only matter for apps below iOS 26: the update list and what the Home screen offers do not depend
    // on them. Observers reload the credentials list and redraw what they show.
    [NSNotificationCenter.defaultCenter postNotificationName:kCredentialsChanged object:nil];
}
- (void)tell:(NSString *)title because:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"ok") style:UIAlertActionStyleDefault handler:nil]];
    UIViewController *top = self.navigationController ?: self;
    [(top.presentedViewController ?: top) presentViewController:alert animated:YES completion:nil];
}
- (BOOL)save:(NSArray<NSDictionary *> *)list {
    NSString *error = nil;
    if (!ELFairPlayWriteCredentialList(list, &error)) { [self tell:EL(@"error.setting") because:error]; return NO; }
    return YES;
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return 2; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return MAX((NSInteger)_credentials.count, 1);
    return 1;                                               // Add Credential…
}
- (CGFloat)tableView:(UITableView *)table heightForHeaderInSection:(NSInteger)section { return section == 0 ? UITableViewAutomaticDimension : CGFLOAT_MIN; }
- (CGFloat)tableView:(UITableView *)table heightForFooterInSection:(NSInteger)section { return section == 0 ? UITableViewAutomaticDimension : CGFLOAT_MIN; }
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
    return section == 0 ? [NSString stringWithFormat:EL(@"cred.section"), (unsigned long)_credentials.count] : nil;
}
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section { return section == 0 ? EL(@"cred.footer") : nil; }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)at {
    UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:@"cred"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"cred"];
    cell.accessoryType = UITableViewCellAccessoryNone; cell.selectionStyle = UITableViewCellSelectionStyleNone;
    UIListContentConfiguration *content;
    if (at.section == 0 && !_credentials.count) {
        content = [UIListContentConfiguration subtitleCellConfiguration];
        content.text = EL(@"cred.empty");
        content.secondaryText = EL(@"cred.empty.detail");
        content.secondaryTextProperties.color = UIColor.secondaryLabelColor;
        content.secondaryTextProperties.numberOfLines = 0;
    } else if (at.section == 0) {
        NSDictionary *entry = _credentials[at.row];
        NSMutableArray<NSString *> *details = [NSMutableArray array];
        NSString *appleID = fairplayTrimmed(entry[@"appleID"]);
        if (appleID.length) [details addObject:appleID];
        NSDate *created = [entry[@"created"] isKindOfClass:NSDate.class] ? entry[@"created"] : nil;
        if (created) [details addObject:[NSString stringWithFormat:EL(@"cred.created"),
            [NSDateFormatter localizedStringFromDate:created dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterShortStyle]]];
        NSString *fingerprint = fairplayFingerprint(ELFairPlayCredentialData(entry[@"credential"]));
        if (fingerprint.length) [details addObject:[NSString stringWithFormat:EL(@"cred.fingerprint"), fingerprint]];
        content = [UIListContentConfiguration subtitleCellConfiguration];
        content.text = fairplayDisplayName(entry, (NSUInteger)at.row);
        content.secondaryText = [details componentsJoinedByString:@" · "];
        content.secondaryTextProperties.color = UIColor.secondaryLabelColor;
        content.secondaryTextProperties.numberOfLines = 0;
        content.image = [UIImage systemImageNamed:@"key.fill"];
        content.imageProperties.maximumSize = content.imageProperties.reservedLayoutSize = CGSizeMake(28, 28);
        content.imageProperties.tintColor = self.view.tintColor;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    } else {
        content = [UIListContentConfiguration cellConfiguration];
        content.text = EL(@"cred.add");
        content.textProperties.color = self.view.tintColor;
        content.image = [UIImage systemImageNamed:@"plus.circle.fill"];
        content.imageProperties.tintColor = self.view.tintColor;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    }
    cell.contentConfiguration = content;
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)at {
    [table deselectRowAtIndexPath:at animated:YES];
    if (at.section == 1) { [self chooseCredentialSource]; return; }
    if (at.row >= (NSInteger)_credentials.count) return;
    UITableViewCell *cell = [table cellForRowAtIndexPath:at];
    const NSInteger row = at.row;
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:fairplayDisplayName(_credentials[row], (NSUInteger)row) message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    [sheet addAction:[UIAlertAction actionWithTitle:EL(@"cred.edit") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self editCredentialAt:row]; });
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:EL(@"cred.delete") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self confirmDeletingCredentialAt:row]; });
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:EL(@"cancel") style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = cell; sheet.popoverPresentationController.sourceRect = cell.bounds;
    [self presentViewController:sheet animated:YES completion:nil];
}
- (UISwipeActionsConfiguration *)tableView:(UITableView *)table trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)at {
    if (at.section != 0 || at.row >= (NSInteger)_credentials.count) return nil;
    const NSInteger row = at.row;
    UIContextualAction *remove = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive title:EL(@"cred.delete")
        handler:^(UIContextualAction *action, UIView *source, void (^done)(BOOL)) {
            done(NO);                                   // the confirmation alert does the deletion
            dispatch_async(dispatch_get_main_queue(), ^{ [self confirmDeletingCredentialAt:row]; });
        }];
    remove.image = [UIImage systemImageNamed:@"trash"];
    UISwipeActionsConfiguration *configuration = [UISwipeActionsConfiguration configurationWithActions:@[remove]];
    configuration.performsFirstActionWithFullSwipe = NO;
    return configuration;
}
- (void)editCredentialAt:(NSInteger)row {
    if (row < 0 || row >= (NSInteger)_credentials.count) return;
    NSDictionary *entry = _credentials[row];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:EL(@"cred.edit.title") message:EL(@"cred.edit.message") preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = EL(@"cred.label.placeholder");
        field.text = text(entry[@"label"]);
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = EL(@"cred.appleid.placeholder");
        field.text = text(entry[@"appleID"]);
        field.keyboardType = UIKeyboardTypeEmailAddress;
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"cred.save") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *label = alert.textFields[0].text, *appleID = alert.textFields[1].text;
        dispatch_async(dispatch_get_main_queue(), ^{ [self updateCredentialAt:row label:label appleID:appleID]; });
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)updateCredentialAt:(NSInteger)row label:(NSString *)label appleID:(NSString *)appleID {
    if (row < 0 || row >= (NSInteger)_credentials.count) return;
    NSMutableArray<NSDictionary *> *list = [_credentials mutableCopy];
    NSMutableDictionary *entry = [list[row] mutableCopy];
    entry[@"label"] = fairplayTrimmed(label); entry[@"appleID"] = fairplayTrimmed(appleID);
    list[row] = entry;
    if (![self save:list]) return;
    [self reload];
    [self changed];
}
- (void)confirmDeletingCredentialAt:(NSInteger)row {
    if (row < 0 || row >= (NSInteger)_credentials.count) return;
    NSString *name = fairplayDisplayName(_credentials[row], (NSUInteger)row);
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:EL(@"cred.delete.title") message:[NSString stringWithFormat:EL(@"cred.delete.message"), name] preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"cred.delete") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self deleteCredentialAt:row]; });
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)deleteCredentialAt:(NSInteger)row {
    if (row < 0 || row >= (NSInteger)_credentials.count) return;
    NSMutableArray<NSDictionary *> *list = [_credentials mutableCopy];
    [list removeObjectAtIndex:row];
    if (![self save:list]) return;
    // An existing empty list is authoritative: earlier credential.bin copies stay hidden.
    [self reload];
    [self changed];
}
- (void)chooseCredentialSource {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:EL(@"cred.add") message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    [sheet addAction:[UIAlertAction actionWithTitle:EL(@"cred.add.paste") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self promptPaste]; });
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:EL(@"cred.add.file") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self pickCredentialFile]; });
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:EL(@"cancel") style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = self.view;
    sheet.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1, 1);
    [self presentViewController:sheet animated:YES completion:nil];
}
- (void)promptPaste {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:EL(@"cred.add.paste") message:EL(@"cred.paste.message") preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = EL(@"cred.paste.placeholder");
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.secureTextEntry = YES;
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
        NSString *clip = UIPasteboard.generalPasteboard.string;
        if (credentialFromText(clip)) field.text = clip;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"cred.next") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSData *data = credentialFromText(alert.textFields.firstObject.text);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!data) { [self tell:EL(@"cred.invalid.title") because:EL(@"cred.invalid.message")]; return; }
            [self promptDetailsForCredential:data];
        });
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)pickCredentialFile {
    _picking = 1;
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initWithDocumentTypes:@[@"public.data"] inMode:UIDocumentPickerModeImport];
    picker.delegate = self; picker.allowsMultipleSelection = NO;
    [self presentViewController:picker animated:YES completion:nil];
}
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *url = urls.firstObject; const NSInteger kind = _picking; _picking = 0;
    if (!url || kind != 1) return;
    BOOL scoped = [url startAccessingSecurityScopedResource];
    NSData *raw = [NSData dataWithContentsOfURL:url];
    if (scoped) [url stopAccessingSecurityScopedResource];
    // A raw 16-byte file, or text with 32 hex characters (or Base64 of 16 bytes).
    NSData *data = raw.length == 16 ? raw : (raw.length && raw.length < 512 ? credentialFromText([[NSString alloc] initWithData:raw encoding:NSUTF8StringEncoding]) : nil);
    if (!data) { [self tell:EL(@"cred.invalid.title") because:EL(@"cred.invalid.message")]; return; }
    dispatch_async(dispatch_get_main_queue(), ^{ [self promptDetailsForCredential:data]; });
}
- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller { _picking = 0; }
- (void)promptDetailsForCredential:(NSData *)data {
    NSData *credential = ELFairPlayCredentialData(data);
    if (!credential) { [self tell:EL(@"cred.invalid.title") because:EL(@"cred.invalid.message")]; return; }
    __block NSUInteger existing = NSNotFound;
    [_credentials enumerateObjectsUsingBlock:^(NSDictionary *entry, NSUInteger index, BOOL *stop) {
        if ([ELFairPlayCredentialData(entry[@"credential"]) isEqualToData:credential]) { existing = index; *stop = YES; }
    }];
    NSDictionary *old = existing != NSNotFound ? _credentials[existing] : nil;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:EL(@"cred.add.details.title")
        message:old ? EL(@"cred.add.details.duplicate") : EL(@"cred.add.details") preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = EL(@"cred.label.placeholder");
        field.text = old ? text(old[@"label"]) : @"";
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = EL(@"cred.appleid.placeholder");
        field.text = old ? text(old[@"appleID"]) : @"";
        field.keyboardType = UIKeyboardTypeEmailAddress;
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"cred.save") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *label = alert.textFields[0].text, *appleID = alert.textFields[1].text;
        dispatch_async(dispatch_get_main_queue(), ^{ [self addCredential:credential label:label appleID:appleID]; });
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)addCredential:(NSData *)credential label:(NSString *)label appleID:(NSString *)appleID {
    NSData *data = ELFairPlayCredentialData(credential);
    if (!data) return;
    NSMutableArray<NSDictionary *> *list = [ELFairPlayCredentials() mutableCopy];
    __block NSUInteger existing = NSNotFound;
    [list enumerateObjectsUsingBlock:^(NSDictionary *entry, NSUInteger index, BOOL *stop) {
        if ([ELFairPlayCredentialData(entry[@"credential"]) isEqualToData:data]) { existing = index; *stop = YES; }
    }];
    if (existing != NSNotFound) {
        // The same 16 bytes: keep one entry, with the name and Apple ID just entered.
        NSMutableDictionary *entry = [list[existing] mutableCopy];
        entry[@"label"] = fairplayTrimmed(label); entry[@"appleID"] = fairplayTrimmed(appleID);
        list[existing] = entry;
    } else {
        [list addObject:@{@"id": NSUUID.UUID.UUIDString, @"label": fairplayTrimmed(label), @"appleID": fairplayTrimmed(appleID),
                          @"credential": data, @"created": NSDate.date}];
    }
    if (![self save:list]) return;
    [self reload];
    [self changed];
}
@end

static void presentCredentials(UIViewController *from) {
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:[CredentialsController new]];
    [from presentViewController:navigation animated:YES completion:nil];
}

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation AppDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    migrateLegacyCredential();              // an older credential.bin becomes the first entry of the list right away
    EncoreController *home = [EncoreController new], *help = [EncoreController new]; help.troubleshooting = YES;
    UINavigationController *first = [[UINavigationController alloc] initWithRootViewController:home];
    UINavigationController *second = [[UINavigationController alloc] initWithRootViewController:help];
    first.tabBarItem = [[UITabBarItem alloc] initWithTitle:EL(@"home") image:[UIImage systemImageNamed:@"house"] tag:0];
    second.tabBarItem = [[UITabBarItem alloc] initWithTitle:EL(@"troubleshooting") image:[UIImage systemImageNamed:@"wrench.and.screwdriver"] tag:1];
    UITabBarController *tabs = [UITabBarController new]; tabs.viewControllers = @[first, second];
    self.window.rootViewController = tabs;
    [self.window makeKeyAndVisible];
    removeZips();                           // of an export that was cut off
    // Not here: the answer comes from another process. What was asked for before it did not get through, so ask again.
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        if (allowNetwork()) dispatch_async(dispatch_get_main_queue(), ^{ [NewerVersions.shared load:YES]; });
    });
    // encore-patch sends them in this app's name.
    [UNUserNotificationCenter.currentNotificationCenter requestAuthorizationWithOptions:UNAuthorizationOptionAlert completionHandler:^(BOOL granted, NSError *error) {}];
    return YES;
}
@end

int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(AppDelegate.class)); }
}

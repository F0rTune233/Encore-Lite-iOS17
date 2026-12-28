// Encore Lite: the app that controls Encore Lite on the phone.
//
//   App Store compatibility   the switch EncoreInstaller asks: while the file kOffFile exists the phone reports its real iOS
//   Update patches automatically   while off, patched apps wait for the user after an update of Encore Lite
//   Apps                      those that need a newer iOS and what became of them, with Patch and Restore for each
//   Live Log                  what encore-patch and its decryption helper write, as they write it
//   Decrypt                   offline FairPlay decryption with saved credentials, listed and managed from the gear;
//                             encrypted installed apps and an IPA file; encore-patch decrypts and shares a plain IPA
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

static NSString *const kOffFile = @"/private/var/tmp/encore-installer.off";
// For iOS 17: a working app is only replaced by a version for a newer iOS if it has a file of its name, for a day (installer/EncoreInstaller.m).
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
static NSArray<NSString *> *logFiles(void) { return @[jailbreakPath(@"/var/log/encore-patch.log"), jailbreakPath(@"/var/log/encore-decrypt.log")]; }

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
    CFTypeRef (*connect)(CFAllocatorRef, void *, void *) = dlsym(dlopen("/System/Library/Frameworks/CoreTelephony.framework/CoreTelephony", RTLD_LAZY), "_CTServerConnectionCreate");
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

// ---- App Store compatibility ------------------------------------------------

static BOOL there(NSString *file) { return !access(file.fileSystemRepresentation, F_OK); }
static BOOL reportsNewer(void) { return !there(kOffFile); }
// The switches are on without their file.
static NSString *setSwitch(NSString *file, BOOL on) {
    if (on) return unlink(file.fileSystemRepresentation) && errno != ENOENT ? @(strerror(errno)) : nil;
    int fd = open(file.fileSystemRepresentation, O_CREAT | O_WRONLY | O_CLOEXEC, 0644);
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
    uint32_t crc = (uint32_t)crc32(0, data.bytes, (uInt)data.length);
    // deflate (raw) with libz
    NSMutableData *comp = [NSMutableData dataWithLength:data.length + 64];
    z_stream s = {0}; deflateInit2(&s, Z_BEST_COMPRESSION, Z_DEFLATED, -15, 8, Z_DEFAULT_STRATEGY);
    s.next_in = (Bytef *)data.bytes; s.avail_in = (uInt)data.length;
    s.next_out = (Bytef *)comp.mutableBytes; s.avail_out = (uInt)comp.length;
    int method = 8; NSData *body;
    if (deflate(&s, Z_FINISH) == Z_STREAM_END) { comp.length = s.total_out; body = comp; }
    else { method = 0; body = data; }   // store if deflate overflowed
    deflateEnd(&s);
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
static void removeZips(void) {
    for (NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:NSTemporaryDirectory() error:nil])
        if ([name hasPrefix:kZip] && [name.pathExtension isEqual:@"zip"]) unlink([NSTemporaryDirectory() stringByAppendingPathComponent:name].fileSystemRepresentation);
}
static NSURL *exportLogs(void) {
    Zip *zip = [Zip new]; NSArray *apps = appList(); struct utsname machine; uname(&machine);
    NSMutableString *summary = [NSMutableString stringWithFormat:@"Encore Lite %@\nDate: %@\nModel: %s\niOS: %@\nApp Store compatibility: %@\nAutomatic updates: %@\nJailbreak: %@\nNetwork: %@\n",
        packageVersion(), NSDate.date, machine.machine, UIDevice.currentDevice.systemVersion, reportsNewer() ? @"on" : @"off", updatesByItself() ? @"on" : @"off", jailbreakName(), networkState()];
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
    for (NSString *name in @[@"status.plist", @"working.plist", @"result.plist", @"failures.plist", @"skip.plist"]) add(stateFile(name), @"state");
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
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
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
    NSData *data = [NSData dataWithContentsOfFile:self.crash[@"path"]]; NSString *frames = @"";
    NSString *cause = data ? causeOf(data, &frames) : self.crash[@"cause"];
    NSString *all = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
    view.text = [NSString stringWithFormat:@"%@\n%@\n\n%@\n\n%@\n%@\n%@", self.crash[@"process"],
        [NSDateFormatter localizedStringFromDate:self.crash[@"date"] dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterMediumStyle],
        cause, frames, EL(@"crashes.full"), all ?: EL(@"crashes.gone")];
    self.view = view;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAction target:self action:@selector(share)];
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
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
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
static UIImage *iconOf(NSString *identifier) {
    UIImage *icon = [UIImage respondsToSelector:@selector(_applicationIconImageForBundleIdentifier:format:scale:)]
        ? [UIImage _applicationIconImageForBundleIdentifier:identifier format:0 scale:UIScreen.mainScreen.scale] : nil;
    return icon ?: [UIImage systemImageNamed:@"app.dashed"];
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

// The App Store's daemon knows which installed apps have an update, but not what they need: that is in Apple's public list of apps.
// Nothing is installed by this. The daemon is asked for a fresh list first: its own can be months old.
@interface NewerVersions : NSObject
@property (nonatomic, readonly) NSArray<NSDictionary *> *apps;      // id, name, version, minimum, track; nil before the first answer
@property (nonatomic, readonly) BOOL loading;
@property (nonatomic, readonly) NSString *error;
+ (instancetype)shared;
- (void)load:(BOOL)again;
@end
@implementation NewerVersions { NSArray<NSDictionary *> *_apps; NSDate *_when; NSObject *_run; }
// Without what was updated since: the daemon's list lags behind.
- (NSArray<NSDictionary *> *)apps {
    NSDictionary *notes = [NSDictionary dictionaryWithContentsOfFile:stateFile(@"versions.plist")];
    return [_apps filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *app, NSDictionary *bindings) {
        NSString *now = text(notes[app[@"id"]][@"now"][@"version"]);
        return !now.length || compareVersions(now, app[@"version"]) != NSOrderedSame;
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
    if (!again && (_loading || (_when && _when.timeIntervalSinceNow > -1800))) return;
    dlopen("/System/Library/PrivateFrameworks/AppStoreDaemon.framework/AppStoreDaemon", RTLD_LAZY);
    id store = [NSClassFromString(@"ASDSoftwareUpdatesStore") new]; NSObject *run = _run = [NSObject new];
    SEL reload = NSSelectorFromString(@"reloadFromServerWithCompletionBlock:"), get = NSSelectorFromString(@"getUpdatesWithCompletionBlock:");
    _loading = YES; _error = nil; [self changed];
    if (![store respondsToSelector:reload] || ![store respondsToSelector:get]) { [self end:run apps:nil error:EL(@"newer.missing")]; return; }
    ((void (*)(id, SEL, id))objc_msgSend)(store, reload, ^(id first, id second) {
        ((void (*)(id, SEL, id))objc_msgSend)(store, get, ^(NSArray *updates, NSError *error) {
            if ([updates isKindOfClass:NSArray.class]) [self lookUp:updates run:run];
            else [self end:run apps:nil error:error.localizedDescription ?: EL(@"newer.silent")];
        });
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 90 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [self end:run apps:nil error:EL(@"newer.silent")]; });
}
- (void)lookUp:(NSArray *)updates run:(NSObject *)run {
    NSMutableDictionary<NSString *, NSMutableArray<NSString *> *> *byCountry = [NSMutableDictionary dictionary]; NSMutableDictionary *installed = [NSMutableDictionary dictionary];
    NSRegularExpression *country = [NSRegularExpression regularExpressionWithPattern:@"apps\\.apple\\.com/([a-z]{2})/" options:0 error:nil];
    for (id update in updates) {
        NSDictionary *raw = [update respondsToSelector:NSSelectorFromString(@"rawUpdateDictionary")] ? [update valueForKey:@"rawUpdateDictionary"] : nil;
        if (![raw isKindOfClass:NSDictionary.class]) continue;
        NSString *track = [NSString stringWithFormat:@"%@", raw[@"id"]], *identifier = text(raw[@"bundleId"]), *url = text(raw[@"url"]);
        if (track.longLongValue <= 0 || !identifier.length) continue;
        NSTextCheckingResult *m = [country firstMatchInString:url options:0 range:NSMakeRange(0, url.length)];
        NSString *code = m ? [url substringWithRange:[m rangeAtIndex:1]] : @"us";
        if (!byCountry[code]) byCountry[code] = [NSMutableArray array];
        [byCountry[code] addObject:track]; installed[track] = identifier;
    }
    NSMutableArray *found = [NSMutableArray array]; __block NSError *failed = nil; dispatch_group_t group = dispatch_group_create();
    // With compatibility on and a credential saved, EncoreInstaller tells the App Store iOS 27.2 and can install iOS 26
    // apps, so their updates are listed too. Whether an update needs a newer iOS is still measured against this phone's
    // real iOS: that is what the user has to patch for.
    const BOOL offers26 = reportsNewer() && ELFairPlayHasCredentials();
    NSString *system = UIDevice.currentDevice.systemVersion;
    for (NSString *code in byCountry) for (NSUInteger i = 0; i < byCountry[code].count; i += 50) {
        NSArray *some = [byCountry[code] subarrayWithRange:NSMakeRange(i, MIN(50, byCountry[code].count - i))];
        NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"https://itunes.apple.com/lookup?entity=software&country=%@&id=%@", code, [some componentsJoinedByString:@","]]];
        dispatch_group_enter(group);
        [[NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            NSDictionary *answer = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
            NSArray *results = [answer isKindOfClass:NSDictionary.class] && [answer[@"results"] isKindOfClass:NSArray.class] ? answer[@"results"] : nil;
            @synchronized (found) {
                if (!results) failed = error ?: [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorBadServerResponse userInfo:nil];
                for (NSDictionary *app in results) {
                    if (![app isKindOfClass:NSDictionary.class]) continue;
                    NSString *track = [NSString stringWithFormat:@"%@", app[@"trackId"]], *minimum = text(app[@"minimumOsVersion"]);
                    if (!installed[track] || !minimum.length || (minimum.integerValue >= 26 && !offers26) || compareVersions(minimum, system) != NSOrderedDescending) continue;
                    [found addObject:@{@"id": installed[track], @"track": track, @"name": text(app[@"trackName"]), @"version": text(app[@"version"]), @"minimum": minimum}];
                }
            }
            dispatch_group_leave(group);
        }] resume];
    }
    dispatch_group_notify(group, dispatch_get_main_queue(), ^{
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
    for (NSString *identifier in notes) if ([notes[identifier][@"before"] count]) {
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
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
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
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self changed]; }
- (void)changed { _notes = versionNotes(); _apps = NewerVersions.shared.apps; if (!NewerVersions.shared.loading) [self.refreshControl endRefreshing]; [self.tableView reloadData]; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return MAX((NSInteger)_apps.count, 1); }
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section { return _apps.count ? EL(@"newer.header") : nil; }
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section { return NewerVersions.shared.error ?: EL(@"newer.footer"); }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)at {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration]; NSArray *apps = _apps;
    if (!apps.count) {
        content.text = NewerVersions.shared.loading ? EL(@"newer.loading") : apps ? EL(@"newer.none") : EL(@"newer.failed");
        content.textProperties.color = UIColor.secondaryLabelColor; cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else {
        NSDictionary *app = apps[at.row];
        content.text = app[@"name"]; content.textProperties.numberOfLines = 1;
        content.secondaryText = [NSString stringWithFormat:EL(@"newer.needs"), text(_notes[app[@"id"]][@"now"][@"version"]).length ? _notes[app[@"id"]][@"now"][@"version"] : @"?", app[@"version"], app[@"minimum"]];
        content.secondaryTextProperties.color = UIColor.secondaryLabelColor;
        content.image = iconOf(app[@"id"]);
        content.imageProperties.maximumSize = content.imageProperties.reservedLayoutSize = CGSizeMake(36, 36);
        content.imageProperties.tintColor = UIColor.tertiaryLabelColor;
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
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:EL(@"newer.ask"), app[@"name"]]
        message:[NSString stringWithFormat:EL(@"newer.warning"), versionName(_notes[app[@"id"]][@"now"]), app[@"version"], app[@"minimum"]] preferredStyle:UIAlertControllerStyleAlert];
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

enum { SectionSwitch, SectionLocalDecrypt, SectionNewer, SectionUpdates, SectionAppsOlder, SectionApps26, SectionFiles, SectionLogs, SectionCount };
static const NSInteger kFirstOther = kOnlyAsked ? SectionLogs : SectionFiles;       // of the second tab; those before it are on the home tab

static NSString *const kClear = @"logs";    // a request without an app
// Both tabs: the home one, and with `troubleshooting` the one with the stored files and the logs.
@interface EncoreController : UITableViewController
@property (nonatomic) BOOL troubleshooting;
@end
@implementation EncoreController {
    NSArray<NSDictionary *> *_apps;             // nil until encore-patch has made a list
    NSDictionary *_working;
    NSMutableDictionary<NSString *, NSDate *> *_asked;      // and when
    NSCache<NSString *, UIImage *> *_icons;
    UISwitch *_switch, *_updates;
    NSMutableSet<NSString *> *_offered;         // exported files the share sheet was opened for
    NSTimer *_timer;
    BOOL _exporting;
}
- (instancetype)init {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) { _asked = [NSMutableDictionary dictionary]; _icons = [NSCache new]; _offered = [NSMutableSet set]; }
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.title = _troubleshooting ? EL(@"troubleshooting") : @"Encore Lite";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    UIBarButtonItem *gear = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"gearshape"] style:UIBarButtonItemStylePlain target:self action:@selector(openCredentials)];
    gear.accessibilityLabel = EL(@"cred.title");
    self.navigationItem.rightBarButtonItem = gear;
    _switch = [UISwitch new];
    [_switch addTarget:self action:@selector(switched) forControlEvents:UIControlEventValueChanged];
    _updates = [UISwitch new];
    [_updates addTarget:self action:@selector(switchedUpdates) forControlEvents:UIControlEventValueChanged];

    UIImageView *mark = [[UIImageView alloc] initWithImage:[[UIImage imageNamed:@"mark"] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]];
    mark.tintColor = UIColor.labelColor; mark.contentMode = UIViewContentModeScaleAspectFit;
    UILabel *version = [UILabel new];
    version.text = [NSString stringWithFormat:kOnlyAsked ? EL(@"version17") : EL(@"version"), packageVersion()];
    version.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote]; version.textColor = UIColor.secondaryLabelColor;
    version.textAlignment = NSTextAlignmentCenter;
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, 124)];
    mark.frame = CGRectMake(0, 12, 320, 72); version.frame = CGRectMake(0, 92, 320, 20);
    mark.autoresizingMask = version.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [header addSubview:mark]; [header addSubview:version];
    if (!_troubleshooting) self.tableView.tableHeaderView = header;

    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(resume) name:UIApplicationDidBecomeActiveNotification object:nil];
    [center addObserver:self selector:@selector(pause) name:UIApplicationWillResignActiveNotification object:nil];
    [center addObserver:self.tableView selector:@selector(reloadData) name:kNewerChanged object:nil];
    [center addObserver:self.tableView selector:@selector(reloadData) name:kCredentialsChanged object:nil];
    [self resume];
}
- (void)resume {
    [self pause];
    _timer = [NSTimer scheduledTimerWithTimeInterval:1 target:self selector:@selector(refresh) userInfo:nil repeats:YES];
    _switch.on = reportsNewer(); _updates.on = updatesByItself();
    if (kOnlyAsked && !_troubleshooting) askForList();
    if (kOnlyAsked && _switch.on && !_troubleshooting) [NewerVersions.shared load:NO];
    [self refresh];
}
- (void)pause { [_timer invalidate]; _timer = nil; }

- (void)refresh {
    NSArray *apps = appList(); NSDictionary *working = workingNow();
    BOOL changed = !(apps == _apps || [apps isEqual:_apps]) || !(working == _working || [working isEqual:_working]);
    NSString *error = settle(_asked);
    if (error) changed = YES;
    if (error.length) [self tell:EL(@"error.operation") because:error];
    _apps = apps; _working = working;
    if (changed) [self.tableView reloadData];
    [self offerExports];
}
- (void)tell:(NSString *)title because:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"ok") style:UIAlertActionStyleDefault handler:nil]];
    UIViewController *top = self.tabBarController ?: self;          // the other tab may be in front
    [(top.presentedViewController ?: top) presentViewController:alert animated:YES completion:nil];
}
- (void)switched {
    NSString *error = setSwitch(kOffFile, _switch.on);
    if (error) { [_switch setOn:reportsNewer() animated:YES]; [self tell:EL(@"error.setting") because:error]; }
    [NewerVersions.shared load:YES];        // also when off: the App Store must not go on offering what it was given before
    [self.tableView reloadData];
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
    NSMutableArray<NSDictionary *> *group = [NSMutableArray array];
    for (NSDictionary *app in _apps) {
        const NSInteger major = [text(app[@"minimum"]) integerValue];
        if ((section == SectionApps26) == (major >= 26)) [group addObject:app];
    }
    return group;
}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)index {
    const NSInteger section = [self kind:index];
    if (section == SectionLocalDecrypt) return 1;
    if (section == SectionAppsOlder) return _apps.count ? (NSInteger)[self appsForSection:section].count : 1;
    if (section == SectionApps26) return (NSInteger)[self appsForSection:section].count;
    if (section == SectionUpdates) return kOnlyAsked ? [self updatable].count > 0 : _updates.on ? 1 : 2;
    if (section == SectionLogs) return 4;
    if (section == SectionNewer) return kOnlyAsked ? 1 + _switch.on : 0;
    return 1;
}
// A section without rows takes no room.
- (CGFloat)tableView:(UITableView *)table heightForHeaderInSection:(NSInteger)index { return [self tableView:table numberOfRowsInSection:index] ? UITableViewAutomaticDimension : CGFLOAT_MIN; }
- (CGFloat)tableView:(UITableView *)table heightForFooterInSection:(NSInteger)index { return [self tableView:table numberOfRowsInSection:index] ? UITableViewAutomaticDimension : CGFLOAT_MIN; }
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)index {
    const NSInteger section = [self kind:index];
    if (section == SectionLocalDecrypt) return EL(@"local.title");
    if (section == SectionAppsOlder) return EL(@"apps17to18");
    if (section == SectionApps26) return EL(@"apps26");
    if (section == SectionFiles) return kOnlyAsked ? EL(@"storage") : EL(@"files");
    if (section == SectionLogs) return EL(@"logs");
    return nil;
}
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)index {
    const NSInteger section = [self kind:index];
    if (section == SectionLocalDecrypt) return EL(@"local.hint");
    if (section == SectionLogs) return EL(@"logs.hint");
    if (section == SectionNewer) return kOnlyAsked && _switch.on ? EL(@"newer.hint") : nil;
    if (section == SectionFiles) return kOnlyAsked ? EL(@"storage.hint") : nil;
    if (section == SectionAppsOlder) return kOnlyAsked ? EL(@"apps.hint17") : _apps.count ? EL(@"apps.hint") : nil;
    if (section == SectionApps26) {
        // One hint under the first list, not one under each.
        const BOOL olderShown = [self appsForSection:SectionAppsOlder].count > 0 || !_apps.count;
        return olderShown ? nil : kOnlyAsked ? EL(@"apps.hint17") : EL(@"apps.hint");
    }
    if (section == SectionUpdates) return kOnlyAsked ? nil : _updates.on ? EL(@"updates.on")
        : EL(@"updates.off");
    if (kOnlyAsked) {
        if (!_switch.on) return EL(@"hook.off");
        // The installer's answer depends on whether a credential is saved; say which answer the App Store gets.
        return [NSString stringWithFormat:@"%@\n\n%@", EL(@"hook.on"),
            [NSString stringWithFormat:EL(@"hook.reports"), ELFairPlayHasCredentials() ? @"27.2" : @"18.7"]];
    }
    return _switch.on ? EL(@"store.enabled")
        : [NSString stringWithFormat:EL(@"store.disabled"), UIDevice.currentDevice.systemVersion];
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)at {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    const NSInteger kind = [self kind:at.section];
    UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
    if (kind == SectionSwitch) {
        content.text = kOnlyAsked ? EL(@"hook") : EL(@"store.compatibility");
        cell.accessoryView = _switch;
    } else if (kind == SectionLocalDecrypt) {
        content.text = EL(@"local.open");
        content.secondaryText = EL(@"local.open.detail");
        content.secondaryTextProperties.color = UIColor.secondaryLabelColor;
        content.textProperties.color = self.view.tintColor;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    } else if (kind == SectionUpdates && (kOnlyAsked || at.row == 1)) {
        const NSUInteger count = [self updatable].count;
        content.text = count ? [NSString stringWithFormat:EL(@"updates.all.count"), (unsigned long)count] : EL(@"updates.all");
        content.textProperties.color = count ? self.view.tintColor : UIColor.secondaryLabelColor;
        if (count) cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    } else if (kind == SectionUpdates) {
        content.text = EL(@"updates");
        cell.accessoryView = _updates;
    } else if (kind == SectionNewer && at.row == _switch.on) {
        content = [UIListContentConfiguration valueCellConfiguration];
        content.text = EL(@"versions"); content.secondaryText = [NSString stringWithFormat:@"%lu", (unsigned long)VersionsController.updated.count];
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
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    } else if (kind == SectionLogs) {
        content.text = _exporting ? EL(@"logs.collecting") : EL(@"logs.export");
        content.textProperties.color = _exporting ? UIColor.secondaryLabelColor : self.view.tintColor;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    } else if (kind == SectionAppsOlder && !_apps.count) {
        content.text = _apps ? EL(@"apps.empty") : EL(@"apps.searching");
        content.textProperties.color = UIColor.secondaryLabelColor;
    } else if (kind == SectionAppsOlder || kind == SectionApps26) {
        NSDictionary *app = [self appsForSection:kind][at.row]; NSString *identifier = app[@"id"]; UIColor *color;
        content.text = app[@"name"];
        content.secondaryText = [self describe:app color:&color];
        content.secondaryTextProperties.color = color; content.secondaryTextProperties.numberOfLines = 2;
        UIImage *icon = [_icons objectForKey:identifier];
        if (!icon) [_icons setObject:(icon = iconOf(identifier)) forKey:identifier];
        content.image = icon;
        content.imageProperties.maximumSize = content.imageProperties.reservedLayoutSize = CGSizeMake(36, 36);
        content.imageProperties.tintColor = UIColor.tertiaryLabelColor;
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
    if (kind == SectionLocalDecrypt) [self openLocalDecryption];
    if (kind == SectionLogs && at.row == 0) [self.navigationController pushViewController:[LogController new] animated:YES];
    if (kind == SectionNewer) [self.navigationController pushViewController:at.row == _switch.on ? [VersionsController new] : [NewerController new] animated:YES];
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

// Tabs: 0 Home, 1 Decrypt, 2 Troubleshooting. Find the tab by its root class so
// a future reordering does not send this guide to the wrong page.
- (void)openLocalDecryption {
    UITabBarController *tabs = self.tabBarController;
    for (NSUInteger i = 0; i < tabs.viewControllers.count; i++) {
        UIViewController *root = tabs.viewControllers[i];
        if ([root isKindOfClass:UINavigationController.class]) root = ((UINavigationController *)root).viewControllers.firstObject;
        if ([root isKindOfClass:NSClassFromString(@"FairPlayController")]) { tabs.selectedIndex = i; return; }
    }
}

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

// ---- FairPlay tab and credentials -----------------------------------------------------------------------------
// Decrypts FairPlay-encrypted IPAs and installed apps on the phone with 16-byte account credentials, using the
// native engine in tweak/patcher/fairplay_offline.mm. The app keeps the credentials and the chosen IPA in
// kFairPlayFolder; the root daemon (encore-patch) does the decryption and leaves the result in kExports for sharing.
// Credentials are listed and managed in CredentialsController, opened by the gear in the navigation bar.
// FairPlayCredentials.h holds the list format and the fallback to the single credential.bin of earlier builds.

static NSString *const kFairPlayFolder = @"/private/var/tmp/encore-fairplay";
static NSString *const kFairPlayJob = @"fairplay";

// Earlier builds kept one credential.bin here, or credential-retrieval left one in Documents. While the list does not
// exist those files still decide (FairPlayCredentials.h); once credentials.plist exists, even as an empty list, it is
// the truth, so removing the last credential cannot bring an old file back.
static void migrateLegacyCredential(void) {
    if (ELFairPlayReadCredentialList() != nil) return;
    NSArray<NSDictionary *> *legacy = ELFairPlayLegacyCredentials();
    if (!legacy.count) return;
    NSString *error = nil;
    if (!ELFairPlayWriteCredentialList(legacy, &error)) NSLog(@"Encore Lite: could not migrate credential.bin: %@", error);
}
static NSString *fairplayTrimmed(id value) { return [text(value) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]; }
static NSUInteger fairplayCredentialCount(void) { return ELFairPlayCredentials().count; }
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
static NSString *decryptedNameFor(NSString *name) {
    NSString *stem = [name.lastPathComponent stringByDeletingPathExtension];
    stem = [[stem componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/:\\\n"]] componentsJoinedByString:@"-"];
    if (!stem.length) stem = @"IPA";
    if ([stem hasPrefix:@"."]) stem = [@"_" stringByAppendingString:stem];
    if (stem.length > 80) stem = [stem substringToIndex:80];
    return [stem stringByAppendingString:@"-decrypted.ipa"];
}
static BOOL takeIpaFromURL(NSURL *url, NSString **error) {
    BOOL scoped = [url startAccessingSecurityScopedResource];
    if (!ELFairPlayEnsureFolder(error)) { if (scoped) [url stopAccessingSecurityScopedResource]; return NO; }
    NSString *destination = [kFairPlayFolder stringByAppendingPathComponent:@"incoming.ipa"];
    unlink(destination.fileSystemRepresentation);
    NSError *why = nil;
    BOOL ok = [NSFileManager.defaultManager copyItemAtURL:url toURL:[NSURL fileURLWithPath:destination] error:&why];
    if (ok) chmod(destination.fileSystemRepresentation, 0644);
    if (scoped) [url stopAccessingSecurityScopedResource];
    if (!ok && error) *error = why.localizedDescription ?: @"cannot copy the IPA";
    return ok;
}
static BOOL writeIpaJob(NSString *outputName, NSString *credentialID, NSString **error) {
    if (!ELFairPlayEnsureFolder(error)) return NO;
    NSMutableDictionary *job = [@{@"input": [kFairPlayFolder stringByAppendingPathComponent:@"incoming.ipa"], @"output": outputName} mutableCopy];
    if (credentialID.length) job[@"credential"] = credentialID;        // optional: the daemon tries the others after it
    NSString *path = [kFairPlayFolder stringByAppendingPathComponent:@"job.plist"];
    if (![job writeToFile:path atomically:YES]) { if (error) *error = ELText(@"Could not save the decryption job.", @"无法保存脱壳任务。"); return NO; }
    chmod(path.fileSystemRepresentation, 0644);
    return YES;
}

// ---- credential list ------------------------------------------------------------------------------------------
// The gear on the Home and Decrypt tabs opens this list. Every change is written through FairPlayCredentials.h, so
// encore-patch and EncoreInstaller see it at once: they read the same credentials.plist.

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
    // The update list and the Home footer depend on whether a credential exists.
    [NSNotificationCenter.defaultCenter postNotificationName:kCredentialsChanged object:nil];
    [NewerVersions.shared load:YES];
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
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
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
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:EL(@"cred.add.paste") message:EL(@"fp.credential.paste.message") preferredStyle:UIAlertControllerStyleAlert];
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
            if (!data) { [self tell:EL(@"fp.credential.invalid.title") because:EL(@"fp.credential.invalid.message")]; return; }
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
    if (!data) { [self tell:EL(@"fp.credential.invalid.title") because:EL(@"fp.credential.invalid.message")]; return; }
    dispatch_async(dispatch_get_main_queue(), ^{ [self promptDetailsForCredential:data]; });
}
- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller { _picking = 0; }
- (void)promptDetailsForCredential:(NSData *)data {
    NSData *credential = ELFairPlayCredentialData(data);
    if (!credential) { [self tell:EL(@"fp.credential.invalid.title") because:EL(@"fp.credential.invalid.message")]; return; }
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

enum { FPSectionCredential, FPSectionApps26, FPSectionAppsOther, FPSectionIpa, FPSectionResult, FPSectionCount };
@interface FairPlayController : UITableViewController <UIDocumentPickerDelegate>
@end
@implementation FairPlayController {
    NSArray<NSDictionary *> *_apps;
    NSArray<NSDictionary *> *_credentials;
    NSMutableDictionary<NSString *, NSDate *> *_asked;      // and when
    NSCache<NSString *, UIImage *> *_icons;
    NSTimer *_timer;
    NSString *_pickedName;                                  // the IPA copied to incoming.ipa
    NSString *_resultFile;                                  // last decrypted IPA in kExports
    NSMutableSet<NSString *> *_offered;                     // result files the share sheet was opened for
    NSInteger _picking;                                     // 2: IPA
    BOOL _showOtherApps;                                    // the iOS 26+ list is open by default; this one is folded
}
- (instancetype)init {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) {
        _asked = [NSMutableDictionary dictionary]; _icons = [NSCache new]; _offered = [NSMutableSet set];
    }
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.title = EL(@"fp.title");
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    UIBarButtonItem *gear = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"gearshape"] style:UIBarButtonItemStylePlain target:self action:@selector(openCredentials)];
    gear.accessibilityLabel = EL(@"cred.title");
    self.navigationItem.rightBarButtonItem = gear;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(resume) name:UIApplicationDidBecomeActiveNotification object:nil];
    [center addObserver:self selector:@selector(pause) name:UIApplicationWillResignActiveNotification object:nil];
    [center addObserver:self selector:@selector(refresh) name:kCredentialsChanged object:nil];
    [self resume];
}
- (void)resume {
    [self pause];
    migrateLegacyCredential();
    _timer = [NSTimer scheduledTimerWithTimeInterval:1 target:self selector:@selector(refresh) userInfo:nil repeats:YES];
    if (kOnlyAsked) askForList();
    [self refresh];
}
- (void)pause { [_timer invalidate]; _timer = nil; }
- (BOOL)hasCredential { return ELFairPlayHasCredentials(); }
- (void)tell:(NSString *)title because:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"ok") style:UIAlertActionStyleDefault handler:nil]];
    UIViewController *top = self.tabBarController ?: self;
    [(top.presentedViewController ?: top) presentViewController:alert animated:YES completion:nil];
}
- (void)refresh {
    NSArray *apps = [NSArray arrayWithContentsOfFile:stateFile(@"fairplay-apps.plist")];
    if (!(apps == _apps || [apps isEqual:_apps])) { _apps = apps; [self.tableView reloadData]; }
    NSArray<NSDictionary *> *credentials = ELFairPlayCredentials();
    if (!(credentials == _credentials || [credentials isEqual:_credentials])) { _credentials = credentials; [self.tableView reloadData]; }
    NSDictionary *results = [NSDictionary dictionaryWithContentsOfFile:stateFile(@"result.plist")];
    BOOL changed = NO;
    for (NSString *key in [_asked.allKeys copy]) {
        NSDictionary *result = results[key];
        if (![result isKindOfClass:NSDictionary.class]) continue;
        NSDate *date = result[@"date"];
        if (![date isKindOfClass:NSDate.class] || date.timeIntervalSince1970 < floor(_asked[key].timeIntervalSince1970)) continue;
        [_asked removeObjectForKey:key]; changed = YES;
        NSString *error = text(result[@"error"]), *file = text(result[@"file"]);
        if (error.length) [self tell:EL(@"error.operation") because:ELReason(error)];
        else if (file.length && [file hasPrefix:kExports] && !access(file.fileSystemRepresentation, F_OK)) {
            _resultFile = file;
            if ([key isEqual:kFairPlayJob]) _pickedName = nil;      // the daemon removed incoming.ipa after decrypting it
        }
    }
    if (_resultFile && access(_resultFile.fileSystemRepresentation, F_OK)) { _resultFile = nil; changed = YES; }
    if (changed) [self.tableView reloadData];
    if (_resultFile && ![_offered containsObject:_resultFile] && self.view.window && !self.presentedViewController && !self.tabBarController.presentedViewController)
        [self offerFile:_resultFile];
}
- (NSArray<NSDictionary *> *)appsForFairPlaySection:(NSInteger)section {
    NSMutableArray<NSDictionary *> *group = [NSMutableArray array];
    for (NSDictionary *app in _apps) {
        const BOOL modern = [text(app[@"minimum"]) integerValue] >= 26;
        if ((section == FPSectionApps26) == modern) [group addObject:app];
    }
    return group;
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return FPSectionCount; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    switch (section) {
        case FPSectionCredential: return 2;
        case FPSectionApps26: {
            const NSInteger modern = [self appsForFairPlaySection:section].count;
            return modern ? modern : ([self appsForFairPlaySection:FPSectionAppsOther].count ? 0 : 1);
        }
        case FPSectionAppsOther: {
            const NSInteger other = [self appsForFairPlaySection:section].count;
            return other ? 1 + (_showOtherApps ? other : 0) : 0;
        }
        case FPSectionIpa: return 2;
        case FPSectionResult: return _resultFile && !access(_resultFile.fileSystemRepresentation, F_OK) ? 1 : 0;
    }
    return 0;
}
- (CGFloat)tableView:(UITableView *)table heightForHeaderInSection:(NSInteger)section { return [self tableView:table numberOfRowsInSection:section] ? UITableViewAutomaticDimension : CGFLOAT_MIN; }
- (CGFloat)tableView:(UITableView *)table heightForFooterInSection:(NSInteger)section { return [self tableView:table numberOfRowsInSection:section] ? UITableViewAutomaticDimension : CGFLOAT_MIN; }
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
    switch (section) {
        case FPSectionCredential: return EL(@"fp.credential");
        case FPSectionApps26: return EL(@"fp.apps26");
        case FPSectionAppsOther: return EL(@"fp.apps.other");
        case FPSectionIpa: return EL(@"fp.ipa");
        case FPSectionResult: return EL(@"fp.result");
    }
    return nil;
}
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    switch (section) {
        case FPSectionCredential: return EL(@"fp.credential.hint");
        case FPSectionApps26: return EL(@"fp.apps.hint");
        case FPSectionAppsOther: return [self appsForFairPlaySection:FPSectionApps26].count ? nil : EL(@"fp.apps.hint");
        case FPSectionIpa: return EL(@"fp.ipa.hint");
    }
    return nil;
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)at {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    UIListContentConfiguration *content;
    if (at.section == FPSectionCredential) {
        if (at.row == 0) {
            const NSUInteger count = fairplayCredentialCount();
            content = [UIListContentConfiguration valueCellConfiguration];
            content.text = EL(@"fp.credential.status");
            content.secondaryText = count ? [NSString stringWithFormat:EL(@"cred.saved.count"), (unsigned long)count] : EL(@"fp.credential.missing");
            content.secondaryTextProperties.color = count ? UIColor.systemGreenColor : UIColor.systemOrangeColor;
        } else {
            content = [UIListContentConfiguration cellConfiguration];
            content.text = EL(@"cred.manage");
            content.image = [UIImage systemImageNamed:@"key"];
            content.textProperties.color = self.view.tintColor;
            content.imageProperties.tintColor = self.view.tintColor;
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        }
    } else if (at.section == FPSectionAppsOther && at.row == 0) {
        NSArray<NSDictionary *> *other = [self appsForFairPlaySection:FPSectionAppsOther];
        content = [UIListContentConfiguration cellConfiguration];
        NSString *format = _showOtherApps ? EL(@"fp.apps.hideOther") : EL(@"fp.apps.showOther");
        content.text = [NSString stringWithFormat:format, (unsigned long)other.count];
        content.textProperties.color = self.view.tintColor;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        UIImageView *chevron = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:_showOtherApps ? @"chevron.up" : @"chevron.down"]];
        chevron.tintColor = self.view.tintColor;
        cell.accessoryView = chevron;
    } else if (at.section == FPSectionApps26 || at.section == FPSectionAppsOther) {
        NSArray<NSDictionary *> *group = [self appsForFairPlaySection:at.section];
        if (!group.count) {
            content = [UIListContentConfiguration cellConfiguration];
            content.text = EL(@"fp.apps.empty"); content.textProperties.color = UIColor.secondaryLabelColor;
        } else {
            const NSInteger row = at.section == FPSectionAppsOther ? at.row - 1 : at.row;
            NSDictionary *app = group[row]; NSString *identifier = text(app[@"id"]);
            content = [UIListContentConfiguration subtitleCellConfiguration];
            content.text = text(app[@"name"]);
            content.secondaryText = [NSString stringWithFormat:EL(@"fp.apps.detail"), text(app[@"version"]), text(app[@"minimum"])];
            content.secondaryTextProperties.color = UIColor.secondaryLabelColor;
            UIImage *icon = [_icons objectForKey:identifier];
            if (!icon) [_icons setObject:(icon = iconOf(identifier)) forKey:identifier];
            content.image = icon;
            content.imageProperties.maximumSize = content.imageProperties.reservedLayoutSize = CGSizeMake(36, 36);
            content.imageProperties.tintColor = UIColor.tertiaryLabelColor;
            if (_asked[identifier]) {
                UIActivityIndicatorView *busy = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
                [busy startAnimating]; cell.accessoryView = busy;
            } else cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        }
    } else if (at.section == FPSectionIpa) {
        content = [UIListContentConfiguration cellConfiguration];
        BOOL job = _asked[kFairPlayJob] != nil;
        if (at.row == 0) {
            content.text = _pickedName.length ? [NSString stringWithFormat:EL(@"fp.ipa.chosen"), _pickedName] : EL(@"fp.ipa.choose");
            content.textProperties.color = job ? UIColor.secondaryLabelColor : self.view.tintColor;
            cell.selectionStyle = job ? UITableViewCellSelectionStyleNone : UITableViewCellSelectionStyleDefault;
        } else {
            content.text = job ? EL(@"fp.ipa.decrypting") : EL(@"fp.ipa.decrypt");
            BOOL enabled = _pickedName.length && [self hasCredential] && !job;
            content.textProperties.color = enabled ? self.view.tintColor : UIColor.secondaryLabelColor;
            cell.selectionStyle = enabled ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
            if (job) {
                UIActivityIndicatorView *busy = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
                [busy startAnimating]; cell.accessoryView = busy;
            }
        }
    } else {
        content = [UIListContentConfiguration valueCellConfiguration];
        content.text = EL(@"fp.result.share"); content.secondaryText = _resultFile.lastPathComponent;
        content.textProperties.color = self.view.tintColor; content.secondaryTextProperties.color = UIColor.secondaryLabelColor;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    }
    cell.contentConfiguration = content;
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)at {
    [table deselectRowAtIndexPath:at animated:YES];
    UITableViewCell *cell = [table cellForRowAtIndexPath:at];
    if (at.section == FPSectionCredential) {
        if (at.row == 1) [self openCredentials];
    } else if (at.section == FPSectionApps26) {
        NSArray<NSDictionary *> *group = [self appsForFairPlaySection:at.section];
        if (at.row < (NSInteger)group.count && !_asked[group[at.row][@"id"]]) [self chooseApp:group[at.row] from:cell];
    } else if (at.section == FPSectionAppsOther) {
        NSArray<NSDictionary *> *group = [self appsForFairPlaySection:at.section];
        if (at.row == 0) {
            _showOtherApps = !_showOtherApps;
            [table reloadData];
        } else {
            const NSInteger row = at.row - 1;
            if (row < (NSInteger)group.count && !_asked[group[row][@"id"]]) [self chooseApp:group[row] from:cell];
        }
    } else if (at.section == FPSectionIpa) {
        if (_asked[kFairPlayJob]) return;
        if (at.row == 0) [self pickDocument];
        else if (_pickedName.length && [self hasCredential]) [self chooseCredentialAndDecrypt];
    } else if (_resultFile) [self presentShare:_resultFile];
}
- (void)openCredentials { presentCredentials(self); }
// With several credentials, the user may say which one to try first for an IPA. Without a choice every credential is
// tried by the daemon; the chosen one is tried first and the others after it.
- (void)chooseCredentialAndDecrypt {
    if (!_pickedName.length || ![self hasCredential] || _asked[kFairPlayJob]) return;
    if (_credentials.count <= 1) { [self startIpaDecryptionWithCredential:nil]; return; }
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:EL(@"cred.pick.title") message:EL(@"cred.pick.message") preferredStyle:UIAlertControllerStyleActionSheet];
    [sheet addAction:[UIAlertAction actionWithTitle:EL(@"cred.pick.all") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self startIpaDecryptionWithCredential:nil]; });
    }]];
    for (NSUInteger i = 0; i < _credentials.count; i++) {
        NSDictionary *entry = _credentials[i];
        NSString *name = fairplayDisplayName(entry, i), *appleID = fairplayTrimmed(entry[@"appleID"]);
        if (appleID.length) name = [NSString stringWithFormat:@"%@ · %@", name, appleID];
        [sheet addAction:[UIAlertAction actionWithTitle:name style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            dispatch_async(dispatch_get_main_queue(), ^{ [self startIpaDecryptionWithCredential:text(entry[@"id"])]; });
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:EL(@"cancel") style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = self.view;
    sheet.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1, 1);
    [self presentViewController:sheet animated:YES completion:nil];
}
- (void)startIpaDecryptionWithCredential:(NSString *)credentialID {
    if (!_pickedName.length || ![self hasCredential] || _asked[kFairPlayJob]) return;
    NSString *error = nil;
    if (!writeIpaJob(decryptedNameFor(_pickedName), credentialID, &error)) { [self tell:EL(@"error.operation") because:error]; return; }
    NSDate *now = NSDate.date;
    error = ask(kFairPlayJob, @"fairplay-ipa");
    if (error) { [self tell:EL(@"error.request") because:error]; return; }
    _asked[kFairPlayJob] = now;
    [self.tableView reloadData];
}
- (void)pickDocument {
    _picking = 2;
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initWithDocumentTypes:@[@"public.data"] inMode:UIDocumentPickerModeImport];
    picker.delegate = self; picker.allowsMultipleSelection = NO;
    [self presentViewController:picker animated:YES completion:nil];
}
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *url = urls.firstObject; const NSInteger kind = _picking; _picking = 0;
    if (!url || kind != 2) return;
    NSString *error = nil;
    if (!takeIpaFromURL(url, &error)) { [self tell:EL(@"error.operation") because:error]; return; }
    _pickedName = url.lastPathComponent.length ? url.lastPathComponent : @"encrypted.ipa";
    [self.tableView reloadData];
}
- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller { _picking = 0; }
- (void)chooseApp:(NSDictionary *)app from:(UIView *)cell {
    if (![self hasCredential]) { [self tell:EL(@"fp.needcredential.title") because:EL(@"fp.needcredential.message")]; return; }
    NSString *name = text(app[@"name"]);
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:name message:[NSString stringWithFormat:EL(@"fp.apps.ask"), name] preferredStyle:UIAlertControllerStyleActionSheet];
    [sheet addAction:[UIAlertAction actionWithTitle:EL(@"fp.ipa.decrypt") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *identifier = text(app[@"id"]);
        if (self->_asked[identifier]) return;
        NSDate *now = NSDate.date;
        NSString *error = ask(identifier, @"fairplay-decrypt");
        if (error) { [self tell:EL(@"error.request") because:error]; return; }
        self->_asked[identifier] = now;
        [self.tableView reloadData];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:EL(@"cancel") style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = cell; sheet.popoverPresentationController.sourceRect = cell.bounds;
    [self presentViewController:sheet animated:YES completion:nil];
}
- (void)offerFile:(NSString *)file {
    if ([_offered containsObject:file]) return;
    [_offered addObject:file]; [self presentShare:file];
}
- (void)presentShare:(NSString *)file {
    UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[[NSURL fileURLWithPath:file]] applicationActivities:nil];
    share.popoverPresentationController.sourceView = self.view;
    share.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1, 1);
    share.completionWithItemsHandler = ^(UIActivityType type, BOOL completed, NSArray *items, NSError *error) {
        if (!completed) return;
        unlink(file.fileSystemRepresentation);
        if ([self->_resultFile isEqual:file]) { self->_resultFile = nil; [self.tableView reloadData]; }
    };
    [self presentViewController:share animated:YES completion:nil];
}
@end

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation AppDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    migrateLegacyCredential();              // an older credential.bin becomes the first entry of the list right away
    EncoreController *home = [EncoreController new], *help = [EncoreController new]; help.troubleshooting = YES;
    FairPlayController *fairplay = [FairPlayController new];
    UINavigationController *first = [[UINavigationController alloc] initWithRootViewController:home];
    UINavigationController *second = [[UINavigationController alloc] initWithRootViewController:help];
    UINavigationController *third = [[UINavigationController alloc] initWithRootViewController:fairplay];
    first.tabBarItem = [[UITabBarItem alloc] initWithTitle:EL(@"home") image:[UIImage systemImageNamed:@"house"] tag:0];
    third.tabBarItem = [[UITabBarItem alloc] initWithTitle:EL(@"fp.tab") image:[UIImage systemImageNamed:@"lock.open"] tag:1];
    second.tabBarItem = [[UITabBarItem alloc] initWithTitle:EL(@"troubleshooting") image:[UIImage systemImageNamed:@"wrench.and.screwdriver"] tag:2];
    UITabBarController *tabs = [UITabBarController new]; tabs.viewControllers = @[first, third, second];
    self.window.rootViewController = tabs;
    [self.window makeKeyAndVisible];
    removeZips();                           // of an export that was cut off
    // Not here: the answer comes from another process. What was asked for before it did not get through, so ask again.
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        if (allowNetwork() && reportsNewer()) dispatch_async(dispatch_get_main_queue(), ^{ [NewerVersions.shared load:YES]; });
    });
    // encore-patch sends them in this app's name.
    [UNUserNotificationCenter.currentNotificationCenter requestAuthorizationWithOptions:UNAuthorizationOptionAlert completionHandler:^(BOOL granted, NSError *error) {}];
    return YES;
}
@end

int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(AppDelegate.class)); }
}

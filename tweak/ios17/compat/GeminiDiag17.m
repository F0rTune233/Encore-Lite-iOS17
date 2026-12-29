// Temporary runtime diagnostics for Gemini's repeated onboarding/TOS dialog. This only observes ObjC-visible methods
// of Gemini's own onboarding classes; it does not change their behaviour or consent state. Enabled only in the main
// com.google.gemini app. The log is collected by the root daemon into /private/var/tmp/encore-gemini-diag.log for
// Export Logs. No full account identifier or credential is written: only a FNV-1a fingerprint of the account ID.
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include <dispatch/dispatch.h>
#include <fcntl.h>
#include <limits.h>
#include <stdarg.h>
#include <stdint.h>
#include <string.h>
#include <sys/param.h>
#include <sys/stat.h>
#include <unistd.h>

static BOOL gEnabled;
static char gLogPath[PATH_MAX];
static NSObject *gLock;

static void diagLog(NSString *format, ...) {
    if (!gEnabled || !gLogPath[0]) return;
    va_list args; va_start(args, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:args]; va_end(args);
    @synchronized (gLock) {
        NSString *line = [message stringByAppendingString:@"\n"];
        NSData *data = [line dataUsingEncoding:NSUTF8StringEncoding];
        int fd = open(gLogPath, O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC, 0644);
        if (fd >= 0) { write(fd, data.bytes, data.length); close(fd); }
    }
}

static uint64_t fingerprint(NSString *text) {
    const unsigned char *bytes = (const unsigned char *)text.UTF8String; size_t length = strlen((const char *)bytes);
    uint64_t hash = 1469598103934665603ULL;
    for (size_t i = 0; i < length; i++) { hash ^= bytes[i]; hash *= 1099511628211ULL; }
    return hash;
}
static NSString *accountTag(id account) {
    if (!account) return @"nil";
    if ([account isKindOfClass:NSString.class]) {
        NSString *value = account;
        if (!value.length) return @"empty";
        if ([value rangeOfString:@"NoAccountID"].location != NSNotFound) return value;
        return [NSString stringWithFormat:@"len=%lu fnv=%016llx", (unsigned long)value.length, (unsigned long long)fingerprint(value)];
    }
    NSString *className = NSStringFromClass([account class]), *identifier = nil;
    for (NSString *name in @[@"identifier", @"gaiaID", @"accountID"]) {
        SEL selector = NSSelectorFromString(name);
        if ([account respondsToSelector:selector]) {
            id value = ((id (*)(id, SEL))objc_msgSend)(account, selector);
            if ([value isKindOfClass:NSString.class] && [value length]) { identifier = value; break; }
        }
    }
    if (!identifier.length && [account respondsToSelector:@selector(description)]) {
        id value = ((id (*)(id, SEL))objc_msgSend)(account, @selector(description));
        if ([value isKindOfClass:NSString.class] && [value length]) identifier = value;
    }
    if (!identifier.length) return [NSString stringWithFormat:@"class=%@ id=none", className];
    BOOL noAccount = [className rangeOfString:@"NoAccount" options:NSCaseInsensitiveSearch].location != NSNotFound ||
        [identifier rangeOfString:@"NO_ACCOUNT" options:NSCaseInsensitiveSearch].location != NSNotFound ||
        [identifier rangeOfString:@"NoAccount" options:NSCaseInsensitiveSearch].location != NSNotFound;
    if (noAccount) return [NSString stringWithFormat:@"class=%@ id=%@", className, identifier];
    return [NSString stringWithFormat:@"class=%@ idLen=%lu fnv=%016llx", className, (unsigned long)identifier.length,
            (unsigned long long)fingerprint(identifier)];
}

// The storage/manager may be constructed before this library's constructor runs (its init methods were not seen in
// the .30 log). At the first manager getter, try KVC and the ObjC ivar list for the account ID/onboarding storage so
// the log still shows which account scope is in use. Only object-valued ivars are printed, through accountTag.
static void logManagerContext(id manager) {
    static void *last = NULL;
    if (!manager || last == (__bridge void *)manager) return;
    last = (__bridge void *)manager;
    id account = nil, storage = nil;
    @try { account = [manager valueForKey:@"accountID"]; } @catch (NSException *e) {}
    if (!account) @try { account = [manager valueForKey:@"gaiaAccountID"]; } @catch (NSException *e) {}
    @try { storage = [manager valueForKey:@"onboardingStorage"]; } @catch (NSException *e) {}
    diagLog(@"manager.context account=%@ storage=%@ self=%p", accountTag(account), storage ? NSStringFromClass([storage class]) : @"nil", manager);
    unsigned int count = 0; Ivar *ivars = class_copyIvarList([manager class], &count);
    for (unsigned int i = 0; ivars && i < count; i++) {
        const char *name = ivar_getName(ivars[i]);
        if (!name || (!strstr(name, "account") && !strstr(name, "storage") && !strstr(name, "gaia"))) continue;
        id value = nil;
        @try { value = object_getIvar(manager, ivars[i]); } @catch (NSException *e) {}
        if (value) diagLog(@"manager.ivar %s class=%@ account=%@", name, NSStringFromClass([value class]), accountTag(value));
    }
    free(ivars);
    if (storage) {
        id store = nil;
        @try { store = [storage valueForKey:@"store"]; } @catch (NSException *e) {}
        if (store) diagLog(@"manager.context store class=%@", NSStringFromClass([store class]));
    }
}

static BOOL openDiagLog(void) {
    NSMutableArray<NSString *> *paths = [NSMutableArray arrayWithObject:@"/private/var/tmp/encore-gemini-diag-gemini.log"];
    NSString *caches = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject;
    NSString *documents = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    NSString *temporary = NSTemporaryDirectory();
    NSArray<NSString *> *dirs = [NSArray arrayWithObjects:caches ?: @"", documents ?: @"", temporary ?: @"", nil];
    for (NSString *dir in dirs)
        if (dir.length) [paths addObject:[dir stringByAppendingPathComponent:@"encore-gemini-diag-gemini.log"]];
    for (NSString *path in paths) {
        int fd = open(path.fileSystemRepresentation, O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC, 0644);
        if (fd >= 0) { close(fd); snprintf(gLogPath, sizeof gLogPath, "%s", path.fileSystemRepresentation); return YES; }
    }
    return NO;
}

static void hookMethod(Class cls, const char *selector, IMP replacement, IMP *original, const char *label) {
    Method method = cls ? class_getInstanceMethod(cls, sel_registerName(selector)) : NULL;
    if (!method) { diagLog(@"missing %s -%s", cls ? class_getName(cls) : "?", selector); return; }
    *original = method_setImplementation(method, replacement);
    diagLog(@"hooked %s -%s (%s)", class_getName(cls), selector, label);
}

#define ENC_BOOL_GETTER(tag, label) \
    static IMP g_##tag; \
    static BOOL tag(id self, SEL _cmd) { \
        BOOL value = g_##tag ? ((BOOL (*)(id, SEL))g_##tag)(self, _cmd) : NO; \
        diagLog(@"%s self=%p -> %d", label, self, (int)value); \
        return value; \
    }
#define ENC_BOOL_SETTER(tag, label) \
    static IMP g_##tag; \
    static void tag(id self, SEL _cmd, BOOL value) { \
        diagLog(@"%s self=%p arg=%d", label, self, (int)value); \
        if (g_##tag) ((void (*)(id, SEL, BOOL))g_##tag)(self, _cmd, value); \
    }
#define ENC_ENTRY_0(tag, label) \
    static IMP g_##tag; \
    static id tag(id self, SEL _cmd) { \
        diagLog(@"%s self=%p", label, self); \
        return g_##tag ? ((id (*)(id, SEL))g_##tag)(self, _cmd) : nil; \
    }
#define ENC_ENTRY_1(tag, label) \
    static IMP g_##tag; \
    static id tag(id self, SEL _cmd, id first) { \
        diagLog(@"%s self=%p arg=%p", label, self, first); \
        return g_##tag ? ((id (*)(id, SEL, id))g_##tag)(self, _cmd, first) : nil; \
    }
#define ENC_ENTRY_2(tag, label) \
    static IMP g_##tag; \
    static id tag(id self, SEL _cmd, id first, id second) { \
        diagLog(@"%s self=%p arg=%p arg2=%p", label, self, first, second); \
        return g_##tag ? ((id (*)(id, SEL, id, id))g_##tag)(self, _cmd, first, second) : nil; \
    }
#define ENC_ENTRY_1_BOOL(tag, label) \
    static IMP g_##tag; \
    static id tag(id self, SEL _cmd, id first, BOOL second) { \
        diagLog(@"%s self=%p arg=%p arg2=%d", label, self, first, (int)second); \
        return g_##tag ? ((id (*)(id, SEL, id, BOOL))g_##tag)(self, _cmd, first, second) : nil; \
    }

// ASTOnboardingStorageImpl: the persisted TOS/onboarding flags and their setters.
ENC_BOOL_GETTER(stAccepted, "storage.isTermsOfServiceAccepted")
ENC_BOOL_GETTER(stCompleted, "storage.isOnboardingCompleted")
ENC_BOOL_GETTER(stShown, "storage.hasShownBlockingOOBEInterstitial")
ENC_BOOL_GETTER(stServerAccepted, "storage.isTermsOfServiceAcceptedOnServer")
ENC_BOOL_GETTER(stSessionAccepted, "storage.didAcceptTosInCurrentSession")
ENC_BOOL_GETTER(stBlockingEnabled, "storage.isEnableBlockingOOBEInterstitial")
ENC_BOOL_GETTER(stNonFastTrack, "storage.isEnableNonFastTrackBlockingOOBE")
ENC_BOOL_GETTER(stServerDriven, "storage.isEnableServerDrivenOnboarding")
ENC_BOOL_GETTER(stServerDrivenDone, "storage.isServerDrivenOnboardingComplete")
ENC_BOOL_GETTER(stOobeV7, "storage.isEnableOobeV7Copy")
ENC_BOOL_SETTER(stSetAccepted, "storage.setTermsOfServiceAccepted")
ENC_BOOL_SETTER(stSetCompleted, "storage.setOnboardingCompleted")
ENC_BOOL_SETTER(stSetShown, "storage.setShownBlockingOOBEInterstitial")
ENC_BOOL_SETTER(stSetServerAccepted, "storage.setTermsOfServiceAcceptedOnServer")
ENC_BOOL_SETTER(stSetSessionAccepted, "storage.setDidAcceptTosInCurrentSession")
ENC_BOOL_SETTER(stSetBlockingEnabled, "storage.setEnableBlockingOOBEInterstitial")
ENC_BOOL_SETTER(stSetNonFastTrack, "storage.setEnableNonFastTrackBlockingOOBE")
static IMP g_stLiveVersion;
static int stLiveVersion(id self, SEL _cmd) {
    int value = g_stLiveVersion ? ((int (*)(id, SEL))g_stLiveVersion)(self, _cmd) : 0;
    diagLog(@"storage.liveTermsVersionAcceptedOnServer self=%p -> %d", self, value);
    return value;
}
static IMP g_stSetLiveVersion;
static void stSetLiveVersion(id self, SEL _cmd, int value) {
    diagLog(@"storage.setLiveTermsVersionAcceptedOnServer self=%p arg=%d", self, value);
    if (g_stSetLiveVersion) ((void (*)(id, SEL, int))g_stSetLiveVersion)(self, _cmd, value);
}
static IMP g_stInit;
static id stInit(id self, SEL _cmd, id accountID) {
    diagLog(@"storage.init account=%@ self=%p", accountTag(accountID), self);
    id result = g_stInit ? ((id (*)(id, SEL, id))g_stInit)(self, _cmd, accountID) : nil;
    diagLog(@"storage.init done self=%p result=%p", self, result);
    return result;
}

// GEMTermsOfServiceManagerImpl: the gate and the TOS presentation/accept objects.
ENC_BOOL_GETTER(tosAccepted, "manager.isTermsOfServiceAccepted")
ENC_BOOL_GETTER(tosFastTrack, "manager.isEligibleForFastTrack")
static IMP g_tosPresent;
static BOOL tosPresent(id self, SEL _cmd, id host, BOOL first) {
    logManagerContext(self);
    diagLog(@"manager.presentZeroStateTermsOfServiceIfNeeded self=%p host=%p first=%d", self, host, (int)first);
    BOOL value = g_tosPresent ? ((BOOL (*)(id, SEL, id, BOOL))g_tosPresent)(self, _cmd, host, first) : NO;
    diagLog(@"manager.presentZeroStateTermsOfServiceIfNeeded -> %d", (int)value);
    return value;
}
ENC_ENTRY_1(tosStartOnboarding, "manager.startZeroStateStartupOnboardingIfNeeded")
ENC_ENTRY_2(tosSendAccept, "manager.sendAcceptTermsOfServiceRPC")
ENC_ENTRY_2(tosAcceptComplete, "manager.acceptTermsOfServiceAndCompleteOnboarding")
ENC_ENTRY_0(tosCompleteIfServer, "manager.completeOnboardingIfTermsOfServiceAcceptedOnServer")
ENC_ENTRY_0(tosGetVersion, "manager.getTermsOfServiceVersion")
ENC_ENTRY_0(tosLogBlockingReason, "manager.logBlockingOOBEEvaluationReason")
static IMP g_tosDialogType;
static NSInteger tosDialogType(id self, SEL _cmd) {
    logManagerContext(self);
    NSInteger value = g_tosDialogType ? ((NSInteger (*)(id, SEL))g_tosDialogType)(self, _cmd) : 0;
    diagLog(@"manager.requiredTermsOfServiceDialogType self=%p -> %ld", self, (long)value);
    return value;
}
static IMP g_tosBlockingReason;
static NSInteger tosBlockingReason(id self, SEL _cmd) {
    logManagerContext(self);
    NSInteger value = g_tosBlockingReason ? ((NSInteger (*)(id, SEL))g_tosBlockingReason)(self, _cmd) : 0;
    diagLog(@"manager.blockingOOBEEvaluationReason self=%p -> %ld", self, (long)value);
    return value;
}
ENC_ENTRY_2(oobeCoordinatorStart, "blockingOOBE.startInWindow")

// ASTOnboardingManagerImpl (signed in, Gaia account) and ASTOnboardingManagerSignedOutImpl (NO_ACCOUNT).
static IMP g_mgrInit;
static id mgrInit(id self, SEL _cmd, id gaiaID, id storage) {
    diagLog(@"onboardingManager.init gaia=%@ storage=%p self=%p", accountTag(gaiaID), storage, self);
    return g_mgrInit ? ((id (*)(id, SEL, id, id))g_mgrInit)(self, _cmd, gaiaID, storage) : nil;
}
static IMP g_signedOutInit;
static id signedOutInit(id self, SEL _cmd, id noAccountID) {
    diagLog(@"onboardingManager.signedOut.init noAccount=%@ self=%p", accountTag(noAccountID), self);
    return g_signedOutInit ? ((id (*)(id, SEL, id))g_signedOutInit)(self, _cmd, noAccountID) : nil;
}

// ROBWorkspaceServiceImpl / ROBWorkspaceStorageServiceImpl / ROBFlagsServiceImpl: the OOBE-update and dev overrides.
ENC_BOOL_GETTER(wsOobeUpdate, "workspace.isOOBEUpdateRequired")
ENC_BOOL_GETTER(wsWorkspaceUser, "workspace.isWorkspaceUser")
ENC_BOOL_GETTER(wsDataProtected, "workspace.showDataProtectedOOBE")
ENC_BOOL_GETTER(wsDataProtectedUser, "workspace.isDataProtectedUser")
ENC_ENTRY_0(wsResetOobeUpdate, "workspace.resetOOBEUpdateRequired")
ENC_BOOL_GETTER(wsStorageEssOobe, "workspaceStorage.essOOBEUpdateRequired")
ENC_BOOL_SETTER(wsStorageSetEssOobe, "workspaceStorage.setEssOOBEUpdateRequired")
ENC_BOOL_GETTER(flagsForcedOnboarding, "flags.isForcedOnboardingForDevEnabled")

// ROBOnboardingUtilsServiceImpl: the accept entry points.
static IMP g_obInit;
static id obInit(id self, SEL _cmd, id accountID) {
    diagLog(@"onboardingUtils.init account=%@ self=%p", accountTag(accountID), self);
    return g_obInit ? ((id (*)(id, SEL, id))g_obInit)(self, _cmd, accountID) : nil;
}
ENC_ENTRY_2(obAcceptFastTrack, "onboardingUtils.acceptFastTrackTermsOfService")
ENC_ENTRY_2(obAcceptFastTrackRPC, "onboardingUtils.acceptFastTrackTermsOfServiceRPC")

static void installHooks(void) {
    Class storage = objc_getClass("ASTOnboardingStorageImpl");
    if (storage) {
        hookMethod(storage, "initWithAccountID:", (IMP)stInit, &g_stInit, "storage.init");
        hookMethod(storage, "isTermsOfServiceAccepted", (IMP)stAccepted, &g_stAccepted, "storage.isTermsOfServiceAccepted");
        hookMethod(storage, "setTermsOfServiceAccepted:", (IMP)stSetAccepted, &g_stSetAccepted, "storage.setTermsOfServiceAccepted");
        hookMethod(storage, "isOnboardingCompleted", (IMP)stCompleted, &g_stCompleted, "storage.isOnboardingCompleted");
        hookMethod(storage, "setOnboardingCompleted:", (IMP)stSetCompleted, &g_stSetCompleted, "storage.setOnboardingCompleted");
        hookMethod(storage, "hasShownBlockingOOBEInterstitial", (IMP)stShown, &g_stShown, "storage.hasShownBlockingOOBEInterstitial");
        hookMethod(storage, "setShownBlockingOOBEInterstitial:", (IMP)stSetShown, &g_stSetShown, "storage.setShownBlockingOOBEInterstitial");
        hookMethod(storage, "isTermsOfServiceAcceptedOnServer", (IMP)stServerAccepted, &g_stServerAccepted, "storage.isTermsOfServiceAcceptedOnServer");
        hookMethod(storage, "setTermsOfServiceAcceptedOnServer:", (IMP)stSetServerAccepted, &g_stSetServerAccepted, "storage.setTermsOfServiceAcceptedOnServer");
        hookMethod(storage, "didAcceptTosInCurrentSession", (IMP)stSessionAccepted, &g_stSessionAccepted, "storage.didAcceptTosInCurrentSession");
        hookMethod(storage, "setDidAcceptTosInCurrentSession:", (IMP)stSetSessionAccepted, &g_stSetSessionAccepted, "storage.setDidAcceptTosInCurrentSession");
        hookMethod(storage, "isEnableBlockingOOBEInterstitial", (IMP)stBlockingEnabled, &g_stBlockingEnabled, "storage.isEnableBlockingOOBEInterstitial");
        hookMethod(storage, "setEnableBlockingOOBEInterstitial:", (IMP)stSetBlockingEnabled, &g_stSetBlockingEnabled, "storage.setEnableBlockingOOBEInterstitial");
        hookMethod(storage, "isEnableNonFastTrackBlockingOOBE", (IMP)stNonFastTrack, &g_stNonFastTrack, "storage.isEnableNonFastTrackBlockingOOBE");
        hookMethod(storage, "setEnableNonFastTrackBlockingOOBE:", (IMP)stSetNonFastTrack, &g_stSetNonFastTrack, "storage.setEnableNonFastTrackBlockingOOBE");
        hookMethod(storage, "isEnableServerDrivenOnboarding", (IMP)stServerDriven, &g_stServerDriven, "storage.isEnableServerDrivenOnboarding");
        hookMethod(storage, "isServerDrivenOnboardingComplete", (IMP)stServerDrivenDone, &g_stServerDrivenDone, "storage.isServerDrivenOnboardingComplete");
        hookMethod(storage, "isEnableOobeV7Copy", (IMP)stOobeV7, &g_stOobeV7, "storage.isEnableOobeV7Copy");
        hookMethod(storage, "liveTermsVersionAcceptedOnServer", (IMP)stLiveVersion, &g_stLiveVersion, "storage.liveTermsVersionAcceptedOnServer");
        hookMethod(storage, "setLiveTermsVersionAcceptedOnServer:", (IMP)stSetLiveVersion, &g_stSetLiveVersion, "storage.setLiveTermsVersionAcceptedOnServer");
    } else diagLog(@"missing class ASTOnboardingStorageImpl");

    Class manager = objc_getClass("GEMTermsOfServiceManagerImpl");
    if (manager) {
        hookMethod(manager, "isTermsOfServiceAccepted", (IMP)tosAccepted, &g_tosAccepted, "manager.isTermsOfServiceAccepted");
        hookMethod(manager, "isEligibleForFastTrack", (IMP)tosFastTrack, &g_tosFastTrack, "manager.isEligibleForFastTrack");
        hookMethod(manager, "presentZeroStateTermsOfServiceIfNeededFromHost:isFirstViewAppearance:", (IMP)tosPresent, &g_tosPresent, "manager.presentZeroStateTermsOfServiceIfNeeded");
        hookMethod(manager, "startZeroStateStartupOnboardingIfNeededFromHost:", (IMP)tosStartOnboarding, &g_tosStartOnboarding, "manager.startZeroStateStartupOnboardingIfNeeded");
        hookMethod(manager, "sendAcceptTermsOfServiceRPCWithDisclaimerInfo:completion:", (IMP)tosSendAccept, &g_tosSendAccept, "manager.sendAcceptTermsOfServiceRPC");
        hookMethod(manager, "acceptTermsOfServiceAndCompleteOnboardingWithDisclaimerInfo:completion:", (IMP)tosAcceptComplete, &g_tosAcceptComplete, "manager.acceptTermsOfServiceAndCompleteOnboarding");
        hookMethod(manager, "completeOnboardingIfTermsOfServiceAcceptedOnServer", (IMP)tosCompleteIfServer, &g_tosCompleteIfServer, "manager.completeOnboardingIfTermsOfServiceAcceptedOnServer");
        hookMethod(manager, "getTermsOfServiceVersion", (IMP)tosGetVersion, &g_tosGetVersion, "manager.getTermsOfServiceVersion");
        hookMethod(manager, "logBlockingOOBEEvaluationReason", (IMP)tosLogBlockingReason, &g_tosLogBlockingReason, "manager.logBlockingOOBEEvaluationReason");
        hookMethod(manager, "requiredTermsOfServiceDialogType", (IMP)tosDialogType, &g_tosDialogType, "manager.requiredTermsOfServiceDialogType");
        hookMethod(manager, "blockingOOBEEvaluationReason", (IMP)tosBlockingReason, &g_tosBlockingReason, "manager.blockingOOBEEvaluationReason");
    } else diagLog(@"missing class GEMTermsOfServiceManagerImpl");

    Class onboardingManager = objc_getClass("ASTOnboardingManagerImpl");
    if (onboardingManager)
        hookMethod(onboardingManager, "initWithGaiaAccountID:onboardingStorage:", (IMP)mgrInit, &g_mgrInit, "onboardingManager.init");
    else diagLog(@"missing class ASTOnboardingManagerImpl");
    Class signedOutManager = objc_getClass("ASTOnboardingManagerSignedOutImpl");
    if (signedOutManager)
        hookMethod(signedOutManager, "initWithNoAccountID:", (IMP)signedOutInit, &g_signedOutInit, "onboardingManager.signedOut.init");
    else diagLog(@"missing class ASTOnboardingManagerSignedOutImpl");

    Class blockingOOBE = objc_getClass("GEMBlockingOOBEInterstitialCoordinator");
    if (blockingOOBE)
        hookMethod(blockingOOBE, "startInWindow:onCompletion:", (IMP)oobeCoordinatorStart, &g_oobeCoordinatorStart, "blockingOOBE.startInWindow");
    else diagLog(@"missing class GEMBlockingOOBEInterstitialCoordinator");

    Class workspace = objc_getClass("ROBWorkspaceServiceImpl");
    if (workspace) {
        hookMethod(workspace, "isOOBEUpdateRequired", (IMP)wsOobeUpdate, &g_wsOobeUpdate, "workspace.isOOBEUpdateRequired");
        hookMethod(workspace, "isWorkspaceUser", (IMP)wsWorkspaceUser, &g_wsWorkspaceUser, "workspace.isWorkspaceUser");
        hookMethod(workspace, "showDataProtectedOOBE", (IMP)wsDataProtected, &g_wsDataProtected, "workspace.showDataProtectedOOBE");
        hookMethod(workspace, "isDataProtectedUser", (IMP)wsDataProtectedUser, &g_wsDataProtectedUser, "workspace.isDataProtectedUser");
        hookMethod(workspace, "resetOOBEUpdateRequired", (IMP)wsResetOobeUpdate, &g_wsResetOobeUpdate, "workspace.resetOOBEUpdateRequired");
    } else diagLog(@"missing class ROBWorkspaceServiceImpl");

    Class workspaceStorage = objc_getClass("ROBWorkspaceStorageServiceImpl");
    if (workspaceStorage) {
        hookMethod(workspaceStorage, "essOOBEUpdateRequired", (IMP)wsStorageEssOobe, &g_wsStorageEssOobe, "workspaceStorage.essOOBEUpdateRequired");
        hookMethod(workspaceStorage, "setEssOOBEUpdateRequired:", (IMP)wsStorageSetEssOobe, &g_wsStorageSetEssOobe, "workspaceStorage.setEssOOBEUpdateRequired");
    } else diagLog(@"missing class ROBWorkspaceStorageServiceImpl");

    Class flags = objc_getClass("ROBFlagsServiceImpl");
    if (flags) hookMethod(flags, "isForcedOnboardingForDevEnabled", (IMP)flagsForcedOnboarding, &g_flagsForcedOnboarding, "flags.isForcedOnboardingForDevEnabled");
    else diagLog(@"missing class ROBFlagsServiceImpl");

    Class onboarding = objc_getClass("ROBOnboardingUtilsServiceImpl");
    if (onboarding) {
        hookMethod(onboarding, "initWithAccountID:", (IMP)obInit, &g_obInit, "onboardingUtils.init");
        hookMethod(onboarding, "acceptFastTrackTermsOfServiceWithDisclaimerInfo:completion:", (IMP)obAcceptFastTrack, &g_obAcceptFastTrack, "onboardingUtils.acceptFastTrackTermsOfService");
        hookMethod(onboarding, "acceptFastTrackTermsOfServiceRPCWithDisclaimerInfo:completion:", (IMP)obAcceptFastTrackRPC, &g_obAcceptFastTrackRPC, "onboardingUtils.acceptFastTrackTermsOfServiceRPC");
    } else diagLog(@"missing class ROBOnboardingUtilsServiceImpl");
}

__attribute__((constructor))
static void installGeminiDiagnostics(void) {
    @autoreleasepool {
        NSString *bundle = NSBundle.mainBundle.bundleIdentifier;
        if (![bundle isEqualToString:@"com.google.gemini"]) return;
        gLock = [NSObject new];
        if (!openDiagLog()) return;
        gEnabled = YES;
        diagLog(@"=== Gemini diagnostics %@ bundle=%@ pid=%d uid=%d diag=5 path=%s ===", NSDate.date, bundle, (int)getpid(), (int)getuid(), gLogPath);
        installHooks();
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            diagLog(@"later ProcessInfo=%@ UIDevice=%@", NSProcessInfo.processInfo.operatingSystemVersionString, UIDevice.currentDevice.systemVersion);
        });
    }
}

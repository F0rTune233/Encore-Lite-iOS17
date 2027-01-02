// clang -fobjc-arc -Wall -Werror -DENCORE_SYSTEM=17 -DENCORE_IOS26 -framework Foundation -lsqlite3 tweak/tests/StoreVersion.m -o /tmp/version && /tmp/version
// What Apple is asked for on the iOS 26 extended build. On a Mac none of the switches' files exist: compatibility is
// on and decrypt.day off.
// hermes v5 is bundled, so apps that require iOS 26 or 27 need no saved FairPlay credential (a signed-in App Store
// account is still required when encore-patch decrypts them). This test sets up no credential files and needs no
// FairPlay setup. It runs as the host binary StoreVersion, not as App Store, appstored or installd, so storeVersion(),
// storeBuild() and pageVersion() report 27.2.1/24B156 here, and per-app routing is checked through the routing helpers.
#import "../installer/EncoreInstaller.m"
#include <assert.h>
#include <sqlite3.h>
#import "../../shims/common/SystemVersion.h"

static NSDictionary *asked(NSString *url, NSDictionary *body, NSPropertyListFormat format) {
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:url]];
    request.HTTPBody = [NSPropertyListSerialization dataWithPropertyList:body format:format options:0 error:nil];
    NSURLRequest *result = withStoreVersion(request); NSPropertyListFormat actual;
    NSDictionary *parsed = [NSPropertyListSerialization propertyListWithData:result.HTTPBody options:0 format:&actual error:nil];
    assert(actual == format);
    if (result != request) assert([result valueForHTTPHeaderField:@"Content-Length"].integerValue == (NSInteger)result.HTTPBody.length);
    return parsed;
}

@interface FakePurchase : NSObject
@property (nonatomic, copy) NSNumber *itemID;
@property (nonatomic, copy) NSString *bundleID;
@property (nonatomic, copy) NSString *buyParameters;
@property (nonatomic) NSInteger scalarID;
@end
@implementation FakePurchase
@end

static NSMutableURLRequest *buyRequestWithBody(NSDictionary *body) {
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:
        [NSURL URLWithString:@"https://p25-buy.itunes.apple.com/WebObjects/MZBuy.woa/wa/buyProduct"]];
    request.HTTPBody = [NSPropertyListSerialization dataWithPropertyList:body format:NSPropertyListXMLFormat_v1_0 options:0 error:nil];
    [request setValue:@"StoreServices/1.0 iOS/17.0 build/21A329 (iPhone; CPU iPhone OS 17_0 like Mac OS X)" forHTTPHeaderField:@"User-Agent"];
    [request setValue:@"<iPhone OS;17.0;21A329>; iPhone" forHTTPHeaderField:@"X-MMe-Client-Info"];
    return request;
}
static NSMutableURLRequest *buyRequest(NSString *minimum) {
    return buyRequestWithBody(@{@"buyParameters": [NSString stringWithFormat:@"salableAdamId=123456&minimumOSVersion=%@", minimum],
                                @"osVersion": @"17.0", @"mtOsVersion": @"17.0", @"osBuildNumber": @"21A329",
                                @"mtOsBuildNumber": @"21A329", @"salableAdamId": @123456});
}
// A buy that names no app and no minimum, so neither Apple's lookup nor the installed-apps lookup can answer for it.
static NSMutableURLRequest *buyRequestWithoutMinimum(void) {
    return buyRequestWithBody(@{@"buyParameters": @"productType=C&price=0",
                                @"osVersion": @"17.0", @"mtOsVersion": @"17.0", @"osBuildNumber": @"21A329",
                                @"mtOsBuildNumber": @"21A329"});
}

static int rows(sqlite3 *db, const char *sql) {
    sqlite3_stmt *statement = NULL;
    assert(sqlite3_prepare_v2(db, sql, -1, &statement, NULL) == SQLITE_OK);
    assert(sqlite3_step(statement) == SQLITE_ROW);
    int count = sqlite3_column_int(statement, 0);
    sqlite3_finalize(statement);
    return count;
}
static sqlite3 *database(NSString *path, const char *sql) {
    sqlite3 *db = NULL;
    assert(sqlite3_open(path.UTF8String, &db) == SQLITE_OK && sqlite3_exec(db, sql, NULL, NULL, NULL) == SQLITE_OK);
    return db;
}

int main(void) {
    @autoreleasepool {
        NSString *buy = @"https://p25-buy.itunes.apple.com/WebObjects/MZBuy.woa/wa/buyProduct";
        NSDictionary *body = @{@"osVersion": @"16.3.1", @"mtOsVersion": @"16.3.1", @"osBuildNumber": @"20D67", @"salableAdamId": @1};
        // No credential files exist. The extended build still reports the newest store version: a buy body that names an
        // app but no minimum is rewritten to 27.2.1/24B156 and keeps its app id; a non-buy URL is left alone.
        for (NSNumber *format in @[@(NSPropertyListXMLFormat_v1_0), @(NSPropertyListBinaryFormat_v1_0)]) {
            NSDictionary *sent = asked(buy, body, format.unsignedIntegerValue);
            assert([sent[@"osVersion"] isEqual:@"27.2.1"] && [sent[@"mtOsVersion"] isEqual:@"27.2.1"] && [sent[@"osBuildNumber"] isEqual:@"24B156"]);
            assert(!sent[@"mtOsBuildNumber"] && [sent[@"salableAdamId"] isEqual:@1]);
            assert([asked(@"https://example.invalid/buyProduct", body, format.unsignedIntegerValue) isEqual:body]);
        }
        // This process is neither App Store nor a store daemon: a non-daemon store process reports 27.2.1/24B156 and the
        // App Store pages always see 27.2.1. The App Store's own OS-check override no longer asks for a credential, but it
        // is still only for callers inside AppStore.app, so the caller of this host binary gets NO.
        assert([storeVersion() isEqual:@"27.2.1"] && [storeBuild() isEqual:@"24B156"] && [pageVersion() isEqual:@"27.2.1"]);
        assert([buildForVersion(@"27.2.1") isEqual:@"24B156"] && [buildForVersion(@"18.7") isEqual:@"22H20"] && [buildForVersion(@"17.0") isEqual:@"21A329"]);
        assert(!buildForVersion(@"28.0"));
        assert(!appStoreReportsNewer(NULL));
        assert(!appStoreReportsNewer((const void *)&main));
        assert(ELAppleIdentifier(@"com.apple.AppStoreConnect") && ELAppleIdentifier(@"COM.Apple.x") && !ELAppleIdentifier(@"com.apples.reader") && !ELAppleIdentifier(@1));
        assert(ELVersionNumber(@"16.4") > ELVersionNumber(@"16.3.1") && ELVersionNumber(@"16.3.2") > ELVersionNumber(@"16.3.1") && !ELVersionNumber(@"16.bad"));

        // The extended build no longer holds a newer-iOS update: it installs it and adapts it afterwards.
        assert(!kept([NSObject new]));
        // Per-app routing, all with no saved credential: apps that work on iOS 17.0 are fetched as the real 17.0, iOS 18
        // apps as 18.7, and apps that require iOS 26 or 27 as 27.2.1. Apps that need more than 27.2.1 are not routed.
        assert([versionForMinimum(@"16.4") isEqual:@"17.0"]);
        assert([versionForMinimum(@"17.0") isEqual:@"17.0"]);
        assert([versionForMinimum(@"17.0.1") isEqual:@"18.7"]);
        assert([versionForMinimum(@"17.5") isEqual:@"18.7"]);
        assert([versionForMinimum(@"18.7") isEqual:@"18.7"]);
        assert([versionForMinimum(@"18.7.1") isEqual:@"27.2.1"]);
        assert([versionForMinimum(@"18.8") isEqual:@"27.2.1"]);
        assert([versionForMinimum(@"26.0") isEqual:@"27.2.1"]);
        assert([versionForMinimum(@"27.0") isEqual:@"27.2.1"]);
        assert([versionForMinimum(@"27.2.1") isEqual:@"27.2.1"]);
        assert(!versionForMinimum(@"27.2.2"));
        assert(!versionForMinimum(@"27.3"));
        assert(!versionForMinimum(@"28.0"));
        assert(!versionForMinimum(nil) && !versionForMinimum(@"") && !versionForMinimum(@"not.a.version") && !versionForMinimum(@"27.bad"));
        // A buy with no usable minimum falls back to 27.2.1 (hermes opens 26+ apps without a credential); a known minimum
        // above 27.2.1 is still rejected.
        assert([chosenVersionForMinimum(nil) isEqual:@"27.2.1"] && [chosenVersionForMinimum(@"") isEqual:@"27.2.1"]);
        assert([chosenVersionForMinimum(@"not.a.version") isEqual:@"27.2.1"] && [chosenVersionForMinimum(@"18.0") isEqual:@"18.7"]);
        assert(!chosenVersionForMinimum(@"27.2.2") && !chosenVersionForMinimum(@"28.0"));
        NSString *bundleOut = nil;
        assert([minimumForBuy(@{@"buyParameters": @"bundleID=com.example.Bundle&minimumOSVersion=17.5"}, NULL, &bundleOut) isEqual:@"17.5"]);
        assert([bundleOut isEqual:@"com.example.Bundle"]);
        {
            // appstored buys through ASDPurchase/PurchaseService and StoreServices, which do not use AMSURLSession.
            // The purchase object, the request headers and the plist body select one version from the app's minimum.
            FakePurchase *purchase18 = [FakePurchase new];
            purchase18.itemID = @123456; purchase18.bundleID = @"com.example.eighteen";
            purchase18.buyParameters = @"salableAdamId=123456&minimumOSVersion=18.0";
            NSString *track = nil, *bundle = nil, *minimum = nil;
            assert([chosenVersionForPurchase(purchase18, &track, &bundle, &minimum) isEqual:@"18.7"]);
            assert([track isEqual:@"123456"] && [bundle isEqual:@"com.example.eighteen"] && [minimum isEqual:@"18.0"]);
            assert(!objectValueForKeys(purchase18, @[@"scalarID"]));     // a scalar getter is not called as an object

            NSMutableURLRequest *storeRequest = buyRequest(@"18.0");
            NSString *chosen = chosenVersionForStoreRequest(storeRequest, &track, &bundle, &minimum);
            assert([chosen isEqual:@"18.7"] && [track isEqual:@"123456"] && [minimum isEqual:@"18.0"]);
            NSString *agent = [storeRequest valueForHTTPHeaderField:@"User-Agent"];
            rewriteStoreRequestField(storeRequest, @"user-agent", &agent);
            assert([agent containsString:@"iOS/18.7"] && [agent containsString:@"build/22H20"]);
            NSString *info = [storeRequest valueForHTTPHeaderField:@"X-MMe-Client-Info"];
            rewriteStoreRequestField(storeRequest, @"x-mme-client-info", &info);
            assert([info containsString:@"<iPhone OS;18.7;22H20>"]);
            NSString *chosenBody = nil;
            NSData *rewritten = rewriteStoreRequestBody(storeRequest, storeRequest.HTTPBody, &chosenBody);
            NSPropertyListFormat actual = 0;
            NSDictionary *sent = [NSPropertyListSerialization propertyListWithData:rewritten options:0 format:&actual error:nil];
            assert([chosenBody isEqual:@"18.7"] && [sent[@"osVersion"] isEqual:@"18.7"] && [sent[@"mtOsVersion"] isEqual:@"18.7"]);
            assert([sent[@"osBuildNumber"] isEqual:@"22H20"] && [sent[@"mtOsBuildNumber"] isEqual:@"22H20"]);
            assert([sent[@"buyParameters"] isEqual:@"salableAdamId=123456&minimumOSVersion=18.0"]);
            // Already-matching body must not be redundantly re-serialized.
            NSString *chosenAgain = nil;
            NSData *rewrittenAgain = rewriteStoreRequestBody(storeRequest, rewritten, &chosenAgain);
            assert(rewrittenAgain == rewritten && [chosenAgain isEqual:@"18.7"]);
            NSMutableURLRequest *req17 = buyRequest(@"17.0");
            NSString *chosen17 = nil;
            NSData *same17 = rewriteStoreRequestBody(req17, req17.HTTPBody, &chosen17);
            assert(same17 == req17.HTTPBody && [chosen17 isEqual:@"17.0"]);
            storeRequest.HTTPBody = rewritten;
            NSString *length = @"1";
            rewriteStoreRequestField(storeRequest, @"content-length", &length);
            assert(length.integerValue == (NSInteger)rewritten.length);
            NSMutableURLRequest *other = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://example.invalid/buyProduct"]];
            other.HTTPBody = rewritten;
            NSString *untouched = @"StoreServices/1.0 iOS/17.0 build/21A329";
            rewriteStoreRequestField(other, @"User-Agent", &untouched);
            assert([untouched isEqual:@"StoreServices/1.0 iOS/17.0 build/21A329"]);
        }
        {
            // Apps that require iOS 26 or 27 route to 27.2.1 with no saved credential: the purchase object appstored
            // starts, a StoreServices buyProduct request, its headers and its plist body. Apple's lookup may not have
            // answered, or the minimum may be malformed: a buy without a usable minimum also uses 27.2.1. A known minimum
            // above 27.2.1 stays rejected.
            FakePurchase *purchase26 = [FakePurchase new];
            purchase26.buyParameters = @"salableAdamId=123456&minimumOSVersion=26.0";
            NSString *track = nil, *bundle = nil, *minimum = nil;
            assert([chosenVersionForPurchase(purchase26, &track, &bundle, &minimum) isEqual:@"27.2.1"]);
            assert([track isEqual:@"123456"] && !bundle && [minimum isEqual:@"26.0"]);
            NSDictionary *purchase26Dictionary = @{@"itemID": @123456, @"bundleID": @"com.example.twentysix",
                @"buyParameters": @"salableAdamId=123456&minimumOSVersion=26.0"};
            assert([chosenVersionForPurchase(purchase26Dictionary, NULL, NULL, NULL) isEqual:@"27.2.1"]);
            NSDictionary *purchase27 = @{@"itemID": @123456, @"bundleID": @"com.example.twentyseven",
                @"buyParameters": @"salableAdamId=123456&minimumOSVersion=27.2.1"};
            assert([chosenVersionForPurchase(purchase27, NULL, NULL, NULL) isEqual:@"27.2.1"]);
            // No usable minimum: no app named, so neither lookup can answer, and an explicit malformed minimum.
            assert([chosenVersionForPurchase(@{}, NULL, NULL, NULL) isEqual:@"27.2.1"]);
            minimum = @"stale";
            assert([chosenVersionForPurchase(@{@"buyParameters": @"productType=C&price=0"}, NULL, NULL, &minimum) isEqual:@"27.2.1"]);
            assert(!minimum);
            assert([chosenVersionForPurchase(@{@"buyParameters": @"salableAdamId=123456&minimumOSVersion=not.a.version"}, NULL, NULL, NULL) isEqual:@"27.2.1"]);
            NSDictionary *purchase28 = @{@"itemID": @123456, @"bundleID": @"com.example.twentyeight",
                @"buyParameters": @"salableAdamId=123456&minimumOSVersion=28.0"};
            assert(!chosenVersionForPurchase(purchase28, NULL, NULL, NULL));
            assert(!chosenVersionForPurchase(@{@"buyParameters": @"salableAdamId=123456&minimumOSVersion=27.2.2"}, NULL, NULL, NULL));

            NSMutableURLRequest *request28 = buyRequest(@"28.0");
            assert(!chosenVersionForStoreRequest(request28, NULL, NULL, NULL));
            NSString *chosenBody28 = nil;
            NSData *same28 = rewriteStoreRequestBody(request28, request28.HTTPBody, &chosenBody28);
            assert(same28 == request28.HTTPBody && !chosenBody28);

            NSMutableURLRequest *request26 = buyRequest(@"26.0");
            assert([chosenVersionForStoreRequest(request26, &track, &bundle, &minimum) isEqual:@"27.2.1"]);
            assert([track isEqual:@"123456"] && !bundle && [minimum isEqual:@"26.0"]);
            NSString *agent = [request26 valueForHTTPHeaderField:@"User-Agent"];
            rewriteStoreRequestField(request26, @"User-Agent", &agent);
            assert([agent containsString:@"iOS/27.2.1"] && [agent containsString:@"build/24B156"]);
            NSString *info = [request26 valueForHTTPHeaderField:@"X-MMe-Client-Info"];
            rewriteStoreRequestField(request26, @"X-MMe-Client-Info", &info);
            assert([info containsString:@"<iPhone OS;27.2.1;24B156>"]);
            NSString *chosenBody = nil;
            NSData *rewritten = rewriteStoreRequestBody(request26, request26.HTTPBody, &chosenBody);
            NSPropertyListFormat actual = 0;
            NSDictionary *sent = [NSPropertyListSerialization propertyListWithData:rewritten options:0 format:&actual error:nil];
            assert(actual == NSPropertyListXMLFormat_v1_0);
            assert([chosenBody isEqual:@"27.2.1"] && [sent[@"osVersion"] isEqual:@"27.2.1"] && [sent[@"mtOsVersion"] isEqual:@"27.2.1"]);
            assert([sent[@"osBuildNumber"] isEqual:@"24B156"] && [sent[@"mtOsBuildNumber"] isEqual:@"24B156"]);
            assert([sent[@"buyParameters"] isEqual:@"salableAdamId=123456&minimumOSVersion=26.0"]);
            // Already-matching 27.2.1 body must not be redundantly re-serialized either.
            NSString *chosenAgain = nil;
            NSData *rewrittenAgain = rewriteStoreRequestBody(request26, rewritten, &chosenAgain);
            assert(rewrittenAgain == rewritten && [chosenAgain isEqual:@"27.2.1"]);

            // No minimum at all and a malformed minimum also route to 27.2.1 and rewrite both headers and body.
            NSMutableURLRequest *unknown = buyRequestWithoutMinimum();
            NSString *unknownMinimum = @"stale";
            assert([chosenVersionForStoreRequest(unknown, NULL, NULL, &unknownMinimum) isEqual:@"27.2.1"]);
            assert(!unknownMinimum);
            NSString *unknownAgent = [unknown valueForHTTPHeaderField:@"User-Agent"];
            rewriteStoreRequestField(unknown, @"User-Agent", &unknownAgent);
            assert([unknownAgent containsString:@"iOS/27.2.1"] && [unknownAgent containsString:@"build/24B156"]);
            NSString *unknownChosen = nil;
            NSData *unknownBody = rewriteStoreRequestBody(unknown, unknown.HTTPBody, &unknownChosen);
            NSDictionary *unknownSent = [NSPropertyListSerialization propertyListWithData:unknownBody options:0 format:&actual error:nil];
            assert([unknownChosen isEqual:@"27.2.1"] && [unknownSent[@"osVersion"] isEqual:@"27.2.1"] && [unknownSent[@"mtOsVersion"] isEqual:@"27.2.1"]);
            assert([unknownSent[@"osBuildNumber"] isEqual:@"24B156"] && [unknownSent[@"mtOsBuildNumber"] isEqual:@"24B156"]);
            NSMutableURLRequest *invalid = buyRequest(@"not.a.version");
            assert([chosenVersionForStoreRequest(invalid, NULL, NULL, NULL) isEqual:@"27.2.1"]);
            NSString *invalidChosen = nil;
            NSData *invalidBody = rewriteStoreRequestBody(invalid, invalid.HTTPBody, &invalidChosen);
            NSDictionary *invalidSent = [NSPropertyListSerialization propertyListWithData:invalidBody options:0 format:&actual error:nil];
            assert([invalidChosen isEqual:@"27.2.1"] && [invalidSent[@"osVersion"] isEqual:@"27.2.1"] && [invalidSent[@"osBuildNumber"] isEqual:@"24B156"]);
        }

        // appstored's saved update list is forgotten when the version it is told changes. This process always reports
        // 27.2.1 (no credential can change it), so a list saved at 18.7 is forgotten the next time the version is asked
        // for and the new version is recorded as 27.2.1; a list already recorded at 27.2.1 is only added to.
        NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"encore-update-list-%d", getpid()]];
        NSString *persistence = [folder stringByAppendingPathComponent:@"Persistence"], *store = [persistence stringByAppendingPathComponent:@"storeSystem.db"];
        NSFileManager *files = NSFileManager.defaultManager;
        [files removeItemAtPath:folder error:nil];
        assert([files createDirectoryAtPath:persistence withIntermediateDirectories:YES attributes:nil error:nil]);
        sqlite3 *db = database(store, "PRAGMA journal_mode=WAL;"
            "CREATE TABLE app_updates (bundle_id TEXT, update_state INTEGER);"
            "CREATE TABLE mapi_app_update (bundle_id TEXT, update_state INTEGER);"
            "INSERT INTO app_updates VALUES ('waiting', 0), ('also waiting', 0), ('installed', 1), ('installing', 2);"
            "INSERT INTO mapi_app_update VALUES ('newer kind', 0), ('installed', 1)");
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        NSString *const key = @"EncoreLiteListVersion";
        [defaults removeObjectForKey:key];
        forgetOldUpdates();                              // the version is now 27.2.1
        assert(rows(db, "SELECT count(*) FROM app_updates WHERE update_state = 0") == 0 && rows(db, "SELECT count(*) FROM app_updates") == 2);
        assert(rows(db, "SELECT count(*) FROM mapi_app_update") == 1 && [[defaults stringForKey:key] isEqual:@"27.2.1"]);
        // The same version again: a new list is only added to, not forgotten.
        assert(sqlite3_exec(db, "INSERT INTO app_updates VALUES ('waiting', 0), ('also waiting', 0)", NULL, NULL, NULL) == SQLITE_OK);
        forgetOldUpdates();
        assert(rows(db, "SELECT count(*) FROM app_updates WHERE update_state = 0") == 2);
        // A list saved while the store was told 18.7 is forgotten the next time the version is asked for, which records 27.2.1.
        [defaults setObject:@"18.7" forKey:key];
        forgetOldUpdates();
        assert(rows(db, "SELECT count(*) FROM app_updates WHERE update_state = 0") == 0 && [[defaults stringForKey:key] isEqual:@"27.2.1"]);
        // Even with nothing waiting, a stale recorded version is replaced by 27.2.1.
        [defaults setObject:@"18.7" forKey:key];
        forgetOldUpdates();
        assert([[defaults stringForKey:key] isEqual:@"27.2.1"]);
        sqlite3_close(db); [files removeItemAtPath:folder error:nil]; [defaults removeObjectForKey:key];

        // Active download versions. appstored uses the single announced version for the next download and falls back to
        // the 18.7 baseline when none (or more than one conflicting one) is active. A valid 27.2.1 download version now
        // stays active: hermes is bundled, so routing no longer clears it for want of a credential.
        clearDownloadVersion();
        noteDownloadVersion(kLegacyVersion);
        assert([activeDownloadVersion() isEqual:kLegacyVersion]);
        noteDownloadVersion(kVersion);
        assert(!activeDownloadVersion());                 // two conflicting versions: ambiguous, use the baseline
        clearDownloadVersion();
        noteDownloadVersion(kNewestVersion);
        assert([activeDownloadVersion() isEqual:@"27.2.1"]);
        FakePurchase *activePurchase = [FakePurchase new];
        activePurchase.buyParameters = @"salableAdamId=123456&minimumOSVersion=26.0";
        assert([chosenVersionForPurchase(activePurchase, NULL, NULL, NULL) isEqual:@"27.2.1"]);
        assert([activeDownloadVersion() isEqual:@"27.2.1"]);         // routing did not clear it
        NSMutableURLRequest *activeRequest = buyRequest(@"26.0");
        assert([chosenVersionForStoreRequest(activeRequest, NULL, NULL, NULL) isEqual:@"27.2.1"]);
        assert([activeDownloadVersion() isEqual:@"27.2.1"]);
        NSString *activeChosen = nil;
        rewriteStoreRequestBody(activeRequest, activeRequest.HTTPBody, &activeChosen);
        assert([activeChosen isEqual:@"27.2.1"] && [activeDownloadVersion() isEqual:@"27.2.1"]);
        NSString *activeAgent = [activeRequest valueForHTTPHeaderField:@"User-Agent"];
        rewriteStoreRequestField(activeRequest, @"User-Agent", &activeAgent);
        assert([activeAgent containsString:@"iOS/27.2.1"] && [activeDownloadVersion() isEqual:@"27.2.1"]);
        // A later 18.7 announcement joins the still-active 27.2.1; the two conflict, so the daemon uses the baseline
        // until one expires. (With the old credential gate the 27.2.1 entry would have been cleared instead.)
        NSMutableURLRequest *active18 = buyRequest(@"18.0");
        NSString *active18Agent = [active18 valueForHTTPHeaderField:@"User-Agent"];
        rewriteStoreRequestField(active18, @"User-Agent", &active18Agent);
        assert([active18Agent containsString:@"iOS/18.7"] && [active18Agent containsString:@"build/22H20"]);
        assert(!activeDownloadVersion());
        clearDownloadVersion();

        // Exercise the request hooks themselves: StoreServices may set body, URL and headers in any order, so the
        // version-bearing fields and Content-Length must settle on the chosen version.
        hookPurchaseRequests();
        NSString *buyURL = @"https://p25-buy.itunes.apple.com/WebObjects/MZBuy.woa/wa/buyProduct";
        NSDictionary *autoBody = @{@"buyParameters": @"salableAdamId=123456&minimumOSVersion=18.0",
                                   @"osVersion": @"17.0", @"mtOsVersion": @"17.0", @"osBuildNumber": @"21A329",
                                   @"salableAdamId": @123456};
        NSData *autoData = [NSPropertyListSerialization dataWithPropertyList:autoBody format:NSPropertyListXMLFormat_v1_0 options:0 error:nil];
        NSMutableURLRequest *hooked = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:buyURL]];
        hooked.HTTPBody = autoData;
        [hooked setValue:@"1" forHTTPHeaderField:@"Content-Length"];
        [hooked setValue:@"StoreServices/1.0 iOS/17.0 build/21A329" forHTTPHeaderField:@"User-Agent"];
        [hooked addValue:@"<iPhone OS;17.0;21A329>; iPhone" forHTTPHeaderField:@"X-MMe-Client-Info"];
        NSPropertyListFormat actual = 0;
        NSDictionary *autoSent = [NSPropertyListSerialization propertyListWithData:hooked.HTTPBody options:0 format:&actual error:nil];
        assert([autoSent[@"osVersion"] isEqual:@"18.7"] && [autoSent[@"osBuildNumber"] isEqual:@"22H20"]);
        assert([[hooked valueForHTTPHeaderField:@"User-Agent"] containsString:@"iOS/18.7"]);
        assert([[hooked valueForHTTPHeaderField:@"X-MMe-Client-Info"] containsString:@"<iPhone OS;18.7;22H20>"]);
        assert([[hooked valueForHTTPHeaderField:@"Content-Length"] integerValue] == (NSInteger)hooked.HTTPBody.length);

        // The same set order for an app that requires iOS 26: the hooks route it through 27.2.1 without any credential.
        NSDictionary *autoBody26 = @{@"buyParameters": @"salableAdamId=123456&minimumOSVersion=26.0",
                                     @"osVersion": @"17.0", @"mtOsVersion": @"17.0", @"osBuildNumber": @"21A329",
                                     @"salableAdamId": @123456};
        NSData *autoData26 = [NSPropertyListSerialization dataWithPropertyList:autoBody26 format:NSPropertyListXMLFormat_v1_0 options:0 error:nil];
        NSMutableURLRequest *hooked26 = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:buyURL]];
        hooked26.HTTPBody = autoData26;
        [hooked26 setValue:@"1" forHTTPHeaderField:@"Content-Length"];
        [hooked26 setValue:@"StoreServices/1.0 iOS/17.0 build/21A329" forHTTPHeaderField:@"User-Agent"];
        [hooked26 addValue:@"<iPhone OS;17.0;21A329>; iPhone" forHTTPHeaderField:@"X-MMe-Client-Info"];
        NSDictionary *autoSent26 = [NSPropertyListSerialization propertyListWithData:hooked26.HTTPBody options:0 format:&actual error:nil];
        assert([autoSent26[@"osVersion"] isEqual:@"27.2.1"] && [autoSent26[@"mtOsVersion"] isEqual:@"27.2.1"] && [autoSent26[@"osBuildNumber"] isEqual:@"24B156"]);
        assert([[hooked26 valueForHTTPHeaderField:@"User-Agent"] containsString:@"iOS/27.2.1"] && [[hooked26 valueForHTTPHeaderField:@"User-Agent"] containsString:@"build/24B156"]);
        assert([[hooked26 valueForHTTPHeaderField:@"X-MMe-Client-Info"] containsString:@"<iPhone OS;27.2.1;24B156>"]);
        assert([[hooked26 valueForHTTPHeaderField:@"Content-Length"] integerValue] == (NSInteger)hooked26.HTTPBody.length);

        // Headers and body set before the URL: assigning the buyProduct URL last must still route them.
        NSMutableURLRequest *late = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://example.invalid/placeholder"]];
        late.HTTPBody = autoData;
        [late setValue:@"StoreServices/1.0 iOS/17.0 build/21A329" forHTTPHeaderField:@"User-Agent"];
        late.URL = [NSURL URLWithString:buyURL];
        NSDictionary *lateSent = [NSPropertyListSerialization propertyListWithData:late.HTTPBody options:0 format:&actual error:nil];
        assert([[late valueForHTTPHeaderField:@"User-Agent"] containsString:@"iOS/18.7"] && [lateSent[@"osVersion"] isEqual:@"18.7"]);

        assert(!appStoreReportsNewer((const void *)&main));
        clearDownloadVersion();
        puts("Store version passed");
    }
}

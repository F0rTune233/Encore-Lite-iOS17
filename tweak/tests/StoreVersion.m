// clang -fobjc-arc -Wall -Werror -DENCORE_SYSTEM=17 -DENCORE_IOS26 -framework Foundation -lsqlite3 tweak/tests/StoreVersion.m -o /tmp/version && /tmp/version
// What Apple is asked for. On a Mac none of the switches' files exist: compatibility is on and decrypt.day off.
// CI passes -DENCORE_FAIRPLAY_FOLDER='"/tmp/..."' so the credential list is a temporary one.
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

static NSMutableURLRequest *buyRequest(NSString *minimum) {
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:
        [NSURL URLWithString:@"https://p25-buy.itunes.apple.com/WebObjects/MZBuy.woa/wa/buyProduct"]];
    NSDictionary *body = @{@"buyParameters": [NSString stringWithFormat:@"salableAdamId=123456&minimumOSVersion=%@", minimum],
                           @"osVersion": @"17.0", @"mtOsVersion": @"17.0", @"osBuildNumber": @"21A329",
                           @"mtOsBuildNumber": @"21A329", @"salableAdamId": @123456};
    request.HTTPBody = [NSPropertyListSerialization dataWithPropertyList:body format:NSPropertyListXMLFormat_v1_0 options:0 error:nil];
    [request setValue:@"StoreServices/1.0 iOS/17.0 build/21A329 (iPhone; CPU iPhone OS 17_0 like Mac OS X)" forHTTPHeaderField:@"User-Agent"];
    [request setValue:@"<iPhone OS;17.0;21A329>; iPhone" forHTTPHeaderField:@"X-MMe-Client-Info"];
    return request;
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
        for (NSNumber *format in @[@(NSPropertyListXMLFormat_v1_0), @(NSPropertyListBinaryFormat_v1_0)]) {
            NSDictionary *sent = asked(buy, body, format.unsignedIntegerValue);
            assert([sent[@"osVersion"] isEqual:@"18.7"] && [sent[@"mtOsVersion"] isEqual:@"18.7"] && [sent[@"osBuildNumber"] isEqual:@"22H20"]);
            assert(!sent[@"mtOsBuildNumber"] && [sent[@"salableAdamId"] isEqual:@1]);
            assert([asked(@"https://example.invalid/buyProduct", body, format.unsignedIntegerValue) isEqual:body]);
        }
        assert(ELAppleIdentifier(@"com.apple.AppStoreConnect") && ELAppleIdentifier(@"COM.Apple.x") && !ELAppleIdentifier(@"com.apples.reader") && !ELAppleIdentifier(@1));
        assert(ELVersionNumber(@"16.4") > ELVersionNumber(@"16.3.1") && ELVersionNumber(@"16.3.2") > ELVersionNumber(@"16.3.1") && !ELVersionNumber(@"16.bad"));

        // The extended build tells the App Store iOS 27.2.1 only while a FairPlay credential is saved, so it can offer
        // apps for iOS 26 that encore-patch decrypts and patches itself. Removing the last credential goes back to 18.7.
        NSData *credential = [@"0123456789abcdef" dataUsingEncoding:NSUTF8StringEncoding];
        NSArray *entries = @[@{@"id": NSUUID.UUID.UUIDString, @"label": @"Test", @"appleID": @"user@example.com",
                               @"credential": credential, @"created": NSDate.date}];
        // The extended build no longer holds a newer-iOS update: it installs it and adapts it afterwards.
        assert(!kept([NSObject new]));
        // Per-app routing: compatible apps use the real iOS 17.0; iOS 18 apps use 18.7; only iOS 26 needs the
        // credential-backed 27.2.1 store version. No credential: a 26 app is not fetched yet.
        assert([versionForMinimum(@"16.4") isEqual:@"17.0"]);
        assert([versionForMinimum(@"17.0") isEqual:@"17.0"]);
        assert([versionForMinimum(@"17.5") isEqual:@"18.7"]);
        assert([versionForMinimum(@"18.7") isEqual:@"18.7"]);
        assert(!versionForMinimum(@"26.0"));
        assert(!versionForMinimum(@"27.0"));
        assert(!versionForMinimum(@"27.2.1"));
        assert(!versionForMinimum(@"28.0"));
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
            FakePurchase *purchase26 = [FakePurchase new];
            purchase26.buyParameters = @"salableAdamId=123456&minimumOSVersion=26.0";
            assert(!chosenVersionForPurchase(purchase26, NULL, NULL, NULL));
            assert(!chosenVersionForPurchase(@{}, NULL, NULL, NULL));    // no minimum, no credential: no guess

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
        NSString *error = nil;
        assert(ELFairPlayWriteCredentialList(entries, &error));
        assert([storeVersion() isEqual:@"27.2.1"] && [storeBuild() isEqual:@"24B156"] && [pageVersion() isEqual:@"27.2.1"]);
        assert([versionForMinimum(@"26.0") isEqual:@"27.2.1"]);
        assert([versionForMinimum(@"27.0") isEqual:@"27.2.1"]);
        assert([versionForMinimum(@"27.2.1") isEqual:@"27.2.1"]);
        assert(!versionForMinimum(@"27.3"));
        assert(!versionForMinimum(@"28.0"));
        for (NSNumber *format in @[@(NSPropertyListXMLFormat_v1_0), @(NSPropertyListBinaryFormat_v1_0)]) {
            NSDictionary *sent = asked(buy, body, format.unsignedIntegerValue);
            assert([sent[@"osVersion"] isEqual:@"27.2.1"] && [sent[@"mtOsVersion"] isEqual:@"27.2.1"] && [sent[@"osBuildNumber"] isEqual:@"24B156"]);
        }
        {
            // A purchase started by appstored sees the same credential-backed 27.2.1 for a 26 app; an unknown minimum
            // falls back to 27.2.1 only while a credential is ready.
            NSDictionary *purchase26 = @{@"itemID": @123456, @"bundleID": @"com.example.twentysix",
                @"buyParameters": @"salableAdamId=123456&minimumOSVersion=26.0"};
            assert([chosenVersionForPurchase(purchase26, NULL, NULL, NULL) isEqual:@"27.2.1"]);
            assert([chosenVersionForPurchase(@{@"buyParameters": @"productType=C&price=0"}, NULL, NULL, NULL) isEqual:@"27.2.1"]);
            NSDictionary *purchase28 = @{@"itemID": @123456, @"bundleID": @"com.example.twentyeight",
                @"buyParameters": @"salableAdamId=123456&minimumOSVersion=28.0"};
            assert(!chosenVersionForPurchase(purchase28, NULL, NULL, NULL));
            NSMutableURLRequest *request28 = buyRequest(@"28.0");
            assert(!chosenVersionForStoreRequest(request28, NULL, NULL, NULL));
            NSMutableURLRequest *request26 = buyRequest(@"26.0");
            assert([chosenVersionForStoreRequest(request26, NULL, NULL, NULL) isEqual:@"27.2.1"]);
            NSString *agent = [request26 valueForHTTPHeaderField:@"User-Agent"];
            rewriteStoreRequestField(request26, @"User-Agent", &agent);
            assert([agent containsString:@"iOS/27.2.1"] && [agent containsString:@"build/24B156"]);
            NSString *chosenBody = nil;
            NSData *rewritten = rewriteStoreRequestBody(request26, request26.HTTPBody, &chosenBody);
            NSPropertyListFormat actual = 0;
            NSDictionary *sent = [NSPropertyListSerialization propertyListWithData:rewritten options:0 format:&actual error:nil];
            assert([chosenBody isEqual:@"27.2.1"] && [sent[@"osVersion"] isEqual:@"27.2.1"] && [sent[@"mtOsVersion"] isEqual:@"27.2.1"]);
            assert([sent[@"osBuildNumber"] isEqual:@"24B156"] && [sent[@"mtOsBuildNumber"] isEqual:@"24B156"]);
        }

        // appstored's saved update list is forgotten when the version it is told changes, so updates for iOS 18 do not
        // stay on offer after credentials raise the version to 27.2.1, nor those for 26 after the last credential is gone.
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
        // A list saved while the store was told 18.7 is forgotten the next time the version is asked for.
        [defaults setObject:@"18.7" forKey:key];
        forgetOldUpdates();
        assert(rows(db, "SELECT count(*) FROM app_updates WHERE update_state = 0") == 0 && [[defaults stringForKey:key] isEqual:@"27.2.1"]);
        // Removing the last credential brings 18.7 back, and waiting 26 updates go with it.
        assert(sqlite3_exec(db, "INSERT INTO app_updates VALUES ('waiting', 0), ('also waiting', 0)", NULL, NULL, NULL) == SQLITE_OK);
        assert(ELFairPlayWriteCredentialList(@[], &error) && [storeVersion() isEqual:@"18.7"]);
        forgetOldUpdates();
        assert(rows(db, "SELECT count(*) FROM app_updates WHERE update_state = 0") == 0 && [[defaults stringForKey:key] isEqual:@"18.7"]);
        sqlite3_close(db); [files removeItemAtPath:folder error:nil]; [defaults removeObjectForKey:key];

        assert(ELFairPlayWriteCredentialList(@[], &error));
        assert([storeVersion() isEqual:@"18.7"] && [storeBuild() isEqual:@"22H20"] && [pageVersion() isEqual:@"18.7"]);
        assert(ELFairPlayWriteCredentialList(@[], &error) && !ELFairPlayHasCredentials());
        // A short-lived 27.2.1 download version does not outlive the last credential: the next 26 app request clears it
        // and cannot select it through the request path.
        NSMutableURLRequest *afterRemoval = buyRequest(@"26.0");
        assert(!chosenVersionForStoreRequest(afterRemoval, NULL, NULL, NULL));
        assert(!activeDownloadVersion());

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

        // Headers and body set before the URL: assigning the buyProduct URL last must still route them.
        NSMutableURLRequest *late = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://example.invalid/placeholder"]];
        late.HTTPBody = autoData;
        [late setValue:@"StoreServices/1.0 iOS/17.0 build/21A329" forHTTPHeaderField:@"User-Agent"];
        late.URL = [NSURL URLWithString:buyURL];
        NSDictionary *lateSent = [NSPropertyListSerialization propertyListWithData:late.HTTPBody options:0 format:&actual error:nil];
        assert([[late valueForHTTPHeaderField:@"User-Agent"] containsString:@"iOS/18.7"] && [lateSent[@"osVersion"] isEqual:@"18.7"]);

        [[NSFileManager defaultManager] removeItemAtPath:ELFairPlayFolderPath() error:nil];
        clearDownloadVersion();
        noteDownloadVersion(kLegacyVersion);
        assert([activeDownloadVersion() isEqual:kLegacyVersion]);
        noteDownloadVersion(kVersion);
        assert(!activeDownloadVersion());
        assert(!appStoreReportsNewer((const void *)&main));
        clearDownloadVersion();
        puts("Store version passed");
    }
}

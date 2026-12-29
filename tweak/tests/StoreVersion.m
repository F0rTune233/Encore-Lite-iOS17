// clang -fobjc-arc -Wall -Werror -DENCORE_SYSTEM=17 -DENCORE_IOS26 -framework Foundation -lsqlite3 tweak/tests/StoreVersion.m -o /tmp/version && /tmp/version
// What Apple is asked for. On a Mac none of the switches' files exist: compatibility is always on and decrypt.day off.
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
        NSString *error = nil;
        assert(ELFairPlayWriteCredentialList(entries, &error));
        assert([storeVersion() isEqual:@"27.2.1"] && [storeBuild() isEqual:@"24B156"] && [pageVersion() isEqual:@"27.2.1"]);
        assert([versionForMinimum(@"26.0") isEqual:@"27.2.1"]);
        for (NSNumber *format in @[@(NSPropertyListXMLFormat_v1_0), @(NSPropertyListBinaryFormat_v1_0)]) {
            NSDictionary *sent = asked(buy, body, format.unsignedIntegerValue);
            assert([sent[@"osVersion"] isEqual:@"27.2.1"] && [sent[@"mtOsVersion"] isEqual:@"27.2.1"] && [sent[@"osBuildNumber"] isEqual:@"24B156"]);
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
        [[NSFileManager defaultManager] removeItemAtPath:ELFairPlayFolderPath() error:nil];
        puts("Store version passed");
    }
}

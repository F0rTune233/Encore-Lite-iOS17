// Tests for tweak/FairPlayCredentials.h, run on the macOS runner:
//
//   xcrun clang -fobjc-arc -framework Foundation \
//       -DENCORE_FAIRPLAY_FOLDER='"/tmp/encore-fairplay-credentials-test"' \
//       tests/mobile/FairPlayCredentialsTest.m -o /tmp/FairPlayCredentialsTest
//   /tmp/FairPlayCredentialsTest
//
// The folder override keeps the real phone list (which runs as root on a phone) out of it.
#import <Foundation/Foundation.h>
#import "../../tweak/FairPlayCredentials.h"

static int failures;

static void check(BOOL ok, NSString *what) {
    if (!ok) { failures++; printf("FAIL  %s\n", what.UTF8String); }
    else printf("ok    %s\n", what.UTF8String);
}

static NSData *bytes(const char *sixteen) { return [NSData dataWithBytes:sixteen length:16]; }

int main(void) {
    @autoreleasepool {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *folder = ELFairPlayFolderPath();
    [fm removeItemAtPath:folder error:nil];
    [fm removeItemAtPath:ELFairPlayReadyMarkerPath() error:nil];

    // Nothing saved: no list, no legacy file, no credentials.
    check(ELFairPlayReadCredentialList() == nil, @"absent credentials.plist reads as nil");
    check(ELFairPlayCredentials().count == 0, @"no credentials at first");
    check(!ELFairPlayHasCredentials(), @"HasCredentials is false at first");
    check([folder isEqual:@(ENCORE_FAIRPLAY_FOLDER)], @"test uses the overridden folder");

    // A single old credential.bin is still found (the upgrade path).
    NSData *legacy = bytes("0123456789abcdef");
    NSError *why = nil;
    NSString *credentialError = nil;
    check([fm createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions: @(0700)} error:&why],
          @"create the test folder");
    NSString *single = ELFairPlaySingleCredentialPath();
    check([legacy writeToFile:single options:NSDataWritingAtomic error:&why], @"write legacy credential.bin");
    NSArray<NSDictionary *> *fromLegacy = ELFairPlayCredentials();
    check(fromLegacy.count == 1 && [fromLegacy[0][@"credential"] isEqualToData:legacy], @"legacy credential is read");
    check(ELFairPlayReadCredentialList() == nil, @"legacy credential alone does not create credentials.plist");

    // A list is authoritative: the old file is ignored while it exists.
    NSData *first = bytes("ABCDEFGHIJKLMNOP"), *second = bytes("QRSTUVWXYZabcdef");
    NSString *firstID = NSUUID.UUID.UUIDString, *secondID = NSUUID.UUID.UUIDString;
    NSArray<NSDictionary *> *entries = @[
        @{@"id": firstID, @"label": @"Main", @"appleID": @"user@example.com", @"credential": first, @"created": NSDate.date},
        @{@"id": secondID, @"label": @"Other", @"appleID": @"other@example.com", @"credential": second, @"created": NSDate.date},
    ];
    check(ELFairPlayWriteCredentialList(entries, &credentialError), @"write two credentials");
    NSArray<NSDictionary *> *list = ELFairPlayReadCredentialList();
    check(list.count == 2, @"both credentials read back");
    check([list[0][@"id"] isEqual:firstID] && [list[0][@"label"] isEqual:@"Main"] && [list[0][@"appleID"] isEqual:@"user@example.com"],
          @"id, label and Apple ID round-trip");
    check([list[0][@"credential"] isEqualToData:first] && [list[1][@"credential"] isEqualToData:second], @"credential bytes round-trip");
    check([list[0][@"created"] isKindOfClass:NSDate.class], @"created date round-trips");
    check(ELFairPlayHasCredentials(), @"HasCredentials is true");
    check(ELFairPlayReadyForInstaller(), @"installer sees the ready marker");
    check(![ELFairPlayCredentials()[0][@"credential"] isEqualToData:legacy], @"legacy file is hidden by the list");

    // Owner-only permissions, enforced without mutating the process umask.
    NSDictionary *attributes = [fm attributesOfItemAtPath:ELFairPlayCredentialListPath() error:nil];
    check([attributes[NSFilePosixPermissions] unsignedShortValue] == 0600, @"credentials.plist is 0600");
    attributes = [fm attributesOfItemAtPath:folder error:nil];
    check([attributes[NSFilePosixPermissions] unsignedShortValue] == 0700, @"folder is 0700");
    {
        mode_t savedUmask = umask(0002);
        check(ELFairPlayWriteCredentialList(entries, &credentialError), @"write credentials under permissive umask");
        mode_t currentUmask = umask(0077);
        check(currentUmask == 0002, @"permissive process umask is not mutated");
        NSDictionary *listAttrs = [fm attributesOfItemAtPath:ELFairPlayCredentialListPath() error:nil];
        NSDictionary *markerAttrs = [fm attributesOfItemAtPath:ELFairPlayReadyMarkerPath() error:nil];
        check([listAttrs[NSFilePosixPermissions] unsignedShortValue] == 0600, @"credentials.plist stays 0600 under permissive umask");
        check([markerAttrs[NSFilePosixPermissions] unsignedShortValue] == 0644, @"ready marker is 0644 under permissive umask");

        check(ELFairPlayWriteCredentialList(entries, &credentialError), @"write credentials under restrictive umask");
        currentUmask = umask(savedUmask);
        check(currentUmask == 0077, @"restrictive process umask is not mutated");
        listAttrs = [fm attributesOfItemAtPath:ELFairPlayCredentialListPath() error:nil];
        markerAttrs = [fm attributesOfItemAtPath:ELFairPlayReadyMarkerPath() error:nil];
        check([listAttrs[NSFilePosixPermissions] unsignedShortValue] == 0600, @"credentials.plist stays 0600 under restrictive umask");
        check([markerAttrs[NSFilePosixPermissions] unsignedShortValue] == 0644, @"ready marker stays 0644 under restrictive umask");
    }

    // Apple IDs that match come first, case-insensitively; the rest keep the user's order.
    check([ELFairPlayOrderedCredentials(@"OTHER@example.com")[0][@"id"] isEqual:secondID], @"matching Apple ID is tried first");
    check([ELFairPlayOrderedCredentials(@"nobody@example.com")[0][@"id"] isEqual:firstID], @"unknown Apple ID keeps the user's order");
    check(ELFairPlayOrderedCredentials(nil).count == 2, @"no Apple ID tries every credential");
    check([ELFairPlayOrderedCredentials(@"user@example.com")[0][@"id"] isEqual:firstID], @"second entry can match too");

    // Malformed entries are dropped or given defaults, never left half-built.
    NSArray *dirty = @[
        @{@"credential": first},
        @{@"id": @"bad", @"label": @"bad", @"appleID": @"bad@example.com", @"credential": [NSMutableData dataWithLength:15], @"created": NSDate.date},
        @"not a dictionary",
        @{@"id": @"", @"label": @123, @"appleID": NSNull.null, @"credential": second, @"created": @"today"},
    ];
    NSArray<NSDictionary *> *normalized = ELFairPlayNormalizeCredentials(dirty);
    check(normalized.count == 2, @"short credentials and non-dictionaries are dropped");
    check([normalized[0][@"id"] isKindOfClass:NSString.class] && [normalized[0][@"id"] length] > 0, @"a missing id gets a UUID");
    check([normalized[0][@"label"] isEqual:@""] && [normalized[0][@"appleID"] isEqual:@""], @"missing label and Apple ID become empty strings");
    check([normalized[1][@"id"] length] > 0 && [normalized[1][@"label"] isEqual:@""] && [normalized[1][@"appleID"] isEqual:@""]
          && [normalized[1][@"created"] isKindOfClass:NSDate.class], @"empty or wrong-typed fields get defaults");
    check(ELFairPlayWriteCredentialList(dirty, &credentialError), @"writing a dirty list normalizes it");
    NSArray<NSDictionary *> *afterDirty = ELFairPlayReadCredentialList();
    check(afterDirty.count == 2 && [afterDirty[1][@"credential"] isEqualToData:second], @"normalized list reads back");

    // Removing the last credential writes an empty list, which hides the legacy file for good.
    check(ELFairPlayWriteCredentialList(@[], &credentialError), @"write an empty list");
    check(ELFairPlayReadCredentialList().count == 0, @"empty list reads as zero, not nil");
    check(ELFairPlayCredentials().count == 0, @"empty list hides the legacy credential");
    check(!ELFairPlayHasCredentials(), @"removing every credential sticks");
    check(!ELFairPlayReadyForInstaller(), @"removing the last credential removes the ready marker");
    check(ELFairPlayLegacyCredentials().count == 1, @"legacy helper still exists before the old file is deleted");

    // A damaged list is authoritative too: it must not resurrect the old credential.
    check([@"not a plist" writeToFile:ELFairPlayCredentialListPath() atomically:YES encoding:NSUTF8StringEncoding error:nil],
          @"write a damaged credentials.plist");
    check(ELFairPlayReadCredentialList().count == 0, @"damaged list reads as zero");
    check(ELFairPlayCredentials().count == 0, @"damaged list hides the legacy credential");

    // A symlink in place of the FairPlay folder must be rejected (O_NOFOLLOW).
    [fm removeItemAtPath:folder error:nil];
    NSString *decoy = [folder stringByAppendingString:@"-decoy"];
    [fm removeItemAtPath:decoy error:nil];
    check([fm createDirectoryAtPath:decoy withIntermediateDirectories:YES attributes:nil error:nil], @"create decoy folder");
    check(symlink(decoy.fileSystemRepresentation, folder.fileSystemRepresentation) == 0, @"replace folder with symlink");
    credentialError = nil;
    check(!ELFairPlayWriteCredentialList(entries, &credentialError) && credentialError.length > 0, @"refuse symlinked FairPlay folder");
    [fm removeItemAtPath:decoy error:nil];

        [fm removeItemAtPath:ELFairPlayReadyMarkerPath() error:nil];
        [fm removeItemAtPath:folder error:nil];
        printf("%d failure%s\n", failures, failures == 1 ? "" : "s");
        return failures ? 1 : 0;
    }
}

// FairPlay account credentials shared by the control app, encore-patch and EncoreInstaller.
//
// One Apple ID credential is 16 bytes. Older builds stored one in credential.bin; that file is still read
// when credentials.plist does not exist. New builds keep a list in credentials.plist:
//
//   [ { id: UUID string, label: string, appleID: string, credential: 16-byte Data, created: Date } ]
//
// A non-existent credentials.plist falls back to the legacy files. An existing file, including an empty
// array, is authoritative: removing the last credential must not revive an old one from Documents or an
// app group. The file lives in the same 0700 folder the daemon already used for credential.bin.
#import <Foundation/Foundation.h>
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

// Tests compile with -DENCORE_FAIRPLAY_FOLDER='"/tmp/..."' so they never touch the phone's real list.
#ifndef ENCORE_FAIRPLAY_FOLDER
#define ENCORE_FAIRPLAY_FOLDER "/private/var/tmp/encore-fairplay"
#endif

static inline NSString *ELFairPlayFolderPath(void) {
    return @(ENCORE_FAIRPLAY_FOLDER);
}

static inline NSString *ELFairPlayCredentialListPath(void) {
    return [ELFairPlayFolderPath() stringByAppendingPathComponent:@"credentials.plist"];
}

// Installer processes (App Store, appstored, installd) may not be able to read the 0600 list inside the 0700 folder.
// A world-readable marker beside it, in /private/var/tmp, tells them whether a credential is saved. It contains no
// secret: just "1". The control app keeps it in sync; the installer falls back to it only when it cannot read the list.
static inline NSString *ELFairPlayReadyMarkerPath(void) {
    return [ELFairPlayFolderPath() stringByAppendingString:@".ready"];
}

// Installer processes run under different sandboxes. Besides the marker beside the list, accept a copy in caches and
// shared system groups that App Store, appstored and installd can read. The root daemon writes those copies; the
// control app alone cannot (its sandbox only allows /private/var/tmp among these).
static inline NSArray<NSString *> *ELFairPlayReadyMarkerPaths(void) {
    NSMutableArray<NSString *> *paths = [NSMutableArray arrayWithObject:ELFairPlayReadyMarkerPath()];
    NSString *caches = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject;
    if (caches.length) [paths addObject:[caches stringByAppendingPathComponent:@"encore-fairplay.ready"]];
    for (NSString *dir in @[@"/private/var/mobile/Library/Caches", @"/private/var/installd/Library/Caches",
                            @"/private/var/root/Library/Caches",
                            @"/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.installcoordinationd/Library/Caches",
                            @"/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.installcoordinationd",
                            @"/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.ondemandresources/Library/Caches",
                            @"/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.osanalytics/Library/Caches"])
        [paths addObject:[dir stringByAppendingPathComponent:@"encore-fairplay.ready"]];
    return paths;
}

static inline NSString *ELFairPlaySingleCredentialPath(void) {
    return [ELFairPlayFolderPath() stringByAppendingPathComponent:@"credential.bin"];
}

static inline NSData *ELFairPlayCredentialData(id value) {
    return [value isKindOfClass:NSData.class] && [(NSData *)value length] == 16 ? value : nil;
}

// Accepts only well-formed entries and fills the fields the UI and the daemon expect.
static inline NSArray<NSDictionary *> *ELFairPlayNormalizeCredentials(NSArray *raw) {
    NSMutableArray<NSDictionary *> *out = [NSMutableArray array];
    for (id item in raw) {
        if (![item isKindOfClass:NSDictionary.class]) continue;
        NSDictionary *d = item;
        NSData *credential = ELFairPlayCredentialData(d[@"credential"]);
        if (!credential) continue;
        NSString *ident = [d[@"id"] isKindOfClass:NSString.class] ? d[@"id"] : nil;
        if (!ident.length) ident = NSUUID.UUID.UUIDString;
        NSString *label = [d[@"label"] isKindOfClass:NSString.class] ? d[@"label"] : @"";
        NSString *appleID = [d[@"appleID"] isKindOfClass:NSString.class] ? d[@"appleID"] : @"";
        NSDate *created = [d[@"created"] isKindOfClass:NSDate.class] ? d[@"created"] : NSDate.date;
        [out addObject:@{@"id": ident, @"label": label, @"appleID": appleID, @"credential": credential, @"created": created}];
    }
    return out;
}

// nil when credentials.plist is absent or unreadable; an empty array when the user removed every credential.
static inline NSArray<NSDictionary *> *ELFairPlayReadCredentialList(void) {
    NSString *path = ELFairPlayCredentialListPath();
    struct stat st;
    if (lstat(path.fileSystemRepresentation, &st)) return nil;
    if (!S_ISREG(st.st_mode)) return @[];
    NSData *data = [NSData dataWithContentsOfFile:path];
    if (!data.length) return @[];
    id plist = data ? [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:nil error:nil] : nil;
    if (![plist isKindOfClass:NSArray.class]) return @[];
    return ELFairPlayNormalizeCredentials(plist);
}

static inline NSArray<NSDictionary *> *ELFairPlayLegacyCredentials(void) {
    NSMutableArray<NSString *> *paths = [NSMutableArray array];
    NSString *const stored = ELFairPlaySingleCredentialPath();
    struct stat st;
    if (!lstat(stored.fileSystemRepresentation, &st)) {
        // An empty old file was how "removed" was recorded; it must hide copies further away too.
        NSData *data = [NSData dataWithContentsOfFile:stored];
        return ELFairPlayCredentialData(data) ? @[@{@"id": NSUUID.UUID.UUIDString, @"label": @"", @"appleID": @"",
                                                      @"credential": data, @"created": NSDate.date}] : @[];
    }
    [paths addObject:@"/private/var/mobile/Documents/credential.bin"];
    [paths addObject:@"/private/var/mobile/Documents/fairplay-ios-bundle/credential.bin"];
    NSString *const groups = @"/private/var/mobile/Containers/Shared/AppGroup";
    for (NSString *group in [NSFileManager.defaultManager contentsOfDirectoryAtPath:groups error:nil] ?: @[]) {
        [paths addObject:[[groups stringByAppendingPathComponent:group] stringByAppendingPathComponent:@"Documents/credential.bin"]];
        [paths addObject:[[groups stringByAppendingPathComponent:group] stringByAppendingPathComponent:@"Documents/fairplay-ios-bundle/credential.bin"]];
    }
    for (NSString *path in paths) {
        NSData *data = [NSData dataWithContentsOfFile:path];
        if (ELFairPlayCredentialData(data))
            return @[@{@"id": NSUUID.UUID.UUIDString, @"label": @"", @"appleID": @"", @"credential": data, @"created": NSDate.date}];
    }
    return @[];
}

// The list the daemon and the UI should use: credentials.plist when present, otherwise legacy files.
static inline NSArray<NSDictionary *> *ELFairPlayCredentials(void) {
    NSArray<NSDictionary *> *list = ELFairPlayReadCredentialList();
    return list ?: ELFairPlayLegacyCredentials();
}

static inline BOOL ELFairPlayHasCredentials(void) {
    return ELFairPlayCredentials().count > 0;
}

static inline BOOL ELFairPlayReadyForInstaller(void) {
    if (ELFairPlayHasCredentials()) return YES;
    for (NSString *path in ELFairPlayReadyMarkerPaths()) {
        struct stat st;
        if (!lstat(path.fileSystemRepresentation, &st) && S_ISREG(st.st_mode)) return YES;
    }
    return NO;
}

static inline BOOL ELFairPlayWriteFileAtomically(NSString *path, const void *bytes, size_t length, mode_t mode, NSString **error) {
    NSString *temporary = [NSString stringWithFormat:@"%@.new.%d.%u", path, (int)getpid(), (unsigned int)arc4random()];
    const char *tmpPath = temporary.fileSystemRepresentation;
    const char *dstPath = path.fileSystemRepresentation;
    unlink(tmpPath);
    int fd = open(tmpPath, O_CREAT | O_WRONLY | O_TRUNC | O_NOFOLLOW | O_CLOEXEC, mode);
    if (fd < 0) {
        if (error) *error = @(strerror(errno));
        return NO;
    }
    if (fchmod(fd, mode) != 0) {
        int saved = errno;
        close(fd);
        unlink(tmpPath);
        if (error) *error = @(strerror(saved));
        return NO;
    }
    const uint8_t *ptr = (const uint8_t *)bytes;
    size_t remaining = length;
    while (remaining > 0) {
        ssize_t written = write(fd, ptr, remaining);
        if (written < 0) {
            if (errno == EINTR) continue;
            int saved = errno;
            close(fd);
            unlink(tmpPath);
            if (error) *error = @(strerror(saved));
            return NO;
        }
        if (written == 0) {
            close(fd);
            unlink(tmpPath);
            if (error) *error = @"short write";
            return NO;
        }
        ptr += (size_t)written;
        remaining -= (size_t)written;
    }
    if (close(fd) != 0) {
        int saved = errno;
        unlink(tmpPath);
        if (error) *error = @(strerror(saved));
        return NO;
    }
    if (rename(tmpPath, dstPath) != 0) {
        int saved = errno;
        unlink(tmpPath);
        if (error) *error = @(strerror(saved));
        return NO;
    }
    return YES;
}

static inline void ELFairPlayUpdateReadyMarker(void) {
    NSString *marker = ELFairPlayReadyMarkerPath();
    if (!ELFairPlayHasCredentials()) { unlink(marker.fileSystemRepresentation); return; }
    (void)ELFairPlayWriteFileAtomically(marker, "1", 1, 0644, NULL);
}

// Entries that name `appleID` first, then the rest, keeping the order within each group. An empty or nil
// Apple ID keeps the user's order: the patcher then tries every credential in turn.
static inline NSArray<NSDictionary *> *ELFairPlayOrderedCredentials(NSString *appleID) {
    NSArray<NSDictionary *> *all = ELFairPlayCredentials();
    if (!appleID.length) return all;
    NSMutableArray<NSDictionary *> *matching = [NSMutableArray array], *other = [NSMutableArray array];
    for (NSDictionary *entry in all) {
        NSString *owner = [entry[@"appleID"] isKindOfClass:NSString.class] ? entry[@"appleID"] : @"";
        [(owner.length && [owner caseInsensitiveCompare:appleID] == NSOrderedSame) ? matching : other addObject:entry];
    }
    [matching addObjectsFromArray:other];
    return matching;
}

static inline BOOL ELFairPlayEnsureFolder(NSString **error) {
    NSString *folder = ELFairPlayFolderPath();
    const char *cpath = folder.fileSystemRepresentation;
    struct stat st;
    if (lstat(cpath, &st) != 0) {
        if (errno != ENOENT) {
            if (error) *error = @(strerror(errno));
            return NO;
        }
        NSError *why = nil;
        if (![NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:YES
                                      attributes:@{NSFilePosixPermissions: @(0700)} error:&why]) {
            if (error) *error = why.localizedDescription ?: @"cannot create the FairPlay folder";
            return NO;
        }
    } else if (!S_ISDIR(st.st_mode)) {
        if (error) *error = @"FairPlay folder is not a directory";
        return NO;
    }
    int dirfd = open(cpath, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (dirfd < 0) {
        if (error) *error = (errno == ELOOP || errno == ENOTDIR) ? @"FairPlay folder is not a directory" : @(strerror(errno));
        return NO;
    }
    struct stat fdstat;
    int fstatErr = fstat(dirfd, &fdstat) != 0 ? errno : 0;
    if (fstatErr != 0 || !S_ISDIR(fdstat.st_mode)) {
        close(dirfd);
        if (error) *error = fstatErr ? @(strerror(fstatErr)) : @"FairPlay folder is not a directory";
        return NO;
    }
    if ((fdstat.st_mode & 07777) != 0700 && fchmod(dirfd, 0700) != 0) {
        int saved = errno;
        close(dirfd);
        if (error) *error = @(strerror(saved));
        return NO;
    }
    close(dirfd);
    return YES;
}

// Writes the list atomically with owner-only permissions without touching the process umask.
// The returned error is a short UI string.
static inline BOOL ELFairPlayWriteCredentialList(NSArray *entries, NSString **error) {
    if (!ELFairPlayEnsureFolder(error)) return NO;
    NSArray<NSDictionary *> *normalized = ELFairPlayNormalizeCredentials(entries ?: @[]);
    NSError *why = nil;
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:normalized format:NSPropertyListXMLFormat_v1_0
                                                              options:0 error:&why];
    if (!data) { if (error) *error = why.localizedDescription ?: @"cannot encode credentials"; return NO; }
    if (!ELFairPlayWriteFileAtomically(ELFairPlayCredentialListPath(), data.bytes, data.length, 0600, error)) return NO;
    ELFairPlayUpdateReadyMarker();
    return YES;
}

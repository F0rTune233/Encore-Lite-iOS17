#!/usr/bin/env python3
"""Exercise the iOS 17 staged signed-update path and forget-updates in a temporary app on a Mac."""
import os
from pathlib import Path
import sqlite3
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
PATCHER_DIR = HERE.parent / 'patcher'
SOURCES = [PATCHER_DIR / n for n in ('metallib.cpp', 'fixups.cpp', 'rewrite.cpp', 'exports.cpp', 'ipa.cpp', 'fairplay_offline.mm')]
FLAGS = ['-O2', '-Wall', '-Werror', '-Wno-missing-field-initializers', '-framework', 'Foundation', '-framework', 'Security', '-lz', '-lsqlite3']

HARNESS = r'''#define main encore_patcher_main
#include "__MAIN_MM__"
#undef main

static void expect(bool passed, NSString *message) {
    if (!passed) fail(@"%@", message);
}

static void testUpdate(NSString *root) {
    App app = {[root stringByAppendingPathComponent:@"Payload/Example.app"], @"example.signed", @"Example", @"1",
               @"18.0", @"Example", 18, true, false, false, true, false};
    NSString *framework = @"Frameworks/Kit.framework/Kit", *added = @"en.lproj/File.strings";
    NSString *folder = [root stringByAppendingPathComponent:@"record"], *next = [root stringByAppendingPathComponent:@"stage"];
    NSString *recordPath = [folder stringByAppendingPathComponent:@"record.plist"];
    NSArray *files = @[framework, app.executable];
    NSDictionary *entry = @{@"path":app.path, @"version":app.version, @"decrypted":@YES, @"files":files};
    auto write = [](NSString *path, NSString *value) {
        makeFolder(path.stringByDeletingLastPathComponent);
        writeFile(path, value.UTF8String, strlen(value.UTF8String), nullptr);
    };
    auto live = [&](NSString *rel) { return [app.path stringByAppendingPathComponent:rel]; };
    auto original = [&](NSString *rel) { return [[folder stringByAppendingPathComponent:@"originals"] stringByAppendingPathComponent:rel]; };
    for (NSString *rel in files) {
        write(live(rel), @"working");
        makeFolder(original(rel).stringByDeletingLastPathComponent);
        expect([NSFileManager.defaultManager copyItemAtPath:NSBundle.mainBundle.executablePath toPath:original(rel) error:nil], @"fixture copy failed");
    }
    expect([@{@"CFBundleIdentifier":app.identifier, @"CFBundleVersion":app.version} writeToFile:live(@"Info.plist") atomically:YES], @"Info.plist");
    expect([entry writeToFile:recordPath atomically:YES], @"record");
    expect(needsSignedUpdate(app, entry), @"old plain record not scheduled");
    NSMutableDictionary *updated = [entry mutableCopy];
    updated[@"signedInputs"] = @YES;
    expect(!needsSignedUpdate(app, updated) && rebuildPlain(app, updated), @"repeated migration");
    updated[@"discarded"] = @YES;
    expect(!rebuildPlain(app, updated), @"discarded inputs were used");
    updated = [entry mutableCopy]; updated[@"version"] = @"2";
    expect(!rebuildPlain(app, updated), @"wrong build was used");
    updated = [entry mutableCopy]; updated[@"decrypted"] = @NO;
    expect(!rebuildPlain(app, updated), @"non-plain record selected");
    NSString *library = [kEmbedded stringByAppendingPathComponent:@"Test.dylib"];
    write(live(library), @"old library");
    linkShort(app.path, nullptr);
    stagePlainInputs(app, entry, folder, next);
    expect(sameContents(original(framework), [next stringByAppendingPathComponent:framework]) &&
           !sameContents(live(framework), original(framework)), @"staged files did not come from originals");
    std::vector<Change> changes = {{app.executable, {}, {}, [next stringByAppendingPathComponent:app.executable]}};
    includePlainPrograms(changes, next, app.executable);
    expect(changes.size() == 2 && [changes.back().path isEqual:framework] && changes.back().signing.entitlements,
           @"unchanged framework was not scheduled for signing");
    remove(original(framework)); remove(next);
    bool rejected = false;
    try { stagePlainInputs(app, entry, folder, next); } catch (const std::exception &) { rejected = true; }
    expect(rejected && !pendingUpdate(folder), @"missing original not rejected");
    snapshotUpdate(app, entry, folder, files, @[@"Test.dylib"], @[added]);
    expect(pendingUpdate(folder), @"no recovery journal");
    write(live(framework), @"partial"); write(live(library), @"new"); write(live(added), @"extra");
    unlink(live(kEmbeddedShort).fileSystemRepresentation);
    expect([updated writeToFile:recordPath atomically:YES], @"interrupted record");
    rollbackUpdate(app, folder);
    expect(!pendingUpdate(folder) && [entry isEqual:[NSDictionary dictionaryWithContentsOfFile:recordPath]], @"record not restored");
    expect([[NSString stringWithContentsOfFile:live(framework) encoding:NSUTF8StringEncoding error:nil] isEqual:@"working"], @"framework not restored");
    expect([[NSString stringWithContentsOfFile:live(library) encoding:NSUTF8StringEncoding error:nil] isEqual:@"old library"] &&
           !access(live(kEmbeddedShort).fileSystemRepresentation, F_OK) && access(live(added).fileSystemRepresentation, F_OK), @"companions not restored");
    snapshotUpdate(app, entry, folder, files, @[], @[]);
    write(live(framework), @"accepted");
    finishUpdate(folder);
    expect(!pendingUpdate(folder) && [[NSString stringWithContentsOfFile:live(framework) encoding:NSUTF8StringEncoding error:nil] isEqual:@"accepted"],
           @"commit failed");
}

int main() {
    @autoreleasepool {
        NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:[@"encore-signed-test." stringByAppendingString:NSUUID.UUID.UUIDString]];
        if (!root || mkdir(root.fileSystemRepresentation, 0700)) { perror("test directory"); return 1; }
        try {
            testUpdate(root);
            forgetUpdates();
            remove(root);
            puts("Staging, signing selection, rollback, commit and forget-updates passed");
            return 0;
        } catch (const std::exception &error) {
            remove(root);
            fprintf(stderr, "%s\n", error.what());
            return 1;
        }
    }
}
'''


def main():
    with tempfile.TemporaryDirectory() as folder:
        work = Path(folder)
        source = work / 'SignedUpdate.mm'
        source.write_text(HARNESS.replace('__MAIN_MM__', str(PATCHER_DIR / 'main.mm')))
        executable = work / 'SignedUpdate'
        subprocess.run(['clang++', '-std=c++17', '-fobjc-arc', '-DENCORE_JAILBREAK=0', '-DENCORE_SYSTEM=17',
                        *[str(s) for s in SOURCES], str(source), *FLAGS, '-o', str(executable)], check=True)
        # Seed a temporary storeSystem.db to verify forget-updates drops waiting rows (state 0) only.
        db_dir = work / 'private/var/containers/Data/System/0123/Documents/Persistence'
        db_dir.mkdir(parents=True)
        db_path = db_dir / 'storeSystem.db'
        db = sqlite3.connect(db_path, isolation_level=None)
        db.execute('PRAGMA journal_mode=WAL')
        for table in ('app_updates', 'mapi_app_update'):
            db.execute(f'CREATE TABLE {table} (bundle_id TEXT, update_state INTEGER NOT NULL DEFAULT 0)')
            db.executemany(f'INSERT INTO {table} VALUES (?, ?)',
                           [('waits', 0), ('waits too', 0), ('installed', 1), ('installing', 2)])
        env = {**os.environ, 'ENCORE_TEST_ROOT': str(work)}
        result = subprocess.run([str(executable)], check=True, env=env, capture_output=True, text=True, timeout=30)
        assert 'forgets 4 waiting updates' in result.stdout, result.stdout
        for table in ('app_updates', 'mapi_app_update'):
            rows = db.execute(f'SELECT bundle_id FROM {table} ORDER BY update_state').fetchall()
            assert rows == [('installed',), ('installing',)], (table, rows)
        db.close()
        print(result.stdout.strip())


if __name__ == '__main__':
    main()

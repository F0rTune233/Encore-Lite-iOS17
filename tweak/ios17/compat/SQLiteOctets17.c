// SQLite 3.43 added octet_length. Older engines count characters with
// length(text), which loses bytes for Unicode and stops at embedded NUL.
#include <sqlite3.h>
#include <string.h>
#include <strings.h>
#include <stddef.h>

static void octets(sqlite3_context *ctx, int count, sqlite3_value **args) {
    (void)count;
    sqlite3_value *v = args[0];
    int type = sqlite3_value_type(v);
    if (type == SQLITE_NULL) { sqlite3_result_null(ctx); return; }
    if (type == SQLITE_BLOB) {
        sqlite3_result_int(ctx, sqlite3_value_bytes(v));
        return;
    }
    if (sqlite3_user_data(ctx)) {
        if (!sqlite3_value_text16(v)) { sqlite3_result_error_nomem(ctx); return; }
        sqlite3_result_int(ctx, sqlite3_value_bytes16(v));
    } else {
        if (!sqlite3_value_text(v)) { sqlite3_result_error_nomem(ctx); return; }
        sqlite3_result_int(ctx, sqlite3_value_bytes(v));
    }
}

static void addOctets(sqlite3 *db) {
    // Register on this connection only. Never run a query against app data
    // or change sqlite3_open_v2's result if registration fails.
    static int utf16;
    const int flags = SQLITE_DETERMINISTIC | SQLITE_INNOCUOUS;
    const int encodings[] = {SQLITE_UTF8, SQLITE_UTF16LE, SQLITE_UTF16BE};
    for (int i = 0; i < 3; i++) {
        sqlite3_create_function_v2(db, "octet_length", 1, flags | encodings[i],
                                   i ? &utf16 : NULL, octets, NULL, NULL, NULL);
    }
}

// Don't initialize SQLite early in processes with no use of this API.
// Search bounded, read-only SQL literals; no database files are opened.
static int needsOctets(const char *p, size_t size) {
    const size_t len = sizeof("octet_length") - 1;
    while (size >= len) {
        const char *q = memchr(p, '_', size);
        if (!q) break;
        const size_t i = (size_t)(q - p);
        if (i >= 5 && size - i >= len - 5 && !strncasecmp(q - 5, "octet_length", len)) return 1;
        size -= i + 1;
        p = q + 1;
    }
    return 0;
}

// Probe only a disposable connection. Preserve vendor backports and
// extensions installed before this one. Never register on newer SQLite.
static int octetsMissing(sqlite3 *db) {
    sqlite3_stmt *query = NULL;
    int rc = sqlite3_prepare_v2(db, "SELECT octet_length(NULL)", -1, &query, NULL);
    int missing = rc == SQLITE_ERROR && strstr(sqlite3_errmsg(db), "no such function: octet_length") != NULL;
    sqlite3_finalize(query);
    return missing;
}

#include <pthread.h>
#include <dlfcn.h>

typedef int (*OpenV2)(const char *, sqlite3 **, int, const char *);
static OpenV2 systemOpen;
static pthread_once_t resolveOnce = PTHREAD_ONCE_INIT;
static pthread_once_t checkOnce = PTHREAD_ONCE_INIT;
static int enableOctets;

#if defined(__APPLE__) && !defined(ENCORE_TEST_OCTETS)
#include <mach-o/dyld.h>
#include <mach-o/getsect.h>
#define EXPORT_OPEN __asm__("_sqlite3_open_v2") __attribute__((visibility("default"), used))
static void resolveOpen(void) {
    // Use the two-level system library handle, not our own exported name.
    void *library = dlopen("/usr/lib/libsqlite3.dylib", RTLD_LAZY | RTLD_LOCAL);
    if (library) systemOpen = (OpenV2)dlsym(library, "sqlite3_open_v2");
}
static int appUsesOctets(void) {
    const struct mach_header_64 *image = (const struct mach_header_64 *)_dyld_get_image_header(0);
    if (!image || image->magic != MH_MAGIC_64) return 0;
    unsigned long size = 0;
    const char *strings = (const char *)getsectiondata(image, "__TEXT", "__cstring", &size);
    return strings && needsOctets(strings, size);
}
#else
#define EXPORT_OPEN
static void resolveOpen(void) { systemOpen = sqlite3_open_v2; }
static int appUsesOctets(void) { return 1; }
#endif

static void checkOctets(void) {
    if (sqlite3_libversion_number() >= 3043000 || !appUsesOctets()) return;
    sqlite3 *probe = NULL;
    int rc = systemOpen(":memory:", &probe, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, NULL);
    enableOctets = rc == SQLITE_OK && octetsMissing(probe);
    sqlite3_close(probe);
}

// Apple does not support process-global sqlite3_auto_extension. Use the
// existing per-app import table to adapt only open_v2 connections.
int encoreOpenV2(const char *, sqlite3 **, int, const char *) EXPORT_OPEN;
int encoreOpenV2(const char *path, sqlite3 **db, int flags, const char *vfs) {
    pthread_once(&resolveOnce, resolveOpen);
    if (!systemOpen || systemOpen == encoreOpenV2) {
        if (db) *db = NULL;
        return SQLITE_CANTOPEN;
    }
    int rc = systemOpen(path, db, flags, vfs);
    if (rc == SQLITE_OK && db && *db) {
        pthread_once(&checkOnce, checkOctets);
        if (enableOctets) addOctets(*db);
    }
    return rc;
}

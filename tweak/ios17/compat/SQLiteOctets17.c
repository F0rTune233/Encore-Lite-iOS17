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

static int addOctets(sqlite3 *db, char **error, const sqlite3_api_routines *api) {
    (void)error;
    (void)api;
    // Do not prepare a statement on this connection while SQLite is opening it.
    // Even a handled prepare error can cause sqlite3_open to fail.
    static int utf16;
    const int flags = SQLITE_DETERMINISTIC | SQLITE_INNOCUOUS;
    const int encodings[] = {SQLITE_UTF8, SQLITE_UTF16LE, SQLITE_UTF16BE};
    for (int i = 0; i < 3; i++) {
        sqlite3_create_function_v2(db, "octet_length", 1, flags | encodings[i],
                                   i ? &utf16 : NULL, octets, NULL, NULL, NULL);
    }
    return SQLITE_OK;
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

#ifndef ENCORE_TEST_OCTETS
#include <mach-o/dyld.h>
#include <mach-o/getsect.h>

__attribute__((constructor)) static void installOctets(void) {
    if (sqlite3_libversion_number() >= 3043000) return;
    const struct mach_header_64 *mainImage = (const struct mach_header_64 *)_dyld_get_image_header(0);
    if (!mainImage || mainImage->magic != MH_MAGIC_64) return;
    unsigned long size = 0;
    const char *strings = (const char *)getsectiondata(mainImage, "__TEXT", "__cstring", &size);
    if (!strings || !needsOctets(strings, size)) return;
    sqlite3 *probe = NULL;
    int rc = sqlite3_open(":memory:", &probe);
    int missing = rc == SQLITE_OK && octetsMissing(probe);
    sqlite3_close(probe);
    if (missing) sqlite3_auto_extension((void (*)(void))addOctets);
}
#endif

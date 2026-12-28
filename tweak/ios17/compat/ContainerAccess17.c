#include "ContainerAccess17.h"
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <string.h>
#include <strings.h>
#include <sys/stat.h>
#include <unistd.h>

#define DIR_FLAGS (O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)

static int isDatabase(const char *name) {
    const char *ext = strrchr(name, '.');
    if (!ext) return 0;
    for (int i = 0; i < 3; ++i) {
        const char *suffix = (const char *[]) { ".db", ".sqlite", ".sqlite3" }[i];
        size_t len = strlen(suffix);
        if (strncasecmp(ext, suffix, len)) continue;
        const char *tail = ext + len;
        return !*tail || !strcasecmp(tail, "-wal") || !strcasecmp(tail, "-shm")
            || !strcasecmp(tail, "-journal");
    }
    return 0;
}

// Never open a live database, even for reading: closing an unrelated fd
// can release process-wide POSIX locks. Only inspect directory entries.
static void scan(int fd, unsigned depth, unsigned *budget, EncoreContainerReport *out) {
    DIR *dir = fdopendir(fd);
    if (!dir) { close(fd); out->errors++; return; }
    int checkedParent = 0;
    while (*budget) {
        errno = 0;
        struct dirent *entry = readdir(dir);
        if (!entry) { if (errno) out->errors++; break; }
        const char *name = entry->d_name;
        if (!strcmp(name, ".") || !strcmp(name, "..")) continue;
        --*budget;
        struct stat st;
        if (fstatat(fd, name, &st, AT_SYMLINK_NOFOLLOW)) {
            if (errno != ENOENT) out->errors++;
            continue;
        }
        if (S_ISDIR(st.st_mode)) {
            if (depth >= 6) { out->limited = 1; continue; }
            int sub = openat(fd, name, DIR_FLAGS);
            if (sub >= 0) scan(sub, depth + 1, budget, out);
            else if (errno != ENOENT) out->errors++;
        } else if (S_ISREG(st.st_mode) && isDatabase(name)) {
            out->databases++;
            if (faccessat(fd, name, W_OK, 0)) out->deniedFiles++;
            if (!checkedParent && faccessat(fd, ".", W_OK | X_OK, 0)) out->deniedParents++;
            checkedParent = 1;
        }
    }
    if (!*budget) out->limited = 1;
    closedir(dir);
}

static const struct { const char *leaf; unsigned bit; int library; } standardDirs[] = {
    {"Application Support", EncoreSupport, 1}, {"Documents", EncoreDocuments, 0},
    {"tmp", EncoreTemp, 0}, {"Caches", EncoreCaches, 1}
};

static int ownedDirectory(int fd, struct stat *st) {
    return fd >= 0 && !fstat(fd, st) && S_ISDIR(st->st_mode) && st->st_uid == geteuid();
}

// Never create the home or Library itself. Recheck the owner and mode on
// the opened directory, refuse symlinks and never chmod databases or groups.
static uint32_t standard(int home, EncoreContainerReport *out, unsigned create, unsigned writable) {
    struct stat st;
    if (!ownedDirectory(home, &st)) { out->unavailable = 15; return 0; }
    int library = openat(home, "Library", DIR_FLAGS);
    int safeLibrary = ownedDirectory(library, &st);
    unsigned changed = 0;
    for (unsigned i = 0; i < sizeof standardDirs / sizeof *standardDirs; i++) {
        const unsigned bit = standardDirs[i].bit;
        const char *leaf = standardDirs[i].leaf;
        int parent = standardDirs[i].library ? library : home;
        if (standardDirs[i].library && !safeLibrary) { out->unavailable |= bit; continue; }
        int fd = openat(parent, leaf, DIR_FLAGS);
        if (fd < 0) {
            if (errno == ENOENT) {
                out->missing |= bit;
                if ((create & bit) && !mkdirat(parent, leaf, 0700)) changed |= bit;
            } else out->unavailable |= bit;
            continue;
        }
        if (!ownedDirectory(fd, &st) || !(st.st_mode & S_IXUSR) ||
            (st.st_mode & (S_ISUID | S_ISGID | S_ISVTX))) {
            out->unavailable |= bit;
        } else if (!(st.st_mode & S_IWUSR)) {
            out->ownerWrite |= bit;
            if ((writable & bit) && !fchmod(fd, (st.st_mode & 0777) | S_IWUSR)) changed |= bit;
        } else if (faccessat(fd, ".", W_OK | X_OK, 0)) {
            out->unavailable |= bit;
        }
        close(fd);
    }
    if (library >= 0) close(library);
    return changed;
}

EncoreContainerReport encoreInspectContainer(const char *root, int shared) {
    EncoreContainerReport out = {0};
    int fd = open(root, DIR_FLAGS);
    if (fd < 0) { out.errors++; return out; }
    if (!shared) standard(fd, &out, 0, 0);
    unsigned budget = shared ? 1000 : 5000;
    scan(fd, 0, &budget, &out);
    return out;
}

uint32_t encoreRestoreDirectories(const char *home, uint32_t missing, uint32_t ownerWrite) {
    EncoreContainerReport out = {0};
    int fd = open(home, DIR_FLAGS);
    if (fd < 0) return 0;
    uint32_t changed = standard(fd, &out, missing, ownerWrite);
    close(fd);
    return changed;
}

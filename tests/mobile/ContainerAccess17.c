#include "../../tweak/ios17/compat/ContainerAccess17.h"
#include <assert.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <unistd.h>

int main(void) {
    char tmp[] = "/tmp/encore-check-XXXXXX";
    assert(mkdtemp(tmp) && !chdir(tmp));
    assert(!mkdir("Library", 0700));
    assert(!mkdir("Documents", 0500));
    assert(!mkdir("outside", 0500));
    assert(!symlink("../outside", "Library/Caches"));
    int fd = open("test.sqlite-wal", O_RDWR | O_CREAT | O_EXCL, 0400);
    assert(fd >= 0 && write(fd, "data", 4) == 4);
    assert(!symlink("test.sqlite-wal", "link.db"));
    assert(!symlink("..", "Library/cycle"));
    EncoreContainerReport r = encoreInspectContainer(tmp, 0);
    assert(r.missing == (EncoreTemp | EncoreSupport));
    assert(r.ownerWrite == EncoreDocuments);
    assert(r.unavailable == EncoreCaches);
    assert(r.databases == 1 && !r.limited && !r.errors);
    if (geteuid()) assert(r.deniedFiles == 1);
    EncoreContainerReport shared = encoreInspectContainer(tmp, 1);
    assert(!shared.missing && !shared.ownerWrite);
    // Exchange a missing directory for a symlink between preview and repair.
    assert(!symlink("outside", "tmp"));
    assert(encoreRestoreDirectories(tmp, r.missing, r.ownerWrite) == (EncoreSupport | EncoreDocuments));
    assert(!encoreRestoreDirectories(tmp, 15, 15));
    struct stat st;
    assert(!stat("outside", &st) && (st.st_mode & 0777) == 0500);
    assert(!stat("Documents", &st) && (st.st_mode & 0777) == 0700);
    assert(!fstat(fd, &st) && st.st_size == 4 && (st.st_mode & 0777) == 0400);
    close(fd);
    assert(!unlink("tmp") && !unlink("link.db") && !unlink("test.sqlite-wal"));
    assert(!unlink("Library/Caches") && !unlink("Library/cycle"));
    assert(!rmdir("Library/Application Support") && !rmdir("Library"));
    assert(!rmdir("Documents") && !rmdir("outside"));
    assert(!chdir("/") && !rmdir(tmp));
    puts("Container checks passed: owner-only repair, no database changes, no symlink traversal");
}

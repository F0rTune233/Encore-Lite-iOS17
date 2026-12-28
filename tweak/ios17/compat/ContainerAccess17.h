#pragma once
#include <stdint.h>

// Counts only. No paths, raw database errors or document contents.
typedef struct {
    uint32_t databases, deniedFiles, deniedParents, errors, limited;
    uint32_t missing, ownerWrite, unavailable;
} EncoreContainerReport;

enum {
    EncoreSupport = 1, EncoreDocuments = 2, EncoreTemp = 4, EncoreCaches = 8
};

EncoreContainerReport encoreInspectContainer(const char *root, int shared);
uint32_t encoreRestoreDirectories(const char *home, uint32_t missing, uint32_t ownerWrite);

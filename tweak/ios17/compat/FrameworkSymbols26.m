// Framework symbols iOS 26 added that patched apps import directly. The patcher would otherwise
// leave these weak, and a missing data constant or C function is a NULL read or call, not a value
// the app can test for.
#import <Foundation/Foundation.h>
#include <stdint.h>

// WebKit's Source/WebKit/UIProcess/API/Cocoa/WKWebsiteDataRecord.mm defines this exact string.
// iOS 17's WebKit does not know the type, so data-store queries match no records and removal is
// a no-op: the right degradation for Screen Time data that this system does not keep there.
extern NSString *const c_WKWebsiteDataTypeScreenTime __asm__("_WKWebsiteDataTypeScreenTime");
__attribute__((visibility("default"))) NSString *const c_WKWebsiteDataTypeScreenTime = @"WKWebsiteDataTypeScreenTime";

// libSystem's os/security_config.h (iOS 26) returns the current process's bitmask of
// OS_SECURITY_CONFIG_HARDENED_HEAP (1), _TPRO (2) and _MTE (4). Processes on iOS 17 do not have
// those security configurations, so "none" is the truthful answer and callers get a value rather
// than a call through NULL. (There is no getter for the other process on iOS 17 either.)
uint64_t os_security_config_get(void);
__attribute__((visibility("default"))) uint64_t os_security_config_get(void) { return 0; }

// QuartzCore constants from the upstream 0.6.x System26 backport. Clients
// pass these strings to CALayer even when the device only displays SDR.
#define ENCORE_RANGE(name, value) \
    extern NSString *const c_##name __asm__("_" #name); \
    __attribute__((visibility("default"))) NSString *const c_##name = value
ENCORE_RANGE(CADynamicRangeAutomatic, @"automatic");
ENCORE_RANGE(CADynamicRangeStandard, @"standard");
ENCORE_RANGE(CADynamicRangeConstrainedHigh, @"constrainedHigh");
ENCORE_RANGE(CADynamicRangeHigh, @"high");
#undef ENCORE_RANGE

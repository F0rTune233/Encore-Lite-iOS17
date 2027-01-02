#pragma once
#import <Foundation/Foundation.h>

// iOS 26 continued-processing registrations use a family ending in ".*".
// iOS 17 validates registration timing before matching permitted identifiers.
// Return failure before entering that path. An exact, concrete declaration
// always belongs to the native scheduler, even under an overlapping prefix.
static inline BOOL encoreContinuedOnly17(NSString *identifier, id permitted) {
    if (![identifier isKindOfClass:NSString.class] || !identifier.length ||
        ![permitted isKindOfClass:NSArray.class]) return NO;
    BOOL matched = NO;
    for (id entry in permitted) {
        if (![entry isKindOfClass:NSString.class]) continue;
        NSString *pattern = entry;
        if (![pattern hasSuffix:@".*"]) {
            if ([identifier isEqualToString:pattern]) return NO;
            continue;
        }
        if (pattern.length <= 2) continue;
        NSString *prefix = [pattern substringToIndex:pattern.length - 1];
        if ([prefix containsString:@"*"]) continue;
        if (identifier.length > prefix.length && [identifier hasPrefix:prefix]) matched = YES;
    }
    return matched;
}

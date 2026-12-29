#import "../../tweak/ios17/compat/GlassPolicy17.h"
#include <assert.h>
#include <stdio.h>

int main(void) {
    @autoreleasepool {
        for (NSString *v in @[@"17.0", @"17.6.1", @"18.7", @"", @"26.x", @"26fake", @"26."]) {
            assert(!encoreWantsGlass17((@{@"MinimumOSVersion":@"17.0",
                @"EncoreMinimumOSVersion":v, @"DTSDKName":@"iphoneos27.3"})));
        }
        assert(!encoreWantsGlass17((@{@"DTSDKName":@"iphoneos26.5"})));
        assert(!encoreWantsGlass17((@{@"MinimumOSVersion":@"26.0", @"UIDesignRequiresCompatibility":@YES})));
        assert(encoreWantsGlass17((@{@"MinimumOSVersion":@"26.0"})));
        assert(encoreWantsGlass17((@{@"MinimumOSVersion":@"17.0", @"EncoreMinimumOSVersion":@"26.0"})));
        assert(encoreWantsGlass17((@{@"MinimumOSVersion":@"17.0", @"EncoreMinimumOSVersion":@"27.1"})));
        CGRect windows[] = {CGRectMake(0,0,428,926), CGRectMake(0,0,926,428), CGRectMake(0,0,180,348)};
        for (unsigned i = 0; i < sizeof(windows)/sizeof(windows[0]); ++i) {
            CGRect window = windows[i];
            assert(!encorePanelHasEdge17(window,window,3));
            assert(!encorePanelHasEdge17(CGRectInset(window,0.1,0.1),window,3));
            assert(!encorePanelHasEdge17(CGRectInset(window,-10,-10),window,3));
            assert(encorePanelHasEdge17(CGRectInset(window,12,18),window,3));
            assert(encorePanelHasEdge17(CGRectOffset(window,0,window.size.height/2),window,3));
        }
        CGRect bar = CGRectMake(0,0,390,44);
        CGRect label = CGRectMake(16,12,30,20);
        CGRect capsule = encoreBarPlateRect17(label, label.size, bar);
        assert(CGRectContainsRect(capsule,label) && CGRectContainsRect(bar,capsule));
        assert(capsule.size.width > label.size.width && capsule.size.height > label.size.height);
        assert(CGRectIsNull(encoreBarPlateRect17(CGRectZero,CGSizeZero,bar)));
        CGRect symbol = CGRectMake(12,10,24,24);
        CGRect text = CGRectMake(40,12,34,20);
        CGRect row = CGRectUnion(symbol,text);
        CGRect joined = encoreBarContents17(row,row,bar);
        assert(CGRectContainsRect(joined,symbol) && CGRectContainsRect(joined,text));
        assert(CGRectGetMinX(joined) < CGRectGetMinX(row) && CGRectGetMaxX(joined) > CGRectGetMaxX(row));
        CGRect logo = CGRectMake(26,14,58,16);
        CGRect pill = encoreBarContents17(logo,logo,bar);
        assert(CGRectContainsRect(pill,logo) && pill.size.width > logo.size.width);
        assert(CGRectContainsRect(bar,encoreBarContents17(symbol,symbol,bar)));
        puts("Verified minimum version, full-window exclusion and compact bar label padding");
    }
}

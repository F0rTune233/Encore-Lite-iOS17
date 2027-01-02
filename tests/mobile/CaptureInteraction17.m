#import <Foundation/Foundation.h>
#include <assert.h>

@interface UIView : NSObject
@end
@implementation UIView
@end
@protocol UIInteraction <NSObject>
@property (nonatomic, weak, readonly) UIView *view;
- (void)willMoveToView:(UIView *)view;
- (void)didMoveToView:(UIView *)view;
@end
#define ENCORE_CAPTURE_TEST 1
#define ENCORE_SYSTEM 17
#import "../../shims/missing/swiftui/UIKitGaps.m"

int main(void) {
    @autoreleasepool {
        __block int first = 0, second = 0;
        EncoreCaptureEventInteraction *capture = [[EncoreCaptureEventInteraction alloc]
            initWithPrimaryEventHandler:^(id event) { ++first; }
            secondaryEventHandler:^(id event) { ++second; }];
        assert([capture conformsToProtocol:@protocol(UIInteraction)]);
        assert(capture.isEnabled && capture.view == nil);
        @autoreleasepool {
            UIView *view = [UIView new];
            [capture willMoveToView:view];
            [capture didMoveToView:view];
            assert(capture.view == view);
            capture.primaryHandler(nil);
            assert(first == 1 && !second);
            capture.secondaryHandler(nil);
            assert(second == 1);
            capture.enabled = NO;
            [capture willMoveToView:nil];
            [capture didMoveToView:nil];
            assert(capture.view == nil && !capture.isEnabled);
            [capture didMoveToView:view];
        }
        assert(capture.view == nil);
        assert(first == 1 && second == 1);
        puts("Verified UIInteraction conformance, weak view lifecycle and capture handler ownership");
    }
}

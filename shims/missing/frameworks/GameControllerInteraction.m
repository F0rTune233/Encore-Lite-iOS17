// GCEventInteraction (iOS 18), the UIKit side of handlesGameControllerEvents: UIKit owns attachment and detachment.
#import <UIKit/UIKit.h>

__attribute__((visibility("default")))
@interface GCEventInteraction : NSObject <UIInteraction>
@property (nonatomic) NSUInteger handledEventTypes;
@property (nonatomic) BOOL receivesEventsInView;
@property (nonatomic, weak, readwrite) UIView *view;
@end

@implementation GCEventInteraction
- (void)willMoveToView:(UIView *)view {
    if (view != self.view) self.view = nil;
}
- (void)didMoveToView:(UIView *)view { self.view = view; }
@end

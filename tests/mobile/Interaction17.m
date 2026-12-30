#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <objc/runtime.h>
#import <assert.h>
#import <math.h>

// Exercise the actual forwarding functions without UIKit hardware.
typedef NSInteger UINotificationFeedbackType;
@interface Feedback17 : NSObject
@property int calls;
@property CGFloat intensity;
@property NSInteger type;
@end
@implementation Feedback17
- (void)impactOccurred { self.calls++; }
- (void)impactOccurredWithIntensity:(CGFloat)value { self.intensity = value; self.calls++; }
- (void)selectionChanged { self.calls++; }
- (void)notificationOccurred:(NSInteger)type { self.type = type; self.calls++; }
@end
typedef Feedback17 UIImpactFeedbackGenerator, UISelectionFeedbackGenerator, UINotificationFeedbackGenerator;
@interface CADisplayLink : NSObject
@end
@implementation CADisplayLink
+ (instancetype)displayLinkWithTarget:(id)obj selector:(SEL)sel { return [self new]; }
- (instancetype)displayLinkWithTarget:(id)obj selector:(SEL)sel { return self; }
@end
@interface UIWindowScene : NSObject
@property (strong) CADisplayLink *screen;
@end
@implementation UIWindowScene
@end
@interface UIView : NSObject
@property CGFloat alpha;
@end
@implementation UIView
@end
@interface UIListContentView : UIView
@property (copy) id configuration;
@end
@implementation UIListContentView
@end
@interface UIListContentConfiguration : NSObject <NSCopying>
@end
@implementation UIListContentConfiguration
- (id)copyWithZone:(NSZone *)zone { return [UIListContentConfiguration new]; }
- (id)updatedConfigurationForState:(id)state { return [self copy]; }
- (UIListContentView *)makeContentView {
    UIListContentView *view = [UIListContentView new];
    view.alpha = 0.8;
    view.configuration = self;
    return view;
}
@end

#include "../../shims/mobile/UIKitInteraction17.inc"

int main(void) {
    @autoreleasepool {
        Feedback17 *feedback = [Feedback17 new];
        impact17(feedback, NULL, CGPointZero);
        impactIntensity17(feedback, NULL, 0.6, CGPointZero);
        selection17(feedback, NULL, CGPointZero);
        notification17(feedback, NULL, 2, CGPointZero);
        assert(feedback.calls == 4 && feedback.intensity == 0.6 && feedback.type == 2);
        UIWindowScene *scene = [UIWindowScene new];
        scene.screen = [CADisplayLink new];
        assert(sceneLink17(scene, NULL, feedback, @selector(selectionChanged)) == scene.screen);
        scene.screen = nil;
        assert(sceneLink17(scene, NULL, feedback, @selector(selectionChanged)) != nil);
        UIListContentConfiguration *source = [UIListContentConfiguration new];
        assert(listAlpha17(source, NULL) == 1);
        setListAlpha17(source, NULL, 0.5);
        UIListContentConfiguration *config = [[source copy] updatedConfigurationForState:nil];
        assert(listAlpha17(config, NULL) == 0.5);
        UIListContentView *row = [config makeContentView];
        assert(row.alpha == 0.4);
        row.configuration = config;
        assert(row.alpha == 0.4);
        row.configuration = [UIListContentConfiguration new];
        assert(row.alpha == 0.8);
        setListAlpha17(config, NULL, -1);
        row.configuration = config;
        assert(row.alpha == 0);
        row.alpha = 0.6;
        row.configuration = [UIListContentConfiguration new];
        assert(row.alpha == 0.6);
        NSLog(@"Display links, haptics, list configuration copies and reuse passed");
    }
    return 0;
}

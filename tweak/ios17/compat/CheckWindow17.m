#import <UIKit/UIKit.h>

// Register before the first scene is connected, but do not construct UIKit
// objects or access app files from a library initializer.
extern void encoreEnableLocalChecks(void);
__attribute__((constructor)) static void registerLocalChecks(void) {
    @autoreleasepool {
        NSBundle *bundle = NSBundle.mainBundle;
        if (![bundle.bundleURL.pathExtension isEqualToString:@"app"] ||
            bundle.infoDictionary[@"NSExtension"]) return;
        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidFinishLaunchingNotification
            object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                encoreEnableLocalChecks();
            }];
    }
}

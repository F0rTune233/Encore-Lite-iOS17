// UITraitListEnvironment, the one trait class iOS 18 added. An app that registers for changes of every trait passes it too, and iOS 17 ends an app
// whose trait has no name (Chrome). An explicit custom trait override can replace the unspecified default.
#import <UIKit/UIKit.h>

__attribute__((visibility("default"), objc_runtime_name("UITraitListEnvironment")))
@interface EncoreListEnvironmentTrait : NSObject <UINSIntegerTraitDefinition>
@end
@implementation EncoreListEnvironmentTrait
+ (NSInteger)defaultValue { return 0; }
+ (NSString *)name { return @"ListEnvironment"; }
+ (NSString *)identifier { return @"UITraitListEnvironment"; }
@end

#define TRAIT(NAME, PROTOCOL, TYPE, DEFAULT) \
    __attribute__((visibility("default"), objc_runtime_name("UITrait" #NAME))) @interface EncoreTrait##NAME : NSObject <PROTOCOL> @end \
    @implementation EncoreTrait##NAME \
    + (TYPE)defaultValue { return DEFAULT; } \
    + (NSString *)name { return @#NAME; } \
    + (NSString *)identifier { return @"UITrait" #NAME; } \
    @end
TRAIT(TabAccessoryEnvironment, UINSIntegerTraitDefinition, NSInteger, 0)
TRAIT(ResolvesNaturalAlignmentWithBaseWritingDirection, UIObjectTraitDefinition, id, nil)
TRAIT(SystemPrefersReducedResourceUsage, UINSIntegerTraitDefinition, NSInteger, 0)

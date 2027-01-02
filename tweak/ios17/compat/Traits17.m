// UITraitListEnvironment, the one trait class iOS 18 added. An app that registers for changes of every trait passes it too, and iOS 17 ends an app
// whose trait has no name (Chrome). An explicit custom trait override can replace the unspecified default.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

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
TRAIT(HDRHeadroomUsageLimit, UINSIntegerTraitDefinition, NSInteger, 0)
TRAIT(SplitViewControllerLayoutEnvironment, UINSIntegerTraitDefinition, NSInteger, 0)

static NSInteger encoreHDRHeadroomUsageLimit17(UITraitCollection *self, SEL _cmd) {
    return [self valueForNSIntegerTrait:(Class)EncoreTraitHDRHeadroomUsageLimit.class];
}

static NSInteger encoreSplitViewLayoutEnvironment17(UITraitCollection *self, SEL _cmd) {
    return [self valueForNSIntegerTrait:(Class)EncoreTraitSplitViewControllerLayoutEnvironment.class];
}

static BOOL encoreResolvesNaturalAlignment17(UITraitCollection *self, SEL _cmd) {
    id value = [self objectForTrait:(Class)EncoreTraitResolvesNaturalAlignmentWithBaseWritingDirection.class];
    return [value isKindOfClass:NSNumber.class] ? [value boolValue] : NO;
}

static UITraitCollection *encoreTraitsWithHDRHeadroomUsageLimit17(Class self, SEL _cmd, NSInteger limit) {
    return [self traitCollectionWithMutations:^(id<UIMutableTraits> mutableTraits) {
        [mutableTraits setNSIntegerValue:limit forTrait:(Class)EncoreTraitHDRHeadroomUsageLimit.class];
    }];
}

static UITraitCollection *encoreTraitsWithTabAccessoryEnvironment17(Class self, SEL _cmd, NSInteger environment) {
    return [self traitCollectionWithMutations:^(id<UIMutableTraits> mutableTraits) {
        [mutableTraits setNSIntegerValue:environment forTrait:(Class)EncoreTraitTabAccessoryEnvironment.class];
    }];
}

static UITraitCollection *encoreTraitsWithResolvesNaturalAlignment17(Class self, SEL _cmd, BOOL resolves) {
    return [self traitCollectionWithMutations:^(id<UIMutableTraits> mutableTraits) {
        [mutableTraits setObject:@(resolves) forTrait:(Class)EncoreTraitResolvesNaturalAlignmentWithBaseWritingDirection.class];
    }];
}

__attribute__((constructor(200)))
static void installTraitCollection26Methods(void) {
    if (NSProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26) return;
    Class traits = UITraitCollection.class;
    Class meta = object_getClass(traits);
    const struct { Class target; const char *name; IMP imp; const char *types; BOOL isClass; } methods[] = {
        {traits, "hdrHeadroomUsageLimit", (IMP)encoreHDRHeadroomUsageLimit17, "q@:", NO},
        {traits, "splitViewControllerLayoutEnvironment", (IMP)encoreSplitViewLayoutEnvironment17, "q@:", NO},
        {traits, "resolvesNaturalAlignmentWithBaseWritingDirection", (IMP)encoreResolvesNaturalAlignment17, "B@:", NO},
        {meta, "traitCollectionWithHDRHeadroomUsageLimit:", (IMP)encoreTraitsWithHDRHeadroomUsageLimit17, "@@:q", YES},
        {meta, "traitCollectionWithTabAccessoryEnvironment:", (IMP)encoreTraitsWithTabAccessoryEnvironment17, "@@:q", YES},
        {meta, "traitCollectionWithResolvesNaturalAlignmentWithBaseWritingDirection:", (IMP)encoreTraitsWithResolvesNaturalAlignment17, "@@:B", YES},
    };
    for (size_t i = 0; i < sizeof(methods) / sizeof(*methods); i++) {
        SEL sel = sel_registerName(methods[i].name);
        BOOL exists = methods[i].isClass ? (class_getClassMethod(traits, sel) != NULL)
                                         : (class_getInstanceMethod(traits, sel) != NULL);
        if (!exists) {
            class_addMethod(methods[i].target, sel, methods[i].imp, methods[i].types);
        }
    }
}

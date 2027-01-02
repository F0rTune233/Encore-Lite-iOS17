// iOS 17 can store a continued-processing request but cannot deliver one.
// In particular it asserts on late registration, even for a wildcard
// identifier that would otherwise fail the permitted-identifier check.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import "ContinuedTaskPolicy17.h"

NS_ASSUME_NONNULL_BEGIN

@interface BGTaskRequest : NSObject <NSCopying>
@property (readonly, copy) NSString *identifier;
@property (copy, nullable) NSDate *earliestBeginDate;
@end

@interface BGProcessingTaskRequest : BGTaskRequest
- (instancetype)initWithIdentifier:(NSString *)identifier;
@property BOOL requiresNetworkConnectivity;
@property BOOL requiresExternalPower;
@end

@interface BGTask : NSObject
@property (readonly, copy) NSString *identifier;
@property (nullable, copy) void (^expirationHandler)(void);
- (void)setTaskCompletedWithSuccess:(BOOL)success;
@end

@interface BGProcessingTask : BGTask
@end

typedef NS_ENUM(NSInteger, BGContinuedProcessingTaskRequestSubmissionStrategy) {
    BGContinuedProcessingTaskRequestSubmissionStrategyFail = 0,
    BGContinuedProcessingTaskRequestSubmissionStrategyQueue = 1
};
typedef NS_OPTIONS(NSInteger, BGContinuedProcessingTaskRequestResources) {
    BGContinuedProcessingTaskRequestResourcesDefault = 0,
    BGContinuedProcessingTaskRequestResourcesGPU = (1 << 0)
};

@interface BGContinuedProcessingTaskRequest : BGProcessingTaskRequest
@property (copy, nonnull) NSString *title;
@property (copy, nonnull) NSString *subtitle;
@property (nonatomic) BGContinuedProcessingTaskRequestSubmissionStrategy strategy;
@property (nonatomic) BGContinuedProcessingTaskRequestResources requiredResources;
- (instancetype)initWithIdentifier:(NSString *)identifier title:(NSString *)title subtitle:(NSString *)subtitle;
@end

@implementation BGContinuedProcessingTaskRequest {
    NSString *_title;
    NSString *_subtitle;
}
- (instancetype)initWithIdentifier:(NSString *)identifier title:(NSString *)title subtitle:(NSString *)subtitle {
    if ((self = [super initWithIdentifier:identifier])) {
        _title = [title copy] ?: @"";
        _subtitle = [subtitle copy] ?: @"";
        _strategy = BGContinuedProcessingTaskRequestSubmissionStrategyQueue;
        _requiredResources = BGContinuedProcessingTaskRequestResourcesDefault;
    }
    return self;
}
- (instancetype)initWithIdentifier:(NSString *)identifier {
    return [self initWithIdentifier:identifier title:@"" subtitle:@""];
}
- (NSString *)title { return _title; }
- (void)setTitle:(NSString *)title { _title = [title copy] ?: @""; }
- (NSString *)subtitle { return _subtitle; }
- (void)setSubtitle:(NSString *)subtitle { _subtitle = [subtitle copy] ?: @""; }
- (id)copyWithZone:(nullable NSZone *)zone {
    BGContinuedProcessingTaskRequest *copy = [[[self class] allocWithZone:zone] initWithIdentifier:self.identifier title:self.title subtitle:self.subtitle];
    copy.earliestBeginDate = self.earliestBeginDate;
    copy.strategy = self.strategy;
    copy.requiredResources = self.requiredResources;
    return copy;
}
@end

@interface BGContinuedProcessingTask : BGProcessingTask <NSProgressReporting>
@property (copy, readonly) NSString *title;
@property (copy, readonly) NSString *subtitle;
@property (strong, readonly) NSProgress *progress;
- (void)updateTitle:(NSString *)title subtitle:(NSString *)subtitle;
@end

@implementation BGContinuedProcessingTask {
    NSString *_title;
    NSString *_subtitle;
    NSProgress *_progress;
}
- (NSString *)title { return _title ?: @""; }
- (NSString *)subtitle { return _subtitle ?: @""; }
- (NSProgress *)progress {
    if (!_progress) _progress = [NSProgress progressWithTotalUnitCount:1];
    return _progress;
}
- (void)updateTitle:(NSString *)title subtitle:(NSString *)subtitle {
    _title = [title copy] ?: @"";
    _subtitle = [subtitle copy] ?: @"";
}
@end

extern NSErrorDomain const BGTaskSchedulerErrorDomain;
typedef void (^EncoreLaunchTask17)(BGTask *);
typedef BOOL (*EncoreRegister17)(id, SEL, NSString *, dispatch_queue_t _Nullable, EncoreLaunchTask17);
typedef BOOL (*EncoreSubmit17)(id, SEL, BGTaskRequest *, NSError * _Nullable __autoreleasing * _Nullable);
static EncoreRegister17 nativeRegister17;
static EncoreSubmit17 nativeSubmit17;
static NSArray * _Nullable permitted17;

static BOOL registerTask17(id scheduler, SEL selector, NSString *identifier, dispatch_queue_t _Nullable queue,
                           EncoreLaunchTask17 handler) {
    if (encoreContinuedOnly17(identifier, permitted17)) return NO;
    @try {
        return nativeRegister17(scheduler, selector, identifier, queue, handler);
    } @catch (NSException *exception) {
        (void)exception;
        return NO;
    }
}

static BOOL submitTask17(id scheduler, SEL selector, BGTaskRequest *request, NSError * _Nullable __autoreleasing * _Nullable error) {
    if (![request isKindOfClass:BGContinuedProcessingTaskRequest.class])
        return nativeSubmit17(scheduler, selector, request, error);
    // BGTaskSchedulerErrorCodeUnavailable. Never enqueue a plain processing
    // task under a handler that expects an iOS 26 continued-processing task.
    if (error) *error = [NSError errorWithDomain:BGTaskSchedulerErrorDomain code:1 userInfo:nil];
    return NO;
}

static BGContinuedProcessingTaskRequestResources supportedResources17(id schedulerClass, SEL selector) {
    (void)schedulerClass;
    (void)selector;
    return BGContinuedProcessingTaskRequestResourcesDefault;
}

NS_ASSUME_NONNULL_END

__attribute__((constructor)) static void installContinuedTasks17(void) {
    @autoreleasepool {
        Class scheduler = NSClassFromString(@"BGTaskScheduler");
        if (!scheduler) return;
        Class schedulerMeta = object_getClass(scheduler);
        if (schedulerMeta) {
#if __LP64__
            class_addMethod(schedulerMeta, sel_registerName("supportedResources"), (IMP)supportedResources17, "q@:");
#else
            class_addMethod(schedulerMeta, sel_registerName("supportedResources"), (IMP)supportedResources17, "i@:");
#endif
        }
        id identifiers = [NSBundle.mainBundle objectForInfoDictionaryKey:@"BGTaskSchedulerPermittedIdentifiers"];
        if ([identifiers isKindOfClass:NSArray.class]) permitted17 = [identifiers copy];
        Method registration = class_getInstanceMethod(scheduler,
            NSSelectorFromString(@"registerForTaskWithIdentifier:usingQueue:launchHandler:"));
        Method submit = class_getInstanceMethod(scheduler, NSSelectorFromString(@"submitTaskRequest:error:"));
        if (registration && method_getNumberOfArguments(registration) == 5) {
            nativeRegister17 = (EncoreRegister17)method_getImplementation(registration);
            method_setImplementation(registration, (IMP)registerTask17);
        }
        if (submit && method_getNumberOfArguments(submit) == 4) {
            nativeSubmit17 = (EncoreSubmit17)method_getImplementation(submit);
            method_setImplementation(submit, (IMP)submitTask17);
        }
    }
}

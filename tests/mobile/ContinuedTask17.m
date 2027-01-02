#import <Foundation/Foundation.h>
#include <assert.h>
#import "../../tweak/ios17/compat/BackgroundContinued26.m"

NSErrorDomain const BGTaskSchedulerErrorDomain = @"BGTaskSchedulerErrorDomain";

@implementation BGTaskRequest
- (id)copyWithZone:(NSZone *)zone { return self; }
@end
@implementation BGProcessingTaskRequest
- (instancetype)initWithIdentifier:(NSString *)identifier { return [super init]; }
@end
@implementation BGTask
- (void)setTaskCompletedWithSuccess:(BOOL)success {}
@end
@implementation BGProcessingTask
@end

static NSInteger registrations, submissions;
static BOOL shouldThrowOnRegister;
static BOOL nativeRegister(id scheduler, SEL sel, NSString *identifier, dispatch_queue_t queue, EncoreLaunchTask17 handler) {
    ++registrations;
    if (shouldThrowOnRegister) {
        @throw [NSException exceptionWithName:NSInternalInconsistencyException
                                       reason:@"All launch handlers must be registered before application finishes launching"
                                     userInfo:nil];
    }
    if (handler) handler([BGTask new]);
    return YES;
}
static BOOL nativeSubmit(id scheduler, SEL sel, BGTaskRequest *task, NSError **error) {
    ++submissions;
    return YES;
}
int main(void) {
    @autoreleasepool {
        NSObject *scheduler = [NSObject new];
        nativeRegister17 = nativeRegister;
        nativeSubmit17 = nativeSubmit;
        permitted17 = @[@"sample.refresh", @"sample.sync.*", @"sample.sync.exact", @42, @"bad.*.*"];
        assert(encoreContinuedOnly17(@"sample.sync.123", permitted17));
        assert(encoreContinuedOnly17(@"sample.sync.upload.123", permitted17));
        assert(encoreContinuedOnly17(@"sample.sync.*", permitted17));
        assert(!encoreContinuedOnly17(@"sample.sync.exact", permitted17));
        assert(!encoreContinuedOnly17(@"sample.sync.", permitted17));
        assert(!encoreContinuedOnly17(@"sample.syncExtra.1", permitted17));
        assert(!encoreContinuedOnly17(@"sample.sync.123", @"sample.sync.*"));
        assert(!encoreContinuedOnly17(@"unrelated", permitted17));
        __block NSInteger invoked = 0;
        EncoreLaunchTask17 handler = ^(BGTask *task) { ++invoked; };
        for (int i = 0; i < 2; ++i) assert(!registerTask17(scheduler, @selector(init), @"sample.sync.123", nil, handler));
        assert(!invoked && !registrations);
        assert(registerTask17(scheduler, @selector(init), @"sample.refresh", nil, handler));
        assert(registerTask17(scheduler, @selector(init), @"sample.sync.exact", nil, handler));
        assert(invoked == 2 && registrations == 2);
        shouldThrowOnRegister = YES;
        assert(!registerTask17(scheduler, @selector(init), @"sample.late", nil, handler));
        permitted17 = nil;
        assert(!registerTask17(scheduler, @selector(init), @"sample.empty.late", nil, handler));
        shouldThrowOnRegister = NO;
        assert(registrations == 4 && invoked == 2);
        NSError *error = nil;
        BGContinuedProcessingTaskRequest *request = [[BGContinuedProcessingTaskRequest alloc]
            initWithIdentifier:@"sample.sync.123" title:@"Title" subtitle:@"Progress"];
        assert(!submitTask17(scheduler, @selector(init), request, &error));
        assert(error.code == 1 && [error.domain isEqualToString:BGTaskSchedulerErrorDomain]);
        assert(!submitTask17(scheduler, @selector(init), request, NULL));
        assert(!submissions);
        assert(submitTask17(scheduler, @selector(init), [BGProcessingTaskRequest new], NULL));
        assert(submissions == 1);
        puts("Verified wildcard isolation, late-registration safety, and native background task forwarding");
    }
}

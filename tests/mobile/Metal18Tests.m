// Host unit tests for Metal 18.0 descriptors, EncoreResidencySet, EncoreLogState and device hooks.
// Compile: xcrun clang -fobjc-arc -Wall -Werror -framework Foundation tests/mobile/Metal18Tests.m -o /tmp/metal18 && /tmp/metal18
#define ENCORE_METAL18_TEST 1
#import "../../shims/mobile/MetalVersions.m"
#include <assert.h>
#include <stdio.h>

@interface TestMetalAllocation : NSObject
@property (nonatomic) uint64_t allocatedSize;
@end
@implementation TestMetalAllocation
+ (instancetype)allocationWithSize:(uint64_t)size {
    TestMetalAllocation *a = [self new];
    a.allocatedSize = size;
    return a;
}
@end

@interface TestMetalDevice : NSObject
- (id)newResidencySetWithDescriptor:(id)descriptor error:(NSError **)error;
- (id)newLogStateWithDescriptor:(id)descriptor error:(NSError **)error;
@end
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wincomplete-implementation"
@implementation TestMetalDevice
// Implementations are installed dynamically by encore_install_metal18_device_methods.
@end
#pragma clang diagnostic pop

int main(void) {
    @autoreleasepool {
        // 1. MTLResidencySetDescriptor properties, capacity aliasing, copying, equality.
        EncoreResidencySetDescriptor *resDesc = [EncoreResidencySetDescriptor new];
        assert(resDesc.label == nil && resDesc.initialCapacity == 0 && resDesc.allocationCapacity == 0);
        resDesc.label = @"Geometry";
        resDesc.initialCapacity = 16;
        assert(resDesc.allocationCapacity == 16);
        resDesc.allocationCapacity = 32;
        assert(resDesc.initialCapacity == 32);

        EncoreResidencySetDescriptor *resCopy = [resDesc copy];
        assert(resCopy != resDesc);
        assert([resCopy isEqual:resDesc] && resCopy.hash == resDesc.hash);
        assert([resCopy.label isEqualToString:@"Geometry"] && resCopy.initialCapacity == 32 && resCopy.allocationCapacity == 32);
        resCopy.label = @"Other";
        assert(![resCopy isEqual:resDesc] && [resDesc.label isEqualToString:@"Geometry"]);

        // 2. MTLLogStateDescriptor defaults, properties, copying, equality.
        EncoreLogStateDescriptor *logDesc = [EncoreLogStateDescriptor new];
        assert(logDesc.level == 2 && logDesc.bufferSize == 1024 * 1024);
        logDesc.level = 4;
        logDesc.bufferSize = 8192;
        EncoreLogStateDescriptor *logCopy = [logDesc copy];
        assert(logCopy != logDesc);
        assert([logCopy isEqual:logDesc] && logCopy.hash == logDesc.hash);
        assert(logCopy.level == 4 && logCopy.bufferSize == 8192);
        logCopy.bufferSize = 4096;
        assert(![logCopy isEqual:logDesc]);

        // 3. Hooked MTLDevice factory methods (+1 ARC ownership & error handling).
        encore_install_metal18_device_methods(TestMetalDevice.class);
        TestMetalDevice *device = [TestMetalDevice new];

        NSError *error = nil;
        id badSet = [device newResidencySetWithDescriptor:nil error:&error];
        assert(badSet == nil && error != nil && [error.domain isEqualToString:@"MTLResidencySetErrorDomain"]);

        error = nil;
        id badLog = [device newLogStateWithDescriptor:nil error:&error];
        assert(badLog == nil && error != nil && [error.domain isEqualToString:@"MTLLogStateErrorDomain"]);

        // 4. EncoreResidencySet allocation tracking and commit lifecycle.
        error = nil;
        EncoreResidencySet *set = [device newResidencySetWithDescriptor:resDesc error:&error];
        assert(set != nil && error == nil);
        assert([set.label isEqualToString:@"Geometry"] && set.device == device);
        assert(set.allocationCount == 0 && set.allocatedSize == 0 && set.allAllocations.count == 0);

        TestMetalAllocation *a1 = [TestMetalAllocation allocationWithSize:1024];
        TestMetalAllocation *a2 = [TestMetalAllocation allocationWithSize:2048];
        TestMetalAllocation *a3 = [TestMetalAllocation allocationWithSize:4096];

        // Pending additions do not appear until commit.
        [set addAllocation:a1];
        assert(set.allocationCount == 0 && ![set containsAllocation:a1]);
        [set commit];
        assert(set.allocationCount == 1 && set.allocatedSize == 1024 && [set containsAllocation:a1]);

        // Batch add (including duplicate a1) and commit.
        const id __unsafe_unretained batch[3] = { a1, a2, a3 };
        [set addAllocations:batch count:3];
        [set commit];
        assert(set.allocationCount == 3 && set.allocatedSize == 7168);
        assert([set containsAllocation:a1] && [set containsAllocation:a2] && [set containsAllocation:a3]);
        assert(set.allAllocations.count == 3);

        // Single and batch removal.
        [set removeAllocation:a2];
        [set commit];
        assert(set.allocationCount == 2 && set.allocatedSize == 5120 && ![set containsAllocation:a2]);

        const id __unsafe_unretained rem[2] = { a1, a2 };
        [set removeAllocations:rem count:2];
        [set commit];
        assert(set.allocationCount == 1 && set.allocatedSize == 4096 && [set containsAllocation:a3]);

        // Residency lifecycle and removeAllAllocations.
        [set requestResidency];
        [set endResidency];
        [set removeAllAllocations];
        assert(set.allocationCount == 1);
        [set commit];
        assert(set.allocationCount == 0 && set.allocatedSize == 0 && set.allAllocations.count == 0);

        // 5. EncoreLogState stub.
        error = nil;
        EncoreLogState *logState = [device newLogStateWithDescriptor:logDesc error:&error];
        assert(logState != nil && error == nil && logState.level == 4 && logState.bufferSize == 8192);
        [logState addLogHandler:^(NSString *subSystem, NSString *category, NSInteger logLevel, NSString *message) {
            (void)subSystem; (void)category; (void)logLevel; (void)message;
        }];

        puts("Metal 18 tests passed");
    }
    return 0;
}

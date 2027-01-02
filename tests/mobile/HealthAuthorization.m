// clang -fobjc-arc -Wall -Werror -framework Foundation tests/mobile/HealthAuthorization.m -o /tmp/health && /tmp/health
#import "../../shims/mobile/HealthTypes.m"
#include <assert.h>

@protocol TestStateOfMindAPI
- (NSString *)identifier;
- (NSInteger)kind;
- (double)valence;
- (NSInteger)valenceClassification;
- (NSArray *)labels;
- (NSArray *)associations;
- (NSDate *)startDate;
- (NSDictionary *)metadata;
- (id)sampleType;
@end

@interface NSObject (TestStateOfMindFactory)
+ (id)stateOfMindType;
+ (id<TestStateOfMindAPI>)stateOfMindWithDate:(NSDate *)date kind:(NSInteger)kind valence:(double)valence
                                       labels:(NSArray *)labels associations:(NSArray *)associations metadata:(NSDictionary *)metadata;
+ (id<TestStateOfMindAPI>)stateOfMindWithDate:(NSDate *)date kind:(NSInteger)kind valence:(double)valence
                                       labels:(NSArray *)labels associations:(NSArray *)associations;
@end

@interface TestHKSample : NSObject @end
@implementation TestHKSample @end

@interface TestHKSampleType : NSObject @end
@implementation TestHKSampleType @end

@interface TestHKObjectType : NSObject @end
@implementation TestHKObjectType @end

@interface FutureType : NSObject @end
@implementation FutureType @end

@interface RefusedType : NSObject @end          // may be read, and not shared
@implementation RefusedType @end

@interface TestHealthStore : NSObject
@property NSUInteger asks, checks, saves;
@property NSSet *sharing, *reading;
@property NSArray *savedObjects;
@end
static void refuse(NSSet *share) { for (id t in share) if ([t isKindOfClass:RefusedType.class]) @throw [NSException exceptionWithName:NSInvalidArgumentException reason:@"not allowed" userInfo:nil]; }
@implementation TestHealthStore
- (void)requestAuthorizationToShareTypes:(NSSet *)share readTypes:(NSSet *)read completion:(void (^)(BOOL, NSError *))done {
    refuse(share);
    self.asks++;
    self.sharing = share;
    self.reading = read;
}
- (void)getRequestStatusForAuthorizationToShareTypes:(NSSet *)share readTypes:(NSSet *)read completion:(void (^)(NSInteger, NSError *))done {
    refuse(share);
    self.checks++;
    self.sharing = share;
    self.reading = read;
}
- (NSInteger)authorizationStatusForType:(id)type {
    (void)type;
    return 2;
}
- (void)saveObject:(id)object withCompletion:(void (^)(BOOL, NSError *))done {
    self.saves++;
    self.savedObjects = object ? @[object] : @[];
    if (done) done(YES, nil);
}
- (void)saveObjects:(NSArray *)objects withCompletion:(void (^)(BOOL, NSError *))done {
    self.saves++;
    self.savedObjects = objects;
    if (done) done(YES, nil);
}
@end

static void empty(TestHealthStore *store, NSSet *share, NSSet *read) {
    dispatch_semaphore_t asked = dispatch_semaphore_create(0), checked = dispatch_semaphore_create(0);
    [store requestAuthorizationToShareTypes:share readTypes:read completion:^(BOOL success, NSError *error) {
        assert(success && !error && !NSThread.isMainThread);
        dispatch_semaphore_signal(asked);
    }];
    [store getRequestStatusForAuthorizationToShareTypes:share readTypes:read completion:^(NSInteger status, NSError *error) {
        assert(status == 2 && !error && !NSThread.isMainThread);
        dispatch_semaphore_signal(checked);
    }];
    assert(!store.asks && !store.checks);
    assert(!dispatch_semaphore_wait(asked, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC)));
    assert(!dispatch_semaphore_wait(checked, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC)));
}

int main(void) {
    @autoreleasepool {
        gQuantity = FutureType.class;
        hookStore(TestHealthStore.class);
        TestHealthStore *store = [TestHealthStore new];
        id future = [FutureType new], real = [NSObject new];
        NSSet *unsupported = [NSSet setWithObject:future], *mixed = [NSSet setWithObjects:future, real, nil];
        empty(store, unsupported, nil);
        empty(store, nil, nil);
        empty(store, NSSet.set, NSSet.set);
        empty(store, nil, NSSet.set);
        id refused = [RefusedType new];
        NSSet *some = [NSSet setWithObjects:refused, real, nil], *none = [NSSet setWithObject:refused];
        [store requestAuthorizationToShareTypes:some readTypes:some completion:nil];
        assert(store.asks == 1 && [store.sharing isEqual:[NSSet setWithObject:real]] && [store.reading isEqual:some]);
        [store getRequestStatusForAuthorizationToShareTypes:some readTypes:nil completion:nil];
        assert([store.sharing isEqual:[NSSet setWithObject:real]] && !store.reading);
        store.asks = store.checks = 0;
        dispatch_semaphore_t told = dispatch_semaphore_create(0);
        [store requestAuthorizationToShareTypes:none readTypes:nil completion:^(BOOL success, NSError *error) { dispatch_semaphore_signal(told); }];
        assert(!store.asks && !dispatch_semaphore_wait(told, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC)));
        store.asks = store.checks = 0;
        [store requestAuthorizationToShareTypes:nil readTypes:nil completion:nil];
        [store getRequestStatusForAuthorizationToShareTypes:nil readTypes:nil completion:nil];
        [store requestAuthorizationToShareTypes:unsupported readTypes:mixed completion:nil];
        assert(store.asks == 1 && !store.sharing.count && [store.reading isEqual:[NSSet setWithObject:real]]);
        [store getRequestStatusForAuthorizationToShareTypes:mixed readTypes:nil completion:nil];
        assert(store.checks == 1 && [store.sharing isEqual:[NSSet setWithObject:real]] && !store.reading);

        // HKStateOfMind runtime class and +[HKObjectType stateOfMindType] stand-in.
        gStateOfMindType = subclass("TestHKSampleType", "EncoreTestStateOfMindType");
        assert(gStateOfMindType != Nil);
        class_addMethod(object_getClass(TestHKObjectType.class), sel_registerName("stateOfMindType"), (IMP)stateOfMindType, "@@:");
        id<TestStateOfMindAPI> moodType = [TestHKObjectType stateOfMindType];
        id moodType2 = [TestHKObjectType stateOfMindType];
        assert(moodType != nil && moodType == moodType2 && isStandIn(moodType));
        assert([(id)moodType isKindOfClass:TestHKSampleType.class]);
        assert([[moodType identifier] isEqualToString:@"HKDataTypeIdentifierStateOfMind"]);
        assert([store authorizationStatusForType:moodType] == 1);
        assert([store authorizationStatusForType:real] == 2);

        store.asks = store.checks = 0;
        empty(store, [NSSet setWithObject:moodType], [NSSet setWithObject:moodType]);

        Class moodClass = installStateOfMindClass(TestHKSample.class);
        assert(moodClass != Nil && moodClass == objc_getClass("HKStateOfMind"));
        assert(class_getSuperclass(moodClass) == TestHKSample.class);

        NSDate *now = [NSDate date];
        NSArray *expectedLabels = @[@10, @20];
        NSArray *expectedAssocs = @[@5];
        NSDictionary *expectedMeta = @{@"source": @"test"};
        id<TestStateOfMindAPI> mood = [moodClass stateOfMindWithDate:now kind:2 valence:0.75
                                                              labels:expectedLabels associations:expectedAssocs metadata:expectedMeta];
        assert(mood != nil && [(id)mood isKindOfClass:TestHKSample.class]);
        assert([mood kind] == 2);
        assert(fabs([mood valence] - 0.75) < 1e-9);
        assert([mood valenceClassification] == 7);
        assert([[mood labels] isEqualToArray:expectedLabels]);
        assert([[mood associations] isEqualToArray:expectedAssocs]);
        assert([[mood startDate] isEqualToDate:now]);
        assert([[mood metadata] isEqualToDictionary:expectedMeta]);
        assert([mood sampleType] == moodType);

        id<TestStateOfMindAPI> neutralMood = [moodClass stateOfMindWithDate:now kind:1 valence:0.0 labels:nil associations:nil];
        assert(neutralMood != nil);
        assert([neutralMood valenceClassification] == 4);
        assert([[neutralMood labels] count] == 0);
        assert(valenceClassificationForValence(-1.0) == 1 && valenceClassificationForValence(1.0) == 7);

        // HKStateOfMind samples are filtered out before real HealthKit sees them.
        store.saves = 0;
        store.savedObjects = nil;
        dispatch_semaphore_t savedOne = dispatch_semaphore_create(0);
        [store saveObject:mood withCompletion:^(BOOL success, NSError *error) {
            assert(success && !error);
            dispatch_semaphore_signal(savedOne);
        }];
        assert(store.saves == 0 && !dispatch_semaphore_wait(savedOne, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC)));

        NSArray *mixedSamples = @[real, mood];
        [store saveObjects:mixedSamples withCompletion:nil];
        assert(store.saves == 1 && [store.savedObjects isEqualToArray:@[real]]);

        puts("Health authorization tests passed");
    }
}

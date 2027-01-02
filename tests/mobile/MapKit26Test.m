#import <Foundation/Foundation.h>
#include <assert.h>

#define ENCORE_MAPKIT_HOST_TEST 1
#import "../../tweak/ios17/compat/MapKit26.m"

// Model the 17.0 native class identities, including an existing lookup.
@implementation MKMapItemIdentifier
@end
@implementation MKMapItemRequest {
    id _feature;
}
- (instancetype)initWithMapFeatureAnnotation:(id)annotation {
    if ((self = [super init])) _feature = annotation;
    return self;
}
- (id)mapFeatureAnnotation { return _feature; }
- (void)getMapItemWithCompletionHandler:(void (^)(MKMapItem * _Nullable, NSError * _Nullable))handler {
    handler((MKMapItem *)_feature, nil);
}
@end

// Minimal host stubs so MapKit26.m compiles and runs with only -framework Foundation.
@implementation CLLocation {
    CLLocationCoordinate2D _coord;
}
- (instancetype)initWithLatitude:(double)latitude longitude:(double)longitude {
    if ((self = [super init])) {
        _coord = CLLocationCoordinate2DMake(latitude, longitude);
    }
    return self;
}
- (CLLocationCoordinate2D)coordinate { return _coord; }
- (id)copyWithZone:(nullable NSZone *)zone {
    (void)zone;
    return [[CLLocation alloc] initWithLatitude:_coord.latitude longitude:_coord.longitude];
}
@end

@implementation CLRegion
@end

@implementation CLCircularRegion
- (instancetype)initWithCenter:(CLLocationCoordinate2D)center radius:(double)radius identifier:(NSString *)identifier {
    (void)center; (void)radius; (void)identifier;
    return [super init];
}
@end

@implementation CLPlacemark
@end

static NSInteger gCancelCalls = 0;

@implementation CLGeocoder {
    void (^_pendingCompletion)(NSArray<CLPlacemark *> * _Nullable, NSError * _Nullable);
}
- (void)cancelGeocode {
    gCancelCalls += 1;
    void (^handler)(NSArray<CLPlacemark *> * _Nullable, NSError * _Nullable) = _pendingCompletion;
    _pendingCompletion = nil;
    if (handler) {
        NSError *err = [NSError errorWithDomain:@"kCLErrorDomain" code:10 userInfo:nil];
        handler(nil, err);
    }
}
- (void)geocodeAddressString:(NSString *)addressString
                    inRegion:(nullable CLRegion *)region
             preferredLocale:(nullable NSLocale *)locale
           completionHandler:(void (^)(NSArray<CLPlacemark *> * _Nullable, NSError * _Nullable))completionHandler {
    (void)addressString; (void)region; (void)locale;
    _pendingCompletion = [completionHandler copy];
}
- (void)reverseGeocodeLocation:(CLLocation *)location
               preferredLocale:(nullable NSLocale *)locale
             completionHandler:(void (^)(NSArray<CLPlacemark *> * _Nullable, NSError * _Nullable))completionHandler {
    (void)location; (void)locale;
    _pendingCompletion = [completionHandler copy];
}
@end

@implementation UIViewController
@end

int main(void) {
    @autoreleasepool {
        // 1. MKAddress
        assert([[MKAddress alloc] initWithFullAddress:@"" shortAddress:nil] == nil);
        MKAddress *a1 = [[MKAddress alloc] initWithFullAddress:@"1 Apple Park Way, Cupertino, CA 95014"
                                                  shortAddress:@"1 Apple Park Way"];
        MKAddress *a2 = [[MKAddress alloc] initWithFullAddress:@"1 Apple Park Way, Cupertino, CA 95014"
                                                  shortAddress:@"1 Apple Park Way"];
        MKAddress *a3 = [[MKAddress alloc] initWithFullAddress:@"1 Apple Park Way, Cupertino, CA 95014"
                                                  shortAddress:nil];
        assert(a1 != nil);
        assert([a1.fullAddress isEqualToString:@"1 Apple Park Way, Cupertino, CA 95014"]);
        assert([a1.shortAddress isEqualToString:@"1 Apple Park Way"]);
        assert([a1 isEqual:a2]);
        assert(a1.hash == a2.hash);
        assert(![a1 isEqual:a3]);
        assert([[a1 copy] isEqual:a1]);

        // 2. MKAddressRepresentations
        MKAddressRepresentations *reps = [MKAddressRepresentations
            _encoreRepresentationsWithFullAddress:a1.fullAddress
                                           street:@"1 Apple Park Way"
                                             city:@"Cupertino"
                                            state:@"CA"
                                       postalCode:@"95014"
                                          country:@"United States"
                                      countryCode:@"US"];
        assert(reps != nil);
        assert([reps.cityName isEqualToString:@"Cupertino"]);
        assert([reps.regionName isEqualToString:@"United States"]);
        assert([[reps _encoreRegionCode] isEqualToString:@"US"]);
        assert([reps.cityWithContext isEqualToString:@"Cupertino, CA"]);
        assert([[reps cityWithContextUsingStyle:MKAddressRepresentationsContextStyleShort]
                isEqualToString:@"Cupertino, CA"]);
        assert([[reps cityWithContextUsingStyle:MKAddressRepresentationsContextStyleFull]
                isEqualToString:@"Cupertino, CA, United States"]);
        assert([[reps fullAddressIncludingRegion:YES singleLine:YES]
                isEqualToString:@"1 Apple Park Way, Cupertino, CA 95014, United States"]);
        assert([[reps fullAddressIncludingRegion:NO singleLine:YES]
                isEqualToString:@"1 Apple Park Way, Cupertino, CA 95014"]);
        assert([[reps fullAddressIncludingRegion:YES singleLine:NO]
                isEqualToString:@"1 Apple Park Way\nCupertino, CA 95014\nUnited States"]);
        assert([[reps fullAddressIncludingRegion:NO singleLine:NO]
                isEqualToString:@"1 Apple Park Way\nCupertino, CA 95014"]);

        // 3. MKMapItemIdentifier equality, hash, copy, and NSSecureCoding
        assert([[MKMapItemIdentifier alloc] initWithIdentifierString:@""] == nil);
        MKMapItemIdentifier *id1 = [[MKMapItemIdentifier alloc] initWithIdentifierString:@"I63802885C8189B2B"];
        MKMapItemIdentifier *id2 = [[MKMapItemIdentifier alloc] initWithIdentifierString:@"I63802885C8189B2B"];
        MKMapItemIdentifier *id3 = [[MKMapItemIdentifier alloc] initWithIdentifierString:@"I0000000000000000"];
        assert(id1 != nil && [id1.identifierString isEqualToString:@"I63802885C8189B2B"]);
        assert([id1 isEqual:id2] && id1.hash == id2.hash);
        assert(![id1 isEqual:id3]);
        assert([[id1 copy] isEqual:id1]);

        NSError *archiveError = nil;
        NSData *encoded = [NSKeyedArchiver archivedDataWithRootObject:id1
                                                requiringSecureCoding:YES
                                                                error:&archiveError];
        assert(encoded != nil && archiveError == nil);
        MKMapItemIdentifier *decoded = [NSKeyedUnarchiver unarchivedObjectOfClass:[MKMapItemIdentifier class]
                                                                         fromData:encoded
                                                                            error:&archiveError];
        assert(decoded != nil && archiveError == nil);
        assert([decoded isEqual:id1]);

        // 4. MKGeocodingRequest cancellation state machine (pre-cancelled and in-flight)
        assert([[MKGeocodingRequest alloc] initWithAddressString:@""] == nil);
        MKGeocodingRequest *req1 = [[MKGeocodingRequest alloc] initWithAddressString:@"Apple Park"];
        assert(req1 != nil && !req1.isCancelled && !req1.isLoading);
        assert([req1.addressString isEqualToString:@"Apple Park"]);
        req1.preferredLocale = [NSLocale localeWithLocaleIdentifier:@"en_US"];
        [req1 cancel];
        assert(req1.isCancelled && !req1.isLoading);
        __block BOOL called1 = NO;
        __block NSError *err1 = nil;
        [req1 getMapItemsWithCompletionHandler:^(NSArray<MKMapItem *> * _Nullable items, NSError * _Nullable error) {
            called1 = YES;
            assert(items == nil);
            err1 = error;
        }];
        assert(called1 && err1 != nil && [err1.domain isEqualToString:@"MKErrorDomain"]);
        assert(!req1.isLoading);

        // In-flight cancellation forwards to CLGeocoder and clears loading
        MKGeocodingRequest *req2 = [[MKGeocodingRequest alloc] initWithAddressString:@"Cupertino"];
        __block BOOL called2 = NO;
        __block NSError *err2 = nil;
        [req2 getMapItemsWithCompletionHandler:^(NSArray<MKMapItem *> * _Nullable items, NSError * _Nullable error) {
            called2 = YES;
            assert(items == nil);
            err2 = error;
        }];
        assert(req2.isLoading && !req2.isCancelled);
        [req2 cancel];
        assert(req2.isCancelled && !req2.isLoading);
        assert(gCancelCalls == 1 && called2 && err2 != nil && [err2.domain isEqualToString:@"MKErrorDomain"]);

        // 5. MKReverseGeocodingRequest cancellation state machine
        CLLocation *loc = [[CLLocation alloc] initWithLatitude:37.3349 longitude:-122.0090];
        MKReverseGeocodingRequest *rev = [[MKReverseGeocodingRequest alloc] initWithLocation:loc];
        assert(rev != nil && !rev.isCancelled && !rev.isLoading);
        assert(rev.location.coordinate.latitude == 37.3349);
        [rev cancel];
        __block BOOL revCalled = NO;
        [rev getMapItemsWithCompletionHandler:^(NSArray<MKMapItem *> * _Nullable items, NSError * _Nullable error) {
            revCalled = YES;
            assert(items == nil && error != nil && [error.domain isEqualToString:@"MKErrorDomain"]);
        }];
        assert(revCalled && rev.isCancelled && !rev.isLoading);

        // Native feature requests must survive installation, including reinstallation.
        IMP native = class_getMethodImplementation(MKMapItemRequest.class, @selector(getMapItemWithCompletionHandler:));
        EncoreInstallMapRequests17(MKMapItemIdentifier.class, MKMapItemRequest.class);
        assert(class_getMethodImplementation(MKMapItemRequest.class, @selector(getMapItemWithCompletionHandler:)) == native);
        id feature = [NSObject new];
        MKMapItemRequest *nativeReq = [[MKMapItemRequest alloc] initWithMapFeatureAnnotation:feature];
        assert(nativeReq.mapItemIdentifier == nil && nativeReq.mapFeatureAnnotation == feature);
        __block BOOL gotNative = NO;
        [nativeReq getMapItemWithCompletionHandler:^(MKMapItem *item, NSError *error) {
            gotNative = item == feature && !error;
        }];
        assert(gotNative);

        // 6. Missing identifier lookup must report an error only on the fallback.
        MKMapItemRequest *itemReq = [[MKMapItemRequest alloc] initWithMapItemIdentifier:id1];
        assert([itemReq.mapItemIdentifier isEqual:id1] && !itemReq.isCancelled && !itemReq.isLoading);
        __block BOOL itemReqCalled = NO;
        [itemReq getMapItemWithCompletionHandler:^(MKMapItem * _Nullable item, NSError * _Nullable error) {
            itemReqCalled = YES;
            assert(item == nil && error != nil && [error.domain isEqualToString:@"MKErrorDomain"] && error.code == 4);
        }];
        assert(itemReqCalled && !itemReq.isLoading);

        puts("Verified MKAddress, MKAddressRepresentations, MKMapItemIdentifier, and MKGeocodingRequest state machine");
    }
    return 0;
}

// MapKit 18.0 and 26.0 compatibility classes and MKMapItem runtime additions on iOS 17.0.
// Do NOT #import <MapKit/MapKit.h>: Xcode 26 SDK headers declare these classes directly.
#import <Foundation/Foundation.h>
#import <math.h>
#import <objc/message.h>
#import <objc/runtime.h>

#if !defined(ENCORE_MAPKIT_HOST_TEST)
#import <CoreLocation/CoreLocation.h>
#import <UIKit/UIKit.h>
#else
typedef struct {
    double latitude;
    double longitude;
} CLLocationCoordinate2D;

static inline CLLocationCoordinate2D CLLocationCoordinate2DMake(double latitude, double longitude) {
    CLLocationCoordinate2D c = { latitude, longitude };
    return c;
}

static inline BOOL CLLocationCoordinate2DIsValid(CLLocationCoordinate2D coord) {
    return isfinite(coord.latitude) && isfinite(coord.longitude) &&
           coord.latitude >= -90.0 && coord.latitude <= 90.0 &&
           coord.longitude >= -180.0 && coord.longitude <= 180.0;
}

NS_ASSUME_NONNULL_BEGIN
@interface CLLocation : NSObject <NSCopying>
@property (nonatomic, readonly) CLLocationCoordinate2D coordinate;
- (instancetype)initWithLatitude:(double)latitude longitude:(double)longitude;
@end

@interface CLRegion : NSObject
@end

@interface CLCircularRegion : CLRegion
- (instancetype)initWithCenter:(CLLocationCoordinate2D)center radius:(double)radius identifier:(NSString *)identifier;
@end

@interface CLPlacemark : NSObject
@property (nonatomic, readonly, copy, nullable) NSString *name;
@property (nonatomic, readonly, copy, nullable) NSString *subThoroughfare;
@property (nonatomic, readonly, copy, nullable) NSString *thoroughfare;
@property (nonatomic, readonly, copy, nullable) NSString *locality;
@property (nonatomic, readonly, copy, nullable) NSString *administrativeArea;
@property (nonatomic, readonly, copy, nullable) NSString *postalCode;
@property (nonatomic, readonly, copy, nullable) NSString *country;
@property (nonatomic, readonly, copy, nullable) NSString *ISOcountryCode;
@property (nonatomic, readonly, copy, nullable) CLLocation *location;
@end

@interface CLGeocoder : NSObject
- (void)cancelGeocode;
- (void)geocodeAddressString:(NSString *)addressString
                    inRegion:(nullable CLRegion *)region
             preferredLocale:(nullable NSLocale *)locale
           completionHandler:(void (^)(NSArray<CLPlacemark *> * _Nullable placemarks, NSError * _Nullable error))completionHandler;
- (void)reverseGeocodeLocation:(CLLocation *)location
               preferredLocale:(nullable NSLocale *)locale
             completionHandler:(void (^)(NSArray<CLPlacemark *> * _Nullable placemarks, NSError * _Nullable error))completionHandler;
@end

@interface UIViewController : NSObject
@end
NS_ASSUME_NONNULL_END
#endif

NS_ASSUME_NONNULL_BEGIN

typedef struct {
    double latitudeDelta;
    double longitudeDelta;
} MKCoordinateSpan;

typedef struct {
    CLLocationCoordinate2D center;
    MKCoordinateSpan span;
} MKCoordinateRegion;

typedef NS_ENUM(NSInteger, MKAddressRepresentationsContextStyle) {
    MKAddressRepresentationsContextStyleAutomatic = 0,
    MKAddressRepresentationsContextStyleShort = 1,
    MKAddressRepresentationsContextStyleFull = 2,
};

@class MKMapItem;
@class MKPlacemark;
@class MKMapItemDetailViewController;

static NSString *const EncoreMKErrorDomain = @"MKErrorDomain";
static const NSInteger EncoreMKErrorUnknown = 1;
static const NSInteger EncoreMKErrorPlacemarkNotFound = 4;

// MARK: - MKAddress

@interface MKAddress : NSObject <NSCopying>
@property (nonatomic, readonly, copy) NSString *fullAddress;
@property (nonatomic, readonly, copy, nullable) NSString *shortAddress;
- (nullable instancetype)initWithFullAddress:(NSString *)fullAddress
                                shortAddress:(nullable NSString *)shortAddress;
@end

@implementation MKAddress

- (nullable instancetype)initWithFullAddress:(NSString *)fullAddress
                                shortAddress:(nullable NSString *)shortAddress {
    if (!fullAddress || fullAddress.length == 0) return nil;
    if ((self = [super init])) {
        _fullAddress = [fullAddress copy];
        _shortAddress = shortAddress.length > 0 ? [shortAddress copy] : nil;
    }
    return self;
}

- (id)copyWithZone:(nullable NSZone *)zone {
    (void)zone;
    return self;
}

- (BOOL)isEqual:(nullable id)object {
    if (self == object) return YES;
    if (![object isKindOfClass:[MKAddress class]]) return NO;
    MKAddress *other = (MKAddress *)object;
    if (![_fullAddress isEqualToString:other->_fullAddress]) return NO;
    if (_shortAddress == other->_shortAddress) return YES;
    return _shortAddress != nil && [other->_shortAddress isEqualToString:_shortAddress];
}

- (NSUInteger)hash {
    return _fullAddress.hash ^ (_shortAddress.hash * 31u);
}

- (NSString *)description {
    return [NSString stringWithFormat:@"<MKAddress: full=\"%@\", short=\"%@\">",
            _fullAddress, _shortAddress ?: @""];
}

@end

// MARK: - MKAddressRepresentations

@interface MKAddressRepresentations : NSObject <NSCopying>
@property (nonatomic, readonly, copy, nullable) NSString *cityName;
@property (nonatomic, readonly, copy, nullable) NSString *regionName;
@property (nonatomic, readonly, copy, nullable) NSString *cityWithContext;
- (nullable NSString *)cityWithContextUsingStyle:(MKAddressRepresentationsContextStyle)style;
- (nullable NSString *)fullAddressIncludingRegion:(BOOL)includingRegion singleLine:(BOOL)singleLine;
- (nullable NSString *)_encoreRegionCode;
+ (nullable instancetype)_encoreRepresentationsWithFullAddress:(nullable NSString *)fullAddress
                                                        street:(nullable NSString *)street
                                                          city:(nullable NSString *)city
                                                         state:(nullable NSString *)state
                                                    postalCode:(nullable NSString *)postalCode
                                                       country:(nullable NSString *)country
                                                   countryCode:(nullable NSString *)countryCode;
+ (nullable instancetype)_encoreRepresentationsFromPlacemark:(nullable id)placemark
                                                     address:(nullable MKAddress *)address;
@end

static NSString * _Nullable EncoreSafeStringProperty(id _Nullable obj, const char *selName) {
    if (!obj) return nil;
    SEL sel = sel_registerName(selName);
    if (![obj respondsToSelector:sel]) return nil;
    id val = ((id (*)(id, SEL))objc_msgSend)(obj, sel);
    if ([val isKindOfClass:[NSString class]] && ((NSString *)val).length > 0) {
        return (NSString *)val;
    }
    return nil;
}

@implementation MKAddressRepresentations {
    NSString * _Nullable _street;
    NSString * _Nullable _cityName;
    NSString * _Nullable _state;
    NSString * _Nullable _postalCode;
    NSString * _Nullable _regionName;
    NSString * _Nullable _regionCode;
    NSString * _Nullable _fallbackFullAddress;
}

+ (nullable instancetype)_encoreRepresentationsWithFullAddress:(nullable NSString *)fullAddress
                                                        street:(nullable NSString *)street
                                                          city:(nullable NSString *)city
                                                         state:(nullable NSString *)state
                                                    postalCode:(nullable NSString *)postalCode
                                                       country:(nullable NSString *)country
                                                   countryCode:(nullable NSString *)countryCode {
    if (!fullAddress.length && !street.length && !city.length && !state.length &&
        !postalCode.length && !country.length && !countryCode.length) {
        return nil;
    }
    MKAddressRepresentations *rep = [[MKAddressRepresentations alloc] init];
    rep->_fallbackFullAddress = fullAddress.length ? [fullAddress copy] : nil;
    rep->_street = street.length ? [street copy] : nil;
    rep->_cityName = city.length ? [city copy] : nil;
    rep->_state = state.length ? [state copy] : nil;
    rep->_postalCode = postalCode.length ? [postalCode copy] : nil;
    rep->_regionName = country.length ? [country copy] : nil;
    rep->_regionCode = countryCode.length ? [countryCode copy] : nil;
    return rep;
}

+ (nullable instancetype)_encoreRepresentationsFromPlacemark:(nullable id)placemark
                                                     address:(nullable MKAddress *)address {
    NSString *sub = EncoreSafeStringProperty(placemark, "subThoroughfare");
    NSString *thoroughfare = EncoreSafeStringProperty(placemark, "thoroughfare");
    NSString *street = nil;
    if (sub && thoroughfare) {
        street = [NSString stringWithFormat:@"%@ %@", sub, thoroughfare];
    } else {
        street = thoroughfare ?: sub;
    }
    NSString *city = EncoreSafeStringProperty(placemark, "locality");
    NSString *state = EncoreSafeStringProperty(placemark, "administrativeArea");
    NSString *postal = EncoreSafeStringProperty(placemark, "postalCode");
    NSString *country = EncoreSafeStringProperty(placemark, "country");
    NSString *code = EncoreSafeStringProperty(placemark, "ISOcountryCode");
    return [self _encoreRepresentationsWithFullAddress:address.fullAddress
                                                street:street
                                                  city:city
                                                 state:state
                                            postalCode:postal
                                               country:country
                                           countryCode:code];
}

- (nullable NSString *)cityName { return _cityName; }
- (nullable NSString *)regionName { return _regionName; }
- (nullable NSString *)_encoreRegionCode { return _regionCode; }

- (nullable NSString *)cityWithContext {
    return [self cityWithContextUsingStyle:MKAddressRepresentationsContextStyleAutomatic];
}

- (nullable NSString *)cityWithContextUsingStyle:(MKAddressRepresentationsContextStyle)style {
    if (!_cityName.length) {
        return _state ?: _regionName;
    }
    NSMutableArray<NSString *> *parts = [NSMutableArray arrayWithObject:_cityName];
    if (_state.length && ![_state isEqualToString:_cityName]) {
        [parts addObject:_state];
    }
    if (style == MKAddressRepresentationsContextStyleFull) {
        if (_regionName.length && ![parts containsObject:_regionName]) {
            [parts addObject:_regionName];
        }
    } else if (parts.count == 1 && _regionName.length && ![_regionName isEqualToString:_cityName]) {
        [parts addObject:_regionName];
    }
    return [parts componentsJoinedByString:@", "];
}

- (nullable NSString *)fullAddressIncludingRegion:(BOOL)includingRegion singleLine:(BOOL)singleLine {
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    if (_street.length) [lines addObject:_street];

    NSMutableArray<NSString *> *cityLine = [NSMutableArray array];
    if (_cityName.length) [cityLine addObject:_cityName];
    if (_state.length && _postalCode.length) {
        [cityLine addObject:[NSString stringWithFormat:@"%@ %@", _state, _postalCode]];
    } else if (_state.length) {
        [cityLine addObject:_state];
    } else if (_postalCode.length) {
        [cityLine addObject:_postalCode];
    }
    if (cityLine.count > 0) {
        [lines addObject:[cityLine componentsJoinedByString:@", "]];
    }

    if (includingRegion && _regionName.length) {
        [lines addObject:_regionName];
    }

    if (lines.count > 0) {
        return [lines componentsJoinedByString:(singleLine ? @", " : @"\n")];
    }
    if (_fallbackFullAddress.length) {
        if (singleLine) {
            return [_fallbackFullAddress stringByReplacingOccurrencesOfString:@"\n" withString:@", "];
        }
        return _fallbackFullAddress;
    }
    return nil;
}

- (id)copyWithZone:(nullable NSZone *)zone {
    (void)zone;
    return self;
}

@end

// MARK: - MKMapItemIdentifier

// iOS 17.0 already exports both MapKit classes. Keep the system classes
// and their existing feature-annotation lookup. Only supply constructors
// that the running OS lacks. Private subclasses own fallback storage so we
// never read a system instance using the layout of a compatibility object.
@interface MKMapItemIdentifier : NSObject
@end
@interface MKMapItemIdentifier (EncoreIdentifierAPI) <NSCopying, NSSecureCoding>
@property (nonatomic, readonly) NSString *identifierString;
- (nullable instancetype)initWithIdentifierString:(NSString *)string;
@end

@interface EncoreMapIdentifier17 : MKMapItemIdentifier <NSCopying, NSSecureCoding>
@end
@implementation EncoreMapIdentifier17 {
    NSString *_identifierString;
}
- (NSString *)identifierString { return _identifierString; }

+ (BOOL)supportsSecureCoding { return YES; }

- (nullable instancetype)initWithIdentifierString:(NSString *)string {
    if (!string || string.length == 0) return nil;
    if ((self = [super init])) {
        _identifierString = [string copy];
    }
    return self;
}

- (nullable instancetype)initWithCoder:(NSCoder *)coder {
    NSString *identifier = [coder decodeObjectOfClass:[NSString class] forKey:@"identifierString"];
    return [self initWithIdentifierString:identifier ?: @""];
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [coder encodeObject:_identifierString forKey:@"identifierString"];
}

- (id)copyWithZone:(nullable NSZone *)zone {
    (void)zone;
    return self;
}

- (BOOL)isEqual:(nullable id)object {
    if (self == object) return YES;
    if (![object isKindOfClass:[EncoreMapIdentifier17 class]]) return NO;
    MKMapItemIdentifier *other = (MKMapItemIdentifier *)object;
    return [_identifierString isEqualToString:other.identifierString];
}

- (NSUInteger)hash {
    return _identifierString.hash;
}

- (NSString *)description {
    return [NSString stringWithFormat:@"<MKMapItemIdentifier: %@>", _identifierString];
}

@end

// MARK: - Associated storage for MKMapItem iOS 18 & 26 properties

static char kEncoreMapItemLocationKey;
static char kEncoreMapItemAddressKey;
static char kEncoreMapItemAddressRepsKey;
static char kEncoreMapItemIdentifierKey;
static char kEncoreMapItemAlternateIDsKey;

static MKAddress * _Nullable EncoreAddressFromPlacemark(id _Nullable placemark) {
    MKAddressRepresentations *reps = [MKAddressRepresentations _encoreRepresentationsFromPlacemark:placemark address:nil];
    if (!reps) return nil;
    NSString *full = [reps fullAddressIncludingRegion:YES singleLine:YES];
    if (!full.length) return nil;
    NSString *shortAddr = [reps fullAddressIncludingRegion:NO singleLine:YES];
    return [[MKAddress alloc] initWithFullAddress:full shortAddress:shortAddr];
}

// Typed init messages preserve ARC's consumed receiver and retained result.
@protocol EncoreMapInitializers17
- (instancetype)initWithCoordinate:(CLLocationCoordinate2D)coordinate;
- (instancetype)initWithPlacemark:(id)placemark;
@end

static MKMapItem * _Nullable EncoreMapItemFromCLPlacemark(CLPlacemark *placemark) {
    Class mkPlacemarkClass = NSClassFromString(@"MKPlacemark");
    Class mkMapItemClass = NSClassFromString(@"MKMapItem");
    if (!mkPlacemarkClass || !mkMapItemClass || !placemark) return nil;

    id mkPlacemark = [(id<EncoreMapInitializers17>)[mkPlacemarkClass alloc] initWithPlacemark:placemark];
    if (!mkPlacemark) return nil;

    MKMapItem *item = (MKMapItem *)[(id<EncoreMapInitializers17>)[mkMapItemClass alloc] initWithPlacemark:mkPlacemark];
    if (!item) return nil;

    if (placemark.location) {
        objc_setAssociatedObject(item, &kEncoreMapItemLocationKey, placemark.location, OBJC_ASSOCIATION_COPY_NONATOMIC);
    }
    MKAddress *address = EncoreAddressFromPlacemark(placemark);
    if (address) {
        objc_setAssociatedObject(item, &kEncoreMapItemAddressKey, address, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    MKAddressRepresentations *reps = [MKAddressRepresentations _encoreRepresentationsFromPlacemark:placemark address:address];
    if (reps) {
        objc_setAssociatedObject(item, &kEncoreMapItemAddressRepsKey, reps, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return item;
}

// MARK: - MKGeocodingRequest (backed by native CLGeocoder)

@interface MKGeocodingRequest : NSObject
@property (nonatomic, readonly, getter=isCancelled) BOOL cancelled;
@property (nonatomic, readonly, getter=isLoading) BOOL loading;
@property (nonatomic, readonly, copy) NSString *addressString;
@property (nonatomic, assign) MKCoordinateRegion region;
@property (nonatomic, strong, nullable) NSLocale *preferredLocale;
- (nullable instancetype)initWithAddressString:(NSString *)addressString;
- (void)cancel;
- (void)getMapItemsWithCompletionHandler:(void (^)(NSArray<MKMapItem *> * _Nullable mapItems, NSError * _Nullable error))completionHandler;
@end

@implementation MKGeocodingRequest {
    BOOL _cancelled;
    BOOL _loading;
    CLGeocoder * _Nullable _geocoder;
}

- (nullable instancetype)initWithAddressString:(NSString *)addressString {
    if (!addressString || addressString.length == 0) return nil;
    if ((self = [super init])) {
        _addressString = [addressString copy];
        _region.center = CLLocationCoordinate2DMake(NAN, NAN);
        _region.span.latitudeDelta = 0.0;
        _region.span.longitudeDelta = 0.0;
    }
    return self;
}

- (BOOL)isCancelled {
    @synchronized(self) { return _cancelled; }
}

- (BOOL)isLoading {
    @synchronized(self) { return _loading; }
}

- (void)cancel {
    CLGeocoder *active = nil;
    @synchronized(self) {
        _cancelled = YES;
        _loading = NO;
        active = _geocoder;
        _geocoder = nil;
    }
    [active cancelGeocode];
}

- (void)getMapItemsWithCompletionHandler:(void (^)(NSArray<MKMapItem *> * _Nullable mapItems, NSError * _Nullable error))completionHandler {
    BOOL alreadyCancelled = NO;
    CLGeocoder *geocoder = nil;
    MKCoordinateRegion requestedRegion = { CLLocationCoordinate2DMake(NAN, NAN), { 0.0, 0.0 } };
    NSLocale *locale = nil;
    @synchronized(self) {
        if (_cancelled) {
            alreadyCancelled = YES;
        } else {
            _loading = YES;
            Class geocoderClass = NSClassFromString(@"CLGeocoder");
            geocoder = geocoderClass ? [[geocoderClass alloc] init] : nil;
            _geocoder = geocoder;
            requestedRegion = _region;
            locale = _preferredLocale;
        }
    }
    if (alreadyCancelled) {
        NSError *err = [NSError errorWithDomain:EncoreMKErrorDomain code:EncoreMKErrorUnknown
                                       userInfo:@{NSLocalizedDescriptionKey: @"Geocoding request was cancelled"}];
        completionHandler(nil, err);
        return;
    }
    if (!geocoder) {
        @synchronized(self) { _loading = NO; }
        NSError *err = [NSError errorWithDomain:EncoreMKErrorDomain code:EncoreMKErrorPlacemarkNotFound
                                       userInfo:@{NSLocalizedDescriptionKey: @"Geocoder is unavailable"}];
        completionHandler(nil, err);
        return;
    }

    CLRegion *clRegion = nil;
    if (CLLocationCoordinate2DIsValid(requestedRegion.center) &&
        requestedRegion.span.latitudeDelta > 0.0 && requestedRegion.span.longitudeDelta > 0.0) {
        Class circularClass = NSClassFromString(@"CLCircularRegion");
        if (circularClass) {
            double latMeters = requestedRegion.span.latitudeDelta * 111000.0;
            double lonMeters = requestedRegion.span.longitudeDelta * 111000.0 *
                               fabs(cos(requestedRegion.center.latitude * M_PI / 180.0));
            double radius = fmax(fmax(latMeters, lonMeters) * 0.5, 100.0);
            clRegion = [[circularClass alloc] initWithCenter:requestedRegion.center
                                                      radius:radius
                                                  identifier:@"EncoreMKGeocodingRegion"];
        }
    }

    [geocoder geocodeAddressString:_addressString
                          inRegion:clRegion
                   preferredLocale:locale
                 completionHandler:^(NSArray<CLPlacemark *> * _Nullable placemarks, NSError * _Nullable error) {
        BOOL wasCancelled = NO;
        @synchronized(self) {
            wasCancelled = self->_cancelled;
            self->_loading = NO;
            if (self->_geocoder == geocoder) self->_geocoder = nil;
        }
        if (wasCancelled) {
            NSError *cancelErr = [NSError errorWithDomain:EncoreMKErrorDomain code:EncoreMKErrorUnknown
                                                 userInfo:@{NSLocalizedDescriptionKey: @"Geocoding request was cancelled"}];
            completionHandler(nil, cancelErr);
            return;
        }
        if (error) {
            completionHandler(nil, error);
            return;
        }
        NSMutableArray<MKMapItem *> *items = [NSMutableArray arrayWithCapacity:placemarks.count];
        for (CLPlacemark *pm in placemarks) {
            MKMapItem *item = EncoreMapItemFromCLPlacemark(pm);
            if (item) [items addObject:item];
        }
        completionHandler(items, nil);
    }];
}

@end

// MARK: - MKReverseGeocodingRequest (backed by native CLGeocoder)

@interface MKReverseGeocodingRequest : NSObject
@property (nonatomic, readonly, getter=isCancelled) BOOL cancelled;
@property (nonatomic, readonly, getter=isLoading) BOOL loading;
@property (nonatomic, readonly, copy) CLLocation *location;
@property (nonatomic, strong, nullable) NSLocale *preferredLocale;
- (nullable instancetype)initWithLocation:(CLLocation *)location;
- (void)cancel;
- (void)getMapItemsWithCompletionHandler:(void (^)(NSArray<MKMapItem *> * _Nullable mapItems, NSError * _Nullable error))completionHandler;
@end

@implementation MKReverseGeocodingRequest {
    BOOL _cancelled;
    BOOL _loading;
    CLGeocoder * _Nullable _geocoder;
}

- (nullable instancetype)initWithLocation:(CLLocation *)location {
    if (!location) return nil;
    if ((self = [super init])) {
        _location = [location copy];
    }
    return self;
}

- (BOOL)isCancelled {
    @synchronized(self) { return _cancelled; }
}

- (BOOL)isLoading {
    @synchronized(self) { return _loading; }
}

- (void)cancel {
    CLGeocoder *active = nil;
    @synchronized(self) {
        _cancelled = YES;
        _loading = NO;
        active = _geocoder;
        _geocoder = nil;
    }
    [active cancelGeocode];
}

- (void)getMapItemsWithCompletionHandler:(void (^)(NSArray<MKMapItem *> * _Nullable mapItems, NSError * _Nullable error))completionHandler {
    BOOL alreadyCancelled = NO;
    CLGeocoder *geocoder = nil;
    NSLocale *locale = nil;
    @synchronized(self) {
        if (_cancelled) {
            alreadyCancelled = YES;
        } else {
            _loading = YES;
            Class geocoderClass = NSClassFromString(@"CLGeocoder");
            geocoder = geocoderClass ? [[geocoderClass alloc] init] : nil;
            _geocoder = geocoder;
            locale = _preferredLocale;
        }
    }
    if (alreadyCancelled) {
        NSError *err = [NSError errorWithDomain:EncoreMKErrorDomain code:EncoreMKErrorUnknown
                                       userInfo:@{NSLocalizedDescriptionKey: @"Reverse geocoding request was cancelled"}];
        completionHandler(nil, err);
        return;
    }
    if (!geocoder) {
        @synchronized(self) { _loading = NO; }
        NSError *err = [NSError errorWithDomain:EncoreMKErrorDomain code:EncoreMKErrorPlacemarkNotFound
                                       userInfo:@{NSLocalizedDescriptionKey: @"Geocoder is unavailable"}];
        completionHandler(nil, err);
        return;
    }

    [geocoder reverseGeocodeLocation:_location
                     preferredLocale:locale
                   completionHandler:^(NSArray<CLPlacemark *> * _Nullable placemarks, NSError * _Nullable error) {
        BOOL wasCancelled = NO;
        @synchronized(self) {
            wasCancelled = self->_cancelled;
            self->_loading = NO;
            if (self->_geocoder == geocoder) self->_geocoder = nil;
        }
        if (wasCancelled) {
            NSError *cancelErr = [NSError errorWithDomain:EncoreMKErrorDomain code:EncoreMKErrorUnknown
                                                 userInfo:@{NSLocalizedDescriptionKey: @"Reverse geocoding request was cancelled"}];
            completionHandler(nil, cancelErr);
            return;
        }
        if (error) {
            completionHandler(nil, error);
            return;
        }
        NSMutableArray<MKMapItem *> *items = [NSMutableArray arrayWithCapacity:placemarks.count];
        for (CLPlacemark *pm in placemarks) {
            MKMapItem *item = EncoreMapItemFromCLPlacemark(pm);
            if (item) [items addObject:item];
        }
        completionHandler(items, nil);
    }];
}

@end

// MARK: - MKMapItemRequest (iOS 18.0)

@interface MKMapItemRequest : NSObject
@end
@interface MKMapItemRequest (EncoreRequestAPI)
@property (nonatomic, readonly, getter=isCancelled) BOOL cancelled;
@property (nonatomic, readonly, getter=isLoading) BOOL loading;
@property (nonatomic, readonly, nullable) MKMapItemIdentifier *mapItemIdentifier;
@property (nonatomic, readonly, nullable) id mapFeatureAnnotation;
- (instancetype)initWithMapItemIdentifier:(MKMapItemIdentifier *)identifier;
- (instancetype)initWithMapFeatureAnnotation:(id)mapFeatureAnnotation;
- (void)cancel;
- (void)getMapItemWithCompletionHandler:(void (^)(MKMapItem * _Nullable mapItem, NSError * _Nullable error))completionHandler;
@end

@interface EncoreMapIdentifierRequest17 : MKMapItemRequest
@end
@implementation EncoreMapIdentifierRequest17 {
    MKMapItemIdentifier *_mapItemIdentifier;
    BOOL _cancelled;
    BOOL _loading;
}

- (instancetype)initWithMapItemIdentifier:(MKMapItemIdentifier *)identifier {
    if ((self = [super init])) {
        _mapItemIdentifier = [identifier copy];
    }
    return self;
}

- (nullable MKMapItemIdentifier *)mapItemIdentifier { return _mapItemIdentifier; }
- (nullable id)mapFeatureAnnotation { return nil; }

- (BOOL)isCancelled {
    @synchronized(self) { return _cancelled; }
}

- (BOOL)isLoading {
    @synchronized(self) { return _loading; }
}

- (void)cancel {
    @synchronized(self) {
        _cancelled = YES;
        _loading = NO;
    }
}

- (void)getMapItemWithCompletionHandler:(void (^)(MKMapItem * _Nullable mapItem, NSError * _Nullable error))completionHandler {
    BOOL wasCancelled = NO;
    @synchronized(self) {
        wasCancelled = _cancelled;
        _loading = NO;
    }
    NSInteger code = wasCancelled ? EncoreMKErrorUnknown : EncoreMKErrorPlacemarkNotFound;
    NSString *desc = wasCancelled
        ? @"Map item request was cancelled"
        : @"Map item lookup by identifier is not available on iOS 17";
    NSError *err = [NSError errorWithDomain:EncoreMKErrorDomain code:code
                                   userInfo:@{NSLocalizedDescriptionKey: desc}];
    completionHandler(nil, err);
}

@end

// These are init-family implementations. Consume the original allocation
// and transfer the replacement to the caller with the same ARC convention.
__attribute__((ns_returns_retained))
static id _Nullable EncoreInitMapIdentifier17(__attribute__((ns_consumed)) id original, SEL cmd, NSString *text) {
    return [[EncoreMapIdentifier17 alloc] initWithIdentifierString:text];
}
__attribute__((ns_returns_retained))
static id EncoreInitMapRequest17(__attribute__((ns_consumed)) id original, SEL cmd, MKMapItemIdentifier *identifier) {
    return [[EncoreMapIdentifierRequest17 alloc] initWithMapItemIdentifier:identifier];
}

// Pass through a typed feature identifier if MapKit provides one.
static id _Nullable EncoreFeatureIdentifier17(MKMapItemRequest *request, SEL cmd) {
    if (![request respondsToSelector:@selector(mapFeatureAnnotation)]) return nil;
    id feature = request.mapFeatureAnnotation;
    if (feature == request || ![feature respondsToSelector:cmd]) return nil;
    id identifier = ((id (*)(id, SEL))objc_msgSend)(feature, cmd);
    return [identifier isKindOfClass:MKMapItemIdentifier.class] ? identifier : nil;
}

static void EncoreAddMapMethod17(Class _Nullable cls, SEL selector, IMP method, const char *encoding) {
    if (cls && !class_getInstanceMethod(cls, selector)) class_addMethod(cls, selector, method, encoding);
}

static void EncoreInstallMapRequests17(Class _Nullable identifier, Class _Nullable request) {
    EncoreAddMapMethod17(identifier, @selector(initWithIdentifierString:), (IMP)EncoreInitMapIdentifier17, "@@:@");
    EncoreAddMapMethod17(request, @selector(initWithMapItemIdentifier:), (IMP)EncoreInitMapRequest17, "@@:@");
    EncoreAddMapMethod17(request, @selector(mapItemIdentifier), (IMP)EncoreFeatureIdentifier17, "@@:");
}

// MARK: - MKMapItemDetailViewController (iOS 18.0)

@protocol MKMapItemDetailViewControllerDelegate <NSObject>
@optional
- (void)mapItemDetailViewControllerDidFinish:(MKMapItemDetailViewController *)detailViewController;
@end

@interface MKMapItemDetailViewController : UIViewController
@property (nonatomic, strong, nullable) MKMapItem *mapItem;
@property (nonatomic, weak, nullable) id<MKMapItemDetailViewControllerDelegate> delegate;
- (instancetype)initWithMapItem:(nullable MKMapItem *)mapItem displaysMap:(BOOL)displaysMap;
- (instancetype)initWithMapItem:(nullable MKMapItem *)mapItem;
@end

@implementation MKMapItemDetailViewController {
    BOOL _displaysMap;
}

- (BOOL)_encoreDisplaysMap { return _displaysMap; }

- (instancetype)initWithMapItem:(nullable MKMapItem *)mapItem displaysMap:(BOOL)displaysMap {
#if !defined(ENCORE_MAPKIT_HOST_TEST)
    if ((self = [super initWithNibName:nil bundle:nil])) {
#else
    if ((self = [super init])) {
#endif
        _mapItem = mapItem;
        _displaysMap = displaysMap;
    }
    return self;
}

- (instancetype)initWithMapItem:(nullable MKMapItem *)mapItem {
    return [self initWithMapItem:mapItem displaysMap:YES];
}

#if !defined(ENCORE_MAPKIT_HOST_TEST)
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor systemBackgroundColor];

    NSString *titleText = EncoreSafeStringProperty(_mapItem, "name");
    MKAddress *address = nil;
    if (_mapItem && [(id)_mapItem respondsToSelector:sel_registerName("address")]) {
        id addrObj = ((id (*)(id, SEL))objc_msgSend)(_mapItem, sel_registerName("address"));
        if ([addrObj isKindOfClass:[MKAddress class]]) address = (MKAddress *)addrObj;
    }
    NSString *subtitleText = address.fullAddress;
    if (!subtitleText.length && _mapItem && [(id)_mapItem respondsToSelector:sel_registerName("placemark")]) {
        id placemark = ((id (*)(id, SEL))objc_msgSend)(_mapItem, sel_registerName("placemark"));
        subtitleText = EncoreSafeStringProperty(placemark, "title");
    }
    if (!titleText.length) {
        titleText = address.shortAddress ?: (subtitleText ?: @"Location");
    }

    UILabel *titleLabel = [[UILabel alloc] init];
    titleLabel.text = titleText;
    titleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleTitle2];
    titleLabel.numberOfLines = 0;

    UILabel *addressLabel = [[UILabel alloc] init];
    addressLabel.text = subtitleText ?: @"";
    addressLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    addressLabel.textColor = [UIColor secondaryLabelColor];
    addressLabel.numberOfLines = 0;
    addressLabel.hidden = (subtitleText.length == 0);

    UIButton *openButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [openButton setTitle:@"Open in Maps" forState:UIControlStateNormal];
    openButton.titleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    openButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
    [openButton addTarget:self action:@selector(encoreOpenInMaps) forControlEvents:UIControlEventTouchUpInside];
    openButton.hidden = (_mapItem == nil);

    UIButton *doneButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [doneButton setTitle:@"Done" forState:UIControlStateNormal];
    doneButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
    [doneButton addTarget:self action:@selector(encoreFinish) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[titleLabel, addressLabel, openButton, doneButton]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 12.0;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:stack];

    UILayoutGuide *guide = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:guide.topAnchor constant:20.0],
        [stack.leadingAnchor constraintEqualToAnchor:guide.leadingAnchor constant:20.0],
        [stack.trailingAnchor constraintEqualToAnchor:guide.trailingAnchor constant:-20.0],
    ]];
}

- (void)encoreOpenInMaps {
    if (_mapItem && [(id)_mapItem respondsToSelector:sel_registerName("openInMapsWithLaunchOptions:")]) {
        ((BOOL (*)(id, SEL, id _Nullable))objc_msgSend)(
            _mapItem, sel_registerName("openInMapsWithLaunchOptions:"), nil);
    }
}

- (void)encoreFinish {
    id<MKMapItemDetailViewControllerDelegate> delegate = self.delegate;
    if ([delegate respondsToSelector:@selector(mapItemDetailViewControllerDidFinish:)]) {
        [delegate mapItemDetailViewControllerDidFinish:self];
    } else if (self.presentingViewController) {
        [self dismissViewControllerAnimated:YES completion:nil];
    }
}
#endif

@end

// MARK: - Runtime MKMapItem iOS 18 & 26 selectors

__attribute__((ns_returns_retained))
static id _Nullable EncoreMapItemInitWithLocationAddress(__attribute__((ns_consumed)) id self, SEL _cmd, CLLocation *location, MKAddress * _Nullable address) {
    (void)_cmd;
    Class mkPlacemarkClass = NSClassFromString(@"MKPlacemark");
    id placemark = nil;
    if (mkPlacemarkClass && location) {
        CLLocationCoordinate2D coord = location.coordinate;
        placemark = [(id<EncoreMapInitializers17>)[mkPlacemarkClass alloc] initWithCoordinate:coord];
    }
    if (placemark) {
        self = [(id<EncoreMapInitializers17>)self initWithPlacemark:placemark];
    } else {
        self = [self init];
    }
    if (!self) return nil;
    if (location) {
        objc_setAssociatedObject(self, &kEncoreMapItemLocationKey, location, OBJC_ASSOCIATION_COPY_NONATOMIC);
    }
    if (address) {
        objc_setAssociatedObject(self, &kEncoreMapItemAddressKey, address, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        MKAddressRepresentations *reps = [MKAddressRepresentations _encoreRepresentationsFromPlacemark:placemark address:address];
        if (reps) {
            objc_setAssociatedObject(self, &kEncoreMapItemAddressRepsKey, reps, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
    return self;
}

static CLLocation *EncoreMapItemLocation(id self, SEL _cmd) {
    (void)_cmd;
    CLLocation *stored = objc_getAssociatedObject(self, &kEncoreMapItemLocationKey);
    if (stored) return stored;
    if ([self respondsToSelector:sel_registerName("placemark")]) {
        id placemark = ((id (*)(id, SEL))objc_msgSend)(self, sel_registerName("placemark"));
        if (placemark && [placemark respondsToSelector:sel_registerName("location")]) {
            CLLocation *pmLoc = ((id (*)(id, SEL))objc_msgSend)(placemark, sel_registerName("location"));
            if (pmLoc) return pmLoc;
        }
        if (placemark && [placemark respondsToSelector:sel_registerName("coordinate")]) {
            CLLocationCoordinate2D coord = ((CLLocationCoordinate2D (*)(id, SEL))objc_msgSend)(
                placemark, sel_registerName("coordinate"));
            Class locClass = NSClassFromString(@"CLLocation");
            if (locClass && CLLocationCoordinate2DIsValid(coord)) {
                return [[locClass alloc] initWithLatitude:coord.latitude longitude:coord.longitude];
            }
        }
    }
    Class locClass = NSClassFromString(@"CLLocation");
    return locClass ? [[locClass alloc] initWithLatitude:0.0 longitude:0.0] : (CLLocation * _Nonnull)[NSObject new];
}

static MKAddress * _Nullable EncoreMapItemAddress(id self, SEL _cmd) {
    (void)_cmd;
    MKAddress *stored = objc_getAssociatedObject(self, &kEncoreMapItemAddressKey);
    if (stored) return stored;
    if ([self respondsToSelector:sel_registerName("placemark")]) {
        id placemark = ((id (*)(id, SEL))objc_msgSend)(self, sel_registerName("placemark"));
        MKAddress *derived = EncoreAddressFromPlacemark(placemark);
        if (derived) return derived;
    }
    return nil;
}

static MKAddressRepresentations * _Nullable EncoreMapItemAddressReps(id self, SEL _cmd) {
    (void)_cmd;
    MKAddressRepresentations *stored = objc_getAssociatedObject(self, &kEncoreMapItemAddressRepsKey);
    if (stored) return stored;
    id placemark = nil;
    if ([self respondsToSelector:sel_registerName("placemark")]) {
        placemark = ((id (*)(id, SEL))objc_msgSend)(self, sel_registerName("placemark"));
    }
    MKAddress *address = EncoreMapItemAddress(self, _cmd);
    return [MKAddressRepresentations _encoreRepresentationsFromPlacemark:placemark address:address];
}

static MKMapItemIdentifier * _Nullable EncoreMapItemIdentifier(id self, SEL _cmd) {
    (void)_cmd;
    return objc_getAssociatedObject(self, &kEncoreMapItemIdentifierKey);
}

static NSSet<MKMapItemIdentifier *> *EncoreMapItemAlternateIdentifiers(id self, SEL _cmd) {
    (void)_cmd;
    NSSet<MKMapItemIdentifier *> *stored = objc_getAssociatedObject(self, &kEncoreMapItemAlternateIDsKey);
    return stored ?: [NSSet set];
}

NS_ASSUME_NONNULL_END

__attribute__((constructor)) static void EncoreInstallMapKit26Methods(void) {
    @autoreleasepool {
        EncoreInstallMapRequests17(NSClassFromString(@"MKMapItemIdentifier"), NSClassFromString(@"MKMapItemRequest"));
        Class mapItem = NSClassFromString(@"MKMapItem");
        if (!mapItem) return;
        // Preserve inherited methods as well as methods defined on MKMapItem.
        EncoreAddMapMethod17(mapItem, sel_registerName("initWithLocation:address:"), (IMP)EncoreMapItemInitWithLocationAddress, "@@:@@");
        EncoreAddMapMethod17(mapItem, sel_registerName("location"), (IMP)EncoreMapItemLocation, "@@:");
        EncoreAddMapMethod17(mapItem, sel_registerName("address"), (IMP)EncoreMapItemAddress, "@@:");
        EncoreAddMapMethod17(mapItem, sel_registerName("addressRepresentations"), (IMP)EncoreMapItemAddressReps, "@@:");
        EncoreAddMapMethod17(mapItem, sel_registerName("identifier"), (IMP)EncoreMapItemIdentifier, "@@:");
        EncoreAddMapMethod17(mapItem, sel_registerName("alternateIdentifiers"), (IMP)EncoreMapItemAlternateIdentifiers, "@@:");
    }
}

#import <Vision/Vision.h>
#import <dlfcn.h>
#import <math.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import "VisionBridge.h"

#if !TARGET_OS_OSX && ENCORE_SYSTEM < 17 && __IPHONE_OS_VERSION_MIN_REQUIRED < 170000
// iOS 17 symbology. iOS 16 has no MSI Plessey detector.
NSString *const VNBarcodeSymbologyMSIPlessey = @"VNBarcodeSymbologyMSIPlessey";
#endif

@implementation EncoreTextCandidate
@end
@implementation EncoreTextLine
@end
@implementation EncoreTextSettings
@end
@implementation EncoreBarcodeResult
@end
@implementation EncoreRectangleResult
@end
@implementation EncoreRectangleSettings
@end
@implementation EncoreFaceResult
@end
@implementation EncoreClassificationResult
@end
@implementation EncoreFeaturePrintResult
@end

// Looked up at run time so loading this library never needs Vision.
static Class EncoreVisionClass(NSString *name) {
    Class found = NSClassFromString(name);
    if (!found) {
        dlopen("/System/Library/Frameworks/Vision.framework/Vision", RTLD_NOW);
        found = NSClassFromString(name);
    }
    return found;
}

static NSError *EncoreVisionError(NSString *reason) {
    // VNErrorDomain / VNErrorUnsupportedRequest
    return [NSError errorWithDomain:@"com.apple.Vision" code:19
                           userInfo:@{NSLocalizedDescriptionKey: reason}];
}

static VNImageRequestHandler *EncoreMakeHandler(CGImageRef image,
                                                CVPixelBufferRef pixelBuffer,
                                                CIImage *ciImage,
                                                NSData *data,
                                                NSURL *url,
                                                uint32_t orientation,
                                                NSError **error) {
    Class handlerClass = EncoreVisionClass(@"VNImageRequestHandler");
    if (!handlerClass) {
        if (error) *error = EncoreVisionError(@"Vision image request handler is unavailable");
        return nil;
    }
    if (image) {
        return [[handlerClass alloc] initWithCGImage:image orientation:orientation options:@{}];
    }
    if (pixelBuffer) {
        return [[handlerClass alloc] initWithCVPixelBuffer:pixelBuffer orientation:orientation options:@{}];
    }
    if (ciImage) {
        return [[handlerClass alloc] initWithCIImage:ciImage orientation:orientation options:@{}];
    }
    if (data) {
        return [[handlerClass alloc] initWithData:data orientation:orientation options:@{}];
    }
    if (url) {
        return [[handlerClass alloc] initWithURL:url orientation:orientation options:@{}];
    }
    if (error) *error = EncoreVisionError(@"No image source was provided");
    return nil;
}

@implementation EncoreTextRecognizer

+ (NSArray<NSString *> *)supportedLanguagesFast:(BOOL)fast {
    VNRecognizeTextRequest *request = [[EncoreVisionClass(@"VNRecognizeTextRequest") alloc] init];
    if (!request) return @[];
    request.recognitionLevel = fast ? VNRequestTextRecognitionLevelFast : VNRequestTextRecognitionLevelAccurate;
    return [request supportedRecognitionLanguagesAndReturnError:NULL] ?: @[];
}

+ (NSArray<EncoreTextLine *> *)linesInImage:(CGImageRef)image
                                pixelBuffer:(CVPixelBufferRef)pixelBuffer
                                orientation:(uint32_t)orientation
                                   settings:(EncoreTextSettings *)settings
                                      error:(NSError **)error {
    return [self linesInImage:image pixelBuffer:pixelBuffer ciImage:nil data:nil url:nil
                  orientation:orientation settings:settings error:error];
}

+ (NSArray<EncoreTextLine *> *)linesInImage:(CGImageRef)image
                                pixelBuffer:(CVPixelBufferRef)pixelBuffer
                                    ciImage:(CIImage *)ciImage
                                       data:(NSData *)data
                                        url:(NSURL *)url
                                orientation:(uint32_t)orientation
                                   settings:(EncoreTextSettings *)settings
                                      error:(NSError **)error {
    VNRecognizeTextRequest *request = [[EncoreVisionClass(@"VNRecognizeTextRequest") alloc] init];
    if (!request) {
        if (error) *error = EncoreVisionError(@"Text recognition is unavailable");
        return nil;
    }
    VNImageRequestHandler *handler = EncoreMakeHandler(image, pixelBuffer, ciImage, data, url, orientation, error);
    if (!handler) return nil;

    request.recognitionLevel = settings.fast ? VNRequestTextRecognitionLevelFast
                                             : VNRequestTextRecognitionLevelAccurate;
    request.usesLanguageCorrection = settings.usesLanguageCorrection;
    request.automaticallyDetectsLanguage = settings.automaticallyDetectsLanguage;
    if (settings.minimumTextHeight > 0) request.minimumTextHeight = settings.minimumTextHeight;
    if (settings.languages.count) request.recognitionLanguages = settings.languages;
    if (settings.customWords.count) request.customWords = settings.customWords;
    request.regionOfInterest = settings.regionOfInterest;

    if (![handler performRequests:@[request] error:error]) return nil;

    NSMutableArray<EncoreTextLine *> *lines = [NSMutableArray array];
    for (VNRecognizedTextObservation *observation in request.results) {
        EncoreTextLine *line = [[EncoreTextLine alloc] init];
        NSMutableArray<EncoreTextCandidate *> *candidates = [NSMutableArray array];
        for (VNRecognizedText *text in [observation topCandidates:10]) {
            EncoreTextCandidate *candidate = [[EncoreTextCandidate alloc] init];
            candidate.string = text.string;
            candidate.confidence = text.confidence;
            [candidates addObject:candidate];
        }
        line.candidates = candidates;
        line.uuid = observation.uuid;
        line.confidence = observation.confidence;
        line.topLeft = observation.topLeft;
        line.topRight = observation.topRight;
        line.bottomLeft = observation.bottomLeft;
        line.bottomRight = observation.bottomRight;
        [lines addObject:line];
    }
    return lines;
}

@end

@implementation EncoreBarcodeDetector

+ (NSArray<NSString *> *)supportedSymbologies {
    VNDetectBarcodesRequest *request = [[EncoreVisionClass(@"VNDetectBarcodesRequest") alloc] init];
    if (!request) return @[];
    if ([request respondsToSelector:@selector(supportedSymbologiesAndReturnError:)]) {
        return [request supportedSymbologiesAndReturnError:NULL] ?: @[];
    }
    return @[];
}

+ (NSArray<EncoreBarcodeResult *> *)barcodesInImage:(CGImageRef)image
                                        pixelBuffer:(CVPixelBufferRef)pixelBuffer
                                            ciImage:(CIImage *)ciImage
                                               data:(NSData *)data
                                                url:(NSURL *)url
                                        orientation:(uint32_t)orientation
                                        symbologies:(NSArray<NSString *> *)symbologies
                                   regionOfInterest:(CGRect)regionOfInterest
                       coalesceCompositeSymbologies:(BOOL)coalesce
                                              error:(NSError **)error {
    VNDetectBarcodesRequest *request = [[EncoreVisionClass(@"VNDetectBarcodesRequest") alloc] init];
    if (!request) {
        if (error) *error = EncoreVisionError(@"Barcode detection is unavailable");
        return nil;
    }
    VNImageRequestHandler *handler = EncoreMakeHandler(image, pixelBuffer, ciImage, data, url, orientation, error);
    if (!handler) return nil;

    request.regionOfInterest = regionOfInterest;
    if (symbologies.count > 0) {
        NSArray<NSString *> *supported = [self supportedSymbologies];
        if (supported.count > 0) {
            NSMutableArray<NSString *> *filtered = [NSMutableArray array];
            for (NSString *sym in symbologies) {
                if ([supported containsObject:sym]) [filtered addObject:sym];
            }
            // Leaving the filter unset would silently detect unrelated codes.
            if (!filtered.count) return @[];
            request.symbologies = filtered;
        } else {
            request.symbologies = symbologies;
        }
    }
    SEL coalesceSel = sel_registerName("setCoalesceCompositeSymbologies:");
    if ([request respondsToSelector:coalesceSel]) {
        ((void (*)(id, SEL, BOOL))objc_msgSend)(request, coalesceSel, coalesce);
    }

    if (![handler performRequests:@[request] error:error]) return nil;

    NSMutableArray<EncoreBarcodeResult *> *results = [NSMutableArray array];
    for (VNBarcodeObservation *obs in request.results) {
        EncoreBarcodeResult *item = [[EncoreBarcodeResult alloc] init];
        item.uuid = obs.uuid;
        item.confidence = obs.confidence;
        item.payloadString = obs.payloadStringValue;
        item.symbology = obs.symbology ?: @"";
        item.boundingBox = obs.boundingBox;
        item.topLeft = obs.topLeft;
        item.topRight = obs.topRight;
        item.bottomLeft = obs.bottomLeft;
        item.bottomRight = obs.bottomRight;
        [results addObject:item];
    }
    return results;
}

@end

@implementation EncoreRectangleDetector

+ (NSArray<EncoreRectangleResult *> *)rectanglesInImage:(CGImageRef)image
                                            pixelBuffer:(CVPixelBufferRef)pixelBuffer
                                                ciImage:(CIImage *)ciImage
                                                   data:(NSData *)data
                                                    url:(NSURL *)url
                                            orientation:(uint32_t)orientation
                                               settings:(EncoreRectangleSettings *)settings
                                                  error:(NSError **)error {
    VNDetectRectanglesRequest *request = [[EncoreVisionClass(@"VNDetectRectanglesRequest") alloc] init];
    if (!request) {
        if (error) *error = EncoreVisionError(@"Rectangle detection is unavailable");
        return nil;
    }
    VNImageRequestHandler *handler = EncoreMakeHandler(image, pixelBuffer, ciImage, data, url, orientation, error);
    if (!handler) return nil;

    request.minimumAspectRatio = settings.minimumAspectRatio;
    request.maximumAspectRatio = settings.maximumAspectRatio;
    request.quadratureTolerance = settings.quadratureTolerance;
    request.minimumSize = settings.minimumSize;
    request.minimumConfidence = settings.minimumConfidence;
    request.maximumObservations = settings.maximumObservations;
    request.regionOfInterest = settings.regionOfInterest;

    if (![handler performRequests:@[request] error:error]) return nil;

    NSMutableArray<EncoreRectangleResult *> *results = [NSMutableArray array];
    for (VNRectangleObservation *obs in request.results) {
        EncoreRectangleResult *item = [[EncoreRectangleResult alloc] init];
        item.uuid = obs.uuid;
        item.confidence = obs.confidence;
        item.boundingBox = obs.boundingBox;
        item.topLeft = obs.topLeft;
        item.topRight = obs.topRight;
        item.bottomLeft = obs.bottomLeft;
        item.bottomRight = obs.bottomRight;
        [results addObject:item];
    }
    return results;
}

@end

@implementation EncoreFaceDetector

+ (NSArray<EncoreFaceResult *> *)facesInImage:(CGImageRef)image
                                  pixelBuffer:(CVPixelBufferRef)pixelBuffer
                                      ciImage:(CIImage *)ciImage
                                         data:(NSData *)data
                                          url:(NSURL *)url
                                  orientation:(uint32_t)orientation
                             regionOfInterest:(CGRect)regionOfInterest
                                        error:(NSError **)error {
    VNDetectFaceRectanglesRequest *request = [[EncoreVisionClass(@"VNDetectFaceRectanglesRequest") alloc] init];
    if (!request) {
        if (error) *error = EncoreVisionError(@"Face rectangle detection is unavailable");
        return nil;
    }
    VNImageRequestHandler *handler = EncoreMakeHandler(image, pixelBuffer, ciImage, data, url, orientation, error);
    if (!handler) return nil;

    request.regionOfInterest = regionOfInterest;
    if (![handler performRequests:@[request] error:error]) return nil;

    NSMutableArray<EncoreFaceResult *> *results = [NSMutableArray array];
    for (VNFaceObservation *obs in request.results) {
        EncoreFaceResult *item = [[EncoreFaceResult alloc] init];
        item.uuid = obs.uuid;
        item.confidence = obs.confidence;
        item.boundingBox = obs.boundingBox;
        item.roll = obs.roll;
        item.yaw = obs.yaw;
        if ([obs respondsToSelector:@selector(pitch)]) {
            item.pitch = obs.pitch;
        }
        if ([obs respondsToSelector:@selector(faceCaptureQuality)]) {
            item.captureQuality = obs.faceCaptureQuality;
        }
        [results addObject:item];
    }
    return results;
}

@end

@implementation EncoreImageClassifier

+ (NSArray<NSString *> *)supportedIdentifiers {
    VNClassifyImageRequest *request = [[EncoreVisionClass(@"VNClassifyImageRequest") alloc] init];
    if (!request) return @[];
    if ([request respondsToSelector:@selector(supportedIdentifiersAndReturnError:)]) {
        return [request supportedIdentifiersAndReturnError:NULL] ?: @[];
    }
    return @[];
}

+ (NSArray<EncoreClassificationResult *> *)classifyImage:(CGImageRef)image
                                             pixelBuffer:(CVPixelBufferRef)pixelBuffer
                                                 ciImage:(CIImage *)ciImage
                                                    data:(NSData *)data
                                                     url:(NSURL *)url
                                             orientation:(uint32_t)orientation
                                        regionOfInterest:(CGRect)regionOfInterest
                                                   error:(NSError **)error {
    VNClassifyImageRequest *request = [[EncoreVisionClass(@"VNClassifyImageRequest") alloc] init];
    if (!request) {
        if (error) *error = EncoreVisionError(@"Image classification is unavailable");
        return nil;
    }
    VNImageRequestHandler *handler = EncoreMakeHandler(image, pixelBuffer, ciImage, data, url, orientation, error);
    if (!handler) return nil;

    request.regionOfInterest = regionOfInterest;
    if (![handler performRequests:@[request] error:error]) return nil;

    NSMutableArray<EncoreClassificationResult *> *results = [NSMutableArray array];
    for (VNClassificationObservation *obs in request.results) {
        EncoreClassificationResult *item = [[EncoreClassificationResult alloc] init];
        item.uuid = obs.uuid;
        item.confidence = obs.confidence;
        item.identifier = obs.identifier ?: @"";
        [results addObject:item];
    }
    return results;
}

@end

@implementation EncoreFeaturePrintGenerator

+ (NSArray<EncoreFeaturePrintResult *> *)featurePrintsForImage:(CGImageRef)image
                                                   pixelBuffer:(CVPixelBufferRef)pixelBuffer
                                                       ciImage:(CIImage *)ciImage
                                                          data:(NSData *)data
                                                           url:(NSURL *)url
                                                   orientation:(uint32_t)orientation
                                              regionOfInterest:(CGRect)regionOfInterest
                                                         error:(NSError **)error {
    VNGenerateImageFeaturePrintRequest *request = [[EncoreVisionClass(@"VNGenerateImageFeaturePrintRequest") alloc] init];
    if (!request) {
        if (error) *error = EncoreVisionError(@"Image feature print generation is unavailable");
        return nil;
    }
    VNImageRequestHandler *handler = EncoreMakeHandler(image, pixelBuffer, ciImage, data, url, orientation, error);
    if (!handler) return nil;

    request.regionOfInterest = regionOfInterest;
    if (![handler performRequests:@[request] error:error]) return nil;

    VNFeaturePrintObservation *obs = request.results.firstObject;
    if (!obs) return @[];

    EncoreFeaturePrintResult *item = [[EncoreFeaturePrintResult alloc] init];
    item.uuid = obs.uuid;
    item.confidence = obs.confidence;
    item.elementType = (NSUInteger)obs.elementType;
    item.elementCount = obs.elementCount;
    item.data = obs.data ?: [NSData data];
    item.rawObservation = obs;
    return @[item];
}

+ (BOOL)computeDistance:(float *)outDistance
                   from:(EncoreFeaturePrintResult *)first
                     to:(EncoreFeaturePrintResult *)second
                  error:(NSError **)error {
    if (!outDistance) return NO;
    if (first.rawObservation && second.rawObservation) {
        VNFeaturePrintObservation *a = (VNFeaturePrintObservation *)first.rawObservation;
        VNFeaturePrintObservation *b = (VNFeaturePrintObservation *)second.rawObservation;
        return [a computeDistance:outDistance toFeaturePrintObservation:b error:error];
    }
    // Fallback for deserialized feature prints without a live VNFeaturePrintObservation.
    if (first.elementType != second.elementType || first.elementCount != second.elementCount ||
        first.data.length != second.data.length) {
        if (error) *error = EncoreVisionError(@"Incompatible feature print observations");
        return NO;
    }
    if (first.elementType == VNElementTypeFloat &&
        first.data.length >= first.elementCount * sizeof(float)) {
        const float *a = (const float *)first.data.bytes;
        const float *b = (const float *)second.data.bytes;
        double sum = 0.0;
        for (NSUInteger i = 0; i < first.elementCount; i++) {
            double diff = (double)a[i] - (double)b[i];
            sum += diff * diff;
        }
        *outDistance = (float)sqrt(sum);
        return YES;
    }
    if (first.elementType == VNElementTypeDouble &&
        first.data.length >= first.elementCount * sizeof(double)) {
        const double *a = (const double *)first.data.bytes;
        const double *b = (const double *)second.data.bytes;
        double sum = 0.0;
        for (NSUInteger i = 0; i < first.elementCount; i++) {
            double diff = a[i] - b[i];
            sum += diff * diff;
        }
        *outDistance = (float)sqrt(sum);
        return YES;
    }
    if (error) *error = EncoreVisionError(@"Unsupported feature print element type");
    return NO;
}

@end

@implementation EncorePixelBufferBox {
    CVPixelBufferRef _buffer;
}

- (nullable instancetype)initWithOwnedPixelBuffer:(CVPixelBufferRef)buffer {
    if (!buffer) return nil;
    if ((self = [super init])) {
        _buffer = buffer;
    }
    return self;
}

- (void)dealloc {
    if (_buffer) {
        CVPixelBufferRelease(_buffer);
        _buffer = NULL;
    }
}

- (CVPixelBufferRef)pixelBufferCF {
    return _buffer;
}

@end

@implementation EncoreForegroundMaskResult

- (nullable EncoreForegroundMaskResult *)renderSourceWithImage:(nullable CGImageRef)image
                                                   pixelBuffer:(nullable CVPixelBufferRef)pixelBuffer
                                                       ciImage:(nullable CIImage *)ciImage
                                                          data:(nullable NSData *)data
                                                           url:(nullable NSURL *)url
                                                   orientation:(uint32_t)orientation
                                                         error:(NSError **)error {
    VNImageRequestHandler *handler = EncoreMakeHandler(image, pixelBuffer, ciImage, data, url, orientation, error);
    if (!handler) return nil;
    EncoreForegroundMaskResult *copy = [EncoreForegroundMaskResult new];
    copy.rawObservation = self.rawObservation;
    copy.rawHandler = handler;
    copy.uuid = self.uuid;
    copy.confidence = self.confidence;
    copy.allInstances = self.allInstances;
    return copy;
}

- (nullable CVPixelBufferRef)instanceMaskCF {
    SEL sel = sel_registerName("instanceMask");
    if (!_rawObservation || ![_rawObservation respondsToSelector:sel]) return NULL;
    return ((CVPixelBufferRef (*)(id, SEL))objc_msgSend)(_rawObservation, sel);
}

- (nullable EncorePixelBufferBox *)generateMaskedImageForInstances:(NSIndexSet *)instances
                                          croppedToInstancesExtent:(BOOL)cropped
                                                             error:(NSError **)error {
    SEL sel = sel_registerName("generateMaskedImageOfInstances:fromRequestHandler:croppedToInstancesExtent:error:");
    if (!_rawObservation || !_rawHandler || ![_rawObservation respondsToSelector:sel]) {
        if (error) *error = EncoreVisionError(@"Foreground instance masking is unavailable");
        return nil;
    }
    CVPixelBufferRef pb = ((CVPixelBufferRef (*)(id, SEL, NSIndexSet *, id, BOOL, NSError **))objc_msgSend)(
        _rawObservation, sel, instances, _rawHandler, cropped, error);
    if (!pb) return nil;
    return [[EncorePixelBufferBox alloc] initWithOwnedPixelBuffer:pb];
}

- (nullable EncorePixelBufferBox *)generateScaledMaskForInstances:(NSIndexSet *)instances
                                                            error:(NSError **)error {
    SEL sel = sel_registerName("generateScaledMaskForImageForInstances:fromRequestHandler:error:");
    if (!_rawObservation || !_rawHandler || ![_rawObservation respondsToSelector:sel]) {
        if (error) *error = EncoreVisionError(@"Foreground instance scaling is unavailable");
        return nil;
    }
    CVPixelBufferRef pb = ((CVPixelBufferRef (*)(id, SEL, NSIndexSet *, id, NSError **))objc_msgSend)(
        _rawObservation, sel, instances, _rawHandler, error);
    if (!pb) return nil;
    return [[EncorePixelBufferBox alloc] initWithOwnedPixelBuffer:pb];
}

@end

@implementation EncoreForegroundMaskGenerator

+ (NSArray<EncoreForegroundMaskResult *> *)foregroundMasksForImage:(CGImageRef)image
                                                       pixelBuffer:(CVPixelBufferRef)pixelBuffer
                                                           ciImage:(CIImage *)ciImage
                                                              data:(NSData *)data
                                                               url:(NSURL *)url
                                                       orientation:(uint32_t)orientation
                                                  regionOfInterest:(CGRect)regionOfInterest
                                                             error:(NSError **)error {
    Class reqClass = EncoreVisionClass(@"VNGenerateForegroundInstanceMaskRequest");
    VNImageBasedRequest *request = reqClass ? [[reqClass alloc] init] : nil;
    if (!request) {
        if (error) *error = EncoreVisionError(@"Foreground instance mask generation is unavailable");
        return nil;
    }
    VNImageRequestHandler *handler = EncoreMakeHandler(image, pixelBuffer, ciImage, data, url, orientation, error);
    if (!handler) return nil;

    request.regionOfInterest = regionOfInterest;
    if (![handler performRequests:@[request] error:error]) return nil;

    VNObservation *obs = request.results.firstObject;
    if (!obs) return @[];

    EncoreForegroundMaskResult *item = [[EncoreForegroundMaskResult alloc] init];
    item.uuid = obs.uuid;
    item.confidence = obs.confidence;
    SEL allSel = sel_registerName("allInstances");
    if ([obs respondsToSelector:allSel]) {
        item.allInstances = ((NSIndexSet *(*)(id, SEL))objc_msgSend)(obs, allSel) ?: [NSIndexSet indexSet];
    } else {
        item.allInstances = [NSIndexSet indexSet];
    }
    item.rawObservation = obs;
    item.rawHandler = handler;
    return @[item];
}

@end

// Keep native barcode and instance-mask implementations intact on iOS 17+.
#if !TARGET_OS_OSX && ENCORE_SYSTEM < 17 && __IPHONE_OS_VERSION_MIN_REQUIRED < 170000
// iOS 16 fails a whole barcode request if it names a symbology it does not
// know. Drop the one added above when other symbologies remain.
static void (*encoreSetSymbologies)(id, SEL, NSArray *);

static void EncoreSetSymbologies(id self, SEL command, NSArray *symbologies) {
    NSMutableArray *known = [symbologies mutableCopy];
    [known removeObject:@"VNBarcodeSymbologyMSIPlessey"];
    encoreSetSymbologies(self, command, known.count ? known : symbologies);
}

// iOS 17's mask observation. iOS 16 has no request that produces one; these
// only attach if the class exists, and report failure instead of crashing.
static NSIndexSet *EncoreAllInstances(id self, SEL command) {
    return [NSIndexSet indexSet];
}

static CVPixelBufferRef EncoreMaskedImage(id self, SEL command, NSIndexSet *instances, id requestHandler,
                                          BOOL cropped, NSError **error) {
    if (error) *error = EncoreVisionError(@"Instance masking is unavailable on this system");
    return NULL;
}

__attribute__((constructor)) static void EncoreInstallVisionMethods(void) {
    Class barcodes = objc_getClass("VNDetectBarcodesRequest");
    Method setter = barcodes ? class_getInstanceMethod(barcodes, sel_registerName("setSymbologies:")) : NULL;
    if (setter) {
        encoreSetSymbologies = (void *)method_getImplementation(setter);
        method_setImplementation(setter, (IMP)EncoreSetSymbologies);
    }
    Class mask = objc_getClass("VNInstanceMaskObservation");
    if (mask) {
        class_addMethod(mask, sel_registerName("allInstances"), (IMP)EncoreAllInstances, "@@:");
        class_addMethod(mask, sel_registerName(
            "generateMaskedImageOfInstances:fromRequestHandler:croppedToInstancesExtent:error:"),
            (IMP)EncoreMaskedImage, "^{__CVBuffer=}@:@@B^@");
    }
}
#endif

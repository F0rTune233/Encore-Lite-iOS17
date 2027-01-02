// Plain C/Objective-C surface between Vision.swift (which declares the newer
// Swift API under the Vision ABI name) and native Vision VN* requests.
#import <CoreGraphics/CoreGraphics.h>
#import <CoreImage/CoreImage.h>
#import <CoreVideo/CoreVideo.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface EncoreTextCandidate : NSObject
@property (nonatomic, copy) NSString *string;
@property (nonatomic) float confidence;
@end

@interface EncoreTextLine : NSObject
@property (nonatomic, copy) NSArray<EncoreTextCandidate *> *candidates;
@property (nonatomic, copy) NSUUID *uuid;
@property (nonatomic) float confidence;
@property (nonatomic) CGPoint topLeft;
@property (nonatomic) CGPoint topRight;
@property (nonatomic) CGPoint bottomLeft;
@property (nonatomic) CGPoint bottomRight;
@end

@interface EncoreTextSettings : NSObject
@property (nonatomic) BOOL fast;
@property (nonatomic) BOOL usesLanguageCorrection;
@property (nonatomic) BOOL automaticallyDetectsLanguage;
@property (nonatomic) float minimumTextHeight;
@property (nonatomic, copy) NSArray<NSString *> *languages;
@property (nonatomic, copy) NSArray<NSString *> *customWords;
@property (nonatomic) CGRect regionOfInterest;
@end

@interface EncoreTextRecognizer : NSObject
+ (NSArray<NSString *> *)supportedLanguagesFast:(BOOL)fast;
+ (nullable NSArray<EncoreTextLine *> *)linesInImage:(nullable CGImageRef)image
                                         pixelBuffer:(nullable CVPixelBufferRef)pixelBuffer
                                         orientation:(uint32_t)orientation
                                            settings:(EncoreTextSettings *)settings
                                               error:(NSError **)error;
+ (nullable NSArray<EncoreTextLine *> *)linesInImage:(nullable CGImageRef)image
                                         pixelBuffer:(nullable CVPixelBufferRef)pixelBuffer
                                             ciImage:(nullable CIImage *)ciImage
                                                data:(nullable NSData *)data
                                                 url:(nullable NSURL *)url
                                         orientation:(uint32_t)orientation
                                            settings:(EncoreTextSettings *)settings
                                               error:(NSError **)error
    NS_SWIFT_NAME(lines(in:pixelBuffer:ciImage:data:url:orientation:settings:));
@end

@interface EncoreBarcodeResult : NSObject
@property (nonatomic, copy) NSUUID *uuid;
@property (nonatomic) float confidence;
@property (nonatomic, copy, nullable) NSString *payloadString;
@property (nonatomic, copy) NSString *symbology;
@property (nonatomic) CGRect boundingBox;
@property (nonatomic) CGPoint topLeft;
@property (nonatomic) CGPoint topRight;
@property (nonatomic) CGPoint bottomLeft;
@property (nonatomic) CGPoint bottomRight;
@end

@interface EncoreBarcodeDetector : NSObject
+ (NSArray<NSString *> *)supportedSymbologies;
+ (nullable NSArray<EncoreBarcodeResult *> *)barcodesInImage:(nullable CGImageRef)image
                                                 pixelBuffer:(nullable CVPixelBufferRef)pixelBuffer
                                                     ciImage:(nullable CIImage *)ciImage
                                                        data:(nullable NSData *)data
                                                         url:(nullable NSURL *)url
                                                 orientation:(uint32_t)orientation
                                                 symbologies:(NSArray<NSString *> *)symbologies
                                            regionOfInterest:(CGRect)regionOfInterest
                                coalesceCompositeSymbologies:(BOOL)coalesce
                                                       error:(NSError **)error
    NS_SWIFT_NAME(barcodes(in:pixelBuffer:ciImage:data:url:orientation:symbologies:regionOfInterest:coalesceCompositeSymbologies:));
@end

@interface EncoreRectangleResult : NSObject
@property (nonatomic, copy) NSUUID *uuid;
@property (nonatomic) float confidence;
@property (nonatomic) CGRect boundingBox;
@property (nonatomic) CGPoint topLeft;
@property (nonatomic) CGPoint topRight;
@property (nonatomic) CGPoint bottomLeft;
@property (nonatomic) CGPoint bottomRight;
@end

@interface EncoreRectangleSettings : NSObject
@property (nonatomic) float minimumAspectRatio;
@property (nonatomic) float maximumAspectRatio;
@property (nonatomic) float quadratureTolerance;
@property (nonatomic) float minimumSize;
@property (nonatomic) float minimumConfidence;
@property (nonatomic) NSUInteger maximumObservations;
@property (nonatomic) CGRect regionOfInterest;
@end

@interface EncoreRectangleDetector : NSObject
+ (nullable NSArray<EncoreRectangleResult *> *)rectanglesInImage:(nullable CGImageRef)image
                                                     pixelBuffer:(nullable CVPixelBufferRef)pixelBuffer
                                                         ciImage:(nullable CIImage *)ciImage
                                                            data:(nullable NSData *)data
                                                             url:(nullable NSURL *)url
                                                     orientation:(uint32_t)orientation
                                                        settings:(EncoreRectangleSettings *)settings
                                                           error:(NSError **)error
    NS_SWIFT_NAME(rectangles(in:pixelBuffer:ciImage:data:url:orientation:settings:));
@end

@interface EncoreFaceResult : NSObject
@property (nonatomic, copy) NSUUID *uuid;
@property (nonatomic) float confidence;
@property (nonatomic) CGRect boundingBox;
@property (nonatomic, strong, nullable) NSNumber *roll;
@property (nonatomic, strong, nullable) NSNumber *yaw;
@property (nonatomic, strong, nullable) NSNumber *pitch;
@property (nonatomic, strong, nullable) NSNumber *captureQuality;
@end

@interface EncoreFaceDetector : NSObject
+ (nullable NSArray<EncoreFaceResult *> *)facesInImage:(nullable CGImageRef)image
                                           pixelBuffer:(nullable CVPixelBufferRef)pixelBuffer
                                               ciImage:(nullable CIImage *)ciImage
                                                  data:(nullable NSData *)data
                                                   url:(nullable NSURL *)url
                                           orientation:(uint32_t)orientation
                                      regionOfInterest:(CGRect)regionOfInterest
                                                 error:(NSError **)error
    NS_SWIFT_NAME(faces(in:pixelBuffer:ciImage:data:url:orientation:regionOfInterest:));
@end

@interface EncoreClassificationResult : NSObject
@property (nonatomic, copy) NSUUID *uuid;
@property (nonatomic) float confidence;
@property (nonatomic, copy) NSString *identifier;
@end

@interface EncoreImageClassifier : NSObject
+ (NSArray<NSString *> *)supportedIdentifiers;
+ (nullable NSArray<EncoreClassificationResult *> *)classifyImage:(nullable CGImageRef)image
                                                      pixelBuffer:(nullable CVPixelBufferRef)pixelBuffer
                                                          ciImage:(nullable CIImage *)ciImage
                                                             data:(nullable NSData *)data
                                                              url:(nullable NSURL *)url
                                                      orientation:(uint32_t)orientation
                                                 regionOfInterest:(CGRect)regionOfInterest
                                                            error:(NSError **)error
    NS_SWIFT_NAME(classifyImage(_:pixelBuffer:ciImage:data:url:orientation:regionOfInterest:));
@end

@interface EncoreFeaturePrintResult : NSObject
@property (nonatomic, copy) NSUUID *uuid;
@property (nonatomic) float confidence;
@property (nonatomic) NSUInteger elementType;
@property (nonatomic) NSUInteger elementCount;
@property (nonatomic, copy) NSData *data;
@property (nonatomic, strong, nullable) id rawObservation;
@end

@interface EncoreFeaturePrintGenerator : NSObject
+ (nullable NSArray<EncoreFeaturePrintResult *> *)featurePrintsForImage:(nullable CGImageRef)image
                                                            pixelBuffer:(nullable CVPixelBufferRef)pixelBuffer
                                                                ciImage:(nullable CIImage *)ciImage
                                                                   data:(nullable NSData *)data
                                                                    url:(nullable NSURL *)url
                                                            orientation:(uint32_t)orientation
                                                       regionOfInterest:(CGRect)regionOfInterest
                                                                  error:(NSError **)error
    NS_SWIFT_NAME(featurePrints(for:pixelBuffer:ciImage:data:url:orientation:regionOfInterest:));
+ (BOOL)computeDistance:(float *)outDistance
                   from:(EncoreFeaturePrintResult *)first
                     to:(EncoreFeaturePrintResult *)second
                  error:(NSError **)error
    NS_SWIFT_NAME(computeDistance(_:from:to:));
@end

@interface EncorePixelBufferBox : NSObject
- (CVPixelBufferRef)pixelBufferCF CF_RETURNS_NOT_RETAINED;
@end

@interface EncoreForegroundMaskResult : NSObject
@property (nonatomic, copy) NSUUID *uuid;
@property (nonatomic) float confidence;
@property (nonatomic, copy) NSIndexSet *allInstances;
@property (nonatomic, strong, nullable) id rawObservation;
@property (nonatomic, strong, nullable) id rawHandler;
- (nullable EncoreForegroundMaskResult *)renderSourceWithImage:(nullable CGImageRef)image
                                                   pixelBuffer:(nullable CVPixelBufferRef)pixelBuffer
                                                       ciImage:(nullable CIImage *)ciImage
                                                          data:(nullable NSData *)data
                                                           url:(nullable NSURL *)url
                                                   orientation:(uint32_t)orientation
                                                         error:(NSError **)error
    NS_SWIFT_NAME(renderSource(image:pixelBuffer:ciImage:data:url:orientation:));
- (nullable CVPixelBufferRef)instanceMaskCF CF_RETURNS_NOT_RETAINED;
- (nullable EncorePixelBufferBox *)generateMaskedImageForInstances:(NSIndexSet *)instances
                                          croppedToInstancesExtent:(BOOL)cropped
                                                             error:(NSError **)error
    NS_SWIFT_NAME(generateMaskedImage(forInstances:croppedToInstancesExtent:));
- (nullable EncorePixelBufferBox *)generateScaledMaskForInstances:(NSIndexSet *)instances
                                                            error:(NSError **)error
    NS_SWIFT_NAME(generateScaledMask(forInstances:));
@end

@interface EncoreForegroundMaskGenerator : NSObject
+ (nullable NSArray<EncoreForegroundMaskResult *> *)foregroundMasksForImage:(nullable CGImageRef)image
                                                                pixelBuffer:(nullable CVPixelBufferRef)pixelBuffer
                                                                    ciImage:(nullable CIImage *)ciImage
                                                                       data:(nullable NSData *)data
                                                                        url:(nullable NSURL *)url
                                                                orientation:(uint32_t)orientation
                                                           regionOfInterest:(CGRect)regionOfInterest
                                                                      error:(NSError **)error
    NS_SWIFT_NAME(foregroundMasks(for:pixelBuffer:ciImage:data:url:orientation:regionOfInterest:));
@end

NS_ASSUME_NONNULL_END

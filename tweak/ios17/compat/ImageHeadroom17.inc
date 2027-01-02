// Metadata belongs to the image data provider. Never attach Objective-C
// associations to opaque CG objects or index a cache by a stale CGImageRef.
#import <CoreImage/CoreImage.h>
#import <math.h>
#import <pthread.h>

typedef struct {
    CFDataRef payload;
    CGDataProviderRef provider; // non-owning, removed by provider release
    float headroom;
} EncoreImageData17;

static pthread_mutex_t imageDataLock17 = PTHREAD_MUTEX_INITIALIZER;
static CFMutableDictionaryRef imageData17;

static void encoreReleaseImage17(void *info, const void *bytes, size_t length) {
    EncoreImageData17 *record = info;
    pthread_mutex_lock(&imageDataLock17);
    if (imageData17 && record->provider) CFDictionaryRemoveValue(imageData17, record->provider);
    pthread_mutex_unlock(&imageDataLock17);
    CFRelease(record->payload);
    free(record);
}

static float encoreHeadroom17(CGImageRef image) {
    CGDataProviderRef provider = image ? CGImageGetDataProvider(image) : NULL;
    if (!provider) return 0;
    pthread_mutex_lock(&imageDataLock17);
    const EncoreImageData17 *record = imageData17 ? CFDictionaryGetValue(imageData17, provider) : NULL;
    float result = record ? record->headroom : 0;
    pthread_mutex_unlock(&imageDataLock17);
    return result;
}

static bool encoreHDRSpace17(CGColorSpaceRef space, size_t depth, CGBitmapInfo info) {
    return space && (CGColorSpaceUsesITUR_2100TF(space) ||
          (CGColorSpaceUsesExtendedRange(space) && (info & kCGBitmapFloatComponents) && (depth == 16 || depth == 32)));
}

static CGImageRef encoreMakeHDR17(float headroom, size_t width, size_t height, size_t depth, size_t pixel,
                                  size_t row, CGColorSpaceRef space, CGBitmapInfo info, CGDataProviderRef source,
                                  const CGFloat *decode, bool interpolate, CGColorRenderingIntent intent) CF_RETURNS_RETAINED;
static CGImageRef encoreMakeHDR17(float headroom, size_t width, size_t height, size_t depth, size_t pixel,
                                  size_t row, CGColorSpaceRef space, CGBitmapInfo info, CGDataProviderRef source,
                                  const CGFloat *decode, bool interpolate, CGColorRenderingIntent intent) {
    if (!source || !width || !height || !row || height > SIZE_MAX / row || !isfinite(headroom) ||
        (headroom != 0 && headroom < 1) || !encoreHDRSpace17(space, depth, info)) return NULL;
    CFDataRef payload = CGDataProviderCopyData(source);
    if (!payload) return NULL;
    if ((size_t)CFDataGetLength(payload) < row * height) { CFRelease(payload); return NULL; }
    EncoreImageData17 *record = calloc(1, sizeof(*record));
    if (!record) { CFRelease(payload); return NULL; }
    record->payload = payload;
    record->headroom = headroom;
    CGDataProviderRef provider = CGDataProviderCreateWithData(record, CFDataGetBytePtr(payload),
                                                              CFDataGetLength(payload), encoreReleaseImage17);
    if (!provider) { encoreReleaseImage17(record, NULL, 0); return NULL; }
    record->provider = provider;
    pthread_mutex_lock(&imageDataLock17);
    if (!imageData17) imageData17 = CFDictionaryCreateMutable(NULL, 0, NULL, NULL);
    bool available = imageData17 != NULL;
    if (available) CFDictionarySetValue(imageData17, provider, record);
    pthread_mutex_unlock(&imageDataLock17);
    CGImageRef image = available ? CGImageCreate(width, height, depth, pixel, row, space, info, provider,
                                                 decode, interpolate, intent) : NULL;
    CGDataProviderRelease(provider);
    return image;
}

EXPORT(CGImageRef, CGImageCreateWithContentHeadroom, float headroom, size_t width, size_t height,
       size_t depth, size_t pixel, size_t row, CGColorSpaceRef space, CGBitmapInfo info,
       CGDataProviderRef provider, const CGFloat *decode, bool interpolate, CGColorRenderingIntent intent) {
    return encoreMakeHDR17(headroom, width, height, depth, pixel, row, space, info, provider, decode, interpolate, intent);
}
EXPORT(CGImageRef, CGImageCreateCopyWithContentHeadroom, float headroom, CGImageRef image) {
    if (!image || CGImageIsMask(image)) return NULL;
    return encoreMakeHDR17(headroom, CGImageGetWidth(image), CGImageGetHeight(image), CGImageGetBitsPerComponent(image),
        CGImageGetBitsPerPixel(image), CGImageGetBytesPerRow(image), CGImageGetColorSpace(image), CGImageGetBitmapInfo(image),
        CGImageGetDataProvider(image), CGImageGetDecode(image), CGImageGetShouldInterpolate(image), CGImageGetRenderingIntent(image));
}
EXPORT(float, CGImageGetContentHeadroom, CGImageRef image) { return encoreHeadroom17(image); }
EXPORT(bool, CGImageShouldToneMap, CGImageRef image) { return encoreHeadroom17(image) > 1; }

// Measure in extended linear sRGB. An SDR image with no recorded metadata
// still has unknown *stored* headroom. Calculating it never mutates metadata.
EXPORT(float, CGImageCalculateContentHeadroom, CGImageRef image) {
    if (!image || CGImageIsMask(image) || !CGImageGetColorSpace(image)) return 0;
    if (!encoreHDRSpace17(CGImageGetColorSpace(image), CGImageGetBitsPerComponent(image), CGImageGetBitmapInfo(image))) return 1;
    @autoreleasepool {
        CIImage *source = [CIImage imageWithCGImage:image];
        if (!source) return 0;
        CIFilter *filter = [CIFilter filterWithName:@"CIAreaMaximum" withInputParameters:@{
            kCIInputImageKey: source, kCIInputExtentKey: [CIVector vectorWithCGRect:source.extent]
        }];
        CIImage *result = filter.outputImage;
        if (!result) return 0;
        CGColorSpaceRef linear = CGColorSpaceCreateWithName(kCGColorSpaceExtendedLinearSRGB);
        if (!linear) return 0;
        CIContext *context = [CIContext contextWithOptions:@{kCIContextWorkingColorSpace: (__bridge id)linear}];
        float rgba[4] = {NAN, NAN, NAN, NAN};
        [context render:result toBitmap:rgba rowBytes:sizeof(rgba) bounds:CGRectMake(0, 0, 1, 1)
                 format:kCIFormatRGBAf colorSpace:linear];
        CGColorSpaceRelease(linear);
        float peak = fmaxf(rgba[0], fmaxf(rgba[1], rgba[2]));
        return isfinite(peak) ? fmaxf(1, peak) : 0;
    }
}

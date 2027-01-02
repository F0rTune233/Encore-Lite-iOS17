#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <assert.h>
#define EXPORT(result, name, ...) result e_##name(__VA_ARGS__)
#import "../../tweak/ios17/compat/ImageHeadroom17.inc"

int main(void) {
    @autoreleasepool {
        float rgba[] = { 2, 0.25f, 0.5f, 1 };
        CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceExtendedLinearSRGB);
        CGDataProviderRef data = CGDataProviderCreateWithData(NULL, rgba, sizeof(rgba), NULL);
        CGBitmapInfo format = kCGBitmapFloatComponents | kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedLast;
        CGImageRef a = e_CGImageCreateWithContentHeadroom(4, 1, 1, 32, 128, 16, space, format, data, NULL, true, 0);
        CGImageRef b = e_CGImageCreateCopyWithContentHeadroom(1, a);
        CGImageRef c = e_CGImageCreateCopyWithContentHeadroom(0, a);
        assert(a && b && c);
        assert(e_CGImageGetContentHeadroom(a) == 4 && e_CGImageShouldToneMap(a));
        assert(e_CGImageGetContentHeadroom(b) == 1 && !e_CGImageShouldToneMap(b));
        assert(e_CGImageGetContentHeadroom(c) == 0 && !e_CGImageShouldToneMap(c));
        assert(!e_CGImageCreateCopyWithContentHeadroom(0.5f, a));
        assert(!e_CGImageCreateCopyWithContentHeadroom(NAN, a));
        assert(!e_CGImageCreateCopyWithContentHeadroom(INFINITY, a));
        CGImageRelease(a);
        assert(e_CGImageGetContentHeadroom(b) == 1);
        CGImageRelease(b);
        CGImageRelease(c);
        CGDataProviderRelease(data);
        CGColorSpaceRelease(space);
    }
}

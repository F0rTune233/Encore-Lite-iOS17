// Synthetic fixtures only. Exercise the actual document filter on the macOS builder.
#define ENCORE_SYMBOL_TEST 1
#include "../../shims/mobile/SymbolTransforms.m"
#include <assert.h>

static NSString *convert(NSString *input) {
    NSData *result = EncoreBakedSymbol([input dataUsingEncoding:NSUTF8StringEncoding]);
    return result ? [[NSString alloc] initWithData:result encoding:NSUTF8StringEncoding] : nil;
}

int main(void) {
    @autoreleasepool {
        NSString *svg = @"<?xml version=\"1.0\"?>\n<svg version=\"1.1\" viewBox=\"0 0 10 20\">"
                         @"<g id=\"s\" transform=\"matrix(0.5 0 0 0.5 -1 10)\">"
                         @"<path d=\"M2-20L22 20Z\"/><path d=\"M2 0C2 0 22 0 22 20Z\"/></g></svg>\n";
        NSString *tagged = [svg stringByReplacingOccurrencesOfString:@"<svg " withString:@"<svg id=\"-sfsymbols-icon\" "];
#if ENCORE_SYSTEM >= 17
        NSString *result = convert(svg);
        assert([result containsString:@"M 0 0L 10 20Z"]);
        assert([result containsString:@"M 0 10C 0 10 10 10 10 20Z"]);
        assert(![result containsString:@"transform="]);
        assert(!convert(result));
        assert(!convert(tagged));
        assert(!convert([svg stringByReplacingOccurrencesOfString:@"0.5 0 0" withString:@"0.5 1 0"]));
        assert(!convert([svg stringByReplacingOccurrencesOfString:@"</g>" withString:@"</g><path d=\"M2 3Z\"/>"]));
        assert(!convert([svg stringByReplacingOccurrencesOfString:@"M2" withString:@"m2"]));
        // An unrelated exporter, a different canvas and a quadratic curve.
        NSString *second = @"<svg viewBox=\"0 0 24 12\">\n<g id=\"s\" transform=\"matrix(2,0,0,3,4,6)\">"
                            @"<path d=\"M-2-2Q10-2 10 2Z\" /></g></svg>";
        assert([convert(second) containsString:@"M 0 0Q 24 0 24 12Z"]);
        assert(!convert([second stringByReplacingOccurrencesOfString:@"24 12" withString:@"28 12"]));
        assert(!convert([second stringByReplacingOccurrencesOfString:@"10 2Z" withString:@"10Z"]));
        assert(!convert([second stringByReplacingOccurrencesOfString:@"4,6" withString:@"0,0"]));
        assert(!convert([second stringByReplacingOccurrencesOfString:@"2,0,0,3,4,6" withString:@"1,0,0,1,0,0"]));
#else
        assert(!convert(svg));
        assert([convert(tagged) containsString:@"M 0 1.8L 10 21.8Z"]);
#endif
    }
    return 0;
}

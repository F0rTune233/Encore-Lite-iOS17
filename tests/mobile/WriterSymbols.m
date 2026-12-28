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
#else
        assert(!convert(svg));
        assert([convert(tagged) containsString:@"M 0 1.8L 10 21.8Z"]);
#endif
    }
    return 0;
}

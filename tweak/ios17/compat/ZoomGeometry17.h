#pragma once
#include <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdbool.h>

// Rectangles and the transformed view's center are in the container's space.
// Scale uniformly so the source fits inside the requested alignment rect.
static inline bool encoreZoomRect17(CGRect r) {
    return isfinite(r.origin.x) && isfinite(r.origin.y) &&
           isfinite(r.size.width) && isfinite(r.size.height) &&
           r.size.width > 0 && r.size.height > 0;
}

static inline CGAffineTransform encoreZoomMap17(CGRect source, CGRect alignment, CGPoint center) {
    if (!encoreZoomRect17(source) || !encoreZoomRect17(alignment)) return CGAffineTransformIdentity;
    CGFloat scale = fmin(source.size.width / alignment.size.width, source.size.height / alignment.size.height);
    CGFloat x = CGRectGetMidX(source) - center.x - (CGRectGetMidX(alignment) - center.x) * scale;
    CGFloat y = CGRectGetMidY(source) - center.y - (CGRectGetMidY(alignment) - center.y) * scale;
    if (!isfinite(scale) || scale <= 0 || !isfinite(x) || !isfinite(y)) return CGAffineTransformIdentity;
    return CGAffineTransformMake(scale, 0, 0, scale, x, y);
}

#include "../../tweak/ios17/compat/ZoomGeometry17.h"
#include <assert.h>
#include <stdio.h>

int main(void) {
    CGPoint center = CGPointMake(186, 337);
    CGRect source = CGRectMake(17, 532, 64, 48);
    CGRect content = CGRectMake(45, 110, 270, 270);
    CGAffineTransform map = encoreZoomMap17(source, content, center);
    CGPoint offset = CGPointMake(CGRectGetMidX(content) - center.x, CGRectGetMidY(content) - center.y);
    CGPoint point = CGPointApplyAffineTransform(offset, map);
    assert(fabs(point.x + center.x - CGRectGetMidX(source)) < 1e-6);
    assert(fabs(point.y + center.y - CGRectGetMidY(source)) < 1e-6);
    assert(map.a == map.d && fabs(map.d * content.size.height - 48) < 1e-6);
    assert(CGAffineTransformIsIdentity(encoreZoomMap17(CGRectNull, content, center)));
    assert(CGAffineTransformIsIdentity(encoreZoomMap17(source, CGRectZero, center)));
    assert(CGAffineTransformIsIdentity(encoreZoomMap17(source, content, CGPointMake(NAN, 0))));
    puts("Modal zoom alignment, nonzero origin and invalid inputs verified");
}

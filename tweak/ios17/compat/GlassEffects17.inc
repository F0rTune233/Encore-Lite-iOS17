// Keep the value and secure archive paths working when UIKit copies a
// background configuration or an app restores a previously archived effect.
// Imported by the device overlay and the Foundation round-trip tests.
#include <math.h>

NS_ASSUME_NONNULL_BEGIN

__attribute__((visibility("default")))
@interface UIGlassEffect : UIVisualEffect
@property (nonatomic, getter=isInteractive) BOOL interactive;
@property (nonatomic, copy, nullable) id tintColor;
@property (nonatomic) NSInteger style;
@property (nonatomic) BOOL encoreProminent;
@property (nonatomic) BOOL encoreButton;
@property (nonatomic, strong, nullable) id encoreTransition;
+ (instancetype)effectWithStyle:(NSInteger)style;
@end

@implementation UIGlassEffect
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    [coder encodeInteger:_style forKey:@"encore.style"];
    [coder encodeBool:_interactive forKey:@"encore.interactive"];
    [coder encodeBool:_encoreProminent forKey:@"encore.prominent"];
    [coder encodeBool:_encoreButton forKey:@"encore.button"];
    [coder encodeObject:_tintColor forKey:@"encore.tint"];
}
- (nullable instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [super initWithCoder:coder]) && [coder containsValueForKey:@"encore.style"]) {
        _style = [coder decodeIntegerForKey:@"encore.style"];
        _interactive = [coder decodeBoolForKey:@"encore.interactive"];
        _encoreProminent = [coder decodeBoolForKey:@"encore.prominent"];
        _encoreButton = [coder decodeBoolForKey:@"encore.button"];
        Class color = NSClassFromString(@"UIColor");
        if (color) _tintColor = [coder decodeObjectOfClass:color forKey:@"encore.tint"];
    }
    return self;
}
+ (instancetype)effectWithStyle:(NSInteger)style {
    UIGlassEffect *e = [[self alloc] init];
    e.style = style;
    return e;
}
- (id)copyWithZone:(NSZone * _Nullable)zone {
    UIGlassEffect *copy = [[[self class] allocWithZone:zone] init];
    copy.interactive = self.interactive;
    copy.tintColor = self.tintColor;
    copy.style = self.style;
    copy.encoreProminent = self.encoreProminent;
    copy.encoreButton = self.encoreButton;
    copy.encoreTransition = self.encoreTransition;
    return copy;
}
- (BOOL)isEqual:(nullable id)other {
    if (self == other) return YES;
    if (![other isKindOfClass:UIGlassEffect.class]) return NO;
    UIGlassEffect *o = (UIGlassEffect *)other;
    BOOL tintEq = (self.tintColor == o.tintColor) || [self.tintColor isEqual:o.tintColor];
    return self.style == o.style && self.isInteractive == o.isInteractive &&
           self.encoreProminent == o.encoreProminent && self.encoreButton == o.encoreButton &&
           self.encoreTransition == o.encoreTransition && tintEq;
}
- (NSUInteger)hash {
    return (NSUInteger)self.style ^ ((NSUInteger)self.isInteractive << 4) ^
           ((NSUInteger)self.encoreProminent << 5) ^ ((NSUInteger)self.encoreButton << 6) ^ [self.tintColor hash];
}
@end

__attribute__((visibility("default")))
@interface UIGlassContainerEffect : UIVisualEffect
@property (nonatomic) CGFloat spacing;
@end

@implementation UIGlassContainerEffect
+ (BOOL)supportsSecureCoding { return YES; }
- (instancetype)init {
    // Use the same default merge distance as GlassEffectContainer.
    if ((self = [super init])) _spacing = 8;
    return self;
}
- (void)setSpacing:(CGFloat)spacing {
    _spacing = isfinite(spacing) && spacing > 0 ? spacing : 0;
}
- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    [coder encodeDouble:_spacing forKey:@"encore.spacing"];
}
- (nullable instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [super initWithCoder:coder]))
        self.spacing = [coder containsValueForKey:@"encore.spacing"] ? [coder decodeDoubleForKey:@"encore.spacing"] : 8;
    return self;
}
- (BOOL)isEqual:(nullable id)other {
    return other == self || ([other isKindOfClass:UIGlassContainerEffect.class] &&
                             ((UIGlassContainerEffect *)other).spacing == self.spacing);
}
- (NSUInteger)hash { return @(self.spacing).hash; }
- (id)copyWithZone:(NSZone * _Nullable)zone {
    UIGlassContainerEffect *copy = [[[self class] allocWithZone:zone] init];
    copy.spacing = self.spacing;
    return copy;
}
@end

NS_ASSUME_NONNULL_END

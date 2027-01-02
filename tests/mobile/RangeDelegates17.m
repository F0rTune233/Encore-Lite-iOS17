#include <assert.h>
#include <stdio.h>
#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import "../../shims/mobile/UIKitRangeDelegates17.inc"

@interface RangeControl17 : NSObject
@property(nonatomic, weak) id delegate;
@end
@implementation RangeControl17
@end
@interface Field17 : RangeControl17 @end
@implementation Field17 @end
@interface Search17 : RangeControl17 @end
@implementation Search17 @end

@interface Modern17 : NSObject
@property(nonatomic) NSUInteger changes;
@end
@implementation Modern17
- (BOOL)textField:(id)sender shouldChangeCharactersInRanges:(NSArray *)ranges replacementString:(NSString *)text {
    assert([ranges isEqual:@[[NSValue valueWithRange:NSMakeRange(4, 3)]]]);
    assert([text isEqual:@"🌿"]);
    self.changes++;
    return NO;
}
- (id)textField:(id)sender editMenuForCharactersInRanges:(NSArray *)ranges suggestedActions:(NSArray *)actions {
    assert([ranges isEqual:@[[NSValue valueWithRange:NSMakeRange(1, 0)]]]);
    return actions.firstObject;
}
- (BOOL)searchBar:(id)sender shouldChangeTextInRanges:(NSArray *)ranges replacementText:(NSString *)text {
    assert([ranges isEqual:@[[NSValue valueWithRange:NSMakeRange(0, 1)]]]);
    self.changes++;
    return YES;
}
@end
@interface Both17 : Modern17 @end
@implementation Both17
- (BOOL)textField:(id)sender shouldChangeCharactersInRange:(NSRange)range replacementString:(NSString *)text {
    return YES;
}
@end

int main(void) {
    @autoreleasepool {
        installRangeDelegateBridges17(Field17.class, Search17.class);
        Field17 *field = [Field17 new];
        Search17 *bar = [Search17 new];
        Modern17 *modern = [Modern17 new];
        field.delegate = modern;
        bar.delegate = modern;
        assert(field.delegate == modern && bar.delegate == modern);
        SEL replace = sel_registerName("textField:shouldChangeCharactersInRange:replacementString:");
        SEL search = sel_registerName("searchBar:shouldChangeTextInRange:replacementText:");
        SEL menu = sel_registerName("textField:editMenuForCharactersInRange:suggestedActions:");
        BOOL (*change)(id, SEL, id, NSRange, id) = (void *)objc_msgSend;
        id (*makeMenu)(id, SEL, id, NSRange, id) = (void *)objc_msgSend;
        assert(!change(modern, replace, field, NSMakeRange(4, 3), @"🌿"));
        assert(change(modern, search, bar, NSMakeRange(0, 1), @""));
        assert(modern.changes == 2);
        assert([makeMenu(modern, menu, field, NSMakeRange(1, 0), @[@"Copy"]) isEqual:@"Copy"]);
        Both17 *both = [Both17 new];
        field.delegate = both;
        assert(change(both, replace, field, NSMakeRange(2, 0), @"x") && !both.changes);
        NSObject *plain = [NSObject new];
        field.delegate = plain;
        assert(![plain respondsToSelector:replace]);
        field.delegate = nil;
        assert(!field.delegate);
        puts("Verified single-range editing, search, menu actions and native delegate precedence");
    }
}

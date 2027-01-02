// UIKit 17 asks delegates about one NSRange at a time. When an app delegate
// implements an iOS 26 multi-range callback without the legacy single-range
// method, forward the single range as a one-element array.
static void encoreBridgeRangeDelegate17(Class cls, const char *modern, const char *legacy, IMP imp, const char *types) {
    SEL old = sel_registerName(legacy);
    if (cls && class_getInstanceMethod(cls, sel_registerName(modern)) && !class_getInstanceMethod(cls, old))
        class_addMethod(cls, old, imp, types);
}
static BOOL encoreTextFieldShouldChange17(id self, SEL cmd, id field, NSRange range, NSString *string) {
    return ((BOOL (*)(id, SEL, id, id, id))objc_msgSend)(
        self, sel_registerName("textField:shouldChangeCharactersInRanges:replacementString:"),
        field, @[[NSValue valueWithRange:range]], string);
}
static id encoreTextFieldEditMenu17(id self, SEL cmd, id field, NSRange range, NSArray *actions) {
    return ((id (*)(id, SEL, id, id, id))objc_msgSend)(
        self, sel_registerName("textField:editMenuForCharactersInRanges:suggestedActions:"),
        field, @[[NSValue valueWithRange:range]], actions);
}
static BOOL encoreSearchBarShouldChange17(id self, SEL cmd, id bar, NSRange range, NSString *text) {
    return ((BOOL (*)(id, SEL, id, id, id))objc_msgSend)(
        self, sel_registerName("searchBar:shouldChangeTextInRanges:replacementText:"),
        bar, @[[NSValue valueWithRange:range]], text);
}
static void installRangeDelegateBridges17(Class fieldClass, Class searchClass) {
    SEL setter = sel_registerName("setDelegate:");
    Method fieldMethod = fieldClass ? class_getInstanceMethod(fieldClass, setter) : NULL;
    if (fieldMethod) {
        void (*origField)(id, SEL, id) = (void (*)(id, SEL, id))method_getImplementation(fieldMethod);
        class_replaceMethod(fieldClass, setter, imp_implementationWithBlock(^(id field, id delegate) {
            Class cls = delegate ? object_getClass(delegate) : Nil;
            encoreBridgeRangeDelegate17(cls, "textField:shouldChangeCharactersInRanges:replacementString:",
                                        "textField:shouldChangeCharactersInRange:replacementString:",
                                        (IMP)encoreTextFieldShouldChange17, "B@:@{_NSRange=QQ}@");
            encoreBridgeRangeDelegate17(cls, "textField:editMenuForCharactersInRanges:suggestedActions:",
                                        "textField:editMenuForCharactersInRange:suggestedActions:",
                                        (IMP)encoreTextFieldEditMenu17, "@@:@{_NSRange=QQ}@");
            origField(field, setter, delegate);
        }), method_getTypeEncoding(fieldMethod));
    }
    Method searchMethod = searchClass ? class_getInstanceMethod(searchClass, setter) : NULL;
    if (searchMethod) {
        void (*origSearch)(id, SEL, id) = (void (*)(id, SEL, id))method_getImplementation(searchMethod);
        class_replaceMethod(searchClass, setter, imp_implementationWithBlock(^(id bar, id delegate) {
            Class cls = delegate ? object_getClass(delegate) : Nil;
            encoreBridgeRangeDelegate17(cls, "searchBar:shouldChangeTextInRanges:replacementText:",
                                        "searchBar:shouldChangeTextInRange:replacementText:",
                                        (IMP)encoreSearchBarShouldChange17, "B@:@{_NSRange=QQ}@");
            origSearch(bar, setter, delegate);
        }), method_getTypeEncoding(searchMethod));
    }
}

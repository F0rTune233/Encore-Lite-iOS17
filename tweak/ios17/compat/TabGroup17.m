// UITabGroup (iOS 18), on top of our UITab (shims/missing/uikit/UIKitClasses.m).
#import <Foundation/Foundation.h>
#import <objc/message.h>

__attribute__((visibility("default")))
@interface UITab : NSObject
@property (nonatomic, strong, readonly) NSString *identifier;
- (instancetype)initWithTitle:(NSString *)title image:(id)image identifier:(NSString *)identifier viewControllerProvider:(id)provider;
- (id)viewController;
@end

__attribute__((visibility("default")))
@interface UITabGroup : UITab
@property (nonatomic, copy) NSArray<UITab *> *children;
@property (nonatomic, strong) UITab *selectedChild;
@property (nonatomic, copy) NSString *defaultChildIdentifier;
@property (nonatomic) BOOL allowsReordering;
@property (nonatomic, copy) NSArray<NSString *> *displayOrderIdentifiers;
@property (nonatomic, strong) id managingNavigationController;
@property (nonatomic, copy) NSArray *sidebarActions;
@property (nonatomic) NSUInteger sidebarAppearance;
- (instancetype)initWithTitle:(NSString *)title
                        image:(id)image
                   identifier:(NSString *)identifier
                     children:(NSArray<UITab *> *)children
       viewControllerProvider:(id)viewControllerProvider;
- (NSArray<UITab *> *)displayOrder;
- (UITab *)tabForIdentifier:(NSString *)identifier;
@end

@implementation UITabGroup {
    NSArray<UITab *> *_children;
    UITab *_selectedChild;
}

- (instancetype)initWithTitle:(NSString *)title
                        image:(id)image
                   identifier:(NSString *)identifier
                     children:(NSArray<UITab *> *)children
       viewControllerProvider:(id)viewControllerProvider {
    if ((self = [super initWithTitle:title image:image identifier:identifier viewControllerProvider:viewControllerProvider])) {
        _children = [children copy] ?: @[];
        _displayOrderIdentifiers = @[];
        _sidebarActions = @[];
    }
    return self;
}

- (instancetype)initWithTitle:(NSString *)title
                        image:(id)image
                   identifier:(NSString *)identifier
       viewControllerProvider:(id)viewControllerProvider {
    return [self initWithTitle:title image:image identifier:identifier children:@[] viewControllerProvider:viewControllerProvider];
}

- (NSArray<UITab *> *)children {
    return _children ?: @[];
}

- (void)setChildren:(NSArray<UITab *> *)children {
    _children = [children copy] ?: @[];
    if (_selectedChild && ![_children containsObject:_selectedChild]) _selectedChild = nil;
}

- (UITab *)selectedChild {
    if (_selectedChild) return _selectedChild;
    UITab *fallback = _defaultChildIdentifier ? [self tabForIdentifier:_defaultChildIdentifier] : nil;
    return fallback ?: _children.firstObject;
}

- (void)setSelectedChild:(UITab *)selectedChild {
    _selectedChild = selectedChild;
}

- (NSArray<UITab *> *)displayOrder {
    if (!_displayOrderIdentifiers.count) return self.children;
    NSMutableArray<UITab *> *ordered = [NSMutableArray array];
    for (NSString *identifier in _displayOrderIdentifiers) {
        UITab *tab = [self tabForIdentifier:identifier];
        if (tab && ![ordered containsObject:tab]) [ordered addObject:tab];
    }
    for (UITab *tab in self.children) {
        if (![ordered containsObject:tab]) [ordered addObject:tab];
    }
    return ordered;
}

- (UITab *)tabForIdentifier:(NSString *)identifier {
    if (!identifier) return nil;
    for (UITab *child in self.children) {
        if ([child.identifier isEqualToString:identifier]) return child;
        if ([child isKindOfClass:[UITabGroup class]]) {
            UITab *nested = [(UITabGroup *)child tabForIdentifier:identifier];
            if (nested) return nested;
        }
    }
    return nil;
}

// A tab group without its own controller falls back to its selected child so
// UITabBarController.setTabs: shows a concrete view controller on iOS 17.0.
- (id)viewController {
    id own = [super viewController];
    if (own) return own;
    UITab *child = self.selectedChild;
    return child ? [child viewController] : nil;
}

@end

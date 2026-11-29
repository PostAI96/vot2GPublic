#include "UIAInternal.h"

/* "Safe categories": every .axbundle subclasses UIAccessibilitySafeCategory with a class named
 * <Target>Accessibility (whose superclass is <Target>Accessibility_super) and calls
 * UIAccessibilityInstallSafeCategory(@"<Target>Accessibility"). installCategoryOnClassNamed: then
 * copies the subclass's methods onto the real target class, and parks each original
 * implementation on the _super class so the category's [super ...] calls still reach it.
 * Failover handlers let a bundle answer for selectors a target class lacks. */

static CFMutableDictionaryRef sFailoverHandlers = NULL; /* target Class -> handler object */
static CFMutableDictionaryRef sSymbols = NULL;          /* symbol name -> address (1 = not found) */
static CFMutableDictionaryRef sInternalIvars = NULL;    /* key object -> associated value */
static NSBundle *sUIKitAXBundle = nil;

/* VOT2G: the 3GS tables are created in +[UIAccessibilitySafeCategory initialize]; the entry points
 * below that can run before anything has messaged the class touch it first, so a NULL table is
 * never used. On 3GS such an early call would have crashed. */
static void _ensureSafeCategoryTables(void) {
    if (sFailoverHandlers == NULL || sSymbols == NULL) {
        (void)[UIAccessibilitySafeCategory class];
    }
}

NSString *accessibilityUIKitLocalizedString(NSString *key) {
    if (sUIKitAXBundle == nil) {
        sUIKitAXBundle = [NSBundle bundleWithIdentifier:@"com.apple.UIKit.axbundle"];
        if (sUIKitAXBundle == nil) {
            return nil;
        }
    }
    return [sUIKitAXBundle localizedStringForKey:key value:@"" table:@"Accessibility"];
}

id UIAccessibilityObjectIvarForKey(const void *key) {
    if (sInternalIvars == NULL) {
        return nil;
    }
    return (id)CFDictionaryGetValue(sInternalIvars, key);
}

@implementation UIAccessibilitySafeCategory

+ (void)_addCategoryMethod:(Method)method toClass:(Class)cls isClass:(BOOL)isClass {
    SEL name = method_getName(method);
    Method original = class_getInstanceMethod(cls, name);
    IMP originalImp = (original != NULL) ? method_getImplementation(original) : NULL;

    if (!class_addMethod(cls, name, method_getImplementation(method), method_getTypeEncoding(method))) {
        method_setImplementation(original, method_getImplementation(method));
    }

    if (originalImp != NULL && original != NULL) {
        Class superCategory = class_getSuperclass(self);
        if (superCategory != Nil && class_getSuperclass(superCategory) == [UIAccessibilitySafeCategory class]) {
            Class holder = isClass ? object_getClass(superCategory) : superCategory;
            if (!class_addMethod(holder, name, originalImp, method_getTypeEncoding(original))) {
                NSLog(@"UIAccessibility Error adding %@[%@ %@] %s:%d", isClass ? @"+" : @"-",
                      NSStringFromClass(cls), NSStringFromSelector(name), UIA_SAFE_CATEGORY_FILE, 0xbf);
            }
        }
    }
}

+ (void)installCategoryOnClassNamed:(NSString *)className {
    Class target = NSClassFromString(className);
    if (target == Nil) {
        NSLog(@"UIAccessibility Error installing %@ on %@.  %@ does not exist in runtime. %s:%d",
              NSStringFromClass(self), className, className, UIA_SAFE_CATEGORY_FILE, 0x6c);
        return;
    }

    unsigned int count = 0;
    Method *methods = class_copyMethodList(self, &count);
    if (methods != NULL) {
        for (unsigned int i = 0; i < count && methods[i] != NULL; i++) {
            [self _addCategoryMethod:methods[i] toClass:target isClass:NO];
        }
        free(methods);
    }

    methods = class_copyMethodList(object_getClass(self), &count);
    if (methods != NULL) {
        for (unsigned int i = 0; i < count && methods[i] != NULL; i++) {
            if (method_getName(methods[i]) != @selector(load)) {
                [self _addCategoryMethod:methods[i] toClass:object_getClass(target) isClass:YES];
            }
        }
        free(methods);
    }
}

+ (void)initialize {
    if (self == [UIAccessibilitySafeCategory class]) {
        sFailoverHandlers = CFDictionaryCreateMutable(NULL, 0, NULL, &kCFTypeDictionaryValueCallBacks);
        sSymbols = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, NULL);
    }
}

@end

@implementation UIAccessibilitySafeCategory__NSObject

/* Installed as +resolveClassMethod: on a failover target class; self is that target class. */
+ (BOOL)resolveClassMethod:(SEL)sel {
    _ensureSafeCategoryTables();
    id handler = (id)CFDictionaryGetValue(sFailoverHandlers, [self class]);
    if (handler != nil) {
        Method method = class_getClassMethod([handler class], sel);
        if (method != NULL &&
            class_addMethod(object_getClass(self), sel, method_getImplementation(method), method_getTypeEncoding(method))) {
            NSLog(@"UIAccessibility Installing Failover: +[%@: %@] %s:%d",
                  NSStringFromClass([self class]), NSStringFromSelector(sel), UIA_SAFE_CATEGORY_FILE, 0x44);
            return YES;
        }
    }
    return [self __original_resolveClassMethod:sel];
}

/* Installed as -forwardingTargetForSelector: on a failover target class. */
- (id)forwardingTargetForSelector:(SEL)sel {
    _ensureSafeCategoryTables();
    id handler = (id)CFDictionaryGetValue(sFailoverHandlers, [self class]);
    if (handler == nil) {
        return [self __original_forwardingTargetForSelector:sel];
    }
    NSLog(@"UIAccessibility Returning Failover: -[%@: %@]", NSStringFromClass([self class]), NSStringFromSelector(sel));
    return handler;
}

@end

@implementation NSObject (UIAccessibilitySafeCategory)

- (void)handleFailoversForClassNamed:(NSString *)className {
    Class target = NSClassFromString(className);
    if (target == Nil) {
        NSLog(@"UIAccessibility Error adding failover class %@.  Unknown target class: %@",
              NSStringFromClass([self class]), className);
        return;
    }
    _ensureSafeCategoryTables();
    CFDictionarySetValue(sFailoverHandlers, target, self);

    Method resolve = class_getClassMethod(target, @selector(resolveClassMethod:));
    if (resolve != NULL) {
        IMP failoverImp = method_getImplementation(
            class_getClassMethod([UIAccessibilitySafeCategory__NSObject self], @selector(resolveClassMethod:)));
        IMP originalImp = method_getImplementation(resolve);
        if (!class_addMethod(object_getClass(target), @selector(resolveClassMethod:), failoverImp, method_getTypeEncoding(resolve))) {
            method_setImplementation(resolve, failoverImp);
        }
        SEL alias = NSSelectorFromString(@"__original_resolveClassMethod:");
        if (!class_addMethod(object_getClass(target), alias, originalImp, method_getTypeEncoding(resolve))) {
            NSLog(@"UIAccessibility Error adding %@: %@ %s:%d", NSStringFromClass(target), NSStringFromSelector(alias),
                  UIA_SAFE_CATEGORY_FILE, 0x113);
        }
    }

    Method forward = class_getInstanceMethod(target, @selector(forwardingTargetForSelector:));
    if (forward != NULL) {
        SEL forwardSel = method_getName(forward);
        IMP failoverImp = method_getImplementation(
            class_getInstanceMethod([UIAccessibilitySafeCategory__NSObject self], forwardSel));
        IMP originalImp = method_getImplementation(forward);
        if (!class_addMethod(target, forwardSel, failoverImp, method_getTypeEncoding(forward))) {
            method_setImplementation(forward, failoverImp);
        }
        SEL alias = NSSelectorFromString(@"__original_forwardingTargetForSelector:");
        if (!class_addMethod(target, alias, originalImp, method_getTypeEncoding(forward))) {
            NSLog(@"UIAccessibility Error adding %@: %@ %s:%d", NSStringFromClass(target), NSStringFromSelector(alias),
                  UIA_SAFE_CATEGORY_FILE, 0x129);
        }
    }
}

- (id)safeValueForKeyPath:(NSString *)keyPath {
    id value = nil;
    @try {
        value = [self valueForKeyPath:keyPath];
    } @catch (NSException *exception) {
        /* As on the 3GS: only NSExceptions are caught (anything else propagates), logged, nil returned. */
        NSLog(@"UIAccessibility Error (%@) Undefined key path: %@, for class %@", [exception name], keyPath,
              NSStringFromClass([self class]));
        value = nil;
    }
    return value;
}

- (id)safeValueForKey:(NSString *)key {
    id value = nil;
    @try {
        value = [self valueForKey:key];
    } @catch (NSException *exception) {
        NSLog(@"UIAccessibility Error (%@): Undefined key: %@, for class %@ %s:%d", [exception name], key,
              NSStringFromClass([self class]), UIA_SAFE_CATEGORY_FILE, 0xd9);
        value = nil;
    }
    return value;
}

@end

void UIAccessibilityInstallSafeCategory(NSString *categoryClassName) {
    Class category = NSClassFromString(categoryClassName);
    if (category == Nil) {
        NSString *reason = [NSString stringWithFormat:@"UIAccessibility Error installing safe category %@.", categoryClassName];
        [NSException raise:@"Error installing category" format:@"%@", reason];
        return;
    }
    [category performSelector:@selector(_initializeSafeCategory)];
}

void UIAccessibilitySetObjectIvarForKey(CFTypeRef value, const void *key) {
    if (sInternalIvars == NULL) {
        sInternalIvars = CFDictionaryCreateMutable(kCFAllocatorDefault, 0, NULL, &kCFTypeDictionaryValueCallBacks);
    }
    if (value == NULL) {
        CFDictionaryRemoveValue(sInternalIvars, key);
    } else {
        CFDictionarySetValue(sInternalIvars, key, value);
    }
}

void *UIAccessibilitySymbolWithName(CFStringRef name) {
    _ensureSafeCategoryTables();
    void *symbol = (void *)CFDictionaryGetValue(sSymbols, name);
    if (symbol == NULL) {
        const char *cName = [(NSString *)name UTF8String];
        /* The 3GS code first passes the literal handle 8 (not an RTLD_* constant, so dyld rejects
         * it and returns NULL), then falls back to RTLD_DEFAULT. Kept as written. */
        symbol = dlsym((void *)8, cName);
        if (symbol == NULL) {
            symbol = dlsym(RTLD_DEFAULT, cName);
            if (symbol == NULL) {
                NSLog(@"UIAccessibility Error locating symbol %@", (NSString *)name);
                symbol = (void *)1;
            }
        }
        CFDictionarySetValue(sSymbols, name, symbol);
    }
    return (symbol == (void *)1) ? NULL : symbol;
}

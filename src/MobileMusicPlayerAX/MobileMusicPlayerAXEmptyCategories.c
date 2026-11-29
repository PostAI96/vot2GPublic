/* VOT2G: TableViewControllerAccessibility (SafeCategory) has no methods on the 3GS. gcc 4.2 still
 * emitted its metadata, but clang drops an empty @implementation X (Category) entirely, which would
 * leave it out of the ObjC metadata (m3_parity.py compares category lists). It is written out here by
 * hand in the 3GS layout (objc4 category_t: name, cls, instanceMethods, classMethods, protocols,
 * instanceProperties, the last four NULL) and listed in __objc_catlist like the compiler's own, as
 * UIKit.axbundle's UIKAXEmptyCategories.c does. At run time it attaches nothing, exactly as on the 3GS.
 * The class itself comes from APPAX_DEFINE_SAFE_CATEGORY(TableViewControllerAccessibility, ...) in
 * MobileMusicPlayerAXCategories.m. */

struct appax_category_t {
    const char *name;
    void *cls;
    void *instanceMethods;
    void *classMethods;
    void *protocols;
    void *instanceProperties;
};

extern char appax_TableViewControllerAccessibility_class __asm__("_OBJC_CLASS_$_TableViewControllerAccessibility");

static const char appax_SafeCategory_name[] __attribute__((section("__TEXT,__objc_classname,cstring_literals"))) =
    "SafeCategory";

static struct appax_category_t appax_TableViewControllerAccessibility_SafeCategory
    __attribute__((section("__DATA,__objc_const"), used)) = {
        appax_SafeCategory_name, &appax_TableViewControllerAccessibility_class, 0, 0, 0, 0};

static struct appax_category_t *appax_catlist[]
    __attribute__((section("__DATA,__objc_catlist,regular,no_dead_strip"), used)) = {
        &appax_TableViewControllerAccessibility_SafeCategory};

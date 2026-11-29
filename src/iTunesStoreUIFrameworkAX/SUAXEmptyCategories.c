/* VOT2G: SUCellConfigurationAccessibility (SafeCategory) has no methods on the 3GS; clang drops an
 * empty @implementation X (Category), so its category_t (objc4 layout) and __objc_catlist entry are
 * written by hand, as in src/UIKitAX/UIKAXEmptyCategories.c. It attaches nothing at run time. */

struct suax_category_t {
    const char *name;
    void *cls;
    void *instanceMethods;
    void *classMethods;
    void *protocols;
    void *instanceProperties;
};

extern char suax_SUCellConfigurationAccessibility_class __asm__("_OBJC_CLASS_$_SUCellConfigurationAccessibility");

static const char suax_SafeCategory_name[] __attribute__((section("__TEXT,__objc_classname,cstring_literals"))) =
    "SafeCategory";

static struct suax_category_t suax_SUCellConfigurationAccessibility_SafeCategory
    __attribute__((section("__DATA,__objc_const"), used)) = {
        suax_SafeCategory_name, &suax_SUCellConfigurationAccessibility_class, 0, 0, 0, 0};

static struct suax_category_t *suax_catlist[]
    __attribute__((section("__DATA,__objc_catlist,regular,no_dead_strip"), used)) = {
        &suax_SUCellConfigurationAccessibility_SafeCategory};

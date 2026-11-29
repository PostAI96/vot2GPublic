/* VOT2G: MapsMKMapViewAccessibility (SafeCategory) has no methods on the 3GS; clang drops an
 * empty @implementation X (Category), so its category_t (objc4 layout) and __objc_catlist entry are
 * written by hand, as in src/UIKitAX/UIKAXEmptyCategories.c. It attaches nothing at run time. */

struct mapsax_category_t {
    const char *name;
    void *cls;
    void *instanceMethods;
    void *classMethods;
    void *protocols;
    void *instanceProperties;
};

extern char mapsax_MapsMKMapViewAccessibility_class __asm__("_OBJC_CLASS_$_MapsMKMapViewAccessibility");

static const char mapsax_SafeCategory_name[] __attribute__((section("__TEXT,__objc_classname,cstring_literals"))) =
    "SafeCategory";

static struct mapsax_category_t mapsax_MapsMKMapViewAccessibility_SafeCategory
    __attribute__((section("__DATA,__objc_const"), used)) = {
        mapsax_SafeCategory_name, &mapsax_MapsMKMapViewAccessibility_class, 0, 0, 0, 0};

static struct mapsax_category_t *mapsax_catlist[]
    __attribute__((section("__DATA,__objc_catlist,regular,no_dead_strip"), used)) = {
        &mapsax_MapsMKMapViewAccessibility_SafeCategory};

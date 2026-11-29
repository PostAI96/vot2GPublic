/* VOT2G: MKMapViewAccessibility (SafeCategory) and MKPinAnnotationViewAccessibility (SafeCategory)
 * have no methods on the 3GS. clang drops an empty @implementation X (Category) entirely, so their
 * category_t (objc4 layout: name, cls, four NULL lists) and __objc_catlist entries are written by hand,
 * as UIKit.axbundle does in src/UIKitAX/UIKAXEmptyCategories.c. An empty category attaches nothing at
 * run time, exactly as on the 3GS. The classes come from MapKitFrameworkAX.m. */

struct mkax_category_t {
    const char *name;
    void *cls;
    void *instanceMethods;
    void *classMethods;
    void *protocols;
    void *instanceProperties;
};

extern char mkax_MKMapViewAccessibility_class __asm__("_OBJC_CLASS_$_MKMapViewAccessibility");
extern char mkax_MKPinAnnotationViewAccessibility_class __asm__("_OBJC_CLASS_$_MKPinAnnotationViewAccessibility");

static const char mkax_SafeCategory_name[] __attribute__((section("__TEXT,__objc_classname,cstring_literals"))) =
    "SafeCategory";

static struct mkax_category_t mkax_MKMapViewAccessibility_SafeCategory
    __attribute__((section("__DATA,__objc_const"), used)) = {
        mkax_SafeCategory_name, &mkax_MKMapViewAccessibility_class, 0, 0, 0, 0};

static struct mkax_category_t mkax_MKPinAnnotationViewAccessibility_SafeCategory
    __attribute__((section("__DATA,__objc_const"), used)) = {
        mkax_SafeCategory_name, &mkax_MKPinAnnotationViewAccessibility_class, 0, 0, 0, 0};

static struct mkax_category_t *mkax_catlist[]
    __attribute__((section("__DATA,__objc_catlist,regular,no_dead_strip"), used)) = {
        &mkax_MKMapViewAccessibility_SafeCategory, &mkax_MKPinAnnotationViewAccessibility_SafeCategory};

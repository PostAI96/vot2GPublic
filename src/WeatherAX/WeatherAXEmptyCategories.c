/* VOT2G: WeatherWindowAccessibility (SafeCategory) has no methods on the 3GS. gcc 4.2 still
 * emitted its metadata, but clang drops an empty @implementation X (Category) entirely, which would
 * leave it out of the ObjC metadata (m3_parity.py compares category lists). It is written out here by
 * hand in the 3GS layout (objc4 category_t: name, cls, instanceMethods, classMethods, protocols,
 * instanceProperties, the last four NULL) and listed in __objc_catlist like the compiler's own, as
 * UIKit.axbundle's UIKAXEmptyCategories.c does. At run time it attaches nothing, exactly as on the 3GS.
 * The class itself comes from the WeatherWindowAccessibility class pair in
 * WeatherAXControls.m. */

struct wxax_category_t {
    const char *name;
    void *cls;
    void *instanceMethods;
    void *classMethods;
    void *protocols;
    void *instanceProperties;
};

extern char wxax_WeatherWindowAccessibility_class __asm__("_OBJC_CLASS_$_WeatherWindowAccessibility");

static const char wxax_SafeCategory_name[] __attribute__((section("__TEXT,__objc_classname,cstring_literals"))) =
    "SafeCategory";

static struct wxax_category_t wxax_WeatherWindowAccessibility_SafeCategory
    __attribute__((section("__DATA,__objc_const"), used)) = {
        wxax_SafeCategory_name, &wxax_WeatherWindowAccessibility_class, 0, 0, 0, 0};

static struct wxax_category_t *wxax_catlist[]
    __attribute__((section("__DATA,__objc_catlist,regular,no_dead_strip"), used)) = {
        &wxax_WeatherWindowAccessibility_SafeCategory};

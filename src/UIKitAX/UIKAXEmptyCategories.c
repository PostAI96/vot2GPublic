/* VOT2G: categories that have no methods on the 3GS. gcc 4.2 still emitted their metadata, but
 * clang drops an empty @implementation X (Category) entirely, which would leave them out of the ObjC
 * metadata (m3_parity.py compares category lists). They are written out here by hand in the 3GS
 * layout (objc4 category_t: name, cls, instanceMethods, classMethods, protocols, instanceProperties,
 * the last four NULL), listed in __objc_catlist like the compiler's own. At run time an empty
 * category attaches nothing, exactly as on the 3GS. The class itself comes from the
 * UIKAX_DEFINE_SAFE_CATEGORY of the same name in the family file. */

struct uikax_category_t {
    const char *name;
    void *cls;
    void *instanceMethods;
    void *classMethods;
    void *protocols;
    void *instanceProperties;
};

/* UITabBarControllerAccessibility (SafeCategory): installed on UITabBarController, no methods. */
extern char uikax_UITabBarControllerAccessibility_class __asm__("_OBJC_CLASS_$_UITabBarControllerAccessibility");
/* Milestone 6: UITableViewControllerAccessibility (SafeCategory), installed on UITableViewController
 * (class pair in UIKAXTableViews.m), and UIImageAndTextTableCell (UIImageAndTextTableCellAccessibility),
 * a plain category on UIKit's class (bound to UIKit's _OBJC_CLASS_$_UIImageAndTextTableCell). Neither
 * has methods on the 3GS. */
extern char uikax_UITableViewControllerAccessibility_class __asm__("_OBJC_CLASS_$_UITableViewControllerAccessibility");
extern char uikax_UIImageAndTextTableCell_class __asm__("_OBJC_CLASS_$_UIImageAndTextTableCell");

static const char uikax_SafeCategory_name[] __attribute__((section("__TEXT,__objc_classname,cstring_literals"))) =
    "SafeCategory";

static struct uikax_category_t uikax_UITabBarControllerAccessibility_SafeCategory
    __attribute__((section("__DATA,__objc_const"), used)) = {
        uikax_SafeCategory_name, &uikax_UITabBarControllerAccessibility_class, 0, 0, 0, 0};

static const char uikax_UIImageAndTextTableCellAccessibility_name[]
    __attribute__((section("__TEXT,__objc_classname,cstring_literals"))) = "UIImageAndTextTableCellAccessibility";

static struct uikax_category_t uikax_UITableViewControllerAccessibility_SafeCategory
    __attribute__((section("__DATA,__objc_const"), used)) = {
        uikax_SafeCategory_name, &uikax_UITableViewControllerAccessibility_class, 0, 0, 0, 0};

static struct uikax_category_t uikax_UIImageAndTextTableCell_UIImageAndTextTableCellAccessibility
    __attribute__((section("__DATA,__objc_const"), used)) = {
        uikax_UIImageAndTextTableCellAccessibility_name, &uikax_UIImageAndTextTableCell_class, 0, 0, 0, 0};

static struct uikax_category_t *uikax_catlist[]
    __attribute__((section("__DATA,__objc_catlist,regular,no_dead_strip"), used)) = {
        &uikax_UITabBarControllerAccessibility_SafeCategory, &uikax_UITableViewControllerAccessibility_SafeCategory,
        &uikax_UIImageAndTextTableCell_UIImageAndTextTableCellAccessibility};

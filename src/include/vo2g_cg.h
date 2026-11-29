#ifndef VO2G_CG_H
#define VO2G_CG_H

#include "vo2g_cf.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef float CGFloat;

typedef struct CGPoint {
    CGFloat x;
    CGFloat y;
} CGPoint;

typedef struct CGSize {
    CGFloat width;
    CGFloat height;
} CGSize;

typedef struct CGRect {
    CGPoint origin;
    CGSize size;
} CGRect;

static inline CGPoint CGPointMake(CGFloat x, CGFloat y) {
    CGPoint p;
    p.x = x;
    p.y = y;
    return p;
}

static inline CGSize CGSizeMake(CGFloat width, CGFloat height) {
    CGSize s;
    s.width = width;
    s.height = height;
    return s;
}

static inline CGRect CGRectMake(CGFloat x, CGFloat y, CGFloat width, CGFloat height) {
    CGRect r;
    r.origin.x = x;
    r.origin.y = y;
    r.size.width = width;
    r.size.height = height;
    return r;
}

extern const CGPoint CGPointZero;
extern const CGRect CGRectZero;

extern bool CGRectContainsPoint(CGRect rect, CGPoint point);
extern bool CGRectEqualToRect(CGRect rect1, CGRect rect2);
extern CGFloat CGRectGetMidX(CGRect rect);
extern CGFloat CGRectGetMidY(CGRect rect);
extern CGRect CGRectInset(CGRect rect, CGFloat dx, CGFloat dy);
extern bool CGRectIntersectsRect(CGRect rect1, CGRect rect2);
extern bool CGRectIsEmpty(CGRect rect);
extern CGRect CGRectUnion(CGRect r1, CGRect r2);

/* CGColor / CGColorSpace (CoreGraphics, 3.1.3) */
typedef struct CGColor *CGColorRef;
typedef struct CGColorSpace *CGColorSpaceRef;

typedef int32_t CGColorSpaceModel;
enum {
    kCGColorSpaceModelUnknown = -1,
    kCGColorSpaceModelMonochrome = 0,
    kCGColorSpaceModelRGB = 1,
    kCGColorSpaceModelCMYK = 2
};

extern CFTypeID CGColorGetTypeID(void);
extern CGColorRef CGColorCreate(CGColorSpaceRef space, const CGFloat components[]);
extern CGColorSpaceRef CGColorGetColorSpace(CGColorRef color);
extern size_t CGColorGetNumberOfComponents(CGColorRef color);
extern const CGFloat *CGColorGetComponents(CGColorRef color);

extern CGColorSpaceRef CGColorSpaceCreateDeviceGray(void);
extern CGColorSpaceRef CGColorSpaceCreateDeviceRGB(void);
extern CGColorSpaceRef CGColorSpaceCreateDeviceCMYK(void);
extern CGColorSpaceModel CGColorSpaceGetColorSpaceModel(CGColorSpaceRef space);

#ifdef __cplusplus
}
#endif

#endif /* VO2G_CG_H */

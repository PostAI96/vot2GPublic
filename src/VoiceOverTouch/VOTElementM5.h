/* Milestone 5: the rest of SCRCUIElement's and VOTElement's methods (3GS vot.h), declared as class
 * extensions so that the main @implementation in VOTElement.m can define them. Included at the end
 * of VOTInternal.h, so every vot source sees them. Owned by the VOTElement/SCRCUIElement port.
 *
 * Every signature is the 3GS one (analysis/headers_3gs/vot.h lines 8-29 and 313-442); the C types
 * are chosen so that clang reproduces the 3GS type encodings (int = i, unsigned long = L,
 * unsigned long long = Q, BOOL = c, float = f, CGPoint/CGSize/CGRect/NSRange by value).
 * The 3GS declares 6 class + 44 instance methods on SCRCUIElement and 2 class + 63 instance
 * methods on VOTElement; VOTInternal.h already declares the M4 ones (not repeated here).
 *
 * VOT2G: the 3GS adds no property or ivar in M5, so both instance sizes stay 17 and 8. */
#ifndef VOT_ELEMENT_M5_H
#define VOT_ELEMENT_M5_H
#ifdef __OBJC__

/* vot.h line 8: what SCRCUIElement adopts. Required methods, exactly as the 3GS lists them. */
@protocol UIElementProtocol
+ (id)uiElementAtCoordinate:(CGPoint)point;
- (id)previousElementsWithCount:(unsigned long)count;
- (id)nextElementsWithCount:(unsigned long)count;
- (void)updateCache:(int)attribute;
- (void)disableCache;
- (void)enableCache;
- (BOOL)performAXAction:(int)action withValue:(id)value;
- (BOOL)performAXAction:(int)action;
- (id)uiElementsWithAttribute:(int)attribute;
- (id)objectWithAXAttribute:(int)attribute;
- (NSRange)rangeWithAXAttribute:(int)attribute;
- (CGPoint)pointWithAXAttribute:(int)attribute;
- (CGRect)rectWithAXAttribute:(int)attribute;
- (id)numberWithAXAttribute:(int)attribute;
- (BOOL)boolWithAXAttribute:(int)attribute;
- (id)stringWithAXAttribute:(int)attribute;
- (id)arrayWithAXAttribute:(int)attribute;
- (BOOL)isValidForApplication:(id)application;
- (BOOL)isValid;
@end

/* ---- SCRCUIElement: the 35 methods M4 left out, and the protocol ---- */
@interface SCRCUIElement () <UIElementProtocol>
+ (id)uiApplicationAtCoordinate:(CGPoint)point;
+ (id)uiElementAtCoordinate:(CGPoint)point;
- (void)setAXAttribute:(int)attribute withObject:(id)object;
- (void)setAXAttribute:(int)attribute withArray:(id)array;
- (void)setAXAttribute:(int)attribute withUIElementArray:(id)elements;
- (void)setAXAttribute:(int)attribute withUIElement:(id)element;
- (void)setAXAttribute:(int)attribute withRange:(NSRange)range;
- (void)setAXAttribute:(int)attribute withSize:(CGSize)size;
- (void)setAXAttribute:(int)attribute withPoint:(CGPoint)point;
- (void)setAXAttribute:(int)attribute withNumber:(id)number;
- (void)setAXAttribute:(int)attribute withFloat:(float)value;
- (void)setAXAttribute:(int)attribute withLong:(long)value;
- (void)setAXAttribute:(int)attribute withString:(id)string;
- (void)setAXAttribute:(int)attribute withBOOL:(BOOL)value;
- (id)_elementsWithParameter:(int)parameter andCount:(unsigned long)count;
- (id)valueArrayWithAXAttributes:(CFArrayRef)attributes;
- (id)objectWithAXAttribute:(int)attribute parameter:(void *)parameter;
- (void *)modifyStaticCacheValue:(void *)value;
- (void)setAXElement:(AXUIElementRef)element;
- (AXUIElementRef)axElement;
- (AXUIElementRef)_axElementForIsEqual;
- (BOOL)isEqual:(id)object;
- (unsigned int)hash;
@end

/* ---- VOTElement: the 60 methods M4 left out ---- */
@interface VOTElement ()
+ (id)elementWithUIElement:(id)uiElement;
- (id)description;
- (int)currentCallState;
- (BOOL)isVoiceControlRunning;
- (BOOL)isSystemLocked;
- (void)startStopToggle;
- (id)typingCandidateElements;
- (BOOL)isSafari;
- (BOOL)isMobilePhone;
- (BOOL)isSpringBoard;
- (id)bundleIdentifier;
- (id)summaryElement;
- (void)setSelectedTextRange:(NSRange)range;
- (NSRange)selectedTextRange;
- (id)firstElementInApplication;
- (id)firstResponderElement;
- (id)scrollStatus;
- (void)scrollLeftPage;
- (void)scrollRightPage;
- (void)scrollDownPage;
- (void)scrollUpPage;
- (void)performSimpleTap;
- (CGPoint)_elementFrameLocation:(int)location;
- (void)performTextOperation:(id)operation;
- (id)textOperations;
- (void)zoomOutAtLocation:(CGPoint)location;
- (void)zoomInAtLocation:(CGPoint)location;
- (void)decrementAction;
- (void)setGesturePracticeInfo:(id)info;
- (void)incrementAction;
- (void)scrollToElement;
- (unsigned long long)traits;
- (BOOL)doesHaveTraits:(unsigned long long)traits;
- (id)elementsInDirection:(int)direction withCount:(unsigned long)count;
- (void)updateTraits;
- (void)updateValue;
- (void)updateCenterPoint;
- (void)updateLabel;
- (void)updateFrame;
- (void)updateCache;
- (BOOL)isEqual:(id)object;
- (id)instructions;
- (id)hint;
- (id)label;
- (id)value;
- (CGRect)gesturePracticeRegion;
- (CGRect)frame;
- (CGPoint)centerPoint;
- (id)language;
- (id)uiElement;
- (id)axInspectorInfo;
- (void)addTextualInformationToRequest:(id)request options:(int)options;
- (void)_applyTraitsToRequest:(id)request options:(int)options;
- (void)_applyValueToRequest:(id)request;
- (void)_applyLabelToRequest:(id)request;
- (void)_applyAttributesFromText:(id)text toRequest:(id)request;
- (BOOL)isValidForApplication:(id)application;
- (id)arrayOfTraitsAsStrings;
- (id)initApplicationWithPosition:(CGPoint)position;
- (id)initWithPosition:(CGPoint)position;
@end

#endif /* __OBJC__ */
#endif /* VOT_ELEMENT_M5_H */

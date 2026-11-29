#include "ASInternal.h"

/* A non-selectable explanation cell: an optional bold one-line header over centred, wrapped body
 * text, both read from the specifier's "headerLabel"/"contentLabel" keys in its "table". */
@implementation AXHeaderValueCell

- (void)drawTitleInRect:(CGRect)rect selected:(BOOL)selected {
    /* The labels carry the text; PSTableCell must not draw its own title. */
    (void)rect;
    (void)selected;
}

- (id)initWithFrame:(CGRect)frame specifier:(PSSpecifier *)specifier {
    self = [super initWithFrame:frame specifier:specifier];
    if (self == nil) {
        return nil;
    }

    CGFloat width = frame.size.width * AS_CELL_WIDTH_FRACTION;
    CGFloat x = (frame.size.width - width) * 0.5f;

    NSString *header = accessibilitySettingLocalizedStringForKey([specifier propertyForKey:@"headerLabel"], [specifier propertyForKey:@"table"]);
    NSString *content = accessibilitySettingLocalizedStringForKey([specifier propertyForKey:@"contentLabel"], [specifier propertyForKey:@"table"]);
    header = [header stringByReplacingOccurrencesOfString:AS_NEWLINE withString:AS_EMPTY];

    CGRect headerFrame = CGRectZero;
    if ([header length] != 0) {
        headerFrame = CGRectMake(x, 0.0f, width, AS_LABEL_HEIGHT);
        _headerLabel = [[UILabel alloc] initWithFrame:headerFrame];
        [_headerLabel setOpaque:NO];
        [_headerLabel setFont:[UIFont boldSystemFontOfSize:AS_LABEL_FONT_SIZE]];
        [_headerLabel setColor:[UIColor blackColor]];
        [_headerLabel setShadowColor:[UIColor whiteColor]];
        [_headerLabel setShadowOffset:CGSizeMake(0.0f, 1.0f)];
        [_headerLabel setNumberOfLines:1];
        [_headerLabel setBackgroundColor:nil];
        [_headerLabel setText:header];
        [_headerLabel setTextAlignment:1];
        [self addSubview:_headerLabel];
        [_headerLabel release];
    }

    _contentLabel = [[UILabel alloc] initWithFrame:CGRectMake(x, CGRectGetMaxY(headerFrame), width, AS_LABEL_HEIGHT)];
    [_contentLabel setOpaque:NO];
    [_contentLabel setFont:[UIFont systemFontOfSize:AS_LABEL_FONT_SIZE]];
    [_contentLabel setColor:[UIColor blackColor]];
    [_contentLabel setShadowColor:[UIColor whiteColor]];
    [_contentLabel setShadowOffset:CGSizeMake(0.0f, 1.0f)];
    [_contentLabel setNumberOfLines:0];
    [_contentLabel setBackgroundColor:nil];
    [_contentLabel setText:content];
    [_contentLabel setTextAlignment:1];
    [self addSubview:_contentLabel];
    [_contentLabel release];

    /* Grow the body label to fit its wrapped text. */
    CGRect contentFrame = [_contentLabel frame];
    CGSize fitted = [_contentLabel sizeThatFits:contentFrame.size];
    if (contentFrame.size.height < fitted.height) {
        CGRect grown = [_contentLabel frame];
        grown.size.height = fitted.height;
        [_contentLabel setFrame:grown];
    }

    [self setDrawsBackground:NO];
    [self setCellOutline:NO];
    return self;
}

@end

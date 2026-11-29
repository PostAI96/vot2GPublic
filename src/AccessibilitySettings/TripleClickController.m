#include "ASInternal.h"

/* "Triple-click Home" radio list: Off, Toggle VoiceOver, Toggle White on Black, Ask. Row 0 is the
 * group header, so the checked row equals the libAccessibility option value 0..3. */
@implementation TripleClickController

- (void)listItemSelected:(UIPreferencesTableCell *)cell {
    [_selectedCell setChecked:NO];
    [_selectedCell release];
    [cell retain];
    _selectedCell = cell;
    [cell setChecked:YES];

    int group;
    int row;
    [_table getGroup:&group row:&row ofPreferencesTableCell:cell];
    row += 1;
    _selectedRow = row;

    PSSpecifier *spec = ((NSUInteger)row < [_specifiers count]) ? [_specifiers objectAtIndex:(NSUInteger)row] : nil;
    NSString *choice = [spec propertyForKey:@"tripleClickOption"];

    int32_t option = 0;
    if (![choice isEqualToString:@"off"] && choice != nil) {
        if ([choice isEqualToString:@"voiceover"]) {
            option = 1;
        } else if ([choice isEqualToString:@"whiteonblack"]) {
            option = 2;
        } else if ([choice isEqualToString:@"ask"]) {
            option = 3;
        }
    }
    _AXSSetTripleClickOption(option);
}

- (id)table:(UIPreferencesTable *)table cellForRow:(int)row column:(id)column {
    UIPreferencesTableCell *cell = [super table:table cellForRow:row column:column];
    if ([cell tag] == 3) {
        [cell setAction:@selector(listItemSelected:)];
        [cell setTarget:self];
    }
    return cell;
}

- (BOOL)preferencesTable:(UIPreferencesTable *)table isRow:(int)row checkedInRadioGroup:(int)group {
    (void)table;
    (void)group;
    return (_selectedRow == row) ? YES : NO;
}

- (BOOL)preferencesTable:(UIPreferencesTable *)table isRadioGroup:(int)group {
    (void)table;
    (void)group;
    return YES;
}

- (void)dealloc {
    [_selectedCell release];
    [super dealloc];
}

- (NSArray *)specifiers {
    if (_specifiers == nil) {
        _specifiers = [[self loadSpecifiersFromPlistName:AS_TABLE_TRIPLECLICK target:self] retain];
    }
    int32_t option = _AXSTripleClickOption();
    if (option == 2 || option == 3 || option == 1) {
        _selectedRow = option;
    } else {
        _selectedRow = 0;
    }
    return _specifiers;
}

@end

#include "ScreenReaderCore.h"

static SCRCArgumentParser *__Parser = nil;

static void __SCRCArgumentParserShowHelp(void) {
    [__Parser _displayHelp:nil];
}

__attribute__((visibility("hidden")))
@interface SCRCArgumentHolderPrivate : NSObject {
@public
    NSNumber *option;
    NSString *argument;
    id target;
    SEL action;
    NSString *argumentDescription;
    BOOL isRequired;
}
@end

@implementation SCRCArgumentHolderPrivate
@end

__attribute__((visibility("hidden")))
@interface SCRCArgumentHolder : NSObject {
@public
    SCRCArgumentHolderPrivate *_private;
}
- (id)init;
- (void)dealloc;
- (void)setOption:(NSNumber *)option;
- (NSNumber *)option;
- (void)setArgument:(NSString *)argument;
- (NSString *)argument;
- (void)setTarget:(id)target;
- (id)target;
- (void)setAction:(SEL)action;
- (SEL)action;
- (void)setArgumentDescription:(NSString *)desc;
- (NSString *)argumentDescription;
- (void)setIsRequired:(BOOL)required;
- (BOOL)isRequired;
- (BOOL)process;
- (BOOL)isEqual:(id)object;
- (NSUInteger)hash;
- (NSComparisonResult)compare:(id)other;
@end

@implementation SCRCArgumentHolder

- (id)init {
    self = [super init];
    if (self) {
        _private = [[SCRCArgumentHolderPrivate allocWithZone:NULL] init];
        [self setOption:nil];
        [self setArgument:nil];
        [self setTarget:nil];
        [self setAction:NULL];
        [self setArgumentDescription:nil];
        [self setIsRequired:NO];
    }
    return self;
}

- (void)dealloc {
    [_private->option release];
    [_private->argument release];
    [_private->argumentDescription release];
    [_private release];
    [super dealloc];
}

- (void)setOption:(NSNumber *)option {
    [option retain];
    [_private->option release];
    _private->option = option;
}

- (NSNumber *)option {
    return _private->option;
}

- (void)setArgument:(NSString *)argument {
    [argument retain];
    [_private->argument release];
    if (argument == nil) {
        argument = @"";
    }
    _private->argument = argument;
}

- (NSString *)argument {
    return _private->argument;
}

- (void)setTarget:(id)target {
    _private->target = target;
}

- (id)target {
    return _private->target;
}

- (void)setAction:(SEL)action {
    _private->action = action;
}

- (SEL)action {
    return _private->action;
}

- (void)setArgumentDescription:(NSString *)desc {
    [desc retain];
    [_private->argumentDescription release];
    if (desc == nil) {
        desc = @"";
    }
    _private->argumentDescription = desc;
}

- (NSString *)argumentDescription {
    return _private->argumentDescription;
}

- (void)setIsRequired:(BOOL)required {
    _private->isRequired = required;
}

- (BOOL)isRequired {
    return _private->isRequired;
}

- (BOOL)process {
    if (_private->target == nil || _private->action == NULL) {
        return [[NSNumber numberWithBool:!_private->isRequired] boolValue];
    }
    id ret = [_private->target performSelector:_private->action withObject:_private->argument];
    return [ret boolValue];
}

- (BOOL)isEqual:(id)object {
    return ([[object option] charValue] == [_private->option charValue]);
}

- (NSUInteger)hash {
    return (NSUInteger)(signed char)[_private->option charValue];
}

- (NSComparisonResult)compare:(id)other {
    return [[_private->option stringValue] compare:[[other option] stringValue] options:NSCaseInsensitiveSearch];
}

@end

void SCRCArgumentParserRunWithClassName(int argc, const char **argv, const char *className) {
    void *pool = NSPushAutoreleasePool(NULL);
    Class cls = NSClassFromString([NSString stringWithUTF8String:className]);
    __Parser = [[cls allocWithZone:NULL] initWithArgc:argc argv:argv];
    if (![__Parser parse]) {
        [__Parser release];
        __Parser = nil;
        NSPopAutoreleasePool(pool);
        exit(1);
    }
    NSPopAutoreleasePool(pool);
    void *pool2 = NSPushAutoreleasePool(NULL);
    NSPopAutoreleasePool(pool2);
    void *pool3 = NSPushAutoreleasePool(NULL);
    int status = [__Parser run];
    NSPopAutoreleasePool(pool3);
    [__Parser release];
    __Parser = nil;
    exit(status);
}

@implementation SCRCArgumentSubcommand

+ (id)subcommandWithName:(NSString *)name {
    return [[[SCRCArgumentSubcommand allocWithZone:NULL] initWithName:name] autorelease];
}

- (id)initWithName:(NSString *)name {
    self = [super init];
    if (self) {
        _subcommandName = [name retain];
        _optionArray = [[NSMutableArray allocWithZone:NULL] init];
        [self addOptions];
    }
    return self;
}

- (void)dealloc {
    [_subcommandName release];
    [_optionArray release];
    [super dealloc];
}

- (void)addOptions {
}

- (void)addOption:(NSNumber *)option argument:(NSString *)argument target:(id)target action:(SEL)action argumentDescription:(NSString *)description required:(BOOL)required {
    SCRCArgumentHolder *holder = [[SCRCArgumentHolder allocWithZone:NULL] init];
    [holder setOption:option];
    [holder setArgument:argument];
    [holder setTarget:target];
    [holder setAction:action];
    [holder setArgumentDescription:description];
    [holder setIsRequired:required];

    NSUInteger idx = [_optionArray indexOfObject:holder];
    if (idx != NSNotFound) {
        [_optionArray removeObjectAtIndex:idx];
    }
    [_optionArray addObject:holder];
    [holder release];
}

- (NSArray *)optionArray {
    return _optionArray;
}

- (NSString *)subcommandName {
    return _subcommandName;
}

- (BOOL)isEqual:(id)object {
    if ([object isKindOfClass:[NSString class]]) {
        return [object isEqualToString:_subcommandName];
    }
    return [super isEqual:object];
}

- (NSUInteger)hash {
    return [_subcommandName hash];
}

- (NSComparisonResult)compare:(id)other {
    return [_subcommandName compare:[other subcommandName] options:NSCaseInsensitiveSearch];
}

- (NSString *)formattedHelpHeader {
    return nil;
}

- (NSString *)formattedHelpFooter {
    return nil;
}

- (int)run {
    return 0;
}

- (void)stop {
}

- (void)showHelp {
    __SCRCArgumentParserShowHelp();
}

@end

@implementation SCRCArgumentParser

+ (NSString *)processIdentifier {
    return nil;
}

+ (NSString *)versionString {
    return nil;
}

+ (NSString *)commandPath {
    if (__Parser == nil) {
        return @"unknown";
    }
    char **av = [__Parser argv];
    return [NSString stringWithUTF8String:av[0]];
}

- (id)initWithArgc:(int)argc argv:(const char **)argv {
    self = [super init];
    if (self) {
        _argc = argc;
        _argv = (char **)malloc((size_t)(argc + 1) * sizeof(char *));
        int i = 0;
        for (i = 0; i < argc; i++) {
            size_t len = strlen(argv[i]);
            _argv[i] = (char *)malloc(len + 1);
            if (_argv[i] != NULL) {
                strlcpy(_argv[i], argv[i], len + 1);
            }
        }
        _argv[i] = NULL;

        if (_argv[0] == NULL || _argc == 0) {
            fwrite("Error: arguments are corrupt.\n", 1, 30, stderr);
            [self autorelease];
            return nil;
        }

        char *slash = strrchr(_argv[0], '/');
        if (slash != NULL) {
            [self setAppName:[NSString stringWithUTF8String:slash + 1]];
        } else {
            [self setAppName:[NSString stringWithUTF8String:_argv[0]]];
        }

        if ([_appName length] == 0) {
            fwrite("Error: cannot derrive name.\n", 1, 28, stderr);
            [self autorelease];
            return nil;
        }

        _subcommandArray = [[NSMutableArray allocWithZone:NULL] init];
        _optionArray = [[NSMutableArray allocWithZone:NULL] initWithCapacity:(NSUInteger)argc];
        _argumentArray = [[NSMutableArray allocWithZone:NULL] initWithCapacity:(NSUInteger)argc];

        [self addOption:[NSNumber numberWithChar:'h']
               argument:nil
                 target:self
                 action:@selector(_displayHelp:)
    argumentDescription:@"Help."
               required:NO];
        [self addOption:[NSNumber numberWithChar:'v']
               argument:nil
                 target:self
                 action:@selector(_displayVersion:)
    argumentDescription:@"Version information."
               required:NO];
    }
    return self;
}

- (void)dealloc {
    if (_argv != NULL) {
        for (int i = 0; _argv[i] != NULL; i++) {
            free(_argv[i]);
        }
        free(_argv);
    }
    [_subcommand release];
    [_subcommandArray release];
    [_argumentArray release];
    [_appName release];
    [super dealloc];
}

- (void)setAppName:(NSString *)name {
    [name retain];
    [_appName release];
    _appName = name;
}

- (NSString *)appName {
    return _appName;
}

- (int)argc {
    return _argc;
}

- (char **)argv {
    return _argv;
}

- (BOOL)isLaunchedAtLogin {
    return _isLaunchedAtLogin;
}

- (NSNumber *)setRunningAtStartup:(id)arg {
    (void)arg;
    _isLaunchedAtLogin = YES;
    return [NSNumber numberWithBool:YES];
}

- (void)addSubcommand:(SCRCArgumentSubcommand *)subcommand {
    if ([_subcommandArray indexOfObject:subcommand] == NSNotFound) {
        [_subcommandArray addObject:subcommand];
    }
}

- (BOOL)parse {
    [_subcommand release];
    _subcommand = nil;

    if (_argc > 1 && _argv[1] != NULL) {
        NSString *firstArg = [NSString stringWithUTF8String:_argv[1]];
        NSUInteger idx = [_subcommandArray indexOfObject:firstArg];
        if (idx != NSNotFound) {
            _subcommand = [[_subcommandArray objectAtIndex:idx] retain];
        }
    }

    NSMutableArray *allOptions = [NSMutableArray arrayWithArray:[self optionArray]];
    if (_subcommand != nil) {
        [allOptions addObjectsFromArray:[_subcommand optionArray]];
    }
    if ([allOptions count] == 0) {
        return YES;
    }

    NSMutableString *optString = [NSMutableString string];
    for (SCRCArgumentHolder *holder in allOptions) {
        if ([holder option] != nil) {
            [optString appendFormat:@"%c", (char)[[holder option] charValue]];
            if ([[holder argument] length] != 0) {
                [optString appendString:@":"];
            }
        }
    }

    if (_subcommand != nil) {
        optind = optind + 1;
    }

    NSMutableArray *optionalParsed = [NSMutableArray array];
    NSMutableArray *requiredParsed = [NSMutableArray array];
    const char *optCStr = [optString UTF8String];

    while (getopt(_argc, _argv, optCStr) != -1) {
        SCRCArgumentHolder *key = [[SCRCArgumentHolder allocWithZone:NULL] init];
        [key setOption:[NSNumber numberWithChar:(char)optopt]];
        NSUInteger idx = [allOptions indexOfObject:key];
        [key release];

        if (idx == NSNotFound) {
            if (_subcommand != nil) {
                fprintf(stderr, "Unknown subcommand: Use %s -h for Help.\n",
                        [[_subcommand subcommandName] UTF8String]);
            } else {
                fwrite("Unknown subcommand: Use -h for Help.\n", 1, 37, stderr);
            }
            return NO;
        }

        SCRCArgumentHolder *matched = [allOptions objectAtIndex:idx];
        if ([[matched argument] length] != 0) {
            if (optarg == NULL) {
                if (_subcommand != nil) {
                    fprintf(stderr, "<%s> argument required.  Use %s -h for Help.\n",
                            [[matched argument] UTF8String],
                            [[_subcommand subcommandName] UTF8String]);
                } else {
                    fprintf(stderr, "<%s> argument required.  Use -h for Help.\n",
                            [[matched argument] UTF8String]);
                }
                return NO;
            }
            [matched setArgument:[NSString stringWithUTF8String:optarg]];
        }

        if ([matched isRequired]) {
            [requiredParsed addObject:matched];
        } else {
            [optionalParsed addObject:matched];
        }
    }

    for (int i = optind; i < _argc; i++) {
        [_argumentArray addObject:[NSString stringWithUTF8String:_argv[i]]];
    }

    for (SCRCArgumentHolder *holder in optionalParsed) {
        if (![holder process]) {
            return NO;
        }
    }
    for (SCRCArgumentHolder *holder in requiredParsed) {
        if (![holder process]) {
            return NO;
        }
    }

    BOOL missing = NO;
    for (SCRCArgumentHolder *holder in allOptions) {
        if (![requiredParsed containsObject:holder] && [holder isRequired]) {
            if (_subcommand != nil) {
                fprintf(stderr, "%s: Error: -%c is a required option for the %s subcommand.\n",
                        [[self appName] UTF8String],
                        (char)[[holder option] charValue],
                        [[_subcommand subcommandName] UTF8String]);
            } else {
                fprintf(stderr, "%s: Error: -%c is a required option.\n",
                        [[self appName] UTF8String],
                        (char)[[holder option] charValue]);
            }
            missing = YES;
        }
    }

    if (missing) {
        if ([_subcommandArray count] > 1) {
            fwrite("Use <subcommand> -h for Help.\n", 1, 30, stderr);
        } else {
            fwrite("Use -h for Help.\n", 1, 17, stderr);
        }
        return NO;
    }

    return YES;
}

- (int)run {
    return [_subcommand run];
}

- (void)stop {
    [_subcommand stop];
}

- (NSNumber *)_displayVersion:(id)arg {
    (void)arg;
    fprintf(stderr, "%s: %s\n",
            [[self appName] UTF8String],
            [[[self class] versionString] UTF8String]);
    return [NSNumber numberWithBool:NO];
}

- (NSNumber *)_displayHelp:(id)arg {
    (void)arg;
    NSString *ver = [[self class] versionString];
    if (ver != nil) {
        fprintf(stdout, "%s\n", [ver UTF8String]);
    }

    NSArray *options = [(_subcommand ? [_subcommand optionArray] : [self optionArray])
                        sortedArrayUsingSelector:@selector(compare:)];

    NSMutableString *usage = [NSMutableString stringWithFormat:@"Usage: "];
    [usage appendString:_appName];
    [usage appendString:@" "];
    if (_subcommand != nil) {
        [usage appendString:[_subcommand subcommandName]];
        [usage appendString:@" "];
    } else {
        [usage appendString:@"<subcommand> "];
    }
    if ([options count] == 0) {
        [usage appendString:@"(with no options)"];
    } else {
        [usage appendString:@"[options...]"];
    }
    fprintf(stdout, "\n%s\n\n", [usage UTF8String]);

    NSString *header = [_subcommand formattedHelpHeader];
    if (header != nil) {
        fprintf(stdout, "%s\n", [header UTF8String]);
    }

    for (SCRCArgumentHolder *holder in options) {
        if ([[holder argument] length] != 0) {
            fprintf(stdout, "  -%c %s -- %s\n",
                    (char)[[holder option] charValue],
                    [[holder argument] UTF8String],
                    [[holder argumentDescription] UTF8String]);
        } else {
            fprintf(stdout, "  -%c -- %s\n",
                    (char)[[holder option] charValue],
                    [[holder argumentDescription] UTF8String]);
        }
    }

    if (_subcommand == nil && [_subcommandArray count] != 0) {
        fwrite("\nAvailable subcommands:\n", 1, 24, stdout);
        NSEnumerator *en = [[_subcommandArray sortedArrayUsingSelector:@selector(compare:)] objectEnumerator];
        SCRCArgumentSubcommand *sub;
        while ((sub = [en nextObject]) != nil) {
            NSString *name = [sub subcommandName];
            if ([name length] != 0) {
                fprintf(stdout, "    %s\n", [name UTF8String]);
            }
        }
    }

    NSString *footer = [_subcommand formattedHelpFooter];
    if (footer != nil) {
        fprintf(stdout, "\n%s\n", [footer UTF8String]);
    }
    fputc('\n', stdout);
    return [NSNumber numberWithBool:NO];
}

@end

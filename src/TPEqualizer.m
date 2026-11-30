#import "TPEqualizer.h"
#import "TPTheme.h"
#import "TPPlayer.h"
#import <QuartzCore/QuartzCore.h>
#include <math.h>

#pragma mark - Settings and presets

static NSString *const kEQOn = @"TPEQOn";
static NSString *const kEQBands = @"TPEQBands";
static NSString *const kEQGains = @"TPEQGains";
static NSString *const kEQPreset = @"TPEQPreset";
static NSString *const kEQUser = @"TPEQUserPresets";

static NSArray *TPNumbers(const float *g, int n) {
    NSMutableArray *a = [NSMutableArray arrayWithCapacity:(NSUInteger)n];
    for (int i = 0; i < n; i++) [a addObject:[NSNumber numberWithFloat:g[i]]];
    return a;
}

// NSNumbers -> floats (missing / odd entries are 0, everything clamped to the gain range).
static void TPFloats(NSArray *a, int n, float *out) {
    for (int i = 0; i < n; i++) {
        float v = 0;
        if (i < (int)[a count] && [[a objectAtIndex:(NSUInteger)i] isKindOfClass:[NSNumber class]])
            v = [[a objectAtIndex:(NSUInteger)i] floatValue];
        if (!(v == v)) v = 0;
        if (v > TP_EQ_MAX_GAIN) v = TP_EQ_MAX_GAIN;
        if (v < -TP_EQ_MAX_GAIN) v = -TP_EQ_MAX_GAIN;
        out[i] = v;
    }
}

@implementation TPEQStore

+ (BOOL)enabled { return [[NSUserDefaults standardUserDefaults] boolForKey:kEQOn]; }
+ (void)setEnabled:(BOOL)on { [[NSUserDefaults standardUserDefaults] setBool:on forKey:kEQOn]; }
+ (int)bands { return [[NSUserDefaults standardUserDefaults] integerForKey:kEQBands] == 10 ? 10 : 5; }

+ (NSArray *)gains {
    float g[TP_EQ_MAX_BANDS];
    int n = [self bands];
    TPFloats([[NSUserDefaults standardUserDefaults] arrayForKey:kEQGains], n, g);
    return TPNumbers(g, n);
}

+ (void)storeFloats:(const float *)g count:(int)n {
    [[NSUserDefaults standardUserDefaults] setObject:TPNumbers(g, n) forKey:kEQGains];
}

+ (void)setGains:(NSArray *)g {
    float f[TP_EQ_MAX_BANDS];
    int n = [self bands];
    TPFloats(g, n, f);
    [self storeFloats:f count:n];
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:kEQPreset];
}

+ (NSString *)presetName { return [[NSUserDefaults standardUserDefaults] stringForKey:kEQPreset]; }

// Written for the 10 band layout (31 Hz ... 16 kHz); the 5 band layout reads the same curve at its own frequencies.
+ (NSArray *)builtinPresets {
    static NSArray *list = nil;
    if (list) return list;
    static const struct { const char *name; float g[10]; } kP[] = {
        { "Flat",          {  0,  0,  0,  0,  0,  0,  0,  0,  0,  0 } },
        { "Bass Boost",    {  6,  5,  4,  2,  0,  0,  0,  0,  0,  0 } },
        { "Bass Reducer",  { -6, -5, -4, -2,  0,  0,  0,  0,  0,  0 } },
        { "Treble Boost",  {  0,  0,  0,  0,  0,  1,  2,  4,  5,  6 } },
        { "Vocal",         { -2, -3, -3,  1,  4,  4,  3,  1,  0, -1 } },
        { "Rock",          {  5,  4,  3,  1, -1, -1,  1,  3,  4,  5 } },
        { "Pop",           { -2, -1,  1,  3,  4,  3,  1, -1, -2, -2 } },
        { "Dance",         {  6,  5,  3,  0, -1, -3, -2,  0,  4,  5 } },
        { "Acoustic",      {  4,  4,  3,  1,  2,  2,  3,  4,  3,  2 } },
        { "Jazz",          {  4,  3,  1,  2, -2, -2,  0,  1,  3,  4 } },
        { "Classical",     {  4,  3,  2,  2, -1, -1,  0,  2,  3,  4 } },
        { "Loudness",      {  6,  4,  1,  0, -1, -1,  0,  1,  4,  5 } },
    };
    NSMutableArray *a = [[NSMutableArray alloc] init];
    for (size_t i = 0; i < sizeof(kP) / sizeof(kP[0]); i++)
        [a addObject:[NSDictionary dictionaryWithObjectsAndKeys:
                      [NSString stringWithUTF8String:kP[i].name], @"name", TPNumbers(kP[i].g, 10), @"gains",
                      [NSNumber numberWithInt:10], @"bands", nil]];
    list = a;
    return list;
}

+ (NSArray *)userPresets {
    NSArray *a = [[NSUserDefaults standardUserDefaults] arrayForKey:kEQUser];
    NSMutableArray *ok = [NSMutableArray array];
    for (id d in a)
        if ([d isKindOfClass:[NSDictionary class]] && [[d objectForKey:@"name"] isKindOfClass:[NSString class]]) [ok addObject:d];
    return ok;
}

+ (NSDictionary *)presetNamed:(NSString *)name {
    if (!name) return nil;
    for (NSDictionary *p in [self builtinPresets]) if ([[p objectForKey:@"name"] isEqualToString:name]) return p;
    for (NSDictionary *p in [self userPresets]) if ([[p objectForKey:@"name"] isEqualToString:name]) return p;
    return nil;
}

+ (void)applyPreset:(NSDictionary *)p {
    int srcN = [[p objectForKey:@"bands"] intValue] == 10 ? 10 : 5;
    int n = [self bands];
    float src[TP_EQ_MAX_BANDS], dst[TP_EQ_MAX_BANDS];
    TPFloats([p objectForKey:@"gains"], srcN, src);
    TPEQResample(src, srcN, dst, n);
    [self storeFloats:dst count:n];
    [[NSUserDefaults standardUserDefaults] setObject:[p objectForKey:@"name"] forKey:kEQPreset];
}

+ (void)setBands:(int)n {
    n = (n == 10) ? 10 : 5;
    int old = [self bands];
    if (n == old) return;
    float src[TP_EQ_MAX_BANDS], dst[TP_EQ_MAX_BANDS];
    TPFloats([[NSUserDefaults standardUserDefaults] arrayForKey:kEQGains], old, src);
    NSDictionary *p = [self presetNamed:[self presetName]];
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    [ud setInteger:n forKey:kEQBands];
    if (p) {
        [self applyPreset:p];                      // an unedited preset is read again at the new layout (no detail lost)
    } else {
        TPEQResample(src, old, dst, n);
        [self storeFloats:dst count:n];
    }
}

+ (NSString *)saveUserPresetNamed:(NSString *)name {
    name = [name stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([name length] == 0) name = @"My Preset";
    for (NSDictionary *p in [self builtinPresets])
        if ([[[p objectForKey:@"name"] lowercaseString] isEqualToString:[name lowercaseString]]) {
            name = [name stringByAppendingString:@" 2"];
            break;
        }
    int n = [self bands];
    NSDictionary *entry = [NSDictionary dictionaryWithObjectsAndKeys:name, @"name", [NSNumber numberWithInt:n], @"bands",
                           [self gains], @"gains", nil];
    NSMutableArray *list = [NSMutableArray arrayWithArray:[self userPresets]];
    BOOL replaced = NO;
    for (NSUInteger i = 0; i < [list count]; i++)
        if ([[[list objectAtIndex:i] objectForKey:@"name"] isEqualToString:name]) { [list replaceObjectAtIndex:i withObject:entry]; replaced = YES; }
    if (!replaced) [list addObject:entry];
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    [ud setObject:list forKey:kEQUser];
    [ud setObject:name forKey:kEQPreset];
    return name;
}

+ (void)deleteUserPresetAtIndex:(NSUInteger)i {
    NSMutableArray *list = [NSMutableArray arrayWithArray:[self userPresets]];
    if (i >= [list count]) return;
    NSString *name = [[list objectAtIndex:i] objectForKey:@"name"];
    [list removeObjectAtIndex:i];
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    [ud setObject:list forKey:kEQUser];
    if ([[self presetName] isEqualToString:name]) [ud removeObjectForKey:kEQPreset];     // the curve stays, as "Custom"
}

+ (NSString *)summary {
    if (![self enabled]) return @"Off";
    NSString *n = [self presetName];
    return n ? n : @"Custom";
}

+ (void)push { [[TPPlayer shared] applyEqualizer]; }

@end

#pragma mark - Band sliders

static NSString *TPFreqText(float f, BOOL full) {
    if (f < 1000) return [NSString stringWithFormat:full ? @"%.0f Hz" : @"%.0f", f];
    float k = f / 1000.0f;
    NSString *s = (k == floorf(k)) ? [NSString stringWithFormat:@"%.0f", k] : [NSString stringWithFormat:@"%.1f", k];
    return [s stringByAppendingString:full ? @" kHz" : @"k"];
}

static const CGFloat kBandSide = 10, kBandTop = 54, kBandFootH = 28;

@implementation TPEQBandsView
@synthesize dimmed;

- (id)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        self.backgroundColor = [TPTheme background];
        self.opaque = YES;
        self.clearsContextBeforeDrawing = NO;
        bands = 5;
        active = -1;
        info = [[UILabel alloc] initWithFrame:CGRectMake(0, 14, f.size.width, 24)];
        info.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        info.backgroundColor = [TPTheme background];
        info.opaque = YES;
        info.textAlignment = UITextAlignmentCenter;
        [self addSubview:info];
        [self updateInfo];
    }
    return self;
}

- (void)dealloc {
    [info release];
    [freqLabels release];
    [super dealloc];
}

- (int)activeBand { return active; }

- (void)updateInfo {
    const float *fr = TPEQFrequencies(bands);
    if (active >= 0) {
        float g = gains[active];
        info.font = [TPTheme boldFont:16];
        info.textColor = dimmed ? [TPTheme textSecondary] : [TPTheme textPrimary];
        info.text = [NSString stringWithFormat:@"%@   %@", TPFreqText(fr[active], YES),
                     (g > -0.05f && g < 0.05f) ? @"0 dB" : [NSString stringWithFormat:@"%+.1f dB", g]];
    } else {
        info.font = [TPTheme font:14];
        info.textColor = [TPTheme textTertiary];
        info.text = @"Drag a band up or down";
    }
}

- (void)setDimmed:(BOOL)d {
    if (d == dimmed) return;
    dimmed = d;
    [self updateInfo];
    [self setNeedsDisplay];
}

- (void)setBands:(int)n gains:(NSArray *)g {
    bands = (n == 10) ? 10 : 5;
    TPFloats(g, bands, gains);
    active = -1;
    const float *fr = TPEQFrequencies(bands);
    NSMutableArray *l = [[NSMutableArray alloc] init];
    for (int i = 0; i < bands; i++) [l addObject:TPFreqText(fr[i], NO)];
    [freqLabels release];
    freqLabels = l;
    [self updateInfo];
    [self setNeedsDisplay];
}

- (NSArray *)gainArray { return TPNumbers(gains, bands); }

- (CGFloat)bottom { return self.bounds.size.height - kBandFootH; }
- (CGFloat)columnWidth { return (self.bounds.size.width - 2 * kBandSide) / bands; }
- (CGFloat)yForGain:(float)g { return kBandTop + (TP_EQ_MAX_GAIN - g) / (2 * TP_EQ_MAX_GAIN) * ([self bottom] - kBandTop); }

// Everything that can change for one band: its track, knob and name.
- (CGRect)columnRect:(int)i {
    CGFloat cw = [self columnWidth];
    return CGRectMake(kBandSide + i * cw - 1, kBandTop - 14, cw + 2, [self bottom] - kBandTop + 14 + kBandFootH);
}
- (void)invalidateColumn:(int)i { if (i >= 0 && i < bands) [self setNeedsDisplayInRect:[self columnRect:i]]; }

- (void)drawRect:(CGRect)rect {
    CGContextRef c = UIGraphicsGetCurrentContext();
    CGRect b = self.bounds;
    [[TPTheme background] setFill];
    CGContextFillRect(c, rect);

    UIColor *tint = dimmed ? [TPTheme textTertiary] : [TPTheme accent];
    CGFloat bottom = [self bottom], cw = [self columnWidth];

    // dB grid: +12 ... -12 every 6 dB, 0 dB stronger
    CGContextSetLineWidth(c, 1);
    for (int d = -12; d <= 12; d += 6) {
        CGFloat y = floorf([self yForGain:(float)d]) + 0.5f;
        if (y < rect.origin.y - 1 || y > rect.origin.y + rect.size.height + 1) continue;
        CGContextSetStrokeColorWithColor(c, (d == 0 ? [TPTheme separator] : [TPTheme hairline]).CGColor);
        CGContextMoveToPoint(c, kBandSide, y);
        CGContextAddLineToPoint(c, b.size.width - kBandSide, y);
        CGContextStrokePath(c);
    }

    CGFloat yMid = [self yForGain:0];
    UIFont *lf = [TPTheme font:10];
    for (int i = 0; i < bands; i++) {
        if (!CGRectIntersectsRect(rect, [self columnRect:i])) continue;
        CGFloat cx = kBandSide + (i + 0.5f) * cw;
        CGFloat yg = [self yForGain:gains[i]];
        // track and the coloured part between 0 dB and the knob
        [[TPTheme trackFill] setFill];
        CGContextFillRect(c, CGRectMake(cx - 1.5f, kBandTop, 3, bottom - kBandTop));
        [tint setFill];
        CGContextFillRect(c, CGRectMake(cx - 1.5f, MIN(yg, yMid), 3, fabsf((float)(yg - yMid))));
        // knob
        CGFloat r = (i == active && dragging) ? 11 : 9;
        CGRect kr = CGRectMake(cx - r, yg - r, 2 * r, 2 * r);
        [[UIColor whiteColor] setFill];
        CGContextFillEllipseInRect(c, kr);
        CGContextSetStrokeColorWithColor(c, tint.CGColor);
        CGContextSetLineWidth(c, 2.5f);
        CGContextStrokeEllipseInRect(c, CGRectInset(kr, 1.25f, 1.25f));
        // frequency
        [(i == active && !dimmed) ? [TPTheme accent] : [TPTheme textSecondary] set];
        [[freqLabels objectAtIndex:(NSUInteger)i] drawInRect:CGRectMake(cx - cw / 2, bottom + 9, cw, 14) withFont:lf
                                               lineBreakMode:UILineBreakModeClip alignment:UITextAlignmentCenter];
    }
}

- (int)columnForX:(CGFloat)x {
    int i = (int)floorf((x - kBandSide) / [self columnWidth]);
    if (i < 0) i = 0;
    if (i >= bands) i = bands - 1;
    return i;
}

- (float)gainForY:(CGFloat)y {
    CGFloat t = (y - kBandTop) / ([self bottom] - kBandTop);
    float g = TP_EQ_MAX_GAIN - 2 * TP_EQ_MAX_GAIN * (float)t;
    if (g > TP_EQ_MAX_GAIN) g = TP_EQ_MAX_GAIN;
    if (g < -TP_EQ_MAX_GAIN) g = -TP_EQ_MAX_GAIN;
    g = floorf(g * 2 + 0.5f) / 2;                  // half dB steps
    if (g > -0.75f && g < 0.75f) g = 0;            // a little pull towards flat
    return g;
}

- (void)moveTo:(CGPoint)p {
    float g = [self gainForY:p.y];
    if (g == gains[active]) return;
    gains[active] = g;
    [self invalidateColumn:active];
    [self updateInfo];
    [self sendActionsForControlEvents:UIControlEventValueChanged];
}

- (BOOL)beginTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    CGPoint p = [touch locationInView:self];
    if (p.y < kBandTop - 14) return NO;
    int old = active;
    active = [self columnForX:p.x];
    dragging = YES;
    if (old != active) [self invalidateColumn:old];
    [self invalidateColumn:active];
    [self updateInfo];
    [self moveTo:p];
    return YES;
}
- (BOOL)continueTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    [self moveTo:[touch locationInView:self]];
    return YES;
}
- (void)endTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    dragging = NO;
    [self invalidateColumn:active];
}
- (void)cancelTrackingWithEvent:(UIEvent *)event {
    dragging = NO;
    [self invalidateColumn:active];
}
@end

#pragma mark - Equalizer page

enum { kRowToggle = 0, kRowBands, kRowPreset, kRowEdit, kRowSave, kRowReset, kRowCount, kRowDelete = kRowCount };

@implementation TPEqualizerController

- (id)initWithBackTitle:(NSString *)bt {
    if ((self = [super init])) backTitle = [bt copy];
    return self;
}

- (void)dealloc {
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    [backTitle release];
    [cells release];
    [onSwitch release];
    [bandsBar release];
    [super dealloc];
}

- (UITableViewCell *)buildCell:(int)kind width:(CGFloat)w {
    TPListCell *lc = nil;
    UITableViewCell *plain = nil;
    if (kind == kRowBands) {
        plain = [[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil] autorelease];
        plain.selectionStyle = UITableViewCellSelectionStyleNone;
        plain.backgroundColor = [TPTheme background];
    } else {
        lc = [[[TPListCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil] autorelease];
    }
    if (kind == kRowToggle) {
        [lc.rowView configureTitle:@"Equalizer" subtitle:nil right:nil left:nil album:nil showArt:NO circle:NO artSize:0
                           playing:NO disclosure:NO];
        onSwitch = [[UISwitch alloc] initWithFrame:CGRectMake(w - 14 - 79, 12, 79, 27)];
        onSwitch.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
        if ([onSwitch respondsToSelector:@selector(setOnTintColor:)]) [onSwitch setOnTintColor:[TPTheme accent]];   // iOS 5+
        [onSwitch addTarget:self action:@selector(toggled) forControlEvents:UIControlEventValueChanged];
        [lc.contentView addSubview:onSwitch];
        return lc;
    }
    if (kind == kRowBands) {
        bandsBar = [[TPSegmentBar alloc] initWithFrame:CGRectMake(0, 4, w, 42)
                                                titles:[NSArray arrayWithObjects:@"5 Bands", @"10 Bands", nil]];
        bandsBar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        [bandsBar addTarget:self action:@selector(bandsChanged) forControlEvents:UIControlEventValueChanged];
        [plain.contentView addSubview:bandsBar];
        return plain;
    }
    if (kind == kRowPreset) {
        [lc.rowView configureTitle:@"Preset" subtitle:nil right:@"Custom" left:nil album:nil showArt:NO circle:NO artSize:0
                           playing:NO disclosure:YES];
        return lc;
    }
    if (kind == kRowEdit) {
        [lc.rowView configureTitle:@"Edit Bands" subtitle:nil right:nil left:nil album:nil showArt:NO circle:NO artSize:0
                           playing:NO disclosure:YES];
        return lc;
    }
    if (kind == kRowDelete) {
        lc.rowView.titleColor = [TPTheme accent];
        [lc.rowView configureTitle:@"Delete Preset" subtitle:nil right:nil left:nil album:nil showArt:NO circle:NO artSize:0
                           playing:NO disclosure:NO];
        return lc;
    }
    lc.rowView.titleColor = [TPTheme accent];
    [lc.rowView configureTitle:(kind == kRowSave ? @"Save as New Preset…" : @"Reset to Flat") subtitle:nil right:nil left:nil
                         album:nil showArt:NO circle:NO artSize:0 playing:NO disclosure:NO];
    return lc;
}

- (void)loadView {
    CGRect f = [[UIScreen mainScreen] applicationFrame];
    UIView *v = [[UIView alloc] initWithFrame:f];
    v.backgroundColor = [TPTheme background];
    self.view = v;
    [v release];
    CGFloat w = f.size.width;
    TPTopBar *bar = [[TPTopBar alloc] initWithWidth:w backTitle:backTitle];
    bar.titleLabel.text = @"Equalizer";
    bar.titleLabel.hidden = NO;
    [bar.backButton addTarget:self action:@selector(back) forControlEvents:UIControlEventTouchUpInside];
    [v addSubview:bar];
    [bar release];

    table = [[TPTouchTableView alloc] initWithFrame:CGRectMake(0, 44, w, f.size.height - 44) style:UITableViewStylePlain];
    table.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    table.backgroundColor = [TPTheme background];
    table.separatorStyle = UITableViewCellSeparatorStyleNone;
    table.indicatorStyle = [TPTheme indicatorStyle];
    table.dataSource = self;
    table.delegate = self;
    [v addSubview:table];
    [table release];

    cells = [[NSMutableDictionary alloc] init];
    for (int k = 0; k <= kRowDelete; k++) [cells setObject:[self buildCell:k width:w] forKey:[NSNumber numberWithInt:k]];

    UILabel *note = [[UILabel alloc] initWithFrame:CGRectMake(16, 10, w - 32, 50)];
    note.backgroundColor = [UIColor clearColor];
    note.font = [TPTheme font:12];
    note.textColor = [TPTheme textTertiary];
    note.numberOfLines = 3;
    note.text = @"Boosting a band lowers the overall volume a little so loud songs do not distort. "
                @"Changes apply to what plays next, within a fraction of a second.";
    UIView *foot = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, 70)];
    [foot addSubview:note];
    [note release];
    table.tableFooterView = foot;
    [foot release];
    [self syncFromStore];
}

- (void)back { [self.navigationController popViewControllerAnimated:YES]; }

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self syncFromStore];             // coming back from the preset list
}

- (void)refreshPresetRow {
    TPListCell *pc = (TPListCell *)[cells objectForKey:[NSNumber numberWithInt:kRowPreset]];
    NSString *n = [TPEQStore presetName];
    [pc.rowView configureTitle:@"Preset" subtitle:nil right:n ? n : @"Custom" left:nil album:nil showArt:NO circle:NO artSize:0
                       playing:NO disclosure:YES];
}

- (void)syncFromStore {
    BOOL on = [TPEQStore enabled];
    [onSwitch setOn:on animated:NO];
    bandsBar.selectedIndex = [TPEQStore bands] == 10 ? 1 : 0;
    [self refreshPresetRow];
    BOOL user = NO;                                   // is the current preset one of yours?
    NSString *cur = [TPEQStore presetName];
    for (NSDictionary *p in [TPEQStore userPresets]) if ([[p objectForKey:@"name"] isEqualToString:cur]) user = YES;
    if (user != showDelete) {
        showDelete = user;
        [table reloadData];
    }
}

- (void)toggled {
    [TPEQStore setEnabled:onSwitch.on];
    [self refreshPresetRow];
    [TPEQStore push];
}

- (void)bandsChanged {
    [TPEQStore setBands:bandsBar.selectedIndex == 1 ? 10 : 5];
    [self syncFromStore];
    [TPEQStore push];
}

#pragma mark saving a preset

// A page of its own, not an alert: the system alert (UIAlertView) is a shim on iOS 8+ and a text field in it never showed
// up in this app (only the keyboard did, and Done froze the app).
- (void)promptSave {
    TPEQSaveController *sc = [[TPEQSaveController alloc] initWithBackTitle:@"Equalizer"];
    [self.navigationController pushViewController:sc animated:YES];
    [sc release];
}

// Delete the preset that is selected (your curve stays, as "Custom"). Asked with the app's own sheet, like the artist page.
- (void)confirmDelete {
    UIWindow *w = self.view.window ? self.view.window : [[UIApplication sharedApplication] keyWindow];
    NSString *name = [TPEQStore presetName];
    if (!w || !name || [w viewWithTag:7741]) return;
    TPChoiceSheet *sheet = [[TPChoiceSheet alloc] initWithTitle:[NSString stringWithFormat:@"Delete \u201c%@\u201d?", name]
                                                        buttons:[NSArray arrayWithObject:@"Delete Preset"] destructiveIndex:0];
    sheet.tag = 7741;
    sheet.delegate = self;
    [sheet showInView:w];
    [sheet release];
}

- (void)choiceSheet:(id)sheet didChoose:(NSInteger)i {
    if (i != 0) return;
    NSString *name = [TPEQStore presetName];
    NSArray *mine = [TPEQStore userPresets];
    for (NSUInteger k = 0; k < [mine count]; k++)
        if ([[[mine objectAtIndex:k] objectForKey:@"name"] isEqualToString:name]) { [TPEQStore deleteUserPresetAtIndex:k]; break; }
    [self syncFromStore];
}

#pragma mark table

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { return kRowCount + (showDelete ? 1 : 0); }
- (CGFloat)tableView:(UITableView *)tv heightForRowAtIndexPath:(NSIndexPath *)ip {
    switch (ip.row) {
        case kRowToggle: return 52;
        case kRowBands: return 50;
        default: return 48;
    }
}
- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    return [cells objectForKey:[NSNumber numberWithInt:(int)ip.row]];
}
- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    if (ip.row == kRowPreset) {
        TPEQPresetController *pc = [[TPEQPresetController alloc] initWithBackTitle:@"Equalizer"];
        [self.navigationController pushViewController:pc animated:YES];
        [pc release];
    } else if (ip.row == kRowEdit) {
        TPEQEditController *ec = [[TPEQEditController alloc] initWithBackTitle:@"Equalizer"];
        [self.navigationController pushViewController:ec animated:YES];
        [ec release];
    } else if (ip.row == kRowSave) {
        [self promptSave];
    } else if (ip.row == kRowDelete) {
        [self confirmDelete];
    } else if (ip.row == kRowReset) {
        [TPEQStore applyPreset:[TPEQStore presetNamed:@"Flat"]];
        [self syncFromStore];
        [TPEQStore push];
    }
}
@end

#pragma mark - Save preset page

@implementation TPEQSaveController

- (id)initWithBackTitle:(NSString *)bt {
    if ((self = [super init])) backTitle = [bt copy];
    return self;
}
- (void)dealloc {
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    [backTitle release];
    [field release];
    [super dealloc];
}

- (void)loadView {
    CGRect f = [[UIScreen mainScreen] applicationFrame];
    UIView *v = [[UIView alloc] initWithFrame:f];
    v.backgroundColor = [TPTheme background];
    v.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.view = v;
    [v release];
    CGFloat w = f.size.width;
    TPTopBar *bar = [[TPTopBar alloc] initWithWidth:w backTitle:backTitle];
    bar.titleLabel.text = @"Save Preset";
    bar.titleLabel.hidden = NO;
    [bar.backButton addTarget:self action:@selector(back) forControlEvents:UIControlEventTouchUpInside];
    [v addSubview:bar];
    [bar release];

    UILabel *cap = [[UILabel alloc] initWithFrame:CGRectMake(16, 64, w - 32, 18)];
    cap.backgroundColor = [UIColor clearColor];
    cap.font = [TPTheme boldFont:12];
    cap.textColor = [TPTheme textSecondary];
    cap.text = @"NAME";
    cap.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [v addSubview:cap];
    [cap release];

    UIView *box = [[UIView alloc] initWithFrame:CGRectMake(14, 86, w - 28, 44)];
    box.backgroundColor = [TPTheme surface];
    box.layer.cornerRadius = 8;
    box.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [v addSubview:box];
    field = [[UITextField alloc] initWithFrame:CGRectMake(12, 0, box.bounds.size.width - 24, 44)];
    field.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    field.backgroundColor = [UIColor clearColor];
    field.font = [TPTheme font:17];
    field.textColor = [TPTheme textPrimary];
    field.contentVerticalAlignment = UIControlContentVerticalAlignmentCenter;
    field.autocapitalizationType = UITextAutocapitalizationTypeWords;
    field.autocorrectionType = UITextAutocorrectionTypeNo;
    field.clearButtonMode = UITextFieldViewModeWhileEditing;
    field.returnKeyType = UIReturnKeyDone;
    field.keyboardAppearance = [TPTheme keyboardAppearance];
    field.delegate = self;
    field.text = [NSString stringWithFormat:@"My Preset %d", (int)[[TPEQStore userPresets] count] + 1];
    [box addSubview:field];
    [box release];

    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.frame = CGRectMake(14, 146, w - 28, 46);
    b.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    b.backgroundColor = [TPTheme accent];
    b.layer.cornerRadius = 10;
    b.titleLabel.font = [TPTheme boldFont:16];
    [b setTitle:@"Save Preset" forState:UIControlStateNormal];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [b addTarget:self action:@selector(dim:) forControlEvents:UIControlEventTouchDown | UIControlEventTouchDragEnter];
    [b addTarget:self action:@selector(undim:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside |
                                                UIControlEventTouchDragExit | UIControlEventTouchCancel];
    [b addTarget:self action:@selector(save) forControlEvents:UIControlEventTouchUpInside];
    [v addSubview:b];
}

- (void)dim:(UIButton *)b { b.alpha = 0.6f; }
- (void)undim:(UIButton *)b { b.alpha = 1; }

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [field performSelector:@selector(becomeFirstResponder) withObject:nil afterDelay:0];     // after the push has settled
}
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [NSObject cancelPreviousPerformRequestsWithTarget:field];
    [field resignFirstResponder];
}

- (void)back { [self.navigationController popViewControllerAnimated:YES]; }

- (void)save {
    NSString *t = field.text;                    // nil on iOS 4 until something was typed
    [TPEQStore saveUserPresetNamed:t ? t : @""];
    [self back];
}

- (BOOL)textFieldShouldReturn:(UITextField *)tf {
    [self save];
    return NO;
}
@end

#pragma mark - Edit page

@implementation TPEQEditController

- (id)initWithBackTitle:(NSString *)bt {
    if ((self = [super init])) backTitle = [bt copy];
    return self;
}
- (void)dealloc {
    [backTitle release];
    [bandsView release];
    [super dealloc];
}

- (void)loadView {
    CGRect f = [[UIScreen mainScreen] applicationFrame];
    UIView *v = [[UIView alloc] initWithFrame:f];
    v.backgroundColor = [TPTheme background];
    v.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.view = v;
    [v release];
    CGFloat w = f.size.width;
    TPTopBar *bar = [[TPTopBar alloc] initWithWidth:w backTitle:backTitle];
    bar.titleLabel.text = @"Edit Bands";
    bar.titleLabel.hidden = NO;
    [bar.backButton addTarget:self action:@selector(back) forControlEvents:UIControlEventTouchUpInside];
    [v addSubview:bar];
    [bar release];

    bandsView = [[TPEQBandsView alloc] initWithFrame:CGRectMake(0, 44, w, f.size.height - 44)];
    bandsView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [bandsView setBands:[TPEQStore bands] gains:[TPEQStore gains]];
    bandsView.dimmed = ![TPEQStore enabled];
    [bandsView addTarget:self action:@selector(bandChanged) forControlEvents:UIControlEventValueChanged];
    [bandsView addTarget:self action:@selector(commit)
        forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    [v addSubview:bandsView];
}

- (void)back { [self.navigationController popViewControllerAnimated:YES]; }

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (dirty) [self commit];
}

// While a finger is down only the player hears about it (live, never blocking); nothing is saved.
- (void)bandChanged {
    dirty = YES;
    bandsView.dimmed = NO;                       // moving a slider means you want to hear it
    [[TPPlayer shared] applyEqualizerOn:YES bands:[TPEQStore bands] gains:[bandsView gainArray]];
}

// Finger up: save the curve (it is a "Custom" one now) and switch the equalizer on.
- (void)commit {
    if (!dirty) return;
    dirty = NO;
    [TPEQStore setGains:[bandsView gainArray]];
    [TPEQStore setEnabled:YES];
    [TPEQStore push];
}
@end

#pragma mark - Preset list

@implementation TPEQPresetController

- (id)initWithBackTitle:(NSString *)bt {
    if ((self = [super init])) backTitle = [bt copy];
    return self;
}
- (void)dealloc {
    [backTitle release];
    [items release];
    [super dealloc];
}

- (void)rebuildItems {
    [items release];
    items = [[NSMutableArray alloc] init];
    [items addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"section", @"type", @"Presets", @"title", nil]];
    for (NSDictionary *p in [TPEQStore builtinPresets])
        [items addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"preset", @"type", [p objectForKey:@"name"], @"title",
                          p, @"preset", [NSNumber numberWithInt:-1], @"user", nil]];
    NSArray *mine = [TPEQStore userPresets];
    if ([mine count]) {
        [items addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"section", @"type", @"My Presets", @"title", nil]];
        for (NSUInteger i = 0; i < [mine count]; i++) {
            NSDictionary *p = [mine objectAtIndex:i];
            [items addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"preset", @"type", [p objectForKey:@"name"], @"title",
                              p, @"preset", [NSNumber numberWithInt:(int)i], @"user", nil]];
        }
    }
}

- (void)loadView {
    CGRect f = [[UIScreen mainScreen] applicationFrame];
    UIView *v = [[UIView alloc] initWithFrame:f];
    v.backgroundColor = [TPTheme background];
    self.view = v;
    [v release];
    CGFloat w = f.size.width;
    TPTopBar *bar = [[TPTopBar alloc] initWithWidth:w backTitle:backTitle];
    bar.titleLabel.text = @"Presets";
    bar.titleLabel.hidden = NO;
    [bar.backButton addTarget:self action:@selector(back) forControlEvents:UIControlEventTouchUpInside];
    [v addSubview:bar];
    [bar release];

    table = [[TPTouchTableView alloc] initWithFrame:CGRectMake(0, 44, w, f.size.height - 44) style:UITableViewStylePlain];
    table.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    table.backgroundColor = [TPTheme background];
    table.separatorStyle = UITableViewCellSeparatorStyleNone;
    table.indicatorStyle = [TPTheme indicatorStyle];
    table.dataSource = self;
    table.delegate = self;
    [v addSubview:table];
    [table release];
    [self rebuildItems];
}

- (void)back { [self.navigationController popViewControllerAnimated:YES]; }

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { return (NSInteger)[items count]; }
- (CGFloat)tableView:(UITableView *)tv heightForRowAtIndexPath:(NSIndexPath *)ip {
    return [[[items objectAtIndex:(NSUInteger)ip.row] objectForKey:@"type"] isEqualToString:@"section"] ? 34 : 48;
}
- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    NSDictionary *it = [items objectAtIndex:(NSUInteger)ip.row];
    BOOL section = [[it objectForKey:@"type"] isEqualToString:@"section"];
    NSString *rid = section ? @"eqsec" : @"eqpre";
    TPListCell *cell = (TPListCell *)[tv dequeueReusableCellWithIdentifier:rid];
    if (!cell) cell = [[[TPListCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:rid] autorelease];
    NSString *title = [it objectForKey:@"title"];
    if (section) {
        cell.rowView.titleColor = [TPTheme textSecondary];
        cell.rowView.checked = NO;
        [cell.rowView configureTitle:[title uppercaseString] subtitle:nil right:nil left:nil album:nil showArt:NO circle:NO
                             artSize:0 playing:NO disclosure:NO];
    } else {
        cell.rowView.titleColor = nil;
        [cell.rowView configureTitle:title subtitle:nil right:nil left:nil album:nil showArt:NO circle:NO artSize:0
                             playing:NO disclosure:NO];
        NSString *cur = [TPEQStore presetName];
        cell.rowView.checked = (cur != nil && [cur isEqualToString:title]);
    }
    return cell;
}
- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:NO];
    NSDictionary *it = [items objectAtIndex:(NSUInteger)ip.row];
    NSDictionary *p = [it objectForKey:@"preset"];
    if (!p) return;
    [TPEQStore applyPreset:p];
    [TPEQStore setEnabled:YES];               // picking a preset means you want to hear it
    [TPEQStore push];
    [self.navigationController popViewControllerAnimated:YES];
}

- (BOOL)tableView:(UITableView *)tv canEditRowAtIndexPath:(NSIndexPath *)ip {
    return [[[items objectAtIndex:(NSUInteger)ip.row] objectForKey:@"user"] intValue] >= 0;
}
- (UITableViewCellEditingStyle)tableView:(UITableView *)tv editingStyleForRowAtIndexPath:(NSIndexPath *)ip {
    return [self tableView:tv canEditRowAtIndexPath:ip] ? UITableViewCellEditingStyleDelete : UITableViewCellEditingStyleNone;
}
- (void)tableView:(UITableView *)tv commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)ip {
    if (style != UITableViewCellEditingStyleDelete) return;
    int u = [[[items objectAtIndex:(NSUInteger)ip.row] objectForKey:@"user"] intValue];
    if (u < 0) return;
    [TPEQStore deleteUserPresetAtIndex:(NSUInteger)u];
    [self rebuildItems];
    [tv reloadData];
}
@end

// Equalizer UI: Settings -> Equalizer (on/off, 5 or 10 bands, presets, vertical band sliders, save your own presets).
// The filtering itself is tp_eq.c (engine side); this file keeps the settings in NSUserDefaults and hands them to
// TPPlayer -applyEqualizer, which passes them to whichever core is playing (this app or the tempod service).
#import <UIKit/UIKit.h>
#import "TPViews.h"
#include "tp_eq.h"

// Settings + presets. Keys: TPEQOn (default NO), TPEQBands (5 or 10, default 5), TPEQGains (dB per band of the current
// layout), TPEQPreset (name of the preset the gains come from; absent = "Custom"), TPEQUserPresets.
@interface TPEQStore : NSObject
+ (BOOL)enabled;
+ (void)setEnabled:(BOOL)on;
+ (int)bands;
+ (void)setBands:(int)n;                       // 5 or 10; a named preset is re-read for the new layout, a custom curve is resampled
+ (NSArray *)gains;                           // NSNumbers, `bands` of them
+ (void)setGains:(NSArray *)g;                 // a hand-made curve: the preset name is cleared ("Custom")
+ (NSString *)presetName;                      // nil = Custom
+ (NSArray *)builtinPresets;                   // dictionaries: name, gains (10 band layout)
+ (NSArray *)userPresets;                      // dictionaries: name, bands, gains
+ (NSDictionary *)presetNamed:(NSString *)name;
+ (void)applyPreset:(NSDictionary *)preset;    // sets the curve (for the current layout) and the name; does not touch on/off
+ (NSString *)saveUserPresetNamed:(NSString *)name;   // saves the current curve; returns the name it was stored under
+ (void)deleteUserPresetAtIndex:(NSUInteger)i;
+ (NSString *)summary;                         // for the Settings row: "Off", or the preset name
+ (void)push;                                  // tell the player
@end

// The sliders: one self-drawing view, dragging a column sets that band. Only the touched column is redrawn (the
// header text is a label), so dragging stays fast on a 2G.
@interface TPEQBandsView : UIControl {
    int bands;
    float gains[TP_EQ_MAX_BANDS];
    int active;                 // band last touched (shown in the header), -1 = none
    BOOL dragging;
    BOOL dimmed;                // equalizer off
    UILabel *info;              // "250 Hz   +3.5 dB"
    NSArray *freqLabels;        // short frequency names under the columns
}
@property (nonatomic, assign) BOOL dimmed;
@property (nonatomic, readonly) int activeBand;
- (void)setBands:(int)n gains:(NSArray *)g;
- (NSArray *)gainArray;         // NSNumbers
@end

// Settings -> Equalizer: on/off, 5 or 10 bands, preset, Edit Bands, save / reset.
@interface TPEqualizerController : UIViewController <UITableViewDataSource, UITableViewDelegate, TPChoiceSheetDelegate> {
    NSString *backTitle;
    UITableView *table;
    NSMutableDictionary *cells;     // static page: each row's cell is built once
    UISwitch *onSwitch;
    TPSegmentBar *bandsBar;
    BOOL showDelete;                // the current preset is one of yours: a "Delete" row shows at the bottom
}
- (id)initWithBackTitle:(NSString *)bt;
@end

// Name field + Save button for the current curve (a page, not an alert: see promptSave).
@interface TPEQSaveController : UIViewController <UITextFieldDelegate> {
    NSString *backTitle;
    UITextField *field;
}
- (id)initWithBackTitle:(NSString *)bt;
@end

// Full screen sliders. Dragging is live (sent to the player without being saved); the values are saved when the finger lifts.
@interface TPEQEditController : UIViewController {
    NSString *backTitle;
    TPEQBandsView *bandsView;
    BOOL dirty;
}
- (id)initWithBackTitle:(NSString *)bt;
@end

// Preset list: built-in presets, then your own (swipe to delete). Choosing one applies it and goes back.
@interface TPEQPresetController : UIViewController <UITableViewDataSource, UITableViewDelegate> {
    NSString *backTitle;
    UITableView *table;
    NSMutableArray *items;          // dictionaries: type (section / preset), title, preset, user (index into userPresets or -1)
}
- (id)initWithBackTitle:(NSString *)bt;
@end

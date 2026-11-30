// The built-in themes. Included by TPTheme.m only.
//
// Adding a theme = adding one block to kThemes below (and nothing else). The table is `static const` plain C data:
// it costs no memory beyond the binary's read-only pages, and a theme's UIColors are only created the first time it is
// selected. After that, reading a colour is exactly what it always was: one array lookup, no drawing-time work.
//
// Colours are listed by TPColorID (TPTheme.h), in any order; an entry left out stays transparent black, so fill them all.
//   RGB(r,g,b)        opaque colour
//   RGBA(r,g,b,a)     translucent colour (a = 0..1), used for lines / overlays that sit on any background
//
// Fields:
//   ident        stored in NSUserDefaults; never change it once shipped
//   name         shown in Settings -> Theme
//   statusBar    UIStatusBarStyle*; indicator = UIScrollViewIndicatorStyle*; keyboard = UIKeyboardAppearance*
//   glowScale/glowAdd   the tinted backdrop behind Now Playing and album pages: tint * scale + add, fading to Background
//   blurScale/blurAdd   same for the blurred picture behind an artist page (0..1 each)
//   gloss        TPGloss* flags (TPTheme.h): which parts get the glass look; 0 = flat
//   pillRadius   corner radius of the Play / Shuffle pills (8 = the original)

#define RGB(r, g, b)      { r, g, b, 1.0f }
#define RGBA(r, g, b, a)  { r, g, b, a }

typedef struct { unsigned char r, g, b; float a; } TPColorSpec;

typedef struct {
    const char *ident;
    const char *name;
    int statusBar;
    int indicator;
    int keyboard;
    float glowScale, glowAdd;
    float blurScale, blurAdd;
    unsigned gloss;
    float pillRadius;
    TPColorSpec c[TPColorCount];
} TPThemeDef;

static const TPThemeDef kThemes[] = {

    // ---- Apple Music Dark (the original look) ----------------------------------------------------------------
    {
        "applemusic.dark", "Apple Music Dark",
        UIStatusBarStyleBlackOpaque, UIScrollViewIndicatorStyleWhite, UIKeyboardAppearanceAlert,
        0.55f, 0.0f,  0.70f, 0.0f,
        0, 8.0f,
        {
            [TPCBackground]       = RGB(0, 0, 0),
            [TPCSurface]          = RGB(28, 28, 30),
            [TPCSurfaceHighlight] = RGB(44, 44, 46),
            [TPCSeparator]        = RGB(38, 38, 40),
            [TPCTextPrimary]      = RGB(255, 255, 255),
            [TPCTextSecondary]    = RGB(142, 142, 147),
            [TPCTextTertiary]     = RGB(99, 99, 102),
            [TPCAccent]           = RGB(250, 45, 72),
            [TPCTabBar]           = RGB(14, 14, 16),
            [TPCSectionHeader]    = RGB(18, 18, 20),
            [TPCEmptyArt]         = RGB(36, 36, 36),
            [TPCHairline]         = RGBA(255, 255, 255, 0.10f),
            [TPCPressed]          = RGBA(255, 255, 255, 0.12f),
            [TPCTrack]            = RGBA(255, 255, 255, 0.16f),
            [TPCScrubTrack]       = RGBA(255, 255, 255, 0.25f),
            [TPCInk]              = RGB(255, 255, 255),
            [TPCInk75]            = RGBA(255, 255, 255, 0.75f),
            [TPCInk60]            = RGBA(255, 255, 255, 0.60f),
            [TPCInk55]            = RGBA(255, 255, 255, 0.55f),
            [TPCInk50]            = RGBA(255, 255, 255, 0.50f),
            [TPCPlaceholderA]     = RGB(51, 51, 59),
            [TPCPlaceholderB]     = RGB(28, 28, 33),
            [TPCPlaceholderGlyph] = RGBA(255, 255, 255, 0.22f),
            [TPCArtistA]          = RGB(56, 56, 64),
            [TPCArtistB]          = RGB(26, 26, 31),
            [TPCArtistGlyph]      = RGBA(255, 255, 255, 0.20f),
        }
    },

    // ---- Apple Music Light -----------------------------------------------------------------------------------
    {
        "applemusic.light", "Apple Music Light",
        UIStatusBarStyleDefault, UIScrollViewIndicatorStyleBlack, UIKeyboardAppearanceDefault,
        0.62f, 0.38f,  0.50f, 0.50f,
        0, 8.0f,
        {
            [TPCBackground]       = RGB(255, 255, 255),
            [TPCSurface]          = RGB(242, 242, 247),
            [TPCSurfaceHighlight] = RGB(229, 229, 234),
            [TPCSeparator]        = RGB(229, 229, 234),
            [TPCTextPrimary]      = RGB(0, 0, 0),
            [TPCTextSecondary]    = RGB(130, 130, 136),
            [TPCTextTertiary]     = RGB(190, 190, 195),
            [TPCAccent]           = RGB(250, 45, 72),
            [TPCTabBar]           = RGB(249, 249, 249),
            [TPCSectionHeader]    = RGB(246, 246, 248),
            [TPCEmptyArt]         = RGB(229, 229, 234),
            [TPCHairline]         = RGBA(0, 0, 0, 0.10f),
            [TPCPressed]          = RGBA(0, 0, 0, 0.08f),
            [TPCTrack]            = RGBA(0, 0, 0, 0.10f),
            [TPCScrubTrack]       = RGBA(0, 0, 0, 0.15f),
            [TPCInk]              = RGB(28, 28, 30),
            [TPCInk75]            = RGBA(28, 28, 30, 0.75f),
            [TPCInk60]            = RGBA(28, 28, 30, 0.60f),
            [TPCInk55]            = RGBA(28, 28, 30, 0.55f),
            [TPCInk50]            = RGBA(28, 28, 30, 0.50f),
            [TPCPlaceholderA]     = RGB(234, 234, 239),
            [TPCPlaceholderB]     = RGB(212, 212, 218),
            [TPCPlaceholderGlyph] = RGBA(0, 0, 0, 0.20f),
            [TPCArtistA]          = RGB(228, 228, 234),
            [TPCArtistB]          = RGB(206, 206, 213),
            [TPCArtistGlyph]      = RGBA(0, 0, 0, 0.18f),
        }
    },

    // ---- Frutiger Aero: Windows 7 style sky-blue glass, navy text, aqua accent, glossy blue placeholders ------------
    {
        "frutigeraero", "Frutiger Aero",
        UIStatusBarStyleDefault, UIScrollViewIndicatorStyleBlack, UIKeyboardAppearanceDefault,
        0.62f, 0.38f,  0.50f, 0.50f,
        TPGlossButtons | TPGlossBars | TPGlossTracks | TPGlossOrbs | TPGlossCovers | TPGlossHeaders, 13.0f,
        {
            [TPCBackground]       = RGB(240, 247, 253),
            [TPCSurface]          = RGB(219, 235, 249),
            [TPCSurfaceHighlight] = RGB(196, 221, 245),
            [TPCSeparator]        = RGB(205, 223, 241),
            [TPCTextPrimary]      = RGB(14, 36, 66),
            [TPCTextSecondary]    = RGB(78, 106, 138),
            [TPCTextTertiary]     = RGB(146, 168, 194),
            [TPCAccent]           = RGB(24, 144, 232),
            [TPCTabBar]           = RGB(206, 228, 248),
            [TPCSectionHeader]    = RGB(226, 239, 251),
            [TPCEmptyArt]         = RGB(204, 223, 242),
            [TPCHairline]         = RGBA(14, 70, 130, 0.14f),
            [TPCPressed]          = RGBA(24, 120, 214, 0.14f),
            [TPCTrack]            = RGBA(14, 70, 130, 0.14f),
            [TPCScrubTrack]       = RGBA(14, 70, 130, 0.22f),
            [TPCInk]              = RGB(14, 36, 66),
            [TPCInk75]            = RGBA(14, 36, 66, 0.75f),
            [TPCInk60]            = RGBA(14, 36, 66, 0.60f),
            [TPCInk55]            = RGBA(14, 36, 66, 0.55f),
            [TPCInk50]            = RGBA(14, 36, 66, 0.50f),
            [TPCPlaceholderA]     = RGB(176, 216, 248),
            [TPCPlaceholderB]     = RGB(86, 158, 224),
            [TPCPlaceholderGlyph] = RGBA(255, 255, 255, 0.75f),
            [TPCArtistA]          = RGB(170, 212, 246),
            [TPCArtistB]          = RGB(76, 150, 220),
            [TPCArtistGlyph]      = RGBA(255, 255, 255, 0.65f),
        }
    },
};

#undef RGB
#undef RGBA

#define kThemeCount ((int)(sizeof(kThemes) / sizeof(kThemes[0])))

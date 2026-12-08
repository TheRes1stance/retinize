// Private CoreGraphics (SkyLight) APIs Retinize uses. They are not in the SDK headers,
// so they are declared here and passed to swiftc with -import-objc-header.

#import <CoreGraphics/CoreGraphics.h>

// CGS display modes: the full mode list, including modes CGDisplayCopyAllDisplayModes
// hides (e.g. HiDPI modes macOS marks valid for mirroring only), and switching to them.
// The same calls displayplacer and BetterDisplay use.

typedef struct {
    uint32_t mode;       // mode number, the same as CGDisplayModeGetIODisplayModeID
    uint32_t flags;      // kDisplayMode... flags (IOGraphicsTypes.h)
    uint32_t width;      // points
    uint32_t height;
    uint32_t depth;
    uint32_t dc2[42];
    uint16_t dc3;
    uint16_t freq;       // refresh rate, Hz
    uint32_t dc4[4];
    float density;       // 2.0 for HiDPI
} CGSDisplayModeDescription;

extern void CGSGetNumberOfDisplayModes(CGDirectDisplayID display, int *count);
extern void CGSGetDisplayModeDescriptionOfLength(CGDirectDisplayID display, int index,
                                                 CGSDisplayModeDescription *mode, int length);
extern CGError CGSConfigureDisplayMode(CGDisplayConfigRef config, CGDirectDisplayID display, int mode);

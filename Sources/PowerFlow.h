#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
typedef NS_ENUM(NSUInteger, PFMode) {
    PFStarting, PFCharging, PFChargePending, PFDischarging, PFHybrid, PFIdle,
    PFFull, PFACOnly, PFTransition, PFStateUnknown, PFMicroCharge, PFBatteryExternalUnknown
};
typedef NS_ENUM(NSUInteger, PFRail) {
    PFRailBattery, PFRailAdapter, PFRailMac, PFRailChip, PFRailDisplay, PFRailOther, PFRailCharge, PFRailUSB, PFRailWiFi
};
FOUNDATION_EXPORT double PFValue(NSDictionary *d, NSString *key);
FOUNDATION_EXPORT NSString *PFWatts(double watts);
FOUNDATION_EXPORT NSString *PFRibbonWatts(double watts);
FOUNDATION_EXPORT NSString *PFCenterWatts(double watts);
FOUNDATION_EXPORT NSString *PFModeKey(PFMode mode);
FOUNDATION_EXPORT NSString *PFModeLabel(PFMode mode);
NSString *PFCompactModeLabel(PFMode mode);
FOUNDATION_EXPORT NSDictionary<NSString *, NSDictionary *> *PFDemos(void);
FOUNDATION_EXPORT NSArray<NSString *> *PFDemoOrder(void);

typedef struct {
    PFMode mode;
    double percent, adapter, battery, system, chip, display, usb, wifi, measuredTotal, other, charge, discharge, total, inputDifference;
    BOOL hasBattery, presenceKnown, derived, inputBalanced, splitBalanced, showsAdapter, showsBattery, showsCharge, chipComplete, screenshotReplay, sourceTransition;
    NSUInteger screenshot;
} PFFlow;
FOUNDATION_EXPORT PFFlow PFCompute(NSDictionary *reading);
FOUNDATION_EXPORT NSString *PFChipWatts(PFFlow flow);
FOUNDATION_EXPORT NSDictionary *PFAccount(NSDictionary *reading, PFFlow flow);
FOUNDATION_EXPORT NSArray<NSDictionary *> *PFNormalizeAdapterSources(NSDictionary *battery, BOOL plugged);
FOUNDATION_EXPORT NSArray<NSDictionary *> *PFAdapterSources(NSDictionary *reading);
FOUNDATION_EXPORT NSString *PFPercentOf(double watts, double whole);
NS_ASSUME_NONNULL_END

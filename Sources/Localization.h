#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
// Presentation only. Language selection never mutates AppleLanguages or region.
NSString *PFResolveLanguage(NSArray<NSString *> *languages);
NSString *PFLanguage(void);
NSString *PFLanguageOverride(void); // "system", "zh-Hans", "zh-Hant", "en"
BOOL PFSetLanguageOverride(NSString *choice);
NSString *PFLanguageName(NSString *choice);
void PFRefreshLocalization(void);
NSInteger PFPresentationRevision(void);
NSString *PFDecimalSeparator(void);
NSString *PFL(NSString *key);
NSString *PFLFormat(NSString *key, ...);
NSString *PFDecimal(double value, NSUInteger precision);
NSString *PFPercent(double percent, NSUInteger precision);
NSString *PFDuration(double minutes);
#ifdef PF_TESTING
void PFTestLocalization(NSString *root, NSArray<NSString *> *languages, NSString *region, NSString *choice);
#endif
NS_ASSUME_NONNULL_END

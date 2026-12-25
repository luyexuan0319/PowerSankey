#import <AppKit/AppKit.h>
#import "PowerFlow.h"
#import "UpdateChecker.h"

NS_ASSUME_NONNULL_BEGIN
FOUNDATION_EXPORT const CGFloat PFPanelWidth;
FOUNDATION_EXPORT const CGFloat PFPanelHeight;
FOUNDATION_EXPORT const CGFloat PFPanelCompactHeight;

typedef NS_ENUM(NSInteger,PFLoginItem){PFLoginUnavailable,PFLoginOff,PFLoginOn,PFLoginNeedsApproval};

@interface PFPanel : NSView
@property (nullable,copy) void (^chooseDemo)(NSString * _Nullable key);
@property (nullable,copy) void (^quitApp)(void);
@property (nullable,copy) void (^languageChanged)(void);
@property (nullable,copy) void (^heightChanged)(CGFloat height);
@property (nonatomic,getter=isExpanded) BOOL expanded;
@property (nonatomic) CGFloat maximumPanelHeight;
@property (nullable,copy) void (^expansionChanged)(BOOL expanded);
@property (nullable,copy) void (^toggleLogin)(void);
@property (nonatomic) PFLoginItem loginItem;
@property (nullable,copy) void (^updateAction)(void);
- (void)setUpdateStatus:(PFUpdateStatus)status version:(NSString *)version received:(int64_t)received total:(int64_t)total;
@property (nullable,nonatomic,copy) NSString *welcome; // one-time introduction, replaces the note
- (void)flash:(NSString *)message; // brief confirmation in the status line
- (void)setReading:(NSDictionary *)reading demoKey:(nullable NSString *)key;
- (NSDictionary *)diagnostic;
- (void)openInputs;
- (void)resetForMenuOpening;
- (void)simulateNodeClick:(PFRail)rail;
- (void)simulateDisclosureClick;
- (void)simulateOptionsClick;
- (void)simulateOptionAction:(NSString *)action;
- (void)scrollDetailToEndForAudit;
- (void)scrollDetailToTopForAudit;
- (void)openBattery;
- (void)openChip;
- (NSDictionary *)animationProbe;
- (void)setPulseDisplayed:(BOOL)displayed;
- (NSDictionary *)pulseProbe;
@end
NS_ASSUME_NONNULL_END

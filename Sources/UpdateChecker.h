#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, PFUpdateStatus) {
    PFUpdateIdle, PFUpdateChecking, PFUpdateCurrent, PFUpdateFailed,
    PFUpdateAvailable, PFUpdateDownloading, PFUpdateDownloadFailed, PFUpdateReady
};

@interface PFUpdateChecker : NSObject
@property (nonatomic, copy) void (^changed)(PFUpdateStatus status, NSString *version);
@property (nonatomic, copy) void (^reveal)(NSURL *app);
- (instancetype)initWithVersion:(NSString *)version defaults:(NSUserDefaults *)defaults;
- (void)checkIfNeeded;
- (void)performAction;
@end

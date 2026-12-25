#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, PFUpdateStatus) {
    PFUpdateIdle, PFUpdateChecking, PFUpdateCurrent, PFUpdateFailed,
    PFUpdateAvailable, PFUpdateDownloading, PFUpdateVerifying, PFUpdateDownloadFailed, PFUpdateReady,
    PFUpdateInstalling, PFUpdateInstallFailed
};

@interface PFUpdateChecker : NSObject
@property (nonatomic, copy) void (^changed)(PFUpdateStatus status, NSString *version, int64_t received, int64_t total);
@property (nonatomic, copy) void (^quitForUpdate)(void);
- (instancetype)initWithVersion:(NSString *)version defaults:(NSUserDefaults *)defaults;
- (void)checkIfNeeded;
- (void)performAction;
@end

#import <Foundation/Foundation.h>

typedef NS_ENUM(unsigned char, PFInstallResult) {
    PFInstallFailed, PFInstallInvalid, PFInstallSwapped
};

NSURL *PFUpdateArchive(void);
NSURL *PFExtractUpdate(NSURL *archive, NSDictionary *release, NSURL *directory);
int PFRunInstaller(NSString *version, NSString *digest);

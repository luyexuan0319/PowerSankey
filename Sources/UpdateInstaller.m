#import "UpdateInstaller.h"
#import <AppKit/AppKit.h>
#import <libproc.h>
#import <sys/stat.h>
#import <unistd.h>
#import <signal.h>

static BOOL sameDirectory(NSURL *url, struct stat expected) {
    struct stat current;
    return lstat(url.fileSystemRepresentation,&current)==0 && S_ISDIR(current.st_mode) &&
        current.st_dev==expected.st_dev && current.st_ino==expected.st_ino;
}

static BOOL reply(PFInstallResult result) {
    return write(STDOUT_FILENO,&result,1)==1;
}

static void pump(void) {
    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.05]];
}

typedef NS_ENUM(NSInteger, PFLaunchResult) {
    PFLaunchFailed, PFLaunchPending, PFLaunchConfirmed
};

static PFLaunchResult launch(NSURL *target) {
    NSWorkspaceOpenConfiguration *options = [NSWorkspaceOpenConfiguration configuration];
    options.activates = NO;
    options.createsNewApplicationInstance = YES;
    __block NSRunningApplication *app = nil;
    __block BOOL complete = NO;
    [NSWorkspace.sharedWorkspace openApplicationAtURL:target configuration:options
        completionHandler:^(NSRunningApplication *running,NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!error) app = running;
                complete = YES;
            });
        }];
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:30];
    while (!complete && deadline.timeIntervalSinceNow>0) pump();
    if (!complete) return PFLaunchPending; // Never swap files underneath a pending launch.
    if (!app || app.processIdentifier==getpid() ||
        ![app.bundleURL.URLByResolvingSymlinksInPath.path isEqual:target.URLByResolvingSymlinksInPath.path]) return PFLaunchFailed;
    NSDate *settled = nil;
    while (!app.terminated && deadline.timeIntervalSinceNow>0) {
        if (!settled && app.finishedLaunching) settled = [NSDate dateWithTimeIntervalSinceNow:1.5];
        if (settled && settled.timeIntervalSinceNow<=0) return PFLaunchConfirmed;
        pump();
    }
    return app.terminated ? PFLaunchFailed : PFLaunchPending;
}

int PFRunInstaller(NSString *version, NSString *digest) {
    // No paths are supplied on the command line. Only a running copy of
    // this very executable can request replacement of its own app bundle.
    signal(SIGPIPE,SIG_IGN);
    pid_t parent = getppid();
    NSBundle *bundle = NSBundle.mainBundle;
    NSURL *target = bundle.bundleURL;
    NSString *current = [bundle objectForInfoDictionaryKey:@"PFReleaseVersion"];
    char path[PROC_PIDPATHINFO_MAXSIZE];
    struct stat original, replacement, caller, executable;
    if (parent<=1 || proc_pidpath(parent,path,sizeof(path))<=0 ||
        stat(path,&caller) || stat(bundle.executableURL.fileSystemRepresentation,&executable) ||
        caller.st_dev!=executable.st_dev || caller.st_ino!=executable.st_ino ||
        ![bundle.bundleIdentifier isEqual:@"local.powersankey.mac.review24"] ||
        ![target.pathExtension isEqual:@"app"] || lstat(target.fileSystemRepresentation,&original) ||
        !S_ISDIR(original.st_mode) || !current.length ||
        [version compare:current options:NSNumericSearch]!=NSOrderedDescending)
        return 1;

    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *stage = [fm URLForDirectory:NSItemReplacementDirectory inDomain:NSUserDomainMask
                    appropriateForURL:target create:YES error:nil];
    if (!stage) return 1;
    NSURL *archive = PFUpdateArchive();
    NSURL *candidate = PFExtractUpdate(archive,@{@"version":version,@"digest":digest},stage);
    if (!candidate) {
        [fm removeItemAtURL:stage error:nil];
        reply(PFInstallInvalid);
        return 1;
    }
    // The old app remains runnable if the volume is read-only, the user
    // lacks permission, or the filesystem cannot atomically exchange both.
    if (getppid()!=parent || !sameDirectory(target,original) ||
        lstat(candidate.fileSystemRepresentation,&replacement) ||
        renamex_np(candidate.fileSystemRepresentation,target.fileSystemRepresentation,RENAME_SWAP)!=0) {
        [fm removeItemAtURL:stage error:nil];
        return 1;
    }
    BOOL acknowledged = reply(PFInstallSwapped);
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:15];
    while (acknowledged && getppid()==parent && limit.timeIntervalSinceNow>0) usleep(50000);
    BOOL exited = getppid()!=parent;
    if (!sameDirectory(target,replacement) || !sameDirectory(candidate,original)) return 1;
    PFLaunchResult result = exited ? launch(target) : PFLaunchFailed;
    // Leave the backup intact if Launch Services has not reported an outcome.
    if (result==PFLaunchPending) return 1;
    if (result==PFLaunchConfirmed) {
        if (sameDirectory(candidate,original)) [fm removeItemAtURL:stage error:nil];
        unlink(archive.fileSystemRepresentation);
        return 0;
    }
    // A failed launch or cancelled quit restores the previous bundle.
    if (!sameDirectory(target,replacement) || !sameDirectory(candidate,original) ||
        renamex_np(candidate.fileSystemRepresentation,target.fileSystemRepresentation,RENAME_SWAP)!=0) return 1;
    [fm removeItemAtURL:stage error:nil];
    if (exited) launch(target);
    return 1;
}

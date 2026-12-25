#import "UpdateChecker.h"
#import "UpdateInstaller.h"
#import <sys/stat.h>
#import <CommonCrypto/CommonDigest.h>

// GitHub tags use a public version independent of the older bundle numbering.
static BOOL validVersion(NSString *version) {
    if (![version isKindOfClass:NSString.class] || version.length > 26) return NO;
    NSArray *parts = [version componentsSeparatedByString:@"."];
    if (parts.count != 3) return NO;
    NSCharacterSet *invalid = [[NSCharacterSet characterSetWithCharactersInString:@"0123456789"] invertedSet];
    for (NSString *part in parts) {
        if (!part.length || part.length > 8 || (part.length > 1 && [part hasPrefix:@"0"]) ||
            [part rangeOfCharacterFromSet:invalid].location != NSNotFound) return NO;
    }
    return YES;
}

static int64_t packageSize(id value) {
    if (![value isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)value)==CFBooleanGetTypeID()) return 0;
    int64_t bytes = [value longLongValue];
    return bytes > 0 && bytes <= 64*1024*1024 && [value doubleValue]==bytes ? bytes : 0;
}

static NSDictionary *releaseInfo(NSData *data, NSInteger status) {
    if (status != 200 || !data.length) return nil;
    NSDictionary *release = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![release isKindOfClass:NSDictionary.class] ||
        ![release[@"draft"] isEqual:@NO] || ![release[@"prerelease"] isEqual:@NO]) return nil;
    NSString *tag = release[@"tag_name"];
    if (![tag isKindOfClass:NSString.class] || ![tag hasPrefix:@"v"]) return nil;
    NSString *version = [tag substringFromIndex:1];
    if (!validVersion(version) || ![release[@"assets"] isKindOfClass:NSArray.class]) return nil;
    NSString *name = [NSString stringWithFormat:@"PowerSankey-%@-macOS-Notarized.zip",version];
    for (NSDictionary *asset in release[@"assets"]) {
        if (![asset isKindOfClass:NSDictionary.class] || ![name isEqual:asset[@"name"]]) continue;
        NSString *digest = asset[@"digest"];
        if ([digest isKindOfClass:NSString.class] && digest.length == 71 && [digest hasPrefix:@"sha256:"] &&
            [[digest substringFromIndex:7] rangeOfCharacterFromSet:
             [[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef"] invertedSet]].location == NSNotFound)
            return @{@"version":version, @"digest":digest, @"size":@(packageSize(asset[@"size"]))};
    }
    return nil;
}

static NSURL *assetURL(NSString *version) {
    // Construct the URL locally. Never follow an arbitrary URL in the release JSON.
    return [NSURL URLWithString:[NSString stringWithFormat:
        @"https://github.com/luyexuan0319/PowerSankey/releases/download/v%@/PowerSankey-%@-macOS-Notarized.zip",
        version,version]];
}

static BOOL matchesDigest(NSURL *file, NSString *digest) {
    NSNumber *size = nil;
    if (![file getResourceValue:&size forKey:NSURLFileSizeKey error:nil] ||
        !size.unsignedLongLongValue || size.unsignedLongLongValue > 64*1024*1024) return NO;
    NSData *data = [NSData dataWithContentsOfURL:file options:NSDataReadingMappedIfSafe error:nil];
    if (!data.length) return NO;
    unsigned char hash[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, hash);
    NSMutableString *result = [NSMutableString stringWithString:@"sha256:"];
    for (size_t i=0;i<sizeof(hash);i++) [result appendFormat:@"%02x",hash[i]];
    return [result isEqual:digest];
}

static BOOL runTool(NSString *path, NSArray *arguments) {
    NSTask *task = [NSTask new];
    task.executableURL = [NSURL fileURLWithPath:path];
    task.arguments = arguments;
    task.standardOutput = task.standardError = NSFileHandle.fileHandleWithNullDevice;
    if (![task launchAndReturnError:nil]) return NO;
    [task waitUntilExit];
    return task.terminationStatus == 0;
}

static BOOL verifiedApp(NSURL *app, NSString *version) {
    // The leading equals sign tells codesign this is an inline requirement.
    NSString *requirement = @"=anchor apple generic and identifier \"local.powersankey.mac.review24\" "
        @"and certificate 1[field.1.2.840.113635.100.6.2.6] exists "
        @"and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = N4JW7X36MY";
    if (!runTool(@"/usr/bin/codesign",@[@"--verify",@"--strict",@"--all-architectures",@"-R",requirement,app.path]) ||
        !runTool(@"/usr/sbin/spctl",@[@"--assess",@"--type",@"execute",app.path])) return NO;
    NSURL *plist = [app URLByAppendingPathComponent:@"Contents/Info.plist"];
    NSDictionary *info = [NSDictionary dictionaryWithContentsOfURL:plist error:nil];
    return [version isEqual:info[@"PFReleaseVersion"]];
}

NSURL *PFUpdateArchive(void) {
    NSURL *root = [NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
    return [root URLByAppendingPathComponent:@"local.powersankey.mac.review24/Updates/update.zip"];
}

// Only unpack a private copy. Verify both the download and the exact copy
// that will be swapped into place, even after a quit or a cache change.
NSURL *PFExtractUpdate(NSURL *archive, NSDictionary *release, NSURL *directory) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *zip = [directory URLByAppendingPathComponent:@"payload.zip"];
    NSNumber *regular = nil;
    if (!directory || !validVersion(release[@"version"]) ||
        ![archive getResourceValue:&regular forKey:NSURLIsRegularFileKey error:nil] ||
        !regular.boolValue || ![fm copyItemAtURL:archive toURL:zip error:nil] ||
        !matchesDigest(zip,release[@"digest"])) return nil;
    NSURL *app = [directory URLByAppendingPathComponent:@"PowerSankey.app"];
    struct stat info;
    if (!runTool(@"/usr/bin/ditto",@[@"-x",@"-k",zip.path,directory.path]) ||
        lstat(app.fileSystemRepresentation,&info) || !S_ISDIR(info.st_mode) ||
        !verifiedApp(app,release[@"version"])) return nil;
    return app;
}

static BOOL cacheDownload(NSURL *zip, NSDictionary *release, NSURL *target) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *stage = [fm.temporaryDirectory URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
    NSDictionary *private = @{NSFilePosixPermissions:@0700};
    if (!target || ![fm createDirectoryAtURL:stage withIntermediateDirectories:NO attributes:private error:nil]) return NO;
    BOOL saved = NO;
    if (PFExtractUpdate(zip,release,stage) &&
        [fm createDirectoryAtURL:target.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:private error:nil]) {
        NSData *bytes = [NSData dataWithContentsOfURL:[stage URLByAppendingPathComponent:@"payload.zip"]];
        saved = [bytes writeToURL:target options:NSDataWritingAtomic error:nil];
    }
    [fm removeItemAtURL:stage error:nil];
    return saved;
}

// The serial URL session delegate queue delivers the last bytes before
// verification. Keep file checks off the main thread and report real bytes only.
@interface PFUpdateDownload : NSObject <NSURLSessionDownloadDelegate>
@property (copy) NSDictionary *metadata;
@property (copy) NSURL *archive;
@property (copy) void (^progress)(int64_t received, int64_t total, BOOL verifying);
@property (copy) void (^finished)(BOOL saved);
@end

@implementation PFUpdateDownload {
    BOOL _saved;
    int64_t _lastPercent;
}
- (void)URLSession:(NSURLSession *)session downloadTask:(NSURLSessionDownloadTask *)task
     didWriteData:(int64_t)bytes totalBytesWritten:(int64_t)received totalBytesExpectedToWrite:(int64_t)expected {
    int64_t total = packageSize(_metadata[@"size"]) ?: MAX(0,expected);
    int64_t percent = total ? (int64_t)(100.0*received/total) : received/16384;
    if (percent==_lastPercent) return;
    _lastPercent = percent;
    _progress(received,total,NO);
}
- (void)URLSession:(NSURLSession *)session downloadTask:(NSURLSessionDownloadTask *)task
    didFinishDownloadingToURL:(NSURL *)file {
    if (![task.response isKindOfClass:NSHTTPURLResponse.class] ||
        ((NSHTTPURLResponse *)task.response).statusCode!=200) return;
    NSNumber *size = nil;
    [file getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
    int64_t received = packageSize(size);
    int64_t total = packageSize(_metadata[@"size"]) ?: received;
    if (!received || received!=total) return;
    _progress(received,total,YES);
    _saved = cacheDownload(file,_metadata,_archive);
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    _finished(!error && _saved);
}
@end

static NSString *const stagedKey = @"PowerSankeyDownloadedRelease";
static NSString *const cacheKey = @"PowerSankeyLatestRelease";

@implementation PFUpdateChecker {
    NSString *_current;
    NSUserDefaults *_defaults;
    NSURLSessionTask *_request;
    NSDate *_retryAfter;
    BOOL _manual;
    NSDictionary *_available;
    BOOL _ready, _installing;
}

- (instancetype)initWithVersion:(NSString *)version defaults:(NSUserDefaults *)defaults {
    if ((self = [super init])) {
        _current = [version copy];
        _defaults = defaults;
    }
    return self;
}

- (void)showRelease:(NSDictionary *)release {
    NSString *version = release[@"version"];
    BOOL newer = validVersion(_current) && [version compare:_current options:NSNumericSearch] == NSOrderedDescending;
    _ready = newer && [[_defaults dictionaryForKey:stagedKey] isEqual:release] &&
        [self.archive checkResourceIsReachableAndReturnError:nil];
    _available = newer ? release : nil;
    PFUpdateStatus status = newer ? (_ready ? PFUpdateReady : PFUpdateAvailable) :
        (_manual ? PFUpdateCurrent : PFUpdateIdle);
    if (_changed) _changed(status, newer ? version : _current, 0, newer ? packageSize(release[@"size"]) : 0);
}

- (void)checkIfNeeded {
    if (_request || _installing) return;
    NSDictionary *cache = [_defaults dictionaryForKey:cacheKey];
    NSDate *date = cache[@"date"];
    if (validVersion(cache[@"version"]) && [cache[@"digest"] isKindOfClass:NSString.class]) {
        NSDictionary *release = @{@"version":cache[@"version"],@"digest":cache[@"digest"],
                                  @"size":@(packageSize(cache[@"size"]))};
        BOOL fresh = cache[@"size"] && [date isKindOfClass:NSDate.class] && date.timeIntervalSinceNow <= 0 && date.timeIntervalSinceNow > -86400;
        // Allow an already downloaded release to be installed offline.
        if (fresh || [[_defaults dictionaryForKey:stagedKey] isEqual:release]) {
            [self showRelease:release];
            if (fresh || _ready) return;
        }
    }
    if (_retryAfter.timeIntervalSinceNow <= 0) [self check];
}

- (NSURLSession *)session { return NSURLSession.sharedSession; }
- (NSURL *)archive { return PFUpdateArchive(); }

- (void)check {
    NSURL *url = [NSURL URLWithString:@"https://api.github.com/repos/luyexuan0319/PowerSankey/releases/latest"];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url
        cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:12];
    request.HTTPShouldHandleCookies = NO;
    [request setValue:@"PowerSankey" forHTTPHeaderField:@"User-Agent"];
    [request setValue:@"application/vnd.github+json" forHTTPHeaderField:@"Accept"];
    _request = [self.session dataTaskWithRequest:request
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            NSDictionary *release = !error && [response isKindOfClass:NSHTTPURLResponse.class]
                ? releaseInfo(data, ((NSHTTPURLResponse *)response).statusCode) : nil;
            dispatch_async(dispatch_get_main_queue(), ^{
                self->_request = nil;
                if (release) {
                    self->_retryAfter = nil;
                    NSMutableDictionary *cache = [release mutableCopy];
                    cache[@"date"] = NSDate.date;
                    [self->_defaults setObject:cache forKey:cacheKey];
                    [self showRelease:release];
                } else {
                    self->_retryAfter = [NSDate dateWithTimeIntervalSinceNow:3600];
                    if (self->_manual && self.changed) self.changed(PFUpdateFailed, self->_current, 0, 0);
                }
                self->_manual = NO;
            });
        }];
    [_request resume];
}

// A second instance of our own executable performs the swap. It signals
// success before the old menu bar app quits, then waits for its exit.
- (PFInstallResult)startInstaller:(NSDictionary *)release {
    NSTask *task = [NSTask new];
    task.executableURL = NSBundle.mainBundle.executableURL;
    task.arguments = @[@"--install-update",release[@"version"],release[@"digest"]];
    NSPipe *reply = [NSPipe pipe];
    task.standardOutput = reply;
    if (![task launchAndReturnError:nil]) return PFInstallFailed;
    NSData *data = [reply.fileHandleForReading readDataOfLength:1];
    return data.length ? *(const unsigned char *)data.bytes : PFInstallFailed;
}

- (void)install:(NSDictionary *)release {
    _installing = YES;
    if (_changed) _changed(PFUpdateInstalling,release[@"version"],0,0);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
        PFInstallResult result = [self startInstaller:release];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (result == PFInstallSwapped) {
                if (self.quitForUpdate) self.quitForUpdate();
                return;
            }
            self->_installing = NO;
            if (result == PFInstallInvalid) {
                self->_ready = NO;
                [self->_defaults removeObjectForKey:stagedKey];
            }
            if (self.changed) self.changed(self->_ready ? PFUpdateInstallFailed : PFUpdateDownloadFailed,release[@"version"],0,0);
        });
    });
}

- (void)performAction {
    if (_installing) return;
    if (!_available) {
        _manual = YES;
        if (_changed) _changed(PFUpdateChecking,_current,0,0);
        if (!_request) [self check];
        return;
    }
    if (_request) return;
    if (_ready) { [self install:_available]; return; }
    NSDictionary *release = _available;
    NSString *version = release[@"version"];
    if (_changed) _changed(PFUpdateDownloading,version,0,packageSize(release[@"size"]));
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:assetURL(version)
        cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:60];
    request.HTTPShouldHandleCookies = NO;
    PFUpdateDownload *download = [PFUpdateDownload new];
    download.metadata = release;
    download.archive = self.archive;
    download.progress = ^(int64_t received, int64_t total, BOOL verifying) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self.changed) self.changed(verifying ? PFUpdateVerifying : PFUpdateDownloading,version,received,total);
        });
    };
    download.finished = ^(BOOL saved) {
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_request = nil;
            self->_ready = saved;
            if (saved) [self->_defaults setObject:release forKey:stagedKey];
            else [self->_defaults removeObjectForKey:cacheKey];
            if (self.changed) self.changed(saved ? PFUpdateReady : PFUpdateDownloadFailed,version,0,0);
        });
    };
    _request = [self.session downloadTaskWithRequest:request];
    _request.delegate = download;
    [_request resume];
}
@end

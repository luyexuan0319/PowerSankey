#import "UpdateChecker.h"
#import <unistd.h>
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
            return @{@"version":version, @"digest":digest};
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

// Only publish a verified app. A unique folder keeps existing downloads intact.
static NSURL *prepareDownload(NSURL *zip, NSDictionary *release, NSURL *downloads) {
    if (!downloads || !matchesDigest(zip,release[@"digest"])) return nil;
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *stage = [fm.temporaryDirectory URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
    if (![fm createDirectoryAtURL:stage withIntermediateDirectories:NO attributes:@{NSFilePosixPermissions:@0700} error:nil]) return nil;
    NSURL *app = [stage URLByAppendingPathComponent:@"PowerSankey.app"];
    NSString *version = release[@"version"];
    NSURL *result = nil;
    if (runTool(@"/usr/bin/ditto",@[@"-x",@"-k",zip.path,stage.path]) && verifiedApp(app,version)) {
        for (int i=1;i<=100;i++) {
            NSString *name = [@"PowerSankey " stringByAppendingString:version];
            if (i>1) name = [name stringByAppendingFormat:@" (%d)",i];
            NSURL *folder = [downloads URLByAppendingPathComponent:name isDirectory:YES];
            NSError *error = nil;
            if (![fm createDirectoryAtURL:folder withIntermediateDirectories:NO attributes:nil error:&error]) {
                if (error.code == NSFileWriteFileExistsError) continue;
                break;
            }
            NSURL *target = [folder URLByAppendingPathComponent:@"PowerSankey.app"];
            if ([fm moveItemAtURL:app toURL:target error:nil]) {
                [fm createSymbolicLinkAtURL:[folder URLByAppendingPathComponent:@"Applications"]
                         withDestinationURL:[NSURL fileURLWithPath:@"/Applications"] error:nil];
                result = target;
            } else {
                // Only remove the directory if still empty.
                rmdir(folder.fileSystemRepresentation);
            }
            break;
        }
    }
    [fm removeItemAtURL:stage error:nil];
    return result;
}

static NSString *const cacheKey = @"PowerSankeyLatestRelease";

@implementation PFUpdateChecker {
    NSString *_current;
    NSUserDefaults *_defaults;
    NSURLSessionTask *_request;
    NSDate *_retryAfter;
    BOOL _manual;
    NSDictionary *_available;
    NSURL *_download;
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
    if (![_available isEqual:release]) _download = nil;
    _available = newer ? release : nil;
    PFUpdateStatus status = newer ? (_download ? PFUpdateReady : PFUpdateAvailable) :
        (_manual ? PFUpdateCurrent : PFUpdateIdle);
    if (_changed) _changed(status, newer ? version : _current);
}

- (void)checkIfNeeded {
    if (_request) return;
    NSDictionary *cache = [_defaults dictionaryForKey:cacheKey];
    NSDate *date = cache[@"date"];
    if (validVersion(cache[@"version"]) && [cache[@"digest"] isKindOfClass:NSString.class] &&
        [date isKindOfClass:NSDate.class] && date.timeIntervalSinceNow <= 0 && date.timeIntervalSinceNow > -86400) {
        [self showRelease:@{@"version":cache[@"version"],@"digest":cache[@"digest"]}];
        return;
    }
    if (_retryAfter.timeIntervalSinceNow <= 0) [self check];
}

- (NSURLSession *)session { return NSURLSession.sharedSession; }
- (NSURL *)downloadsDirectory {
    return [NSFileManager.defaultManager URLsForDirectory:NSDownloadsDirectory inDomains:NSUserDomainMask].firstObject;
}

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
                    if (self->_manual && self.changed) self.changed(PFUpdateFailed, self->_current);
                }
                self->_manual = NO;
            });
        }];
    [_request resume];
}

- (void)performAction {
    if (!_available) {
        _manual = YES;
        if (_changed) _changed(PFUpdateChecking,_current);
        if (!_request) [self check];
        return;
    }
    if (_request) return;
    if (_download && [_download checkResourceIsReachableAndReturnError:nil]) {
        if (_reveal) _reveal(_download);
        return;
    }
    NSDictionary *release = _available;
    NSString *version = release[@"version"];
    if (_changed) _changed(PFUpdateDownloading,version);
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:assetURL(version)
        cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:60];
    request.HTTPShouldHandleCookies = NO;
    _request = [self.session downloadTaskWithRequest:request
        completionHandler:^(NSURL *file, NSURLResponse *response, NSError *error) {
            NSURL *downloads = self.downloadsDirectory;
            NSURL *app = !error && [response isKindOfClass:NSHTTPURLResponse.class] &&
                ((NSHTTPURLResponse *)response).statusCode == 200 ? prepareDownload(file,release,downloads) : nil;
            dispatch_async(dispatch_get_main_queue(), ^{
                self->_request = nil;
                self->_download = app;
                if (!app) [self->_defaults removeObjectForKey:cacheKey];
                if (self.changed) self.changed(app ? PFUpdateReady : PFUpdateDownloadFailed,version);
                if (app && self.reveal) self.reveal(app);
            });
        }];
    [_request resume];
}
@end

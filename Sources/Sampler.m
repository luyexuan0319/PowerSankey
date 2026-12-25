#import "Sampler.h"
#import "PowerFlow.h"
#import "TelemetryMath.h"
#import <IOKit/IOKitLib.h>
#import <IOKit/ps/IOPowerSources.h>
#import <IOKit/ps/IOPSKeys.h>
#include <dlfcn.h>
#include <stddef.h>

static id num(double x) { return isfinite(x) ? @(x) : NSNull.null; }
static double readNum(id x) { return [x isKindOfClass:NSNumber.class] ? [x doubleValue] : NAN; }
static NSDictionary *dictionary(id x) { return [x isKindOfClass:NSDictionary.class] ? x : @{}; }
static double signedNumber(id x) {
    return [x isKindOfClass:NSNumber.class] ? signedRegistryValue([x doubleValue],[x unsignedLongLongValue]) : NAN;
}
static NSDictionary *registry(const char *klass) {
    io_service_t service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(klass));
    if (!service) return @{};
    CFMutableDictionaryRef props = NULL;
    kern_return_t result = IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0);
    IOObjectRelease(service);
    NSDictionary *value = CFBridgingRelease(props);
    return result == KERN_SUCCESS ? dictionary(value) : @{};
}
static NSDictionary *powerSource(void) {
    CFTypeRef info = IOPSCopyPowerSourcesInfo();
    if (!info) return @{};
    CFArrayRef sources = IOPSCopyPowerSourcesList(info);
    NSDictionary *best = @{};
    if (sources) {
        for (CFIndex i = 0; i < CFArrayGetCount(sources); ++i) {
            CFTypeRef item = CFArrayGetValueAtIndex(sources, i);
            NSDictionary *d = dictionary((__bridge NSDictionary *)IOPSGetPowerSourceDescription(info,item));
            if ([d[@kIOPSTypeKey] isEqual:@kIOPSInternalBatteryType] ||
                [d[@kIOPSTransportTypeKey] isEqual:@kIOPSInternalType]) { best = [d copy]; break; }
        }
        CFRelease(sources);
    }
    CFRelease(info);
    return best;
}
// AppleSMC standard 80-byte key read ABI; commands 9 (size/type) and 5 (read).
typedef struct { uint8_t major, minor, build, reserved; uint16_t release; } SMCVersion;
typedef struct { uint16_t version, length; uint32_t cpu, gpu, memory; } SMCLimit;
typedef struct { uint32_t size, type; uint8_t attributes; } SMCInfo;
typedef struct {
    uint32_t key; SMCVersion version; SMCLimit limit; SMCInfo info;
    uint8_t result, status, command; uint32_t argument; uint8_t bytes[32];
} SMCRequest;
_Static_assert(sizeof(SMCRequest) == 80, "Unexpected SMC payload size");
_Static_assert(offsetof(SMCRequest, command) == 42, "Unexpected SMC command offset");
_Static_assert(offsetof(SMCRequest, bytes) == 48, "Unexpected SMC value offset");

@interface PFSMC : NSObject
- (double)read:(const char *)key;
- (double)read:(const char *)key intsLittleEndian:(BOOL)little;
@end
@implementation PFSMC {
    io_connect_t _connection;
    NSMutableDictionary<NSNumber *, id> *_metadata;
}
- (instancetype)init {
    if (!(self = [super init])) return nil;
    io_iterator_t iter = 0;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleSMC"), &iter) == KERN_SUCCESS) {
        io_service_t service;
        while ((service = IOIteratorNext(iter))) {
            io_name_t name = {0};
            IORegistryEntryGetName(service, name);
            if (strcmp(name,"AppleSMCKeysEndpoint") == 0) {
                IOServiceOpen(service, mach_task_self(), 0, &_connection);
            }
            IOObjectRelease(service);
            if (_connection) break;
        }
        IOObjectRelease(iter);
    }
    if (!_connection) {
        io_service_t service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"));
        if (service) {
            IOServiceOpen(service, mach_task_self(), 0, &_connection);
            IOObjectRelease(service);
        }
    }
    _metadata = [NSMutableDictionary new];
    return self;
}
- (void)dealloc { if (_connection) IOServiceClose(_connection); }
- (BOOL)exchange:(const SMCRequest *)request result:(SMCRequest *)out {
    size_t size = sizeof(*out);
    return _connection && IOConnectCallStructMethod(_connection, 2, request, sizeof(*request), out, &size) == KERN_SUCCESS
        && size == sizeof(*out) && out->result == 0;
}
- (double)read:(const char *)key { return [self read:key intsLittleEndian:NO]; }
- (double)read:(const char *)key intsLittleEndian:(BOOL)little {
    if (!_connection) return NAN;
    uint32_t code = fourCC(key);
    SMCInfo info = {0};
    id cache = _metadata[@(code)];
    if (cache == NSNull.null) return NAN;
    if (cache) {
        [cache getValue:&info size:sizeof(info)];
    } else {
        SMCRequest query = {.key=code,.command=9}, response = {0};
        if (![self exchange:&query result:&response] || !response.info.size || response.info.size > 32) {
            if (response.result == 132) _metadata[@(code)] = NSNull.null;
            return NAN;
        }
        info = response.info;
        _metadata[@(code)] = [NSValue valueWithBytes:&info objCType:@encode(SMCInfo)];
    }
    SMCRequest query = {.key=code,.info=info,.command=5}, response = {0};
    if (![self exchange:&query result:&response]) return NAN;
    if (little && info.size == 2 && (info.type == fourCC("si16") || info.type == fourCC("ui16"))) {
        uint8_t temp = response.bytes[0]; response.bytes[0] = response.bytes[1]; response.bytes[1] = temp;
    }
    return decodeSMC(info.type, response.bytes, info.size);
}
@end

// IOReport is private and optional. No helper, entitlement, or sudo is needed.
// macOS 27 AppleCLPC mapping data: macmon (MIT), see THIRD-PARTY-NOTICES.txt.
typedef struct { const char *driver; uint32_t package, cpu, gpu, ane, dram, dcs; } CLPC;
static const CLPC mappings[] = {
    {"AppleT6000CLPCv3",0x3c7af4b5,0x47479059,0x4519bf1e,0x9aaa17f8,0xd6ca0cfb,0x05cac729},
    {"AppleT6002CLPC",0xe16c1380,0xb501816b,0x9e2c3e8b,0x14d5a574,0x76704b08,0x2d7b7fb2},
    {"AppleT6020CLPC",0x9877104c,0xe301cd75,0x8f34cc7a,0x7415fb0f,0x26244bb6,0x5f31a20f},
    {"AppleT6022CLPC",0xef56ddf3,0x76f5fd21,0x90624499,0x3c097307,0xe8f2ddf9,0xfa865a91},
    {"AppleT6030CLPC",0xd9ac8450,0xbe03a01a,0x472d6c9c,0xb8990c38,0x23809c0f,0xb5944c6a},
    {"AppleT6031CLPC",0xfc3fce99,0xd81e0084,0x1085f98b,0x313a3be1,0x65ff699d,0x10cb1f6a},
    {"AppleT6032CLPC",0xfaa8ecc3,0xf4a21308,0x85e80513,0x63dc8e25,0x63dcaae5,0x8cc13c13},
    {"AppleT6041CLPC",0xf70848a3,0x263cf1f0,0x22e4cf59,0x7849fb5c,0xfe932624,0x8fc8575c},
    {"AppleT6050CLPC",0x958cfda5,0xd3ab60bb,0x27cd4ce5,0x8c0f1c59,0xf3c81737,0x3d89affa},
    {"AppleT6050dCLPC",0x9ee79a95,0x18b3010e,0xedeca11a,0x188bd883,0xa33196f9,0x0b3c717e},
    {"AppleT8103CLPCv3",0xd6858d06,0x2cdd31f2,0x21becf42,0x0667fb81,0xc0c20839,0x31d3e1e7},
    {"AppleT8112CLPC",0x824bcad4,0xb5435137,0x638d9d52,0xea089c36,0x8b6e0faa,0x9a6e145a},
    {"AppleT8122CLPC",0x9709cb31,0x54b51c99,0xce2dd9dc,0x960afe2f,0x0b9641d3,0x0d802b66},
    {"AppleT8132CLPC",0x6ab990d0,0x4a854d94,0x3b3e3b79,0x1ff4a9ec,0x9a44d225,0xe34048d2},
    {"AppleT8140CLPC",0x7f14616c,0x9bf54436,0xef70589c,0x569d941b,0x035f5005,0x53442391},
    {"AppleT8142CLPC",0xa65ab9a8,0x43708744,0x6a010933,0xbc5efdf0,0xe13633aa,0x2b8d7fec},
    {"AppleT8152CLPC",0xf6ed063b,0x485d4bfc,0x11784654,0x9380c6bb,0xe17c13bf,0x4e80dc41}
};
static NSDictionary *clpcChannel(uint64_t driver, uint32_t index, uint32_t key, NSString *name) {
    uint64_t idValue = ((uint64_t)index << 32) | key;
    uint64_t type = 1ULL | (2ULL << 16) | (1ULL << 32);
    uint64_t unit = (3ULL << 56) | (118ULL << 32); // nJ
    return [@{@"DriverID":@(driver),@"DriverName":@"AppleCLPC",
         @"IOReportGroupName":@"CLPC",@"IOReportSubGroupName":@"Energy Counters",
         @"IOReportChannelInfo":@{@"IOReportChannelUnit":@(unit)},
         @"LegendChannel":@[@(idValue), @(type), name]} mutableCopy];
}
static void addCLPC(NSMutableArray *channels) {
    io_iterator_t iter = 0;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleCLPC"), &iter) != KERN_SUCCESS) return;
    io_service_t service;
    while ((service = IOIteratorNext(iter))) {
        uint64_t driver = 0;
        kern_return_t ok = IORegistryEntryGetRegistryEntryID(service, &driver);
        id bundle = CFBridgingRelease(IORegistryEntryCreateCFProperty(service, CFSTR("CFBundleIdentifier"), kCFAllocatorDefault, 0));
        if (![bundle isKindOfClass:NSString.class]) {
            io_name_t name = {0};
            if (IORegistryEntryGetName(service, name) == KERN_SUCCESS) bundle = [NSString stringWithUTF8String:name];
        }
        IOObjectRelease(service);
        if (ok != KERN_SUCCESS || ![bundle isKindOfClass:NSString.class]) continue;
        for (size_t i = 0; i < sizeof(mappings)/sizeof(mappings[0]); ++i) {
            const CLPC *m = &mappings[i];
            NSString *suffix = [NSString stringWithUTF8String:m->driver];
            if (![bundle isEqualToString:suffix] &&
                ![bundle isEqualToString:[@"com.apple.driver." stringByAppendingString:suffix]]) continue;
            [channels addObjectsFromArray:@[
               clpcChannel(driver,9,m->package,@"Package Energy"), clpcChannel(driver,16,m->cpu,@"CPU Energy"),
               clpcChannel(driver,25,m->gpu,@"GPU Energy"), clpcChannel(driver,24,m->ane,@"ANE"),
               clpcChannel(driver,26,m->dram,@"DRAM"), clpcChannel(driver,27,m->dcs,@"DCS")
            ]];
            break;
        }
    }
    IOObjectRelease(iter);
}
static NSString *railName(NSString *raw) {
    if ([raw isEqualToString:@"Package Energy"]) return @"package";
    if ([raw isEqualToString:@"CPU Energy"] || ([raw hasPrefix:@"DIE_"] && [raw hasSuffix:@"_CPU Energy"])) return @"cpu";
    if ([raw isEqualToString:@"GPU Energy"] || ([raw hasPrefix:@"DIE_"] && [raw hasSuffix:@"_GPU Energy"])) return @"gpu";
    if ([raw isEqualToString:@"ANE"] || [raw isEqualToString:@"ANE0"] || [raw isEqualToString:@"ANE1"] || [raw hasPrefix:@"ANE0_"] || [raw hasPrefix:@"ANE1_"]) return @"ane";
    if ([raw isEqualToString:@"DRAM"] || [raw isEqualToString:@"DRAM0"] || [raw isEqualToString:@"DRAM1"] || [raw hasPrefix:@"DRAM0_"] || [raw hasPrefix:@"DRAM1_"]) return @"dram";
    if ([raw isEqualToString:@"DCS"] || [raw isEqualToString:@"DCS0"] || [raw isEqualToString:@"DCS1"] || [raw hasPrefix:@"DCS0_"] || [raw hasPrefix:@"DCS1_"]) return @"dcs";
    return nil;
}
@interface PFEnergyReport : NSObject
- (void)record;
- (NSDictionary *)wattsWithRailsFrom:(double *)railsFrom;
- (void)resetWindow;
@end
@implementation PFEnergyReport {
    void *_lib;
    CFTypeRef _subscription;
    CFMutableDictionaryRef _channels;
    NSMutableArray *_history;
    NSMutableArray<NSNumber *> *_times;
    NSInteger _osMajor;
    CFDictionaryRef (*_copyAll)(uint64_t,uint64_t);
    CFTypeRef (*_subscribe)(void *,CFMutableDictionaryRef,CFMutableDictionaryRef *,uint64_t,CFTypeRef);
    CFDictionaryRef (*_samples)(CFTypeRef,CFMutableDictionaryRef,CFTypeRef);
    CFDictionaryRef (*_delta)(CFDictionaryRef,CFDictionaryRef,CFTypeRef);
    CFStringRef (*_group)(CFDictionaryRef);
    CFStringRef (*_name)(CFDictionaryRef);
    CFStringRef (*_unit)(CFDictionaryRef);
    int64_t (*_value)(CFDictionaryRef,int);
}
- (instancetype)init {
    if (!(self = [super init])) return nil;
    _history = [NSMutableArray new]; _times = [NSMutableArray new];
    _osMajor = NSProcessInfo.processInfo.operatingSystemVersion.majorVersion;
    _lib = dlopen("/usr/lib/libIOReport.dylib", RTLD_LAZY | RTLD_LOCAL);
    if (!_lib) return self;
    _copyAll = dlsym(_lib,"IOReportCopyAllChannels");
    _subscribe = dlsym(_lib,"IOReportCreateSubscription");
    _samples = dlsym(_lib,"IOReportCreateSamples");
    _delta = dlsym(_lib,"IOReportCreateSamplesDelta");
    _group = dlsym(_lib,"IOReportChannelGetGroup");
    _name = dlsym(_lib,"IOReportChannelGetChannelName");
    _unit = dlsym(_lib,"IOReportChannelGetUnitLabel");
    _value = dlsym(_lib,"IOReportSimpleGetIntegerValue");
    if (!_copyAll || !_subscribe || !_samples || !_delta || !_group || !_name || !_unit || !_value) return self;
    CFDictionaryRef all = _copyAll(0,0);
    if (!all) return self;
    NSMutableArray *selected = [NSMutableArray new];
    id items = (__bridge id)CFDictionaryGetValue(all, CFSTR("IOReportChannels"));
    if ([items isKindOfClass:NSArray.class]) for (id ch in items) {
        if (![ch isKindOfClass:NSDictionary.class]) continue;
        CFDictionaryRef item = (__bridge CFDictionaryRef)ch;
        NSString *group = (__bridge NSString *)_group(item);
        NSString *name = (__bridge NSString *)_name(item);
        if ([group isEqualToString:@"Energy Model"] && railName(name)) [selected addObject:ch];
    }
    if (_osMajor >= 27) addCLPC(selected);
    if (selected.count) {
        CFMutableDictionaryRef wanted = CFDictionaryCreateMutableCopy(kCFAllocatorDefault,0,all);
        if (wanted) {
            CFDictionarySetValue(wanted, CFSTR("IOReportChannels"), (__bridge CFTypeRef)selected);
            _subscription = _subscribe(NULL,wanted,&_channels,0,NULL);
            CFRelease(wanted);
        }
    }
    CFRelease(all);
    return self;
}
- (void)resetWindow { [_history removeAllObjects]; [_times removeAllObjects]; }
- (void)dealloc {
    [self resetWindow];
    if (_subscription) CFRelease(_subscription);
    if (_channels) CFRelease(_channels);
    if (_lib) dlclose(_lib);
}
- (void)record {
    if (!_subscription || !_channels) return;
    CFDictionaryRef current = _samples(_subscription,_channels,NULL);
    if (!current) { [self resetWindow]; return; }
    double now = NSProcessInfo.processInfo.systemUptime;
    [_history addObject:CFBridgingRelease(current)]; [_times addObject:@(now)];
    // Keep one snapshot at or beyond the far edge of the comparison span.
    while (_times.count > 2 && _times[1].doubleValue <= now-PF_RAIL_DELAY-PF_POWER_SPAN) {
        [_history removeObjectAtIndex:0]; [_times removeObjectAtIndex:0];
    }
}
- (NSDictionary *)wattsWithRailsFrom:(double *)railsFrom {
    size_t count = _times.count;
    if (count < 2) return @{};
    double times[count];
    for (size_t i = 0; i < count; ++i) times[i] = _times[i].doubleValue;
    PFWindow window;
    if (!alignWindow(times,count,&window)) return @{};
    *railsFrom = window.railsFrom;
    double elapsed = times[window.to]-times[window.from];
    CFDictionaryRef change = elapsed <= 12 ? _delta((__bridge CFDictionaryRef)_history[window.from],
                                                    (__bridge CFDictionaryRef)_history[window.to],NULL) : NULL;
    if (!change) return @{};
    NSMutableDictionary *legacy = [NSMutableDictionary new], *clpc = [NSMutableDictionary new];
    id items = (__bridge id)CFDictionaryGetValue(change, CFSTR("IOReportChannels"));
    if ([items isKindOfClass:NSArray.class]) for (id ch in items) {
        if (![ch isKindOfClass:NSDictionary.class]) continue;
        CFDictionaryRef item = (__bridge CFDictionaryRef)ch;
        NSString *name = (__bridge NSString *)_name(item);
        NSString *key = railName(name);
        if (!key) continue;
        NSString *group = (__bridge NSString *)_group(item);
        BOOL newCounter = [group isEqualToString:@"CLPC"];
        if (!newCounter && ![group isEqualToString:@"Energy Model"]) continue;
        NSString *unit = [(__bridge NSString *)_unit(item) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        double scale = [unit isEqualToString:@"mJ"] ? 1e-3 :
            (([unit isEqualToString:@"uJ"] || [unit isEqualToString:@"µJ"] || [unit isEqualToString:@"μJ"]) ? 1e-6 :
             ([unit isEqualToString:@"nJ"] ? 1e-9 : NAN));
        double power = energyWatts(_value(item,0), scale, elapsed);
        if (!isfinite(power)) continue;
        // 27 can expose legacy rails without incrementing them. Do not claim they are measured zero.
        if (_osMajor >= 27 && !newCounter && ![key isEqualToString:@"gpu"]) continue;
        NSMutableDictionary *target = newCounter ? clpc : legacy;
        target[key] = @([target[key] doubleValue] + power);
    }
    CFRelease(change);
    NSMutableDictionary *rails = [legacy mutableCopy];
    for (NSString *k in clpc) {
        if ([clpc[k] doubleValue] > 0 || (![k isEqualToString:@"package"] && ![k isEqualToString:@"cpu"] && ![k isEqualToString:@"gpu"] && [clpc[@"cpu"] doubleValue] > 0)) {
            rails[k] = clpc[k];
        }
    }
    double package = readNum(rails[@"package"]), cpu = readNum(rails[@"cpu"]), gpu = readNum(rails[@"gpu"]);
    // On macOS 27, don't trust a package reading unless the CPU channel is advancing
    // and the package can contain it. Frozen legacy CPU counters must never turn into "Other".
    if (package > .01 && (_osMajor < 27 || cpu > .005) &&
        (!isfinite(cpu) || package+.05>=cpu) &&
        (!isfinite(gpu) || package+.05>=gpu)) {
        rails[@"chip"] = @(package); rails[@"chipSource"] = @"IOReport · 芯片封装";
        rails[@"chipComplete"]=@YES;
    } else if (isfinite(cpu) || isfinite(gpu) || rails[@"ane"] || rails[@"dram"] || rails[@"dcs"]) {
        double sum = isfinite(cpu)?cpu:0;
        for (NSString *key in @[@"gpu",@"ane",@"dram",@"dcs"]) sum += [rails[key] doubleValue];
        BOOL complete=cpu>0 && isfinite(gpu) && rails[@"ane"]!=nil && rails[@"dram"]!=nil && rails[@"dcs"]!=nil;
        rails[@"chip"] = @(sum);
        rails[@"chipComplete"]=@(complete);
        rails[@"chipSource"]=complete?@"IOReport · 芯片分项合计":@"IOReport · 部分芯片实测";
    }
    return rails;
}
@end

static BOOL internalDiskCounters(uint64_t *total) {
    io_service_t ctrl = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleNVMeController"));
    if (!ctrl) return NO;
    io_iterator_t iter = 0;
    kern_return_t status = IORegistryEntryCreateIterator(ctrl,kIOServicePlane,kIORegistryIterateRecursively,&iter);
    IOObjectRelease(ctrl);
    if (status != KERN_SUCCESS) return NO;
    io_service_t entry;
    BOOL found = NO;
    uint64_t count = 0;
    while ((entry = IOIteratorNext(iter))) {
        if (IOObjectConformsTo(entry,"IOBlockStorageDriver")) {
            NSDictionary *stats = dictionary(CFBridgingRelease(IORegistryEntryCreateCFProperty(entry,CFSTR("Statistics"),kCFAllocatorDefault,0)));
            id r=stats[@"Bytes (Read)"], w=stats[@"Bytes (Write)"];
            if ([r isKindOfClass:NSNumber.class] && [w isKindOfClass:NSNumber.class]) {
                count += [r unsignedLongLongValue]+[w unsignedLongLongValue];
                found=YES;
            }
        }
        IOObjectRelease(entry);
    }
    IOObjectRelease(iter);
    if (found) *total=count;
    return found;
}

static double usbOutWatts(NSDictionary *battery) {
    id ports = battery[@"PowerOutDetails"];
    if (![ports isKindOfClass:NSArray.class]) return NAN;
    if ([ports count]==0) return 0;
    double total=0;
    NSUInteger measured=0;
    for (id raw in ports) {
        NSDictionary *d=dictionary(raw);
        // The field is named Watts, but firmware reports actual output in milliwatts.
        double w=sane(readNum(d[@"Watts"])/1000.0,0,65);
        if (isfinite(w)) { total+=w; measured++; }
    }
    return measured==[ports count]?total:NAN;
}

enum { PFTraceCapacity = 24 };
@implementation PFSampler {
    double _railTimes[PFTraceCapacity], _adapterTrace[PFTraceCapacity], _batteryTrace[PFTraceCapacity], _systemTrace[PFTraceCapacity];
    size_t _traceCount;
    BOOL _littleEndianBattery, _batteryOrderKnown;
    double _chargingState;
    PFSMC *_smc;
    PFEnergyReport *_energy;
    uint64_t _diskBefore;
    double _diskAt;
    PFCrossCheck _crossCheck;
    PFBatteryDirection _direction;
    NSString *_sourceKey;
    NSUInteger _transientFrames;
}
- (instancetype)init {
    if(!(self = [super init])) return nil;
    _smc = [PFSMC new];
    _energy = [PFEnergyReport new];
    return self;
}
// Rails are averaged together, so input − battery = system holds for the means too.
- (void)trace {
    if (!_batteryOrderKnown) return; // the first full sample settles the byte order
    [_energy record];
    if (_traceCount == PFTraceCapacity) {
        size_t bytes = (PFTraceCapacity-1)*sizeof(double);
        memmove(_railTimes,_railTimes+1,bytes); memmove(_adapterTrace,_adapterTrace+1,bytes);
        memmove(_batteryTrace,_batteryTrace+1,bytes); memmove(_systemTrace,_systemTrace+1,bytes);
        _traceCount--;
    }
    size_t i = _traceCount++;
    _adapterTrace[i] = sane([_smc read:"PDTR"],0,700);
    _batteryTrace[i] = batteryVI([_smc read:"B0AC" intsLittleEndian:_littleEndianBattery],
                                 [_smc read:"B0AV" intsLittleEndian:_littleEndianBattery]);
    _systemTrace[i] = sane([_smc read:"PSTR"],.001,700);
    _railTimes[i] = NSProcessInfo.processInfo.systemUptime;
}
- (void)resetWindow { _traceCount=0; _chargingState=NAN; [_energy resetWindow]; _diskAt=0; _direction=(PFBatteryDirection){0}; _crossCheck=(PFCrossCheck){0}; _sourceKey=nil; _transientFrames=0; }
- (NSDictionary *)sample {
    NSDictionary *power = powerSource(), *battery = registry("AppleSmartBattery");
    double installed=readNum(battery[@"BatteryInstalled"]);
    if(!isfinite(installed)) installed=readNum(power[@kIOPSIsPresentKey]);
    if(!isfinite(installed)&&(power.count || isfinite(readNum(battery[@"Voltage"])))) installed=1;
    BOOL hasBattery=installed!=0; // unknown remains unknown downstream
    int plugged = -1; // unknown
    NSString *state = power[@kIOPSPowerSourceStateKey];
    if ([state isEqual:@kIOPSACPowerValue]) plugged = 1;
    else if ([state isEqual:@kIOPSBatteryPowerValue]) plugged = 0;
    if ([battery[@"ExternalConnected"] isKindOfClass:NSNumber.class]) plugged = [battery[@"ExternalConnected"] boolValue] ? 1 : 0;
    if (!hasBattery) plugged = 1;
    double charging = readNum(power[@kIOPSIsChargingKey]);
    if (!isfinite(charging)) charging = readNum(battery[@"IsCharging"]);
    double fullyCharged=readNum(battery[@"FullyCharged"]);
    double cap = readNum(power[@kIOPSCurrentCapacityKey]), maxCap = readNum(power[@kIOPSMaxCapacityKey]);
    if (!(maxCap > 0) && battery.count) {
        cap = readNum(battery[@"CurrentCapacity"]); maxCap = readNum(battery[@"MaxCapacity"]);
    }
    double pct = (hasBattery && maxCap > 0) ? sane(100 * cap / maxCap,0,100) : NAN;
    double minutes = charging == 1 ? sane(readNum(power[@kIOPSTimeToFullChargeKey]), 0, 1440) : NAN;
    double regTemp = sane(readNum(battery[@"Temperature"]) / 100.0, -15, 85);
    if (!isfinite(regTemp) && hasBattery) {
        NSDictionary *packData = dictionary(registry("AppleSmartBatteryPack")[@"BatteryData"]);
        regTemp = sane(readNum(packData[@"Temperature"]) / 100.0, -15, 85);
        if (regTemp == 0) regTemp = NAN; // missing pack sensors can report zero
    }
    double temp = (hasBattery) ? firstReading(regTemp > 0 ? regTemp : NAN, sane([_smc read:"TB0T"],0.01,85)) : NAN;
    NSDictionary *pmu = dictionary(battery[@"PowerTelemetryData"]);
    NSDictionary *adapterInfo=CFBridgingRelease(IOPSCopyExternalPowerAdapterDetails());
    double rated=sane(readNum(adapterInfo[@"Watts"]),1,700);
    // On Apple Silicon these battery integers can come from a little-endian PMU.
    // Cross-check the interpreted voltage against the independently reported battery voltage.
    double mvIO = sane(readNum(battery[@"Voltage"]), 1000, 25000);
    double vBE = [_smc read:"B0AV"], vLE = [_smc read:"B0AV" intsLittleEndian:YES];
#if defined(__arm64__)
    BOOL preferLE = YES;
#else
    BOOL preferLE = NO;
#endif
    BOOL little = preferLE;
    if (isfinite(mvIO) && isfinite(vBE) && isfinite(vLE)) {
        double eBE = fabs(vBE-mvIO), eLE = fabs(vLE-mvIO);
        if (eBE + 150 < eLE) little = NO;
        else if (eLE + 150 < eBE) little = YES;
    } else {
        BOOL lePlausible = isfinite(sane(vLE, 4000, 17500)), bePlausible = isfinite(sane(vBE, 4000, 17500));
        if (lePlausible != bePlausible) little = lePlausible;
    }
    _littleEndianBattery = little; _batteryOrderKnown = YES;
    double iv = batteryVI(firstReading(signedNumber(battery[@"InstantAmperage"]), signedNumber(battery[@"Amperage"])), readNum(battery[@"Voltage"]));
    NSArray<NSDictionary *> *ports=PFNormalizeAdapterSources(battery,plugged!=0);
    NSDictionary *active=nil;
    for(NSDictionary *port in ports) if([port[@"state"] isEqual:@"active"]) { active=port;break; }
    NSString *key;
    if(plugged==0) key=@"battery";
    else if(plugged==1&&active) {
        // The same charger may renegotiate its rated cap without changing sources.
        // A present raw serial is used only as this sampler's private ephemeral key;
        // it is not added to the adapter descriptors, UI or diagnostic export.
        NSUInteger i=[active[@"slot"] unsignedIntegerValue];
        id raw=battery[@"AppleRawAdapterDetails"];
        NSDictionary *resolved=[raw isKindOfClass:NSArray.class]&&i>0&&i<=[raw count]?dictionary(raw[i-1]):nil;
        id serial=resolved[@"SerialString"];
        id identifier=[serial isKindOfClass:NSString.class]&&[serial length]?serial:active[@"name"];
        key=[NSString stringWithFormat:@"ac:%@:%@",active[@"slot"],identifier];
    } else if(plugged==1) key=@"ac:unknown";
    else key=@"unknown";
    BOOL switched=_sourceKey && ![_sourceKey isEqualToString:key];
    // Watts from before a supply or charging change must not blend into the new state.
    BOOL chargeChanged = isfinite(_chargingState) && isfinite(charging) && charging != _chargingState;
    _chargingState = charging;
    if (switched || chargeChanged) _traceCount = 0;
    [self trace];
    double railsFrom = NSProcessInfo.processInfo.systemUptime;
    NSDictionary *chip = [_energy wattsWithRailsFrom:&railsFrom];
    double adapter = meanSince(_railTimes,_adapterTrace,_traceCount,railsFrom);
    double smcBatt = meanSince(_railTimes,_batteryTrace,_traceCount,railsFrom);
    double whole = meanSince(_railTimes,_systemTrace,_traceCount,railsFrom);
    if (!hasBattery && !isfinite(whole)) whole = firstReading(sane(adapter,.001,700),sane([_smc read:"PD0R"],.001,700));
    PFBudget budget = selectBudget(hasBattery, plugged, adapter, smcBatt,
            milliwatts(readNum(pmu[@"SystemPowerIn"])), milliwatts(signedNumber(pmu[@"BatteryPower"])),
            milliwatts(readNum(pmu[@"SystemLoad"])),whole,iv);
    if(switched)_transientFrames=2; // first two snapshots can contain rails from opposite sides of the handoff
    BOOL switching=_transientFrames>0;
    if(_transientFrames && !budget.conflict)_transientFrames--;
    _sourceKey=key;
    budget.battery=confirmCrossCheckedBattery(&_crossCheck,budget,switching);
    double direction=stabilizeBattery(&_direction,(switching||budget.conflict)?NAN:budget.battery,switched);
    if(switching||budget.conflict){
        NSMutableArray *uncertain=[NSMutableArray new];
        for(NSDictionary *port in ports){
            NSMutableDictionary *copy=[port mutableCopy]; copy[@"state"]=@"unknown"; [uncertain addObject:copy];
        }
        ports=uncertain;
        // Keep measured magnitudes for the ledger/unknown-input indication, but do not assign
        // stale watts to the newly selected connector, or present an estimated load as confirmed.
        if(budget.estimatedSystem)budget.system=NAN;
    }
    double pw = sane([_smc read:"PBwo"],0,100), pd = sane([_smc read:"PDBR"],0,100), pl = sane([_smc read:"PBLR"],.001,100);
    double display = hasBattery ? firstReading(pw > 0 ? pw : NAN, firstReading(pd > 0 ? pd : NAN, firstReading(pl, firstReading(pw, pd)))) : NAN;
    double wifi = sane([_smc read:"wiPm"],0,30);
    double usb = firstReading(usbOutWatts(battery),sane([_smc read:"PUSB"],0,240));
    double ssd = NAN, fan = NAN;
    uint64_t bytes=0;
    double now=NSProcessInfo.processInfo.systemUptime, dt=now-_diskAt;
    if (internalDiskCounters(&bytes)) {
        if (_diskAt>0 && dt>.2 && dt<12 && bytes>=_diskBefore) {
            double mbps=(double)(bytes-_diskBefore)/dt/1000000.0;
            // Heuristic only, not a physical storage-rail sensor.
            ssd=.03+fmin(2.47, mbps*.0011);
        }
        _diskBefore=bytes; _diskAt=now;
    } else _diskAt=0;
    for (int i=0;i<4;i++) {
        char rpmKey[]="F0Ac", maxKey[]="F0Mx"; rpmKey[1]=(char)('0'+i); maxKey[1]=(char)('0'+i);
        double rpm=sane([_smc read:rpmKey],0,16000), max=sane([_smc read:maxKey],500,16000);
        if (!isfinite(rpm) || !isfinite(max)) continue;
        // An airflow load model, with a 1 W reference per fan at its rated maximum.
        double relative=fmin(1, rpm/max);
        fan=(isfinite(fan)?fan:0)+relative*relative*relative;
    }
    NSMutableDictionary *data = [chip mutableCopy];
    NSString *source = budget.estimatedSystem ? ((plugged == 0) ? @"电池放电估算" : @"SMC 输入减充电功率") :
        (isfinite(budget.system) ? (isfinite(budget.adapter) && isfinite(readNum(pmu[@"SystemLoad"])) ? @"IOKit / SMC 传感器" : @"SMC / IOKit 整机功率") : @"硬件未提供整机功率");
    [data addEntriesFromDictionary:@{
        @"adapter":num(budget.adapter),@"rated":num(rated),@"adapterSources":ports,@"battery":num(budget.battery),@"system":num(budget.system),
        @"derived":@(budget.estimatedSystem),@"display":num(display),
        @"wifi":num(wifi),@"usb":num(usb),@"ssdEstimate":num(ssd),@"fanEstimate":num(fan),@"keyboardEstimate":NSNull.null,@"temp":num(temp),@"percent":num(pct),
        @"minutes":num(minutes),@"plugged":(plugged<0 ? NSNull.null : (id)@((BOOL)(plugged==1))),@"present":num(installed),@"fullyCharged":num(fullyCharged),@"sourceTransition":@(switching||budget.conflict),@"batteryDirection":num(direction),
        @"charging":num(charging),@"low":@(NSProcessInfo.processInfo.lowPowerModeEnabled),
        @"source":source,@"stamp":@(NSDate.date.timeIntervalSince1970)
    }];
    return data;
}
@end

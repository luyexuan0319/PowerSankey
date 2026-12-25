#import "Localization.h"
#import <math.h>

static NSString *const PFPreference=@"PowerSankeyLanguage";
static NSString *language;
static NSString *selection;
static NSBundle *localized;
static NSBundle *fallback;
static NSLocale *regionLocale;
static NSInteger revision;
#ifdef PF_TESTING
static NSString *testRoot,*testRegion,*testChoice;
static NSArray *testLanguages;
#endif

NSString *PFResolveLanguage(NSArray<NSString *> *languages) {
    for(NSString *input in languages) {
        NSString *tag=[[input stringByReplacingOccurrencesOfString:@"_" withString:@"-"] lowercaseString];
        NSArray *parts=[tag componentsSeparatedByString:@"-"];
        NSString *base=parts.firstObject;
        if([base isEqual:@"en"])return @"en";
        if([base isEqual:@"yue"]&&![parts containsObject:@"hans"])return @"zh-Hant";
        if([base isEqual:@"zh"]||[base isEqual:@"yue"]){
            if([parts containsObject:@"hant"])return @"zh-Hant";
            if([parts containsObject:@"hans"])return @"zh-Hans";
            if([parts containsObject:@"tw"]||[parts containsObject:@"hk"]||[parts containsObject:@"mo"])return @"zh-Hant";
            return @"zh-Hans";
        }
    }
    return @"en";
}

static BOOL validChoice(NSString *value) {
    return [@[@"system",@"zh-Hans",@"zh-Hant",@"en"] containsObject:value?:@""];
}
static NSBundle *bundleFor(NSString *code) {
    NSString *localPath=[NSBundle.mainBundle pathForResource:code ofType:@"lproj"];
#ifdef PF_TESTING
    if(testRoot.length)localPath=[testRoot stringByAppendingPathComponent:[code stringByAppendingPathExtension:@"lproj"]];
#endif
    return localPath.length?[NSBundle bundleWithPath:localPath]:nil;
}
void PFRefreshLocalization(void) {
    NSString *choice=[NSUserDefaults.standardUserDefaults stringForKey:PFPreference];
    NSArray *languages=NSLocale.preferredLanguages;
    NSLocale *locale=NSLocale.currentLocale;
#ifdef PF_TESTING
    if(testChoice)choice=testChoice;
    if(testLanguages)languages=testLanguages;
    if(testRegion)locale=[[NSLocale alloc] initWithLocaleIdentifier:testRegion];
#endif
    selection=validChoice(choice)?[choice copy]:@"system";
    language=[selection isEqual:@"system"]?PFResolveLanguage(languages):selection;
    fallback=bundleFor(@"en");
    localized=[language isEqual:@"en"]?fallback:bundleFor(language);
    regionLocale=locale;
    revision+=1;
}
static void ensure(void) {if(!regionLocale)PFRefreshLocalization();}
NSString *PFLanguage(void) {ensure();return language;}
NSString *PFLanguageOverride(void) {ensure();return selection;}
NSInteger PFPresentationRevision(void) {ensure();return revision;}
BOOL PFSetLanguageOverride(NSString *choice) {
    ensure();
    if(!validChoice(choice)||[selection isEqual:choice])return NO;
#ifdef PF_TESTING
    if(testChoice)testChoice=[choice copy];
    else
#endif
    {
        if([choice isEqual:@"system"])[NSUserDefaults.standardUserDefaults removeObjectForKey:PFPreference];
        else [NSUserDefaults.standardUserDefaults setObject:choice forKey:PFPreference];
    }
    PFRefreshLocalization();
    return YES;
}
NSString *PFL(NSString *key) {
    ensure();
    static NSString *const missing=@"__PFL_MISSING__";
    NSString *a=[localized localizedStringForKey:key value:missing table:@"Localizable"];
    if(a && ![a isEqual:missing])return a;
    a=[fallback localizedStringForKey:key value:missing table:@"Localizable"];
    return a && ![a isEqual:missing]?a:key;
}
NSString *PFLFormat(NSString *key, ...) {
    va_list args;va_start(args,key);
    NSString *s=[[NSString alloc] initWithFormat:PFL(key) arguments:args];
    va_end(args);return s;
}
NSString *PFLanguageName(NSString *choice) {
    // Autonyms let speakers recover the language even if the rest is unfamiliar.
    if([choice isEqual:@"zh-Hans"])return @"简体中文";
    if([choice isEqual:@"zh-Hant"])return @"繁體中文";
    if([choice isEqual:@"en"])return @"English";
    return PFL(@"跟随系统");
}
static NSNumberFormatter *formatter(NSNumberFormatterStyle style, NSUInteger precision) {
    ensure();
    NSMutableDictionary *cache=NSThread.currentThread.threadDictionary;
    if([cache[@"PowerSankeyFormatRevision"] integerValue]!=revision){
        cache[@"PowerSankeyFormatRevision"]=@(revision);
        cache[@"PowerSankeyFormatters"]=[NSMutableDictionary new];
    }
    NSMutableDictionary *entries=cache[@"PowerSankeyFormatters"];
    NSNumber *key=@(style*100+precision);NSNumberFormatter *f=entries[key];
    if(!f){
        f=[NSNumberFormatter new];f.locale=regionLocale;f.numberStyle=style;f.usesGroupingSeparator=NO;
        f.minimumFractionDigits=precision;f.maximumFractionDigits=precision;
        f.roundingMode=NSNumberFormatterRoundHalfUp;
        entries[key]=f;
    }
    return f;
}
NSString *PFDecimalSeparator(void) {return formatter(NSNumberFormatterDecimalStyle,2).decimalSeparator?:@".";}
NSString *PFDecimal(double value, NSUInteger precision) {
    return isfinite(value)?([formatter(NSNumberFormatterDecimalStyle,precision) stringFromNumber:@(value)]?:@"—"):@"—";
}
NSString *PFPercent(double percent, NSUInteger precision) {
    return isfinite(percent)?([formatter(NSNumberFormatterPercentStyle,precision) stringFromNumber:@(percent/100.0)]?:@"—"):@"—";
}
NSString *PFDuration(double minutes) {
    if(!isfinite(minutes)||minutes<=0||minutes>1440)return @"—";
    NSInteger m=lround(minutes),h=m/60,rem=m%60;
    if(h==0)return PFLFormat(m==1?@"%@ 分钟（单数）":@"%@ 分钟",PFDecimal(m,0));
    NSString *hours=PFLFormat(h==1?@"%@ 小时（单数）":@"%@ 小时",PFDecimal(h,0));
    if(rem==0)return hours;
    return PFLFormat(@"时长组合 %@ %@",hours,PFLFormat(rem==1?@"%@ 分钟（单数）":@"%@ 分钟",PFDecimal(rem,0)));
}
#ifdef PF_TESTING
void PFTestLocalization(NSString *root, NSArray<NSString *> *languages, NSString *region, NSString *choice) {
    testRoot=[root copy];testLanguages=[languages copy];testRegion=[region copy];testChoice=[choice copy];
    PFRefreshLocalization();
}
#endif

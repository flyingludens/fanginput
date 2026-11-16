// RimeBridge.mm —— librime 的 ObjC 包装（iOS 键盘扩展版）
//
// 与 mac 端同一套 C API 转发。差异只有数据目录来源：
//   扩展沙盒 Documents/rime（可写），首启从 bundle 的 rime-data 整体拷贝
//   （含同源 deployer 预编译的 build/，设备上不需要再部署）。
// 静态库：ios/vendor/librime.a（lua + octagram 插件已编入）+ 四个依赖 .a。
#import "RimeBridge.h"
#include <rime_api.h>
#include <limits.h>

static RimeApi *rime(void) {
    static RimeApi *api = NULL;
    if (!api) api = rime_get_api();
    return api;
}

@implementation RimeBridge {
    RimeSessionId _session;
    BOOL _ready;
    BOOL _initialized;
    NSString *_dataDir;
}

+ (instancetype)shared {
    static RimeBridge *inst;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ inst = [RimeBridge new]; });
    return inst;
}

- (instancetype)init {
    if ((self = [super init])) { _session = 0; _ready = NO; _initialized = NO; }
    return self;
}

/// bundle 内数据版本变化（升级重装）时整体替换沙盒数据
- (void)syncBundledData {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *docs = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
    NSString *rimeDir = [docs stringByAppendingPathComponent:@"rime"];
    NSString *marker = [docs stringByAppendingPathComponent:@"rime-data-version"];
    NSString *bundleVersion = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleVersion"] ?: @"";
    NSString *current = [NSString stringWithContentsOfFile:marker encoding:NSUTF8StringEncoding error:nil];

    if ([current isEqualToString:bundleVersion] && [fm fileExistsAtPath:rimeDir]) {
        _dataDir = rimeDir;
        return;
    }
    [fm removeItemAtPath:rimeDir error:nil];
    NSString *bundled = [NSBundle.mainBundle pathForResource:@"rime-data" ofType:nil];
    if (bundled) {
        [fm copyItemAtPath:bundled toPath:rimeDir error:nil];
    } else {
        [fm createDirectoryAtPath:rimeDir withIntermediateDirectories:YES attributes:nil error:nil];
    }
    [bundleVersion writeToFile:marker atomically:YES encoding:NSUTF8StringEncoding error:nil];
    _dataDir = rimeDir;
}

- (void)setup {
    if (_initialized) return;
    _initialized = YES;
    [self syncBundledData];

    static char dataDir[PATH_MAX];
    snprintf(dataDir, sizeof(dataDir), "%s", _dataDir.fileSystemRepresentation);

    RimeTraits traits = {0};
    traits.data_size = sizeof(RimeTraits);
    traits.shared_data_dir = dataDir;
    traits.user_data_dir = dataDir;
    traits.distribution_name = "BestInput";
    traits.distribution_code_name = "bestinput";
    traits.distribution_version = "0.1";
    traits.app_name = "rime.bestinput.ios";
    traits.min_log_level = 2;

    rime()->setup(&traits);
    rime()->initialize(&traits);

    // 预编译产物已随包（prism/table 同源产出），quick check 通常空操作
    if (rime()->start_maintenance(False)) {
        rime()->join_maintenance_thread();
    }
    _session = rime()->create_session();
    _ready = _session != 0;
}

- (BOOL)isReady { return _ready && rime()->find_session(_session); }

- (BOOL)processKey:(uint16_t)keycode modifiers:(uint32_t)modifiers {
    if (![self isReady]) return NO;
    return rime()->process_key(_session, keycode, modifiers) ? YES : NO;
}

- (NSArray<NSString *> *)candidates {
    if (![self isReady]) return @[];
    RimeContext ctx = {0};
    ctx.data_size = sizeof(RimeContext);
    if (!rime()->get_context(_session, &ctx)) return @[];
    NSMutableArray *out = [NSMutableArray array];
    for (int i = 0; i < ctx.menu.num_candidates; ++i) {
        char *t = ctx.menu.candidates[i].text;
        if (t) [out addObject:[NSString stringWithUTF8String:t]];
    }
    rime()->free_context(&ctx);
    return out;
}

- (NSString *)preedit {
    if (![self isReady]) return @"";
    RimeContext ctx = {0};
    ctx.data_size = sizeof(RimeContext);
    NSString *text = @"";
    if (rime()->get_context(_session, &ctx) && ctx.composition.preedit) {
        text = [NSString stringWithUTF8String:ctx.composition.preedit] ?: @"";
    }
    rime()->free_context(&ctx);
    return text;
}

- (BOOL)hasComposition {
    if (![self isReady]) return NO;
    RimeContext ctx = {0};
    ctx.data_size = sizeof(RimeContext);
    BOOL has = NO;
    if (rime()->get_context(_session, &ctx)) {
        has = ctx.composition.length > 0;
        rime()->free_context(&ctx);
    }
    return has;
}

- (BOOL)selectCandidateOnCurrentPage:(NSInteger)index {
    if (![self isReady]) return NO;
    return rime()->select_candidate_on_current_page(_session, (size_t)index) ? YES : NO;
}

- (void)clearComposition {
    if (![self isReady]) return;
    rime()->clear_composition(_session);
}

- (nullable NSString *)takeCommit {
    if (![self isReady]) return nil;
    RimeCommit commit = {0};
    commit.data_size = sizeof(RimeCommit);
    NSString *text = nil;
    if (rime()->get_commit(_session, &commit) && commit.text) {
        text = [NSString stringWithUTF8String:commit.text];
        rime()->free_commit(&commit);
    }
    return text;
}

- (void)setOption:(NSString *)name value:(BOOL)value {
    if (![self isReady]) return;
    rime()->set_option(_session, name.UTF8String, value ? True : False);
}

- (BOOL)selectSchema:(NSString *)schemaId {
    if (![self isReady]) return NO;
    BOOL ok = rime()->select_schema(_session, schemaId.UTF8String) ? YES : NO;
    [self clearComposition];
    return ok;
}

@end

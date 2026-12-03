// RimeBridge.mm —— librime 的 ObjC 包装（iOS 键盘扩展版）
//
// 与 mac 端同一套 C API 转发。差异只有数据目录来源：
//   只读共享数据 = 扩展 bundle 里的 rime-data（prism/table 与库同源编译）
//   可写用户数据 = 扩展沙盒 Documents/rime（词频 userdb、日志）
// 两者分开，正常路径零拷贝——把 168MB 拷进沙盒要多花数秒、还多一份文件缓存，
// 而这个进程的内存预算只有几十 MB。
// 静态库：ios/vendor/librime.a（lua + octagram 插件已编入）+ 四个依赖 .a。
#import "RimeBridge.h"
#include <rime_api.h>
#include <limits.h>
#include <mach/mach.h>
#include <os/log.h>

static RimeApi *rime(void) {
    static RimeApi *api = NULL;
    if (!api) api = rime_get_api();
    return api;
}

/// 当前进程物理内存（MB）——键盘扩展的 jetsam 上限只有真机知道，留个探针
static size_t footprintMB(void) {
    task_vm_info_data_t info;
    mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
    if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &count) != KERN_SUCCESS) return 0;
    return info.phys_footprint / (1024 * 1024);
}

@implementation RimeBridge {
    RimeSessionId _session;
    BOOL _ready;
    BOOL _initialized;
    NSString *_sharedDir;
    NSString *_userDir;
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

/// 选只读数据目录与可写目录；bundle 缺预编译产物时才回落到整包拷贝
- (void)prepareDataDirs {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *docs = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
    NSString *userDir = [docs stringByAppendingPathComponent:@"rime"];
    NSString *bundled = [NSBundle.mainBundle pathForResource:@"rime-data" ofType:nil];

    // 旧布局（整包拷进沙盒）升级时清掉，不留 168MB 死数据
    NSString *marker = [docs stringByAppendingPathComponent:@"rime-layout-version"];
    NSString *layoutVersion = @"2-bundle-shared";
    NSString *current = [NSString stringWithContentsOfFile:marker encoding:NSUTF8StringEncoding error:nil];
    if (![current isEqualToString:layoutVersion]) {
        [fm removeItemAtPath:userDir error:nil];
        [layoutVersion writeToFile:marker atomically:YES encoding:NSUTF8StringEncoding error:nil];
    }
    [fm createDirectoryAtPath:userDir withIntermediateDirectories:YES attributes:nil error:nil];

    _sharedDir = bundled ?: userDir;
    _userDir = userDir;

    // 预编译产物缺失（打包漏了 build/）才整包拷出来，那时只能现场部署一次
    NSString *table = [_sharedDir stringByAppendingPathComponent:@"build/wanxiang.table.bin"];
    if (![fm fileExistsAtPath:table] && bundled) {
        NSString *copy = [userDir stringByAppendingPathComponent:@"shared"];
        [fm removeItemAtPath:copy error:nil];
        [fm copyItemAtPath:bundled toPath:copy error:nil];
        _sharedDir = copy;
    }
}

- (void)setup {
    if (_initialized) return;
    _initialized = YES;

    CFTimeInterval t0 = CFAbsoluteTimeGetCurrent();
    [self prepareDataDirs];

    static char sharedDir[PATH_MAX], userDir[PATH_MAX];
    snprintf(sharedDir, sizeof(sharedDir), "%s", _sharedDir.fileSystemRepresentation);
    snprintf(userDir, sizeof(userDir), "%s", _userDir.fileSystemRepresentation);

    RimeTraits traits = {0};
    traits.data_size = sizeof(RimeTraits);
    traits.shared_data_dir = sharedDir;
    traits.user_data_dir = userDir;
    traits.distribution_name = "FangInput";
    traits.distribution_code_name = "fanginput";
    traits.distribution_version = "0.1";
    traits.app_name = "rime.fanginput.ios";
    traits.min_log_level = 3;   // WARNING 以上；排障改回 2 拿 INFO

    rime()->setup(&traits);
    rime()->initialize(&traits);

    // 不跑部署。build/ 里的 prism/table 由 tools/build_ios_rime_data.py +
    // 同源 rime_deployer 在桌面侧编好随包发出，设备端不需要也承受不起再部署：
    // 实测这一步单进程 +98MB（13MB → 99MB），超掉键盘扩展的内存上限，
    // 表现为「词库加载中…」之后整个扩展被系统杀掉、键盘退回上一个输入法。
    _session = rime()->create_session();
    _ready = _session != 0;

    os_log(OS_LOG_DEFAULT, "FangInput rime ready=%d %.0fms footprint=%zuMB", _ready,
           (CFAbsoluteTimeGetCurrent() - t0) * 1000, footprintMB());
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

// RimeBridge.mm —— librime 的 ObjC 包装
//
// librime 的 C API 不是直接函数，而是一张版本化的函数指针表：
//   RimeApi* api = rime_get_api();
//   api->initialize(&traits); api->process_key(session, keycode, mask); ...
// 切分、N-best、模糊音、简拼、用户词典全在引擎里，这里只做转发和取值。
#import "RimeBridge.h"
#include <rime_api.h>

// Swift 侧的日志桥（Log.swift 的 ObjCLogBridge）。只有声明可见：RimeBridge.mm
// 比 Swift 模块先编译，拿不到 Swift 生成的头。
@interface ObjCLogBridge : NSObject
+ (void)write:(NSString *)message;
@end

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
    NSRecursiveLock *_stateLock;
}

+ (instancetype)shared {
    static RimeBridge *inst;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ inst = [RimeBridge new]; });
    return inst;
}

- (instancetype)init {
    if ((self = [super init])) {
        _session = 0;
        _ready = NO;
        _stateLock = [[NSRecursiveLock alloc] init];
    }
    return self;
}

- (void)setup {
    [_stateLock lock];
    if (_initialized) { [_stateLock unlock]; return; }

    // 必须给绝对路径：user_data_dir 传空串会让 librime 报
    // "Error creating user data dir"，配置加载不出来，候选永远是空。
    static char dataDir[PATH_MAX];
    // 预览/自检时可以指向一份数据副本（BESTINPUT_RIME_DIR），避免与正在运行的
    // 输入法争抢 userdb 的 leveldb 锁
    const char *override = getenv("BESTINPUT_RIME_DIR");
    if (override && *override) {
        snprintf(dataDir, sizeof(dataDir), "%s", override);
    } else {
        snprintf(dataDir, sizeof(dataDir), "%s/Library/Rime", [NSHomeDirectory() UTF8String]);
    }
    _dataDir = [NSString stringWithUTF8String:dataDir];

    RimeTraits traits = {0};
    traits.data_size = sizeof(RimeTraits);
    traits.shared_data_dir = dataDir;
    traits.user_data_dir = dataDir;
    traits.distribution_name = "BestInput";
    traits.distribution_code_name = "bestinput";
    traits.distribution_version = "0.1";
    traits.app_name = "rime.bestinput";
    traits.min_log_level = 2;

    rime()->setup(&traits);
    // rime()->initialize 返回 void，无法直接判断成败；用 create_session 的结果判定 ready。
    // 只有真的 ready 才把 _initialized 置 YES——否则实例会永久停在
    // initialized=YES / ready=NO，后续 setup（含 redeploy 里的 [self setup]）都无法重试。
    rime()->initialize(&traits);

    // 首次会编译词典；quick check 只在数据版本变化时动手
    if (rime()->start_maintenance(False)) {
        rime()->join_maintenance_thread();
    }
    _session = rime()->create_session();
    _ready = _session != 0;
    [self healIfTranslationBroken];
    _initialized = _ready;
    if (!_ready) {
        [ObjCLogBridge write:@"librime not ready after setup; will retry on next setup"];
    }
    [_stateLock unlock];
}

/// 探测：敲两个字母看候选是不是真的翻译结果。测完清空组合串与残留 commit。
/// 不能只看「有没有候选」：翻译失效时 composer 会把原始输入本身当候选兜底
/// （'a' → ["a","A"]），那照样能通过有候选检查——必须排除原始输入的回显。
- (BOOL)translationWorks {
    if (![self isReady]) return NO;
    const char *probe = "bu";
    for (const char *p = probe; *p; ++p) {
        rime()->process_key(_session, (uint32_t)*p, 0);
    }
    RimeContext ctx = {0};
    ctx.data_size = sizeof(RimeContext);
    BOOL ok = NO;
    if (rime()->get_context(_session, &ctx)) {
        if (ctx.menu.num_candidates > 0) {
            char *first = ctx.menu.candidates[0].text;
            ok = first && strcmp(first, probe) != 0;
        }
        rime()->free_context(&ctx);
    }
    rime()->clear_composition(_session);
    RimeCommit commit = {0};
    commit.data_size = sizeof(RimeCommit);
    if (rime()->get_commit(_session, &commit) && commit.text) {
        rime()->free_commit(&commit);
    }
    return ok;
}

/// 自愈：引擎 ready、组合串正常、但永远没有候选 → 空格会把原始拼音整串提交，
/// 用户看到的就是「只能输入英文」。
/// 典型成因：部署产物与运行时不同源——brew 的 rime_deployer（librime 1.17.0_2）
/// 写出 Rime::Prism/4.0，本运行时（post-1.17 自编译）要 5.0，直接拒收。
/// 2026-11-16 事故：文件 mtime 比源新，部署器按时间戳判定「最新」跳过重建，
/// 只有运行时自己知道加载不了。所以探测失败就用本运行时全量重建一次。
- (void)healIfTranslationBroken {
    if (!_ready || [self translationWorks]) return;
    NSTimeInterval t0 = [NSDate date].timeIntervalSince1970;
    // 先删派生产物再重建，这步不能省：prism 里存的是源词库的校验和，
    // 外来格式产物的校验和照样能对上，maintenance 的时间戳/校验和检查
    // 会判定「最新」跳过重建——只有文件不在了，编译器才必须重编。
    // 只删 *.prism.bin：table/reverse 的格式两代一致，没必要陪着重编 58MB。
    // 必须用 setup 解析出的最终数据目录（含 BESTINPUT_RIME_DIR 覆盖），
    // 否则删的是真实用户目录的 prism、重建的却是覆盖副本。
    NSString *baseDir = _dataDir ?: [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Rime"];
    NSString *buildDir = [baseDir stringByAppendingPathComponent:@"build"];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSUInteger removed = 0;
    for (NSString *f in [fm contentsOfDirectoryAtPath:buildDir error:nil]) {
        if ([f hasSuffix:@".prism.bin"]) {
            if ([fm removeItemAtPath:[buildDir stringByAppendingPathComponent:f] error:nil]) {
                ++removed;
            }
        }
    }
    rime()->start_maintenance(True);
    rime()->join_maintenance_thread();
    rime()->destroy_session(_session);
    _session = rime()->create_session();
    _ready = _session != 0;
    BOOL works = [self translationWorks];
    [ObjCLogBridge write:[NSString stringWithFormat:
        @"deployment heal: probe found no candidates → removed %lu prisms, full maintenance %.0f ms, works=%@",
        (unsigned long)removed,
        ([NSDate date].timeIntervalSince1970 - t0) * 1000,
        works ? @"yes" : @"NO"]];
}

- (void)redeploy {
    [_stateLock lock];
    [self setup];  // 幂等：没初始化先初始化（含自愈）
    rime()->start_maintenance(True);
    rime()->join_maintenance_thread();
    if (_session) rime()->destroy_session(_session);
    _session = rime()->create_session();
    _ready = _session != 0;
    [_stateLock unlock];
}

- (void)shutdown {
    [_stateLock lock];
    if (_session) { rime()->destroy_session(_session); _session = 0; }
    if (_initialized) { rime()->finalize(); _initialized = NO; }
    _ready = NO;
    [_stateLock unlock];
}

- (BOOL)isReady {
    [_stateLock lock];
    BOOL ok = _ready && rime()->find_session(_session);
    [_stateLock unlock];
    return ok;
}

- (BOOL)processKey:(uint32_t)keycode modifiers:(uint32_t)modifiers {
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
        // stringWithUTF8String: 对非法 UTF-8 返回 nil，addObject:nil 会抛 NSInvalidArgumentException
        NSString *s = t ? [NSString stringWithUTF8String:t] : nil;
        [out addObject:s ?: @""];
    }
    rime()->free_context(&ctx);
    return out;
}

- (NSArray<NSString *> *)candidateComments {
    if (![self isReady]) return @[];
    RimeContext ctx = {0};
    ctx.data_size = sizeof(RimeContext);
    if (!rime()->get_context(_session, &ctx)) return @[];
    NSMutableArray *out = [NSMutableArray array];
    for (int i = 0; i < ctx.menu.num_candidates; ++i) {
        char *c = ctx.menu.candidates[i].comment;
        NSString *s = c ? [NSString stringWithUTF8String:c] : nil;
        // 保留占位空串，保证 comments 与 candidates 索引一一对应
        [out addObject:s ?: @""];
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

- (NSInteger)pageSize {
    if (![self isReady]) return 6;
    RimeContext ctx = {0};
    ctx.data_size = sizeof(RimeContext);
    NSInteger size = 6;
    if (rime()->get_context(_session, &ctx)) {
        if (ctx.menu.page_size > 0) size = ctx.menu.page_size;
        rime()->free_context(&ctx);
    }
    return size;
}

- (NSString *)pageIndicator {
    if (![self isReady]) return @"";
    RimeContext ctx = {0};
    ctx.data_size = sizeof(RimeContext);
    NSString *out = @"";
    if (rime()->get_context(_session, &ctx)) {
        if (ctx.menu.num_candidates > 0 && ctx.menu.page_no > 0) {
            out = [NSString stringWithFormat:@"%d", ctx.menu.page_no + 1];
        }
        rime()->free_context(&ctx);
    }
    return out;
}

- (BOOL)isLastPage {
    if (![self isReady]) return YES;
    RimeContext ctx = {0};
    ctx.data_size = sizeof(RimeContext);
    BOOL last = YES;
    if (rime()->get_context(_session, &ctx)) {
        last = ctx.menu.is_last_page != 0;
        rime()->free_context(&ctx);
    }
    return last;
}

- (NSInteger)pageNo {
    if (![self isReady]) return 0;
    RimeContext ctx = {0};
    ctx.data_size = sizeof(RimeContext);
    NSInteger page = 0;
    if (rime()->get_context(_session, &ctx)) {
        page = ctx.menu.page_no;
        rime()->free_context(&ctx);
    }
    return page;
}

/// 一次 get_context 取齐当前帧的全部状态，避免刷新时多次深拷贝，
/// 也保证候选与页码来自同一个 context（翻页竞态下不会候选与页码不一致）。
- (NSDictionary<NSString *, id> *)snapshot {
    if (![self isReady]) {
        return @{@"preedit": @"", @"candidates": @[], @"comments": @[],
                 @"pageNo": @0, @"isLastPage": @YES, @"pageSize": @6,
                 @"hasComposition": @NO};
    }
    RimeContext ctx = {0};
    ctx.data_size = sizeof(RimeContext);
    if (!rime()->get_context(_session, &ctx)) {
        return @{@"preedit": @"", @"candidates": @[], @"comments": @[],
                 @"pageNo": @0, @"isLastPage": @YES, @"pageSize": @6,
                 @"hasComposition": @NO};
    }
    NSMutableArray<NSString *> *cands = [NSMutableArray array];
    NSMutableArray<NSString *> *comments = [NSMutableArray array];
    for (int i = 0; i < ctx.menu.num_candidates; ++i) {
        char *t = ctx.menu.candidates[i].text;
        NSString *s = t ? [NSString stringWithUTF8String:t] : nil;
        [cands addObject:s ?: @""];
        char *c = ctx.menu.candidates[i].comment;
        NSString *cs = c ? [NSString stringWithUTF8String:c] : nil;
        [comments addObject:cs ?: @""];
    }
    NSString *pre = ctx.composition.preedit ? [NSString stringWithUTF8String:ctx.composition.preedit] : @"";
    NSDictionary *result = @{
        @"preedit": pre ?: @"",
        @"candidates": cands,
        @"comments": comments,
        @"pageNo": @(ctx.menu.page_no),
        @"isLastPage": @(ctx.menu.is_last_page != 0),
        @"pageSize": @(ctx.menu.page_size > 0 ? ctx.menu.page_size : 6),
        @"hasComposition": @(ctx.composition.length > 0),
    };
    rime()->free_context(&ctx);
    return result;
}

- (BOOL)selectCandidate:(NSUInteger)index {
    if (![self isReady]) return NO;
    return rime()->select_candidate(_session, (size_t)index) ? YES : NO;
}

- (BOOL)selectCandidateOnCurrentPage:(NSUInteger)index {
    if (![self isReady]) return NO;
    return rime()->select_candidate_on_current_page(_session, (size_t)index) ? YES : NO;
}

- (void)clearComposition {
    if (![self isReady]) return;
    rime()->clear_composition(_session);
}

- (void)setOption:(NSString *)name value:(BOOL)value {
    if (![self isReady]) return;
    rime()->set_option(_session, name.UTF8String, value ? True : False);
}

- (BOOL)getOption:(NSString *)name {
    if (![self isReady]) return NO;
    return rime()->get_option(_session, name.UTF8String) ? YES : NO;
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

@end

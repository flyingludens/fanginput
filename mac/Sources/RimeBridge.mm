// RimeBridge.mm —— librime 的 ObjC 包装
//
// librime 的 C API 不是直接函数，而是一张版本化的函数指针表：
//   RimeApi* api = rime_get_api();
//   api->initialize(&traits); api->process_key(session, keycode, mask); ...
// 切分、N-best、模糊音、简拼、用户词典全在引擎里，这里只做转发和取值。
#import "RimeBridge.h"
#include <rime_api.h>

static RimeApi *rime(void) {
    static RimeApi *api = NULL;
    if (!api) api = rime_get_api();
    return api;
}

@implementation RimeBridge {
    RimeSessionId _session;
    BOOL _ready;
}

+ (instancetype)shared {
    static RimeBridge *inst;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ inst = [RimeBridge new]; });
    return inst;
}

- (instancetype)init {
    if ((self = [super init])) { _session = 0; _ready = NO; }
    return self;
}

- (void)setup {
    if (_ready) return;
    // 必须给绝对路径：user_data_dir 传空串会让 librime 报
    // "Error creating user data dir"，配置加载不出来，候选永远是空。
    static char dataDir[PATH_MAX];
    snprintf(dataDir, sizeof(dataDir), "%s/Library/Rime", [NSHomeDirectory() UTF8String]);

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
    rime()->initialize(&traits);

    // 首次会编译词典；命令行已经部署过，这里通常是空操作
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

- (NSArray<NSString *> *)candidateComments {
    if (![self isReady]) return @[];
    RimeContext ctx = {0};
    ctx.data_size = sizeof(RimeContext);
    if (!rime()->get_context(_session, &ctx)) return @[];
    NSMutableArray *out = [NSMutableArray array];
    for (int i = 0; i < ctx.menu.num_candidates; ++i) {
        char *c = ctx.menu.candidates[i].comment;
        [out addObject:c ? [NSString stringWithUTF8String:c] : @""];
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

- (BOOL)selectCandidate:(NSInteger)index {
    if (![self isReady]) return NO;
    return rime()->select_candidate(_session, (size_t)index) ? YES : NO;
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

@end

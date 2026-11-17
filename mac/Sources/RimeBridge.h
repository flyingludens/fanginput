// RimeBridge.h —— 把 librime 的 C API 包成 ObjC 接口给 Swift 用
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 线程契约：本类是全局单例 + 单一 session，librime 的 session API 不是线程安全的。
/// 所有方法只能在主线程调用（IMKit 回调、设置页都在主线程）。`setup`/`redeploy` 会
/// destroy/create session，绝不能在后台线程与按键并发执行。
@interface RimeBridge : NSObject

+ (instancetype)shared;

/// 初始化 + 部署。首次会编译词典，可能要几十秒。
/// 引擎 ready 但候选出不来时（部署产物与运行时格式不同源）会自动全量重建。
- (void)setup;

/// 强制全量重建部署（`--deploy` 命令行 / 设置页「重新部署」）。
/// 必须用本运行时自己编译：外部 librime 的产物格式可能不同（prism 4.0 vs 5.0）。
- (void)redeploy;

/// 显式收尾：finalize 引擎、销毁 session。进程内重建引擎 / 自检结束时需要。
- (void)shutdown;

- (BOOL)isReady;

/// 处理按键（X11 keysym）。keysym 可超过 16 位（Unicode 0x01000000 + codepoint），
/// 用 uint32_t 原值传入，不要截断（截断会让 emoji / 扩展区汉字变成不相干的键）。
/// 返回 YES 表示输入法消费了这个键。
- (BOOL)processKey:(uint32_t)keycode modifiers:(uint32_t)modifiers;

/// 当前候选与预编辑串
- (NSArray<NSString *> *)candidates;
- (NSArray<NSString *> *)candidateComments;
- (NSString *)preedit;
- (BOOL)hasComposition;
- (NSInteger)pageSize;
- (NSString *)pageIndicator;
- (BOOL)isLastPage;
- (NSInteger)pageNo;

/// 一次 get_context 取齐当前帧的全部状态，避免刷新时 5~6 次 context 深拷贝，
/// 也保证同一帧内候选与页码来自同一个 context。
/// keys: preedit:String, candidates:[String], comments:[String],
///       pageNo:Int(0 基), isLastPage:Bool, pageSize:Int, hasComposition:Bool
- (NSDictionary<NSString *, id> *)snapshot;

/// index 为非负下标；越界返回 NO，不做越界读。
- (BOOL)selectCandidate:(NSUInteger)index;
- (BOOL)selectCandidateOnCurrentPage:(NSUInteger)index;
- (void)clearComposition;

/// 运行时选项（ascii_punct / s2t / emoji…）。名字取自方案 switches。
- (void)setOption:(NSString *)name value:(BOOL)value;
- (BOOL)getOption:(NSString *)name;

/// 取出待上屏文本（取完清空）
- (nullable NSString *)takeCommit;

@end

NS_ASSUME_NONNULL_END

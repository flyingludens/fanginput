// RimeBridge.h —— 把 librime 的 C API 包成 ObjC 接口给 Swift 用
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface RimeBridge : NSObject

+ (instancetype)shared;

/// 初始化 + 部署。首次会编译词典，可能要几十秒。
/// 引擎 ready 但候选出不来时（部署产物与运行时格式不同源）会自动全量重建。
- (void)setup;

/// 强制全量重建部署（`--deploy` 命令行 / 设置页「重新部署」）。
/// 必须用本运行时自己编译：外部 librime 的产物格式可能不同（prism 4.0 vs 5.0）。
- (void)redeploy;
- (BOOL)isReady;

/// 处理按键（X11 keysym）。返回 YES 表示输入法消费了这个键。
- (BOOL)processKey:(uint16_t)keycode modifiers:(uint32_t)modifiers;

/// 当前候选与预编辑串
- (NSArray<NSString *> *)candidates;
- (NSArray<NSString *> *)candidateComments;
- (NSString *)preedit;
- (BOOL)hasComposition;
- (NSInteger)pageSize;
- (NSString *)pageIndicator;
- (BOOL)isLastPage;
- (NSInteger)pageNo;

- (BOOL)selectCandidate:(NSInteger)index;
- (BOOL)selectCandidateOnCurrentPage:(NSInteger)index;
- (void)clearComposition;

/// 运行时选项（ascii_punct / s2t / emoji…）。名字取自方案 switches。
- (void)setOption:(NSString *)name value:(BOOL)value;
- (BOOL)getOption:(NSString *)name;

/// 取出待上屏文本（取完清空）
- (nullable NSString *)takeCommit;

@end

NS_ASSUME_NONNULL_END

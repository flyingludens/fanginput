// RimeBridge.h —— 把 librime 的 C API 包成 ObjC 接口给 Swift 用
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface RimeBridge : NSObject

+ (instancetype)shared;

/// 初始化 + 部署。首次会编译词典，可能要几十秒。
- (void)setup;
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

/// 取出待上屏文本（取完清空）
- (nullable NSString *)takeCommit;

@end

NS_ASSUME_NONNULL_END

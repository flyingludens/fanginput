// RimeBridge.h —— librime 的 ObjC 包装（iOS 键盘扩展版）
// 与 mac/Sources/RimeBridge.mm 同源同语义；差异只在数据目录的来源：
// 扩展沙盒 Documents/rime（可写），首启从 bundle 的 rime-data 拷贝。
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface RimeBridge : NSObject

+ (instancetype)shared;

/// 首启拷贝数据 + 初始化 + 建会话。完成前 isReady=NO，按键走直插兜底。
- (void)setup;
- (BOOL)isReady;

/// 处理按键（X11 keysym）。返回 YES 表示 librime 消费了这个键。
- (BOOL)processKey:(uint16_t)keycode modifiers:(uint32_t)modifiers;

/// 当前页候选与预编辑串
- (NSArray<NSString *> *)candidates;
- (NSString *)preedit;
- (BOOL)hasComposition;

- (BOOL)selectCandidateOnCurrentPage:(NSInteger)index;
- (void)clearComposition;

/// 取出待上屏文本（取完清空）
- (nullable NSString *)takeCommit;

/// 运行时选项（如 ascii_mode）
- (void)setOption:(NSString *)name value:(BOOL)value;

/// 切换方案（九键：wanxiang_t9；全键：wanxiang）
- (BOOL)selectSchema:(NSString *)schemaId;

@end

NS_ASSUME_NONNULL_END

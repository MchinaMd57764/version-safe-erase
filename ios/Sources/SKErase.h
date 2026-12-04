#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 把 Mac 版 nearby_eacs 的调用流程封成一个可在 iOS 进程内驱动的小对象。
/// 只用 SetupKit 的公开选择器（运行时调用），不连接任何非指定设备。
@interface SKEraseRunner : NSObject

@property (nonatomic, copy, nullable) void (^onLog)(NSString *line);
@property (nonatomic, copy, nullable) void (^onPrompt)(int passwordType, int throttle);
@property (nonatomic, copy, nullable) void (^onState)(NSString *state);
/// 置 YES 时只跑到"激活前"，用来判断系统在哪一步拒绝调用
@property (nonatomic) BOOL stopBeforeActivate;
/// 置 YES 时不指定 UUID，交给系统自己发现附近处于恢复态的设备
@property (nonatomic) BOOL autoDiscover;

- (instancetype)initWithUUIDString:(NSString *)uuid;
- (void)start;
- (void)submitCode:(NSString *)code;
- (void)cancel;

@end

NS_ASSUME_NONNULL_END

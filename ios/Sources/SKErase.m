#import "SKErase.h"
#import <objc/runtime.h>
#import <objc/message.h>
#include <dlfcn.h>

static NSString *const kFramePath =
    @"/System/Library/PrivateFrameworks/SetupKit.framework/SetupKit";

static void CallO(id o, NSString *s, id v) {
    ((void (*)(id, SEL, id))objc_msgSend)(o, NSSelectorFromString(s), v);
}
static void CallI(id o, NSString *s, int v) {
    ((void (*)(id, SEL, int))objc_msgSend)(o, NSSelectorFromString(s), v);
}
static void CallB(id o, NSString *s, BOOL v) {
    ((void (*)(id, SEL, BOOL))objc_msgSend)(o, NSSelectorFromString(s), v);
}
static id CallGet(id o, NSString *s) {
    return ((id (*)(id, SEL))objc_msgSend)(o, NSSelectorFromString(s));
}

@implementation SKEraseRunner {
    NSString *_uuid;
    id _client;
    BOOL _done;
    BOOL _prompted;
    BOOL _configValidated;
    BOOL _eventRegistered;
    BOOL _eacsSent;
    NSString *_logPath;
}

- (instancetype)initWithUUIDString:(NSString *)uuid {
    if (self = [super init]) {
        _uuid = [uuid copy];
        NSString *dir = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
        NSString *path = [dir stringByAppendingPathComponent:@"erase.log"];
        [[NSFileManager defaultManager] createFileAtPath:path contents:nil attributes:nil];
        _logPath = [path copy];
    }
    return self;
}

- (void)log:(NSString *)line {
    NSDateFormatter *f = [NSDateFormatter new];
    f.dateFormat = @"HH:mm:ss.SSS";
    NSString *stamped = [NSString stringWithFormat:@"[%@] %@\n", [f stringFromDate:[NSDate date]], line];
    NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:_logPath];
    [fh seekToEndOfFile];
    [fh writeData:[stamped dataUsingEncoding:NSUTF8StringEncoding]];
    [fh closeFile];
    NSLog(@"[SKErase] %@", line);
    if (self.onLog) self.onLog(line);
}
- (void)state:(NSString *)s {
    if (self.onState) self.onState(s);
}

- (void)finish:(BOOL)success reason:(NSString *)reason {
    if (_done) return;
    _done = YES;
    [self log:reason];
    if (_client) {
        ((void (*)(id, SEL))objc_msgSend)(_client, NSSelectorFromString(@"invalidate"));
        _client = nil;
    }
    [self state:success ? @"完成" : @"失败"];
}

- (BOOL)configIsReviewed:(id)config {
    if (![config isKindOfClass:[NSDictionary class]]) return NO;
    NSDictionary *c = config;
    return [c[@"NeRDIntent"] isEqual:@"NeRDIntentRecoveryMenu"]
        && [c[@"NeRDSupportsMessaging"] isEqual:@YES]
        && [c[@"NeRDSupportsOOBMessaging"] isEqual:@YES]
        && [c[@"NeRDVersionKey"] isEqual:@2]
        && [c[@"NeRDSupportsEACS"] isEqual:@NO];
}

- (void)sendEACSIfReady {
    if (_done || !_configValidated || !_eventRegistered || _eacsSent) return;
    _eacsSent = YES;
    [self log:@"提交 EACS 抹除命令（只发一次，不重试）"];

    typeof(self) weakSelf = self;
    void (^completion)(NSError *) = ^(NSError *error) {
        typeof(self) self_ = weakSelf;
        if (!self_) return;
        if (error) {
            [self_ finish:NO reason:[NSString stringWithFormat:@"EACS 传输错误：%@", error.localizedDescription]];
        } else {
            [self_ log:@"EACS 命令已被设备接受，等待设备回报状态"];
            [self_ state:@"等待设备状态"];
        }
    };
    ((void (*)(id, SEL, id, id, id, id))objc_msgSend)(
        _client,
        NSSelectorFromString(@"sendEventID:eventMessage:options:completionHandler:"),
        @"osrEventID", @{@"NeRDCommand" : @"NeRDCommandEACS"}, nil, completion);
}

- (void)start {
    _done = NO; _prompted = NO; _configValidated = NO; _eventRegistered = NO; _eacsSent = NO;

    [self log:@"① dlopen SetupKit"];
    if (!dlopen(kFramePath.UTF8String, RTLD_LAZY | RTLD_LOCAL)) {
        [self finish:NO reason:@"无法加载 SetupKit（系统可能限制）"];
        return;
    }

    Class clientClass = NSClassFromString(@"SKSetupClient");
    Class deviceClass = NSClassFromString(@"SKDevice");
    if (!clientClass || !deviceClass) {
        [self finish:NO reason:@"SetupKit 里找不到 SKSetupClient / SKDevice"];
        return;
    }

    [self log:@"② 分配 SKSetupClient"];
    _client = [[clientClass alloc] init];
    [self log:@"③ 分配 SKDevice"];
    id device = [[deviceClass alloc] init];
    CallO(device, @"setIdentifier:", _uuid);
    [self log:@"④ setPeerDevice"];

    CallO(_client, @"setPeerDevice:", device);
    CallO(_client, @"setDispatchQueue:", dispatch_get_main_queue());
    CallI(_client, @"setSetupType:", 1);
    CallI(_client, @"setPasswordType:", 2);
    CallI(_client, @"setControlFlags:", 0);
    CallB(_client, @"setSkipWifi:", YES);
    CallB(_client, @"setPersistentPairing:", NO);
    CallB(_client, @"setConditionalPersistent:", NO);
    CallB(_client, @"setReversePairing:", NO);
    [self log:@"⑤ 基本参数已设置，装事件处理"];
    CallO(_client, @"setClientConfig:",
          @{@"NeRDVersionKey" : @2,
            @"NeRDSupportsMessaging" : @YES,
            @"NeRDSupportsOOBMessaging" : @YES});

    typeof(self) weakSelf = self;

    CallO(_client, @"setEventHandler:", ^(id event) {
        typeof(self) self_ = weakSelf;
        if (!self_ || self_->_done) return;
        NSString *cls = NSStringFromClass([event class]);
        if ([cls isEqualToString:@"SKEventBasicConfigUpdated"]) {
            id config = CallGet(event, @"basicConfig");
            if (![self_ configIsReviewed:config]) {
                [self_ finish:NO reason:@"设备配置与审阅条件不一致，未发命令"];
                return;
            }
            self_->_configValidated = YES;
            [self_ log:@"拿到设备 BasicConfig，校验通过"];
            [self_ state:@"配置已校验"];
            [self_ sendEACSIfReady];
        } else {
            [self_ log:[NSString stringWithFormat:@"事件：%@", cls]];
        }
    });

    CallO(_client, @"setAuthPromptHandler:",
          ^(int passwordType, unsigned flags, int throttle) {
        (void)flags;
        typeof(self) self_ = weakSelf;
        if (!self_ || self_->_done) return;
        if (self_->_prompted || throttle > 0 || throttle < -1 || passwordType != 2) {
            [self_ finish:NO reason:[NSString stringWithFormat:
                @"认证限流或被拒（throttle=%d, type=%d）——停手等 5-10 分钟再试",
                throttle, passwordType]];
            return;
        }
        self_->_prompted = YES;
        [self_ log:@"设备要求六位验证码，请查看手机屏幕"];
        [self_ state:@"等验证码"];
        if (self_.onPrompt) self_.onPrompt(passwordType, throttle);
    });

    CallO(_client, @"setAuthCompletionHandler:", ^(NSError *error) {
        typeof(self) self_ = weakSelf;
        if (!self_) return;
        if (error) {
            [self_ finish:NO reason:@"配对失败，不重试"];
        } else {
            [self_ log:@"配对成功，等待 BasicConfig"];
            [self_ state:@"配对成功"];
        }
    });

    CallO(_client, @"setOverallCompletionHandler:", ^(NSError *error) {
        typeof(self) self_ = weakSelf;
        if (!self_ || self_->_done) return;
        if (error) {
            [self_ finish:NO reason:[NSString stringWithFormat:@"Setup 结束（%@ %ld）",
                                    error.domain, (long)error.code]];
        } else if (!self_->_configValidated) {
            [self_ finish:NO reason:@"Setup 结束但没拿到已校验的配置，未发命令"];
        } else {
            [self_ log:@"本地步骤结束，等待设备 EACS 状态"];
            [self_ state:@"等待设备状态"];
        }
    });

    void (^messageHandler)(id, id, id) = ^(id eventID, id message, id options) {
        (void)options;
        typeof(self) self_ = weakSelf;
        if (!self_ || self_->_done) return;
        if (![eventID isEqual:@"osrEventID"] || ![message isKindOfClass:[NSDictionary class]]) return;
        id st = message[@"NeRDState"];
        if (![st isKindOfClass:[NSString class]]) return;
        [self_ log:[NSString stringWithFormat:@"设备状态：%@", st]];
        if ([st isEqual:@"NeRDStateEACSSuccess"]) {
            if (!self_->_eacsSent) { [self_ finish:NO reason:@"未发命令却收到状态，已停止"]; return; }
            [self_ finish:YES reason:@"设备报告 EACS 标记成功，重启后验证系统版本"];
        } else if ([st isEqual:@"NeRDStateEACSFailed"]) {
            [self_ finish:NO reason:@"设备报告 EACS 失败，不发兜底命令"];
        } else {
            [self_ finish:NO reason:@"未知设备状态，停止"];
        }
    };

    void (^registered)(NSError *) = ^(NSError *error) {
        typeof(self) self_ = weakSelf;
        if (!self_) return;
        if (error) { [self_ finish:NO reason:@"状态接收注册失败，未发命令"]; return; }
        self_->_eventRegistered = YES;
        [self_ sendEACSIfReady];
    };

    ((void (*)(id, SEL, id, id, id, id))objc_msgSend)(
        _client,
        NSSelectorFromString(@"registerEventID:options:eventHandler:completionHandler:"),
        @"osrEventID", nil, messageHandler, registered);

    [self log:@"⑥ 事件/认证/完成回调已装，注册状态接收"];
    [self log:[NSString stringWithFormat:@"连接指定设备 %@（不自动选设备）", _uuid]];
    [self state:@"连接中"];

    [self log:@"⑦ 准备步骤"];
    if ([_client respondsToSelector:NSSelectorFromString(@"_prepareSteps")]) {
        ((void (*)(id, SEL))objc_msgSend)(_client, NSSelectorFromString(@"_prepareSteps"));
    }

    NSString *activation = [_client respondsToSelector:NSSelectorFromString(@"_activateBLEWithCompletion:")]
        ? @"_activateBLEWithCompletion:" : @"activateWithCompletion:";
    if (self.stopBeforeActivate) {
        [self log:@"自检完成：到⑧之前系统都没拦，可以试激活"];
        [self finish:YES reason:@"自检通过（未真正连接设备）"];
        return;
    }
    [self log:[NSString stringWithFormat:@"⑧ 激活（%@）", activation]];
    CallO(_client, activation, ^(NSError *error) {
        typeof(self) self_ = weakSelf;
        if (!self_) return;
        if (error) {
            [self_ finish:NO reason:[NSString stringWithFormat:@"激活失败：%@（%@ %ld）",
                                    error.localizedDescription, error.domain, (long)error.code]];
        } else {
            [self_ log:@"BLE 通道已激活"];
        }
    });
}

- (void)submitCode:(NSString *)code {
    if (_done || !_client) return;
    NSMutableCharacterSet *digits = [NSMutableCharacterSet decimalDigitCharacterSet];
    NSRange bad = [code rangeOfCharacterFromSet:digits.invertedSet];
    if (code.length != 6 || bad.location != NSNotFound) {
        [self finish:NO reason:@"验证码格式不对，需要 6 位数字"];
        return;
    }
    [self log:@"提交验证码"];
    CallO(_client, @"tryPassword:", code);
}

- (void)cancel {
    if (_client) {
        ((void (*)(id, SEL))objc_msgSend)(_client, NSSelectorFromString(@"invalidate"));
        _client = nil;
    }
    if (!_done) { _done = YES; [self log:@"已取消"]; [self state:@"已停止"]; }
}

@end

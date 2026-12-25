#import "SystemBattery.h"
#import <CoreGraphics/CoreGraphics.h>
#import <dlfcn.h>
#import <objc/message.h>

static id smartCharging(void) {
    static id client;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dlopen("/System/Library/PrivateFrameworks/PowerUI.framework/PowerUI", RTLD_LAZY);
        id c = [NSClassFromString(@"PowerUISmartChargeClient") alloc];
        SEL init = NSSelectorFromString(@"initWithClientName:");
        if ([c respondsToSelector:init]) client = ((id (*)(id, SEL, id))objc_msgSend)(c, init, @"Battery+");
    });
    return client;
}

int SystemChargeLimit(void) {
    id client = smartCharging();
    SEL s = NSSelectorFromString(@"getMCLLimitWithError:");
    if (![client respondsToSelector:s]) return 0;
    NSError *error = nil;
    unsigned char limit = ((unsigned char (*)(id, SEL, NSError **))objc_msgSend)(client, s, &error);
    return error == nil && limit >= 1 && limit <= 100 ? limit : 0;
}

NSArray<NSNumber *> *SystemChargeLimitChoices(void) {
    id client = smartCharging();
    SEL s = NSSelectorFromString(@"availableChargeLimitsWithError:");
    if (![client respondsToSelector:s]) return @[];
    NSError *error = nil;
    id limits = ((id (*)(id, SEL, NSError **))objc_msgSend)(client, s, &error);
    if (error || ![limits isKindOfClass:NSArray.class]) return @[];
    for (id limit in limits) if (![limit isKindOfClass:NSNumber.class]) return @[];
    return limits;
}

BOOL SetSystemChargeLimit(int limit) {
    id client = smartCharging();
    SEL s = NSSelectorFromString(@"setMCLLimit:error:");
    if (![client respondsToSelector:s] || ![SystemChargeLimitChoices() containsObject:@(limit)]) return NO;
    NSError *error = nil;
    // Ends a one-time charge to full. It goes first because it also puts the limit back to 80%.
    SEL enable = NSSelectorFromString(@"enableMCL:");
    if (limit < 100 && [client respondsToSelector:enable]) {
        BOOL enabled = ((BOOL (*)(id, SEL, NSError **))objc_msgSend)(client, enable, &error);
        if (!enabled || error) return NO;
    }
    BOOL ok = ((BOOL (*)(id, SEL, unsigned char, NSError **))objc_msgSend)(client, s, (unsigned char)limit, &error);
    return ok && error == nil && SystemChargeLimit() == limit;
}

BOOL ChargeToFullNow(void) {
    id client = smartCharging();
    SEL s = NSSelectorFromString(@"temporarilyDisableMCL:");
    if (![client respondsToSelector:s]) return NO;
    NSError *error = nil;
    BOOL ok = ((BOOL (*)(id, SEL, NSError **))objc_msgSend)(client, s, &error);
    return ok && error == nil;
}

float DisplayBrightness(void) {
    static int (*get)(CGDirectDisplayID, float *);
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *lib = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY);
        if (lib) get = (int (*)(CGDirectDisplayID, float *))dlsym(lib, "DisplayServicesGetBrightness");
    });
    CGDirectDisplayID displays[8];
    uint32_t count = 0;
    CGGetOnlineDisplayList(8, displays, &count);
    for (uint32_t i = 0; get && i < count; i++) {
        float value = 0;
        if (CGDisplayIsBuiltin(displays[i]) && get(displays[i], &value) == 0) return value;
    }
    return -1;
}

#import "system_battery.h"
#import <CoreGraphics/CoreGraphics.h>
#import <dlfcn.h>
#import <objc/message.h>

// macOS has no public way to set the charge limit, so this asks the same private class System Settings does.
static id smartCharging(void) {
    static id client;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dlopen("/System/Library/PrivateFrameworks/PowerUI.framework/PowerUI", RTLD_LAZY);
        id new_client = [NSClassFromString(@"PowerUISmartChargeClient") alloc];
        SEL start = NSSelectorFromString(@"initWithClientName:");
        if ([new_client respondsToSelector:start]) {
            client = ((id (*)(id, SEL, id))objc_msgSend)(new_client, start, @"Battery+");
        }
    });
    return client;
}

// For the calls that only take an error and say whether they worked.
static BOOL call(NSString *name) {
    id client = smartCharging();
    SEL selector = NSSelectorFromString(name);
    if (![client respondsToSelector:selector]) {
        return NO;
    }
    NSError *error = nil;
    BOOL worked = ((BOOL (*)(id, SEL, NSError **))objc_msgSend)(client, selector, &error);
    return worked && error == nil;
}

int SystemChargeLimit(void) {
    id client = smartCharging();
    SEL get_limit = NSSelectorFromString(@"getMCLLimitWithError:");
    if (![client respondsToSelector:get_limit]) {
        return 0;
    }
    NSError *error = nil;
    unsigned char limit = ((unsigned char (*)(id, SEL, NSError **))objc_msgSend)(client, get_limit, &error);
    return error == nil && limit >= 1 && limit <= 100 ? limit : 0;
}

NSArray<NSNumber *> *SystemChargeLimitChoices(void) {
    id client = smartCharging();
    SEL get_choices = NSSelectorFromString(@"availableChargeLimitsWithError:");
    if (![client respondsToSelector:get_choices]) {
        return @[];
    }
    NSError *error = nil;
    id choices = ((id (*)(id, SEL, NSError **))objc_msgSend)(client, get_choices, &error);
    if (error || ![choices isKindOfClass:NSArray.class]) {
        return @[];
    }
    for (id choice in choices) {
        if (![choice isKindOfClass:NSNumber.class]) {
            return @[];
        }
    }
    return choices;
}

BOOL SetSystemChargeLimit(int limit) {
    id client = smartCharging();
    SEL set_limit = NSSelectorFromString(@"setMCLLimit:error:");
    if (![client respondsToSelector:set_limit] || ![SystemChargeLimitChoices() containsObject:@(limit)]) {
        return NO;
    }
    // Ends a one-time charge to full. It goes first because it also puts the limit back to 80%.
    BOOL can_enable = [client respondsToSelector:NSSelectorFromString(@"enableMCL:")];
    if (limit < 100 && can_enable && !call(@"enableMCL:")) {
        return NO;
    }
    NSError *error = nil;
    BOOL worked = ((BOOL (*)(id, SEL, unsigned char, NSError **))objc_msgSend)(client, set_limit, limit, &error);
    return worked && error == nil && SystemChargeLimit() == limit;
}

BOOL ChargeToFullNow(void) {
    return call(@"temporarilyDisableMCL:");
}

float DisplayBrightness(void) {
    static int (*get_brightness)(CGDirectDisplayID, float *);
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        const char *path = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices";
        void *library = dlopen(path, RTLD_LAZY);
        if (library) {
            get_brightness = (int (*)(CGDirectDisplayID, float *))dlsym(library, "DisplayServicesGetBrightness");
        }
    });

    CGDirectDisplayID displays[8];
    uint32_t count = 0;
    CGGetOnlineDisplayList(8, displays, &count);
    for (uint32_t i = 0; get_brightness && i < count; i++) {
        float brightness = 0;
        if (CGDisplayIsBuiltin(displays[i]) && get_brightness(displays[i], &brightness) == 0) {
            return brightness;
        }
    }
    return -1;
}

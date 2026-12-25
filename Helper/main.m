#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <notify.h>
#import <objc/message.h>

static const int lowest = 10, highest = 99;

static int fail(const char *reason) {
    fprintf(stderr, "%s\n", reason);
    return 1;
}

static int parse(const char *text) {
    size_t length = strlen(text);
    if (length != 2 || strspn(text, "0123456789") != length) return 0;
    int limit = atoi(text);
    return limit >= lowest && limit <= highest ? limit : 0;
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        int limit = argc == 2 ? parse(argv[1]) : 0;
        if (!limit) return fail("Give one whole number from 10 to 99.");
        if (setuid(0) != 0) return fail("This needs to run as root.");
        setenv("HOME", "/var/root", 1);

        dlopen("/System/Library/PrivateFrameworks/PowerUI.framework/PowerUI", RTLD_LAZY);
        id client = [NSClassFromString(@"PowerUISmartChargeClient") alloc];
        SEL init = NSSelectorFromString(@"initWithClientName:");
        SEL enable = NSSelectorFromString(@"enableMCL:");
        SEL read = NSSelectorFromString(@"getMCLLimitWithError:");
        for (NSString *name in @[@"initWithClientName:", @"enableMCL:", @"getMCLLimitWithError:"])
            if (![client respondsToSelector:NSSelectorFromString(name)]) return fail("This macOS version isn't supported.");
        client = ((id (*)(id, SEL, id))objc_msgSend)(client, init, @"Battery+");

        // Also ends a one-time charge to full.
        NSError *error = nil;
        BOOL enabled = ((BOOL (*)(id, SEL, NSError **))objc_msgSend)(client, enable, &error);
        if (!enabled || error) return fail("macOS didn't turn the charge limit on.");

        CFStringRef domain = CFSTR("com.apple.smartcharging.topoffprotection");
        CFStringRef user = kCFPreferencesCurrentUser, host = kCFPreferencesAnyHost;
        CFPreferencesSetValue(CFSTR("MCLFeatureState"), (__bridge CFNumberRef)@1, domain, user, host);
        CFPreferencesSetValue(CFSTR("mclLimitValue"), (__bridge CFNumberRef)@(limit), domain, user, host);
        if (!CFPreferencesSynchronize(domain, user, host)) return fail("The charge limit couldn't be saved.");
        notify_post("com.apple.smartcharging.defaultschanged");

        for (int i = 0; i < 30; i++) {
            error = nil;
            int now = ((unsigned char (*)(id, SEL, NSError **))objc_msgSend)(client, read, &error);
            if (!error && now == limit) return 0;
            usleep(100000);
        }
        return fail("macOS didn't accept the charge limit.");
    }
}

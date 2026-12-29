// Saves a charge limit under 80%, which macOS only accepts from root. Battery+ runs it through sudo.

#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <notify.h>
#import <objc/message.h>

static const int lowest = 10;
static const int highest = 99;

static int fail(const char *reason) {
    fprintf(stderr, "%s\n", reason);
    return 1;
}

static int parse(const char *text) {
    size_t length = strlen(text);
    if (length != 2 || strspn(text, "0123456789") != length) {
        return 0;
    }
    int limit = atoi(text);
    return limit >= lowest && limit <= highest ? limit : 0;
}

static BOOL save(int limit) {
    CFStringRef domain = CFSTR("com.apple.smartcharging.topoffprotection");
    CFStringRef user = kCFPreferencesCurrentUser;
    CFStringRef host = kCFPreferencesAnyHost;
    CFPreferencesSetValue(CFSTR("MCLFeatureState"), (__bridge CFNumberRef)@1, domain, user, host);
    CFPreferencesSetValue(CFSTR("mclLimitValue"), (__bridge CFNumberRef)@(limit), domain, user, host);
    return CFPreferencesSynchronize(domain, user, host);
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        int limit = argc == 2 ? parse(argv[1]) : 0;
        if (!limit) {
            return fail("Give one whole number from 10 to 99.");
        }
        if (setuid(0) != 0) {
            return fail("This needs to run as root.");
        }
        setenv("HOME", "/var/root", 1);

        dlopen("/System/Library/PrivateFrameworks/PowerUI.framework/PowerUI", RTLD_LAZY);
        id client = [NSClassFromString(@"PowerUISmartChargeClient") alloc];
        SEL start = NSSelectorFromString(@"initWithClientName:");
        SEL enable = NSSelectorFromString(@"enableMCL:");
        SEL get_limit = NSSelectorFromString(@"getMCLLimitWithError:");
        BOOL is_supported = [client respondsToSelector:start]
            && [client respondsToSelector:enable]
            && [client respondsToSelector:get_limit];
        if (!is_supported) {
            return fail("This macOS version isn't supported.");
        }
        client = ((id (*)(id, SEL, id))objc_msgSend)(client, start, @"Battery+");

        // Also ends a one-time charge to full.
        NSError *error = nil;
        BOOL enabled = ((BOOL (*)(id, SEL, NSError **))objc_msgSend)(client, enable, &error);
        if (!enabled || error) {
            return fail("macOS didn't turn the charge limit on.");
        }
        if (!save(limit)) {
            return fail("The charge limit couldn't be saved.");
        }
        notify_post("com.apple.smartcharging.defaultschanged");

        // macOS takes a moment to pick it up.
        for (int i = 0; i < 30; i++) {
            error = nil;
            int current = ((unsigned char (*)(id, SEL, NSError **))objc_msgSend)(client, get_limit, &error);
            if (!error && current == limit) {
                return 0;
            }
            usleep(100000);
        }
        return fail("macOS didn't accept the charge limit.");
    }
}

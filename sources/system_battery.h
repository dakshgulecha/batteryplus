#import <Foundation/Foundation.h>

// The charge limit calls can wait on a system service, so use them off the main thread.

int SystemChargeLimit(void);
NSArray<NSNumber *> *SystemChargeLimitChoices(void);
BOOL SetSystemChargeLimit(int limit);
BOOL ChargeToFullNow(void);
float DisplayBrightness(void);

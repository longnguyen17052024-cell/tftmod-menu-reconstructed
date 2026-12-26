//
//  TFTModOverlayController_reconstructed.mm
//  Best-effort partial reconstruction (stub) from tftmod.dylib symbols/strings.
//  NOT original source. NOT complete.
//

#import "TFTModUI_reconstructed.h"

@interface TFTModOverlayController : NSObject
+ (void)install;
@end

@implementation TFTModOverlayController

+ (void)install {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        dispatch_async(dispatch_get_main_queue(), ^{
            [[TFTModUI shared] installOverlay];
            NSLog(@"[TFTMod] reconstructed overlay installed");
        });
    });
}

@end

// Entry point: dylib is weak-loaded by the app executable; no external caller
// invokes our install, so hook app launch notification + fallback timer.
__attribute__((constructor)) static void tftmod_reconstructed_entry(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (UIApplication.sharedApplication.applicationState != UIApplicationStateInactive &&
            UIApplication.sharedApplication.keyWindow != nil) {
            [TFTModOverlayController install];
        } else {
            [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidFinishLaunchingNotification
                                                                object:nil
                                                                 queue:[NSOperationQueue mainQueue]
                                                            usingBlock:^(NSNotification * _Nonnull note) {
                [TFTModOverlayController install];
            }];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [TFTModOverlayController install];
            });
        }
    });
}

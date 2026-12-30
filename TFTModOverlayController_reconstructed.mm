#import "TFTModUI_reconstructed.h"
#include "imgui.h"
#include "imgui_impl_ios.h"
#import <QuartzCore/QuartzCore.h>

@implementation TFTModOverlayController_reconstructed

+ (void)install {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        dispatch_async(dispatch_get_main_queue(), ^{
            [[TFTModUI shared] installOverlay];
            NSLog(@"[TFTMod] reconstructed overlay installed");
        });
    });
}

+ (void)setupWithWindow:(UIWindow *)window {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        IMGUI_CHECKVERSION();
        ImGui::CreateContext();
        ImGuiIO& io = ImGui::GetIO();
        io.FontGlobalScale = 1.5f;
        ImGui_ImplIOS_Init(window);
    });
}

@end

// Entry point: dylib is weak-loaded by the app executable; no external caller
// invokes our install, so hook app launch notification + fallback timer.
__attribute__((constructor)) static void tftmod_reconstructed_entry(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (UIApplication.sharedApplication &&
            UIApplication.sharedApplication.applicationState != UIApplicationStateInactive &&
            UIApplication.sharedApplication.keyWindow != nil) {
            [TFTModOverlayController_reconstructed install];
        } else {
            [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidFinishLaunchingNotification
                                                                object:nil
                                                                 queue:[NSOperationQueue mainQueue]
                                                            usingBlock:^(NSNotification * _Nonnull note) {
                [TFTModOverlayController_reconstructed install];
            }];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [TFTModOverlayController_reconstructed install];
            });
        }
    });
}

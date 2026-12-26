#import "TFTModUI_reconstructed.h"
#include "imgui.h"
#include "imgui_impl_ios.h"

@interface TFTModOverlayController_reconstructed : NSObject
+ (void)setupWithWindow:(UIWindow *)window;
@end

@implementation TFTModOverlayController_reconstructed

+ (void)setupWithWindow:(UIWindow *)window {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        // Initialize ImGui
        IMGUI_CHECKVERSION();
        ImGui::CreateContext();
        ImGuiIO& io = ImGui::GetIO();
        io.FontGlobalScale = 1.5f; // Adjust scale for iPhone screen

        // Setup platform backend
        ImGui_ImplIOS_Init(window);
    });
}

@end
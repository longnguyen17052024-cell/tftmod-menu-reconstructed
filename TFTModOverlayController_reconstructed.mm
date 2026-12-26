#import "TFTModUI_reconstructed.h"
#include "imgui.h"
#include "imgui_impl_ios.h"

@interface TFTModOverlayController_reconstructed : NSObject
@property (nonatomic, strong) UIWindow *window;
+ (void)installOnWindow:(UIWindow *)w;
@end

@implementation TFTModOverlayController_reconstructed

+ (void)installOnWindow:(UIWindow *)w {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        self.window = w;
        // Initialize ImGui on the main thread
        [self initImGui];
    });
}

+ (void)initImGui {
    IMGUI_CHECKVERSION();
    ImGui::CreateContext();
    ImGuiIO& io = ImGui::GetIO();
    io.FontGlobalScale = 1.5f; // Adjust scale for iPhone screen

    // Setup platform and renderer backends
    // Window is available via the installOnWindow: class method
}

@end
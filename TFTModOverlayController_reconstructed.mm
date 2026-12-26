#import "TFTModOverlayController_reconstructed.h"
#include "imgui.h"
#include "imgui_impl_ios.h"

@implementation TFTModOverlayController_reconstructed

+ (void)load {
    // Register as a hook target
    [self registerAsHookTarget];
}

- (void)hookedApplicationDidFinishLaunching:(NSNotification *)notification {
    // Initialize ImGui
    IMGUI_CHECKVERSION();
    ImGui::CreateContext();
    ImGuiIO& io = ImGui::GetIO();
    io.FontGlobalScale = 1.5f; // Adjust scale for iPhone screen

    // Setup platform and renderer backends
    ImGui_ImplIOS_Init(self.window);
    ImGui_ImplIOS_Init();
}

- (void)hookedApplicationWillResignActive:(NSNotification *)notification {
    ImGui_ImplIOS_Shutdown();
    ImGui::DestroyContext();
}

- (void)drawMenu {
    ImGui::Begin("TFTMod Menu", NULL, ImGuiWindowFlags_NoTitleBar | ImGuiWindowFlags_NoResize);

    // Menu items here
    if (ImGui::Button("Assist Mode")) {
        // Handle assist mode
    }
    if (ImGui::Button("Manual Mode")) {
        // Handle manual mode
    }

    ImGui::End();
}

@end
#ifndef IMGUI_IMPL_IOS_H
#define IMGUI_IMPL_IOS_H

#include "imgui.h"

// Forward declarations for iOS types
@class UIView;
@class UIWindow;
@class UIWindowScene;

// Setup ImGui for iOS - uses UIWindow pointer
bool        ImGui_ImplIOS_Init(UIWindow *window);
// Set the native UIView used for DisplaySize / framebuffer scale (e.g. EAGL view)
void        ImGui_ImplIOS_SetNativeView(UIView *view);
// Cleanup ImGui for iOS
void        ImGui_ImplIOS_Shutdown();
// New frame for ImGui iOS
void        ImGui_ImplIOS_NewFrame();
// Render function (call from your render loop)
void        ImGui_ImplIOS_RenderDrawLists(ImDrawData* draw_data);

// Helper to get the native view from a UIWindow
id          ImGui_ImplIOS_GetNativeView(UIWindow *window);

#endif /* IMGUI_IMPL_IOS_H */
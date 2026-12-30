#import "imgui_impl_ios.h"
#import "imgui_impl_opengles2.h"
#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>

// OpenGL types
#ifndef GL_DEPTH_TEST
#define GL_DEPTH_TEST 0x0B71
#endif
#ifndef GL_COLOR_BUFFER_BIT
#define GL_COLOR_BUFFER_BIT 0x4000
#endif
#ifndef GL_DEPTH_BUFFER_BIT
#define GL_DEPTH_BUFFER_BIT 0x0100
#endif
#ifndef GL_TEXTURE_2D
#define GL_TEXTURE_2D 0x0DE1
#endif
#ifndef GL_BLEND
#define GL_BLEND 0xBE2F
#endif
#ifndef GL_SRC_ALPHA
#define GL_SRC_ALPHA 0x0303
#endif
#ifndef GL_ONE_MINUS_SRC_ALPHA
#define GL_ONE_MINUS_SRC_ALPHA 0x0304
#endif
#ifndef GL_CULL_FACE
#define GL_CULL_FACE 0x0B44
#endif
#ifndef GL_BLEND_EQUATION
#define GL_BLEND_EQUATION 0x8030
#endif
#ifndef GL_BLEND_FUNC
#define GL_BLEND_FUNC 0x80BE
#endif
#ifndef GL_MIN
#define GL_MIN 0x8A2D
#endif
#ifndef GL_MAX
#define GL_MAX 0x8A2E
#endif

// NSObject category for window access
@interface NSObject (ImGuiIOS)
- (UIWindow *)window;
- (UIView *)view;
@end

@implementation NSObject (ImGuiIOS)
@end

static id s_Window = nil;
static UIView *s_NativeView = nil;

bool ImGui_ImplIOS_Init(UIWindow *window) {
    s_Window = window;
    s_NativeView = window ? window.rootViewController.view : nil;
    return s_NativeView != nil;
}

void ImGui_ImplIOS_SetNativeView(UIView *view) {
    s_NativeView = view;
}

void ImGui_ImplIOS_Shutdown() {
    s_Window = nil;
    s_NativeView = nil;
}

void ImGui_ImplIOS_NewFrame() {
    ImGuiIO& io = ImGui::GetIO();
    CGRect bounds = s_NativeView ? s_NativeView.bounds : [UIScreen mainScreen].bounds;
    if (bounds.size.width <= 0 || bounds.size.height <= 0)
        bounds = [UIScreen mainScreen].bounds;
    io.DisplaySize = ImVec2(bounds.size.width, bounds.size.height);
    CGFloat scale = s_NativeView ? s_NativeView.contentScaleFactor : [UIScreen mainScreen].scale;
    io.DisplayFramebufferScale = ImVec2(scale > 0 ? (float)scale : 1.0f, scale > 0 ? (float)scale : 1.0f);
    // Real elapsed time keeps animations smooth at any timer rate
    static CFAbsoluteTime s_LastFrameTime = 0.0;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (s_LastFrameTime > 0.0) {
        double dt = now - s_LastFrameTime;
        if (dt < 1.0 / 240.0) dt = 1.0 / 240.0;
        if (dt > 0.1) dt = 0.1;
        io.DeltaTime = (float)dt;
    } else {
        io.DeltaTime = 1.0f / 30.0f;
    }
    s_LastFrameTime = now;
    // Never let NewFrame() abort on an unbuilt font atlas
    if (!io.Fonts->IsBuilt()) io.Fonts->Build();
    ImGui::NewFrame();
}

void ImGui_ImplIOS_RenderDrawLists(ImDrawData* draw_data) {
    // Render ImGui draw data using OpenGL ES 2.0 backend
    ImGui_ImplOpenGLES2_RenderDrawLists(draw_data);
}

// Helper to get native view
id ImGui_ImplIOS_GetNativeView(UIWindow *window) {
    return window ? window.rootViewController.view : nil;
}
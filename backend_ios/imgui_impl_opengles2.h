#ifndef IMGUI_IMPL_OPENGLES2_H
#define IMGUI_IMPL_OPENGLES2_H

#include "imgui.h"

// OpenGL ES 2.0 backend for ImGui (iOS compatible)
// Must be called from code that has an active GL context
bool        ImGui_ImplOpenGLES2_Init();
void        ImGui_ImplOpenGLES2_Shutdown();
void        ImGui_ImplOpenGLES2_NewFrame();
void        ImGui_ImplOpenGLES2_RenderDrawLists(ImDrawData* draw_data);
void        ImGui_ImplOpenGLES2_RenderDrawData(ImDrawData* draw_data);

#endif /* IMGUI_IMPL_OPENGLES2_H */
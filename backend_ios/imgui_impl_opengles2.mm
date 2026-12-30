#import "imgui_impl_opengles2.h"
#import <OpenGLES/ES2/gl.h>
#import <OpenGLES/ES2/glext.h>
#import <string.h>
#import <stdlib.h>

// Shader sources (GLSL ES 1.00)
static const char* g_vertex_shader_glsl =
    "#version 100\n"
    "uniform mat4 ProjMtx;\n"
    "attribute vec2 aPosition;\n"
    "attribute vec2 aTexCoord;\n"
    "attribute vec4 aColor;\n"
    "varying vec2 vTexCoord;\n"
    "varying vec4 vColor;\n"
    "void main() {\n"
    "  vTexCoord = aTexCoord;\n"
    "  vColor = aColor;\n"
    "  gl_Position = ProjMtx * vec4(aPosition.xy, 0.0, 1.0);\n"
    "}\n";

static const char* g_fragment_shader_glsl =
    "#version 100\n"
    "precision mediump float;\n"
    "uniform sampler2D uTexture;\n"
    "varying vec2 vTexCoord;\n"
    "varying vec4 vColor;\n"
    "void main() {\n"
    "  gl_FragColor = vColor * texture2D(uTexture, vTexCoord);\n"
    "}\n";

static GLuint g_Program = 0;
static GLuint g_FontTexture = 0;
static GLuint g_BufferVtx = 0;
static GLuint g_BufferIdx = 0;
static GLint  g_UniformTex = -1;
static GLint  g_UniformProjMtx = -1;
static GLint  g_AttribPosition = -1;
static GLint  g_AttribTexCoord = -1;
static GLint  g_AttribColor = -1;

static GLuint CompileShader(GLenum type, const char* src) {
    GLuint sh = glCreateShader(type);
    glShaderSource(sh, 1, &src, NULL);
    glCompileShader(sh);
    GLint ok = 0;
    glGetShaderiv(sh, GL_COMPILE_STATUS, &ok);
    if (!ok) { glDeleteShader(sh); return 0; }
    return sh;
}

bool ImGui_ImplOpenGLES2_Init() {
    // Always build the font atlas first, even if there is no GL context yet.
    ImGuiIO& atlas_io = ImGui::GetIO();
    if (!atlas_io.Fonts->IsBuilt()) {
        unsigned char* atlas_pixels = NULL;
        int atlas_w = 0, atlas_h = 0, atlas_bpp = 0;
        atlas_io.Fonts->GetTexDataAsRGBA32(&atlas_pixels, &atlas_w, &atlas_h, &atlas_bpp);
    }

    GLuint vs = CompileShader(GL_VERTEX_SHADER, g_vertex_shader_glsl);
    GLuint fs = CompileShader(GL_FRAGMENT_SHADER, g_fragment_shader_glsl);
    if (!vs || !fs) return false;
    g_Program = glCreateProgram();
    glAttachShader(g_Program, vs);
    glAttachShader(g_Program, fs);
    glLinkProgram(g_Program);
    glDeleteShader(vs);
    glDeleteShader(fs);
    GLint ok = 0;
    glGetProgramiv(g_Program, GL_LINK_STATUS, &ok);
    if (!ok) return false;

    g_UniformTex     = glGetUniformLocation(g_Program, "uTexture");
    g_UniformProjMtx = glGetUniformLocation(g_Program, "ProjMtx");
    g_AttribPosition = glGetAttribLocation(g_Program, "aPosition");
    g_AttribTexCoord = glGetAttribLocation(g_Program, "aTexCoord");
    g_AttribColor    = glGetAttribLocation(g_Program, "aColor");

    glGenBuffers(1, &g_BufferVtx);
    glGenBuffers(1, &g_BufferIdx);

    // Build font atlas texture
    ImGuiIO& io = ImGui::GetIO();
    unsigned char* pixels = NULL;
    int width = 0, height = 0;
    io.Fonts->GetTexDataAsRGBA32(&pixels, &width, &height);
    glGenTextures(1, &g_FontTexture);
    glBindTexture(GL_TEXTURE_2D, g_FontTexture);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    // GL_UNPACK_ROW_LENGTH is not part of OpenGL ES 2.0
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, width, height, 0, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
    io.Fonts->SetTexID((ImTextureID)(intptr_t)g_FontTexture);
    return true;
}

void ImGui_ImplOpenGLES2_Shutdown() {
    if (g_Program)      { glDeleteProgram(g_Program); g_Program = 0; }
    if (g_BufferVtx)    { glDeleteBuffers(1, &g_BufferVtx); g_BufferVtx = 0; }
    if (g_BufferIdx)    { glDeleteBuffers(1, &g_BufferIdx); g_BufferIdx = 0; }
    if (g_FontTexture)  { glDeleteTextures(1, &g_FontTexture); g_FontTexture = 0; }
}

void ImGui_ImplOpenGLES2_NewFrame() {
    // DisplaySize handled by ImGui_ImplIOS_NewFrame
}

static void SetupRenderState(ImDrawData* draw_data, int fb_width, int fb_height) {
    glEnable(GL_BLEND);
    glBlendEquation(GL_FUNC_ADD);
    glBlendFuncSeparate(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA, GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
    glDisable(GL_CULL_FACE);
    glDisable(GL_DEPTH_TEST);
    glDisable(GL_STENCIL_TEST);
    glEnable(GL_SCISSOR_TEST);

    float L = draw_data->DisplayPos.x, R = draw_data->DisplayPos.x + draw_data->DisplaySize.x;
    float T = draw_data->DisplayPos.y, B = draw_data->DisplayPos.y + draw_data->DisplaySize.y;
    const float ortho[16] = {
        2.0f/(R-L),   0.0f,          0.0f,   0.0f,
        0.0f,         2.0f/(T-B),    0.0f,   0.0f,
        0.0f,         0.0f,         -1.0f,   0.0f,
        (R+L)/(L-R),  (T+B)/(B-T),   0.0f,   1.0f,
    };
    glUseProgram(g_Program);
    glUniform1i(g_UniformTex, 0);
    glUniformMatrix4fv(g_UniformProjMtx, 1, GL_FALSE, ortho);
    (void)fb_width; (void)fb_height;
}

void ImGui_ImplOpenGLES2_RenderDrawData(ImDrawData* draw_data) {
    if (!g_Program || !draw_data) return;
    int fb_width  = (int)(draw_data->DisplaySize.x * draw_data->FramebufferScale.x);
    int fb_height = (int)(draw_data->DisplaySize.y * draw_data->FramebufferScale.y);
    if (fb_width <= 0 || fb_height <= 0) return;
    glViewport(0, 0, fb_width, fb_height);
    glClearColor(0.0f, 0.0f, 0.0f, 0.0f);
    glClear(GL_COLOR_BUFFER_BIT);
    if (draw_data->TotalVtxCount == 0) return;

    SetupRenderState(draw_data, fb_width, fb_height);

    GLsizei vtx_size = draw_data->TotalVtxCount * (GLsizei)sizeof(ImDrawVert);
    GLsizei idx_size = draw_data->TotalIdxCount * (GLsizei)sizeof(ImDrawIdx);
    glBindBuffer(GL_ARRAY_BUFFER, g_BufferVtx);
    glBufferData(GL_ARRAY_BUFFER, vtx_size, NULL, GL_STREAM_DRAW);
    ImDrawVert* vtx_dst = (ImDrawVert*)glMapBufferOES(GL_ARRAY_BUFFER, GL_WRITE_ONLY_OES);
    glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, g_BufferIdx);
    glBufferData(GL_ELEMENT_ARRAY_BUFFER, idx_size, NULL, GL_STREAM_DRAW);
    ImDrawIdx* idx_dst = (ImDrawIdx*)glMapBufferOES(GL_ELEMENT_ARRAY_BUFFER, GL_WRITE_ONLY_OES);
    if (!vtx_dst || !idx_dst) {
        if (vtx_dst) glUnmapBufferOES(GL_ARRAY_BUFFER);
        if (idx_dst) glUnmapBufferOES(GL_ELEMENT_ARRAY_BUFFER);
        return;
    }
    for (int n = 0; n < draw_data->CmdListsCount; n++) {
        const ImDrawList* cmd_list = draw_data->CmdLists[n];
        memcpy(vtx_dst, cmd_list->VtxBuffer.Data, cmd_list->VtxBuffer.Size * sizeof(ImDrawVert));
        memcpy(idx_dst, cmd_list->IdxBuffer.Data, cmd_list->IdxBuffer.Size * sizeof(ImDrawIdx));
        vtx_dst += cmd_list->VtxBuffer.Size;
        idx_dst += cmd_list->IdxBuffer.Size;
    }
    glUnmapBufferOES(GL_ARRAY_BUFFER);
    glUnmapBufferOES(GL_ELEMENT_ARRAY_BUFFER);

    ImVec2 clip_off   = draw_data->DisplayPos;
    ImVec2 clip_scale = draw_data->FramebufferScale;
    // Perf: attrib pointers only change per cmd LIST (all lists share one
    // merged GL buffer, so the base offset is the running vtx_offset), not per
    // cmd. Setting 3 attribs x hundreds of cmds per frame was measurable GLES
    // driver overhead on old A-series GPUs.
    glBindBuffer(GL_ARRAY_BUFFER, g_BufferVtx);
    // Enable attribs once per frame (state, not per-cmd).
    glEnableVertexAttribArray(g_AttribPosition);
    glEnableVertexAttribArray(g_AttribTexCoord);
    glEnableVertexAttribArray(g_AttribColor);
    int vtx_offset = 0, idx_offset = 0;
    for (int n = 0; n < draw_data->CmdListsCount; n++) {
        const ImDrawList* cmd_list = draw_data->CmdLists[n];
        glVertexAttribPointer(g_AttribPosition, 2, GL_FLOAT, GL_FALSE, sizeof(ImDrawVert), (GLvoid*)(intptr_t)(vtx_offset * sizeof(ImDrawVert) + offsetof(ImDrawVert, pos)));
        glVertexAttribPointer(g_AttribTexCoord, 2, GL_FLOAT, GL_FALSE, sizeof(ImDrawVert), (GLvoid*)(intptr_t)(vtx_offset * sizeof(ImDrawVert) + offsetof(ImDrawVert, uv)));
        glVertexAttribPointer(g_AttribColor, 4, GL_UNSIGNED_BYTE, GL_TRUE, sizeof(ImDrawVert), (GLvoid*)(intptr_t)(vtx_offset * sizeof(ImDrawVert) + offsetof(ImDrawVert, col)));
        for (int cmd_i = 0; cmd_i < cmd_list->CmdBuffer.Size; cmd_i++) {
            const ImDrawCmd* pcmd = &cmd_list->CmdBuffer[cmd_i];
            if (pcmd->UserCallback) {
                if (pcmd->UserCallback == ImDrawCallback_ResetRenderState) {
                    SetupRenderState(draw_data, fb_width, fb_height);
                } else {
                    pcmd->UserCallback(cmd_list, pcmd);
                }
            } else {
                ImVec2 clip_min((pcmd->ClipRect.x - clip_off.x) * clip_scale.x, (pcmd->ClipRect.y - clip_off.y) * clip_scale.y);
                ImVec2 clip_max((pcmd->ClipRect.z - clip_off.x) * clip_scale.x, (pcmd->ClipRect.w - clip_off.y) * clip_scale.y);
                if (clip_min.x < 0) clip_min.x = 0;
                if (clip_min.y < 0) clip_min.y = 0;
                if (clip_max.x > fb_width) clip_max.x = fb_width;
                if (clip_max.y > fb_height) clip_max.y = fb_height;
                if (clip_max.x <= clip_min.x || clip_max.y <= clip_min.y) continue;
                glScissor((int)clip_min.x, (int)(fb_height - clip_max.y), (int)(clip_max.x - clip_min.x), (int)(clip_max.y - clip_min.y));
                glBindTexture(GL_TEXTURE_2D, (GLuint)(intptr_t)pcmd->GetTexID());
                glDrawElements(GL_TRIANGLES, (GLsizei)pcmd->ElemCount, sizeof(ImDrawIdx) == 2 ? GL_UNSIGNED_SHORT : GL_UNSIGNED_INT, (GLvoid*)(intptr_t)(idx_offset * sizeof(ImDrawIdx)));
            }
            idx_offset += pcmd->ElemCount;
        }
        vtx_offset += cmd_list->VtxBuffer.Size;
    }
    glDisableVertexAttribArray(g_AttribPosition);
    glDisableVertexAttribArray(g_AttribTexCoord);
    glDisableVertexAttribArray(g_AttribColor);
    glDisable(GL_SCISSOR_TEST);
    glUseProgram(0);
}

// Legacy name kept for callers
void ImGui_ImplOpenGLES2_RenderDrawLists(ImDrawData* draw_data) {
    ImGui_ImplOpenGLES2_RenderDrawData(draw_data);
}

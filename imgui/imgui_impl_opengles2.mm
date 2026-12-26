#import "imgui_impl_opengles2.h"
#import <OpenGLES/ES2/gl.h>
#import <OpenGLES/ES2/glext.h>

// OpenGL ES 2.0 types and functions are available via <OpenGLES/ES2/gl.h>
// and <OpenGLES/ES2/glext.h> on iOS

// Vertex shader source (GLSL ES 1.0)
static const char *g_vertex_shader_glsl = "#version 100\n"
"attribute vec4 aPosition;\n"
"attribute vec2 aTexCoord;\n"
"varying vec2 vTexCoord;\n"
"void main() {\n"
"  vTexCoord = aTexCoord;\n"
"  gl_Position = aPosition;\n"
"}";

// Fragment shader source (GLSL ES 1.0)
static const char *g_fragment_shader_glsl = "#version 100\n"
"precision mediump float;\n"
"varying vec2 vTexCoord;\n"
"uniform sampler2D uTexture;\n"
"void main() {\n"
"  gl_FragColor = texture2D(uTexture, vTexCoord);\n"
"}";

// Internal state
static GLuint g_Program = 0;
static GLuint g_FontTexture = 0;
static GLuint g_Vao = 0;
static GLuint g_BufferVtx = 0;
static GLuint g_BufferIdx = 0;
static GLint g_AttrPos = -1;
static GLint g_AttrTex = -1;
static GLint g_UniformTex = -1;

bool ImGui_ImplOpenGLES2_Init() {
    // Build and compile shader program
    GLuint vertex_shader = glCreateShader(GL_VERTEX_SHADER);
    glShaderSource(vertex_shader, 1, &g_vertex_shader_glsl, NULL);
    glCompileShader(vertex_shader);

    GLuint fragment_shader = glCreateShader(GL_FRAGMENT_SHADER);
    glShaderSource(fragment_shader, 1, &g_fragment_shader_glsl, NULL);
    glCompileShader(fragment_shader);

    g_Program = glCreateProgram();
    glAttachShader(g_Program, vertex_shader);
    glAttachShader(g_Program, fragment_shader);
    glLinkProgram(g_Program);

    g_AttrPos = glGetAttribLocation(g_Program, "aPosition");
    g_AttrTex = glGetAttribLocation(g_Program, "aTexCoord");
    g_UniformTex = glGetUniformLocation(g_Program, "uTexture");

    glGenVertexArraysOES(1, &g_Vao);
    glBindVertexArrayOES(g_Vao);

    glGenBuffers(1, &g_BufferVtx);
    glGenBuffers(1, &g_BufferIdx);

    glBindBuffer(GL_ARRAY_BUFFER, g_BufferVtx);
    glEnableVertexAttribArray(g_AttrPos);
    glVertexAttribPointer(g_AttrPos, 2, GL_FLOAT, GL_FALSE, 0, NULL);

    glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, g_BufferIdx);

    // Create font texture
    glGenTextures(1, &g_FontTexture);
    glBindTexture(GL_TEXTURE_2D, g_FontTexture);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, 256, 256, 0, GL_RGBA, GL_UNSIGNED_BYTE, NULL);

    glUseProgram(g_Program);
    glUniform1i(g_UniformTex, 0);

    // Disable depth test, enable blending
    glDisable(GL_DEPTH_TEST);
    glEnable(GL_BLEND);
    glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
    glDisable(GL_CULL_FACE);

    return true;
}

void ImGui_ImplOpenGLES2_Shutdown() {
    if (g_Program) {
        glDeleteProgram(g_Program);
        g_Program = 0;
    }
    if (g_Vao) {
        glDeleteVertexArrayOES(g_Vao);
        g_Vao = 0;
    }
    if (g_BufferVtx) {
        glDeleteBuffers(1, &g_BufferVtx);
        g_BufferVtx = 0;
    }
    if (g_BufferIdx) {
        glDeleteBuffers(1, &g_BufferIdx);
        g_BufferIdx = 0;
    }
    if (g_FontTexture) {
        glDeleteTextures(1, &g_FontTexture);
        g_FontTexture = 0;
    }
}

void ImGui_ImplOpenGLES2_NewFrame() {
    // Reset ImGui state for new frame
    ImGuiIO& io = ImGui::GetIO();
    // Display size will be set by the caller or ImGui_ImplIOS_NewFrame
    (void)io;
}

void ImGui_ImplOpenGLES2_RenderDrawLists(ImDrawData* draw_data) {
    if (!g_Program || !draw_data || draw_data->TotalVtxCount == 0) return;

    // Set up render state
    glUseProgram(g_Program);
    glBindVertexArrayOES(g_Vao);

    // Upload vertex and index buffers
    glBindBuffer(GL_ARRAY_BUFFER, g_BufferVtx);
    glBufferData(GL_ARRAY_BUFFER, (GLsizeiptr)(draw_data->TotalVtxCount * sizeof(ImVec2)), NULL, GL_STREAM_DRAW);

    glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, g_BufferIdx);
    glBufferData(GL_ELEMENT_ARRAY_BUFFER, (GLsizeiptr)(draw_data->TotalIdxCount * sizeof(ImDrawIdx)), NULL, GL_STREAM_DRAW);

    // Upload vertex data
    ImVec2* vtx_dst = (ImVec2*)glMapBuffer(GL_ARRAY_BUFFER, GL_WRITE_ONLY, NULL);
    if (vtx_dst) {
        memcpy(vtx_dst, draw_data->VtxBuffer.Data, (SIZE_T)(draw_data->TotalVtxCount * sizeof(ImVec2)));
        glUnmapBuffer(GL_ARRAY_BUFFER);
    }

    // Upload index data
    ImDrawIdx* idx_dst = (ImDrawIdx*)glMapBuffer(GL_ELEMENT_ARRAY_BUFFER, GL_WRITE_ONLY, NULL);
    if (idx_dst) {
        memcpy(idx_dst, draw_data->IdxBuffer.Data, (SIZE_T)(draw_data->TotalIdxCount * sizeof(ImDrawIdx)));
        glUnmapBuffer(GL_ELEMENT_ARRAY_BUFFER);
    }

    // Set up texture
    glActiveTexture(GL_TEXTURE0);
    glBindTexture(GL_TEXTURE_2D, g_FontTexture);
    glUniform1i(g_UniformTex, 0);

    // Render commands
    int vtx_offset = 0;
    int idx_offset = 0;
    for (int n = 0; n < draw_data->CmdListsCount; n++) {
        const ImDrawList* cmd_list = draw_data->CmdLists[n];
        const ImDrawCmd* pcmd_end = cmd_list->CmdBuffer.end();
        for (const ImDrawCmd* pcmd = cmd_list->CmdBuffer.begin(); pcmd < pcmd_end; pcmd++) {
            if (pcmd->UserCallback) {
                pcmd->UserCallback(cmd_list, pcmd);
            } else {
                glScissor(
                    (GLint)pcmd->ClipRect.x,
                    (GLint)(draw_data->DisplaySize.y - pcmd->ClipRect.y),
                    (GLint)(pcmd->ClipRect.z - pcmd->ClipRect.x),
                    (GLint)(pcmd->ClipRect.w - pcmd->ClipRect.y)
                );
                glDrawElements(GL_TRIANGLES, (GLsizei)pcmd->ElemCount, GL_UNSIGNED_SHORT, (const GLvoid *)(idx_offset + (const GLvoid*)pcmd->ElemStart));
            }
            idx_offset += pcmd->ElemCount;
        }
    }

    glBindVertexArrayOES(0);
    glUseProgram(0);
}
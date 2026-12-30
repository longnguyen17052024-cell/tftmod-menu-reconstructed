// weave-style menu for iOS (ported from Ch1nChun/ImGuiMenu-s "weave free" DirectX9)
// DX9/blur/textures removed; GLES2 backend + gradient-free fills used instead.

#ifndef IMGUI_DEFINE_MATH_OPERATORS
#define IMGUI_DEFINE_MATH_OPERATORS
#endif
#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import "imgui.h"
#import "imgui_internal.h"
#import "ui/ui.hpp"
#import "ui/fonts.hpp"
#import "../alune/alune_ios_backend.hpp"
#include <cstdio>

#define font( n ) ImGui::GetIO( ).Fonts->Fonts[ n ]

static ImFontConfig g_fontcfg;
static ImGuiIO& io( ) { return ImGui::GetIO( ); }

namespace weave_menu {

static bool s_initialized = false;
static ImRect s_window_rect;
static bool s_menu_visible = false;

void initialize( ) {
    ImGui::StyleColorsDark( );
    auto& style = ImGui::GetStyle( );
    style.WindowRounding = 12.f;
    style.ChildRounding  = 12.f;
    style.FrameRounding  = 6.f;
    style.ScrollbarSize  = 3.f;
    style.ScrollbarRounding = 3.f;
    style.GrabRounding   = 6.f;
    style.WindowBorderSize = 0.f;
    style.ChildBorderSize  = 0.f;
    style.WindowPadding    = { 0, 0 };
    style.FramePadding     = { 8, 5 };
    style.ItemSpacing      = { 10, 10 };
    style.ButtonTextAlign  = { 0.5f, 0.5f };

    auto& colors = style.Colors;
    colors[ImGuiCol_WindowBg]     = ImVec4( 0.07f, 0.07f, 0.10f, 0.97f );
    colors[ImGuiCol_ChildBg]      = ImVec4( 0.10f, 0.10f, 0.15f, 1.00f );
    colors[ImGuiCol_Header]       = ImVec4( 0.14f, 0.14f, 0.20f, 1.00f );
    colors[ImGuiCol_Text]         = ImVec4( 0.95f, 0.95f, 0.95f, 1.00f );
    colors[ImGuiCol_TextDisabled] = ImVec4( 0.50f, 0.50f, 0.55f, 1.00f );
    colors[ImGuiCol_Border]       = ImVec4( 0.16f, 0.16f, 0.22f, 1.00f );
    colors[ImGuiCol_BorderShadow] = ImVec4( 0.16f, 0.16f, 0.22f, 1.00f );
    colors[ImGuiCol_FrameBg]      = ImVec4( 0.13f, 0.13f, 0.19f, 1.00f );
    colors[ImGuiCol_Scheme]       = ImColor( 215, 96, 20 );

    auto config = ImFontConfig( );
    config.FontDataOwnedByAtlas = false;

    static const ImWchar icon_ranges[] = { ICON_MIN_FA, ICON_MAX_FA, 0 };
    auto icons_config = ImFontConfig( );
    icons_config.MergeMode = true;
    icons_config.PixelSnapH = true;
    icons_config.FontDataOwnedByAtlas = false;

    io( ).Fonts->AddFontFromMemoryTTF( font_medium_bin, sizeof( font_medium_bin ), 14, &config );
    io( ).Fonts->AddFontFromMemoryTTF( font_awesome_bin, sizeof( font_awesome_bin ), 13, &icons_config, icon_ranges );
    io( ).Fonts->AddFontFromMemoryTTF( font_bold_bin, sizeof( font_bold_bin ), 14, &config );
    io( ).Fonts->AddFontFromMemoryTTF( font_medium_bin, sizeof( font_medium_bin ), 17, &config );
    io( ).Fonts->AddFontFromMemoryTTF( font_bold_bin, sizeof( font_bold_bin ), 17, &config );

    s_initialized = true;
}


// ---- TFTMod pages (wired to NSUserDefaults, same keys as before) ----
static bool g_assistItems = true, g_assistSell = true, g_assistBoard = true, g_assistLoot = true;
static int  g_floor = 3, g_level = 3;
static char g_search[64] = "";

static void load_settings( ) {
    NSUserDefaults* ud = NSUserDefaults.standardUserDefaults;
    g_assistItems  = [ud boolForKey:@"tftmod.assistItems"];
    g_assistSell   = [ud boolForKey:@"tftmod.assistSell"];
    g_assistBoard  = [ud boolForKey:@"tftmod.assistBoard"];
    g_assistLoot   = [ud boolForKey:@"tftmod.assistLoot"];
}

static void save_bool( NSString* key, bool v ) {
    [NSUserDefaults.standardUserDefaults setBool:v forKey:key];
    [NSUserDefaults.standardUserDefaults synchronize];
}

// Explicit move handle for a 42px top-bar section; moves the root "weave"
// window (child SetWindowPos would move only the child).
static void top_bar_drag( const char* id ) {
    ImGui::SetCursorPos( { 0, 0 } );
    ImGui::InvisibleButton( id, { ImGui::GetWindowWidth( ), 42 } );
    if ( ImGui::IsItemActive( ) ) {
        ImGuiWindow* root = ImGui::FindWindowByName( "weave" );
        if ( root ) {
            ImVec2 d = io( ).MouseDelta;
            ImGui::SetWindowPos( "weave", { root->Pos.x + d.x, root->Pos.y + d.y } );
        }
    }
    ImGui::SetCursorPos( { 0, 0 } );
}

// Drag on the left sidebar (Assist / Manual) moves the whole "weave" window.
// A short tap still hits the tab buttons; only a >= 10pt drag claims the move.
static void sidebar_drag( ImGuiWindow* nav ) {
    if ( !nav ) return;
    ImGuiContext& g = *GImGui;
    ImGuiIO& gio = ImGui::GetIO( );
    ImGuiWindow* cur = ImGui::GetCurrentWindow( );
    const ImGuiID drag_id = cur->GetID( "##weave_sidebar_drag" );

    if ( g.ActiveId == drag_id ) {
        if ( !gio.MouseDown[0] ) {
            ImGui::ClearActiveID( );
            return;
        }
        ImGuiWindow* root = ImGui::FindWindowByName( "weave" );
        if ( root ) {
            ImGui::SetWindowPos( "weave", { root->Pos.x + gio.MouseDelta.x,
                                            root->Pos.y + gio.MouseDelta.y } );
        }
        ImGui::KeepAliveID( drag_id );
        return;
    }

    if ( !gio.MouseDown[0] || gio.MouseDownDuration[0] <= 0.f ) return;
    const ImRect nav_rect( nav->Pos, nav->Pos + nav->Size );
    if ( !nav_rect.Contains( gio.MouseClickedPos[0] ) ) return;
    const ImVec2 pd = gio.MousePos - gio.MouseClickedPos[0];
    if ( ImLengthSqr( pd ) < 100.f ) return; // 10pt drag threshold
    ImGui::SetActiveID( drag_id, cur );
    ImGui::SetKeyOwner( ImGuiKey_MouseLeft, drag_id );
    ImGuiWindow* root = ImGui::FindWindowByName( "weave" );
    if ( root ) {
        ImGui::SetWindowPos( "weave", { root->Pos.x + pd.x, root->Pos.y + pd.y } );
    }
    ImGui::KeepAliveID( drag_id );
}

// ---- render( ) : the weave window ----
void render( ) {
    if ( !s_initialized ) return;
    ui::begin_scroll_boxes( );

    // scale for iPhone: shrink the 670x478 window to fit
    ImVec2 ds = io( ).DisplaySize;
    float w = 670.f, h = 478.f;
    if ( ds.x > 0 && ds.x < w + 20 ) { float k = ( ds.x - 20 ) / w; w *= k; h *= k; }
    if ( ds.y > 0 && ds.y < h + 20 ) { float k = ( ds.y - 20 ) / h; w *= k; h *= k; }

    ImGui::SetNextWindowSize( ImVec2(w, h), ImGuiCond_FirstUseEver );
    ImGui::SetNextWindowPos( { ( ds.x - w ) / 2, ( ds.y - h ) / 2 }, ImGuiCond_FirstUseEver );
    // NoMove disables ImGui's implicit drag-anywhere-to-move; the menu is moved
    // only by the explicit top-bar handles below, so drags inside boxes scroll.
    ImGui::Begin( "weave", 0, ImGuiWindowFlags_NoDecoration | ImGuiWindowFlags_NoBackground | ImGuiWindowFlags_NoMove );
    s_window_rect = ImRect( ImGui::GetWindowPos( ), ImGui::GetWindowPos( ) + ImGui::GetWindowSize( ) );
    {
        // ---- nav sidebar ----
        ImGui::BeginChild( "nav", { 176, ImGui::GetWindowHeight( ) }, 0, ImGuiWindowFlags_NoBackground | ImGuiWindowFlags_NoScrollbar );
        ImGuiWindow* nav_window = ImGui::GetCurrentWindow( );
        {
            ImGui::BeginChild( "brand", { ImGui::GetWindowWidth( ), 42 }, 0, ImGuiWindowFlags_NoBackground );
            {
                ImGui::GetWindowDrawList( )->AddRectFilled( ImGui::GetWindowPos( ), { ImGui::GetWindowPos( ).x + ImGui::GetWindowWidth( ), ImGui::GetWindowPos( ).y + ImGui::GetWindowHeight( ) - 2 }, ImGui::GetColorU32( ImGuiCol_ChildBg ), GImGui->Style.WindowRounding, ImDrawFlags_RoundCornersTop );
                ImGui::GetWindowDrawList( )->AddRectFilled( { ImGui::GetWindowPos( ).x, ImGui::GetWindowPos( ).y + ImGui::GetWindowHeight( ) - 2 }, { ImGui::GetWindowPos( ).x + ImGui::GetWindowWidth( ), ImGui::GetWindowPos( ).y + ImGui::GetWindowHeight( ) }, ImGui::GetColorU32( ImGuiCol_Scheme ) );
                // logo text instead of image
                const char* logo = "TFT MOD";
                ImVec2 ts = ImGui::CalcTextSize( logo, 0, 1 );
                ImGui::GetWindowDrawList( )->AddText( font( 3 ), font( 3 )->FontSize, { ImGui::GetWindowPos( ).x + ( ImGui::GetWindowWidth( ) - ts.x ) / 2, ImGui::GetWindowPos( ).y + ( ImGui::GetWindowHeight( ) - ts.y ) / 2 - 2 }, ImGui::GetColorU32( ImGuiCol_Text ), logo );
                // Left half of the top bar: move handle only here.
                top_bar_drag( "##weave_drag_brand" );
            }
            ImGui::EndChild( );

            ImGui::SetCursorPosY( 42 );
            ImGui::BeginChild( "tabs", { ImGui::GetWindowWidth( ), ImGui::GetWindowHeight( ) - 42 }, 0, ImGuiWindowFlags_NoBackground );
            {
                ImGui::GetWindowDrawList( )->AddRectFilled( ImGui::GetWindowPos( ), ImGui::GetWindowPos( ) + ImGui::GetWindowSize( ), ImGui::GetColorU32( ImGuiCol_WindowBg, 0.875f ), GImGui->Style.WindowRounding, ImDrawFlags_RoundCornersBottom );
                ImGui::PushStyleVar( ImGuiStyleVar_ItemSpacing, { 1, 1 } );
                sidebar_drag( nav_window );
                ImGui::BeginGroup( );
                for ( int i = 0; i < (int)ui::tabs.size( ); ++i ) ui::tab( i );
                ImGui::EndGroup( );
                ImGui::PopStyleVar( );
            }
            ImGui::EndChild( );

            ImGui::SetCursorPos( { 0, ImGui::GetWindowHeight( ) - 42 } );
            ImGui::BeginChild( "profile", { ImGui::GetWindowWidth( ), 42 }, 0, ImGuiWindowFlags_NoBackground );
            {
                ImGui::GetWindowDrawList( )->AddRectFilled( { ImGui::GetWindowPos( ).x, ImGui::GetWindowPos( ).y + 1 }, ImGui::GetWindowPos( ) + ImGui::GetWindowSize( ), ImGui::GetColorU32( ImGuiCol_Header ), GImGui->Style.WindowRounding, ImDrawFlags_RoundCornersBottom );
                ImGui::GetWindowDrawList( )->AddLine( ImGui::GetWindowPos( ), { ImGui::GetWindowPos( ).x + ImGui::GetWindowWidth( ), ImGui::GetWindowPos( ).y }, ImGui::GetColorU32( ImGuiCol_BorderShadow ) );
                const char* user = "tftmod";
                ImVec2 us = ImGui::CalcTextSize( user, 0, 1 );
                ImGui::GetWindowDrawList( )->AddText( font( 2 ), font( 2 )->FontSize, { ImGui::GetWindowPos( ).x + 15, ImGui::GetWindowPos( ).y + ImGui::GetWindowHeight( ) / 2 - us.y / 2 }, ImGui::GetColorU32( ImGuiCol_Text ), user );
            }
            ImGui::EndChild( );
        }
        ImGui::EndChild( );

        // ---- main area ----
        ImGui::SetCursorPos( { 185, 0 } );
        ImGui::BeginChild( "main", ImGui::GetContentRegionAvail( ), 0, ImGuiWindowFlags_NoBackground );
        {
            ImGui::BeginChild( "main header", { ImGui::GetWindowWidth( ), 42 }, 0, ImGuiWindowFlags_NoBackground );
            {
                // Right half of the top bar: move handle only here.
                top_bar_drag( "##weave_drag_main" );
                ImGui::GetWindowDrawList( )->AddRectFilled( ImGui::GetWindowPos( ), { ImGui::GetWindowPos( ).x + ImGui::GetWindowWidth( ), ImGui::GetWindowPos( ).y + ImGui::GetWindowHeight( ) - 2 }, ImGui::GetColorU32( ImGuiCol_ChildBg ), GImGui->Style.WindowRounding, ImDrawFlags_RoundCornersTop );
                ImGui::GetWindowDrawList( )->AddRectFilled( { ImGui::GetWindowPos( ).x, ImGui::GetWindowPos( ).y + ImGui::GetWindowHeight( ) - 2 }, { ImGui::GetWindowPos( ).x + ImGui::GetWindowWidth( ), ImGui::GetWindowPos( ).y + ImGui::GetWindowHeight( ) }, ImGui::GetColorU32( ImGuiCol_Scheme ) );
                auto& t = ui::tabs[ui::cur_tab];
                ImGui::GetWindowDrawList( )->AddText( { ImGui::GetWindowPos( ).x + 15, ImGui::GetWindowPos( ).y + ImGui::GetWindowHeight( ) / 2 - ImGui::CalcTextSize( t.m_icon, 0, 1 ).y / 2 }, ImGui::GetColorU32( ImGuiCol_Text, ui::anim ), t.m_icon, ImGui::FindRenderedTextEnd( t.m_icon ) );
                ImGui::GetWindowDrawList( )->AddText( font( 3 ), font( 3 )->FontSize, { ImGui::GetWindowPos( ).x + 40, ImGui::GetWindowPos( ).y + ImGui::GetWindowHeight( ) / 2 - ImGui::CalcTextSize( t.m_name, 0, 1 ).y / 2 }, ImGui::GetColorU32( ImGuiCol_Text ), t.m_name, ImGui::FindRenderedTextEnd( t.m_name ) );
            }
            ImGui::EndChild( );

            ImGui::GetWindowDrawList( )->AddRectFilled( { ImGui::GetWindowPos( ).x, ImGui::GetWindowPos( ).y + 42 }, ImGui::GetWindowPos( ) + ImGui::GetWindowSize( ), ImGui::GetColorU32( ImGuiCol_WindowBg ), GImGui->Style.WindowRounding, ImDrawFlags_RoundCornersBottom );

            ImGui::PushStyleVar( ImGuiStyleVar_ItemSpacing, { 10, 10 } );
            ImGui::PushStyleVar( ImGuiStyleVar_WindowPadding, { 15, 15 } );
            ImGui::PushStyleVar( ImGuiStyleVar_Alpha, ui::anim * ui::content_anim );
            ImGui::SetCursorPosY( 42 );
            ImGui::BeginChild( "content", ImGui::GetContentRegionAvail( ), 0, ImGuiWindowFlags_NoBackground | ImGuiWindowFlags_AlwaysUseWindowPadding );
            {
                ui::record_scroll_box( ImGui::GetCurrentWindow( )->OuterRectClipped, true );
                ui::render_page( );
            }
            ImGui::EndChild( );
            ImGui::PopStyleVar( 3 );
        }
        ImGui::EndChild( );
    }
    // Top-bar drag may have repositioned the root window during child rendering.
    if ( ImGuiWindow* root = ImGui::FindWindowByName( "weave" ) ) {
        s_window_rect = ImRect( root->Pos, root->Pos + root->Size );
    }
    ImGui::End( );

    // DEBUG scroll overlay
    {
        const char* dbg = ui::scroll_debug_text( );
        ImDrawList* dl = ImGui::GetForegroundDrawList( );
        ImVec2 p( 6.f, ImMax( 0.f, ds.y - 20.f ) );
        ImVec2 ts = ImGui::CalcTextSize( dbg );
        dl->AddRectFilled( { p.x - 3.f, p.y - 2.f }, { p.x + ts.x + 3.f, p.y + ts.y + 2.f }, IM_COL32( 0, 0, 0, 200 ) );
        dl->AddText( p, IM_COL32( 255, 220, 80, 255 ), dbg );
    }

    ui::handle_anims( );
}

bool touch_scroll_begin( float x, float y ) { return ui::touch_scroll_begin( x, y ); }
bool touch_scroll_move( float x, float y ) { return ui::touch_scroll_move( x, y ); }
bool touch_scroll_end( ) { return ui::touch_scroll_end( ); }

void set_visible( bool v ) { s_menu_visible = v; }

void select_tab( int idx ) {
    if ( idx < 0 || idx >= (int)ui::tabs.size( ) ) return;
    ui::cur_tab = idx;
    ui::next_tab = idx;
    ui::anim = 1.f;
    ui::anim_dst = 1.f;
    ui::content_anim = 1.f;
    ui::content_anim_dst = 1.f;
}

bool is_point_in_window( float x, float y ) {
    return s_menu_visible && s_window_rect.Contains( ImVec2( x, y ) );
}

static void draw_assist_settings() {
    if (ImGui::Checkbox("Assist items", &g_assistItems)) save_bool(@"tftmod.assistItems", g_assistItems);
    if (ImGui::Checkbox("Assist sell",  &g_assistSell))  save_bool(@"tftmod.assistSell",  g_assistSell);
    if (ImGui::Checkbox("Assist board", &g_assistBoard)) save_bool(@"tftmod.assistBoard", g_assistBoard);
    if (ImGui::Checkbox("Assist loot",  &g_assistLoot))  save_bool(@"tftmod.assistLoot",  g_assistLoot);
}

// ---- Alune Auto (native iOS in-process port) ----
static char g_alune_traits[160] = "";
static bool g_alune_traits_loaded = false;
static std::string g_alune_probe = "UE5 bridge: not probed";

static void draw_alune_auto() {
    auto& eng = alune::auto_engine();
    auto cfg = eng.config();
    bool changed = false;

    if (!g_alune_traits_loaded) {
        std::string joined;
        for (size_t i = 0; i < cfg.traits.size(); ++i) {
            if (i) joined += ",";
            joined += cfg.traits[i];
        }
        snprintf(g_alune_traits, sizeof(g_alune_traits), "%s", joined.c_str());
        g_alune_traits_loaded = true;
    }

    if (ImGui::Checkbox("Auto (in-process)", &cfg.enabled)) changed = true;
    ImGui::SameLine();
    if (ImGui::Checkbox("Pause", &cfg.paused)) changed = true;

    int xp = cfg.buy_xp_chance;
    if (ImGui::SliderInt("Buy XP %", &xp, 0, 100)) { cfg.buy_xp_chance = xp; changed = true; }
    int qto = cfg.queue_timeout;
    if (ImGui::SliderInt("Queue timeout (s)", &qto, 30, 300)) { cfg.queue_timeout = qto; changed = true; }
    if (ImGui::Checkbox("Surrender early (3-2)", &cfg.surrender_early)) changed = true;
    if (ImGui::InputText("Traits", g_alune_traits, sizeof(g_alune_traits))) {
        cfg.traits.clear();
        std::string s(g_alune_traits);
        size_t p = 0;
        while (p < s.size()) {
            size_t e = s.find(',', p);
            std::string t = s.substr(p, e == std::string::npos ? e : e - p);
            while (!t.empty() && (t.front() == ' ' || t.front() == '\t')) t.erase(t.begin());
            while (!t.empty() && (t.back() == ' ' || t.back() == '\t')) t.pop_back();
            if (!t.empty()) cfg.traits.push_back(t);
            if (e == std::string::npos) break;
            p = e + 1;
        }
        changed = true;
    }
    if (changed) {
        eng.set_config(cfg);
        alune::save_config(cfg);
    }
    ImGui::Separator();
    ImGui::TextDisabled("UE5 hook probe (rebuilt from tftmod.dylib)");
    if (ImGui::Button("UE5 Probe", { ImGui::CalcItemWidth(), 28 })) {
        [[AluneIOSBridge shared] reprobe];
        g_alune_probe = [[[AluneIOSBridge shared] probeSummary] UTF8String] ?: "probe failed";
        NSLog(@"[alune] %s", g_alune_probe.c_str());
    }
    ImGui::TextWrapped("%s", g_alune_probe.c_str());
}

void register_pages( ) {
    load_settings( );

    // Assist tab
    ui::add_page( 0, [ ]( ) {
        ImGui::BeginGroup( ); {
            ui::begin_child( "Assist", { ( ImGui::GetWindowWidth( ) - GImGui->Style.WindowPadding.x * 2 ) / 2 - GImGui->Style.ItemSpacing.x / 2, ImGui::GetWindowHeight( ) - GImGui->Style.WindowPadding.y * 2 } ); {
                ImGui::TextDisabled("Assist mode");
                ImGui::Spacing();
                draw_assist_settings();
            }
            ui::end_child( );
        }
        ImGui::EndGroup( );
        ImGui::SameLine( );
        ImGui::BeginGroup( ); {
            ui::begin_child( "Alune Auto", { ( ImGui::GetWindowWidth( ) - GImGui->Style.WindowPadding.x * 2 ) / 2 - GImGui->Style.ItemSpacing.x / 2, ImGui::GetWindowHeight( ) - GImGui->Style.WindowPadding.y * 2 } ); {
                draw_alune_auto();
            }
            ui::end_child( );
        }
        ImGui::EndGroup( );
    } );

    // Manual tab (Assist settings moved here too)
    ui::add_page( 1, [ ]( ) {
        ImGui::BeginGroup( ); {
            ui::begin_child( "Manual", { ( ImGui::GetWindowWidth( ) - GImGui->Style.WindowPadding.x * 2 ) / 2 - GImGui->Style.ItemSpacing.x / 2, ImGui::GetWindowHeight( ) - GImGui->Style.WindowPadding.y * 2 } ); {
                ImGui::InputText( "Search", g_search, sizeof( g_search ) );
                if (ImGui::Button( "Pick", { ImGui::CalcItemWidth( ), 32 } )) { /* hook/manual action */ }
                if (ImGui::Button( "Hunt", { ImGui::CalcItemWidth( ), 32 } )) { /* hook/manual action */ }
                if (ImGui::Button( "Sell junk", { ImGui::CalcItemWidth( ), 32 } )) { /* hook/manual action */ }
                if (ImGui::Button( "Stop", { ImGui::CalcItemWidth( ), 32 } )) { /* hook/manual action */ }
            }
            ui::end_child( );
        }
        ImGui::EndGroup( );
        ImGui::SameLine( );
        ImGui::BeginGroup( ); {
            ui::begin_child( "Assist Settings", { ( ImGui::GetWindowWidth( ) - GImGui->Style.WindowPadding.x * 2 ) / 2 - GImGui->Style.ItemSpacing.x / 2, ImGui::GetWindowHeight( ) - GImGui->Style.WindowPadding.y * 2 } ); {
                ImGui::TextDisabled("Moved from Settings");
                ImGui::Spacing();
                draw_assist_settings();
            }
            ui::end_child( );
        }
        ImGui::EndGroup( );
    } );
}

} // namespace weave_menu

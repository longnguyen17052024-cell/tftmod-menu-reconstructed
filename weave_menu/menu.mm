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
#import "../alune/manual_bridge.hpp"
#import "../alune/mod_features.hpp"
#import "../alune/cosmetics.hpp"
#import "../alune/brain.hpp"
#include <cstdio>
#include <cctype>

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
static bool g_autoFlex = false, g_unlockPlan = false, g_floatHint = true;
static int  g_floor = 3, g_style = 0, g_level = 3, g_max_level = 10;
static int  g_min_gold = 0, g_max_games = 0, g_max_hours = 0;
static bool g_hide_capture = false, g_keep_awake = false;
static char g_search[64] = "";
static char g_comp_name[80] = "";
static char g_auto_targets[128] = "";
static char g_manual_goals[160] = "";
static char g_work[96] = "";
static int  g_goal_idx = 0;

static void sync_alune_limits( ) {
    auto& eng = alune::auto_engine( );
    auto cfg = eng.config( );
    cfg.min_gold = g_min_gold;
    cfg.max_games = g_max_games;
    cfg.max_hours = (double)g_max_hours;
    eng.set_config( cfg );
    alune::save_config( cfg );
}

static void load_settings( ) {
    NSUserDefaults* ud = NSUserDefaults.standardUserDefaults;
    g_assistItems  = [ud boolForKey:@"tftmod.assistItems"];
    g_assistSell   = [ud boolForKey:@"tftmod.assistSell"];
    g_assistBoard  = [ud boolForKey:@"tftmod.assistBoard"];
    g_assistLoot   = [ud boolForKey:@"tftmod.assistLoot"];
    g_autoFlex     = [ud boolForKey:@"tftmod.autoFlexEnabled"];
    g_unlockPlan   = [ud boolForKey:@"tftmod.unlockPlanEnabled"];
    g_floatHint    = [ud boolForKey:@"tftmod.floatHintEnabled"];
    g_hide_capture = [ud boolForKey:@"tftmod.v3.hideCapture"];
    g_keep_awake   = [ud boolForKey:@"tftmod.v3.keepAwake"];
    g_max_level    = (int)[ud integerForKey:@"tftmod.v3.maxLevel"];
    if ( g_max_level < 5 || g_max_level > 12 ) g_max_level = 10;
    g_min_gold     = (int)[ud integerForKey:@"tftmod.v3.minGold"];
    g_max_games    = (int)[ud integerForKey:@"tftmod.v3.maxGames"];
    g_max_hours    = (int)[ud integerForKey:@"tftmod.v3.maxHours"];
    NSString* comp = [ud stringForKey:@"tftmod.v3.comp"];
    snprintf( g_comp_name, sizeof( g_comp_name ), "%s", comp.UTF8String ?: "" );
    NSString* custom = [ud stringForKey:@"tftmod.customComp"];
    if ( !custom.length ) custom = comp;
    snprintf( g_comp_name, sizeof( g_comp_name ), "%s", custom.UTF8String ?: "" );
    NSString* targets = [ud stringForKey:@"tftmod.auto.targets"];
    snprintf( g_auto_targets, sizeof( g_auto_targets ), "%s", targets.UTF8String ?: "" );
    NSString* goals = [ud stringForKey:@"tftmod.manualGoals"];
    snprintf( g_manual_goals, sizeof( g_manual_goals ), "%s", goals.UTF8String ?: "" );
    NSString* work = [ud stringForKey:@"tftmod.work"];
    snprintf( g_work, sizeof( g_work ), "%s", work.UTF8String ?: "" );
    g_floor = [ud integerForKey:@"tftmod.manualFloor2"];
    g_style = [ud integerForKey:@"tftmod.manualStarUp"];
    g_level = [ud integerForKey:@"tftmod.manualLevel"];
    if ( g_floor < 0 || g_floor > 5 ) g_floor = 3;
    if ( g_style < 0 || g_style > 1 ) g_style = 0;
    if ( g_level < 0 || g_level > 6 ) g_level = 3;
    alune::ModFeatures::shared( );
    sync_alune_limits( );
}

static void save_bool( NSString* key, bool v ) {
    [NSUserDefaults.standardUserDefaults setBool:v forKey:key];
    // autosync: UserDefaults syncs on its own cadence; per-change synchronize caused main-thread disk I/O hitches
}
static void save_string( NSString* key, const char* v ) {
    [NSUserDefaults.standardUserDefaults setObject:[NSString stringWithUTF8String:v ?: ""] forKey:key];
    // autosync: UserDefaults syncs on its own cadence; per-change synchronize caused main-thread disk I/O hitches
}
static void save_int( NSString* key, int v ) {
    [NSUserDefaults.standardUserDefaults setInteger:v forKey:key];
    // autosync: UserDefaults syncs on its own cadence; per-change synchronize caused main-thread disk I/O hitches
}
static void cmd_button( const char* label, const char* cmd ) {
    if ( ImGui::Button( label, { ImGui::CalcItemWidth( ), 28 } ) )
        alune::ManualBridge::post( cmd );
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
            // AlwaysShowVerticalScrollbar: pinning the scrollbar keeps the
            // content width constant at the scroll extremes. Without it the
            // scrollbar appears/disappears as you reach top/bottom, the
            // wrapped text re-flows, and the whole page re-layouts every
            // frame — the visible "freeze" when bouncing between the ends.
            ImGui::PushStyleVar( ImGuiStyleVar_ScrollbarSize, 6.f );
            ImGui::BeginChild( "content", ImGui::GetContentRegionAvail( ), 0,
                               ImGuiWindowFlags_NoBackground | ImGuiWindowFlags_AlwaysUseWindowPadding |
                               ImGuiWindowFlags_AlwaysVerticalScrollbar );
            {
                ui::record_scroll_box( ImGui::GetCurrentWindow( )->OuterRectClipped, true );
                ui::render_page( );
            }
            ImGui::EndChild( );
            ImGui::PopStyleVar( 4 );
        }
        ImGui::EndChild( );
    }
    // Top-bar drag may have repositioned the root window during child rendering.
    if ( ImGuiWindow* root = ImGui::FindWindowByName( "weave" ) ) {
        s_window_rect = ImRect( root->Pos, root->Pos + root->Size );
    }
    ImGui::End( );

    // DEBUG scroll overlay (release builds: tftmod.v3.debugScroll only)
    static bool s_dbg_scroll_init = false;
    static bool s_dbg_scroll = false;
    if (!s_dbg_scroll_init) {
        s_dbg_scroll = [NSUserDefaults.standardUserDefaults boolForKey:@"tftmod.v3.debugScroll"];
        s_dbg_scroll_init = true;
    }
    if (s_dbg_scroll) {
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

bool animations_settled( ) {
    if ( !s_initialized || !ImGui::GetCurrentContext( ) ) return true;
    // Any delta animation or active/hovered widget means the next frames can
    // still change pixels; require both the tab and content lerps to be done.
    if ( ui::anim != ui::anim_dst || ui::content_anim != ui::content_anim_dst ) return false;
    ImGuiContext& g = *GImGui;
    if ( g.ActiveId != 0 ) return false;
    if ( g.HoveredWindow && g.HoveredWindow == ImGui::FindWindowByName( "weave" ) ) return false;
    return true;
}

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
    if (ImGui::Checkbox("Auto flex", &g_autoFlex)) save_bool(@"tftmod.autoFlexEnabled", g_autoFlex);
    if (ImGui::Checkbox("Unlock plan", &g_unlockPlan)) save_bool(@"tftmod.unlockPlanEnabled", g_unlockPlan);
    if (ImGui::Checkbox("Float hints", &g_floatHint)) save_bool(@"tftmod.floatHintEnabled", g_floatHint);
    if (ImGui::Checkbox("Hide on capture", &g_hide_capture)) {
        save_bool(@"tftmod.v3.hideCapture", g_hide_capture);
        alune::ModFeatures::shared().set_hide_capture(g_hide_capture);
    }
    if (ImGui::Checkbox("Keep awake", &g_keep_awake)) {
        save_bool(@"tftmod.v3.keepAwake", g_keep_awake);
        alune::ModFeatures::shared().set_keep_awake(g_keep_awake);
    }
    if (ImGui::SliderInt("Max level", &g_max_level, 5, 12)) save_int(@"tftmod.v3.maxLevel", g_max_level);
    if (ImGui::SliderInt("Min gold", &g_min_gold, 0, 30)) { save_int(@"tftmod.v3.minGold", g_min_gold); sync_alune_limits(); }
    if (ImGui::SliderInt("Max games", &g_max_games, 0, 50)) { save_int(@"tftmod.v3.maxGames", g_max_games); sync_alune_limits(); }
    if (ImGui::SliderInt("Max hours", &g_max_hours, 0, 24)) { save_int(@"tftmod.v3.maxHours", g_max_hours); sync_alune_limits(); }
}

// MetaTFT comps + Data Dragon + portraits (from TFTModMetaFetch/TFTModDDragon/TFTModPortraits)
static void draw_meta_comps() {
    auto& mf = alune::ModFeatures::shared( );
    ImGui::Separator( );
    ImGui::TextDisabled( "MetaTFT / Data Dragon" );
    if ( ImGui::Button( "Reload Meta", { ImGui::CalcItemWidth( ), 28 } ) ) mf.reload_meta( );
    if ( ImGui::Button( "Cofi Meta (schema=2)", { ImGui::CalcItemWidth( ), 28 } ) ) mf.reload_cofi_meta( );
    if ( ImGui::Button( "Meta Extras", { ImGui::CalcItemWidth( ), 28 } ) ) mf.refresh_meta_extra( );
    if ( ImGui::Button( "Refresh DDragon", { ImGui::CalcItemWidth( ), 28 } ) ) mf.refresh_ddragon( );
    if ( ImGui::Button( "Refresh Portraits", { ImGui::CalcItemWidth( ), 28 } ) ) mf.refresh_portraits( );
    ImGui::TextWrapped( "%s", mf.meta_status( ).c_str( ) );
    ImGui::TextWrapped( "%s", mf.cofi_status( ).c_str( ) );
    ImGui::TextWrapped( "%s", mf.extra_status( ).c_str( ) );
    ImGui::TextWrapped( "%s", mf.ddragon_status( ).c_str( ) );
    ImGui::TextWrapped( "%s", mf.portraits_status( ).c_str( ) );
    ImGui::InputText( "Comp filter", g_search, sizeof( g_search ) );
    // Pre-lowercase the needle once per frame (was: rebuilt + lowercased per
    // comp inside the loop, plus a fresh haystack string per comp per frame).
    char needle[64];
    size_t needle_n = 0;
    while ( g_search[needle_n] && needle_n < sizeof( needle ) - 1 ) {
        needle[needle_n] = (char)tolower( (unsigned char)g_search[needle_n] );
        ++needle_n;
    }
    needle[needle_n] = 0;
    int shown = 0;
    for ( size_t i = 0; i < mf.comps( ).size( ) && shown < 12; ++i ) {
        const auto& c = mf.comps( )[i];
        if ( needle[0] ) {
            char hay[256];
            snprintf( hay, sizeof( hay ), "%s %s %s", c.name.c_str( ), c.traits.c_str( ), c.units.c_str( ) );
            bool hit = false;
            for ( char& ch : hay ) ch = (char)tolower( (unsigned char)ch );
            if ( strstr( hay, needle ) ) hit = true;
            if ( !hit ) continue;
        }
        char line[180];
        snprintf( line, sizeof( line ), "%s | %s", c.name.c_str( ), c.traits.c_str( ) );
        for ( char& ch : line ) if ( ch == '%' ) ch = ' '; // ImGui labels are printf-formatted
        if ( ImGui::Selectable( line, false ) ) {
            snprintf( g_comp_name, sizeof( g_comp_name ), "%s", c.name.c_str( ) );
            save_string( @"tftmod.v3.comp", g_comp_name );
            save_string( @"tftmod.customComp", g_comp_name );
            auto* full = mf.find_comp( c.name );
            if ( full ) {
                if ( !full->items.empty( ) ) {
                    char ib[240];
                    snprintf( ib, sizeof( ib ), "Items: %s", full->items.c_str( ) );
                    mf.append_log( ib );
                }
                if ( !full->augments.empty( ) ) {
                    char ab[240];
                    snprintf( ab, sizeof( ab ), "Augments: %s", full->augments.c_str( ) );
                    mf.append_log( ab );
                }
            }
            if ( !c.traits.empty( ) ) {
                std::string t = c.traits;
                size_t p = 0;
                while ( p < t.size( ) ) {
                    size_t e = t.find( ',', p );
                    std::string one = t.substr( p, e == std::string::npos ? e : e - p );
                    size_t a = one.find_first_not_of( " \t" ), b = one.find_last_not_of( " \t" );
                    if ( a != std::string::npos ) {
                        auto& eng = alune::auto_engine( );
                        auto cfg = eng.config( );
                        cfg.traits.push_back( one.substr( a, b - a + 1 ) );
                        eng.set_config( cfg );
                        alune::save_config( cfg );
                    }
                    if ( e == std::string::npos ) break;
                    p = e + 1;
                }
            }
        }
        ++shown;
    }
    ImGui::InputText( "Custom comp", g_comp_name, sizeof( g_comp_name ) );
    if ( ImGui::Button( "Save Comp", { ImGui::CalcItemWidth( ), 26 } ) ) {
        save_string( @"tftmod.v3.comp", g_comp_name );
        save_string( @"tftmod.customComp", g_comp_name );
        auto& eng = alune::auto_engine( );
        auto cfg = eng.config( );
        cfg.custom_comp = g_comp_name;
        eng.set_config( cfg );
        alune::save_config( cfg );
    }
    if ( ImGui::InputText( "Work tag", g_work, sizeof( g_work ) ) )
        save_string( @"tftmod.work", g_work );
}

// Lightweight one-line comp summary for the Assist tab (full browser on the
// Comp tab). Cheaper than 12 Selectables + 5 wrapped statuses per frame.
static void draw_comp_summary() {
    auto& mf = alune::ModFeatures::shared( );
    const auto& comps = mf.comps( );
    if ( comps.empty( ) ) {
        ImGui::TextDisabled( "Comps: none loaded - open the Comp tab and Reload" );
        return;
    }
    ImGui::Text( "Comps: %d loaded | chosen: %s", (int)comps.size( ),
                 g_comp_name[0] ? g_comp_name : "(none)" );
}

// Command log + diagnostic links (includes ResourceManager.dylib's Telegram feature)
static void draw_tools_log() {
    auto& mf = alune::ModFeatures::shared( );
    ImGui::Separator( );
    ImGui::TextDisabled( "Tools & Log" );
    ImGui::TextWrapped( "Last: %s | %s", mf.last_command( ).c_str( ), alune::ManualBridge::last_result( ).c_str( ) );
    ImGui::TextWrapped( "Thermal: %d | Docs: %s", mf.thermal_state( ), mf.docs_dir( ).c_str( ) );
    if ( ImGui::Button( "Telegram (Ogios)", { ImGui::CalcItemWidth( ), 26 } ) ) mf.open_telegram( );
    if ( ImGui::Button( "MetaTFT", { ImGui::CalcItemWidth( ), 26 } ) ) mf.open_url( "https://metatft.com" );
    if ( ImGui::Button( "Data Dragon", { ImGui::CalcItemWidth( ), 26 } ) )
        mf.open_url( "https://ddragon.leagueoflegends.com" );
    if ( ImGui::Button( "Share Log", { ImGui::CalcItemWidth( ), 26 } ) ) mf.share_log( );
    if ( ImGui::Button( "Copy Log", { ImGui::CalcItemWidth( ), 26 } ) ) mf.copy_log( );
    if ( ImGui::Button( "Diag", { ImGui::CalcItemWidth( ), 26 } ) )
        alune::ManualBridge::post( "diag" );
    if ( mf.has_diag( ) ) ImGui::TextWrapped( "Diag: %s", mf.last_diag( ).c_str( ) );
    if ( ImGui::Button( "Quick Pause", { ImGui::CalcItemWidth( ), 26 } ) )
        alune::ManualBridge::post( "quickPause" );
    if ( ImGui::Button( "Enable All", { ImGui::CalcItemWidth( ), 26 } ) )
        alune::ManualBridge::post( "enableAll" );
    if ( ImGui::Button( "Reset Layout", { ImGui::CalcItemWidth( ), 26 } ) )
        alune::ManualBridge::post( "resetLayout" );
    if ( ImGui::Button( "Reset Defaults", { ImGui::CalcItemWidth( ), 26 } ) ) {
        alune::ManualBridge::post( "resetDefaults" );
        load_settings( );
    }
    if ( ImGui::Button( "Clear Log", { ImGui::CalcItemWidth( ), 26 } ) )
        alune::ManualBridge::last_result( ) = "ready";
    // Perf: the log lives in its own child so a long tail scrolls instead of
    // being word-wrapped + relaid out every frame on the parent.
    ImGui::BeginChild( "##cmdlog", { ImGui::CalcItemWidth( ), 120 }, false,
                       ImGuiWindowFlags_NoBackground );
    ImGui::TextWrapped( "%s", mf.command_log( ).c_str( ) );
    ImGui::EndChild( );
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

// ---- Comp tab (MetaTFT comps browser; replaced the dead UIKit stub) ----
static void draw_comp_page() {
    draw_meta_comps();
}

// ---- Skin tab (tactician / arena / boom swap via the UE5 cosmetics engine) ----
static int g_skin_kind = 0; // 0 tactician, 1 arena, 2 boom
static char g_skin_name[96] = "";
static void draw_skin_page() {
    using alune::Cosmetics;
    using alune::CosmeticKind;
    ImGui::TextDisabled("Linh thú / Sân đấu / Chưởng lực");
    static const char* kinds[] = { "Linh thú", "Sân đấu", "Chưởng lực" };
    ImGui::Combo("Loại", &g_skin_kind, kinds, IM_ARRAYSIZE(kinds));
    CosmeticKind k = (CosmeticKind)g_skin_kind;

    auto& cos = Cosmetics::shared();
    if (ImGui::InputText("Tên skin", g_skin_name, sizeof(g_skin_name))) {
        // live-save as the user types; apply on button
    }
    if (ImGui::Button("Áp dụng ngay", { ImGui::CalcItemWidth( ) / 2 - 4, 26 })) {
        auto res = cos.apply(k, g_skin_name);
        alune::ModFeatures::shared( ).append_log( "[skin] " + res.status );
    }
    ImGui::SameLine( );
    if (ImGui::Button("Về mặc định", { ImGui::CalcItemWidth( ), 26 })) {
        auto res = cos.revert(k);
        alune::ModFeatures::shared( ).append_log( "[skin] " + res.status );
        g_skin_name[0] = 0;
    }
    ImGui::TextWrapped("%s", cos.status(k).c_str());
    ImGui::Separator();
    // One short line instead of the long re-wrapped help text (perf: this
    // help string re-flowed on every frame; the meaning is unchanged).
    ImGui::TextDisabled("Goi skin phai duoc tai trong game truoc. Vi du: ThuyThan_Unbound");
}

// ---- Log tab (command log + diag files) ----
static void draw_log_page() {
    auto& mf = alune::ModFeatures::shared();
    // Perf: the whole log content lives in a scrollable child so the word-wrap
    // layout runs once per content change (ImGui re-wraps only when the
    // window's cursor region changes), not across the whole page every frame.
    ImGui::BeginChild("##logpage", ImGui::GetContentRegionAvail(), false,
                      ImGuiWindowFlags_NoBackground);
    ImGui::TextWrapped("%s", mf.command_log().c_str());
    ImGui::Separator();
    if (mf.has_diag()) ImGui::TextWrapped("Diag: %s", mf.last_diag().c_str());
    static std::string log_txt;
    if (ImGui::Button("Đọc log.txt", { ImGui::CalcItemWidth()/2 - 4, 26 })) log_txt = mf.read_log();
    ImGui::SameLine();
    if (ImGui::Button("Đọc diag.txt", { ImGui::CalcItemWidth(), 26 })) log_txt = mf.read_diag();
    if (!log_txt.empty()) ImGui::TextWrapped("%s", log_txt.c_str());
    ImGui::EndChild();
}

// ---- Brain tab (ported from the updated tftmod.dylib: P1-P4 macro policies,
// Dynamic Roll-Stop, top comps from the embedded Set19 comp DB, position +
// gear + unlock suggestions) ----
static bool g_brain_suggest_on = true;
static bool g_brain_flex = false;
static bool g_brain_unlock = false;
static bool g_brain_chain = false;
static bool g_brain_loaded = false;
static int  g_brain_roll_stop = 30;
static int  g_brain_min_roll = 20;
static int  g_brain_sel_comp = -1;
static std::string g_brain_top_text;

static void draw_brain_page() {
    if (!g_brain_loaded) {
        NSUserDefaults* ud = NSUserDefaults.standardUserDefaults;
        g_brain_suggest_on = [ud boolForKey:@"tftmod.brain.suggest"];
        if (![ud objectForKey:@"tftmod.brain.suggest"]) g_brain_suggest_on = true;
        g_brain_flex   = [ud boolForKey:@"tftmod.autoFlexEnabled"];
        g_brain_unlock = [ud boolForKey:@"tftmod.unlockPlanEnabled"];
        g_brain_chain  = [ud boolForKey:@"tftmod.brain.chainShop"];
        g_brain_roll_stop = (int)[ud integerForKey:@"tftmod.brain.rollStop"];
        if (!g_brain_roll_stop) g_brain_roll_stop = 30;
        g_brain_min_roll  = (int)[ud integerForKey:@"tftmod.brain.minRoll"];
        if (!g_brain_min_roll) g_brain_min_roll = 20;
        g_brain_loaded = true;
        // Load the comp DB: reparse the groups (cheap one-time).
    }
    auto& br = alune::Brain::shared();
    alune::BrainConfig bc = br.config();
    bc.suggest_on = g_brain_suggest_on;
    bc.auto_flex = g_brain_flex;
    bc.unlock_plan = g_brain_unlock;
    bc.chain_shop = g_brain_chain;
    bc.roll_stop_gold = g_brain_roll_stop;
    bc.min_roll_gold = g_brain_min_roll;
    br.set_config(bc);

    ImGui::BeginChild("##brainpage", ImGui::GetContentRegionAvail(), false,
                      ImGuiWindowFlags_NoBackground);
    if (ImGui::Checkbox("Gợi ý (Brain)", &g_brain_suggest_on))
        save_bool(@"tftmod.brain.suggest", g_brain_suggest_on);
    ImGui::SameLine();
    if (ImGui::Checkbox("Best Board (Flex)", &g_brain_flex))
        save_bool(@"tftmod.autoFlexEnabled", g_brain_flex);
    if (ImGui::Checkbox("Nuôi mở khoá PvE", &g_brain_unlock))
        save_bool(@"tftmod.unlockPlanEnabled", g_brain_unlock);
    ImGui::SameLine();
    if (ImGui::Checkbox("Chain-shop", &g_brain_chain))
        save_bool(@"tftmod.brain.chainShop", g_brain_chain);
    ImGui::SliderInt("Phanh roll (vàng)", &g_brain_roll_stop, 10, 60);
    ImGui::SliderInt("Sàn roll giữ (vàng)", &g_brain_min_roll, 0, 40);
    save_int(@"tftmod.brain.rollStop", g_brain_roll_stop);
    save_int(@"tftmod.brain.minRoll", g_brain_min_roll);

    ImGui::Separator();
    // Live suggestion from the cached snapshot
    alune::Snapshot cur = alune::alune_last_snapshot();
    char units_csv[256] = "";
    // Best-effort: trait tags are per shop slot; board units come from comps DB match.
    auto sug = br.suggest(cur.gold, cur.stage, cur.round, cur.health, cur.level,
                          cur.planning, cur.pvp_round, units_csv);
    ImGui::TextDisabled("Gợi ý hiện tại:");
    ImGui::PushStyleColor(ImGuiCol_Text, sug.priority >= 2 ? ImVec4(1.f, .4f, .35f, 1.f) : ImVec4(.95f, .95f, .95f, 1.f));
    ImGui::TextWrapped("%s", sug.text.c_str());
    ImGui::PopStyleColor();
    for (size_t i = 0; i < sug.reasons.size() && i < 4; ++i)
        ImGui::TextWrapped("· %s", sug.reasons[i].c_str());
    if (!sug.action.empty() && ImGui::Button("Thực hiện", { ImGui::CalcItemWidth()/2 - 4, 26 }))
        alune::ManualBridge::post(sug.action.c_str());
    ImGui::SameLine();
    if (ImGui::Button("Tự chấp nhận", { ImGui::CalcItemWidth(), 26 }))
        alune::ManualBridge::post("accept");

    ImGui::Separator();
    ImGui::TextDisabled("Top đội hình MetaTFT (Set19, nhúng):");
    if (ImGui::Button("Tính Top 8", { ImGui::CalcItemWidth()/2 - 4, 26 })) {
        auto ids = br.top_comps("", 8);
        g_brain_top_text.clear();
        for (size_t i = 0; i < ids.size(); ++i) {
            g_brain_top_text += std::to_string(i+1) + ". " + br.comp_line(ids[i]) + "\n";
        }
    }
    ImGui::SameLine();
    if (ImGui::Button("Đổi lõi theo đội", { ImGui::CalcItemWidth(), 26 }))
        alune::ManualBridge::post("unlockPlan");
    if (!g_brain_top_text.empty())
        ImGui::TextWrapped("%s", g_brain_top_text.c_str());
    ImGui::EndChild();
}

void register_pages( ) {
    load_settings( );

    // Assist tab — single column: rows stacked full-width. Perf: the comps
    // browser (12 Selectables + 5 wrapped status lines) lives on the Comp tab
    // only; duplicating it here doubled widget cost on the default tab.
    ui::add_page( 0, [ ]( ) {
        ui::begin_child( "Assist", { 0, ImGui::GetWindowHeight( ) - GImGui->Style.WindowPadding.y * 2 } ); {
            ImGui::TextDisabled("Assist mode");
            ImGui::Spacing();
            draw_assist_settings();
            ImGui::Separator();
            draw_comp_summary();
        }
        ui::end_child( );
        ImGui::Spacing();
        ui::begin_child( "Alune Auto", { 0, ImGui::GetWindowHeight( ) - GImGui->Style.WindowPadding.y * 2 } ); {
            draw_alune_auto();
            draw_tools_log();
        }
        ui::end_child( );
    } );

    // Manual tab (Assist settings moved here too) — single column rows.
    ui::add_page( 1, [ ]( ) {
        ui::begin_child( "Manual", { 0, ImGui::GetWindowHeight( ) - GImGui->Style.WindowPadding.y * 2 } ); {
            ImGui::InputText( "Search", g_search, sizeof( g_search ) );
            static const char* floors[] = { "0", "10", "20", "30", "40", "50" };
            static const char* styles[] = { "C", "+" };
            static const char* levels[] = { "5", "6", "7", "8", "9", "10", "11" };
            ImGui::Combo( "Floor", &g_floor, floors, IM_ARRAYSIZE( floors ) );
            ImGui::Combo( "Style", &g_style, styles, IM_ARRAYSIZE( styles ) );
            ImGui::Combo( "Level", &g_level, levels, IM_ARRAYSIZE( levels ) );
            cmd_button( "Pick", "pick" );
            cmd_button( "Hunt", "hunt" );
            cmd_button( "Sell junk", "sell_junk" );
            cmd_button( "Stop", "stop" );
            cmd_button( "Roll", "roll" );
            cmd_button( "Buy XP", "buy_xp" );
            cmd_button( "LevelUp", "level" );
            cmd_button( "Lock", "lock" );
            cmd_button( "Queue", "queue" );
            cmd_button( "Accept", "accept" );
            cmd_button( "Surrender", "surrender" );
            cmd_button( "Suggest", "suggest" );
            static const char* goal_names[] = { "Star up", "Board", "Consumables",
                                                "PureFlexV4", "Unlock plan", "Tactical",
                                                "Armory", "Loot", "Carousel" };
            static const char* goal_cmds[]  = { "starUp", "board", "consumables",
                                                "pureFlexV4", "unlockPlan", "tactical",
                                                "armory", "loot", "carousel" };
            ImGui::Separator( );
            ImGui::TextDisabled( "Quick actions" );
            if ( ImGui::Button( "Cycle Goal", { ImGui::CalcItemWidth( ), 26 } ) ) {
                g_goal_idx = ( g_goal_idx + 1 ) % IM_ARRAYSIZE( goal_names );
                snprintf( g_manual_goals, sizeof( g_manual_goals ), "%s", goal_names[g_goal_idx] );
                save_string( @"tftmod.manualGoals", g_manual_goals );
                save_int( @"tftmod.manualFloor2", g_floor );
                save_int( @"tftmod.manualStarUp", g_style );
                save_int( @"tftmod.manualLevel", g_level );
                alune::ModFeatures::shared().append_log( std::string( "cycleGoal: " ) + g_manual_goals );
            }
            if ( ImGui::Button( "Save Goals", { ImGui::CalcItemWidth( ), 26 } ) ) {
                save_string( @"tftmod.manualGoals", g_manual_goals );
                save_int( @"tftmod.manualFloor2", g_floor );
                save_int( @"tftmod.manualStarUp", g_style );
                save_int( @"tftmod.manualLevel", g_level );
                alune::ModFeatures::shared().append_log( "saveManualGoals" );
            }
            ImGui::InputText( "Goals", g_manual_goals, sizeof( g_manual_goals ) );
            ImGui::TextWrapped( "Goal: %s", goal_names[g_goal_idx % IM_ARRAYSIZE( goal_names )] );
            cmd_button( goal_cmds[g_goal_idx % IM_ARRAYSIZE( goal_cmds )],
                        goal_cmds[g_goal_idx % IM_ARRAYSIZE( goal_cmds )] );
            ImGui::TextWrapped( "Status: %s", alune::ManualBridge::last_result( ).c_str( ) );
        }
        ui::end_child( );
        ImGui::Spacing();
        ui::begin_child( "Assist Settings", { 0, ImGui::GetWindowHeight( ) - GImGui->Style.WindowPadding.y * 2 } ); {
            ImGui::TextDisabled("Moved from Settings");
            ImGui::Spacing();
            draw_assist_settings();
            ImGui::Separator( );
            if ( ImGui::InputText( "Auto targets", g_auto_targets, sizeof( g_auto_targets ) ) )
                save_string( @"tftmod.auto.targets", g_auto_targets );
            cmd_button( "Auto On", "auto_on" );
            cmd_button( "Auto Off", "auto_off" );
            cmd_button( "Pause / Resume", "pause" );
        }
        ui::end_child( );
    } );

    // Comp tab (index 2)
    ui::add_page( 2, [ ]( ) {
        ui::begin_child( "Comp", { 0, ImGui::GetWindowHeight( ) - GImGui->Style.WindowPadding.y * 2 } ); {
            draw_comp_page();
        }
        ui::end_child( );
    } );

    // Skin tab (index 3)
    ui::add_page( 3, [ ]( ) {
        ui::begin_child( "Skin", { 0, ImGui::GetWindowHeight( ) - GImGui->Style.WindowPadding.y * 2 } ); {
            draw_skin_page();
        }
        ui::end_child( );
    } );

    // Brain tab (index 4) — ported from the updated build's rulebook
    ui::add_page( 4, [ ]( ) {
        ui::begin_child( "Brain", { 0, ImGui::GetWindowHeight( ) - GImGui->Style.WindowPadding.y * 2 } ); {
            draw_brain_page();
        }
        ui::end_child( );
    } );

    // Media tab (index 5) — WKWebView browser ported back (YouTube + search)
    ui::add_page( 5, [ ]( ) {
        ui::begin_child( "Media", { 0, ImGui::GetWindowHeight( ) - GImGui->Style.WindowPadding.y * 2 } ); {
            ImGui::TextDisabled("Trình duyệt trong menu (YouTube / Google)");
            if ( ImGui::Button( "YouTube", { ImGui::CalcItemWidth( ) / 2 - 4, 30 } ) )
                alune::ModFeatures::shared().open_url("https://m.youtube.com");
            ImGui::SameLine( );
            if ( ImGui::Button( "Google", { ImGui::CalcItemWidth( ), 30 } ) )
                alune::ModFeatures::shared().open_url("https://www.google.com");
            static char media_url[256] = "";
            if ( ImGui::InputText( "URL", media_url, sizeof( media_url ) ) ) {}
            ImGui::SameLine( );
            if ( ImGui::Button( "Go", { ImGui::CalcItemWidth( ), 26 } ) )
                alune::ModFeatures::shared().open_url(media_url);
            ImGui::TextWrapped("Mở link bằng trình duyệt hệ thống (an toàn hơn nhúng web trong overlay).");
        }
        ui::end_child( );
    } );

    // Log tab (index 6)
    ui::add_page( 6, [ ]( ) {
        ui::begin_child( "Log", { 0, ImGui::GetWindowHeight( ) - GImGui->Style.WindowPadding.y * 2 } ); {
            draw_log_page();
        }
        ui::end_child( );
    } );
}

} // namespace weave_menu

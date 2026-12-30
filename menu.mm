// weave-style menu for iOS (ported from Ch1nChun/ImGuiMenu-s "weave free" DirectX9)
// DX9/blur/textures removed; GLES2 backend + gradient-free fills used instead.
#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import "imgui.h"
#import "imgui_internal.h"
#import "ui/ui.hpp"
#import "ui/fonts.hpp"

#define font( n ) ImGui::GetIO( ).Fonts->Fonts[ n ]

static ImFontConfig g_fontcfg;
static ImGuiIO& io( ) { return ImGui::GetIO( ); }

namespace weave_menu {

static bool s_initialized = false;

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

// ---- render( ) : the weave window ----
void render( ) {
    if ( !s_initialized ) return;

    // scale for iPhone: shrink the 670x478 window to fit
    ImVec2 ds = io( ).DisplaySize;
    float w = ui::size.x, h = ui::size.y;
    if ( ds.x < w + 20 ) { float k = ( ds.x - 20 ) / w; w *= k; h *= k; ui::size = { w, h }; }

    ImGui::SetNextWindowSize( ui::size );
    ImGui::SetNextWindowPos( { ( ds.x - w ) / 2, ( ds.y - h ) / 2 }, ImGuiCond_FirstUseEver );
    ImGui::Begin( "weave", 0, ImGuiWindowFlags_NoDecoration | ImGuiWindowFlags_NoBackground );
    {
        // ---- nav sidebar ----
        ImGui::BeginChild( "nav", { 176, ImGui::GetWindowHeight( ) }, 0, ImGuiWindowFlags_NoBackground | ImGuiWindowFlags_NoScrollbar );
        {
            ImGui::BeginChild( "brand", { ImGui::GetWindowWidth( ), 42 }, 0, ImGuiWindowFlags_NoBackground );
            {
                ImGui::GetWindowDrawList( )->AddRectFilled( ImGui::GetWindowPos( ), { ImGui::GetWindowPos( ).x + ImGui::GetWindowWidth( ), ImGui::GetWindowPos( ).y + ImGui::GetWindowHeight( ) - 2 }, ImGui::GetColorU32( ImGuiCol_ChildBg ), GImGui->Style.WindowRounding, ImDrawFlags_RoundCornersTop );
                ImGui::GetWindowDrawList( )->AddRectFilled( { ImGui::GetWindowPos( ).x, ImGui::GetWindowPos( ).y + ImGui::GetWindowHeight( ) - 2 }, { ImGui::GetWindowPos( ).x + ImGui::GetWindowWidth( ), ImGui::GetWindowPos( ).y + ImGui::GetWindowHeight( ) }, ImGui::GetColorU32( ImGuiCol_Scheme ) );
                // logo text instead of image
                const char* logo = "TFT MOD";
                ImVec2 ts = ImGui::CalcTextSize( logo, 0, 1 );
                ImGui::GetWindowDrawList( )->AddText( font( 3 ), font( 3 )->FontSize, { ImGui::GetWindowPos( ).x + ( ImGui::GetWindowWidth( ) - ts.x ) / 2, ImGui::GetWindowPos( ).y + ( ImGui::GetWindowHeight( ) - ts.y ) / 2 - 2 }, ImGui::GetColorU32( ImGuiCol_Text ) );
            }
            ImGui::EndChild( );

            ImGui::SetCursorPosY( 42 );
            ImGui::BeginChild( "tabs", { ImGui::GetWindowWidth( ), ImGui::GetWindowHeight( ) - 42 }, 0, ImGuiWindowFlags_NoBackground );
            {
                ImGui::GetWindowDrawList( )->AddRectFilled( ImGui::GetWindowPos( ), ImGui::GetWindowPos( ) + ImGui::GetWindowSize( ), ImGui::GetColorU32( ImGuiCol_WindowBg, 0.875f ), GImGui->Style.WindowRounding, ImDrawFlags_RoundCornersBottom );
                ImGui::PushStyleVar( ImGuiStyleVar_ItemSpacing, { 1, 1 } );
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
                ui::render_page( );
            }
            ImGui::EndChild( );
            ImGui::PopStyleVar( 3 );
        }
        ImGui::EndChild( );
    }
    ImGui::End( );

    ui::handle_anims( );
}

void register_pages( ) {
    load_settings( );

    // keep the weave demo tabs' structure but only fill the first with TFTMod content
    ui::add_page( 0, [ ]( ) {
        static float col[4] = { 0.84f, 0.38f, 0.08f, 1.f };
        ImGui::BeginGroup( ); {
            ui::begin_child( "Assist", { ( ImGui::GetWindowWidth( ) - GImGui->Style.WindowPadding.x * 2 ) / 2 - GImGui->Style.ItemSpacing.x / 2, ImGui::GetWindowHeight( ) - GImGui->Style.WindowPadding.y * 2 } ); {
                ImGui::Checkbox( "Assist items", &g_assistItems );
                if ( ImGui::IsItemClicked( ) ) save_bool( @"tftmod.assistItems", g_assistItems );
                ImGui::Checkbox( "Assist sell", &g_assistSell );
                if ( ImGui::IsItemClicked( ) ) save_bool( @"tftmod.assistSell", g_assistSell );
                ImGui::Checkbox( "Assist board", &g_assistBoard );
                if ( ImGui::IsItemClicked( ) ) save_bool( @"tftmod.assistBoard", g_assistBoard );
                ImGui::Checkbox( "Assist loot", &g_assistLoot );
                if ( ImGui::IsItemClicked( ) ) save_bool( @"tftmod.assistLoot", g_assistLoot );
            }
            ui::end_child( );
        }
        ImGui::EndGroup( );
        ImGui::SameLine( );
        ImGui::BeginGroup( ); {
            ui::begin_child( "Colors", { ( ImGui::GetWindowWidth( ) - GImGui->Style.WindowPadding.x * 2 ) / 2 - GImGui->Style.ItemSpacing.x / 2, ( ImGui::GetWindowHeight( ) - GImGui->Style.WindowPadding.y * 2 ) / 2 - GImGui->Style.ItemSpacing.y / 2 } ); {
                ui::color( "Accent", col );
            }
            ui::end_child( );
            ui::begin_child( "Manual", { ( ImGui::GetWindowWidth( ) - GImGui->Style.WindowPadding.x * 2 ) / 2 - GImGui->Style.ItemSpacing.x / 2, ( ImGui::GetWindowHeight( ) - GImGui->Style.WindowPadding.y * 2 ) / 2 - GImGui->Style.ItemSpacing.y / 2 } ); {
                ImGui::InputText( "Search", g_search, sizeof( g_search ) );
                ImGui::Button( "Pick", { ImGui::CalcItemWidth( ), 32 } );
                ImGui::Button( "Hunt", { ImGui::CalcItemWidth( ), 32 } );
                ImGui::Button( "Sell junk", { ImGui::CalcItemWidth( ), 32 } );
            }
            ui::end_child( );
        }
        ImGui::EndGroup( );
    } );
}

} // namespace weave_menu

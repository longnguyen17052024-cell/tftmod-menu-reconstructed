#include "ui.hpp"
#include <cstdio>
#include <cstdarg>
#include <cstring>

void ui::handle_anims( ) {
    // Exponential smoothing is frame-rate independent and never overshoots
    // (a raw speed*DeltaTime factor > 1 causes flicker/stalls on slow frames).
    const float t = 1.f - expf( -18.f * ImGui::GetIO( ).DeltaTime );
    anim = ImLerp( anim, anim_dst, t );
    if ( abs( anim - anim_dst ) < 0.01f ) {
        anim = anim_dst;
        anim_dst = 1.f;
        cur_tab = next_tab;
    }

    content_anim = ImLerp( content_anim, content_anim_dst, t );
    if ( abs( content_anim - content_anim_dst ) < 0.01f ) {
        content_anim = content_anim_dst;
        content_anim_dst = 1.f;
        tabs[cur_tab].cur_subtab = tabs[cur_tab].next_subtab;
    }
}

void ui::render_page( ) {
	if ( tabs[cur_tab].pages.size( ) == 0 || tabs[cur_tab].pages.size( ) <= tabs[cur_tab].cur_subtab )
        return;

    tabs[cur_tab].pages[tabs[cur_tab].cur_subtab]( );
}

void ui::add_page( int tab_idx, std::function< void( ) > c ) {
	tabs[tab_idx].pages.emplace_back( c );
}

int rotation_start_index;
void ui::rotate_start( ) {
    rotation_start_index = ImGui::GetWindowDrawList( )->VtxBuffer.Size;
}

ImVec2 ui::rotation_center( ) {
    ImVec2 l( FLT_MAX, FLT_MAX ), u( -FLT_MAX, -FLT_MAX );

    const auto& buf = ImGui::GetWindowDrawList( )->VtxBuffer;
    for ( int i = rotation_start_index; i < buf.Size; i++ )
        l = ImMin( l, buf[i].pos ), u = ImMax( u, buf[i].pos );

    return ImVec2( ( l.x + u.x ) / 2, ( l.y + u.y ) / 2 );
}

void ui::rotate_end( float rad, ImVec2 center ) {
    float s = sin( rad ), c = cos( rad );
    center = ImRotate( center, s, c ) - center;

    auto& buf = ImGui::GetWindowDrawList( )->VtxBuffer;
    for ( int i = rotation_start_index; i < buf.Size; i++ )
        buf[i].pos = ImRotate( buf[i].pos, s, c ) - center;
}

void ui::tab( int num ) {
    auto icon = tabs[num].m_icon;
    auto name = tabs[num].m_name;

    bool selected = ui::next_tab == num;

    auto window = ImGui::GetCurrentWindow( );
    auto id = window->GetID( name );

    ImVec2 icon_size = CalcTextSize( icon, 0, 1 );
    ImVec2 name_size = font( 2 + selected )->CalcTextSizeA( font( 2 + selected )->FontSize, FLT_MAX, 0.f, name, FindRenderedTextEnd( name ) );
    
    ImVec2 size{ window->Size.x, 38 };
    ImRect bb{ window->DC.CursorPos, window->DC.CursorPos + size };
    ItemAdd( bb, id );
	ItemSize( bb );

    bool hovered, held;
    bool pressed = ButtonBehavior( bb, id, &hovered, &held );

    if ( pressed && !selected ) {
        ui::next_tab = num;
        ui::anim_dst = 0.f;
    }

    struct s {
		float cur;
		float hover;
        float rad;
        ImColor col;
	}; auto& obj = anim_obj( name, 0, s{ 0.f, 0.f, 0.f, 0 } );
    
	obj.cur = animate( obj.cur, 0.f, 1.f, selected );
	obj.hover = animate( obj.hover, 0.f, 1.f, hovered );
    obj.rad = animate( obj.rad, IM_PI / 2, IM_PI * 1.5f, selected );
    obj.col = col_anim( col_anim( GetColorU32( ImGuiCol_TextDisabled ), GetColorU32( ImGuiCol_Text, 0.75f ), obj.hover ), GetColorU32( ImGuiCol_Text ), obj.cur );

    window->DrawList->AddText( { bb.Min.x + 15, bb.GetCenter( ).y - icon_size.y / 2 }, obj.col, icon, FindRenderedTextEnd( icon ) );
    window->DrawList->AddText( font( 2 + selected ), font( 2 + selected )->FontSize, { bb.Min.x + 40, bb.GetCenter( ).y - name_size.y / 2 }, obj.col, name, FindRenderedTextEnd( name ) );

    if ( tabs[num].m_subtabs.size( ) > 0 ) {
        ui::rotate_start( );
        RenderArrow( window->DrawList, { bb.Max.x - 25, bb.GetCenter( ).y - 8 }, GetColorU32( ImGuiCol_Text ), ImGuiDir_Down, 12 );
        ui::rotate_end( obj.rad, ui::rotation_center( ) );

        if ( obj.cur > 0.01f ) {
            PushStyleVar( ImGuiStyleVar_Alpha, obj.cur );
            PushStyleVar( ImGuiStyleVar_WindowPadding, { 40, 0 } );
            BeginChild( std::string( name ).append( "##subtabs" ).c_str( ), { size.x, 1 }, 0, ImGuiWindowFlags_NoBackground | ImGuiWindowFlags_AlwaysUseWindowPadding | ImGuiWindowFlags_NoScrollbar | ImGuiWindowFlags_NoScrollWithMouse ); {
                SetWindowSize({ size.x, GetCurrentWindow( )->ContentSize.y * obj.cur });

                PushStyleVar( ImGuiStyleVar_ItemSpacing, { 10, 10 } );
                for ( int i = 0; i < tabs[num].m_subtabs.size( ); ++i ) {
                    ui::subtab( i, num );
                }
                Dummy({ 0, 0 });
                PopStyleVar( );
            } EndChild( );
            PopStyleVar( 2 );
        }
    }

    window->DrawList->AddLine( { bb.Min.x + 40, window->DC.CursorPos.y }, { bb.Max.x, window->DC.CursorPos.y }, GetColorU32( ImGuiCol_Border, 0.5f ) );
}

void ui::subtab( int num, int tab_num ) {
    auto name = tabs[tab_num].m_subtabs[num];
    auto name_size = ImGui::CalcTextSize( name, 0, 1 );

    bool selected = tabs[tab_num].next_subtab == num;

    auto window = ImGui::GetCurrentWindow( );
    auto id = window->GetID( name );
    auto g = *GImGui;

    ImRect bb{ window->DC.CursorPos, window->DC.CursorPos + name_size };
    ItemAdd( bb, id );
    ItemSize( bb );

    bool hovered, held;
    bool pressed = ButtonBehavior( bb, id, &hovered, &held );

    if ( pressed && !selected ) {
        tabs[tab_num].next_subtab = num;
        content_anim_dst = 0.f;
    }

    struct s {
        float anim;
        float hover;
        ImColor col;
    }; auto& obj = anim_obj( name, 0, s{ 0.f, 0.f, 0 } );

    obj.anim = animate( obj.anim, 0.f, 1.f, selected );
    obj.hover = animate( obj.hover, 0.f, 1.f, hovered );
    obj.col = col_anim( col_anim( GetColorU32( ImGuiCol_TextDisabled ), GetColorU32( ImGuiCol_Text ), obj.hover ), GetColorU32( ImGuiCol_Scheme ), obj.anim );

    window->DrawList->AddText( bb.Min, obj.col, name, FindRenderedTextEnd( name ) );
}

// ---- Touch drag-scroll for overflowing child boxes ----
// Driven by UIKit touch callbacks instead of ImGui ActiveID: widget presses,
// sliders and ImGui's own scrollbars can all own ActiveID without blocking us.
struct scroll_box_t {
    ImGuiWindow* window;
    ImRect hit_rect;
    bool exclude_scrollbar;
};
static std::vector< scroll_box_t > s_scroll_boxes;
static void* s_drag_box = nullptr;
static ImVec2 s_drag_start, s_drag_last;
static bool s_drag_active = false;
static char s_scroll_debug[256] = "scroll: no data";

static void set_scroll_debug(const char* fmt, ...) {
    va_list args;
    va_start(args, fmt);
    vsnprintf(s_scroll_debug, sizeof(s_scroll_debug), fmt, args);
    va_end(args);
}

void ui::begin_scroll_boxes( ) {
    s_scroll_boxes.clear( );
}

void ui::record_scroll_box( const ImRect& hit_rect, bool exclude_scrollbar ) {
    ImGuiWindow* w = ImGui::GetCurrentWindow( );
    if ( w ) s_scroll_boxes.push_back( { w, hit_rect, exclude_scrollbar } );
}

const char* ui::scroll_debug_text( ) {
    static char all[256];
    int n = snprintf( all, sizeof( all ), "b=%d", (int)s_scroll_boxes.size( ) );
    for ( size_t i = 0; i < s_scroll_boxes.size( ) && i < 5 && n < (int)sizeof( all ) - 40; ++i ) {
        ImGuiWindow* w = s_scroll_boxes[i].window;
        const char* name = w ? w->Name : "?";
        // Show the last path component (ImGui child names look like "weave/main/content")
        const char* slash = strrchr( name, '/' );
        if ( slash ) name = slash + 1;
        char label[11];
        int j = 0;
        for ( ; name[j] && name[j] != '#' && j < 10; ++j ) label[j] = name[j];
        label[j] = 0;
        n += snprintf( all + n, sizeof( all ) - n, " %s:%.0f", label, w ? w->ScrollMax.y : -1.f );
    }
    if ( s_drag_box ) {
        ImGuiWindow* w = (ImGuiWindow*)s_drag_box;
        snprintf( all + n, sizeof( all ) - n, " %s %.0f,%.0f y=%.0f",
            s_drag_active ? "ACT" : "PRESS", s_drag_last.x, s_drag_last.y, w->Scroll.y );
    } else {
        snprintf( all + n, sizeof( all ) - n, " | %s", s_scroll_debug );
    }
    return all;
}

static void scroll_box_by( void* handle, float dy ) {
    ImGuiWindow* w = (ImGuiWindow*)handle;
    if ( !w ) return;
    // Content follows the finger: drag up (dy < 0) to reveal lower content.
    const float y = ImClamp( w->Scroll.y - dy, 0.f, w->ScrollMax.y );
    w->Scroll.y = y;
    // Do NOT leave a finite ScrollTarget with the default 0.5 center ratio:
    // CalcNextScrollFromScrollTargetAndClamp() would subtract half the window
    // height and reset Scroll.y back to 0 on the very next frame.
    w->ScrollTarget = ImVec2( FLT_MAX, FLT_MAX );
    w->ScrollTargetCenterRatio = ImVec2( 0.f, 0.f );
}

bool ui::touch_scroll_begin( float x, float y ) {
    if ( !ImGui::GetCurrentContext( ) ) return false;
    s_drag_active = false;
    s_drag_start = s_drag_last = ImVec2( x, y );
    const ImVec2 p( x, y );
    const float sb = ImGui::GetStyle( ).ScrollbarSize;
    s_drag_box = nullptr;
    int hits = 0;
    // Last recorded = topmost box drawn.
    for ( int i = (int)s_scroll_boxes.size( ) - 1; i >= 0; --i ) {
        const scroll_box_t& b = s_scroll_boxes[i];
        if ( !b.hit_rect.Contains( p ) ) continue;
        ++hits;
        if ( b.exclude_scrollbar && p.x >= b.hit_rect.Max.x - sb - 2.f ) continue; // ImGui scrollbar
        // Even if this box has no extra content yet, claim it: content can grow
        // mid-drag (e.g. status lines/async load) and scroll_box_by clamps live.
        s_drag_box = (void*)b.window;
        break;
    }
    ImGuiWindow* w = (ImGuiWindow*)s_drag_box;
    set_scroll_debug( "boxes=%d hit=%d %.0f,%.0f max=%.0f drag=none",
        (int)s_scroll_boxes.size( ), hits, x, y, w ? w->ScrollMax.y : -1.f );
    return s_drag_box != nullptr;
}

bool ui::touch_scroll_move( float x, float y ) {
    if ( !s_drag_box || !ImGui::GetCurrentContext( ) ) return false;
    const ImVec2 p( x, y );
    if ( !s_drag_active ) {
        const ImVec2 d = p - s_drag_start;
        if ( !( fabsf( d.y ) >= 8.f && fabsf( d.y ) > fabsf( d.x ) * 1.2f ) )
            return false; // below drag threshold: normal ImGui touch handling
        s_drag_active = true;
    }
    // Take input ownership away from any widget so it cannot activate.
    // ImGuiKeyOwner_None (-1) clears ownership; passing 0 (ImGuiKeyOwner_Any)
    // without a lock flag asserts inside SetKeyOwner().
    ImGui::ClearActiveID( );
    ImGui::SetKeyOwner( ImGuiKey_MouseLeft, ImGuiKeyOwner_None );
    scroll_box_by( s_drag_box, p.y - s_drag_last.y );
    s_drag_last = p;
    ImGuiWindow* w = (ImGuiWindow*)s_drag_box;
    set_scroll_debug( "boxes=%d ACTIVE %.0f,%.0f y=%.0f/%.0f",
        (int)s_scroll_boxes.size( ), x, y, w->Scroll.y, w->ScrollMax.y );
    return true; // consumed: do not feed movement into ImGui
}

bool ui::touch_scroll_end( ) {
    const bool dragged = s_drag_active;
    if ( dragged && ImGui::GetCurrentContext( ) ) {
        ImGui::ClearActiveID( );
        ImGui::SetKeyOwner( ImGuiKey_MouseLeft, ImGuiKeyOwner_None );
        ImGui::GetIO( ).MouseDown[0] = false;
    }
    s_drag_box = nullptr;
    s_drag_active = false;
    return dragged;
}

void ui::begin_child( const char* name, ImVec2 size ) {
    ImGui::BeginChild( std::string( name ).append( "decor" ).c_str( ), CalcItemSize( size, ( ImGui::GetWindowWidth( ) - GImGui->Style.WindowPadding.x * 2 ) / 2 - GImGui->Style.ItemSpacing.x / 2, 0 ), 0, ImGuiWindowFlags_NoScrollbar | ImGuiWindowFlags_NoBackground | ImGuiWindowFlags_NoScrollWithMouse );
    ImGuiWindow* decor = ImGui::GetCurrentWindow( );
    ImRect decor_rect( decor->Pos, decor->Pos + decor->Size );
	ImGui::GetWindowDrawList( )->AddRectFilled( ImGui::GetWindowPos( ), ImGui::GetWindowPos( ) + ImGui::GetWindowSize( ), ImGui::GetColorU32( ImGuiCol_ChildBg ), GImGui->Style.ChildRounding );

    if ( ImGui::CalcTextSize( name, 0, 1 ).x > 0 ) {
        ImGui::GetWindowDrawList( )->AddRectFilled( ImGui::GetWindowPos( ), { ImGui::GetWindowPos( ).x + ImGui::GetWindowWidth( ), ImGui::GetWindowPos( ).y + 33 }, ImGui::GetColorU32( ImGuiCol_Header ), GImGui->Style.ChildRounding, ImDrawFlags_RoundCornersTop );
        ImGui::GetWindowDrawList( )->AddLine( { ImGui::GetWindowPos( ).x, ImGui::GetWindowPos( ).y + 33 }, { ImGui::GetWindowPos( ).x + ImGui::GetWindowWidth( ), ImGui::GetWindowPos( ).y + 33 }, ImGui::GetColorU32( ImGuiCol_BorderShadow ) );
        ImGui::GetWindowDrawList( )->AddText( font( 1 ), font( 1 )->FontSize, { ImGui::GetWindowPos( ).x + 13, ImGui::GetWindowPos( ).y + 33 / 2 - font( 1 )->CalcTextSizeA( font( 1 )->FontSize, FLT_MAX, 0.f, name, ImGui::FindRenderedTextEnd( name ) ).y / 2 }, ImGui::GetColorU32( ImGuiCol_Text ), name, ImGui::FindRenderedTextEnd( name ) );
        ImGui::SetCursorPosY( 34 );
    }

    ImGui::PushStyleVar( ImGuiStyleVar_WindowPadding, { 13, 15 } );
    ImGui::PushStyleVar( ImGuiStyleVar_ItemSpacing, { 8, 14 } );
    ImGui::BeginChild( name, { -1, size.y == 0 ? size.y : -1 }, 0, ImGuiWindowFlags_AlwaysUseWindowPadding | ImGuiWindowFlags_NoBackground );
    ImRect hit_rect = ImGui::GetCurrentWindow( )->OuterRectClipped;
    hit_rect.Min.y = ImMin( hit_rect.Min.y, decor_rect.Min.y ); // include box header
    hit_rect.Max.x = ImMax( hit_rect.Max.x, decor_rect.Max.x );
    ui::record_scroll_box( hit_rect, true );
}

void ui::end_child( ) {
    ImGui::EndChild( );
    ImGui::PopStyleVar( 2 );
    ImGui::EndChild( );
}

bool ui::color( const char* name, float col[4], bool alpha ) {
	auto window = GetCurrentWindow( );
    auto id		= window->GetID( name );

    auto draw = window->DrawList;
	auto pos  = window->DC.CursorPos;

	ImVec2 size{ 16, 16 };
	auto label_size = CalcTextSize( name, 0, 1 );

    ImRect bb( pos, { pos.x + CalcItemWidth( ) - size.x, pos.y + size.y } );
    ItemAdd( bb, id );
    ItemSize( bb );

	draw->AddText( { bb.Min.x, bb.GetCenter( ).y - label_size.y / 2 }, GetColorU32( ImGuiCol_Text ), name, FindRenderedTextEnd( name ) );

	bool value_changed = false;
	if ( col ) {
        pos = window->DC.CursorPos;
        window->DC.CursorPos = ImVec2{ bb.Max.x, bb.Min.y };

		value_changed = ColorEdit4( std::string( name ).append( "##col" ).c_str( ), col, alpha ? ALPHA : NO_ALPHA );

        window->DC.CursorPos = pos;
    }

	return value_changed;
}

// The iPhoneOS13.3.sdk libc++.tbd omits std::bad_function_call symbols.
// Provide these locally so strict two-level linking succeeds.
#include <functional>
#include <exception>
namespace std { namespace __1 {
bad_function_call::~bad_function_call() noexcept = default;
const char* bad_function_call::what() const noexcept { return "bad_function_call"; }
} }

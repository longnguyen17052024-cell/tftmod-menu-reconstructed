#pragma once
#include "imgui_internal.h"
#include <math.h>
#include <unordered_map>

template < typename T >
inline T& anim_obj( const char* id, int seed, T arg ) {
	ImGuiID im_id = ImHashStr( id, 0, seed );

	static std::unordered_map< ImGuiID, T > map;
	auto result = map.find( im_id );

	if ( result == map.end( ) ) {
		map.insert( { im_id, arg } );
		result = map.find( im_id );
	}

	return result->second;
}

template < typename T >
inline T animate( T v, T min, T max, bool state, float speed = 14.f ) {
    const float t = 1.f - expf( -speed * ImGui::GetIO( ).DeltaTime );
    return ImLerp( v, state ? max : min, t );
}

inline ImColor col_anim( ImColor inactive, ImColor active, float anim ) {
	return ImGui::ColorConvertFloat4ToU32( ImLerp( inactive.Value, active.Value, anim ) );
}
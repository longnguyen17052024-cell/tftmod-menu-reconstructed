#pragma once
#ifdef __cplusplus
namespace weave_menu {
    void initialize();
    void render();
    void register_pages();
    bool is_point_in_window(float x, float y);
    void set_visible(bool v);
    void select_tab(int idx);
    // UIKit touch drag-scroll for overflowing child boxes.
    bool touch_scroll_begin(float x, float y);
    bool touch_scroll_move(float x, float y);
    bool touch_scroll_end();
    // True when every menu animation has converged and no widget holds
    // ActiveId — lets the host drop the frame rate when the menu is idle.
    bool animations_settled();
}
#endif

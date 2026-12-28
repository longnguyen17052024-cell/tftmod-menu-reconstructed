#pragma once
#ifdef __cplusplus
namespace weave_menu {
    void initialize();
    void render();
    void register_pages();
    bool is_point_in_window(float x, float y);
    void set_visible(bool v);
    void select_tab(int idx);
}
#endif

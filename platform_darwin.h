// macOS 原生層：視窗與 WKWebView、選單、導覽政策、浮動視窗都在 platform_darwin.m。
#ifndef BA_PLATFORM_DARWIN_H
#define BA_PLATFORM_DARWIN_H

#include <stdint.h>

void ba_setup(void);
void ba_startup_window(int maximized);
void ba_open_external(const char *url);
char *ba_current_url(void);
void ba_reload(void);
void ba_go_back(void);
void ba_go_forward(void);
int ba_set_floating(int on, int width, int height);
int ba_floating_geometry(double *width, double *height, double *max_width, double *max_height);
void ba_resize_floating(double width, double height);
void ba_alert(const char *title, const char *message);
void ba_debug_click(double x, double y);
void ba_set_appearance(int mode);
void ba_set_on_top(int on);
void ba_set_notifications(const char *perms_json, const char *script);
void ba_clear_website_data(void);
void ba_create(int debug, const char *app_name, int width, int height);
void ba_run(void);
void ba_terminate(void);
void ba_dispatch(uintptr_t handle);
void ba_navigate(const char *url);
void ba_add_user_script(const char *js);
void ba_eval(const char *js);
void ba_bind_enable(void);

#endif

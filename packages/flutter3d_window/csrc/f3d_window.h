/*
 * The window's C surface: a window from GLFW, its events as plain records,
 * its gamepads, and the native handle a GPU surface is made over — what
 * lib/src/window_bindings.dart binds through dart:ffi.
 *
 * Narrow on purpose, as f3d_wgpu.h is: GLFW's own API is callbacks, which
 * would call into Dart from wherever the windowing system liked. Here the
 * callbacks write into a queue the window owns, and Dart reads the queue
 * when it polls, so nothing calls into Dart at all.
 *
 * **On macOS every call runs on the process's main thread.** AppKit makes
 * and drives windows there and nowhere else, and the Dart VM runs the main
 * isolate on a thread of its own pool while the main thread waits for it
 * to end. f3d_window_init borrows the waiting main thread for as long as
 * windows are open, and f3d_window_terminate gives it back; each call below
 * is handed to it and waited for.
 */
#ifndef F3D_WINDOW_H_
#define F3D_WINDOW_H_

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#if defined(_WIN32)
#define F3D_WINDOW_EXPORT __declspec(dllexport)
#else
#define F3D_WINDOW_EXPORT __attribute__((visibility("default")))
#endif

/* Bumped whenever a signature here changes. */
#define F3D_WINDOW_ABI_VERSION 2

typedef struct F3dWindow F3dWindow;

/* What an event is: its kind, and what the other fields hold for it. */
enum {
  F3D_WINDOW_EVENT_KEY = 1,          /* code: the GLFW key; action: 0 up, 1 down, 2 repeat; mods */
  F3D_WINDOW_EVENT_MOUSE_BUTTON = 2, /* code: the button; action: 0 up, 1 down; mods */
  F3D_WINDOW_EVENT_CURSOR = 3,       /* x, y: the cursor in window coordinates */
  F3D_WINDOW_EVENT_SCROLL = 4,       /* x, y: the scroll offsets */
  F3D_WINDOW_EVENT_RESIZE = 5,       /* code, action: the framebuffer's width and height in pixels */
  F3D_WINDOW_EVENT_CLOSE = 6,        /* the user asked the window to close */
  F3D_WINDOW_EVENT_FOCUS = 7,        /* code: 1 focused, 0 not */
};

/* One event, 32 bytes, as lib/src/window_bindings.dart lays it out. */
typedef struct F3dWindowEvent {
  int32_t kind;
  int32_t code;
  int32_t action;
  int32_t mods;
  double x;
  double y;
} F3dWindowEvent;

/* What f3d_window_native's kind is: the values of f3d_wgpu.h's
 * F3D_WGPU_WINDOW_*, so it is handed to the GPU's surface as it is. */
enum {
  F3D_WINDOW_NATIVE_NONE = 0,
  F3D_WINDOW_NATIVE_METAL_LAYER = 1,
  F3D_WINDOW_NATIVE_XLIB = 2,
  F3D_WINDOW_NATIVE_WAYLAND = 3,
  F3D_WINDOW_NATIVE_WIN32 = 4,
};

/* The axes and buttons of one gamepad, in GLFW's standard mapping. */
#define F3D_WINDOW_GAMEPAD_AXES 6
#define F3D_WINDOW_GAMEPAD_BUTTONS 15
#define F3D_WINDOW_GAMEPADS 16

F3D_WINDOW_EXPORT uint32_t f3d_window_abi_version(void);

/* Starts the platform's windowing: 1, or 0 with the reason in [error] cut
 * to [capacity]. On macOS it borrows the main thread first. */
F3D_WINDOW_EXPORT int f3d_window_init(char *error, uint32_t capacity);

/* Ends it, every window closed first, and gives the main thread back. Safe
 * to call when f3d_window_init failed or was never called, and twice. */
F3D_WINDOW_EXPORT void f3d_window_terminate(void);

/* f3d_window_terminate in the shape a finalizer calls, so the main thread
 * is given back when the program ends without terminating: the Dart VM
 * waits on it for the isolates to finish. */
F3D_WINDOW_EXPORT void f3d_window_release(void *unused);

/* What a window is made with, combined. */
enum {
  F3D_WINDOW_ON_TOP = 1, /* above every window that is not, focused or not */
};

/* A window of [width] × [height] screen coordinates titled [title], with no
 * client API (the GPU draws into its layer), shown, brought in front of
 * every other application's windows and focused where the system lets it, with
 * [flags], an F3D_WINDOW_* set; NULL with the reason in [error]. On macOS
 * its view is backed by a CAMetalLayer. */
F3D_WINDOW_EXPORT F3dWindow *f3d_window_create(int32_t width, int32_t height, const char *title,
                                               uint32_t flags, char *error, uint32_t capacity);
F3D_WINDOW_EXPORT void f3d_window_destroy(F3dWindow *window);

/* Turns the windowing system's events over and copies at most [capacity]
 * of the window's queued events into [out], oldest first; returns how many.
 * What does not fit stays queued for the next call. */
F3D_WINDOW_EXPORT uint32_t f3d_window_poll(F3dWindow *window, F3dWindowEvent *out,
                                           uint32_t capacity);

/* The framebuffer's size in pixels into [out][0] and [out][1]. */
F3D_WINDOW_EXPORT void f3d_window_framebuffer_size(F3dWindow *window, int32_t *out);

/* Pixels per screen coordinate. */
F3D_WINDOW_EXPORT double f3d_window_content_scale(F3dWindow *window);

/* Whether the user or f3d_window_set_should_close asked it to close. */
F3D_WINDOW_EXPORT int f3d_window_should_close(F3dWindow *window);
F3D_WINDOW_EXPORT void f3d_window_set_should_close(F3dWindow *window, int value);

/* Hides the cursor and keeps it in the window, reporting movement without
 * bounds, when [captured] is set; gives it back otherwise. */
F3D_WINDOW_EXPORT void f3d_window_set_cursor_captured(F3dWindow *window, int captured);

F3D_WINDOW_EXPORT void f3d_window_set_title(F3dWindow *window, const char *title);

/* 1 when some of the window is on screen: shown, not minimised, and on
 * macOS not wholly covered by other windows (its occlusion state), which is
 * when the system gives its layer drawables; 0 otherwise. */
F3D_WINDOW_EXPORT int f3d_window_is_visible(F3dWindow *window);

/* Resizes the window's content area to [width] × [height] screen
 * coordinates; the framebuffer's new size arrives as an
 * F3D_WINDOW_EVENT_RESIZE at the next poll. */
F3D_WINDOW_EXPORT void f3d_window_set_size(F3dWindow *window, int32_t width, int32_t height);

/* The native handle a GPU surface is made over: an F3D_WINDOW_NATIVE_*,
 * with [display] and [handle] as f3d_wgpu.h's F3D_WGPU_WINDOW_* describe
 * them. F3D_WINDOW_NATIVE_NONE where this build has none. */
F3D_WINDOW_EXPORT uint32_t f3d_window_native(F3dWindow *window, uint64_t *display,
                                             uint64_t *handle);

/* Every connected gamepad GLFW has a mapping for, at most
 * F3D_WINDOW_GAMEPADS: for each, its slot in [slots], its axes in [axes]
 * (F3D_WINDOW_GAMEPAD_AXES each, sticks in [-1, 1] with down positive,
 * triggers from -1 at rest to 1) and its buttons in [buttons]
 * (F3D_WINDOW_GAMEPAD_BUTTONS each, 1 down). Returns how many. */
F3D_WINDOW_EXPORT uint32_t f3d_window_gamepads(int32_t *slots, float *axes, uint8_t *buttons);

#ifdef __cplusplus
}
#endif

#endif /* F3D_WINDOW_H_ */

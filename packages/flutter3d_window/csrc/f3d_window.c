/*
 * The window over GLFW: see f3d_window.h.
 *
 * Every GLFW call is made by a "job" — a function and its arguments — that
 * on_main runs: on macOS on the borrowed main thread, waited for; elsewhere
 * on the calling thread.
 */
#include "f3d_window.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define GLFW_INCLUDE_NONE
#include <GLFW/glfw3.h>

#if defined(__APPLE__)
#define GLFW_EXPOSE_NATIVE_COCOA
#include <GLFW/glfw3native.h>
#include <mach/mach.h>
#include <objc/message.h>
#include <objc/runtime.h>
#include <pthread.h>
#include <signal.h>
#include <time.h>
#endif

/* Events a window keeps between polls; past it the newest are dropped,
 * and a cursor move replaces the one queued before it. */
#define QUEUE 1024

struct F3dWindow {
  GLFWwindow *glfw;
  F3dWindowEvent queue[QUEUE];
  uint32_t head;
  uint32_t count;
  void *layer;
  /* Polls left in which a window not yet seen is brought forward again. */
  int raising;
};

static char last_error[512];

static void glfw_error(int code, const char *description) {
  snprintf(last_error, sizeof last_error, "GLFW error %d: %s", code,
           description != NULL ? description : "(no description)");
}

static void say(char *out, uint32_t capacity, const char *what) {
  if (out == NULL || capacity == 0) return;
  if (last_error[0] != '\0') {
    snprintf(out, capacity, "%s: %s", what, last_error);
  } else {
    snprintf(out, capacity, "%s", what);
  }
}

/* ---------------------------------------------------------------------
 * The main thread, on macOS.
 *
 * The Dart VM's main thread waits on a condition while the main isolate
 * runs on a pool thread (Dart_RunLoop, under dart run, dart test and a
 * compiled executable alike). A SIGUSR2 sent to it runs the handler below
 * there: the handler takes jobs from a one-slot mailbox until it is told to
 * stop, then returns, and the wait it interrupted carries on as if it had
 * woken spuriously. Nothing it waits for is held while it runs: a thread
 * waiting on a condition has let go of its mutex, and the handler blocks
 * every signal, SIGUSR2 too, until it returns.
 *
 * The handler is SIGUSR2's only while the main thread is borrowed. A
 * SIGUSR2 sent to the process meanwhile lands on another thread, as the
 * main one blocks it: it is passed to the handler there was before, and
 * dropped where there was none, rather than ending the process as the
 * default would. A main thread that does not answer in a few seconds is
 * not waiting where it can be borrowed: the start is refused, saying so.
 * ------------------------------------------------------------------- */

typedef void (*Job)(void *);

#if defined(__APPLE__)
extern void *objc_autoreleasePoolPush(void);
extern void objc_autoreleasePoolPop(void *pool);

/* How long the main thread has to answer the signal. */
#define ANSWER_SECONDS 5

static pthread_mutex_t mailbox = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t changed = PTHREAD_COND_INITIALIZER;
static Job pending;
static void *pending_arguments;
static int job_done;
static int stop;
static int serving;
/* Set by the handler once it runs on the main thread. */
static int answered;
static int borrowed;
/* Whether serve is SIGUSR2's handler, and the one it took over from. */
static int installed;
static struct sigaction previous_handler;

/* A SIGUSR2 that is not the borrowing's, to the handler before serve. */
static void pass_on(int signal_number, siginfo_t *info, void *context) {
  if (previous_handler.sa_flags & SA_SIGINFO) {
    if (previous_handler.sa_sigaction != NULL) {
      previous_handler.sa_sigaction(signal_number, info, context);
    }
  } else if (previous_handler.sa_handler != SIG_DFL && previous_handler.sa_handler != SIG_IGN) {
    previous_handler.sa_handler(signal_number);
  }
}

static void serve(int signal_number, siginfo_t *info, void *context) {
  if (!pthread_main_np()) {
    pass_on(signal_number, info, context);
    return;
  }
  pthread_mutex_lock(&mailbox);
  serving = 1;
  answered = 1;
  pthread_cond_broadcast(&changed);
  while (!stop) {
    if (pending == NULL) {
      pthread_cond_wait(&changed, &mailbox);
      continue;
    }
    const Job job = pending;
    void *arguments = pending_arguments;
    pthread_mutex_unlock(&mailbox);
    void *pool = objc_autoreleasePoolPush();
    job(arguments);
    objc_autoreleasePoolPop(pool);
    pthread_mutex_lock(&mailbox);
    pending = NULL;
    job_done = 1;
    pthread_cond_broadcast(&changed);
  }
  serving = 0;
  pthread_cond_broadcast(&changed);
  pthread_mutex_unlock(&mailbox);
}

/* The process's first thread, which is its main thread. */
static pthread_t main_thread(void) {
  thread_act_array_t threads;
  mach_msg_type_number_t count = 0;
  if (task_threads(mach_task_self(), &threads, &count) != KERN_SUCCESS || count == 0) {
    return NULL;
  }
  pthread_t first = pthread_from_mach_thread_np(threads[0]);
  for (mach_msg_type_number_t i = 0; i < count; i++) {
    mach_port_deallocate(mach_task_self(), threads[i]);
  }
  vm_deallocate(mach_task_self(), (vm_address_t)threads, count * sizeof(thread_act_t));
  return first;
}

static void uninstall(void) {
  if (!installed) return;
  sigaction(SIGUSR2, &previous_handler, NULL);
  installed = 0;
}

static int borrow_main(char *error, uint32_t capacity) {
  if (borrowed) return 1;
  if (pthread_main_np()) {
    borrowed = 1; /* Already there: an embedder that runs Dart on it. */
    return 1;
  }
  pthread_t target = main_thread();
  if (target == NULL) {
    snprintf(error, capacity, "the process's main thread could not be found");
    return 0;
  }
  if (!installed) {
    struct sigaction handler;
    memset(&handler, 0, sizeof handler);
    handler.sa_sigaction = serve;
    handler.sa_flags = SA_SIGINFO;
    sigfillset(&handler.sa_mask);
    if (sigaction(SIGUSR2, &handler, &previous_handler) != 0) {
      snprintf(error, capacity, "the main thread's signal could not be handled");
      return 0;
    }
    installed = 1;
  }
  pthread_mutex_lock(&mailbox);
  stop = 0;
  answered = 0;
  pthread_mutex_unlock(&mailbox);
  if (pthread_kill(target, SIGUSR2) != 0) {
    uninstall();
    snprintf(error, capacity, "the main thread could not be signalled");
    return 0;
  }
  struct timespec deadline;
  clock_gettime(CLOCK_REALTIME, &deadline);
  deadline.tv_sec += ANSWER_SECONDS;
  pthread_mutex_lock(&mailbox);
  int waited = 0;
  while (!answered && waited == 0) waited = pthread_cond_timedwait(&changed, &mailbox, &deadline);
  const int ok = answered;
  /* A signal still pending when it lands finds the borrowing over. */
  if (!ok) stop = 1;
  pthread_mutex_unlock(&mailbox);
  if (!ok) {
    /* Left installed: the signal may yet land, and the default would end
     * the process. */
    snprintf(error, capacity,
             "the main thread did not answer in %d s: AppKit makes windows "
             "on it alone, and this program's is not waiting where the "
             "library can borrow it (it blocks SIGUSR2, or is not the "
             "Dart VM's)",
             ANSWER_SECONDS);
    return 0;
  }
  borrowed = 1;
  return 1;
}

static void give_back_main(void) {
  if (!borrowed) return;
  borrowed = 0;
  pthread_mutex_lock(&mailbox);
  if (!serving) {
    pthread_mutex_unlock(&mailbox);
    return; /* Never borrowed: Dart was on the main thread already. */
  }
  stop = 1;
  pthread_cond_broadcast(&changed);
  while (serving) pthread_cond_wait(&changed, &mailbox);
  pthread_mutex_unlock(&mailbox);
  uninstall();
}

static void on_main(Job job, void *arguments) {
  if (!borrowed || pthread_main_np()) {
    job(arguments);
    return;
  }
  pthread_mutex_lock(&mailbox);
  pending = job;
  pending_arguments = arguments;
  job_done = 0;
  pthread_cond_broadcast(&changed);
  while (!job_done) pthread_cond_wait(&changed, &mailbox);
  pthread_mutex_unlock(&mailbox);
}

/* Objective-C, from C: a message with no argument, and with one. */
static id send(id target, const char *selector) {
  return ((id (*)(id, SEL))objc_msgSend)(target, sel_registerName(selector));
}

static void send_bool(id target, const char *selector, BOOL value) {
  ((void (*)(id, SEL, BOOL))objc_msgSend)(target, sel_registerName(selector), value);
}

static void send_id(id target, const char *selector, id value) {
  ((void (*)(id, SEL, id))objc_msgSend)(target, sel_registerName(selector), value);
}

static void send_double(id target, const char *selector, double value) {
  ((void (*)(id, SEL, double))objc_msgSend)(target, sel_registerName(selector), value);
}

static double send_returning_double(id target, const char *selector) {
  return ((double (*)(id, SEL))objc_msgSend)(target, sel_registerName(selector));
}

static unsigned long send_returning_unsigned(id target, const char *selector) {
  return ((unsigned long (*)(id, SEL))objc_msgSend)(target, sel_registerName(selector));
}

static BOOL responds_to(id target, const char *selector) {
  return ((BOOL (*)(id, SEL, SEL))objc_msgSend)(target, sel_registerName("respondsToSelector:"),
                                                sel_registerName(selector));
}

/* Brings a new window up where it is seen. A program started from a
 * terminal is the terminal's child, not an application the user opened:
 * GLFW makes it a regular one and glfwFocusWindow asks AppKit to activate
 * it, but since macOS 14 activation is cooperative and the terminal, which
 * is active, never yields, so the ask is ignored and the window opens
 * behind the terminal's — wholly covered, and so never given a drawable.
 * orderFrontRegardless puts it above every other application's windows
 * whether or not the activation took, and settle_forward keeps it there
 * past the activation; the window then draws, and where the activation
 * was refused a click makes it key. */
static void bring_forward(GLFWwindow *glfw) {
  id window = glfwGetCocoaWindow(glfw);
  if (window == NULL) return;
  id app = send((id)objc_getClass("NSApplication"), "sharedApplication");
  if (app != NULL) {
    if (responds_to(app, "activate")) {
      send(app, "activate");
    } else {
      send_bool(app, "activateIgnoringOtherApps:", YES);
    }
  }
  send_id(window, "makeKeyAndOrderFront:", NULL);
  send(window, "orderFrontRegardless");
}

/* NSWindowOcclusionStateVisible: some of the window is on screen. */
#define OCCLUSION_VISIBLE (1UL << 1)

static int on_screen(GLFWwindow *glfw) {
  id window = glfwGetCocoaWindow(glfw);
  if (window == NULL) return 1;
  return (send_returning_unsigned(window, "occlusionState") & OCCLUSION_VISIBLE) != 0;
}

/* The activation, when the system grants it, lands at a later turn of the
 * event loop and orders the application's windows as they were before the
 * window was brought forward, so behind the terminal again. Until the
 * window has been seen once, every poll after the activation brings it
 * forward again; a window seen, or the polls run out, is left where the
 * user puts it. */
static void settle_forward(F3dWindow *w) {
  if (w->raising == 0) return;
  w->raising--;
  if (on_screen(w->glfw)) {
    w->raising = 0;
    return;
  }
  id app = send((id)objc_getClass("NSApplication"), "sharedApplication");
  if (app == NULL || !((BOOL (*)(id, SEL))objc_msgSend)(app, sel_registerName("isActive"))) return;
  id window = glfwGetCocoaWindow(w->glfw);
  if (window != NULL) send(window, "orderFrontRegardless");
}

/* Backs the window's view with a CAMetalLayer, at the window's scale. */
static void *metal_layer_for(GLFWwindow *glfw) {
  id window = glfwGetCocoaWindow(glfw);
  if (window == NULL) return NULL;
  id view = send(window, "contentView");
  Class metal = objc_getClass("CAMetalLayer");
  if (view == NULL || metal == NULL) return NULL;
  id layer = send((id)metal, "layer");
  if (layer == NULL) return NULL;
  send_id(view, "setLayer:", layer);
  send_bool(view, "setWantsLayer:", YES);
  send_double(layer, "setContentsScale:", send_returning_double(window, "backingScaleFactor"));
  return (void *)layer;
}

static void rescale_layer(F3dWindow *w) {
  if (w->layer == NULL) return;
  id window = glfwGetCocoaWindow(w->glfw);
  if (window == NULL) return;
  send_double((id)w->layer, "setContentsScale:",
              send_returning_double(window, "backingScaleFactor"));
}
#else
static int borrow_main(char *error, uint32_t capacity) {
  (void)error;
  (void)capacity;
  return 1;
}
static void give_back_main(void) {}
static void on_main(Job job, void *arguments) { job(arguments); }
static void rescale_layer(F3dWindow *w) { (void)w; }
static void bring_forward(GLFWwindow *glfw) { (void)glfw; }
static void settle_forward(F3dWindow *w) { (void)w; }
static int on_screen(GLFWwindow *glfw) {
  (void)glfw;
  return 1;
}
#endif

/* ------------------------------------------------------------ the queue */

static void enqueue(F3dWindow *w, F3dWindowEvent e) {
  if (e.kind == F3D_WINDOW_EVENT_CURSOR && w->count > 0) {
    F3dWindowEvent *last = &w->queue[(w->head + w->count - 1) % QUEUE];
    if (last->kind == F3D_WINDOW_EVENT_CURSOR) {
      *last = e;
      return;
    }
  }
  if (w->count == QUEUE) return;
  w->queue[(w->head + w->count) % QUEUE] = e;
  w->count++;
}

static F3dWindow *owner(GLFWwindow *glfw) { return (F3dWindow *)glfwGetWindowUserPointer(glfw); }

static void on_key(GLFWwindow *glfw, int key, int scancode, int action, int mods) {
  (void)scancode;
  F3dWindowEvent e = {F3D_WINDOW_EVENT_KEY, key, action, mods, 0, 0};
  enqueue(owner(glfw), e);
}

static void on_button(GLFWwindow *glfw, int button, int action, int mods) {
  F3dWindowEvent e = {F3D_WINDOW_EVENT_MOUSE_BUTTON, button, action, mods, 0, 0};
  enqueue(owner(glfw), e);
}

static void on_cursor(GLFWwindow *glfw, double x, double y) {
  F3dWindowEvent e = {F3D_WINDOW_EVENT_CURSOR, 0, 0, 0, x, y};
  enqueue(owner(glfw), e);
}

static void on_scroll(GLFWwindow *glfw, double x, double y) {
  F3dWindowEvent e = {F3D_WINDOW_EVENT_SCROLL, 0, 0, 0, x, y};
  enqueue(owner(glfw), e);
}

static void on_framebuffer(GLFWwindow *glfw, int width, int height) {
  F3dWindow *w = owner(glfw);
  rescale_layer(w);
  F3dWindowEvent e = {F3D_WINDOW_EVENT_RESIZE, width, height, 0, 0, 0};
  enqueue(w, e);
}

static void on_close(GLFWwindow *glfw) {
  F3dWindowEvent e = {F3D_WINDOW_EVENT_CLOSE, 0, 0, 0, 0, 0};
  enqueue(owner(glfw), e);
}

static void on_focus(GLFWwindow *glfw, int focused) {
  F3dWindowEvent e = {F3D_WINDOW_EVENT_FOCUS, focused, 0, 0, 0, 0};
  enqueue(owner(glfw), e);
}

/* ------------------------------------------------------------- the jobs */

uint32_t f3d_window_abi_version(void) { return F3D_WINDOW_ABI_VERSION; }

static int initialized;

static void init_job(void *result) {
  glfwSetErrorCallback(glfw_error);
#if defined(__APPLE__)
  glfwInitHint(GLFW_COCOA_CHDIR_RESOURCES, GLFW_FALSE);
  glfwInitHint(GLFW_COCOA_MENUBAR, GLFW_TRUE);
#endif
  *(int *)result = glfwInit();
}

int f3d_window_init(char *error, uint32_t capacity) {
  if (initialized) return 1;
  last_error[0] = '\0';
  if (!borrow_main(error, capacity)) return 0;
  int ok = 0;
  on_main(init_job, &ok);
  if (!ok) {
    say(error, capacity, "GLFW would not start the platform's windowing");
    give_back_main();
    return 0;
  }
  initialized = 1;
  return 1;
}

static void terminate_job(void *unused) {
  (void)unused;
  glfwTerminate();
}

void f3d_window_terminate(void) {
  if (initialized) {
    on_main(terminate_job, NULL);
    initialized = 0;
  }
  give_back_main();
}

void f3d_window_release(void *unused) {
  (void)unused;
  f3d_window_terminate();
}

typedef struct {
  int32_t width;
  int32_t height;
  const char *title;
  uint32_t flags;
  F3dWindow *made;
} Create;

static void create_job(void *p) {
  Create *c = (Create *)p;
  glfwDefaultWindowHints();
  glfwWindowHint(GLFW_CLIENT_API, GLFW_NO_API);
  glfwWindowHint(GLFW_FOCUS_ON_SHOW, GLFW_TRUE);
  glfwWindowHint(GLFW_FLOATING, (c->flags & F3D_WINDOW_ON_TOP) ? GLFW_TRUE : GLFW_FALSE);
  GLFWwindow *glfw = glfwCreateWindow(c->width, c->height, c->title, NULL, NULL);
  if (glfw == NULL) return;
  F3dWindow *w = (F3dWindow *)calloc(1, sizeof(F3dWindow));
  if (w == NULL) {
    glfwDestroyWindow(glfw);
    return;
  }
  w->glfw = glfw;
  glfwSetWindowUserPointer(glfw, w);
  glfwSetKeyCallback(glfw, on_key);
  glfwSetMouseButtonCallback(glfw, on_button);
  glfwSetCursorPosCallback(glfw, on_cursor);
  glfwSetScrollCallback(glfw, on_scroll);
  glfwSetFramebufferSizeCallback(glfw, on_framebuffer);
  glfwSetWindowCloseCallback(glfw, on_close);
  glfwSetWindowFocusCallback(glfw, on_focus);
#if defined(__APPLE__)
  w->layer = metal_layer_for(glfw);
#endif
  glfwFocusWindow(glfw);
  bring_forward(glfw);
  w->raising = 120;
  c->made = w;
}

F3dWindow *f3d_window_create(int32_t width, int32_t height, const char *title, uint32_t flags,
                             char *error, uint32_t capacity) {
  if (!initialized) {
    say(error, capacity, "the windowing is not started");
    return NULL;
  }
  last_error[0] = '\0';
  Create c = {width, height, title, flags, NULL};
  on_main(create_job, &c);
  if (c.made == NULL) say(error, capacity, "GLFW made no window");
  return c.made;
}

static void destroy_job(void *p) {
  F3dWindow *w = (F3dWindow *)p;
  glfwDestroyWindow(w->glfw);
  free(w);
}

void f3d_window_destroy(F3dWindow *window) {
  if (window != NULL) on_main(destroy_job, window);
}

static void poll_job(void *p) {
  glfwPollEvents();
  settle_forward((F3dWindow *)p);
}

uint32_t f3d_window_poll(F3dWindow *w, F3dWindowEvent *out, uint32_t capacity) {
  on_main(poll_job, w);
  uint32_t n = 0;
  while (n < capacity && w->count > 0) {
    out[n++] = w->queue[w->head];
    w->head = (w->head + 1) % QUEUE;
    w->count--;
  }
  return n;
}

typedef struct {
  F3dWindow *window;
  int32_t *out;
} SizeJob;

static void size_job(void *p) {
  SizeJob *s = (SizeJob *)p;
  int width = 0;
  int height = 0;
  glfwGetFramebufferSize(s->window->glfw, &width, &height);
  s->out[0] = width;
  s->out[1] = height;
}

void f3d_window_framebuffer_size(F3dWindow *window, int32_t *out) {
  SizeJob s = {window, out};
  on_main(size_job, &s);
}

typedef struct {
  F3dWindow *window;
  double scale;
} Scale;

static void scale_job(void *p) {
  Scale *s = (Scale *)p;
  float x = 1.0f;
  float y = 1.0f;
  glfwGetWindowContentScale(s->window->glfw, &x, &y);
  s->scale = x;
}

double f3d_window_content_scale(F3dWindow *window) {
  Scale s = {window, 1.0};
  on_main(scale_job, &s);
  return s.scale;
}

typedef struct {
  F3dWindow *window;
  int value;
} Flag;

static void should_close_job(void *p) {
  Flag *f = (Flag *)p;
  f->value = glfwWindowShouldClose(f->window->glfw);
}

int f3d_window_should_close(F3dWindow *window) {
  Flag f = {window, 0};
  on_main(should_close_job, &f);
  return f.value;
}

static void set_should_close_job(void *p) {
  Flag *f = (Flag *)p;
  glfwSetWindowShouldClose(f->window->glfw, f->value ? GLFW_TRUE : GLFW_FALSE);
}

void f3d_window_set_should_close(F3dWindow *window, int value) {
  Flag f = {window, value};
  on_main(set_should_close_job, &f);
}

static void capture_job(void *p) {
  Flag *f = (Flag *)p;
  glfwSetInputMode(f->window->glfw, GLFW_CURSOR,
                   f->value ? GLFW_CURSOR_DISABLED : GLFW_CURSOR_NORMAL);
  if (glfwRawMouseMotionSupported()) {
    glfwSetInputMode(f->window->glfw, GLFW_RAW_MOUSE_MOTION, f->value ? GLFW_TRUE : GLFW_FALSE);
  }
}

void f3d_window_set_cursor_captured(F3dWindow *window, int captured) {
  Flag f = {window, captured};
  on_main(capture_job, &f);
}

static void visible_job(void *p) {
  Flag *f = (Flag *)p;
  GLFWwindow *glfw = f->window->glfw;
  f->value = glfwGetWindowAttrib(glfw, GLFW_VISIBLE) && !glfwGetWindowAttrib(glfw, GLFW_ICONIFIED) &&
             on_screen(glfw);
}

int f3d_window_is_visible(F3dWindow *window) {
  Flag f = {window, 1};
  on_main(visible_job, &f);
  return f.value;
}

typedef struct {
  F3dWindow *window;
  int32_t width;
  int32_t height;
} Resize;

static void resize_job(void *p) {
  Resize *r = (Resize *)p;
  glfwSetWindowSize(r->window->glfw, r->width, r->height);
}

void f3d_window_set_size(F3dWindow *window, int32_t width, int32_t height) {
  Resize r = {window, width, height};
  on_main(resize_job, &r);
}

typedef struct {
  F3dWindow *window;
  const char *title;
} Title;

static void title_job(void *p) {
  Title *t = (Title *)p;
  glfwSetWindowTitle(t->window->glfw, t->title);
}

void f3d_window_set_title(F3dWindow *window, const char *title) {
  Title t = {window, title};
  on_main(title_job, &t);
}

uint32_t f3d_window_native(F3dWindow *window, uint64_t *display, uint64_t *handle) {
  *display = 0;
  *handle = 0;
#if defined(__APPLE__)
  if (window->layer == NULL) return F3D_WINDOW_NATIVE_NONE;
  *handle = (uint64_t)(uintptr_t)window->layer;
  return F3D_WINDOW_NATIVE_METAL_LAYER;
#else
  (void)window;
  return F3D_WINDOW_NATIVE_NONE;
#endif
}

typedef struct {
  int32_t *slots;
  float *axes;
  uint8_t *buttons;
  uint32_t count;
} Pads;

static void pads_job(void *p) {
  Pads *pads = (Pads *)p;
  for (int slot = GLFW_JOYSTICK_1; slot <= GLFW_JOYSTICK_LAST; slot++) {
    if (pads->count == F3D_WINDOW_GAMEPADS) break;
    GLFWgamepadstate state;
    if (!glfwJoystickIsGamepad(slot) || !glfwGetGamepadState(slot, &state)) continue;
    const uint32_t i = pads->count++;
    pads->slots[i] = slot;
    memcpy(&pads->axes[i * F3D_WINDOW_GAMEPAD_AXES], state.axes,
           sizeof(float) * F3D_WINDOW_GAMEPAD_AXES);
    memcpy(&pads->buttons[i * F3D_WINDOW_GAMEPAD_BUTTONS], state.buttons,
           F3D_WINDOW_GAMEPAD_BUTTONS);
  }
}

uint32_t f3d_window_gamepads(int32_t *slots, float *axes, uint8_t *buttons) {
  if (!initialized) return 0;
  Pads pads = {slots, axes, buttons, 0};
  on_main(pads_job, &pads);
  return pads.count;
}

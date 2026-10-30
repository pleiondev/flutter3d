/* The OpenXR loader, flattened for dart:ffi. See f3d_openxr.h.
 *
 * The graphics binding is Vulkan (`XR_KHR_vulkan_enable2`) on every
 * target: the runtime makes the instance and the device it wants, and this
 * file owns one queue on it, used for nothing but copying a frame into the
 * runtime's images. The engine draws on its own device; the frame comes
 * here as bytes (the copy through host memory of 2K's `SharedTexture`).
 */
#define XR_NO_PROTOTYPES 1
#define VK_NO_PROTOTYPES 1
#define XR_USE_GRAPHICS_API_VULKAN 1

#if defined(__ANDROID__)
#define XR_USE_PLATFORM_ANDROID 1
#include <jni.h>
#endif

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
#include <windows.h>
#else
#include <dlfcn.h>
#include <pthread.h>
#endif

#include <vulkan/vulkan.h>
#include <openxr/openxr.h>
#include <openxr/openxr_platform.h>

#include "f3d_openxr.h"

/* ------------------------------------------------------------------------
 * Libraries opened at run time.
 * ---------------------------------------------------------------------- */

static void *f3d_open_library(const char *name) {
#ifdef _WIN32
  return (void *)LoadLibraryA(name);
#else
  return dlopen(name, RTLD_NOW | RTLD_LOCAL);
#endif
}

static void *f3d_symbol(void *library, const char *name) {
#ifdef _WIN32
  return (void *)GetProcAddress((HMODULE)library, name);
#else
  return dlsym(library, name);
#endif
}

static void f3d_close_library(void *library) {
  if (library == NULL) return;
#ifdef _WIN32
  FreeLibrary((HMODULE)library);
#else
  dlclose(library);
#endif
}

#if defined(__ANDROID__)
static const char *const f3d_loader_names[] = {"libopenxr_loader.so", NULL};
static const char *const f3d_vulkan_names[] = {"libvulkan.so", NULL};
#elif defined(_WIN32)
static const char *const f3d_loader_names[] = {"openxr_loader.dll", NULL};
static const char *const f3d_vulkan_names[] = {"vulkan-1.dll", NULL};
#elif defined(__APPLE__)
static const char *const f3d_loader_names[] = {"libopenxr_loader.dylib",
                                               NULL};
static const char *const f3d_vulkan_names[] = {"libvulkan.1.dylib",
                                               "libMoltenVK.dylib", NULL};
#else
static const char *const f3d_loader_names[] = {"libopenxr_loader.so.1",
                                               "libopenxr_loader.so", NULL};
static const char *const f3d_vulkan_names[] = {"libvulkan.so.1",
                                               "libvulkan.so", NULL};
#endif

/* ------------------------------------------------------------------------
 * Android: the VM and the activity, handed over by the plugin's Kotlin.
 * ---------------------------------------------------------------------- */

#if defined(__ANDROID__)
static JavaVM *f3d_vm = NULL;
static jobject f3d_activity = NULL;

JNIEXPORT void JNICALL
Java_dev_flutter3d_openxr_OpenXrPlugin_nativeSetActivity(JNIEnv *env,
                                                         jclass type,
                                                         jobject activity) {
  (void)type;
  (*env)->GetJavaVM(env, &f3d_vm);
  if (f3d_activity != NULL) {
    (*env)->DeleteGlobalRef(env, f3d_activity);
    f3d_activity = NULL;
  }
  if (activity != NULL) f3d_activity = (*env)->NewGlobalRef(env, activity);
}
#endif

/* ------------------------------------------------------------------------
 * The state.
 * ---------------------------------------------------------------------- */

enum {
  F3D_KIND_VALUE = 0,
  F3D_KIND_CLICK = 1,
  F3D_KIND_TOUCH = 2,
  F3D_KIND_AXES = 3,
  F3D_KINDS = 4,
};

#define F3D_MAX_SWAPCHAINS 16
#define F3D_MAX_IMAGES 8
#define F3D_MAX_EXTENSIONS 32

typedef struct {
  XrSwapchain handle;
  int32_t width, height, layers;
  uint32_t image_count;
  VkImage images[F3D_MAX_IMAGES];
  VkBuffer staging;
  VkDeviceMemory staging_memory;
  void *staging_mapped;
  VkDeviceSize staging_size;
  int32_t live;
} F3dSwapchain;

struct F3dXr {
  void *loader;
  void *vulkan;
  PFN_xrGetInstanceProcAddr gipa;
  PFN_vkGetInstanceProcAddr vk_gipa;
  const char *last_call;

  XrInstance instance;
  XrSystemId system;
  XrSession session;
  XrSpace space;
  XrSpace view_space;
  XrViewConfigurationType view_type;
  char enabled[F3D_MAX_EXTENSIONS][XR_MAX_EXTENSION_NAME_SIZE];
  int32_t enabled_count;

  /* Vulkan, made through the runtime. */
  VkInstance vk_instance;
  VkPhysicalDevice vk_physical;
  VkDevice vk_device;
  uint32_t vk_family;
  VkQueue vk_queue;
  VkCommandPool vk_pool;
  VkCommandBuffer vk_commands;
  VkFence vk_fence;
  PFN_vkGetDeviceProcAddr vk_gdpa;
  PFN_vkDestroyInstance vkDestroyInstance;
  PFN_vkDestroyDevice vkDestroyDevice;
  PFN_vkGetDeviceQueue vkGetDeviceQueue;
  PFN_vkCreateCommandPool vkCreateCommandPool;
  PFN_vkDestroyCommandPool vkDestroyCommandPool;
  PFN_vkAllocateCommandBuffers vkAllocateCommandBuffers;
  PFN_vkBeginCommandBuffer vkBeginCommandBuffer;
  PFN_vkEndCommandBuffer vkEndCommandBuffer;
  PFN_vkResetCommandBuffer vkResetCommandBuffer;
  PFN_vkCmdPipelineBarrier vkCmdPipelineBarrier;
  PFN_vkCmdCopyBufferToImage vkCmdCopyBufferToImage;
  PFN_vkQueueSubmit vkQueueSubmit;
  PFN_vkCreateFence vkCreateFence;
  PFN_vkDestroyFence vkDestroyFence;
  PFN_vkWaitForFences vkWaitForFences;
  PFN_vkResetFences vkResetFences;
  PFN_vkCreateBuffer vkCreateBuffer;
  PFN_vkDestroyBuffer vkDestroyBuffer;
  PFN_vkGetBufferMemoryRequirements vkGetBufferMemoryRequirements;
  PFN_vkAllocateMemory vkAllocateMemory;
  PFN_vkFreeMemory vkFreeMemory;
  PFN_vkBindBufferMemory vkBindBufferMemory;
  PFN_vkMapMemory vkMapMemory;
  PFN_vkUnmapMemory vkUnmapMemory;
  PFN_vkGetPhysicalDeviceMemoryProperties vkGetPhysicalDeviceMemoryProperties;
  PFN_vkGetPhysicalDeviceQueueFamilyProperties
      vkGetPhysicalDeviceQueueFamilyProperties;

  /* Actions. */
  XrActionSet action_set;
  XrPath hand_paths[2];
  XrAction actions[F3D_XR_CONTROLS][F3D_KINDS];
  XrAction grip_action, aim_action, haptic_action;
  XrSpace grip_spaces[2], aim_spaces[2];

  /* Hands, passthrough, refresh rate. */
  XrHandTrackerEXT hand_trackers[2];
  XrPassthroughFB passthrough;
  XrPassthroughLayerFB passthrough_layer;
  int32_t hands_on;

  F3dSwapchain swapchains[F3D_MAX_SWAPCHAINS];

  /* The room's depth (`XR_META_environment_depth`): the provider, its
   * swapchain of two-layer 16-bit images, and the host memory a layer pair
   * is read back into. */
  int32_t depth_supported;
  XrEnvironmentDepthProviderMETA depth_provider;
  XrEnvironmentDepthSwapchainMETA depth_swapchain;
  int32_t depth_running;
  uint32_t depth_width, depth_height, depth_image_count;
  VkImage depth_images[F3D_MAX_IMAGES];
  VkBuffer depth_staging;
  VkDeviceMemory depth_memory;
  void *depth_mapped;
  VkDeviceSize depth_size;
  PFN_vkCmdCopyImageToBuffer vkCmdCopyImageToBuffer;

  /* The frame thread. */
  XrFrameState frame_state;
  F3dXrFrameReady ready;
  int32_t frame_result;
#ifdef _WIN32
  HANDLE thread;
  HANDLE wake;
#else
  pthread_t thread;
  pthread_mutex_t mutex;
  pthread_cond_t wake;
#endif
  int32_t thread_live;
  int32_t thread_quit;
  int32_t wait_asked;
};

#define F3D_CALL(xr, name, expr)              \
  do {                                        \
    XrResult _r = (expr);                     \
    if (XR_FAILED(_r)) {                      \
      (xr)->last_call = name;                 \
      return _r;                              \
    }                                         \
  } while (0)

/* An OpenXR function by name, or null. */
static PFN_xrVoidFunction f3d_xr_fn(F3dXr *xr, const char *name) {
  PFN_xrVoidFunction fn = NULL;
  if (xr->gipa == NULL) return NULL;
  xr->gipa(xr->instance, name, &fn);
  return fn;
}

#define F3D_XR_FN(xr, type, name) ((type)f3d_xr_fn((xr), name))

static XrPath f3d_path(F3dXr *xr, const char *text) {
  XrPath path = XR_NULL_PATH;
  PFN_xrStringToPath to_path =
      F3D_XR_FN(xr, PFN_xrStringToPath, "xrStringToPath");
  if (to_path != NULL) to_path(xr->instance, text, &path);
  return path;
}

int32_t f3d_xr_abi_version(void) { return F3D_XR_ABI_VERSION; }

const char *f3d_xr_last_call(F3dXr *xr) {
  return xr == NULL || xr->last_call == NULL ? "" : xr->last_call;
}

F3dXr *f3d_xr_create(const char *loader_path) {
  F3dXr *xr = (F3dXr *)calloc(1, sizeof(F3dXr));
  if (xr == NULL) return NULL;
  if (loader_path != NULL) {
    xr->loader = f3d_open_library(loader_path);
  }
  for (int i = 0; xr->loader == NULL && f3d_loader_names[i] != NULL; i++) {
    xr->loader = f3d_open_library(f3d_loader_names[i]);
  }
  for (int i = 0; xr->vulkan == NULL && f3d_vulkan_names[i] != NULL; i++) {
    xr->vulkan = f3d_open_library(f3d_vulkan_names[i]);
  }
  if (xr->loader != NULL) {
    xr->gipa = (PFN_xrGetInstanceProcAddr)f3d_symbol(xr->loader,
                                                     "xrGetInstanceProcAddr");
  }
  if (xr->vulkan != NULL) {
    xr->vk_gipa = (PFN_vkGetInstanceProcAddr)f3d_symbol(
        xr->vulkan, "vkGetInstanceProcAddr");
  }
  if (xr->gipa == NULL || xr->vk_gipa == NULL) {
    f3d_close_library(xr->loader);
    f3d_close_library(xr->vulkan);
    free(xr);
    return NULL;
  }
  xr->view_type = XR_VIEW_CONFIGURATION_TYPE_PRIMARY_STEREO;
  return xr;
}

int32_t f3d_xr_extension_enabled(F3dXr *xr, const char *name) {
  for (int32_t i = 0; i < xr->enabled_count; i++) {
    if (strcmp(xr->enabled[i], name) == 0) return 1;
  }
  return 0;
}

/* ------------------------------------------------------------------------
 * Instance, system, Vulkan.
 * ---------------------------------------------------------------------- */

static int32_t f3d_format_bit(int64_t format) {
  switch (format) {
    case VK_FORMAT_R8G8B8A8_UNORM:
      return F3D_XR_FORMAT_RGBA8;
    case VK_FORMAT_R8G8B8A8_SRGB:
      return F3D_XR_FORMAT_RGBA8_SRGB;
    case VK_FORMAT_B8G8R8A8_UNORM:
      return F3D_XR_FORMAT_BGRA8;
    case VK_FORMAT_B8G8R8A8_SRGB:
      return F3D_XR_FORMAT_BGRA8_SRGB;
    default:
      return 0;
  }
}

static int64_t f3d_vk_format(int32_t bit) {
  switch (bit) {
    case F3D_XR_FORMAT_RGBA8:
      return VK_FORMAT_R8G8B8A8_UNORM;
    case F3D_XR_FORMAT_RGBA8_SRGB:
      return VK_FORMAT_R8G8B8A8_SRGB;
    case F3D_XR_FORMAT_BGRA8:
      return VK_FORMAT_B8G8R8A8_UNORM;
    case F3D_XR_FORMAT_BGRA8_SRGB:
      return VK_FORMAT_B8G8R8A8_SRGB;
    default:
      return VK_FORMAT_UNDEFINED;
  }
}

#define F3D_VK_INSTANCE_FN(xr, name) \
  (xr)->name = (PFN_##name)(xr)->vk_gipa((xr)->vk_instance, #name)
#define F3D_VK_DEVICE_FN(xr, name) \
  (xr)->name = (PFN_##name)(xr)->vk_gdpa((xr)->vk_device, #name)

static int32_t f3d_make_vulkan(F3dXr *xr) {
  PFN_xrGetVulkanGraphicsRequirements2KHR requirements = F3D_XR_FN(
      xr, PFN_xrGetVulkanGraphicsRequirements2KHR,
      "xrGetVulkanGraphicsRequirements2KHR");
  PFN_xrCreateVulkanInstanceKHR create_instance = F3D_XR_FN(
      xr, PFN_xrCreateVulkanInstanceKHR, "xrCreateVulkanInstanceKHR");
  PFN_xrGetVulkanGraphicsDevice2KHR graphics_device = F3D_XR_FN(
      xr, PFN_xrGetVulkanGraphicsDevice2KHR, "xrGetVulkanGraphicsDevice2KHR");
  PFN_xrCreateVulkanDeviceKHR create_device = F3D_XR_FN(
      xr, PFN_xrCreateVulkanDeviceKHR, "xrCreateVulkanDeviceKHR");
  if (requirements == NULL || create_instance == NULL ||
      graphics_device == NULL || create_device == NULL) {
    xr->last_call = "XR_KHR_vulkan_enable2";
    return XR_ERROR_EXTENSION_NOT_PRESENT;
  }
  XrGraphicsRequirementsVulkan2KHR needs = {
      XR_TYPE_GRAPHICS_REQUIREMENTS_VULKAN2_KHR};
  F3D_CALL(xr, "xrGetVulkanGraphicsRequirements2KHR",
           requirements(xr->instance, xr->system, &needs));

  VkApplicationInfo app = {VK_STRUCTURE_TYPE_APPLICATION_INFO};
  app.pApplicationName = "flutter3d";
  app.pEngineName = "flutter3d";
  app.apiVersion = VK_MAKE_API_VERSION(0, 1, 1, 0);
  VkInstanceCreateInfo instance_info = {
      VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO};
  instance_info.pApplicationInfo = &app;
  XrVulkanInstanceCreateInfoKHR xr_instance = {
      XR_TYPE_VULKAN_INSTANCE_CREATE_INFO_KHR};
  xr_instance.systemId = xr->system;
  xr_instance.pfnGetInstanceProcAddr = xr->vk_gipa;
  xr_instance.vulkanCreateInfo = &instance_info;
  VkResult vk = VK_SUCCESS;
  F3D_CALL(xr, "xrCreateVulkanInstanceKHR",
           create_instance(xr->instance, &xr_instance, &xr->vk_instance, &vk));
  if (vk != VK_SUCCESS) {
    xr->last_call = "vkCreateInstance";
    return XR_ERROR_RUNTIME_FAILURE;
  }

  XrVulkanGraphicsDeviceGetInfoKHR device_get = {
      XR_TYPE_VULKAN_GRAPHICS_DEVICE_GET_INFO_KHR};
  device_get.systemId = xr->system;
  device_get.vulkanInstance = xr->vk_instance;
  F3D_CALL(xr, "xrGetVulkanGraphicsDevice2KHR",
           graphics_device(xr->instance, &device_get, &xr->vk_physical));

  F3D_VK_INSTANCE_FN(xr, vkDestroyInstance);
  F3D_VK_INSTANCE_FN(xr, vkGetPhysicalDeviceQueueFamilyProperties);
  F3D_VK_INSTANCE_FN(xr, vkGetPhysicalDeviceMemoryProperties);
  xr->vk_gdpa = (PFN_vkGetDeviceProcAddr)xr->vk_gipa(xr->vk_instance,
                                                     "vkGetDeviceProcAddr");
  uint32_t families = 0;
  xr->vkGetPhysicalDeviceQueueFamilyProperties(xr->vk_physical, &families,
                                               NULL);
  VkQueueFamilyProperties properties[16];
  if (families > 16) families = 16;
  xr->vkGetPhysicalDeviceQueueFamilyProperties(xr->vk_physical, &families,
                                               properties);
  xr->vk_family = UINT32_MAX;
  for (uint32_t i = 0; i < families; i++) {
    if (properties[i].queueFlags & VK_QUEUE_GRAPHICS_BIT) {
      xr->vk_family = i;
      break;
    }
  }
  if (xr->vk_family == UINT32_MAX) {
    xr->last_call = "vkGetPhysicalDeviceQueueFamilyProperties";
    return XR_ERROR_RUNTIME_FAILURE;
  }
  float priority = 1.0f;
  VkDeviceQueueCreateInfo queue = {VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO};
  queue.queueFamilyIndex = xr->vk_family;
  queue.queueCount = 1;
  queue.pQueuePriorities = &priority;
  VkDeviceCreateInfo device_info = {VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO};
  device_info.queueCreateInfoCount = 1;
  device_info.pQueueCreateInfos = &queue;
  XrVulkanDeviceCreateInfoKHR xr_device = {
      XR_TYPE_VULKAN_DEVICE_CREATE_INFO_KHR};
  xr_device.systemId = xr->system;
  xr_device.pfnGetInstanceProcAddr = xr->vk_gipa;
  xr_device.vulkanPhysicalDevice = xr->vk_physical;
  xr_device.vulkanCreateInfo = &device_info;
  F3D_CALL(xr, "xrCreateVulkanDeviceKHR",
           create_device(xr->instance, &xr_device, &xr->vk_device, &vk));
  if (vk != VK_SUCCESS) {
    xr->last_call = "vkCreateDevice";
    return XR_ERROR_RUNTIME_FAILURE;
  }

  F3D_VK_DEVICE_FN(xr, vkDestroyDevice);
  F3D_VK_DEVICE_FN(xr, vkGetDeviceQueue);
  F3D_VK_DEVICE_FN(xr, vkCreateCommandPool);
  F3D_VK_DEVICE_FN(xr, vkDestroyCommandPool);
  F3D_VK_DEVICE_FN(xr, vkAllocateCommandBuffers);
  F3D_VK_DEVICE_FN(xr, vkBeginCommandBuffer);
  F3D_VK_DEVICE_FN(xr, vkEndCommandBuffer);
  F3D_VK_DEVICE_FN(xr, vkResetCommandBuffer);
  F3D_VK_DEVICE_FN(xr, vkCmdPipelineBarrier);
  F3D_VK_DEVICE_FN(xr, vkCmdCopyBufferToImage);
  F3D_VK_DEVICE_FN(xr, vkCmdCopyImageToBuffer);
  F3D_VK_DEVICE_FN(xr, vkQueueSubmit);
  F3D_VK_DEVICE_FN(xr, vkCreateFence);
  F3D_VK_DEVICE_FN(xr, vkDestroyFence);
  F3D_VK_DEVICE_FN(xr, vkWaitForFences);
  F3D_VK_DEVICE_FN(xr, vkResetFences);
  F3D_VK_DEVICE_FN(xr, vkCreateBuffer);
  F3D_VK_DEVICE_FN(xr, vkDestroyBuffer);
  F3D_VK_DEVICE_FN(xr, vkGetBufferMemoryRequirements);
  F3D_VK_DEVICE_FN(xr, vkAllocateMemory);
  F3D_VK_DEVICE_FN(xr, vkFreeMemory);
  F3D_VK_DEVICE_FN(xr, vkBindBufferMemory);
  F3D_VK_DEVICE_FN(xr, vkMapMemory);
  F3D_VK_DEVICE_FN(xr, vkUnmapMemory);

  xr->vkGetDeviceQueue(xr->vk_device, xr->vk_family, 0, &xr->vk_queue);
  VkCommandPoolCreateInfo pool = {VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO};
  pool.flags = VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT;
  pool.queueFamilyIndex = xr->vk_family;
  if (xr->vkCreateCommandPool(xr->vk_device, &pool, NULL, &xr->vk_pool) !=
      VK_SUCCESS) {
    xr->last_call = "vkCreateCommandPool";
    return XR_ERROR_RUNTIME_FAILURE;
  }
  VkCommandBufferAllocateInfo allocate = {
      VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO};
  allocate.commandPool = xr->vk_pool;
  allocate.level = VK_COMMAND_BUFFER_LEVEL_PRIMARY;
  allocate.commandBufferCount = 1;
  VkFenceCreateInfo fence = {VK_STRUCTURE_TYPE_FENCE_CREATE_INFO};
  if (xr->vkAllocateCommandBuffers(xr->vk_device, &allocate,
                                   &xr->vk_commands) != VK_SUCCESS ||
      xr->vkCreateFence(xr->vk_device, &fence, NULL, &xr->vk_fence) !=
          VK_SUCCESS) {
    xr->last_call = "vkAllocateCommandBuffers";
    return XR_ERROR_RUNTIME_FAILURE;
  }
  return XR_SUCCESS;
}

int32_t f3d_xr_open(F3dXr *xr, const char *app_name, uint32_t app_version,
                    const char *const *extensions, int32_t count,
                    F3dXrSystem *out) {
  memset(out, 0, sizeof(*out));
#if defined(__ANDROID__)
  if (f3d_vm == NULL || f3d_activity == NULL) {
    xr->last_call = "OpenXrPlugin (no activity yet)";
    return XR_ERROR_INITIALIZATION_FAILED;
  }
  PFN_xrInitializeLoaderKHR initialize = NULL;
  xr->gipa(XR_NULL_HANDLE, "xrInitializeLoaderKHR",
           (PFN_xrVoidFunction *)&initialize);
  if (initialize != NULL) {
    XrLoaderInitInfoAndroidKHR init = {XR_TYPE_LOADER_INIT_INFO_ANDROID_KHR};
    init.applicationVM = f3d_vm;
    init.applicationContext = f3d_activity;
    F3D_CALL(xr, "xrInitializeLoaderKHR",
             initialize((const XrLoaderInitInfoBaseHeaderKHR *)&init));
  }
#endif
  PFN_xrEnumerateInstanceExtensionProperties enumerate = NULL;
  xr->gipa(XR_NULL_HANDLE, "xrEnumerateInstanceExtensionProperties",
           (PFN_xrVoidFunction *)&enumerate);
  PFN_xrCreateInstance create = NULL;
  xr->gipa(XR_NULL_HANDLE, "xrCreateInstance", (PFN_xrVoidFunction *)&create);
  if (enumerate == NULL || create == NULL) {
    xr->last_call = "xrGetInstanceProcAddr";
    return XR_ERROR_RUNTIME_UNAVAILABLE;
  }
  uint32_t available_count = 0;
  F3D_CALL(xr, "xrEnumerateInstanceExtensionProperties",
           enumerate(NULL, 0, &available_count, NULL));
  XrExtensionProperties *available = (XrExtensionProperties *)calloc(
      available_count == 0 ? 1 : available_count, sizeof(XrExtensionProperties));
  for (uint32_t i = 0; i < available_count; i++) {
    available[i].type = XR_TYPE_EXTENSION_PROPERTIES;
  }
  XrResult listed =
      enumerate(NULL, available_count, &available_count, available);
  if (XR_FAILED(listed)) {
    free(available);
    xr->last_call = "xrEnumerateInstanceExtensionProperties";
    return listed;
  }
  const char *names[F3D_MAX_EXTENSIONS];
  xr->enabled_count = 0;
  for (int32_t i = 0; i < count && xr->enabled_count < F3D_MAX_EXTENSIONS;
       i++) {
    for (uint32_t j = 0; j < available_count; j++) {
      if (strcmp(extensions[i], available[j].extensionName) == 0) {
        snprintf(xr->enabled[xr->enabled_count], XR_MAX_EXTENSION_NAME_SIZE,
                 "%s", extensions[i]);
        names[xr->enabled_count] = xr->enabled[xr->enabled_count];
        xr->enabled_count++;
        break;
      }
    }
  }
  free(available);
  if (!f3d_xr_extension_enabled(xr, XR_KHR_VULKAN_ENABLE2_EXTENSION_NAME)) {
    xr->last_call = "XR_KHR_vulkan_enable2";
    return XR_ERROR_EXTENSION_NOT_PRESENT;
  }

  XrInstanceCreateInfo info = {XR_TYPE_INSTANCE_CREATE_INFO};
  snprintf(info.applicationInfo.applicationName, XR_MAX_APPLICATION_NAME_SIZE,
           "%s", app_name);
  info.applicationInfo.applicationVersion = app_version;
  snprintf(info.applicationInfo.engineName, XR_MAX_ENGINE_NAME_SIZE, "%s",
           "flutter3d");
  info.applicationInfo.engineVersion = 1;
  info.applicationInfo.apiVersion = XR_API_VERSION_1_0;
  info.enabledExtensionCount = (uint32_t)xr->enabled_count;
  info.enabledExtensionNames = names;
#if defined(__ANDROID__)
  XrInstanceCreateInfoAndroidKHR android = {
      XR_TYPE_INSTANCE_CREATE_INFO_ANDROID_KHR};
  android.applicationVM = f3d_vm;
  android.applicationActivity = f3d_activity;
  info.next = &android;
#endif
  F3D_CALL(xr, "xrCreateInstance", create(&info, &xr->instance));

  PFN_xrGetInstanceProperties instance_properties = F3D_XR_FN(
      xr, PFN_xrGetInstanceProperties, "xrGetInstanceProperties");
  XrInstanceProperties properties = {XR_TYPE_INSTANCE_PROPERTIES};
  if (instance_properties != NULL &&
      XR_SUCCEEDED(instance_properties(xr->instance, &properties))) {
    snprintf(out->runtime_name, sizeof(out->runtime_name), "%s",
             properties.runtimeName);
    snprintf(out->runtime_version, sizeof(out->runtime_version), "%u.%u.%u",
             (unsigned)XR_VERSION_MAJOR(properties.runtimeVersion),
             (unsigned)XR_VERSION_MINOR(properties.runtimeVersion),
             (unsigned)XR_VERSION_PATCH(properties.runtimeVersion));
  }

  XrSystemGetInfo system_info = {XR_TYPE_SYSTEM_GET_INFO};
  system_info.formFactor = XR_FORM_FACTOR_HEAD_MOUNTED_DISPLAY;
  F3D_CALL(xr, "xrGetSystem",
           F3D_XR_FN(xr, PFN_xrGetSystem, "xrGetSystem")(
               xr->instance, &system_info, &xr->system));

  XrSystemProperties system = {XR_TYPE_SYSTEM_PROPERTIES};
  XrSystemHandTrackingPropertiesEXT hands = {
      XR_TYPE_SYSTEM_HAND_TRACKING_PROPERTIES_EXT};
  XrSystemEnvironmentDepthPropertiesMETA depth = {
      XR_TYPE_SYSTEM_ENVIRONMENT_DEPTH_PROPERTIES_META};
  if (f3d_xr_extension_enabled(xr, XR_EXT_HAND_TRACKING_EXTENSION_NAME)) {
    system.next = &hands;
  }
  if (f3d_xr_extension_enabled(xr, XR_META_ENVIRONMENT_DEPTH_EXTENSION_NAME)) {
    depth.next = system.next;
    system.next = &depth;
  }
  F3D_CALL(xr, "xrGetSystemProperties",
           F3D_XR_FN(xr, PFN_xrGetSystemProperties, "xrGetSystemProperties")(
               xr->instance, xr->system, &system));
  snprintf(out->system_name, sizeof(out->system_name), "%s",
           system.systemName);
  out->hand_tracking = hands.supportsHandTracking ? 1 : 0;
  xr->depth_supported = depth.supportsEnvironmentDepth ? 1 : 0;

  uint32_t views = 0;
  PFN_xrEnumerateViewConfigurationViews view_sizes = F3D_XR_FN(
      xr, PFN_xrEnumerateViewConfigurationViews,
      "xrEnumerateViewConfigurationViews");
  F3D_CALL(xr, "xrEnumerateViewConfigurationViews",
           view_sizes(xr->instance, xr->system, xr->view_type, 0, &views,
                      NULL));
  XrViewConfigurationView sizes[F3D_XR_MAX_VIEWS] = {
      {XR_TYPE_VIEW_CONFIGURATION_VIEW}, {XR_TYPE_VIEW_CONFIGURATION_VIEW}};
  if (views > F3D_XR_MAX_VIEWS) views = F3D_XR_MAX_VIEWS;
  F3D_CALL(xr, "xrEnumerateViewConfigurationViews",
           view_sizes(xr->instance, xr->system, xr->view_type, views, &views,
                      sizes));
  out->view_count = (int32_t)views;
  for (uint32_t i = 0; i < views; i++) {
    out->recommended_width[i] = sizes[i].recommendedImageRectWidth;
    out->recommended_height[i] = sizes[i].recommendedImageRectHeight;
    out->max_width[i] = sizes[i].maxImageRectWidth;
    out->max_height[i] = sizes[i].maxImageRectHeight;
  }

  XrEnvironmentBlendMode modes[8];
  uint32_t mode_count = 0;
  F3D_CALL(xr, "xrEnumerateEnvironmentBlendModes",
           F3D_XR_FN(xr, PFN_xrEnumerateEnvironmentBlendModes,
                     "xrEnumerateEnvironmentBlendModes")(
               xr->instance, xr->system, xr->view_type, 8, &mode_count,
               modes));
  for (uint32_t i = 0; i < mode_count; i++) {
    if (modes[i] < 31) out->blend_modes |= 1 << modes[i];
  }
  return f3d_make_vulkan(xr);
}

/* ------------------------------------------------------------------------
 * The session: spaces, actions, hands, passthrough.
 * ---------------------------------------------------------------------- */

static XrReferenceSpaceType f3d_space_type(int32_t space) {
  switch (space) {
    case F3D_XR_SPACE_VIEWER:
      return XR_REFERENCE_SPACE_TYPE_VIEW;
    case F3D_XR_SPACE_LOCAL:
      return XR_REFERENCE_SPACE_TYPE_LOCAL;
    case F3D_XR_SPACE_LOCAL_FLOOR:
      return XR_REFERENCE_SPACE_TYPE_LOCAL_FLOOR_EXT;
    case F3D_XR_SPACE_STAGE:
      return XR_REFERENCE_SPACE_TYPE_STAGE;
    case F3D_XR_SPACE_UNBOUNDED:
      return XR_REFERENCE_SPACE_TYPE_UNBOUNDED_MSFT;
    default:
      return XR_REFERENCE_SPACE_TYPE_LOCAL;
  }
}

static XrPosef f3d_identity(void) {
  XrPosef pose;
  memset(&pose, 0, sizeof(pose));
  pose.orientation.w = 1.0f;
  return pose;
}

static XrResult f3d_reference_space(F3dXr *xr, XrReferenceSpaceType type,
                                    XrSpace *out) {
  XrReferenceSpaceCreateInfo info = {XR_TYPE_REFERENCE_SPACE_CREATE_INFO};
  info.referenceSpaceType = type;
  info.poseInReferenceSpace = f3d_identity();
  return F3D_XR_FN(xr, PFN_xrCreateReferenceSpace, "xrCreateReferenceSpace")(
      xr->session, &info, out);
}

/* The control names, in `XrControl.values` order, for the actions'. */
static const char *const f3d_control_names[F3D_XR_CONTROLS] = {
    "trigger", "squeeze", "thumbstick", "touchpad", "a",    "b",
    "x",       "y",       "menu",       "thumbrest", "pinch"};
static const char *const f3d_kind_names[F3D_KINDS] = {"value", "click",
                                                      "touch", "axes"};
static const XrActionType f3d_kind_types[F3D_KINDS] = {
    XR_ACTION_TYPE_FLOAT_INPUT, XR_ACTION_TYPE_BOOLEAN_INPUT,
    XR_ACTION_TYPE_BOOLEAN_INPUT, XR_ACTION_TYPE_VECTOR2F_INPUT};

enum { C_TRIGGER, C_SQUEEZE, C_STICK, C_PAD, C_A, C_B, C_X, C_Y, C_MENU,
       C_REST, C_PINCH };
enum { H_LEFT = 1, H_RIGHT = 2, H_BOTH = 3 };

/* One suggested binding: [control]'s [kind] action on [hands] at [path]
 * under `/user/hand/<side>/`; a control of -1 is a pose or haptic. */
typedef struct {
  int control;
  int kind;
  int hands;
  const char *path;
} F3dBinding;

#define F3D_POSES                                   \
  {-1, 0, H_BOTH, "input/grip/pose"},               \
      {-1, 1, H_BOTH, "input/aim/pose"},            \
      {-1, 2, H_BOTH, "output/haptic"}

static const F3dBinding f3d_simple[] = {
    F3D_POSES,
    {C_TRIGGER, F3D_KIND_VALUE, H_BOTH, "input/select/click"},
    {C_TRIGGER, F3D_KIND_CLICK, H_BOTH, "input/select/click"},
    {C_MENU, F3D_KIND_CLICK, H_BOTH, "input/menu/click"},
    {0, 0, 0, NULL}};

static const F3dBinding f3d_touch[] = {
    F3D_POSES,
    {C_TRIGGER, F3D_KIND_VALUE, H_BOTH, "input/trigger/value"},
    {C_TRIGGER, F3D_KIND_CLICK, H_BOTH, "input/trigger/value"},
    {C_TRIGGER, F3D_KIND_TOUCH, H_BOTH, "input/trigger/touch"},
    {C_SQUEEZE, F3D_KIND_VALUE, H_BOTH, "input/squeeze/value"},
    {C_SQUEEZE, F3D_KIND_CLICK, H_BOTH, "input/squeeze/value"},
    {C_STICK, F3D_KIND_AXES, H_BOTH, "input/thumbstick"},
    {C_STICK, F3D_KIND_CLICK, H_BOTH, "input/thumbstick/click"},
    {C_STICK, F3D_KIND_TOUCH, H_BOTH, "input/thumbstick/touch"},
    {C_REST, F3D_KIND_TOUCH, H_BOTH, "input/thumbrest/touch"},
    {C_X, F3D_KIND_CLICK, H_LEFT, "input/x/click"},
    {C_X, F3D_KIND_TOUCH, H_LEFT, "input/x/touch"},
    {C_Y, F3D_KIND_CLICK, H_LEFT, "input/y/click"},
    {C_Y, F3D_KIND_TOUCH, H_LEFT, "input/y/touch"},
    {C_MENU, F3D_KIND_CLICK, H_LEFT, "input/menu/click"},
    {C_A, F3D_KIND_CLICK, H_RIGHT, "input/a/click"},
    {C_A, F3D_KIND_TOUCH, H_RIGHT, "input/a/touch"},
    {C_B, F3D_KIND_CLICK, H_RIGHT, "input/b/click"},
    {C_B, F3D_KIND_TOUCH, H_RIGHT, "input/b/touch"},
    {0, 0, 0, NULL}};

static const F3dBinding f3d_index[] = {
    F3D_POSES,
    {C_TRIGGER, F3D_KIND_VALUE, H_BOTH, "input/trigger/value"},
    {C_TRIGGER, F3D_KIND_CLICK, H_BOTH, "input/trigger/click"},
    {C_TRIGGER, F3D_KIND_TOUCH, H_BOTH, "input/trigger/touch"},
    {C_SQUEEZE, F3D_KIND_VALUE, H_BOTH, "input/squeeze/value"},
    {C_SQUEEZE, F3D_KIND_CLICK, H_BOTH, "input/squeeze/value"},
    {C_STICK, F3D_KIND_AXES, H_BOTH, "input/thumbstick"},
    {C_STICK, F3D_KIND_CLICK, H_BOTH, "input/thumbstick/click"},
    {C_STICK, F3D_KIND_TOUCH, H_BOTH, "input/thumbstick/touch"},
    {C_PAD, F3D_KIND_AXES, H_BOTH, "input/trackpad"},
    {C_PAD, F3D_KIND_TOUCH, H_BOTH, "input/trackpad/touch"},
    {C_A, F3D_KIND_CLICK, H_BOTH, "input/a/click"},
    {C_A, F3D_KIND_TOUCH, H_BOTH, "input/a/touch"},
    {C_B, F3D_KIND_CLICK, H_BOTH, "input/b/click"},
    {C_B, F3D_KIND_TOUCH, H_BOTH, "input/b/touch"},
    {0, 0, 0, NULL}};

static const F3dBinding f3d_vive[] = {
    F3D_POSES,
    {C_TRIGGER, F3D_KIND_VALUE, H_BOTH, "input/trigger/value"},
    {C_TRIGGER, F3D_KIND_CLICK, H_BOTH, "input/trigger/click"},
    {C_SQUEEZE, F3D_KIND_VALUE, H_BOTH, "input/squeeze/click"},
    {C_SQUEEZE, F3D_KIND_CLICK, H_BOTH, "input/squeeze/click"},
    {C_PAD, F3D_KIND_AXES, H_BOTH, "input/trackpad"},
    {C_PAD, F3D_KIND_CLICK, H_BOTH, "input/trackpad/click"},
    {C_PAD, F3D_KIND_TOUCH, H_BOTH, "input/trackpad/touch"},
    {C_MENU, F3D_KIND_CLICK, H_BOTH, "input/menu/click"},
    {0, 0, 0, NULL}};

static const F3dBinding f3d_motion[] = {
    F3D_POSES,
    {C_TRIGGER, F3D_KIND_VALUE, H_BOTH, "input/trigger/value"},
    {C_TRIGGER, F3D_KIND_CLICK, H_BOTH, "input/trigger/value"},
    {C_SQUEEZE, F3D_KIND_VALUE, H_BOTH, "input/squeeze/click"},
    {C_SQUEEZE, F3D_KIND_CLICK, H_BOTH, "input/squeeze/click"},
    {C_STICK, F3D_KIND_AXES, H_BOTH, "input/thumbstick"},
    {C_STICK, F3D_KIND_CLICK, H_BOTH, "input/thumbstick/click"},
    {C_PAD, F3D_KIND_AXES, H_BOTH, "input/trackpad"},
    {C_PAD, F3D_KIND_CLICK, H_BOTH, "input/trackpad/click"},
    {C_PAD, F3D_KIND_TOUCH, H_BOTH, "input/trackpad/touch"},
    {C_MENU, F3D_KIND_CLICK, H_BOTH, "input/menu/click"},
    {0, 0, 0, NULL}};

static const F3dBinding f3d_pico[] = {
    F3D_POSES,
    {C_TRIGGER, F3D_KIND_VALUE, H_BOTH, "input/trigger/value"},
    {C_TRIGGER, F3D_KIND_CLICK, H_BOTH, "input/trigger/click"},
    {C_TRIGGER, F3D_KIND_TOUCH, H_BOTH, "input/trigger/touch"},
    {C_SQUEEZE, F3D_KIND_VALUE, H_BOTH, "input/squeeze/value"},
    {C_SQUEEZE, F3D_KIND_CLICK, H_BOTH, "input/squeeze/click"},
    {C_STICK, F3D_KIND_AXES, H_BOTH, "input/thumbstick"},
    {C_STICK, F3D_KIND_CLICK, H_BOTH, "input/thumbstick/click"},
    {C_STICK, F3D_KIND_TOUCH, H_BOTH, "input/thumbstick/touch"},
    {C_X, F3D_KIND_CLICK, H_LEFT, "input/x/click"},
    {C_X, F3D_KIND_TOUCH, H_LEFT, "input/x/touch"},
    {C_Y, F3D_KIND_CLICK, H_LEFT, "input/y/click"},
    {C_Y, F3D_KIND_TOUCH, H_LEFT, "input/y/touch"},
    {C_A, F3D_KIND_CLICK, H_RIGHT, "input/a/click"},
    {C_A, F3D_KIND_TOUCH, H_RIGHT, "input/a/touch"},
    {C_B, F3D_KIND_CLICK, H_RIGHT, "input/b/click"},
    {C_B, F3D_KIND_TOUCH, H_RIGHT, "input/b/touch"},
    {C_MENU, F3D_KIND_CLICK, H_BOTH, "input/menu/click"},
    {0, 0, 0, NULL}};

static const F3dBinding f3d_hand_interaction[] = {
    {-1, 0, H_BOTH, "input/grip/pose"},
    {-1, 1, H_BOTH, "input/aim/pose"},
    {C_PINCH, F3D_KIND_VALUE, H_BOTH, "input/pinch_ext/value"},
    {C_PINCH, F3D_KIND_CLICK, H_BOTH, "input/pinch_ext/value"},
    {C_SQUEEZE, F3D_KIND_VALUE, H_BOTH, "input/grasp_ext/value"},
    {C_SQUEEZE, F3D_KIND_CLICK, H_BOTH, "input/grasp_ext/value"},
    {0, 0, 0, NULL}};

typedef struct {
  const char *profile;
  const char *extension; /* null for a core profile */
  const F3dBinding *bindings;
} F3dProfile;

static const F3dProfile f3d_profiles[] = {
    {"/interaction_profiles/khr/simple_controller", NULL, f3d_simple},
    {"/interaction_profiles/oculus/touch_controller", NULL, f3d_touch},
    {"/interaction_profiles/valve/index_controller", NULL, f3d_index},
    {"/interaction_profiles/htc/vive_controller", NULL, f3d_vive},
    {"/interaction_profiles/microsoft/motion_controller", NULL, f3d_motion},
    {"/interaction_profiles/bytedance/pico4_controller",
     "XR_BD_controller_interaction", f3d_pico},
    {"/interaction_profiles/meta/touch_controller_plus",
     "XR_META_touch_controller_plus", f3d_touch},
    {"/interaction_profiles/ext/hand_interaction_ext",
     "XR_EXT_hand_interaction", f3d_hand_interaction},
    {NULL, NULL, NULL}};

static XrResult f3d_make_action(F3dXr *xr, const char *name,
                                XrActionType type, XrAction *out) {
  XrActionCreateInfo info = {XR_TYPE_ACTION_CREATE_INFO};
  info.actionType = type;
  snprintf(info.actionName, XR_MAX_ACTION_NAME_SIZE, "%s", name);
  snprintf(info.localizedActionName, XR_MAX_LOCALIZED_ACTION_NAME_SIZE, "%s",
           name);
  info.countSubactionPaths = 2;
  info.subactionPaths = xr->hand_paths;
  return F3D_XR_FN(xr, PFN_xrCreateAction, "xrCreateAction")(
      xr->action_set, &info, out);
}

static XrResult f3d_make_actions(F3dXr *xr) {
  XrActionSetCreateInfo set = {XR_TYPE_ACTION_SET_CREATE_INFO};
  snprintf(set.actionSetName, XR_MAX_ACTION_SET_NAME_SIZE, "f3d");
  snprintf(set.localizedActionSetName, XR_MAX_LOCALIZED_ACTION_SET_NAME_SIZE,
           "flutter3d");
  F3D_CALL(xr, "xrCreateActionSet",
           F3D_XR_FN(xr, PFN_xrCreateActionSet, "xrCreateActionSet")(
               xr->instance, &set, &xr->action_set));
  xr->hand_paths[0] = f3d_path(xr, "/user/hand/left");
  xr->hand_paths[1] = f3d_path(xr, "/user/hand/right");
  F3D_CALL(xr, "xrCreateAction",
           f3d_make_action(xr, "grip_pose", XR_ACTION_TYPE_POSE_INPUT,
                           &xr->grip_action));
  F3D_CALL(xr, "xrCreateAction",
           f3d_make_action(xr, "aim_pose", XR_ACTION_TYPE_POSE_INPUT,
                           &xr->aim_action));
  F3D_CALL(xr, "xrCreateAction",
           f3d_make_action(xr, "haptic", XR_ACTION_TYPE_VIBRATION_OUTPUT,
                           &xr->haptic_action));
  for (int c = 0; c < F3D_XR_CONTROLS; c++) {
    for (int k = 0; k < F3D_KINDS; k++) {
      char name[XR_MAX_ACTION_NAME_SIZE];
      snprintf(name, sizeof(name), "%s_%s", f3d_control_names[c],
               f3d_kind_names[k]);
      F3D_CALL(xr, "xrCreateAction",
               f3d_make_action(xr, name, f3d_kind_types[k],
                               &xr->actions[c][k]));
    }
  }
  PFN_xrSuggestInteractionProfileBindings suggest =
      F3D_XR_FN(xr, PFN_xrSuggestInteractionProfileBindings,
                "xrSuggestInteractionProfileBindings");
  static const char *const sides[2] = {"left", "right"};
  for (const F3dProfile *profile = f3d_profiles; profile->profile != NULL;
       profile++) {
    if (profile->extension != NULL &&
        !f3d_xr_extension_enabled(xr, profile->extension)) {
      continue;
    }
    XrActionSuggestedBinding bindings[96];
    uint32_t count = 0;
    for (const F3dBinding *b = profile->bindings; b->path != NULL; b++) {
      for (int side = 0; side < 2 && count < 96; side++) {
        if (!(b->hands & (1 << side))) continue;
        char path[XR_MAX_PATH_LENGTH];
        snprintf(path, sizeof(path), "/user/hand/%s/%s", sides[side],
                 b->path);
        XrAction action = b->control >= 0 ? xr->actions[b->control][b->kind]
                          : b->kind == 0  ? xr->grip_action
                          : b->kind == 1  ? xr->aim_action
                                          : xr->haptic_action;
        bindings[count].action = action;
        bindings[count].binding = f3d_path(xr, path);
        count++;
      }
    }
    XrInteractionProfileSuggestedBinding suggested = {
        XR_TYPE_INTERACTION_PROFILE_SUGGESTED_BINDING};
    suggested.interactionProfile = f3d_path(xr, profile->profile);
    suggested.countSuggestedBindings = count;
    suggested.suggestedBindings = bindings;
    /* A profile the runtime does not know is refused; the others stand. */
    suggest(xr->instance, &suggested);
  }
  for (int side = 0; side < 2; side++) {
    XrActionSpaceCreateInfo space = {XR_TYPE_ACTION_SPACE_CREATE_INFO};
    space.subactionPath = xr->hand_paths[side];
    space.poseInActionSpace = f3d_identity();
    PFN_xrCreateActionSpace create_space =
        F3D_XR_FN(xr, PFN_xrCreateActionSpace, "xrCreateActionSpace");
    space.action = xr->grip_action;
    F3D_CALL(xr, "xrCreateActionSpace",
             create_space(xr->session, &space, &xr->grip_spaces[side]));
    space.action = xr->aim_action;
    F3D_CALL(xr, "xrCreateActionSpace",
             create_space(xr->session, &space, &xr->aim_spaces[side]));
  }
  XrSessionActionSetsAttachInfo attach = {
      XR_TYPE_SESSION_ACTION_SETS_ATTACH_INFO};
  attach.countActionSets = 1;
  attach.actionSets = &xr->action_set;
  F3D_CALL(xr, "xrAttachSessionActionSets",
           F3D_XR_FN(xr, PFN_xrAttachSessionActionSets,
                     "xrAttachSessionActionSets")(xr->session, &attach));
  return XR_SUCCESS;
}

static void f3d_session_facts(F3dXr *xr, F3dXrSystem *out);

int32_t f3d_xr_create_session(F3dXr *xr, int32_t space, int32_t blend_mode,
                              int32_t hands, int32_t passthrough,
                              float refresh_rate, F3dXrSystem *facts) {
  (void)blend_mode;
  XrGraphicsBindingVulkan2KHR binding = {XR_TYPE_GRAPHICS_BINDING_VULKAN2_KHR};
  binding.instance = xr->vk_instance;
  binding.physicalDevice = xr->vk_physical;
  binding.device = xr->vk_device;
  binding.queueFamilyIndex = xr->vk_family;
  binding.queueIndex = 0;
  XrSessionCreateInfo info = {XR_TYPE_SESSION_CREATE_INFO};
  info.next = &binding;
  info.systemId = xr->system;
  F3D_CALL(xr, "xrCreateSession",
           F3D_XR_FN(xr, PFN_xrCreateSession, "xrCreateSession")(
               xr->instance, &info, &xr->session));
  facts->formats = 0;
  facts->spaces = 0;
  facts->refresh_rate_count = 0;
  f3d_session_facts(xr, facts);
  if (!(facts->spaces & (1 << space))) {
    xr->last_call = "xrEnumerateReferenceSpaces";
    return XR_ERROR_REFERENCE_SPACE_UNSUPPORTED;
  }
  F3D_CALL(xr, "xrCreateReferenceSpace",
           f3d_reference_space(xr, f3d_space_type(space), &xr->space));
  F3D_CALL(xr, "xrCreateReferenceSpace",
           f3d_reference_space(xr, XR_REFERENCE_SPACE_TYPE_VIEW,
                               &xr->view_space));
  XrResult made = f3d_make_actions(xr);
  if (XR_FAILED(made)) return made;

  if (hands &&
      f3d_xr_extension_enabled(xr, XR_EXT_HAND_TRACKING_EXTENSION_NAME)) {
    PFN_xrCreateHandTrackerEXT create = F3D_XR_FN(
        xr, PFN_xrCreateHandTrackerEXT, "xrCreateHandTrackerEXT");
    for (int side = 0; side < 2 && create != NULL; side++) {
      XrHandTrackerCreateInfoEXT tracker = {
          XR_TYPE_HAND_TRACKER_CREATE_INFO_EXT};
      tracker.hand = side == 0 ? XR_HAND_LEFT_EXT : XR_HAND_RIGHT_EXT;
      tracker.handJointSet = XR_HAND_JOINT_SET_DEFAULT_EXT;
      F3D_CALL(xr, "xrCreateHandTrackerEXT",
               create(xr->session, &tracker, &xr->hand_trackers[side]));
    }
    xr->hands_on = 1;
  }
  if (passthrough &&
      f3d_xr_extension_enabled(xr, XR_FB_PASSTHROUGH_EXTENSION_NAME)) {
    XrPassthroughCreateInfoFB create = {XR_TYPE_PASSTHROUGH_CREATE_INFO_FB};
    create.flags = XR_PASSTHROUGH_IS_RUNNING_AT_CREATION_BIT_FB;
    F3D_CALL(xr, "xrCreatePassthroughFB",
             F3D_XR_FN(xr, PFN_xrCreatePassthroughFB, "xrCreatePassthroughFB")(
                 xr->session, &create, &xr->passthrough));
    XrPassthroughLayerCreateInfoFB layer = {
        XR_TYPE_PASSTHROUGH_LAYER_CREATE_INFO_FB};
    layer.passthrough = xr->passthrough;
    layer.flags = XR_PASSTHROUGH_IS_RUNNING_AT_CREATION_BIT_FB;
    layer.purpose = XR_PASSTHROUGH_LAYER_PURPOSE_RECONSTRUCTION_FB;
    F3D_CALL(xr, "xrCreatePassthroughLayerFB",
             F3D_XR_FN(xr, PFN_xrCreatePassthroughLayerFB,
                       "xrCreatePassthroughLayerFB")(xr->session, &layer,
                                                     &xr->passthrough_layer));
  }
  if (refresh_rate > 0.0f &&
      f3d_xr_extension_enabled(xr, XR_FB_DISPLAY_REFRESH_RATE_EXTENSION_NAME)) {
    PFN_xrRequestDisplayRefreshRateFB request =
        F3D_XR_FN(xr, PFN_xrRequestDisplayRefreshRateFB,
                  "xrRequestDisplayRefreshRateFB");
    if (request != NULL) request(xr->session, refresh_rate);
  }
  return XR_SUCCESS;
}

/* Fills the rest of [out] that needs a session to ask: the swapchain
 * formats, the reference spaces and the refresh rates. */
static void f3d_session_facts(F3dXr *xr, F3dXrSystem *out) {
  int64_t formats[64];
  uint32_t count = 0;
  PFN_xrEnumerateSwapchainFormats enumerate = F3D_XR_FN(
      xr, PFN_xrEnumerateSwapchainFormats, "xrEnumerateSwapchainFormats");
  if (enumerate != NULL &&
      XR_SUCCEEDED(enumerate(xr->session, 64, &count, formats))) {
    for (uint32_t i = 0; i < count; i++) out->formats |= f3d_format_bit(formats[i]);
  }
  XrReferenceSpaceType spaces[16];
  count = 0;
  PFN_xrEnumerateReferenceSpaces reference = F3D_XR_FN(
      xr, PFN_xrEnumerateReferenceSpaces, "xrEnumerateReferenceSpaces");
  if (reference != NULL &&
      XR_SUCCEEDED(reference(xr->session, 16, &count, spaces))) {
    for (uint32_t i = 0; i < count; i++) {
      for (int32_t s = 0; s <= F3D_XR_SPACE_UNBOUNDED; s++) {
        if (spaces[i] == f3d_space_type(s)) out->spaces |= 1 << s;
      }
    }
  }
  PFN_xrEnumerateDisplayRefreshRatesFB rates =
      F3D_XR_FN(xr, PFN_xrEnumerateDisplayRefreshRatesFB,
                "xrEnumerateDisplayRefreshRatesFB");
  if (rates != NULL &&
      f3d_xr_extension_enabled(xr, XR_FB_DISPLAY_REFRESH_RATE_EXTENSION_NAME)) {
    uint32_t n = 0;
    if (XR_SUCCEEDED(rates(xr->session, F3D_XR_MAX_RATES, &n,
                           out->refresh_rates))) {
      out->refresh_rate_count = (int32_t)n;
    }
  }
}

int32_t f3d_xr_poll_event(F3dXr *xr, int32_t *kind, int32_t *state,
                          float *rate) {
  XrEventDataBuffer event = {XR_TYPE_EVENT_DATA_BUFFER};
  XrResult result = F3D_XR_FN(xr, PFN_xrPollEvent, "xrPollEvent")(
      xr->instance, &event);
  if (result == XR_EVENT_UNAVAILABLE) return 0;
  if (XR_FAILED(result)) {
    xr->last_call = "xrPollEvent";
    return result;
  }
  *state = 0;
  *rate = 0.0f;
  switch (event.type) {
    case XR_TYPE_EVENT_DATA_SESSION_STATE_CHANGED:
      *kind = F3D_XR_EVENT_STATE;
      *state = (int32_t)((XrEventDataSessionStateChanged *)&event)->state;
      break;
    case XR_TYPE_EVENT_DATA_INSTANCE_LOSS_PENDING:
      *kind = F3D_XR_EVENT_INSTANCE_LOSS;
      break;
    case XR_TYPE_EVENT_DATA_INTERACTION_PROFILE_CHANGED:
      *kind = F3D_XR_EVENT_PROFILE;
      break;
    case XR_TYPE_EVENT_DATA_REFERENCE_SPACE_CHANGE_PENDING:
      *kind = F3D_XR_EVENT_SPACE;
      break;
    case XR_TYPE_EVENT_DATA_DISPLAY_REFRESH_RATE_CHANGED_FB:
      *kind = F3D_XR_EVENT_RATE;
      *rate = ((XrEventDataDisplayRefreshRateChangedFB *)&event)->toDisplayRefreshRate;
      break;
    default:
      *kind = F3D_XR_EVENT_OTHER;
      break;
  }
  return 1;
}

int32_t f3d_xr_begin_session(F3dXr *xr) {
  XrSessionBeginInfo info = {XR_TYPE_SESSION_BEGIN_INFO};
  info.primaryViewConfigurationType = xr->view_type;
  F3D_CALL(xr, "xrBeginSession",
           F3D_XR_FN(xr, PFN_xrBeginSession, "xrBeginSession")(xr->session,
                                                               &info));
  return XR_SUCCESS;
}

int32_t f3d_xr_request_exit(F3dXr *xr) {
  F3D_CALL(xr, "xrRequestExitSession",
           F3D_XR_FN(xr, PFN_xrRequestExitSession, "xrRequestExitSession")(
               xr->session));
  return XR_SUCCESS;
}

int32_t f3d_xr_end_session(F3dXr *xr) {
  F3D_CALL(xr, "xrEndSession",
           F3D_XR_FN(xr, PFN_xrEndSession, "xrEndSession")(xr->session));
  return XR_SUCCESS;
}

/* ------------------------------------------------------------------------
 * The frame thread: `xrWaitFrame` blocks for the runtime's pace, so it runs
 * here and not on the isolate that asked.
 * ---------------------------------------------------------------------- */

static void f3d_frame_step(F3dXr *xr) {
  XrFrameWaitInfo wait = {XR_TYPE_FRAME_WAIT_INFO};
  xr->frame_state.type = XR_TYPE_FRAME_STATE;
  xr->frame_state.next = NULL;
  XrResult result = F3D_XR_FN(xr, PFN_xrWaitFrame, "xrWaitFrame")(
      xr->session, &wait, &xr->frame_state);
  if (XR_SUCCEEDED(result)) {
    XrFrameBeginInfo begin = {XR_TYPE_FRAME_BEGIN_INFO};
    result = F3D_XR_FN(xr, PFN_xrBeginFrame, "xrBeginFrame")(xr->session,
                                                            &begin);
    if (XR_FAILED(result)) xr->last_call = "xrBeginFrame";
  } else {
    xr->last_call = "xrWaitFrame";
  }
  xr->frame_result = result;
  F3dXrFrameReady ready = xr->ready;
  if (ready != NULL) ready(result);
}

#ifdef _WIN32
static DWORD WINAPI f3d_frame_thread(LPVOID argument) {
  F3dXr *xr = (F3dXr *)argument;
  for (;;) {
    WaitForSingleObject(xr->wake, INFINITE);
    if (xr->thread_quit) return 0;
    f3d_frame_step(xr);
  }
}
#else
static void *f3d_frame_thread(void *argument) {
  F3dXr *xr = (F3dXr *)argument;
  pthread_mutex_lock(&xr->mutex);
  for (;;) {
    while (!xr->wait_asked && !xr->thread_quit) {
      pthread_cond_wait(&xr->wake, &xr->mutex);
    }
    if (xr->thread_quit) break;
    xr->wait_asked = 0;
    pthread_mutex_unlock(&xr->mutex);
    f3d_frame_step(xr);
    pthread_mutex_lock(&xr->mutex);
  }
  pthread_mutex_unlock(&xr->mutex);
  return NULL;
}
#endif

int32_t f3d_xr_wait_frame(F3dXr *xr, F3dXrFrameReady ready) {
  xr->ready = ready;
  if (!xr->thread_live) {
#ifdef _WIN32
    xr->wake = CreateEventA(NULL, FALSE, FALSE, NULL);
    xr->thread = CreateThread(NULL, 0, f3d_frame_thread, xr, 0, NULL);
    if (xr->thread == NULL) return XR_ERROR_RUNTIME_FAILURE;
#else
    pthread_mutex_init(&xr->mutex, NULL);
    pthread_cond_init(&xr->wake, NULL);
    if (pthread_create(&xr->thread, NULL, f3d_frame_thread, xr) != 0) {
      return XR_ERROR_RUNTIME_FAILURE;
    }
#endif
    xr->thread_live = 1;
  }
#ifdef _WIN32
  SetEvent(xr->wake);
#else
  pthread_mutex_lock(&xr->mutex);
  xr->wait_asked = 1;
  pthread_cond_signal(&xr->wake);
  pthread_mutex_unlock(&xr->mutex);
#endif
  return XR_SUCCESS;
}

static void f3d_pose_out(const XrPosef *pose, int32_t valid, F3dXrPose *out) {
  out->px = pose->position.x;
  out->py = pose->position.y;
  out->pz = pose->position.z;
  out->qx = pose->orientation.x;
  out->qy = pose->orientation.y;
  out->qz = pose->orientation.z;
  out->qw = pose->orientation.w;
  out->valid = valid;
}

static void f3d_locate_space(F3dXr *xr, XrSpace space, XrTime time,
                             F3dXrPose *out) {
  XrSpaceLocation location = {XR_TYPE_SPACE_LOCATION};
  memset(out, 0, sizeof(*out));
  if (space == XR_NULL_HANDLE) return;
  if (XR_FAILED(F3D_XR_FN(xr, PFN_xrLocateSpace, "xrLocateSpace")(
          space, xr->space, time, &location))) {
    return;
  }
  const XrSpaceLocationFlags both = XR_SPACE_LOCATION_POSITION_VALID_BIT |
                                    XR_SPACE_LOCATION_ORIENTATION_VALID_BIT;
  f3d_pose_out(&location.pose, (location.locationFlags & both) == both, out);
}

static void f3d_read_controls(F3dXr *xr, int side, F3dXrHand *hand) {
  PFN_xrGetActionStateFloat get_float =
      F3D_XR_FN(xr, PFN_xrGetActionStateFloat, "xrGetActionStateFloat");
  PFN_xrGetActionStateBoolean get_bool =
      F3D_XR_FN(xr, PFN_xrGetActionStateBoolean, "xrGetActionStateBoolean");
  PFN_xrGetActionStateVector2f get_axes =
      F3D_XR_FN(xr, PFN_xrGetActionStateVector2f, "xrGetActionStateVector2f");
  for (int c = 0; c < F3D_XR_CONTROLS; c++) {
    XrActionStateGetInfo get = {XR_TYPE_ACTION_STATE_GET_INFO};
    get.subactionPath = xr->hand_paths[side];
    F3dXrControl *control = &hand->controls[c];
    memset(control, 0, sizeof(*control));
    XrActionStateFloat value = {XR_TYPE_ACTION_STATE_FLOAT};
    get.action = xr->actions[c][F3D_KIND_VALUE];
    if (XR_SUCCEEDED(get_float(xr->session, &get, &value)) &&
        value.isActive) {
      control->value = value.currentState;
    }
    XrActionStateBoolean click = {XR_TYPE_ACTION_STATE_BOOLEAN};
    get.action = xr->actions[c][F3D_KIND_CLICK];
    if (XR_SUCCEEDED(get_bool(xr->session, &get, &click)) && click.isActive) {
      control->pressed = click.currentState ? 1 : 0;
    }
    XrActionStateBoolean touch = {XR_TYPE_ACTION_STATE_BOOLEAN};
    get.action = xr->actions[c][F3D_KIND_TOUCH];
    if (XR_SUCCEEDED(get_bool(xr->session, &get, &touch)) && touch.isActive) {
      control->touched = touch.currentState ? 1 : 0;
    }
    XrActionStateVector2f axes = {XR_TYPE_ACTION_STATE_VECTOR2F};
    get.action = xr->actions[c][F3D_KIND_AXES];
    if (XR_SUCCEEDED(get_axes(xr->session, &get, &axes)) && axes.isActive) {
      control->x = axes.currentState.x;
      control->y = axes.currentState.y;
    }
  }
}

int32_t f3d_xr_locate(F3dXr *xr, F3dXrFrame *out) {
  memset(out, 0, sizeof(*out));
  if (XR_FAILED(xr->frame_result)) return xr->frame_result;
  const XrTime time = xr->frame_state.predictedDisplayTime;
  out->display_time = time;
  out->period = xr->frame_state.predictedDisplayPeriod;
  out->should_render = xr->frame_state.shouldRender ? 1 : 0;

  XrViewLocateInfo locate = {XR_TYPE_VIEW_LOCATE_INFO};
  locate.viewConfigurationType = xr->view_type;
  locate.displayTime = time;
  locate.space = xr->space;
  XrViewState view_state = {XR_TYPE_VIEW_STATE};
  XrView views[F3D_XR_MAX_VIEWS] = {{XR_TYPE_VIEW}, {XR_TYPE_VIEW}};
  uint32_t count = 0;
  F3D_CALL(xr, "xrLocateViews",
           F3D_XR_FN(xr, PFN_xrLocateViews, "xrLocateViews")(
               xr->session, &locate, &view_state, F3D_XR_MAX_VIEWS, &count,
               views));
  out->view_count = (int32_t)count;
  for (uint32_t i = 0; i < count; i++) {
    f3d_pose_out(&views[i].pose, 1, &out->view_poses[i]);
    out->view_fovs[i].left = views[i].fov.angleLeft;
    out->view_fovs[i].right = views[i].fov.angleRight;
    out->view_fovs[i].up = views[i].fov.angleUp;
    out->view_fovs[i].down = views[i].fov.angleDown;
  }
  f3d_locate_space(xr, xr->view_space, time, &out->head);

  XrActiveActionSet active = {xr->action_set, XR_NULL_PATH};
  XrActionsSyncInfo sync = {XR_TYPE_ACTIONS_SYNC_INFO};
  sync.countActiveActionSets = 1;
  sync.activeActionSets = &active;
  /* Not focused: the actions read inactive, which is the truth. */
  F3D_XR_FN(xr, PFN_xrSyncActions, "xrSyncActions")(xr->session, &sync);

  PFN_xrGetCurrentInteractionProfile current = F3D_XR_FN(
      xr, PFN_xrGetCurrentInteractionProfile, "xrGetCurrentInteractionProfile");
  PFN_xrPathToString to_string =
      F3D_XR_FN(xr, PFN_xrPathToString, "xrPathToString");
  PFN_xrLocateHandJointsEXT joints = F3D_XR_FN(
      xr, PFN_xrLocateHandJointsEXT, "xrLocateHandJointsEXT");
  for (int side = 0; side < 2; side++) {
    F3dXrHand *hand = &out->hands[side];
    XrInteractionProfileState profile = {XR_TYPE_INTERACTION_PROFILE_STATE};
    if (XR_SUCCEEDED(current(xr->session, xr->hand_paths[side], &profile)) &&
        profile.interactionProfile != XR_NULL_PATH) {
      char text[XR_MAX_PATH_LENGTH];
      uint32_t length = 0;
      if (XR_SUCCEEDED(to_string(xr->instance, profile.interactionProfile,
                                 sizeof(text), &length, text))) {
        const char *last = strrchr(text, '/');
        snprintf(hand->profile, sizeof(hand->profile), "%s",
                 last == NULL ? text : last + 1);
      }
    }
    f3d_locate_space(xr, xr->grip_spaces[side], time, &hand->grip);
    f3d_locate_space(xr, xr->aim_spaces[side], time, &hand->aim);
    f3d_read_controls(xr, side, hand);
    if (xr->hands_on && joints != NULL &&
        xr->hand_trackers[side] != XR_NULL_HANDLE) {
      XrHandJointsLocateInfoEXT info = {XR_TYPE_HAND_JOINTS_LOCATE_INFO_EXT};
      info.baseSpace = xr->space;
      info.time = time;
      XrHandJointLocationEXT located[F3D_XR_JOINTS];
      XrHandJointLocationsEXT locations = {XR_TYPE_HAND_JOINT_LOCATIONS_EXT};
      locations.jointCount = F3D_XR_JOINTS;
      locations.jointLocations = located;
      if (XR_SUCCEEDED(joints(xr->hand_trackers[side], &info, &locations)) &&
          locations.isActive) {
        hand->tracked = 1;
        const XrSpaceLocationFlags both =
            XR_SPACE_LOCATION_POSITION_VALID_BIT |
            XR_SPACE_LOCATION_ORIENTATION_VALID_BIT;
        for (int j = 0; j < F3D_XR_JOINTS; j++) {
          f3d_pose_out(&located[j].pose,
                       (located[j].locationFlags & both) == both,
                       &hand->joints[j]);
        }
      }
    }
  }
  return XR_SUCCESS;
}

static XrPosef f3d_pose_in(const F3dXrPose *pose) {
  XrPosef out;
  out.position.x = pose->px;
  out.position.y = pose->py;
  out.position.z = pose->pz;
  out.orientation.x = pose->qx;
  out.orientation.y = pose->qy;
  out.orientation.z = pose->qz;
  out.orientation.w = pose->qw;
  return out;
}

#define F3D_MAX_LAYERS 16

int32_t f3d_xr_end_frame(F3dXr *xr, int64_t display_time, int32_t blend_mode,
                         const F3dXrLayer *layers, int32_t count) {
  XrCompositionLayerProjection projections[F3D_MAX_LAYERS];
  XrCompositionLayerProjectionView views[F3D_MAX_LAYERS][F3D_XR_MAX_VIEWS];
  XrCompositionLayerQuad quads[F3D_MAX_LAYERS];
  XrCompositionLayerCylinderKHR cylinders[F3D_MAX_LAYERS];
  XrCompositionLayerPassthroughFB passthroughs[F3D_MAX_LAYERS];
  const XrCompositionLayerBaseHeader *headers[F3D_MAX_LAYERS];
  uint32_t used = 0;
  const int32_t under_passthrough = count > 0 &&
                                    layers[0].kind == F3D_XR_LAYER_PASSTHROUGH;
  for (int32_t i = 0; i < count && i < F3D_MAX_LAYERS; i++) {
    const F3dXrLayer *layer = &layers[i];
    const int32_t sc = layer->swapchain;
    const int32_t chain_ok = sc >= 0 && sc < F3D_MAX_SWAPCHAINS &&
                             xr->swapchains[sc].live;
    switch (layer->kind) {
      case F3D_XR_LAYER_PROJECTION: {
        if (!chain_ok) continue;
        XrCompositionLayerProjection *p = &projections[i];
        memset(p, 0, sizeof(*p));
        p->type = XR_TYPE_COMPOSITION_LAYER_PROJECTION;
        p->space = xr->space;
        if (under_passthrough) {
          p->layerFlags = XR_COMPOSITION_LAYER_BLEND_TEXTURE_SOURCE_ALPHA_BIT |
                          XR_COMPOSITION_LAYER_UNPREMULTIPLIED_ALPHA_BIT;
        }
        int32_t n = layer->view_count;
        if (n > F3D_XR_MAX_VIEWS) n = F3D_XR_MAX_VIEWS;
        for (int32_t v = 0; v < n; v++) {
          XrCompositionLayerProjectionView *view = &views[i][v];
          memset(view, 0, sizeof(*view));
          view->type = XR_TYPE_COMPOSITION_LAYER_PROJECTION_VIEW;
          view->pose = f3d_pose_in(&layer->view_poses[v]);
          view->fov.angleLeft = layer->view_fovs[v].left;
          view->fov.angleRight = layer->view_fovs[v].right;
          view->fov.angleUp = layer->view_fovs[v].up;
          view->fov.angleDown = layer->view_fovs[v].down;
          view->subImage.swapchain = xr->swapchains[sc].handle;
          view->subImage.imageRect.extent.width = layer->width;
          view->subImage.imageRect.extent.height = layer->height;
          view->subImage.imageArrayIndex = (uint32_t)v;
        }
        p->viewCount = (uint32_t)n;
        p->views = views[i];
        headers[used++] = (const XrCompositionLayerBaseHeader *)p;
        break;
      }
      case F3D_XR_LAYER_QUAD: {
        if (!chain_ok) continue;
        XrCompositionLayerQuad *q = &quads[i];
        memset(q, 0, sizeof(*q));
        q->type = XR_TYPE_COMPOSITION_LAYER_QUAD;
        q->layerFlags = XR_COMPOSITION_LAYER_BLEND_TEXTURE_SOURCE_ALPHA_BIT;
        q->space = xr->space;
        q->eyeVisibility = XR_EYE_VISIBILITY_BOTH;
        q->subImage.swapchain = xr->swapchains[sc].handle;
        q->subImage.imageRect.extent.width = xr->swapchains[sc].width;
        q->subImage.imageRect.extent.height = xr->swapchains[sc].height;
        q->pose = f3d_pose_in(&layer->pose);
        q->size.width = layer->size_x;
        q->size.height = layer->size_y;
        headers[used++] = (const XrCompositionLayerBaseHeader *)q;
        break;
      }
      case F3D_XR_LAYER_CYLINDER: {
        if (!chain_ok ||
            !f3d_xr_extension_enabled(
                xr, XR_KHR_COMPOSITION_LAYER_CYLINDER_EXTENSION_NAME)) {
          continue;
        }
        XrCompositionLayerCylinderKHR *c = &cylinders[i];
        memset(c, 0, sizeof(*c));
        c->type = XR_TYPE_COMPOSITION_LAYER_CYLINDER_KHR;
        c->layerFlags = XR_COMPOSITION_LAYER_BLEND_TEXTURE_SOURCE_ALPHA_BIT;
        c->space = xr->space;
        c->eyeVisibility = XR_EYE_VISIBILITY_BOTH;
        c->subImage.swapchain = xr->swapchains[sc].handle;
        c->subImage.imageRect.extent.width = xr->swapchains[sc].width;
        c->subImage.imageRect.extent.height = xr->swapchains[sc].height;
        c->pose = f3d_pose_in(&layer->pose);
        c->radius = layer->radius;
        c->centralAngle = layer->central_angle;
        c->aspectRatio = layer->size_y > 0.0f
                             ? layer->radius * layer->central_angle /
                                   layer->size_y
                             : 1.0f;
        headers[used++] = (const XrCompositionLayerBaseHeader *)c;
        break;
      }
      case F3D_XR_LAYER_PASSTHROUGH: {
        if (xr->passthrough_layer == XR_NULL_HANDLE) continue;
        XrCompositionLayerPassthroughFB *t = &passthroughs[i];
        memset(t, 0, sizeof(*t));
        t->type = XR_TYPE_COMPOSITION_LAYER_PASSTHROUGH_FB;
        t->layerHandle = xr->passthrough_layer;
        headers[used++] = (const XrCompositionLayerBaseHeader *)t;
        break;
      }
      default:
        break;
    }
  }
  XrFrameEndInfo end = {XR_TYPE_FRAME_END_INFO};
  end.displayTime = display_time;
  end.environmentBlendMode = (XrEnvironmentBlendMode)blend_mode;
  end.layerCount = used;
  end.layers = headers;
  F3D_CALL(xr, "xrEndFrame",
           F3D_XR_FN(xr, PFN_xrEndFrame, "xrEndFrame")(xr->session, &end));
  return XR_SUCCESS;
}

/* ------------------------------------------------------------------------
 * Swapchains, and the copy into their images.
 * ---------------------------------------------------------------------- */

static int32_t f3d_memory_type(F3dXr *xr, uint32_t bits,
                               VkMemoryPropertyFlags wanted) {
  VkPhysicalDeviceMemoryProperties memory;
  xr->vkGetPhysicalDeviceMemoryProperties(xr->vk_physical, &memory);
  for (uint32_t i = 0; i < memory.memoryTypeCount; i++) {
    if ((bits & (1u << i)) &&
        (memory.memoryTypes[i].propertyFlags & wanted) == wanted) {
      return (int32_t)i;
    }
  }
  return -1;
}

int32_t f3d_xr_create_swapchain(F3dXr *xr, int32_t width, int32_t height,
                                int32_t array_size, int32_t format,
                                int32_t *image_count) {
  int32_t id = -1;
  for (int32_t i = 0; i < F3D_MAX_SWAPCHAINS; i++) {
    if (!xr->swapchains[i].live) {
      id = i;
      break;
    }
  }
  if (id < 0) {
    xr->last_call = "f3d_xr_create_swapchain (too many)";
    return XR_ERROR_LIMIT_REACHED;
  }
  F3dSwapchain *chain = &xr->swapchains[id];
  memset(chain, 0, sizeof(*chain));
  XrSwapchainCreateInfo info = {XR_TYPE_SWAPCHAIN_CREATE_INFO};
  info.usageFlags = XR_SWAPCHAIN_USAGE_COLOR_ATTACHMENT_BIT |
                    XR_SWAPCHAIN_USAGE_TRANSFER_DST_BIT;
  info.format = f3d_vk_format(format);
  info.sampleCount = 1;
  info.width = (uint32_t)width;
  info.height = (uint32_t)height;
  info.faceCount = 1;
  info.arraySize = (uint32_t)array_size;
  info.mipCount = 1;
  F3D_CALL(xr, "xrCreateSwapchain",
           F3D_XR_FN(xr, PFN_xrCreateSwapchain, "xrCreateSwapchain")(
               xr->session, &info, &chain->handle));
  XrSwapchainImageVulkan2KHR images[F3D_MAX_IMAGES];
  for (int i = 0; i < F3D_MAX_IMAGES; i++) {
    memset(&images[i], 0, sizeof(images[i]));
    images[i].type = XR_TYPE_SWAPCHAIN_IMAGE_VULKAN2_KHR;
  }
  uint32_t count = 0;
  F3D_CALL(xr, "xrEnumerateSwapchainImages",
           F3D_XR_FN(xr, PFN_xrEnumerateSwapchainImages,
                     "xrEnumerateSwapchainImages")(
               chain->handle, F3D_MAX_IMAGES, &count,
               (XrSwapchainImageBaseHeader *)images));
  for (uint32_t i = 0; i < count; i++) chain->images[i] = images[i].image;
  chain->image_count = count;
  chain->width = width;
  chain->height = height;
  chain->layers = array_size;

  chain->staging_size = (VkDeviceSize)width * (VkDeviceSize)height * 4;
  VkBufferCreateInfo buffer = {VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO};
  buffer.size = chain->staging_size;
  buffer.usage = VK_BUFFER_USAGE_TRANSFER_SRC_BIT;
  buffer.sharingMode = VK_SHARING_MODE_EXCLUSIVE;
  if (xr->vkCreateBuffer(xr->vk_device, &buffer, NULL, &chain->staging) !=
      VK_SUCCESS) {
    xr->last_call = "vkCreateBuffer";
    return XR_ERROR_RUNTIME_FAILURE;
  }
  VkMemoryRequirements needs;
  xr->vkGetBufferMemoryRequirements(xr->vk_device, chain->staging, &needs);
  const int32_t type = f3d_memory_type(
      xr, needs.memoryTypeBits,
      VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT |
          VK_MEMORY_PROPERTY_HOST_COHERENT_BIT);
  VkMemoryAllocateInfo allocate = {VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO};
  allocate.allocationSize = needs.size;
  allocate.memoryTypeIndex = (uint32_t)type;
  if (type < 0 ||
      xr->vkAllocateMemory(xr->vk_device, &allocate, NULL,
                           &chain->staging_memory) != VK_SUCCESS ||
      xr->vkBindBufferMemory(xr->vk_device, chain->staging,
                             chain->staging_memory, 0) != VK_SUCCESS ||
      xr->vkMapMemory(xr->vk_device, chain->staging_memory, 0,
                      chain->staging_size, 0,
                      &chain->staging_mapped) != VK_SUCCESS) {
    xr->last_call = "vkAllocateMemory";
    return XR_ERROR_RUNTIME_FAILURE;
  }
  chain->live = 1;
  *image_count = (int32_t)count;
  return id;
}

static F3dSwapchain *f3d_chain(F3dXr *xr, int32_t swapchain) {
  if (swapchain < 0 || swapchain >= F3D_MAX_SWAPCHAINS) return NULL;
  F3dSwapchain *chain = &xr->swapchains[swapchain];
  return chain->live ? chain : NULL;
}

int32_t f3d_xr_acquire(F3dXr *xr, int32_t swapchain) {
  F3dSwapchain *chain = f3d_chain(xr, swapchain);
  if (chain == NULL) return XR_ERROR_HANDLE_INVALID;
  uint32_t index = 0;
  XrSwapchainImageAcquireInfo acquire = {XR_TYPE_SWAPCHAIN_IMAGE_ACQUIRE_INFO};
  F3D_CALL(xr, "xrAcquireSwapchainImage",
           F3D_XR_FN(xr, PFN_xrAcquireSwapchainImage,
                     "xrAcquireSwapchainImage")(chain->handle, &acquire,
                                                &index));
  XrSwapchainImageWaitInfo wait = {XR_TYPE_SWAPCHAIN_IMAGE_WAIT_INFO};
  wait.timeout = XR_INFINITE_DURATION;
  F3D_CALL(xr, "xrWaitSwapchainImage",
           F3D_XR_FN(xr, PFN_xrWaitSwapchainImage, "xrWaitSwapchainImage")(
               chain->handle, &wait));
  return (int32_t)index;
}

int32_t f3d_xr_write(F3dXr *xr, int32_t swapchain, int32_t image,
                     int32_t layer, const uint8_t *texels, int64_t length) {
  F3dSwapchain *chain = f3d_chain(xr, swapchain);
  if (chain == NULL || image < 0 || (uint32_t)image >= chain->image_count ||
      layer < 0 || layer >= chain->layers) {
    xr->last_call = "f3d_xr_write";
    return XR_ERROR_VALIDATION_FAILURE;
  }
  const VkDeviceSize size =
      (VkDeviceSize)length < chain->staging_size ? (VkDeviceSize)length
                                                 : chain->staging_size;
  memcpy(chain->staging_mapped, texels, (size_t)size);

  xr->vkResetCommandBuffer(xr->vk_commands, 0);
  VkCommandBufferBeginInfo begin = {
      VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO};
  begin.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
  xr->vkBeginCommandBuffer(xr->vk_commands, &begin);
  VkImageMemoryBarrier barrier = {VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER};
  barrier.srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
  barrier.dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
  barrier.image = chain->images[image];
  barrier.subresourceRange.aspectMask = VK_IMAGE_ASPECT_COLOR_BIT;
  barrier.subresourceRange.levelCount = 1;
  barrier.subresourceRange.baseArrayLayer = (uint32_t)layer;
  barrier.subresourceRange.layerCount = 1;
  barrier.oldLayout = VK_IMAGE_LAYOUT_UNDEFINED;
  barrier.newLayout = VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL;
  barrier.srcAccessMask = 0;
  barrier.dstAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT;
  xr->vkCmdPipelineBarrier(xr->vk_commands, VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT,
                           VK_PIPELINE_STAGE_TRANSFER_BIT, 0, 0, NULL, 0, NULL,
                           1, &barrier);
  VkBufferImageCopy region;
  memset(&region, 0, sizeof(region));
  region.imageSubresource.aspectMask = VK_IMAGE_ASPECT_COLOR_BIT;
  region.imageSubresource.baseArrayLayer = (uint32_t)layer;
  region.imageSubresource.layerCount = 1;
  region.imageExtent.width = (uint32_t)chain->width;
  region.imageExtent.height = (uint32_t)chain->height;
  region.imageExtent.depth = 1;
  xr->vkCmdCopyBufferToImage(xr->vk_commands, chain->staging,
                             chain->images[image],
                             VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1, &region);
  /* The runtime takes a color-attachment image back on release. */
  barrier.oldLayout = VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL;
  barrier.newLayout = VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL;
  barrier.srcAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT;
  barrier.dstAccessMask = VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT;
  xr->vkCmdPipelineBarrier(xr->vk_commands, VK_PIPELINE_STAGE_TRANSFER_BIT,
                           VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT, 0, 0,
                           NULL, 0, NULL, 1, &barrier);
  xr->vkEndCommandBuffer(xr->vk_commands);
  VkSubmitInfo submit = {VK_STRUCTURE_TYPE_SUBMIT_INFO};
  submit.commandBufferCount = 1;
  submit.pCommandBuffers = &xr->vk_commands;
  xr->vkResetFences(xr->vk_device, 1, &xr->vk_fence);
  if (xr->vkQueueSubmit(xr->vk_queue, 1, &submit, xr->vk_fence) !=
      VK_SUCCESS) {
    xr->last_call = "vkQueueSubmit";
    return XR_ERROR_RUNTIME_FAILURE;
  }
  xr->vkWaitForFences(xr->vk_device, 1, &xr->vk_fence, VK_TRUE, UINT64_MAX);
  return XR_SUCCESS;
}

int32_t f3d_xr_release(F3dXr *xr, int32_t swapchain) {
  F3dSwapchain *chain = f3d_chain(xr, swapchain);
  if (chain == NULL) return XR_ERROR_HANDLE_INVALID;
  XrSwapchainImageReleaseInfo release = {XR_TYPE_SWAPCHAIN_IMAGE_RELEASE_INFO};
  F3D_CALL(xr, "xrReleaseSwapchainImage",
           F3D_XR_FN(xr, PFN_xrReleaseSwapchainImage,
                     "xrReleaseSwapchainImage")(chain->handle, &release));
  return XR_SUCCESS;
}

void f3d_xr_destroy_swapchain(F3dXr *xr, int32_t swapchain) {
  F3dSwapchain *chain = f3d_chain(xr, swapchain);
  if (chain == NULL) return;
  if (chain->staging_mapped != NULL) {
    xr->vkUnmapMemory(xr->vk_device, chain->staging_memory);
  }
  if (chain->staging != VK_NULL_HANDLE) {
    xr->vkDestroyBuffer(xr->vk_device, chain->staging, NULL);
  }
  if (chain->staging_memory != VK_NULL_HANDLE) {
    xr->vkFreeMemory(xr->vk_device, chain->staging_memory, NULL);
  }
  F3D_XR_FN(xr, PFN_xrDestroySwapchain, "xrDestroySwapchain")(chain->handle);
  memset(chain, 0, sizeof(*chain));
}

int32_t f3d_xr_vibrate(F3dXr *xr, int32_t hand, float amplitude,
                       int64_t duration, float frequency) {
  if (hand < 0 || hand > 1) return XR_ERROR_VALIDATION_FAILURE;
  XrHapticActionInfo info = {XR_TYPE_HAPTIC_ACTION_INFO};
  info.action = xr->haptic_action;
  info.subactionPath = xr->hand_paths[hand];
  XrHapticVibration vibration = {XR_TYPE_HAPTIC_VIBRATION};
  vibration.amplitude = amplitude;
  vibration.duration = duration;
  vibration.frequency = frequency > 0.0f ? frequency : XR_FREQUENCY_UNSPECIFIED;
  F3D_CALL(xr, "xrApplyHapticFeedback",
           F3D_XR_FN(xr, PFN_xrApplyHapticFeedback, "xrApplyHapticFeedback")(
               xr->session, &info,
               (const XrHapticBaseHeader *)&vibration));
  return XR_SUCCESS;
}

/* ------------------------------------------------------------------------
 * The room's depth (`XR_META_environment_depth`), read back to host memory.
 * ---------------------------------------------------------------------- */

int32_t f3d_xr_depth_supported(F3dXr *xr) {
  return xr != NULL && xr->depth_supported &&
                 f3d_xr_extension_enabled(
                     xr, XR_META_ENVIRONMENT_DEPTH_EXTENSION_NAME)
             ? 1
             : 0;
}

int32_t f3d_xr_depth_start(F3dXr *xr, int32_t *width, int32_t *height) {
  if (!f3d_xr_depth_supported(xr) || xr->session == XR_NULL_HANDLE) {
    xr->last_call = "XR_META_environment_depth";
    return XR_ERROR_FEATURE_UNSUPPORTED;
  }
  PFN_xrCreateEnvironmentDepthProviderMETA create_provider =
      F3D_XR_FN(xr, PFN_xrCreateEnvironmentDepthProviderMETA,
                "xrCreateEnvironmentDepthProviderMETA");
  PFN_xrCreateEnvironmentDepthSwapchainMETA create_swapchain =
      F3D_XR_FN(xr, PFN_xrCreateEnvironmentDepthSwapchainMETA,
                "xrCreateEnvironmentDepthSwapchainMETA");
  PFN_xrGetEnvironmentDepthSwapchainStateMETA get_state =
      F3D_XR_FN(xr, PFN_xrGetEnvironmentDepthSwapchainStateMETA,
                "xrGetEnvironmentDepthSwapchainStateMETA");
  PFN_xrEnumerateEnvironmentDepthSwapchainImagesMETA enumerate =
      F3D_XR_FN(xr, PFN_xrEnumerateEnvironmentDepthSwapchainImagesMETA,
                "xrEnumerateEnvironmentDepthSwapchainImagesMETA");
  PFN_xrStartEnvironmentDepthProviderMETA start =
      F3D_XR_FN(xr, PFN_xrStartEnvironmentDepthProviderMETA,
                "xrStartEnvironmentDepthProviderMETA");
  if (create_provider == NULL || create_swapchain == NULL ||
      get_state == NULL || enumerate == NULL || start == NULL) {
    xr->last_call = "xrGetInstanceProcAddr (environment depth)";
    return XR_ERROR_FUNCTION_UNSUPPORTED;
  }
  XrEnvironmentDepthProviderCreateInfoMETA provider = {
      XR_TYPE_ENVIRONMENT_DEPTH_PROVIDER_CREATE_INFO_META};
  F3D_CALL(xr, "xrCreateEnvironmentDepthProviderMETA",
           create_provider(xr->session, &provider, &xr->depth_provider));
  XrEnvironmentDepthSwapchainCreateInfoMETA swapchain = {
      XR_TYPE_ENVIRONMENT_DEPTH_SWAPCHAIN_CREATE_INFO_META};
  F3D_CALL(xr, "xrCreateEnvironmentDepthSwapchainMETA",
           create_swapchain(xr->depth_provider, &swapchain,
                            &xr->depth_swapchain));
  XrEnvironmentDepthSwapchainStateMETA state = {
      XR_TYPE_ENVIRONMENT_DEPTH_SWAPCHAIN_STATE_META};
  F3D_CALL(xr, "xrGetEnvironmentDepthSwapchainStateMETA",
           get_state(xr->depth_swapchain, &state));
  XrSwapchainImageVulkan2KHR images[F3D_MAX_IMAGES];
  for (int i = 0; i < F3D_MAX_IMAGES; i++) {
    memset(&images[i], 0, sizeof(images[i]));
    images[i].type = XR_TYPE_SWAPCHAIN_IMAGE_VULKAN2_KHR;
  }
  uint32_t count = 0;
  F3D_CALL(xr, "xrEnumerateEnvironmentDepthSwapchainImagesMETA",
           enumerate(xr->depth_swapchain, F3D_MAX_IMAGES, &count,
                     (XrSwapchainImageBaseHeader *)images));
  for (uint32_t i = 0; i < count; i++) xr->depth_images[i] = images[i].image;
  xr->depth_image_count = count;
  xr->depth_width = state.width;
  xr->depth_height = state.height;

  /* Both layers, two bytes a texel, read back after each acquire. */
  xr->depth_size = (VkDeviceSize)state.width * state.height * 2 * 2;
  VkBufferCreateInfo buffer = {VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO};
  buffer.size = xr->depth_size;
  buffer.usage = VK_BUFFER_USAGE_TRANSFER_DST_BIT;
  buffer.sharingMode = VK_SHARING_MODE_EXCLUSIVE;
  if (xr->vkCreateBuffer(xr->vk_device, &buffer, NULL, &xr->depth_staging) !=
      VK_SUCCESS) {
    xr->last_call = "vkCreateBuffer (environment depth)";
    return XR_ERROR_RUNTIME_FAILURE;
  }
  VkMemoryRequirements needs;
  xr->vkGetBufferMemoryRequirements(xr->vk_device, xr->depth_staging, &needs);
  const int32_t type = f3d_memory_type(
      xr, needs.memoryTypeBits,
      VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT |
          VK_MEMORY_PROPERTY_HOST_COHERENT_BIT);
  VkMemoryAllocateInfo allocate = {VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO};
  allocate.allocationSize = needs.size;
  allocate.memoryTypeIndex = (uint32_t)type;
  if (type < 0 ||
      xr->vkAllocateMemory(xr->vk_device, &allocate, NULL,
                           &xr->depth_memory) != VK_SUCCESS ||
      xr->vkBindBufferMemory(xr->vk_device, xr->depth_staging,
                             xr->depth_memory, 0) != VK_SUCCESS ||
      xr->vkMapMemory(xr->vk_device, xr->depth_memory, 0, xr->depth_size, 0,
                      &xr->depth_mapped) != VK_SUCCESS) {
    xr->last_call = "vkAllocateMemory (environment depth)";
    return XR_ERROR_RUNTIME_FAILURE;
  }
  F3D_CALL(xr, "xrStartEnvironmentDepthProviderMETA",
           start(xr->depth_provider));
  xr->depth_running = 1;
  *width = (int32_t)state.width;
  *height = (int32_t)state.height;
  return XR_SUCCESS;
}

int32_t f3d_xr_depth_acquire(F3dXr *xr, int64_t display_time, F3dXrDepth *out,
                             uint16_t *texels, int64_t capacity) {
  memset(out, 0, sizeof(*out));
  if (!xr->depth_running) {
    xr->last_call = "f3d_xr_depth_acquire (not started)";
    return XR_ERROR_HANDLE_INVALID;
  }
  const int64_t needed = (int64_t)xr->depth_width * xr->depth_height * 2;
  if (capacity < needed) {
    xr->last_call = "f3d_xr_depth_acquire (buffer too small)";
    return XR_ERROR_SIZE_INSUFFICIENT;
  }
  PFN_xrAcquireEnvironmentDepthImageMETA acquire =
      F3D_XR_FN(xr, PFN_xrAcquireEnvironmentDepthImageMETA,
                "xrAcquireEnvironmentDepthImageMETA");
  if (acquire == NULL) {
    xr->last_call = "xrAcquireEnvironmentDepthImageMETA";
    return XR_ERROR_FUNCTION_UNSUPPORTED;
  }
  XrEnvironmentDepthImageAcquireInfoMETA info = {
      XR_TYPE_ENVIRONMENT_DEPTH_IMAGE_ACQUIRE_INFO_META};
  info.space = xr->space;
  info.displayTime = (XrTime)display_time;
  XrEnvironmentDepthImageMETA image = {XR_TYPE_ENVIRONMENT_DEPTH_IMAGE_META};
  image.views[0].type = XR_TYPE_ENVIRONMENT_DEPTH_IMAGE_VIEW_META;
  image.views[1].type = XR_TYPE_ENVIRONMENT_DEPTH_IMAGE_VIEW_META;
  const XrResult acquired = acquire(xr->depth_provider, &info, &image);
  if (acquired == XR_ENVIRONMENT_DEPTH_NOT_AVAILABLE_META) return 0;
  if (XR_FAILED(acquired)) {
    xr->last_call = "xrAcquireEnvironmentDepthImageMETA";
    return acquired;
  }
  if (image.swapchainIndex >= xr->depth_image_count) {
    xr->last_call = "xrAcquireEnvironmentDepthImageMETA (index)";
    return XR_ERROR_VALIDATION_FAILURE;
  }
  out->width = (int32_t)xr->depth_width;
  out->height = (int32_t)xr->depth_height;
  out->view_count = F3D_XR_MAX_VIEWS;
  out->near_z = image.nearZ;
  out->far_z = image.farZ;
  for (int i = 0; i < F3D_XR_MAX_VIEWS; i++) {
    f3d_pose_out(&image.views[i].pose, 1, &out->view_poses[i]);
    out->view_fovs[i].left = image.views[i].fov.angleLeft;
    out->view_fovs[i].right = image.views[i].fov.angleRight;
    out->view_fovs[i].up = image.views[i].fov.angleUp;
    out->view_fovs[i].down = image.views[i].fov.angleDown;
  }

  /* The image is the runtime's to sample: moved to a copy source, read
   * into the staging buffer layer after layer, and handed back as it was. */
  const VkImage source = xr->depth_images[image.swapchainIndex];
  xr->vkResetCommandBuffer(xr->vk_commands, 0);
  VkCommandBufferBeginInfo begin = {
      VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO};
  begin.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
  xr->vkBeginCommandBuffer(xr->vk_commands, &begin);
  VkImageMemoryBarrier barrier = {VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER};
  barrier.srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
  barrier.dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
  barrier.image = source;
  barrier.subresourceRange.aspectMask = VK_IMAGE_ASPECT_DEPTH_BIT;
  barrier.subresourceRange.levelCount = 1;
  barrier.subresourceRange.baseArrayLayer = 0;
  barrier.subresourceRange.layerCount = F3D_XR_MAX_VIEWS;
  barrier.oldLayout = VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL;
  barrier.newLayout = VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL;
  barrier.srcAccessMask = VK_ACCESS_SHADER_READ_BIT;
  barrier.dstAccessMask = VK_ACCESS_TRANSFER_READ_BIT;
  xr->vkCmdPipelineBarrier(xr->vk_commands,
                           VK_PIPELINE_STAGE_ALL_COMMANDS_BIT,
                           VK_PIPELINE_STAGE_TRANSFER_BIT, 0, 0, NULL, 0, NULL,
                           1, &barrier);
  VkBufferImageCopy region;
  memset(&region, 0, sizeof(region));
  region.imageSubresource.aspectMask = VK_IMAGE_ASPECT_DEPTH_BIT;
  region.imageSubresource.baseArrayLayer = 0;
  region.imageSubresource.layerCount = F3D_XR_MAX_VIEWS;
  region.imageExtent.width = xr->depth_width;
  region.imageExtent.height = xr->depth_height;
  region.imageExtent.depth = 1;
  xr->vkCmdCopyImageToBuffer(xr->vk_commands, source,
                             VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
                             xr->depth_staging, 1, &region);
  barrier.oldLayout = VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL;
  barrier.newLayout = VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL;
  barrier.srcAccessMask = VK_ACCESS_TRANSFER_READ_BIT;
  barrier.dstAccessMask = VK_ACCESS_SHADER_READ_BIT;
  xr->vkCmdPipelineBarrier(xr->vk_commands, VK_PIPELINE_STAGE_TRANSFER_BIT,
                           VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, 0, 0, NULL, 0,
                           NULL, 1, &barrier);
  xr->vkEndCommandBuffer(xr->vk_commands);
  VkSubmitInfo submit = {VK_STRUCTURE_TYPE_SUBMIT_INFO};
  submit.commandBufferCount = 1;
  submit.pCommandBuffers = &xr->vk_commands;
  xr->vkResetFences(xr->vk_device, 1, &xr->vk_fence);
  if (xr->vkQueueSubmit(xr->vk_queue, 1, &submit, xr->vk_fence) !=
      VK_SUCCESS) {
    xr->last_call = "vkQueueSubmit (environment depth)";
    return XR_ERROR_RUNTIME_FAILURE;
  }
  xr->vkWaitForFences(xr->vk_device, 1, &xr->vk_fence, VK_TRUE, UINT64_MAX);
  memcpy(texels, xr->depth_mapped, (size_t)needed * 2);
  return 1;
}

/* Stops the depth and lets its provider, swapchain and memory go. */
static void f3d_depth_stop(F3dXr *xr) {
  if (xr->depth_running && xr->depth_provider != XR_NULL_HANDLE) {
    PFN_xrStopEnvironmentDepthProviderMETA stop =
        F3D_XR_FN(xr, PFN_xrStopEnvironmentDepthProviderMETA,
                  "xrStopEnvironmentDepthProviderMETA");
    if (stop != NULL) stop(xr->depth_provider);
  }
  xr->depth_running = 0;
  if (xr->depth_swapchain != XR_NULL_HANDLE) {
    PFN_xrDestroyEnvironmentDepthSwapchainMETA destroy =
        F3D_XR_FN(xr, PFN_xrDestroyEnvironmentDepthSwapchainMETA,
                  "xrDestroyEnvironmentDepthSwapchainMETA");
    if (destroy != NULL) destroy(xr->depth_swapchain);
    xr->depth_swapchain = XR_NULL_HANDLE;
  }
  if (xr->depth_provider != XR_NULL_HANDLE) {
    PFN_xrDestroyEnvironmentDepthProviderMETA destroy =
        F3D_XR_FN(xr, PFN_xrDestroyEnvironmentDepthProviderMETA,
                  "xrDestroyEnvironmentDepthProviderMETA");
    if (destroy != NULL) destroy(xr->depth_provider);
    xr->depth_provider = XR_NULL_HANDLE;
  }
  if (xr->vk_device != VK_NULL_HANDLE) {
    if (xr->depth_mapped != NULL) {
      xr->vkUnmapMemory(xr->vk_device, xr->depth_memory);
    }
    if (xr->depth_staging != VK_NULL_HANDLE) {
      xr->vkDestroyBuffer(xr->vk_device, xr->depth_staging, NULL);
    }
    if (xr->depth_memory != VK_NULL_HANDLE) {
      xr->vkFreeMemory(xr->vk_device, xr->depth_memory, NULL);
    }
  }
  xr->depth_mapped = NULL;
  xr->depth_staging = VK_NULL_HANDLE;
  xr->depth_memory = VK_NULL_HANDLE;
}

void f3d_xr_destroy(F3dXr *xr) {
  if (xr == NULL) return;
  if (xr->thread_live) {
#ifdef _WIN32
    xr->thread_quit = 1;
    SetEvent(xr->wake);
    WaitForSingleObject(xr->thread, INFINITE);
    CloseHandle(xr->thread);
    CloseHandle(xr->wake);
#else
    pthread_mutex_lock(&xr->mutex);
    xr->thread_quit = 1;
    pthread_cond_signal(&xr->wake);
    pthread_mutex_unlock(&xr->mutex);
    pthread_join(xr->thread, NULL);
    pthread_mutex_destroy(&xr->mutex);
    pthread_cond_destroy(&xr->wake);
#endif
  }
  for (int32_t i = 0; i < F3D_MAX_SWAPCHAINS; i++) {
    f3d_xr_destroy_swapchain(xr, i);
  }
  if (xr->instance != XR_NULL_HANDLE) f3d_depth_stop(xr);
  if (xr->instance != XR_NULL_HANDLE) {
    if (xr->passthrough_layer != XR_NULL_HANDLE) {
      F3D_XR_FN(xr, PFN_xrDestroyPassthroughLayerFB,
                "xrDestroyPassthroughLayerFB")(xr->passthrough_layer);
    }
    if (xr->passthrough != XR_NULL_HANDLE) {
      F3D_XR_FN(xr, PFN_xrDestroyPassthroughFB, "xrDestroyPassthroughFB")(
          xr->passthrough);
    }
    for (int side = 0; side < 2; side++) {
      if (xr->hand_trackers[side] != XR_NULL_HANDLE) {
        F3D_XR_FN(xr, PFN_xrDestroyHandTrackerEXT, "xrDestroyHandTrackerEXT")(
            xr->hand_trackers[side]);
      }
    }
    if (xr->session != XR_NULL_HANDLE) {
      F3D_XR_FN(xr, PFN_xrDestroySession, "xrDestroySession")(xr->session);
    }
    if (xr->action_set != XR_NULL_HANDLE) {
      F3D_XR_FN(xr, PFN_xrDestroyActionSet, "xrDestroyActionSet")(
          xr->action_set);
    }
    F3D_XR_FN(xr, PFN_xrDestroyInstance, "xrDestroyInstance")(xr->instance);
  }
  if (xr->vk_device != VK_NULL_HANDLE) {
    if (xr->vk_fence != VK_NULL_HANDLE) {
      xr->vkDestroyFence(xr->vk_device, xr->vk_fence, NULL);
    }
    if (xr->vk_pool != VK_NULL_HANDLE) {
      xr->vkDestroyCommandPool(xr->vk_device, xr->vk_pool, NULL);
    }
    xr->vkDestroyDevice(xr->vk_device, NULL);
  }
  if (xr->vk_instance != VK_NULL_HANDLE && xr->vkDestroyInstance != NULL) {
    xr->vkDestroyInstance(xr->vk_instance, NULL);
  }
  f3d_close_library(xr->loader);
  f3d_close_library(xr->vulkan);
  free(xr);
}

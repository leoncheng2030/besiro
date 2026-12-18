#pragma once

#include <stddef.h>
#include <stdint.h>

#ifdef _WIN32
#ifdef BESIRO_MEDIA_ENGINE_EXPORTS
#define BESIRO_MEDIA_ENGINE_API __declspec(dllexport)
#else
#define BESIRO_MEDIA_ENGINE_API __declspec(dllimport)
#endif
#else
#define BESIRO_MEDIA_ENGINE_API
#endif

#ifdef __cplusplus
extern "C" {
#endif

enum {
  BESIRO_MEDIA_OK = 0,
  BESIRO_MEDIA_INVALID_ARGUMENT = 1,
  BESIRO_MEDIA_NOT_RUNNING = 2,
  BESIRO_MEDIA_NO_DISPLAY = 3,
  BESIRO_MEDIA_D3D_FAILED = 4,
  BESIRO_MEDIA_DUPLICATION_FAILED = 5,
  BESIRO_MEDIA_ENCODER_FAILED = 6,
  BESIRO_MEDIA_INTERNAL_ERROR = 7,
};

typedef struct BesiroMediaConfig {
  uint32_t display_index;
  uint32_t width;
  uint32_t height;
  uint32_t fps;
  uint32_t bitrate_kbps;
} BesiroMediaConfig;

typedef struct BesiroMediaStats {
  uint64_t captured_frames;
  uint64_t converted_frames;
  uint64_t encoded_frames;
  uint64_t dropped_frames;
  uint64_t encoded_bytes;
  double capture_fps;
  double encode_fps;
  double average_convert_ms;
  double average_encode_latency_ms;
  uint32_t display_width;
  uint32_t display_height;
} BesiroMediaStats;

typedef void (*BesiroMediaPacketCallback)(
    const uint8_t* data,
    size_t size,
    int64_t capture_timestamp_us,
    int64_t encode_timestamp_us,
    int is_keyframe,
    void* user_data);

// Starts one MTA COM media thread. The start call waits for graphics and
// encoder initialization so initialization failures are returned synchronously.
BESIRO_MEDIA_ENGINE_API int32_t besiro_media_start(
    const BesiroMediaConfig* config,
    BesiroMediaPacketCallback callback,
    void* user_data);

BESIRO_MEDIA_ENGINE_API int32_t besiro_media_stop(void);

BESIRO_MEDIA_ENGINE_API int32_t besiro_media_get_stats(BesiroMediaStats* stats);

// The encoder name and adapter name strings are valid until the next API call
// on the same thread.
BESIRO_MEDIA_ENGINE_API const char* besiro_media_encoder_name(void);

BESIRO_MEDIA_ENGINE_API const char* besiro_media_adapter_name(void);

BESIRO_MEDIA_ENGINE_API const char* besiro_media_last_error(void);

#ifdef __cplusplus
}
#endif

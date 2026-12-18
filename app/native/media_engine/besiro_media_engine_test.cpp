#define NOMINMAX
#include <windows.h>

#include <atomic>
#include <chrono>
#include <cstdio>
#include <thread>

#include "besiro_media_engine.h"

namespace {

std::atomic<uint64_t> g_packets = 0;

void OnPacket(const uint8_t*,
              size_t,
              int64_t,
              int64_t,
              int,
              void*) {
  ++g_packets;
}

int Fail(const char* message) {
  std::printf("FAIL: %s\n", message);
  return 1;
}

}  // namespace

int wmain() {
  if (besiro_media_start(nullptr, OnPacket, nullptr) !=
      BESIRO_MEDIA_INVALID_ARGUMENT) {
    return Fail("null start config was accepted");
  }
  if (besiro_media_get_stats(nullptr) != BESIRO_MEDIA_INVALID_ARGUMENT) {
    return Fail("null stats output was accepted");
  }
  if (besiro_media_stop() != BESIRO_MEDIA_OK) {
    return Fail("idle stop failed");
  }

  BesiroMediaConfig invalid_display = {};
  invalid_display.display_index = 999;
  invalid_display.width = 640;
  invalid_display.height = 360;
  invalid_display.fps = 60;
  invalid_display.bitrate_kbps = 1500;
  const int32_t invalid_result =
      besiro_media_start(&invalid_display, OnPacket, nullptr);
  if (invalid_result != BESIRO_MEDIA_NO_DISPLAY) {
    return Fail("invalid display index did not fail synchronously");
  }

  BesiroMediaConfig config = {};
  config.display_index = 0;
  config.width = 640;
  config.height = 360;
  config.fps = 60;
  config.bitrate_kbps = 1500;
  const int32_t start_result = besiro_media_start(&config, OnPacket, nullptr);
  if (start_result != BESIRO_MEDIA_OK) {
    std::printf("start error: %s\n", besiro_media_last_error());
    return Fail("valid media start failed");
  }
  std::this_thread::sleep_for(std::chrono::seconds(2));
  BesiroMediaStats stats = {};
  if (besiro_media_get_stats(&stats) != BESIRO_MEDIA_OK || stats.captured_frames == 0) {
    return Fail("native capture produced no frames");
  }
  if (besiro_media_stop() != BESIRO_MEDIA_OK) return Fail("media stop failed");
  if (besiro_media_stop() != BESIRO_MEDIA_OK) return Fail("repeated media stop failed");

  std::printf(
      "PASS captured=%llu converted=%llu encoded=%llu packets=%llu "
      "display=%ux%u encoder=%s\n",
      static_cast<unsigned long long>(stats.captured_frames),
      static_cast<unsigned long long>(stats.converted_frames),
      static_cast<unsigned long long>(stats.encoded_frames),
      static_cast<unsigned long long>(g_packets.load()), stats.display_width,
      stats.display_height, besiro_media_encoder_name());
  return 0;
}

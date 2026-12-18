#define NOMINMAX
#include <windows.h>

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <string>
#include <thread>

#include "besiro_media_engine.h"

namespace {

std::atomic<uint64_t> g_packets = 0;
std::atomic<uint64_t> g_bytes = 0;
std::atomic<uint64_t> g_keyframes = 0;
FILE* g_output = nullptr;

void OnPacket(const uint8_t* data,
              size_t size,
              int64_t,
              int64_t,
              int is_keyframe,
              void*) {
  ++g_packets;
  g_bytes += size;
  if (is_keyframe) ++g_keyframes;
  if (g_output && data && size > 0) {
    fwrite(data, 1, size, g_output);
  }
}

}  // namespace

int wmain(int argc, wchar_t** argv) {
  const int seconds = argc > 1 ? std::max(1, _wtoi(argv[1])) : 8;
  const int display_index = argc > 2 ? std::max(0, _wtoi(argv[2])) : 0;
  const uint32_t width =
      argc > 3 ? static_cast<uint32_t>(std::max(16, _wtoi(argv[3]))) : 1920;
  const uint32_t height =
      argc > 4 ? static_cast<uint32_t>(std::max(16, _wtoi(argv[4]))) : 1080;
  const uint32_t bitrate_kbps =
      argc > 5 ? static_cast<uint32_t>(std::max(128, _wtoi(argv[5]))) : 6000;
  const std::wstring output_path =
      argc > 6 ? argv[6] : L"besiro_media_probe.h264";
  if (output_path != L"-") {
  _wfopen_s(&g_output, output_path.c_str(), L"wb");
  }

  BesiroMediaConfig config = {};
  config.display_index = static_cast<uint32_t>(display_index);
  config.width = width;
  config.height = height;
  config.fps = 60;
  config.bitrate_kbps = bitrate_kbps;
  const int32_t start_result =
      besiro_media_start(&config, OnPacket, nullptr);
  if (start_result != BESIRO_MEDIA_OK) {
    std::printf("start_failed=%d error=%s\n", start_result,
                besiro_media_last_error());
    return 1;
  }

  std::this_thread::sleep_for(std::chrono::seconds(seconds));
  BesiroMediaStats stats = {};
  besiro_media_get_stats(&stats);
  besiro_media_stop();
  if (g_output) fclose(g_output);

  std::printf(
      "capture=%llu convert=%llu encode=%llu drop=%llu bytes=%llu "
      "captureFps=%.2f encodeFps=%.2f convertMs=%.2f encodeLatencyMs=%.2f "
      "display=%ux%u packets=%llu keyframes=%llu adapter=%s encoder=%s\n",
      static_cast<unsigned long long>(stats.captured_frames),
      static_cast<unsigned long long>(stats.converted_frames),
      static_cast<unsigned long long>(stats.encoded_frames),
      static_cast<unsigned long long>(stats.dropped_frames),
      static_cast<unsigned long long>(stats.encoded_bytes),
      stats.capture_fps, stats.encode_fps, stats.average_convert_ms,
      stats.average_encode_latency_ms, stats.display_width,
      stats.display_height,
      static_cast<unsigned long long>(g_packets.load()),
      static_cast<unsigned long long>(g_keyframes.load()),
      besiro_media_adapter_name(),
      besiro_media_encoder_name());
  const char* error = besiro_media_last_error();
  if (error && error[0] != '\0') std::printf("error=%s\n", error);
  return stats.encoded_frames > 0 ? 0 : 2;
}

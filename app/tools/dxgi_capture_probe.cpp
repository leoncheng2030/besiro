#define NOMINMAX
#include <windows.h>

#include <d3d11.h>
#include <dxgi1_2.h>
#include <wrl/client.h>

#include <algorithm>
#include <chrono>
#include <cstdio>
#include <numeric>
#include <vector>

using Microsoft::WRL::ComPtr;
using Clock = std::chrono::steady_clock;

namespace {

double Percentile(std::vector<double> values, double percentile) {
  if (values.empty()) return 0;
  std::sort(values.begin(), values.end());
  const size_t index = static_cast<size_t>(
      (values.size() - 1) * std::clamp(percentile, 0.0, 1.0));
  return values[index];
}

}  // namespace

int wmain(int argc, wchar_t** argv) {
  const int duration_seconds =
      argc > 1 ? std::max(1, _wtoi(argv[1])) : 6;

  const HRESULT com_result =
      CoInitializeEx(nullptr, COINIT_MULTITHREADED | COINIT_DISABLE_OLE1DDE);
  if (FAILED(com_result)) {
    std::wprintf(L"CoInitializeEx failed: 0x%08lX\n",
                 static_cast<unsigned long>(com_result));
    return 1;
  }

  ComPtr<ID3D11Device> device;
  ComPtr<ID3D11DeviceContext> context;
  D3D_FEATURE_LEVEL feature_level = {};
  const UINT flags =
      D3D11_CREATE_DEVICE_BGRA_SUPPORT | D3D11_CREATE_DEVICE_VIDEO_SUPPORT;
  HRESULT result = D3D11CreateDevice(
      nullptr, D3D_DRIVER_TYPE_HARDWARE, nullptr, flags, nullptr, 0,
      D3D11_SDK_VERSION, &device, &feature_level, &context);
  if (FAILED(result)) {
    std::wprintf(L"D3D11CreateDevice failed: 0x%08lX\n",
                 static_cast<unsigned long>(result));
    CoUninitialize();
    return 2;
  }

  ComPtr<IDXGIDevice> dxgi_device;
  ComPtr<IDXGIAdapter> adapter;
  ComPtr<IDXGIOutput> output;
  result = device.As(&dxgi_device);
  if (SUCCEEDED(result)) result = dxgi_device->GetAdapter(&adapter);
  if (FAILED(result)) {
    std::wprintf(L"Unable to acquire DXGI adapter: 0x%08lX\n",
                 static_cast<unsigned long>(result));
    CoUninitialize();
    return 3;
  }

  DXGI_OUTPUT_DESC output_desc = {};
  for (UINT index = 0; SUCCEEDED(adapter->EnumOutputs(index, &output)); ++index) {
    DXGI_OUTPUT_DESC candidate = {};
    if (FAILED(output->GetDesc(&candidate))) continue;
    const RECT& bounds = candidate.DesktopCoordinates;
    if (candidate.AttachedToDesktop &&
        (bounds.left == 0 && bounds.top == 0 ||
         output_desc.DeviceName[0] == L'\0')) {
      output_desc = candidate;
    }
  }
  if (output_desc.DeviceName[0] == L'\0') {
    std::wprintf(L"No attached DXGI output was found.\n");
    CoUninitialize();
    return 4;
  }

  output.Reset();
  for (UINT index = 0; SUCCEEDED(adapter->EnumOutputs(index, &output)); ++index) {
    DXGI_OUTPUT_DESC candidate = {};
    if (SUCCEEDED(output->GetDesc(&candidate)) &&
        wcscmp(candidate.DeviceName, output_desc.DeviceName) == 0) {
      break;
    }
    output.Reset();
  }
  if (!output) {
    std::wprintf(L"Unable to reopen the selected DXGI output.\n");
    CoUninitialize();
    return 5;
  }

  ComPtr<IDXGIOutput1> output1;
  ComPtr<IDXGIOutputDuplication> duplication;
  result = output.As(&output1);
  if (SUCCEEDED(result)) {
    result = output1->DuplicateOutput(device.Get(), &duplication);
  }
  if (FAILED(result)) {
    std::wprintf(L"DuplicateOutput failed: 0x%08lX\n",
                 static_cast<unsigned long>(result));
    CoUninitialize();
    return 6;
  }

  DXGI_OUTDUPL_DESC duplication_desc = {};
  duplication->GetDesc(&duplication_desc);
  std::wprintf(
      L"Output=%s desktop=(%ld,%ld)-(%ld,%ld) mode=%ux%u@%uHz\n",
      output_desc.DeviceName, output_desc.DesktopCoordinates.left,
      output_desc.DesktopCoordinates.top, output_desc.DesktopCoordinates.right,
      output_desc.DesktopCoordinates.bottom, duplication_desc.ModeDesc.Width,
      duplication_desc.ModeDesc.Height,
      duplication_desc.ModeDesc.RefreshRate.Numerator /
          std::max(1u, duplication_desc.ModeDesc.RefreshRate.Denominator));

  const auto started = Clock::now();
  const auto deadline = started + std::chrono::seconds(duration_seconds);
  auto last_frame = started;
  uint64_t acquired_frames = 0;
  uint64_t dirty_rect_count = 0;
  uint64_t move_rect_count = 0;
  uint64_t dirty_area = 0;
  std::vector<double> intervals_ms;

  while (Clock::now() < deadline) {
    DXGI_OUTDUPL_FRAME_INFO frame_info = {};
    ComPtr<IDXGIResource> resource;
    result = duplication->AcquireNextFrame(1000, &frame_info, &resource);
    if (result == DXGI_ERROR_WAIT_TIMEOUT) continue;
    if (result == DXGI_ERROR_ACCESS_LOST) {
      std::wprintf(L"AcquireNextFrame reported DXGI_ERROR_ACCESS_LOST.\n");
      break;
    }
    if (FAILED(result)) {
      std::wprintf(L"AcquireNextFrame failed: 0x%08lX\n",
                   static_cast<unsigned long>(result));
      break;
    }

    const auto now = Clock::now();
    if (acquired_frames > 0) {
      intervals_ms.push_back(
          std::chrono::duration<double, std::milli>(now - last_frame).count());
    }
    last_frame = now;
    ++acquired_frames;

    if (frame_info.TotalMetadataBufferSize > 0) {
      std::vector<BYTE> metadata(frame_info.TotalMetadataBufferSize);
      UINT required = frame_info.TotalMetadataBufferSize;
      UINT dirty_bytes = 0;
      if (SUCCEEDED(duplication->GetFrameDirtyRects(
              required, reinterpret_cast<RECT*>(metadata.data()),
              &dirty_bytes))) {
        const UINT dirty_count = dirty_bytes / sizeof(RECT);
        dirty_rect_count += dirty_count;
        auto* rects = reinterpret_cast<RECT*>(metadata.data());
        for (UINT index = 0; index < dirty_count; ++index) {
          const RECT& rect = rects[index];
          const uint64_t width = static_cast<uint64_t>(
              std::max<LONG>(0, rect.right - rect.left));
          const uint64_t height = static_cast<uint64_t>(
              std::max<LONG>(0, rect.bottom - rect.top));
          dirty_area += width * height;
        }
      }

      required = frame_info.TotalMetadataBufferSize;
      UINT move_bytes = 0;
      if (SUCCEEDED(duplication->GetFrameMoveRects(
              required, reinterpret_cast<DXGI_OUTDUPL_MOVE_RECT*>(
                            metadata.data()),
              &move_bytes))) {
        move_rect_count += move_bytes / sizeof(DXGI_OUTDUPL_MOVE_RECT);
      }
    }
    duplication->ReleaseFrame();
  }

  const double elapsed_seconds =
      std::chrono::duration<double>(Clock::now() - started).count();
  const double average_fps = acquired_frames / std::max(0.001, elapsed_seconds);
  const double average_dirty_rects =
      acquired_frames == 0
          ? 0
          : static_cast<double>(dirty_rect_count) / acquired_frames;
  const double average_dirty_megapixels =
      acquired_frames == 0
          ? 0
          : static_cast<double>(dirty_area) / acquired_frames / 1'000'000.0;

  std::wprintf(
      L"frames=%llu elapsed=%.3fs fps=%.2f dirtyRects/frame=%.2f "
      L"dirtyMPix/frame=%.3f moveRects/frame=%.2f intervalP50=%.2fms "
      L"intervalP95=%.2fms\n",
      static_cast<unsigned long long>(acquired_frames), elapsed_seconds,
      average_fps, average_dirty_rects, average_dirty_megapixels,
      acquired_frames == 0
          ? 0
          : static_cast<double>(move_rect_count) / acquired_frames,
      Percentile(intervals_ms, 0.50), Percentile(intervals_ms, 0.95));

  duplication.Reset();
  output.Reset();
  adapter.Reset();
  dxgi_device.Reset();
  context.Reset();
  device.Reset();
  CoUninitialize();
  return acquired_frames == 0 ? 7 : 0;
}

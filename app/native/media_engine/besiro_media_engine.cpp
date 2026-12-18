#define NOMINMAX
#include <windows.h>

#include <d3d11.h>
#include <d3d11_1.h>
#include <d3d10_1.h>
#include <codecapi.h>
#include <dxgi1_2.h>
#include <mfapi.h>
#include <mferror.h>
#include <mfidl.h>
#include <mfobjects.h>
#include <mftransform.h>
#include <strmif.h>
#include <wrl/client.h>

#include <algorithm>
#include <array>
#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstring>
#include <deque>
#include <iterator>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

#include "besiro_media_engine.h"

using Microsoft::WRL::ComPtr;
using Clock = std::chrono::steady_clock;

#ifndef D3D11_BIND_VIDEO_ENCODER
#define D3D11_BIND_VIDEO_ENCODER 0x0400
#endif

namespace {

constexpr UINT32 kDefaultWidth = 1920;
constexpr UINT32 kDefaultHeight = 1080;
constexpr UINT32 kDefaultFps = 60;
constexpr UINT32 kDefaultBitrateKbps = 6000;
constexpr UINT32 kInputTexturePoolSize = 8;

int64_t NowMicroseconds() {
  return std::chrono::duration_cast<std::chrono::microseconds>(
             Clock::now().time_since_epoch())
      .count();
}

class MediaEngine {
 public:
  int Start(const BesiroMediaConfig& config,
            BesiroMediaPacketCallback callback,
            void* user_data) {
    if (!callback) return BESIRO_MEDIA_INVALID_ARGUMENT;
    Stop();
    if (running_.exchange(true)) return BESIRO_MEDIA_OK;
    callback_ = callback;
    user_data_ = user_data;
    {
      std::lock_guard<std::mutex> lock(startup_mutex_);
      startup_complete_ = false;
      startup_result_ = BESIRO_MEDIA_INTERNAL_ERROR;
    }
    config_ = config;
    if (config_.width == 0) config_.width = kDefaultWidth;
    if (config_.height == 0) config_.height = kDefaultHeight;
    if (config_.fps == 0) config_.fps = kDefaultFps;
    if (config_.bitrate_kbps == 0) {
      config_.bitrate_kbps = kDefaultBitrateKbps;
    }
    config_.width &= ~1u;
    config_.height &= ~1u;
    {
      std::lock_guard<std::mutex> lock(error_mutex_);
      last_error_.clear();
    }
    stats_ = {};
    worker_ = std::thread(&MediaEngine::run, this);
    std::unique_lock<std::mutex> lock(startup_mutex_);
    const bool completed = startup_ov_.wait_for(
        lock, std::chrono::seconds(8),
        [this] { return startup_complete_; });
    if (!completed) {
      running_ = false;
      return BESIRO_MEDIA_INTERNAL_ERROR;
    }
    return startup_result_;
  }

  int Stop() {
    running_ = false;
    if (worker_.joinable()) worker_.join();
    return BESIRO_MEDIA_OK;
  }

  BesiroMediaStats Stats() const {
    std::lock_guard<std::mutex> lock(stats_mutex_);
    return stats_;
  }

  std::string LastError() const {
    std::lock_guard<std::mutex> lock(error_mutex_);
    return last_error_;
  }

  std::string EncoderName() const {
    std::lock_guard<std::mutex> lock(info_mutex_);
    return encoder_name_;
  }

  std::string AdapterName() const {
    std::lock_guard<std::mutex> lock(info_mutex_);
    return adapter_name_;
  }

 private:
  void SetError(int code, const char* message) {
    error_code_ = code;
    std::lock_guard<std::mutex> lock(error_mutex_);
    last_error_ = message ? message : "unknown media engine error";
  }

  void run() {
    const HRESULT com_result =
        CoInitializeEx(nullptr, COINIT_MULTITHREADED | COINIT_DISABLE_OLE1DDE);
    if (FAILED(com_result)) {
      SetError(BESIRO_MEDIA_INTERNAL_ERROR, "CoInitializeEx failed");
      running_ = false;
      CompleteStartup(BESIRO_MEDIA_INTERNAL_ERROR);
      return;
    }
    const HRESULT mf_result = MFStartup(MF_VERSION, MFSTARTUP_FULL);
    if (FAILED(mf_result)) {
      SetError(BESIRO_MEDIA_INTERNAL_ERROR, "MFStartup failed");
      running_ = false;
      CoUninitialize();
      CompleteStartup(BESIRO_MEDIA_INTERNAL_ERROR);
      return;
    }
    SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_HIGHEST);

    if (!InitializeGraphics()) {
      const int startup_error = error_code_;
      Cleanup();
      running_ = false;
      CoUninitialize();
      CompleteStartup(startup_error);
      return;
    }
    if (!InitializeEncoder()) {
      const int startup_error = error_code_;
      Cleanup();
      running_ = false;
      CoUninitialize();
      CompleteStartup(startup_error);
      return;
    }
    CompleteStartup(BESIRO_MEDIA_OK);

    CaptureLoop();
    StopEncoder();
    Cleanup();
    CoUninitialize();
    running_ = false;
  }

  void CompleteStartup(int result) {
    {
      std::lock_guard<std::mutex> lock(startup_mutex_);
      startup_result_ = result;
      startup_complete_ = true;
    }
    startup_ov_.notify_all();
  }

  bool InitializeGraphics() {
    const UINT flags = D3D11_CREATE_DEVICE_BGRA_SUPPORT |
                       D3D11_CREATE_DEVICE_VIDEO_SUPPORT;
    D3D_FEATURE_LEVEL feature_level = {};
    HRESULT result = D3D11CreateDevice(
        nullptr, D3D_DRIVER_TYPE_HARDWARE, nullptr, flags, nullptr, 0,
        D3D11_SDK_VERSION, &device_, &feature_level, &context_);
    if (FAILED(result)) {
      SetError(BESIRO_MEDIA_D3D_FAILED, "D3D11CreateDevice failed");
      return false;
    }
    ComPtr<ID3D10Multithread> multithread;
    if (SUCCEEDED(context_.As(&multithread))) {
      multithread->SetMultithreadProtected(TRUE);
    }

    ComPtr<IDXGIDevice> dxgi_device;
    ComPtr<IDXGIAdapter> adapter;
    if (FAILED(device_.As(&dxgi_device)) ||
        FAILED(dxgi_device->GetAdapter(&adapter))) {
      SetError(BESIRO_MEDIA_D3D_FAILED, "Unable to acquire the DXGI adapter");
      return false;
    }
    DXGI_ADAPTER_DESC adapter_desc = {};
    if (SUCCEEDED(adapter->GetDesc(&adapter_desc))) {
      char encoded_name[256] = {};
      WideCharToMultiByte(CP_UTF8, 0, adapter_desc.Description, -1,
                          encoded_name,
                          static_cast<int>(std::size(encoded_name)), nullptr,
                          nullptr);
      std::lock_guard<std::mutex> lock(info_mutex_);
      adapter_name_ = encoded_name;
      adapter_luid_ = adapter_desc.AdapterLuid;
    }

    struct OutputCandidate {
      ComPtr<IDXGIOutput> output;
      DXGI_OUTPUT_DESC desc;
    };
    std::vector<OutputCandidate> outputs;
    for (UINT index = 0;; ++index) {
      ComPtr<IDXGIOutput> output;
      if (FAILED(adapter->EnumOutputs(index, &output))) break;
      DXGI_OUTPUT_DESC desc = {};
      if (SUCCEEDED(output->GetDesc(&desc)) && desc.AttachedToDesktop) {
        outputs.push_back({std::move(output), desc});
      }
    }
    if (outputs.empty()) {
      SetError(BESIRO_MEDIA_NO_DISPLAY, "No attached desktop output was found");
      return false;
    }

    std::stable_sort(
        outputs.begin(), outputs.end(),
        [](const OutputCandidate& left, const OutputCandidate& right) {
          const bool left_primary =
              left.desc.DesktopCoordinates.left == 0 &&
              left.desc.DesktopCoordinates.top == 0;
          const bool right_primary =
              right.desc.DesktopCoordinates.left == 0 &&
              right.desc.DesktopCoordinates.top == 0;
          if (left_primary != right_primary) return left_primary;
          if (left.desc.DesktopCoordinates.left !=
              right.desc.DesktopCoordinates.left) {
            return left.desc.DesktopCoordinates.left <
                   right.desc.DesktopCoordinates.left;
          }
          return left.desc.DesktopCoordinates.top <
                 right.desc.DesktopCoordinates.top;
        });
    if (config_.display_index >= outputs.size()) {
      SetError(BESIRO_MEDIA_NO_DISPLAY,
               "requested display index is outside the attached display list");
      return false;
    }
    const UINT selected = config_.display_index;
    output_ = outputs[selected].output;
    output_desc_ = outputs[selected].desc;
    const LONG raw_width =
        output_desc_.DesktopCoordinates.right - output_desc_.DesktopCoordinates.left;
    const LONG raw_height =
        output_desc_.DesktopCoordinates.bottom - output_desc_.DesktopCoordinates.top;
    if (raw_width <= 0 || raw_height <= 0) {
      SetError(BESIRO_MEDIA_NO_DISPLAY, "Selected display has invalid bounds");
      return false;
    }
    display_width_ = static_cast<UINT32>(raw_width) & ~1u;
    display_height_ = static_cast<UINT32>(raw_height) & ~1u;
    config_.width = std::min(config_.width, display_width_) & ~1u;
    config_.height = std::min(config_.height, display_height_) & ~1u;

    ComPtr<IDXGIOutput1> output1;
    result = output_.As(&output1);
    if (SUCCEEDED(result)) {
      result = output1->DuplicateOutput(device_.Get(), &duplication_);
    }
    if (FAILED(result)) {
      SetError(BESIRO_MEDIA_DUPLICATION_FAILED, "DuplicateOutput failed");
      return false;
    }

    if (!InitializeVideoProcessor()) return false;

    {
      std::lock_guard<std::mutex> lock(stats_mutex_);
      stats_.display_width = display_width_;
      stats_.display_height = display_height_;
    }
    return true;
  }

  bool InitializeVideoProcessor() {
    ComPtr<ID3D11VideoDevice> video_device;
    if (FAILED(device_.As(&video_device)) ||
        FAILED(context_.As(&video_context_))) {
      SetError(BESIRO_MEDIA_D3D_FAILED, "D3D11 video device is unavailable");
      return false;
    }

    ComPtr<ID3D11VideoProcessorEnumerator> enumerator;
    D3D11_VIDEO_PROCESSOR_CONTENT_DESC content = {};
    content.InputFrameFormat = D3D11_VIDEO_FRAME_FORMAT_PROGRESSIVE;
    content.InputWidth = display_width_;
    content.InputHeight = display_height_;
    content.OutputWidth = config_.width;
    content.OutputHeight = config_.height;
    content.Usage = D3D11_VIDEO_USAGE_PLAYBACK_NORMAL;
    HRESULT result =
        video_device->CreateVideoProcessorEnumerator(&content, &enumerator);
    if (SUCCEEDED(result)) {
      result = video_device->CreateVideoProcessor(
          enumerator.Get(), 0, &video_processor_);
    }
    if (FAILED(result)) {
      SetError(BESIRO_MEDIA_D3D_FAILED, "Unable to create the NV12 converter");
      return false;
    }
    video_processor_enumerator_ = enumerator;

    for (auto& entry : input_textures_) {
      D3D11_TEXTURE2D_DESC desc = {};
      desc.Width = config_.width;
      desc.Height = config_.height;
      desc.MipLevels = 1;
      desc.ArraySize = 1;
      desc.Format = DXGI_FORMAT_NV12;
      desc.SampleDesc.Count = 1;
      desc.Usage = D3D11_USAGE_DEFAULT;
      desc.MiscFlags = D3D11_RESOURCE_MISC_SHARED;
      desc.BindFlags = D3D11_BIND_RENDER_TARGET |
                       D3D11_BIND_SHADER_RESOURCE |
                       D3D11_BIND_VIDEO_ENCODER;
      result = device_->CreateTexture2D(&desc, nullptr, &entry.texture);
      if (FAILED(result)) {
        SetError(BESIRO_MEDIA_D3D_FAILED, "Unable to create NV12 textures");
        return false;
      }
      D3D11_VIDEO_PROCESSOR_OUTPUT_VIEW_DESC output_view_desc = {};
      output_view_desc.ViewDimension = D3D11_VPOV_DIMENSION_TEXTURE2D;
      result = video_device->CreateVideoProcessorOutputView(
          entry.texture.Get(), enumerator.Get(), &output_view_desc,
          &entry.output_view);
      if (FAILED(result)) {
        SetError(BESIRO_MEDIA_D3D_FAILED, "Unable to create NV12 output views");
        return false;
      }
    }
    return true;
  }

  bool InitializeEncoder() {
    MFT_REGISTER_TYPE_INFO input = {MFMediaType_Video, MFVideoFormat_NV12};
    MFT_REGISTER_TYPE_INFO output = {MFMediaType_Video, MFVideoFormat_H264};
    IMFActivate** activates = nullptr;
    UINT32 count = 0;
    HRESULT result = MFTEnumEx(
        MFT_CATEGORY_VIDEO_ENCODER,
        MFT_ENUM_FLAG_HARDWARE | MFT_ENUM_FLAG_SORTANDFILTER,
        &input, &output, &activates, &count);
    if (FAILED(result) || count == 0 || !activates) {
      if (activates) CoTaskMemFree(activates);
      SetError(BESIRO_MEDIA_ENCODER_FAILED, "No hardware H.264 encoder was found");
      return false;
    }

    result = E_FAIL;
    LPWSTR friendly_name = nullptr;
    UINT32 friendly_name_length = 0;
    const UINT64 selected_luid =
        (static_cast<UINT64>(
             static_cast<UINT32>(adapter_luid_.HighPart))
         << 32) |
        adapter_luid_.LowPart;
    wchar_t preferred_vendor[32] = {};
    if (GetEnvironmentVariableW(
            L"BESIRO_MEDIA_ENCODER_VENDOR", preferred_vendor,
            static_cast<DWORD>(std::size(preferred_vendor))) == 0) {
      GetEnvironmentVariableW(
          L"RC_MEDIA_ENCODER_VENDOR", preferred_vendor,
          static_cast<DWORD>(std::size(preferred_vendor)));
    }
    wchar_t preferred_index_text[16] = {};
    if (GetEnvironmentVariableW(
            L"BESIRO_MEDIA_ENCODER_INDEX", preferred_index_text,
            static_cast<DWORD>(std::size(preferred_index_text))) == 0) {
      GetEnvironmentVariableW(
          L"RC_MEDIA_ENCODER_INDEX", preferred_index_text,
          static_cast<DWORD>(std::size(preferred_index_text)));
    }
    const int preferred_index = preferred_index_text[0] != L'\0'
                                    ? _wtoi(preferred_index_text)
                                    : -1;
    for (int pass = 0; pass < 3 && FAILED(result); ++pass) {
      for (UINT32 index = 0; index < count && FAILED(result); ++index) {
        if (pass == 0 && preferred_index >= 0 &&
            index != static_cast<UINT32>(preferred_index)) {
          continue;
        }
        ComPtr<IMFAttributes> activate_attributes;
        const bool has_attributes = SUCCEEDED(
            activates[index]->QueryInterface(IID_PPV_ARGS(
                &activate_attributes)));
        if (!has_attributes) {
          if (pass < 2) continue;
        } else {
          UINT64 encoder_luid = 0;
          const bool has_luid = SUCCEEDED(activate_attributes->GetUINT64(
              MFT_ENUM_ADAPTER_LUID, &encoder_luid));
          if (pass == 0 && preferred_index >= 0) {
            // Explicit encoder index bypasses adapter affinity for diagnostics.
          } else if (pass == 0 && preferred_vendor[0] != L'\0') {
            LPWSTR vendor_id = nullptr;
            UINT32 vendor_length = 0;
            const HRESULT vendor_result = activates[index]->GetAllocatedString(
                MFT_ENUM_HARDWARE_VENDOR_ID_Attribute, &vendor_id,
                &vendor_length);
            bool vendor_matches =
                SUCCEEDED(vendor_result) && vendor_id &&
                _wcsicmp(vendor_id, preferred_vendor) == 0;
            CoTaskMemFree(vendor_id);
            LPWSTR encoder_name = nullptr;
            UINT32 encoder_name_length = 0;
            if (SUCCEEDED(activates[index]->GetAllocatedString(
                    MFT_FRIENDLY_NAME_Attribute, &encoder_name,
                    &encoder_name_length)) &&
                encoder_name) {
              vendor_matches =
                  vendor_matches ||
                  _wcsicmp(preferred_vendor, L"NVIDIA") == 0 &&
                      wcsstr(encoder_name, L"NVIDIA");
            }
            CoTaskMemFree(encoder_name);
            if (!vendor_matches) continue;
          } else if (pass == 0) {
            if (!has_luid || encoder_luid != selected_luid) continue;
          } else if (pass == 1) {
            if (preferred_vendor[0] != L'\0' && has_luid &&
                encoder_luid == selected_luid) {
              // Second pass: adapter match when the preferred vendor failed.
            } else {
              continue;
            }
          }
          activate_attributes->SetUINT32(MF_TRANSFORM_ASYNC_UNLOCK, TRUE);
          activate_attributes->SetUINT32(MF_LOW_LATENCY, TRUE);
        }
        result = activates[index]->ActivateObject(
            IID_PPV_ARGS(encoder_.ReleaseAndGetAddressOf()));
        if (SUCCEEDED(result)) {
          activates[index]->GetAllocatedString(
              MFT_FRIENDLY_NAME_Attribute, &friendly_name,
              &friendly_name_length);
          break;
        }
      }
    }
    for (UINT32 index = 0; index < count; ++index) activates[index]->Release();
    CoTaskMemFree(activates);
    if (FAILED(result)) {
      char detail[640] = {};
      snprintf(detail, std::size(detail),
               "Hardware encoder activation failed (0x%08lX)",
               static_cast<unsigned long>(result));
      SetError(BESIRO_MEDIA_ENCODER_FAILED, detail);
      return false;
    }
    if (friendly_name) {
      char encoded_name[256] = {};
      WideCharToMultiByte(CP_UTF8, 0, friendly_name, -1, encoded_name,
                          static_cast<int>(std::size(encoded_name)), nullptr,
                          nullptr);
      std::lock_guard<std::mutex> lock(info_mutex_);
      encoder_name_ = std::string(encoded_name) +
                      " candidates=" + std::to_string(count);
    }
    CoTaskMemFree(friendly_name);

    ComPtr<IMFAttributes> attributes;
    if (SUCCEEDED(encoder_->GetAttributes(&attributes))) {
      attributes->SetUINT32(MF_TRANSFORM_ASYNC_UNLOCK, TRUE);
      attributes->SetUINT32(MF_LOW_LATENCY, TRUE);
      attributes->SetUINT32(MF_SA_D3D11_AWARE, TRUE);
    }

    UINT reset_token = 0;
    result = MFCreateDXGIDeviceManager(&reset_token, &device_manager_);
    if (SUCCEEDED(result)) {
      result = device_manager_->ResetDevice(device_.Get(), reset_token);
    }
    if (SUCCEEDED(result)) {
      result = encoder_->ProcessMessage(
          MFT_MESSAGE_SET_D3D_MANAGER,
          reinterpret_cast<ULONG_PTR>(device_manager_.Get()));
    }
    if (FAILED(result)) {
      SetError(BESIRO_MEDIA_ENCODER_FAILED,
               "Unable to bind the encoder to the D3D11 device");
      return false;
    }

    if (!ConfigureEncoderTypes()) return false;
    if (FAILED(encoder_->GetInputStreamInfo(0, &input_stream_info_)) ||
        FAILED(encoder_->GetOutputStreamInfo(0, &output_stream_info_))) {
      SetError(BESIRO_MEDIA_ENCODER_FAILED, "Unable to query encoder streams");
      return false;
    }
    {
      UINT32 required_samples = 0;
      if (attributes) {
        attributes->GetUINT32(MF_SA_REQUIRED_SAMPLE_COUNT, &required_samples);
      }
      std::lock_guard<std::mutex> lock(info_mutex_);
      encoder_name_ +=
          " samples=" + std::to_string(required_samples) +
          " outputFlags=" + std::to_string(output_stream_info_.dwFlags);
    }
    encoder_->ProcessMessage(MFT_MESSAGE_COMMAND_FLUSH, 0);
    encoder_->ProcessMessage(MFT_MESSAGE_NOTIFY_BEGIN_STREAMING, 0);
    encoder_->ProcessMessage(MFT_MESSAGE_NOTIFY_START_OF_STREAM, 0);
    available_input_slots_ = 1;
    first_frame_ = true;
    return true;
  }

  bool ConfigureEncoderTypes() {
    ComPtr<IMFMediaType> output_type;
    HRESULT result = MFCreateMediaType(&output_type);
    if (SUCCEEDED(result)) {
      output_type->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Video);
      output_type->SetGUID(MF_MT_SUBTYPE, MFVideoFormat_H264);
      output_type->SetUINT32(MF_MT_AVG_BITRATE, config_.bitrate_kbps * 1000);
      output_type->SetUINT32(MF_MT_INTERLACE_MODE,
                             MFVideoInterlace_Progressive);
      output_type->SetUINT32(MF_MT_MPEG2_PROFILE, eAVEncH264VProfile_High);
      MFSetAttributeSize(output_type.Get(), MF_MT_FRAME_SIZE,
                         config_.width, config_.height);
      MFSetAttributeRatio(output_type.Get(), MF_MT_FRAME_RATE, config_.fps, 1);
      MFSetAttributeRatio(output_type.Get(), MF_MT_PIXEL_ASPECT_RATIO, 1, 1);
      result = encoder_->SetOutputType(0, output_type.Get(), 0);
    }
    if (FAILED(result)) {
      SetError(BESIRO_MEDIA_ENCODER_FAILED, "Encoder rejected H.264 output type");
      return false;
    }

    ComPtr<IMFMediaType> input_type;
    result = MFCreateMediaType(&input_type);
    if (SUCCEEDED(result)) {
      input_type->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Video);
      input_type->SetGUID(MF_MT_SUBTYPE, MFVideoFormat_NV12);
      input_type->SetUINT32(MF_MT_INTERLACE_MODE,
                            MFVideoInterlace_Progressive);
      MFSetAttributeSize(input_type.Get(), MF_MT_FRAME_SIZE,
                         config_.width, config_.height);
      MFSetAttributeRatio(input_type.Get(), MF_MT_FRAME_RATE, config_.fps, 1);
      MFSetAttributeRatio(input_type.Get(), MF_MT_PIXEL_ASPECT_RATIO, 1, 1);
      result = encoder_->SetInputType(0, input_type.Get(), 0);
    }
    if (FAILED(result)) {
      SetError(BESIRO_MEDIA_ENCODER_FAILED, "Encoder rejected NV12 input type");
      return false;
    }

    ComPtr<ICodecAPI> codec;
    if (SUCCEEDED(encoder_.As(&codec))) {
      SetCodecBool(codec.Get(), CODECAPI_AVLowLatencyMode, TRUE);
      SetCodecBool(codec.Get(), CODECAPI_AVEncCommonLowLatency, TRUE);
      SetCodecBool(codec.Get(), CODECAPI_AVEncCommonRealTime, TRUE);
      SetCodecUInt32(codec.Get(), CODECAPI_AVEncCommonRateControlMode,
                     eAVEncCommonRateControlMode_LowDelayVBR);
      SetCodecUInt32(codec.Get(), CODECAPI_AVEncCommonMeanBitRate,
                     config_.bitrate_kbps * 1000);
      SetCodecUInt32(codec.Get(), CODECAPI_AVEncCommonMaxBitRate,
                     config_.bitrate_kbps * 1000);
      SetCodecUInt32(codec.Get(), CODECAPI_AVEncCommonQualityVsSpeed, 25);
      SetCodecUInt32(codec.Get(), CODECAPI_AVEncMPVGOPSize, 300);
      SetCodecUInt32(codec.Get(), CODECAPI_AVEncMPVDefaultBPictureCount, 0);
      SetCodecUInt32(codec.Get(), CODECAPI_AVEncCommonMultipassMode, 0);
      SetCodecUInt32(codec.Get(), CODECAPI_AVEncVideoOutputFrameRate,
                     config_.fps);
      SetCodecUInt32(codec.Get(), CODECAPI_AVEncVideoOutputFrameRateConversion,
                     eAVEncVideoOutputFrameRateConversion_Disable);
      SetCodecBool(codec.Get(), CODECAPI_AVEncH264CABACEnable, TRUE);
    }
    return true;
  }

  static void SetCodecBool(ICodecAPI* codec,
                           const GUID& api,
                           BOOL enabled) {
    VARIANT value;
    VariantInit(&value);
    value.vt = VT_BOOL;
    value.boolVal = enabled ? VARIANT_TRUE : VARIANT_FALSE;
    codec->SetValue(&api, &value);
    VariantClear(&value);
  }

  static void SetCodecUInt32(ICodecAPI* codec,
                             const GUID& api,
                             ULONG value) {
    VARIANT variant;
    VariantInit(&variant);
    variant.vt = VT_UI4;
    variant.ulVal = value;
    codec->SetValue(&api, &variant);
    VariantClear(&variant);
  }

  void CaptureLoop() {
    auto last_stats = Clock::now();
    uint64_t frames_at_last_stats = 0;
    uint64_t encoded_at_last_stats = 0;
    while (running_) {
      PumpEncoderEvents();
      DXGI_OUTDUPL_FRAME_INFO frame_info = {};
      ComPtr<IDXGIResource> resource;
      const HRESULT result =
          duplication_->AcquireNextFrame(5, &frame_info, &resource);
      if (result == DXGI_ERROR_WAIT_TIMEOUT) {
        PumpEncoderEvents();
        continue;
      }
      if (result == DXGI_ERROR_ACCESS_LOST) {
        SetError(BESIRO_MEDIA_DUPLICATION_FAILED,
                 "DXGI duplication was lost; display topology changed");
        break;
      }
      if (FAILED(result)) {
        SetError(BESIRO_MEDIA_DUPLICATION_FAILED,
                 "AcquireNextFrame failed");
        break;
      }

      ComPtr<ID3D11Texture2D> desktop_texture;
      if (SUCCEEDED(resource.As(&desktop_texture))) {
        const int64_t capture_timestamp = NowMicroseconds();
        {
          std::lock_guard<std::mutex> lock(stats_mutex_);
          ++stats_.captured_frames;
        }
        QueueLatestFrame(desktop_texture.Get(), capture_timestamp);
      }
      duplication_->ReleaseFrame();
      PumpEncoderEvents();

      const auto now = Clock::now();
      const double elapsed =
          std::chrono::duration<double>(now - last_stats).count();
      if (elapsed >= 1.0) {
        std::lock_guard<std::mutex> lock(stats_mutex_);
        stats_.capture_fps =
            (stats_.captured_frames - frames_at_last_stats) / elapsed;
        stats_.encode_fps =
            (stats_.encoded_frames - encoded_at_last_stats) / elapsed;
        frames_at_last_stats = stats_.captured_frames;
        encoded_at_last_stats = stats_.encoded_frames;
        last_stats = now;
      }
    }
  }

  void QueueLatestFrame(ID3D11Texture2D* desktop_texture,
                        int64_t capture_timestamp_us) {
    D3D11_VIDEO_PROCESSOR_INPUT_VIEW_DESC input_view_desc = {};
    input_view_desc.ViewDimension = D3D11_VPIV_DIMENSION_TEXTURE2D;
    ComPtr<ID3D11VideoDevice> video_device;
    if (FAILED(device_.As(&video_device))) return;
    ComPtr<ID3D11VideoProcessorInputView> input_view;
    if (FAILED(video_device->CreateVideoProcessorInputView(
            desktop_texture, video_processor_enumerator_.Get(),
            &input_view_desc, &input_view))) {
      return;
    }

    if (pending_texture_index_ >= 0) {
      input_texture_in_use_[static_cast<size_t>(pending_texture_index_)] =
          false;
      pending_texture_index_ = -1;
      std::lock_guard<std::mutex> lock(stats_mutex_);
      ++stats_.dropped_frames;
    }
    int slot_index = -1;
    for (size_t offset = 0; offset < input_textures_.size(); ++offset) {
      const size_t candidate =
          (texture_index_ + offset) % input_textures_.size();
      if (!input_texture_in_use_[candidate]) {
        slot_index = static_cast<int>(candidate);
        break;
      }
    }
    if (slot_index < 0) {
      std::lock_guard<std::mutex> lock(stats_mutex_);
      ++stats_.dropped_frames;
      return;
    }
    texture_index_ = static_cast<size_t>(slot_index + 1) %
                     input_textures_.size();
    auto& slot = input_textures_[static_cast<size_t>(slot_index)];
    D3D11_VIDEO_PROCESSOR_STREAM stream = {};
    stream.Enable = TRUE;
    stream.pInputSurface = input_view.Get();
    const auto convert_start = Clock::now();
    const HRESULT elt_result = video_context_->VideoProcessorBlt(
        video_processor_.Get(), slot.output_view.Get(), 0, 1, &stream);
    if (FAILED(elt_result)) {
      std::lock_guard<std::mutex> lock(stats_mutex_);
      ++stats_.dropped_frames;
      return;
    }
    const double convert_ms =
        std::chrono::duration<double, std::milli>(Clock::now() - convert_start)
            .count();
    {
      std::lock_guard<std::mutex> lock(stats_mutex_);
      ++stats_.converted_frames;
      const double old_average = stats_.average_convert_ms;
      const double count = static_cast<double>(stats_.converted_frames);
      stats_.average_convert_ms =
          old_average + (convert_ms - old_average) / count;
    }
    input_texture_in_use_[static_cast<size_t>(slot_index)] = true;
    pending_texture_index_ = slot_index;
    pending_timestamp_us_ = capture_timestamp_us;
    TrySubmitPendingFrame();
  }

  void TrySubmitPendingFrame() {
    if (!encoder_ || available_input_slots_ <= 0 ||
        pending_texture_index_ < 0) {
      return;
    }
    const int slot_index = pending_texture_index_;
    auto& texture = input_textures_[static_cast<size_t>(slot_index)].texture;
    ComPtr<IMFMediaBuffer> buffer;
    HRESULT result = MFCreateDXGISurfaceBuffer(
        __uuidof(ID3D11Texture2D), texture.Get(), 0, FALSE, &buffer);
    if (FAILED(result)) {
      pending_texture_index_ = -1;
      input_texture_in_use_[static_cast<size_t>(slot_index)] = false;
      return;
    }
    DWORD buffer_length = 0;
    if (SUCCEEDED(buffer->GetMaxLength(&buffer_length))) {
      buffer->SetCurrentLength(buffer_length);
    }
    ComPtr<IMFSample> sample;
    result = MFCreateSample(&sample);
    if (SUCCEEDED(result)) result = sample->AddBuffer(buffer.Get());
    if (FAILED(result)) {
      pending_texture_index_ = -1;
      input_texture_in_use_[static_cast<size_t>(slot_index)] = false;
      return;
    }
    sample->SetSampleTime(pending_timestamp_us_ * 10);
    sample->SetSampleDuration(10'000'000LL / config_.fps);
    if (first_frame_) {
      ComPtr<ICodecAPI> codec;
      VARIANT value;
      VariantInit(&value);
      value.vt = VT_UI4;
      value.ulVal = 1;
      if (SUCCEEDED(encoder_.As(&codec))) {
        codec->SetValue(&CODECAPI_AVEncVideoForceKeyFrame, &value);
      }
      VariantClear(&value);
      first_frame_ = false;
    }

    result = encoder_->ProcessInput(0, sample.Get(), 0);
    if (result == MF_E_NOTACCEPTING) {
      available_input_slots_ = 0;
      return;
    }
    if (FAILED(result)) {
      pending_texture_index_ = -1;
      input_texture_in_use_[static_cast<size_t>(slot_index)] = false;
      std::lock_guard<std::mutex> lock(stats_mutex_);
      ++stats_.dropped_frames;
      return;
    }
    const int submitted_texture = slot_index;
    pending_texture_index_ = -1;
    if (available_input_slots_ > 0) --available_input_slots_;
    in_flight_inputs_.push_back(
        {submitted_texture, pending_timestamp_us_});
    ProcessEncoderOutput();
  }

  void PumpEncoderEvents() {
    ComPtr<IMFMediaEventGenerator> generator;
    if (FAILED(encoder_.As(&generator))) {
      ProcessEncoderOutput();
      return;
    }
    for (;;) {
      ComPtr<IMFMediaEvent> event;
      const HRESULT result =
          generator->GetEvent(MF_EVENT_FLAG_NO_WAIT, &event);
      if (result == MF_E_NO_EVENTS_AVAILABLE) break;
      if (FAILED(result)) break;
      MediaEventType type = MEUnknown;
      event->GetType(&type);
      if (type == METransformNeedInput) {
        ++available_input_slots_;
        TrySubmitPendingFrame();
        ProcessEncoderOutput();
      } else if (type == METransformHaveOutput) {
        ProcessEncoderOutput();
      } else if (type == MEError) {
        SetError(BESIRO_MEDIA_ENCODER_FAILED, "Encoder reported an error");
        running_ = false;
      }
    }
  }

  void ProcessEncoderOutput() {
    for (;;) {
      MFT_OUTPUT_DATA_BUFFER output = {};
      ComPtr<IMFSample> sample;
      const bool provides_samples =
          output_stream_info_.dwFlags & MFT_OUTPUT_STREAM_PROVIDES_SAMPLES;
      if (!provides_samples) {
        if (FAILED(MFCreateSample(&sample))) return;
        ComPtr<IMFMediaBuffer> buffer;
        if (FAILED(MFCreateMemoryBuffer(output_stream_info_.cbSize, &buffer))) {
          return;
        }
        if (FAILED(sample->AddBuffer(buffer.Get()))) return;
        output.pSample = sample.Get();
      }
      DWORD status = 0;
      const HRESULT result = encoder_->ProcessOutput(0, 1, &output, &status);
      if (result == MF_E_TRANSFORM_STREAM_CHANGE) {
        ConfigureEncoderTypes();
        continue;
      }
      if (result == MF_E_TRANSFORM_NEED_MORE_INPUT ||
          result == MF_E_NOTACCEPTING) {
        break;
      }
      if (FAILED(result) || !output.pSample) break;

      ComPtr<IMFMediaBuffer> contiguous;
      if (FAILED(output.pSample->ConvertToContiguousBuffer(&contiguous))) break;
      BYTE* bytes = nullptr;
      DWORD max_length = 0;
      DWORD current_length = 0;
    if (FAILED(contiguous->Lock(&bytes, &max_length, &current_length))) break;
      const int64_t encode_timestamp = NowMicroseconds();
      EncoderInput completed_input = {};
      if (!in_flight_inputs_.empty()) {
        completed_input = in_flight_inputs_.front();
        in_flight_inputs_.pop_front();
      }
      const int64_t input_timestamp =
          completed_input.texture_index >= 0
              ? completed_input.timestamp_us
              : encode_timestamp;
      const int is_keyframe = DetectKeyframe(bytes, current_length);
      callback_(bytes, current_length, input_timestamp, encode_timestamp,
                is_keyframe, user_data_);
      contiguous->Unlock();
      if (completed_input.texture_index >= 0) {
        input_texture_in_use_[
            static_cast<size_t>(completed_input.texture_index)] = false;
      }
      {
        std::lock_guard<std::mutex> lock(stats_mutex_);
        ++stats_.encoded_frames;
        stats_.encoded_bytes += current_length;
        if (output.pSample->GetSampleTime(&last_sample_time_) == S_OK) {
          const double latency_ms =
              static_cast<double>(encode_timestamp - input_timestamp) / 1000.0;
          const double count =
              static_cast<double>(stats_.encoded_frames);
          stats_.average_encode_latency_ms +=
              (latency_ms - stats_.average_encode_latency_ms) / count;
        }
      }
      if (output.pEvents) output.pEvents->Release();
      if (provides_samples && output.pSample) output.pSample->Release();
    }
  }

  static int DetectKeyframe(const BYTE* data, size_t size) {
    if (!data || size < 5) return 0;
    for (size_t index = 0; index + 4 < size; ++index) {
      if (data[index] != 0 || data[index + 1] != 0) continue;
      const size_t nal_start =
          data[index + 2] == 1 ? index + 3
                                : (data[index + 2] == 0 && data[index + 3] == 1
                                       ? index + 4
                                       : size);
      if (nal_start >= size) continue;
      const int nal_type = data[nal_start] & 0x1F;
      if (nal_type == 5 || nal_type == 7) return 1;
    }
    return 0;
  }

  void StopEncoder() {
    if (!encoder_) return;
    encoder_->ProcessMessage(MFT_MESSAGE_NOTIFY_END_OF_STREAM, 0);
    encoder_->ProcessMessage(MFT_MESSAGE_COMMAND_DRAIN, 0);
    PumpEncoderEvents();
    encoder_->ProcessMessage(MFT_MESSAGE_NOTIFY_END_STREAMING, 0);
    encoder_.Reset();
  }

  void Cleanup() {
    duplication_.Reset();
    video_processor_.Reset();
    for (auto& entry : input_textures_) {
      entry.output_view.Reset();
      entry.texture.Reset();
    }
    device_manager_.Reset();
    video_processor_enumerator_.Reset();
    video_context_.Reset();
    context_.Reset();
    device_.Reset();
    output_.Reset();
    MFShutdown();
  }

  struct InputTexture {
    ComPtr<ID3D11Texture2D> texture;
    ComPtr<ID3D11VideoProcessorOutputView> output_view;
  };

  BesiroMediaConfig config_ = {};
  BesiroMediaPacketCallback callback_ = nullptr;
  void* user_data_ = nullptr;
  std::thread worker_;
  std::atomic<bool> running_{false};
  int error_code_ = BESIRO_MEDIA_OK;
  mutable std::mutex error_mutex_;
  std::string last_error_;
  mutable std::mutex info_mutex_;
  std::string encoder_name_;
  std::string adapter_name_;
  LUID adapter_luid_ = {};
  mutable std::mutex stats_mutex_;
  std::mutex startup_mutex_;
  std::condition_variable startup_ov_;
  bool startup_complete_ = false;
  int startup_result_ = BESIRO_MEDIA_INTERNAL_ERROR;
  BesiroMediaStats stats_ = {};

  ComPtr<ID3D11Device> device_;
  ComPtr<ID3D11DeviceContext> context_;
  ComPtr<ID3D11VideoContext> video_context_;
  ComPtr<ID3D11VideoProcessor> video_processor_;
  ComPtr<ID3D11VideoProcessorEnumerator> video_processor_enumerator_;
  ComPtr<IDXGIOutput> output_;
  DXGI_OUTPUT_DESC output_desc_ = {};
  ComPtr<IDXGIOutputDuplication> duplication_;
  UINT32 display_width_ = 0;
  UINT32 display_height_ = 0;

  ComPtr<IMFTransform> encoder_;
  ComPtr<IMFDXGIDeviceManager> device_manager_;
  MFT_INPUT_STREAM_INFO input_stream_info_ = {};
  MFT_OUTPUT_STREAM_INFO output_stream_info_ = {};
  int available_input_slots_ = 0;
  int pending_texture_index_ = -1;
  int64_t pending_timestamp_us_ = 0;
  bool first_frame_ = true;
  struct EncoderInput {
    int texture_index = -1;
    int64_t timestamp_us = 0;
  };
  std::deque<EncoderInput> in_flight_inputs_;
  LONGLONG last_sample_time_ = 0;
  std::array<InputTexture, kInputTexturePoolSize> input_textures_;
  std::array<bool, kInputTexturePoolSize> input_texture_in_use_ = {};
  size_t texture_index_ = 0;
};

MediaEngine g_engine;

}  // namespace

extern "C" {

BESIRO_MEDIA_ENGINE_API int32_t besiro_media_start(
    const BesiroMediaConfig* config,
    BesiroMediaPacketCallback callback,
    void* user_data) {
  if (!config || !callback) return BESIRO_MEDIA_INVALID_ARGUMENT;
  return g_engine.Start(*config, callback, user_data);
}

BESIRO_MEDIA_ENGINE_API int32_t besiro_media_stop(void) {
  return g_engine.Stop();
}

BESIRO_MEDIA_ENGINE_API int32_t besiro_media_get_stats(BesiroMediaStats* stats) {
  if (!stats) return BESIRO_MEDIA_INVALID_ARGUMENT;
  *stats = g_engine.Stats();
  return BESIRO_MEDIA_OK;
}

BESIRO_MEDIA_ENGINE_API const char* besiro_media_encoder_name(void) {
  static thread_local std::string name;
  name = g_engine.EncoderName();
  return name.c_str();
}

BESIRO_MEDIA_ENGINE_API const char* besiro_media_adapter_name(void) {
  static thread_local std::string name;
  name = g_engine.AdapterName();
  return name.c_str();
}

BESIRO_MEDIA_ENGINE_API const char* besiro_media_last_error(void) {
  static thread_local std::string error;
  error = g_engine.LastError();
  return error.c_str();
}

}  // extern "C"

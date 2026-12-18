#include <windows.h>
#include <mfapi.h>
#include <mferror.h>
#include <mfidl.h>
#include <mfobjects.h>
#include <mftransform.h>
#include <wrl/client.h>

#include <cstdio>
#include <iterator>
#include <string>
#include <vector>

namespace {

std::wstring GuidToString(const GUID& guid) {
  wchar_t buffer[64] = {};
  StringFromGUID2(guid, buffer, static_cast<int>(std::size(buffer)));
  return buffer;
}

void Enumerate(const GUID& subtype,
               const wchar_t* label,
               UINT32 flags) {
  MFT_REGISTER_TYPE_INFO input = {MFMediaType_Video, subtype};
  MFT_REGISTER_TYPE_INFO output = {MFMediaType_Video, MFVideoFormat_H264};
  IMFActivate** encoders = nullptr;
  UINT32 count = 0;
  const HRESULT result =
      MFTEnumEx(MFT_CATEGORY_VIDEO_ENCODER, flags, &input, &output,
                &encoders, &count);
  if (FAILED(result)) {
    std::wprintf(L"%s: enumeration failed 0x%08lX\n", label,
                 static_cast<unsigned long>(result));
    return;
  }

  std::wprintf(L"%s: %u encoder(s)\n", label, count);
  for (UINT32 index = 0; index < count; index++) {
    LPWSTR name = nullptr;
    UINT32 name_length = 0;
    GUID transform = {};
    if (SUCCEEDED(encoders[index]->GetAllocatedString(
            MFT_FRIENDLY_NAME_Attribute, &name, &name_length))) {
      std::wprintf(L"  [%u] %s\n", index, name);
      CoTaskMemFree(name);
    } else {
      std::wprintf(L"  [%u] (unnamed)\n", index);
    }

    if (SUCCEEDED(encoders[index]->GetGUID(MFT_TRANSFORM_CLSID_Attribute,
                                           &transform))) {
      std::wprintf(L"      CLSID: %s\n", GuidToString(transform).c_str());
    }
    Microsoft::WRL::ComPtr<IMFAttributes> attributes;
    HRESULT activate_result =
        encoders[index]->QueryInterface(IID_PPV_ARGS(&attributes));
    if (SUCCEEDED(activate_result)) {
      activate_result =
          attributes->SetUINT32(MF_TRANSFORM_ASYNC_UNLOCK, TRUE);
    }
    Microsoft::WRL::ComPtr<IMFTransform> transform_object;
    if (SUCCEEDED(activate_result)) {
      activate_result = encoders[index]->ActivateObject(
          IID_PPV_ARGS(&transform_object));
    }
    std::wprintf(L"      Activate: 0x%08lX\n",
                 static_cast<unsigned long>(activate_result));
    encoders[index]->Release();
  }
  CoTaskMemFree(encoders);
}

}  // namespace

int wmain() {
  HRESULT result = MFStartup(MF_VERSION);
  if (FAILED(result)) {
    std::wprintf(L"MFStartup failed 0x%08lX\n",
                 static_cast<unsigned long>(result));
    return 1;
  }

  constexpr UINT32 kHardware = MFT_ENUM_FLAG_HARDWARE |
                               MFT_ENUM_FLAG_SORTANDFILTER;
  Enumerate(MFVideoFormat_NV12, L"NV12 hardware encoders", kHardware);
  Enumerate(MFVideoFormat_ARGB32, L"ARGB32 hardware encoders", kHardware);
  Enumerate(MFVideoFormat_RGB32, L"RGB32 hardware encoders", kHardware);

  MFShutdown();
  return 0;
}

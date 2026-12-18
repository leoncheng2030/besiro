#include <windows.h>

#include <objbase.h>
#include <uiautomation.h>

extern "C" __declspec(dllexport) int __cdecl besiro_input_focus_is_text_input(
    void) {
  static bool s_initialized = false;
  static IUIAutomation* s_automation = nullptr;
  static bool s_available = false;

  if (!s_initialized) {
    s_initialized = true;
    const HRESULT com_result = CoInitializeEx(
        nullptr, COINIT_MULTITHREADED | COINIT_DISABLE_OLE1DDE);
    (void)com_result;
    const HRESULT create_result =
        CoCreateInstance(CLSID_CUIAutomation, nullptr, CLSCTX_INPROC_SERVER,
                         IID_IUIAutomation,
                         reinterpret_cast<void**>(&s_automation));
    s_available = SUCCEEDED(create_result) && s_automation != nullptr;
  }

  if (!s_available || s_automation == nullptr) return 0;

  IUIAutomationElement* element = nullptr;
  HRESULT result = s_automation->GetFocusedElement(&element);
  if (FAILED(result) || element == nullptr) return 0;

  CONTROLTYPEID type = 0;
  result = element->get_CurrentControlType(&type);
  element->Release();
  if (FAILED(result)) return 0;

  return (type == UIA_EditControlTypeId || type == UIA_DocumentControlTypeId ||
          type == UIA_ComboBoxControlTypeId)
             ? 1
             : 0;
}

BOOL APIENTRY DllMain(HMODULE module, DWORD reason, LPVOID reserved) {
  (void)module;
  (void)reason;
  (void)reserved;
  return TRUE;
}

// DLL 自注册（按微软 SampleIME 的 TSF 注册套路，MIT 兼容）：
//   1) COM 进程内服务器（写 HKLM\Software\Classes\CLSID\{...}\InprocServer32，需安装器提权；失败退回 HKCU）
//   2) ITfInputProcessorProfileMgr::RegisterProfile（写 HKLM\SOFTWARE\Microsoft\CTF\TIP，bEnabledByDefault=TRUE
//      让语言切换器里直接可见，避免只有"注册"没"安装"的半安装态）
//   3) ITfCategoryMgr::RegisterCategory(GUID_TFCAT_TIP_KEYBOARD)
// 旧实现用的是 XP 时代的 ITfInputProcessorProfiles::Register/AddLanguageProfile + 只写 HKCU，
// 语言栏里选不到，正是"装了打不出中文"的根因之一。
#include <windows.h>
#include <msctf.h>
#include <string>
#include "tsf/Guids.h"

static std::wstring ModulePath() {
  wchar_t p[MAX_PATH] = {0};
  HMODULE h = nullptr;
  GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                     (LPCWSTR)&ModulePath, &h);
  GetModuleFileNameW(h, p, MAX_PATH);
  return p;
}

static bool WriteComServer(HKEY root, const std::wstring& dll, const std::wstring& clsid) {
  std::wstring key = L"Software\\Classes\\CLSID\\" + clsid + L"\\InprocServer32";
  HKEY hk = nullptr;
  if (RegCreateKeyExW(root, key.c_str(), 0, nullptr, 0, KEY_WRITE, nullptr, &hk, nullptr) != ERROR_SUCCESS)
    return false;
  RegSetValueExW(hk, nullptr, 0, REG_SZ, (const BYTE*)dll.c_str(), (DWORD)((dll.size() + 1) * sizeof(wchar_t)));
  const wchar_t* tm = L"Apartment";
  RegSetValueExW(hk, L"ThreadingModel", 0, REG_SZ, (const BYTE*)tm, (DWORD)((wcslen(tm) + 1) * sizeof(wchar_t)));
  RegCloseKey(hk);
  return true;
}

STDAPI DllRegisterServer() {
  const std::wstring dll = ModulePath();
  wchar_t clsid[64] = {0};
  StringFromGUID2(CLSID_FangTextService, clsid, 64);

  // 1) COM 服务器：优先 HKLM（提权时成功，所有进程/提权应用都能加载），否则 HKCU
  if (!WriteComServer(HKEY_LOCAL_MACHINE, dll, clsid))
    WriteComServer(HKEY_CURRENT_USER, dll, clsid);

  // 2) 注册语言档案（RegisterProfile，写 HKLM\CTF\TIP，需提权）
  ITfInputProcessorProfileMgr* mgr = nullptr;
  if (SUCCEEDED(CoCreateInstance(CLSID_TF_InputProcessorProfiles, nullptr, CLSCTX_INPROC_SERVER,
                                 IID_ITfInputProcessorProfileMgr, (void**)&mgr)) && mgr) {
    const wchar_t* desc = L"小方输入法";
    mgr->RegisterProfile(CLSID_FangTextService, 0x0804 /*zh-CN*/, GUID_FangProfile, desc,
                         (ULONG)wcslen(desc), dll.c_str(), (ULONG)dll.size(), 0, nullptr, 0,
                         TRUE /*enabledByDefault→语言切换器可见*/, 0);
    mgr->Release();
  }

  // 3) 归到「键盘输入法」类别
  ITfCategoryMgr* cat = nullptr;
  if (SUCCEEDED(CoCreateInstance(CLSID_TF_CategoryMgr, nullptr, CLSCTX_INPROC_SERVER,
                                 IID_ITfCategoryMgr, (void**)&cat)) && cat) {
    cat->RegisterCategory(CLSID_FangTextService, GUID_TFCAT_TIP_KEYBOARD, CLSID_FangTextService);
    cat->Release();
  }

  return S_OK;
}

STDAPI DllUnregisterServer() {
  ITfInputProcessorProfileMgr* mgr = nullptr;
  if (SUCCEEDED(CoCreateInstance(CLSID_TF_InputProcessorProfiles, nullptr, CLSCTX_INPROC_SERVER,
                                 IID_ITfInputProcessorProfileMgr, (void**)&mgr)) && mgr) {
    mgr->UnregisterProfile(CLSID_FangTextService, 0x0804, GUID_FangProfile, 0);
    mgr->Release();
  }
  ITfCategoryMgr* cat = nullptr;
  if (SUCCEEDED(CoCreateInstance(CLSID_TF_CategoryMgr, nullptr, CLSCTX_INPROC_SERVER,
                                 IID_ITfCategoryMgr, (void**)&cat)) && cat) {
    cat->UnregisterCategory(CLSID_FangTextService, GUID_TFCAT_TIP_KEYBOARD, CLSID_FangTextService);
    cat->Release();
  }
  wchar_t clsid[64] = {0};
  StringFromGUID2(CLSID_FangTextService, clsid, 64);
  std::wstring key = std::wstring(L"Software\\Classes\\CLSID\\") + clsid;
  RegDeleteTreeW(HKEY_CURRENT_USER, key.c_str());
  RegDeleteTreeW(HKEY_LOCAL_MACHINE, key.c_str());
  return S_OK;
}

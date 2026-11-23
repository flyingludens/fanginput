// fang-input Windows TSF 文本服务：ITfTextInputProcessor + KeyEventSink + ThreadMgrEventSink。
// 组合串内联显示未做（不设 ITfComposition），拼音预编辑/候选显示在候选窗，选词后直接上屏。
#include <windows.h>
#include <msctf.h>
#include <new>
#include <string>
#include <oleauto.h>

#include "engine/RimeEngine.h"
#include "ui/CandidateWindow.h"
#include "core/Keysym.h"
#include "tsf/Guids.h"

static LONG g_cRefDll = 0;

namespace {
std::wstring Utf8ToWide(const std::string& s) {
  if (s.empty()) return L"";
  int n = MultiByteToWideChar(CP_UTF8, 0, s.c_str(), (int)s.size(), nullptr, 0);
  std::wstring w(n, L'\0');
  MultiByteToWideChar(CP_UTF8, 0, s.c_str(), (int)s.size(), &w[0], n);
  return w;
}
std::string WideToUtf8(const std::wstring& w) {
  if (w.empty()) return "";
  int n = WideCharToMultiByte(CP_UTF8, 0, w.c_str(), (int)w.size(), nullptr, 0, nullptr, nullptr);
  std::string s(n, '\0');
  WideCharToMultiByte(CP_UTF8, 0, w.c_str(), (int)w.size(), &s[0], n, nullptr, nullptr);
  return s;
}
}  // namespace

class TextService;

// 编辑会话：把已提交文本插入当前选择处。
class CInsertSession final : public ITfEditSession {
 public:
  CInsertSession(TextService* svc, std::wstring text) : svc_(svc), text_(std::move(text)) {}
  STDMETHODIMP QueryInterface(REFIID riid, void** ppv) override {
    if (ppv == nullptr) return E_INVALIDARG;
    if (IsEqualIID(riid, IID_IUnknown) || IsEqualIID(riid, IID_ITfEditSession)) {
      *ppv = static_cast<ITfEditSession*>(this); AddRef(); return S_OK;
    }
    *ppv = nullptr; return E_NOINTERFACE;
  }
  STDMETHODIMP_(ULONG) AddRef() override { return InterlockedIncrement(&ref_); }
  STDMETHODIMP_(ULONG) Release() override { LONG c = InterlockedDecrement(&ref_); if (c == 0) delete this; return c; }
  STDMETHODIMP DoEditSession(TfEditCookie ec) override;

 private:
  ~CInsertSession() = default;
  LONG ref_ = 1;
  TextService* svc_;
  std::wstring text_;
};

class TextService final : public ITfTextInputProcessor,
                          public ITfKeyEventSink,
                          public ITfThreadMgrEventSink {
 public:
  TextService() = default;

  // IUnknown
  STDMETHODIMP QueryInterface(REFIID riid, void** ppv) override {
    if (ppv == nullptr) return E_INVALIDARG;
    *ppv = nullptr;
    if (IsEqualIID(riid, IID_IUnknown) || IsEqualIID(riid, IID_ITfTextInputProcessor))
      *ppv = static_cast<ITfTextInputProcessor*>(this);
    else if (IsEqualIID(riid, IID_ITfKeyEventSink))
      *ppv = static_cast<ITfKeyEventSink*>(this);
    else if (IsEqualIID(riid, IID_ITfThreadMgrEventSink))
      *ppv = static_cast<ITfThreadMgrEventSink*>(this);
    else
      return E_NOINTERFACE;
    AddRef();
    return S_OK;
  }
  STDMETHODIMP_(ULONG) AddRef() override { return InterlockedIncrement(&ref_); }
  STDMETHODIMP_(ULONG) Release() override { LONG c = InterlockedDecrement(&ref_); if (c == 0) delete this; return c; }

  // ITfTextInputProcessor
  STDMETHODIMP Activate(ITfThreadMgr* ptim, TfClientId tid) override {
    thread_mgr_ = ptim;
    client_id_ = tid;
    if (ptim->QueryInterface(IID_ITfKeystrokeMgr, (void**)&keystroke_mgr_) == S_OK && keystroke_mgr_ != nullptr) {
      keystroke_mgr_->AdviseKeyEventSink(tid, static_cast<ITfKeyEventSink*>(this), TRUE);
    }
    if (ptim->QueryInterface(IID_ITfSource, (void**)&thread_source_) == S_OK && thread_source_ != nullptr) {
      thread_source_->AdviseSink(IID_ITfThreadMgrEventSink,
                                 static_cast<IUnknown*>(static_cast<ITfThreadMgrEventSink*>(this)), &thread_cookie_);
    }
    OpenKeyboardCompartment();
    InitEngine();
    return S_OK;
  }
  STDMETHODIMP Deactivate() override {
    if (keystroke_mgr_ != nullptr) {
      keystroke_mgr_->UnadviseKeyEventSink(client_id_);
      keystroke_mgr_->Release();
      keystroke_mgr_ = nullptr;
    }
    if (thread_source_ != nullptr) { thread_source_->UnadviseSink(thread_cookie_); thread_source_->Release(); thread_source_ = nullptr; }
    thread_mgr_ = nullptr;
    if (context_ != nullptr) { context_->Release(); context_ = nullptr; }
    cand_.Hide();
    fang::RimeEngine::Instance().Shutdown();
    return S_OK;
  }

  // ITfKeyEventSink
  STDMETHODIMP OnSetFocus(BOOL /*fForeground*/) override { return S_OK; }
  STDMETHODIMP OnTestKeyDown(ITfContext* pic, WPARAM wParam, LPARAM, BOOL* pfEaten) override {
    if (pfEaten == nullptr) return E_INVALIDARG;
    *pfEaten = ShouldHandle((UINT)wParam) ? TRUE : FALSE;
    return S_OK;
  }
  STDMETHODIMP OnKeyDown(ITfContext* pic, WPARAM wParam, LPARAM, BOOL* pfEaten) override {
    if (pfEaten == nullptr) return E_INVALIDARG;
    *pfEaten = HandleKey(pic, (UINT)wParam) ? TRUE : FALSE;
    return S_OK;
  }
  STDMETHODIMP OnTestKeyUp(ITfContext*, WPARAM, LPARAM, BOOL* pfEaten) override {
    if (pfEaten) *pfEaten = FALSE;
    return S_OK;
  }
  STDMETHODIMP OnKeyUp(ITfContext*, WPARAM, LPARAM, BOOL* pfEaten) override {
    if (pfEaten) *pfEaten = FALSE;
    return S_OK;
  }
  STDMETHODIMP OnPreservedKey(ITfContext*, REFGUID, BOOL* pfEaten) override {
    if (pfEaten) *pfEaten = FALSE;
    return S_OK;
  }

  // ITfThreadMgrEventSink
  STDMETHODIMP OnInitDocumentMgr(ITfDocumentMgr*) override { return S_OK; }
  STDMETHODIMP OnUninitDocumentMgr(ITfDocumentMgr*) override { return S_OK; }
  STDMETHODIMP OnSetFocus(ITfDocumentMgr* focus, ITfDocumentMgr*) override {
    if (context_ != nullptr) { context_->Release(); context_ = nullptr; }
    if (focus != nullptr) focus->GetTop(&context_);
    fang::RimeEngine::Instance().ClearComposition();
    cand_.Hide();
    composing_ = false;
    return S_OK;
  }
  STDMETHODIMP OnPushContext(ITfContext* pic) override { return S_OK; }
  STDMETHODIMP OnPopContext(ITfContext*) override { return S_OK; }

  // 供 CInsertSession 调用
  void DoInsert(TfEditCookie ec, const std::wstring& text) {
    if (context_ == nullptr) return;
    TF_SELECTION sel{};
    ULONG fetched = 0;
    if (SUCCEEDED(context_->GetSelection(ec, TF_DEFAULT_SELECTION, 1, &sel, &fetched)) && fetched > 0 && sel.range != nullptr) {
      sel.range->SetText(ec, 0, text.c_str(), (LONG)text.size());
      sel.range->Release();
    }
  }

 private:
  ~TextService() = default;

  // 打开"键盘开/关"隔间（GUID_COMPARTMENT_KEYBOARD_OPENCLOSE）：不打开的话输入法可能处于
  // 关闭/英文直通态，字母不进引擎 → "打不出中文"。SampleIME/Weasel 激活时都会置为打开。
  void OpenKeyboardCompartment() {
    ITfCompartmentMgr* cm = nullptr;
    if (thread_mgr_ == nullptr) return;
    if (SUCCEEDED(thread_mgr_->QueryInterface(IID_ITfCompartmentMgr, (void**)&cm)) && cm != nullptr) {
      ITfCompartment* comp = nullptr;
      if (SUCCEEDED(cm->GetCompartment(GUID_COMPARTMENT_KEYBOARD_OPENCLOSE, &comp)) && comp != nullptr) {
        VARIANT v; VariantInit(&v); v.vt = VT_I4; v.lVal = 1;
        comp->SetValue(client_id_, &v);
        comp->Release();
      }
      cm->Release();
    }
  }

  void InitEngine() {
    wchar_t appdata[MAX_PATH] = {0};
    GetEnvironmentVariableW(L"APPDATA", appdata, MAX_PATH);
    const std::string user = WideToUtf8(std::wstring(appdata) + L"\\Rime");
    fang::RimeEngine::Instance().Setup(user, user);  // shared/user 同目录（安装时把方案放进这里）
  }

  bool ShouldHandle(UINT vk) const {
    if (GetKeyState(VK_CONTROL) & 0x8000) return false;
    if (GetKeyState(VK_MENU) & 0x8000) return false;
    bool alpha = (vk >= 'A' && vk <= 'Z');
    bool digit = (vk >= '0' && vk <= '9');
    bool named = (vk == VK_SPACE || vk == VK_BACK || vk == VK_RETURN || vk == VK_ESCAPE);
    return alpha || digit || named;
  }

  void InsertCommit() {
    std::string commit = fang::RimeEngine::Instance().TakeCommit();
    if (commit.empty() || context_ == nullptr) return;
    auto* session = new (std::nothrow) CInsertSession(this, Utf8ToWide(commit));
    if (session == nullptr) return;
    HRESULT hr = S_OK;
    context_->RequestEditSession(client_id_, session, TF_ES_SYNC | TF_ES_READWRITE, &hr);
    session->Release();
  }

  void RefreshUI() {
    auto snap = fang::RimeEngine::Instance().GetSnapshot();
    composing_ = snap.hasComposition;
    if (!composing_ || snap.candidates.empty()) { cand_.Hide(); return; }
    POINT pt{};
    if (!GetCaretPos(&pt)) { GetCursorPos(&pt); }
    else { HWND focus = GetFocus(); if (focus != nullptr) ClientToScreen(focus, &pt); }
    cand_.Show(snap.preedit, snap.candidates, snap.pageNo, snap.pageSize, snap.isLastPage, pt);
  }

  bool HandleKey(ITfContext* pic, UINT vk) {
    if (pic != context_) { if (context_) context_->Release(); context_ = pic; if (context_) context_->AddRef(); }
    if (vk == VK_ESCAPE && composing_) {
      fang::RimeEngine::Instance().ClearComposition();
      cand_.Hide(); composing_ = false; return true;
    }
    auto& e = fang::RimeEngine::Instance();
    // 数字选词（组合中）
    if (composing_ && vk >= '1' && vk <= '9') {
      auto snap = e.GetSnapshot();
      int idx = snap.pageNo * snap.pageSize + (vk - '1');
      if (e.SelectCandidate(idx)) { InsertCommit(); RefreshUI(); return true; }
      return true;
    }
    if (composing_ && vk == VK_SPACE) {
      auto snap = e.GetSnapshot();
      if (e.SelectCandidate(snap.pageNo * snap.pageSize)) { InsertCommit(); RefreshUI(); return true; }
    }
    const bool shift = (GetKeyState(VK_SHIFT) & 0x8000) != 0;
    std::uint32_t keysym = fang::VkToKeysym((int)vk, shift);
    if (keysym == 0) return false;
    bool consumed = e.ProcessKey(keysym, 0);
    InsertCommit();
    RefreshUI();
    return consumed || composing_;
  }

  LONG ref_ = 1;
  ITfThreadMgr* thread_mgr_ = nullptr;
  TfClientId client_id_ = 0;
  ITfKeystrokeMgr* keystroke_mgr_ = nullptr;
  ITfContext* context_ = nullptr;
  DWORD thread_cookie_ = 0;
  ITfSource* thread_source_ = nullptr;
  bool composing_ = false;
  fang::CandidateWindow cand_;
};

STDMETHODIMP CInsertSession::DoEditSession(TfEditCookie ec) {
  svc_->DoInsert(ec, text_);
  return S_OK;
}

// ---------------- ClassFactory ----------------
class ClassFactory final : public IClassFactory {
 public:
  ClassFactory() : ref_(1) {}
  STDMETHODIMP QueryInterface(REFIID riid, void** ppv) override {
    if (ppv == nullptr) return E_INVALIDARG;
    *ppv = nullptr;
    if (IsEqualIID(riid, IID_IUnknown) || IsEqualIID(riid, IID_IClassFactory)) {
      *ppv = static_cast<IClassFactory*>(this); AddRef(); return S_OK;
    }
    return E_NOINTERFACE;
  }
  STDMETHODIMP_(ULONG) AddRef() override { return InterlockedIncrement(&ref_); }
  STDMETHODIMP_(ULONG) Release() override { LONG c = InterlockedDecrement(&ref_); if (c == 0) delete this; return c; }
  STDMETHODIMP CreateInstance(IUnknown* outer, REFIID riid, void** ppv) override {
    if (ppv == nullptr) return E_INVALIDARG;
    *ppv = nullptr;
    if (outer != nullptr) return CLASS_E_NOAGGREGATION;
    auto* svc = new (std::nothrow) TextService();
    if (svc == nullptr) return E_OUTOFMEMORY;
    HRESULT hr = svc->QueryInterface(riid, ppv);
    svc->Release();
    return hr;
  }
  STDMETHODIMP LockServer(BOOL lock) override {
    if (lock) InterlockedIncrement(&g_cRefDll); else InterlockedDecrement(&g_cRefDll);
    return S_OK;
  }
 private:
  ~ClassFactory() = default;
  LONG ref_;
};

extern "C" BOOL WINAPI DllMain(HINSTANCE, DWORD, LPVOID) { return TRUE; }
STDAPI DllCanUnloadNow() { return (g_cRefDll == 0) ? S_OK : S_FALSE; }
STDAPI DllGetClassObject(REFCLSID rclsid, REFIID riid, void** ppv) {
  if (ppv == nullptr) return E_INVALIDARG;
  *ppv = nullptr;
  if (!IsEqualCLSID(rclsid, CLSID_FangTextService)) return CLASS_E_CLASSNOTAVAILABLE;
  auto* factory = new (std::nothrow) ClassFactory();
  if (factory == nullptr) return E_OUTOFMEMORY;
  HRESULT hr = factory->QueryInterface(riid, ppv);
  factory->Release();
  return hr;
}

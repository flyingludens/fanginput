#include "ui/CandidateWindow.h"

#include <algorithm>

namespace fang {
namespace {
std::wstring Utf8ToWide(const std::string& s) {
  if (s.empty()) return L"";
  int n = MultiByteToWideChar(CP_UTF8, 0, s.c_str(), (int)s.size(), nullptr, 0);
  std::wstring w(n, L'\0');
  MultiByteToWideChar(CP_UTF8, 0, s.c_str(), (int)s.size(), &w[0], n);
  return w;
}
}  // namespace

void CandidateWindow::EnsureWindow() {
  if (hwnd_ != nullptr) return;
  static const wchar_t* kClass = L"FangInputCandidateWnd";
  static bool registered = false;
  HINSTANCE hinst = GetModuleHandleW(nullptr);
  if (!registered) {
    WNDCLASSEXW wc = {sizeof(wc)};
    wc.lpfnWndProc = DefWindowProcW;  // 只显示，不交互；重绘用 WM_PAINT 子类化另行处理
    wc.hInstance = hinst;
    wc.lpszClassName = kClass;
    wc.hbrBackground = CreateSolidBrush(RGB(30, 30, 32));
    RegisterClassExW(&wc);
    registered = true;
  }
  hwnd_ = CreateWindowExW(WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE | WS_EX_TOPMOST, kClass, L"",
                          WS_POPUP, 0, 0, 10, 10, nullptr, nullptr, hinst, nullptr);
  if (hwnd_ != nullptr) SetWindowLongPtrW(hwnd_, GWLP_USERDATA, (LONG_PTR)this);
}

void CandidateWindow::Repaint() {
  if (hwnd_ == nullptr) return;
  HDC screen = GetDC(nullptr);
  HDC dc = CreateCompatibleDC(screen);
  ReleaseDC(nullptr, screen);

  // 组行：第一行预编辑；之后每行放若干候选（按宽度限制换行）
  std::vector<std::wstring> lines;
  if (!preedit_.empty()) lines.push_back(Utf8ToWide(preedit_));
  std::wstring cur;
  int start = pageNo_ * pageSize_;
  for (size_t i = 0; i < cands_.size(); ++i) {
    std::wstring item = std::to_wstring(start + (int)i + 1) + L"." + Utf8ToWide(cands_[i]) + L"  ";
    cur += item;
    if (cur.size() > 48) { lines.push_back(cur); cur.clear(); }
  }
  if (!cur.empty()) lines.push_back(cur);
  if (lines.empty()) return;

  HFONT font = CreateFontW(-16, 0, 0, 0, FW_NORMAL, FALSE, FALSE, FALSE, DEFAULT_CHARSET,
                           OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, CLEARTYPE_QUALITY,
                           DEFAULT_PITCH, L"Microsoft YaHei");
  HGDIOBJ oldFont = SelectObject(dc, font);
  int maxW = 0, lineH = 20;
  for (auto& ln : lines) {
    SIZE sz{};
    GetTextExtentPoint32W(dc, ln.c_str(), (int)ln.size(), &sz);
    maxW = (std::max)(maxW, (int)sz.cx);
    lineH = (std::max)(lineH, (int)sz.cy);
  }
  int pad = 10;
  int w = maxW + pad * 2;
  int h = lineH * (int)lines.size() + pad * 2;

  SetWindowPos(hwnd_, HWND_TOPMOST, 0, 0, w, h, SWP_NOACTIVATE | SWP_NOMOVE);
  HDC wdc = GetDC(hwnd_);
  RECT rc{0, 0, w, h};
  HBRUSH bg = CreateSolidBrush(RGB(30, 30, 32));
  FillRect(wdc, &rc, bg);
  DeleteObject(bg);
  SetBkMode(wdc, TRANSPARENT);
  SetTextColor(wdc, RGB(232, 232, 238));
  HGDIOBJ f2 = SelectObject(wdc, font);
  int y = pad;
  for (auto& ln : lines) {
    RECT r{pad, y, w - pad, y + lineH};
    DrawTextW(wdc, ln.c_str(), (int)ln.size(), &r, DT_LEFT | DT_SINGLELINE | DT_NOPREFIX);
    y += lineH;
  }
  SelectObject(wdc, f2);
  ReleaseDC(hwnd_, wdc);
  SelectObject(dc, oldFont);
  DeleteObject(font);
  DeleteDC(dc);
}

void CandidateWindow::Show(const std::string& preedit, const std::vector<std::string>& cands,
                           int pageNo, int pageSize, bool lastPage, POINT caretScreen) {
  preedit_ = preedit;
  cands_ = cands;
  pageNo_ = pageNo;
  pageSize_ = pageSize;
  last_ = lastPage;
  EnsureWindow();
  if (hwnd_ == nullptr) return;
  Repaint();
  // 定位到光标下方
  SetWindowPos(hwnd_, HWND_TOPMOST, caretScreen.x, caretScreen.y + 4, 0, 0,
               SWP_NOACTIVATE | SWP_NOSIZE);
  ShowWindow(hwnd_, SW_SHOWNOACTIVATE);
  visible_ = true;
}

void CandidateWindow::Hide() {
  if (hwnd_ != nullptr) ShowWindow(hwnd_, SW_HIDE);
  visible_ = false;
}

}  // namespace fang

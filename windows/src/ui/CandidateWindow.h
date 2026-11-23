#pragma once
#include <windows.h>
#include <string>
#include <vector>

namespace fang {

// 候选窗：GDI 分层弹出窗口，显示预编辑串 + 当前页候选；不抢焦点。
class CandidateWindow {
 public:
  void Show(const std::string& preedit, const std::vector<std::string>& cands,
            int pageNo, int pageSize, bool lastPage, POINT caretScreen);
  void Hide();
  bool Visible() const { return visible_; }

 private:
  void EnsureWindow();
  void Repaint();

  HWND hwnd_ = nullptr;
  bool visible_ = false;
  std::string preedit_;
  std::vector<std::string> cands_;
  int pageNo_ = 0, pageSize_ = 0;
  bool last_ = true;
};

}  // namespace fang

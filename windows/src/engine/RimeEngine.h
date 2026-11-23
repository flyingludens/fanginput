#pragma once
#include <cstdint>
#include <string>
#include <vector>

namespace fang {

// librime 封装（静态链接），语义对齐 mac 的 RimeBridge。
// 线程契约：只在 TSF 主线程调用（librime session 非线程安全）。
class RimeEngine {
 public:
  static RimeEngine& Instance();

  // 初始化引擎（setup+initialize+create_session）。shared/user 目录由调用方给。
  bool Setup(const std::string& sharedDir, const std::string& userDir);
  void Shutdown();
  bool Ready() const { return session_ != 0; }

  bool ProcessKey(uint32_t keysym, uint32_t modifiers);
  struct Snapshot {
    std::string preedit;
    std::vector<std::string> candidates;
    int pageNo = 0;
    int pageSize = 0;
    bool isLastPage = true;
    bool hasComposition = false;
  };
  Snapshot GetSnapshot();
  bool SelectCandidate(int index);
  bool SelectCandidateOnCurrentPage(int index);
  void ClearComposition();
  std::string TakeCommit();
  void SetOption(const std::string& name, bool value);
  bool GetOption(const std::string& name);

 private:
  RimeEngine() = default;
  std::uintptr_t session_ = 0;
};

}  // namespace fang

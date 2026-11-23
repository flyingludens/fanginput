#include "engine/RimeEngine.h"

#include <cstring>
#include <string>
#include <fstream>
#include <mutex>
#include <filesystem>

#include "rime_api.h"

namespace fang {
namespace {
RimeApi* g_api = nullptr;
std::string g_logPath;
std::mutex g_logMu;
void Log(const std::string& s) {
  if (g_logPath.empty()) return;
  std::lock_guard<std::mutex> lk(g_logMu);
  std::ofstream f(g_logPath, std::ios::app);
  if (f) f << s << "\n";
}
bool DirHasBuild(const std::string& userDir) {
  try {
    std::filesystem::path b = std::filesystem::path(userDir) / "build";
    if (!std::filesystem::exists(b) || !std::filesystem::is_directory(b)) return false;
    for (auto& e : std::filesystem::directory_iterator(b)) {
      if (e.path().extension() == ".bin") return true;
    }
  } catch (...) {}
  return false;
}
}  // namespace

RimeEngine& RimeEngine::Instance() {
  static RimeEngine instance;
  return instance;
}

bool RimeEngine::Setup(const std::string& sharedDir, const std::string& userDir) {
  g_logPath = userDir + "\\fang-input.log";
  Log("=== Setup begin === shared=" + sharedDir + " user=" + userDir);
  g_api = rime_get_api();
  if (g_api == nullptr) { Log("rime_get_api()=null"); return false; }
  RimeTraits traits;
  std::memset(&traits, 0, sizeof(traits));
  traits.data_size = sizeof(RimeTraits);
  traits.app_name = "rime.fang-input";
  traits.shared_data_dir = sharedDir.c_str();
  traits.user_data_dir = userDir.c_str();
  traits.log_dir = userDir.c_str();
  g_api->setup(&traits);
  g_api->initialize(&traits);
  if (g_api->is_maintenance_mode()) { Log("initialize 已起维护线程, join"); g_api->join_maintenance_thread(); }
  // 关键：首次运行没有 build/*.bin 时，必须主动部署（编译 luna 词典），否则 create_session
  // 可能返回非 0 但词典为空 —— 表现为"有拼音、无候选、出不来中文"。
  if (!DirHasBuild(userDir)) {
    Log("no build/*.bin -> start_maintenance(full)");
    if (g_api->start_maintenance(1)) g_api->join_maintenance_thread();
    Log(std::string("deploy done, hasBuild=") + (DirHasBuild(userDir) ? "1" : "0"));
  }
  session_ = static_cast<std::uintptr_t>(g_api->create_session());
  Log("session=" + std::to_string((unsigned long long)session_));
  if (session_ == 0) {
    Log("session=0 -> deploy retry");
    if (g_api->start_maintenance(1)) g_api->join_maintenance_thread();
    session_ = static_cast<std::uintptr_t>(g_api->create_session());
    Log("session retry=" + std::to_string((unsigned long long)session_));
  }
  Log("=== Setup end ===");
  return session_ != 0;
}

void RimeEngine::Shutdown() {
  if (g_api != nullptr && session_ != 0) {
    g_api->destroy_session(static_cast<RimeSessionId>(session_));
  }
  session_ = 0;
}

bool RimeEngine::ProcessKey(uint32_t keysym, uint32_t modifiers) {
  if (g_api == nullptr || session_ == 0) { Log("ProcessKey skipped (no session)"); return false; }
  bool consumed = g_api->process_key(static_cast<RimeSessionId>(session_), static_cast<int>(keysym),
                                     static_cast<int>(modifiers)) != 0;
  Log("key " + std::to_string((unsigned)keysym) + " consumed=" + (consumed ? "1" : "0"));
  return consumed;
}

RimeEngine::Snapshot RimeEngine::GetSnapshot() {
  Snapshot snap;
  if (g_api == nullptr || session_ == 0) return snap;
  RimeContext ctx;
  std::memset(&ctx, 0, sizeof(ctx));
  ctx.data_size = sizeof(RimeContext);
  if (!g_api->get_context(static_cast<RimeSessionId>(session_), &ctx)) return snap;
  if (ctx.composition.preedit != nullptr) snap.preedit = ctx.composition.preedit;
  snap.pageNo = ctx.menu.page_no;
  snap.pageSize = ctx.menu.page_size;
  snap.isLastPage = ctx.menu.is_last_page != 0;
  for (int i = 0; i < ctx.menu.num_candidates; ++i) {
    snap.candidates.emplace_back(ctx.menu.candidates[i].text ? ctx.menu.candidates[i].text : "");
  }
  snap.hasComposition = !snap.preedit.empty() || !snap.candidates.empty();
  g_api->free_context(&ctx);
  return snap;
}

bool RimeEngine::SelectCandidate(int index) {
  if (g_api == nullptr || session_ == 0 || index < 0) return false;
  return g_api->select_candidate(static_cast<RimeSessionId>(session_), static_cast<size_t>(index)) != 0;
}

bool RimeEngine::SelectCandidateOnCurrentPage(int index) {
  return SelectCandidate(index);
}

void RimeEngine::ClearComposition() {
  if (g_api != nullptr && session_ != 0) g_api->clear_composition(static_cast<RimeSessionId>(session_));
}

std::string RimeEngine::TakeCommit() {
  std::string out;
  if (g_api == nullptr || session_ == 0) return out;
  RimeCommit commit;
  std::memset(&commit, 0, sizeof(commit));
  commit.data_size = sizeof(RimeCommit);
  if (g_api->get_commit(static_cast<RimeSessionId>(session_), &commit) && commit.text != nullptr) {
    out = commit.text;
    Log("commit: " + out);
    g_api->free_commit(&commit);
  }
  return out;
}

void RimeEngine::SetOption(const std::string& name, bool value) {
  if (g_api != nullptr && session_ != 0)
    g_api->set_option(static_cast<RimeSessionId>(session_), name.c_str(), value ? 1 : 0);
}

bool RimeEngine::GetOption(const std::string& name) {
  if (g_api == nullptr || session_ == 0) return false;
  return g_api->get_option(static_cast<RimeSessionId>(session_), name.c_str()) != 0;
}

}  // namespace fang

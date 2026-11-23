#pragma once
// 交叉编译 librime：boost::regex -> 带 empty() 的 std::regex 薄包装（免 libboost_regex）
#include <regex>
namespace boost {
using std::basic_regex; using std::match_results; using std::sub_match;
using std::wregex; using std::cmatch; using std::smatch; using std::wsmatch; using std::wcmatch;
using std::regex_match; using std::regex_search; using std::regex_replace;
using std::sregex_iterator; using std::cregex_iterator; using std::wsregex_iterator; using std::wcregex_iterator;
using std::sregex_token_iterator; using std::cregex_token_iterator;
using std::regex_error;
namespace regex_constants = std::regex_constants;
class regex : public std::regex {
 public:
  using flag_type = std::regex::flag_type;
  regex() = default;
  regex(const regex&) = default;
  regex(const std::regex& r) : std::regex(r), set_(true) {}
  template <class S>
  regex(const S& s, flag_type f = std::regex::ECMAScript) : std::regex(s, f), set_(true) {}
  regex& operator=(const regex&) = default;
  regex& operator=(const std::regex& r) { std::regex::operator=(r); set_ = true; return *this; }
  template <class S>
  regex& operator=(const S& s) { std::regex::operator=(s); set_ = true; return *this; }
  bool empty() const { return !set_; }
 private:
  bool set_ = false;
};
}  // namespace boost

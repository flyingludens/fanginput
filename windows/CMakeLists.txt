cmake_minimum_required(VERSION 3.20)
project(fang_input_win LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

# 跨平台核心：无 UI、无 Windows API，mac 上也能编译测试。
add_library(fangcore STATIC
  src/core/Keysym.cpp
  src/core/TextUtil.cpp
)
target_include_directories(fangcore PUBLIC src)

enable_testing()
add_executable(core_tests tests/core_tests.cpp)
target_link_libraries(core_tests PRIVATE fangcore)
add_test(NAME core_tests COMMAND core_tests)

# Windows 专属目标（TSF DLL / WebView2 设置宿主）后续里程碑在此接入，
# 需要 Windows SDK + MSVC，mac 上不参与构建。
if(WIN32)
  message(STATUS "fang-input(win): Windows targets (tsf/host) not yet added (M1+)")
endif()

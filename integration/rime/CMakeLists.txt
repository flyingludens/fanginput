# 插件目标：编译成动态库，放进 librime 的插件目录（与 rime-lua 等同级）。
# 需要 librime 的头文件与库；macOS 上通常是 /Library/Input Methods/Squirrel.app 内的 Frameworks。

cmake_minimum_required(VERSION 3.16)
project(rime-bestinput CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

find_package(PkgConfig REQUIRED)
pkg_check_modules(RIME REQUIRED rime)

add_library(rime-bestinput MODULE
  bestinput_filter.cc
  bestinput_store.cc
  bestinput_module.cc
)

target_include_directories(rime-bestinput PRIVATE ${RIME_INCLUDE_DIRS})
target_link_libraries(rime-bestinput PRIVATE ${RIME_LIBRARIES})

set_target_properties(rime-bestinput PROPERTIES
  PREFIX ""
  OUTPUT_NAME "rime-bestinput"
)

install(TARGETS rime-bestinput
  LIBRARY DESTINATION ${CMAKE_INSTALL_PREFIX}/lib/rime-plugins
)

# 独立冒烟测试：只编 store（无 librime 依赖），用来守住核心数学不被改坏。
#   cmake --build . --target test_store && ./test_store
add_executable(test_store test_store.cc bestinput_store.cc)
target_include_directories(test_store PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})

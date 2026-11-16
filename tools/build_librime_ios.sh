#!/bin/bash
# 为 iOS 交叉编译 librime（含 lua / octagram 插件），与 mac 端同一引擎。
# 产物：build/librime-ios/librime.a（静态库）+ 头文件。
# 依赖全部静态编进包：leveldb / marisa / opencc / yaml-cpp（lua 随 librime-lua）。
# Boost 用 brew 的头文件（header-only 部分，平台无关）。
#
# 运行：./tools/build_librime_ios.sh   （日志：tools/librime-ios-build.log）
# 长任务：克隆 + 五个依赖 + 主库，全程几十分钟；失败会停在出错步骤，日志看尾部。
set -euo pipefail
cd "$(dirname "$0")/.."

# 自动继承系统代理（macOS 网络设置里的 HTTP/SOCKS 代理，如 Clash 类工具）。
# 终端默认不继承它——直连 GitHub 会被间歇干扰，这正是之前反复 404/超时的根因。
SYSPROXY=$(scutil --proxy | awk '/HTTPProxy/{gsub(/;/,"");print $3}' | head -1)
SYSPORT=$(scutil --proxy | awk '/HTTPPort/{gsub(/;/,"");print $3}' | head -1)
if [ -n "${SYSPROXY:-}" ] && [ -n "${SYSPORT:-}" ]; then
  export http_proxy="http://$SYSPROXY:$SYSPORT" https_proxy="http://$SYSPROXY:$SYSPORT"
  export all_proxy="socks5://$SYSPROXY:$SYSPORT"
  echo "使用系统代理 $SYSPROXY:$SYSPORT"
fi

ROOT="$PWD/build/librime-ios"
LOG="$PWD/tools/librime-ios-build.log"
mkdir -p "$ROOT"
rm -f "$LOG"
exec > >(tee -a "$LOG") 2>&1

BOOST_INC="$(brew --prefix)/include"
IOS_FLAGS=(-DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT=iphoneos -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF -DCMAKE_MACOSX_BUNDLE=OFF -DCMAKE_C_FLAGS=-DLUA_USE_IOS -DCMAKE_CXX_FLAGS="-I$BOOST_INC")

clone() { # url dir —— github.com 的 archive 跳转会间歇 404/超时，直连 codeload 稳定
  if [ -d "$2" ] && [ -n "$(ls -A "$2" 2>/dev/null)" ]; then return 0; fi
  local base="${1#https://github.com/}"
  base="${base%.git}"   # codeload 不容忍 .git 后缀（leveldb 早期成功纯属 github.com/archive 容忍）
  base="https://codeload.github.com/$base/tar.gz"
  local n=1 ok=0
  while [ "$n" -le 20 ] && [ "$ok" -eq 0 ]; do
    for ref in HEAD master main develop; do
      local rc=0
      curl -fsSL --max-time 180 -o /tmp/_rime_dep.tgz "$base/$ref" 2>/dev/null || rc=$?
      if [ "$rc" -eq 0 ]; then
        ok=1; break
      fi
      echo "  curl rc=$rc ref=${ref} (22=http 28=timeout 35/56=conn)"
    done
    if [ "$ok" -eq 0 ]; then
      n=$((n + 1))
      echo "下载重试 #$n: $1（网络抖动窗口，20s 后再试）"; sleep 20
    fi
  done
  if [ "$ok" -eq 0 ]; then echo "下载失败: $1"; return 1; fi
  rm -rf "$2"
  mkdir -p "$2"
  tar xzf /tmp/_rime_dep.tgz -C "$2" --strip-components=1
  rm -f /tmp/_rime_dep.tgz
}

echo "== 1/6 依赖源码 =="
clone https://github.com/google/leveldb.git        "$ROOT/leveldb"
clone https://github.com/s-yata/marisa-trie.git    "$ROOT/marisa"      # marisa 上游（自带 CMake）
clone https://github.com/BYVoid/OpenCC.git         "$ROOT/opencc"
clone https://github.com/jbeder/yaml-cpp.git     "$ROOT/yaml-cpp"
clone https://github.com/rime/librime.git          "$ROOT/librime"
# 插件真实归属：lua 在 hchunhui 名下（自带 lua5.3 源码），八股文在 lotem 名下；
# emoji 不是编译插件（opencc 数据），从列表移除
clone https://github.com/hchunhui/librime-lua.git  "$ROOT/librime-lua"
clone https://github.com/lotem/librime-octagram.git "$ROOT/librime-octagram"

echo "== 2/6 leveldb =="
cmake -S "$ROOT/leveldb" -B "$ROOT/build-leveldb" "${IOS_FLAGS[@]}" -DLEVELDB_BUILD_TESTS=OFF -DLEVELDB_BUILD_BENCHMARKS=OFF
cmake --build "$ROOT/build-leveldb" -j "${JOBS:-2}"
cmake --install "$ROOT/build-leveldb" --prefix "$ROOT/prefix"

echo "== 3/6 marisa =="
cmake -S "$ROOT/marisa" -B "$ROOT/build-marisa" "${IOS_FLAGS[@]}"
cmake --build "$ROOT/build-marisa" -j "${JOBS:-2}"
cmake --install "$ROOT/build-marisa" --prefix "$ROOT/prefix"

echo "== 4/6 yaml-cpp =="
cmake -S "$ROOT/yaml-cpp" -B "$ROOT/build-yaml-cpp" "${IOS_FLAGS[@]}" -DYAML_CPP_BUILD_TESTS=OFF -DYAML_CPP_BUILD_TOOLS=OFF
cmake --build "$ROOT/build-yaml-cpp" -j
cmake --install "$ROOT/build-yaml-cpp" --prefix "$ROOT/prefix"

echo "== 5/6 opencc =="
cmake -S "$ROOT/opencc" -B "$ROOT/build-opencc" "${IOS_FLAGS[@]}" -DBUILD_SHARED_LIBS=OFF -DENABLE_BENCHMARK=OFF
cmake --build "$ROOT/build-opencc" -j "${JOBS:-2}"
cmake --install "$ROOT/build-opencc" --prefix "$ROOT/prefix"

echo "== 6/6 librime + 插件 =="
mkdir -p "$ROOT/librime/plugins"
for p in librime-lua librime-octagram; do
  rm -rf "$ROOT/librime/plugins/$p"
  cp -R "$ROOT/$p" "$ROOT/librime/plugins/$p"
done

# iOS 禁用 system()（Apple 明确标记不可用；宏改名会被 __DARWIN_ALIAS_C 反噬）：
# 补丁 loslib——os_execute 返回失败，其余 os.* 不受影响
sed -i '' 's/stat = system(cmd);/stat = -1; (void)cmd;/' \
  "$ROOT/librime/plugins/librime-lua/thirdparty/lua5.4/loslib.c"

# librime 的开关名是 BUILD_TEST（不是标准 BUILD_TESTING）；
# 依赖的 Find 模块直接喂显式缓存变量（prefix 布局已验证），不做搜索猜测
rm -rf "$ROOT/build-librime"
cmake -S "$ROOT/librime" -B "$ROOT/build-librime" "${IOS_FLAGS[@]}" \
  -DBUILD_TEST=OFF -DENABLE_LOGGING=OFF \
  -DLevelDb_INCLUDE_PATH="$ROOT/prefix/include" \
  -DLevelDb_LIBRARY="$ROOT/prefix/lib/libleveldb.a" \
  -DMarisa_INCLUDE_PATH="$ROOT/prefix/include" \
  -DMarisa_LIBRARY="$ROOT/prefix/lib/libmarisa.a" \
  -DOpencc_INCLUDE_PATH="$ROOT/prefix/include" \
  -DOpencc_LIBRARY="$ROOT/prefix/lib/libopencc.a" \
  -DOpencc_DICT_DIR="$ROOT/prefix/share/opencc" \
  -DYamlCpp_INCLUDE_PATH="$ROOT/prefix/include" \
  -DYamlCpp_NEW_API="$ROOT/prefix/include" \
  -DYamlCpp_LIBRARY="$ROOT/prefix/lib/libyaml-cpp.a" \
  -DRIME_PLUGINS="$ROOT/librime/plugins/librime-lua;$ROOT/librime/plugins/librime-octagram"
# 只编静态库本体（rime-static 会带上两个插件的 obj）；octagram 的
# build_grammar 工具是 mac 端生成语法数据用的，在 iOS 上链接必挂且不需要
cmake --build "$ROOT/build-librime" --target rime-static -j "${JOBS:-2}"

# 插件对象并入 librime.a（librime 的静态目标不自动链接插件 obj 库，
# lua/octagram 符号会全部变未定义引用）。同名成员是同源编译，无害。
OBJS=$(find "$ROOT/build-librime/plugins" -name "*.o" | tr '\n' ' ')
libtool -static -o "$ROOT/build-librime/lib/librime.a" "$ROOT/build-librime/lib/librime.a" $OBJS
echo "插件对象已并入：$(find "$ROOT/build-librime/plugins" -name '*.o' | wc -l | tr -d ' ') 个 .o"

echo "== 完成 =="
find "$ROOT/build-librime" -name "*.a" | head -5

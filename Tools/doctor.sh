#!/bin/bash
# Read-only checks for a first local macOS build. No packages are installed.
set -u

failures=0
ok() { printf '[OK] %s\n' "$1"; }
fail() { printf '[需要处理] %s\n' "$1"; failures=$((failures + 1)); }

if [ "$(uname -s)" != Darwin ]; then
    printf 'TeaGit 目前需要 macOS 12 或更新版本，不能在 Windows/Linux 上构建原生应用。\n'
    exit 1
fi

system_version=$(sw_vers -productVersion)
system_major=${system_version%%.*}
if [ "$system_major" -ge 12 ]; then
    ok "macOS $system_version"
else
    fail "当前为 macOS $system_version，需要 macOS 12 或更新版本。"
fi

sdk_path=''
if xcode-select -p >/dev/null 2>&1 && sdk_path=$(xcrun --sdk macosx --show-sdk-path 2>/dev/null); then
    if xcrun clang -fsyntax-only -x objective-c -fobjc-arc -isysroot "$sdk_path" - >/dev/null 2>&1 <<'SOURCE'
#import <Cocoa/Cocoa.h>
int main(void) { @autoreleasepool { return 0; } }
SOURCE
    then
        ok 'Apple 编译器、macOS SDK 和 AppKit'
    else
        fail 'Apple 工具链无法编译 AppKit；请检查 Command Line Tools 安装和 Xcode 许可提示。'
    fi
else
    fail '缺少可用的 Apple Command Line Tools。运行 xcode-select --install，完成安装后重试。'
fi

for build_tool in make codesign iconutil; do
    if command -v "$build_tool" >/dev/null 2>&1; then
        ok "$build_tool"
    else
        fail "找不到 $build_tool，请完成 Apple Command Line Tools 安装。"
    fi
done

if /usr/bin/git --version >/dev/null 2>&1; then
    ok '系统 Git'
else
    fail '系统 Git 不可用，请完成 Apple Command Line Tools 安装。'
fi

cmake_command=${1:-${CMAKE:-cmake}}
cmake_version=''
if cmake_version=$("$cmake_command" --version 2>/dev/null) &&
   [[ "$cmake_version" =~ ^cmake\ version\ ([0-9]+)\.([0-9]+) ]]; then
    cmake_major=${BASH_REMATCH[1]}
    cmake_minor=${BASH_REMATCH[2]}
    if (( cmake_major > 3 || (cmake_major == 3 && cmake_minor >= 16) )); then
        ok "CMake $cmake_major.$cmake_minor"
    else
        fail 'CMake 版本过旧，需要 3.16 或更新版本。'
    fi
else
    fail '找不到可用的 CMake。已安装 Homebrew 时运行 brew install cmake；否则参考 CONTRIBUTING.md 的官方安装步骤。'
fi

project_root=$(cd -- "$(dirname -- "$0")/.." && pwd)
if [ -f "$project_root/Vendor/ogdf/CMakeLists.txt" ] &&
   [ -f "$project_root/Vendor/ogdf/include/ogdf/basic/Graph.h" ]; then
    ok 'OGDF 源码入口存在（完整性校验可运行 make public-check）'
else
    fail '缺少 Vendor/ogdf 依赖源码，请重新下载完整项目。'
fi

if command -v python3 >/dev/null 2>&1 && python3 --version >/dev/null 2>&1; then
    ok 'Python 3（公开源码检查工具使用）'
else
    printf '[提示] 未找到 Python 3；构建应用不需要它，运行公开源码检查前需安装。\n'
fi

if [ "$failures" -ne 0 ]; then
    printf '\n发现 %s 项环境问题。按上面的提示处理后重新检查。\n' "$failures"
    exit 1
fi
printf '\n环境检查通过。在项目目录执行 make run 即可编译并打开 TeaGit。\n'
printf '首次编译 OGDF 会显示较多进度，请等到编译完成。\n'

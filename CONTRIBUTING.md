# 开发者快速上手

TeaGit 是 Objective-C／Objective-C++ 编写的原生 macOS 应用，使用 AppKit 和 OGDF。它通过系统 `/usr/bin/git` 操作用户选择的仓库。编译和浏览本地项目不需要 API Key、账号密码、数据库或服务端配置。

## 环境准备

- macOS 12 或更新版本；建议安装当前系统支持的 Apple Command Line Tools。
- CMake 3.16 或更新版本。
- Python 3 用于公开源码检查及对应测试；应用运行不依赖 Python。
- 运行窗口测试时，需要已登录的 macOS 桌面会话。

如果尚未安装 Apple 编译工具，在终端运行并完成系统安装提示：

```sh
xcode-select --install
```

已安装 Homebrew 的开发者可运行 `brew install cmake`。没有 Homebrew 时，到 [CMake 官方下载页](https://cmake.org/download/) 下载 macOS 安装包，将 `CMake.app` 放入“应用程序”。然后在准备编译的同一个终端窗口执行：

```sh
export PATH="/Applications/CMake.app/Contents/bin:$PATH"
cmake --version
```

该设置只影响当前终端窗口；新开窗口后需要重新执行，或者在 `config.local.mk` 中设置 `CMAKE = /Applications/CMake.app/Contents/bin/cmake` 并使用 `make doctor` 检查。不要为开发构建配置 Apple 签名证书；默认构建使用本地 ad-hoc 签名。

## 拉取、编译、运行

项目仓库为 [2017Rocke/TeaGit](https://github.com/2017Rocke/TeaGit)。在源码上传完成后执行：

```sh
git clone https://github.com/2017Rocke/TeaGit.git
cd TeaGit
bash Tools/doctor.sh
make run
```

`Vendor/ogdf` 包含完整固定版本依赖源码，无需额外初始化子模块。首次构建会编译 OGDF，需要一些时间；后续构建复用本地缓存。默认生成兼容 Apple Silicon 和 Intel 的通用应用；这不代表已经在所有型号上实机验证。

也可以从 GitHub 的 **Code → Download ZIP** 下载并解压。在终端输入 `cd `，将解压文件夹拖进终端后回车，再运行上面的环境检查和 `make run`。环境检查不会安装软件或要求管理员密码；没有全部通过时，先按提示处理依赖。

`Tools/doctor.sh` 直接使用当前终端的 CMake；如果已经填写 `config.local.mk`，使用 `make doctor` 可检查与构建一致的 CMake 设置。

成功后点击应用中的 **Open Repository**，选择 Git 项目根目录（通常含隐藏的 `.git`）。先用分支关系图和比较功能浏览；Fetch、切换和删除引用等操作会影响所选仓库，应在理解功能后使用。ZIP 下载的源码不带 Git 提交历史；通过 `git clone` 获取的仓库才有对应历史。

## 常见问题

| 提示或现象 | 处理方法 |
| --- | --- |
| `cmake: command not found` | 安装 CMake；官方安装包需要上面的 PATH 设置，或在本地配置中填写 CMake 完整路径 |
| `xcrun` / developer directory 错误 | 完成 `xcode-select --install`；安装了完整 Xcode 时，在其设置的 Locations 中选好 Command Line Tools，处理系统提示的许可要求 |
| `No targets specified and no makefile found` | 当前目录不对，进入含 `Makefile`、`Sources`、`Vendor` 的解压项目根目录 |
| 编译百分比持续变化，但应用还没打开 | 首次正在构建依赖，等待完成；内存紧张可用 `make BUILD_JOBS=2` |
| 更换架构后提示 incompatible architecture | 删除生成的 `build/` 目录再编译；`make clean` 会保留 OGDF 缓存，不足以切换架构 |
| `Open Repository` 后提示不是 Git 仓库 | 选择已克隆的 Git 项目根目录；普通 ZIP 文件夹没有 Git 历史 |
| 远程 Fetch 失败 | 先在终端确认对相同仓库的 Git 认证正常；TeaGit 没有单独的账号登录界面 |

环境检查覆盖构建前提，不能保证所有 macOS 版本、仓库历史和远程认证方式都经过实测。

## 本地配置与模板

默认无需配置文件。如需调整 CMake 路径、编译架构或并发数：

```sh
cp config.local.mk.example config.local.mk
```

编辑 `config.local.mk` 即可，Makefile 会自动读取。仓库只保留模板，本地文件被 Git 和公开源码导出工具排除。命令行也可临时设置，例如 `make ARCHS=arm64 BUILD_JOBS=4`。

修改架构或升级依赖后，删除生成的 `build/` 目录再编译；普通 `make clean` 会保留 OGDF 缓存。不要让不同架构复用旧对象文件。

当前项目不加载 `.env`，因此没有放一个不起作用的 `.env.example`。将来新增真实配置需求时，应同时实现读取逻辑、提交不含秘密的模板，并补充本文。

## GitHub 或私有仓库认证

每位开发者使用自己的 Git 凭据。TeaGit 调用系统 Git，认证取决于本机 Git credential helper、macOS 钥匙串或 SSH 配置；应用不会要求在源码中填写统一密码。先在终端确认对目标仓库的 Git 操作能够成功。TeaGit 当前没有专门的网页登录或令牌输入界面。

不要把令牌写入远程仓库 URL、模板、README、截图或提交。也不要把 SSH 私钥、签名证书或用户目录中的 Git 配置复制到项目中。

## 检查与测试

```sh
make public-check
python3 -m unittest discover -s Tests -p 'test_public_source.py'
make check
```

`make check` 使用临时合成仓库测试 Git 解析、关系图、差异浏览、引用操作及真实 AppKit 窗口生命周期，不需要公司仓库或真实账号；窗口测试会短暂显示窗口。图形检查和本地开发构建不要求向任何服务器推送。

`.github/workflows/ci.yml` 在 GitHub 上检查待提交内容、依赖校验和、发布检查工具，并构建和验签应用，不需要配置 Secrets。窗口生命周期测试保留在本地桌面运行。首次推送后应查看 Actions 的真实结果；工作流文件存在不代表远端检查已经执行。

## 提交前保护

每次新克隆后执行一次：

```sh
git config --local core.hooksPath .githooks
chmod +x .githooks/pre-commit
```

提交时会检查 Git 暂存区里的实际文件内容，包括“工作区已经删掉秘密，但暂存区仍然保留”的情况。也可以手动执行：

```sh
git add .
python3 Tools/prepare_public.py --staged
git diff --cached --stat
```

检查工具只打印问题文件、行号和类型，不回显匹配的秘密。它检测常见令牌、私钥、凭据赋值、含密码 URL 和个人目录，拒绝未审核的公开目录、符号链接、异常二进制文件与缺失或改变的依赖源码。它无法证明绝对不存在秘密，也不扫描历史提交或图片内部内容；模板、截图和新规则仍需人工查看。

## 从哪里读代码

| 位置 | 作用 |
| --- | --- |
| `Sources/main.m` | 应用入口、仓库读取、主窗口、关系图视图 |
| `Sources/TGGraphLayout.mm` | 调用 OGDF 并转换布局结果 |
| `Sources/TGGraphTools.inc` | 关系图菜单、筛选和导出 |
| `Sources/TGRevisionBrowser.inc` | 版本文件浏览 |
| `Sources/TGDiffPresentation.inc` | 代码差异展示 |
| `Tests/` | 应用和公开源码检查测试 |
| `Tools/GenerateAppIcon.m` | 图标源文件 |
| `Vendor/ogdf` | 固定上游依赖，请保留原版权声明 |

项目许可状态与采用许可前需要完成的事项见[开源许可说明](docs/open-source/README.md)。

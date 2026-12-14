# TeaGit 0.2.3

项目仓库：[2017Rocke/TeaGit](https://github.com/2017Rocke/TeaGit)。

受 TortoiseGit 启发的 macOS 原生 Git 客户端。TeaGit 是独立项目，与 TortoiseGit、TortoiseSVN 无隶属或官方背书关系。本版直接使用小乌龟所依赖的同版 OGDF 排布关系图；原先的 Dagre、强制压宽和自定义绕线已经移除。

## 开发者快速开始

这是 macOS 开发者源码包，需要先安装编译工具。仓库当前没有已发布、供普通用户直接下载安装的 GitHub Release。

1. 安装 Apple Command Line Tools：终端运行 `xcode-select --install`，等待系统安装完成。
2. 安装 CMake：已有 Homebrew 时运行 `brew install cmake`；没有 Homebrew 时按[官方安装包步骤](CONTRIBUTING.md#环境准备)配置。
3. 在仓库页面选择 **Code → Download ZIP** 并解压，或用 **Code** 按钮里的实际地址执行 `git clone`。
4. 在终端输入 `cd `（末尾留一个空格），把解压后的项目文件夹拖入终端，再按回车。文件夹内应有 `Makefile` 和 `Sources`。
5. 运行：

```sh
bash Tools/doctor.sh
make run
```

先处理环境检查列出的问题，再执行 `make run`。首次编译会构建完整 OGDF，耗时取决于电脑；看到编译百分比说明仍在进行。成功后会生成并打开 `build/TeaGit.app`。

依赖源码已包含在 `Vendor/ogdf`，编译和本地浏览不需要密钥、密码或服务端配置，也无需 Apple 开发者账号。可选构建设置使用 `config.local.mk.example` 模板，实际 `config.local.mk` 只留在本地。

打开应用后，点击 **Open Repository**，选择一个已用 Git 管理、有提交记录的本地项目根目录。ZIP 下载的源码本身不带 `.git` 历史，不能直接用来展示分支关系图；可以选择自己克隆的其他 Git 项目。

环境安装、测试、认证和代码入口见[开发指南](CONTRIBUTING.md)；首次上传、公开文件范围和凭据保护见[GitHub 上传说明](docs/development/PUBLISHING.md)。

已完成的验证、已知图形限制及尚未实测的系统范围，见[上手检查记录](docs/development/VERIFICATION.md)。

## 打开与使用

打开 `build/TeaGit.app`，先进入 TeaGit 主页面，再点击 **Open Repository** 选择 Git 项目目录。更新后请先退出正在运行的旧版，再打开此应用。启动时不会自动弹出文件选择框。

关闭最后一个窗口时，TeaGit 会自动退出。如果仍有比较或日志窗口打开，应用继续运行；再次点击 Dock 图标或桌面快捷方式会恢复主窗口，并保留已打开的项目、选择和缩放。最小化后的主窗口也可以通过图标恢复。任何时候都可以用 **⌘Q** 退出整个应用。

应用使用原创茶杯图标：茶绿色底、白瓷杯、茶叶和蒸汽。图标包含 16–1024 像素的 macOS 标准尺寸，构建时自动打包；预览在 `Artwork/TeaGit.png`，矢量绘制源文件在 `Tools/GenerateAppIcon.m`，修改后运行 `make icon` 重新生成。

- **分支关系图**：默认展示本地分支、远程跟踪分支、标签，以及 Git 为表达祖先关系保留的少量关键提交。多个引用指向同一提交时叠在同一框组。当前分支红色，本地绿色，远程浅橙，标签黄色，匿名提交淡粉色。
- **按住左键拖动**：上下左右移动画布；从框上也可以拖动。
- **Command + 滚轮**：以指针位置缩放。触控板捏合也支持。范围 1%–200%；普通鼠标每格采用小乌龟的 0.9 倍步长，触控板连续缩放。
- **图形**菜单或右键：100%、指定比例、适应宽度/高度、显示整图、缩略图导航、反向箭头、标签开关、分叉与合并模式、分支及版本范围筛选。
- **Command + F / G**：查找/查找下一个。支持文本、正则、大小写及 `main~3` 这样的引用表达式；按 Shift 查找只滚动定位，保留选择。
- **Command 点击两个框**：比较两个提交。可以浏览有改动的文件并逐个看差异，或查看统一差异；也能与 HEAD、工作区比较。
- **浏览该版本文件**：左侧文件列表，右侧查看选中文件的内容。支持包含中文、空格及特殊字符的文件路径。
- **右键切换/删除引用**：选择目标并在原生对话框确认。删除多个引用时逐项确认；远程分支可选择删除服务器分支或仅移除本地跟踪引用。切换不强制覆盖工作区改动。
- **导出**：SVG、PDF、PNG、JPEG、TIFF、GIF、BMP、DOT/GV。图像保留当前筛选和箭头方向；栅格最长边上限 8192 像素，较大图建议导出 SVG/PDF。
- **全屏关系图**：使用整个窗口展示；再次点击或 Esc 恢复。

“显示标签”“分叉与合并”“箭头方向”“缩略图”会记住上次设置。范围筛选不跨项目保留。

## 独立文件对比

点击主窗口左上角 TeaGit 旁的 **比较两个文件…** 按钮（或选择菜单 **文件 → 比较两个文件…**），可以直接选择两个本地文本或配置文件进行比较。默认使用并排视图，也支持统一差异、行内变化高亮、改动块跳转、垂直滚动同步和重新选择文件。快捷键为 `⌘⇧O`。当前第一版按 UTF-8 文本读取，单个文件上限 8 MB，不修改原文件，暂不提供目录递归和 JSON/YAML 语义化比较。

## 代码比较窗口

默认使用 **并排对比**：基准版本在左、目标版本在右，红色标出删除，绿色标出新增，替换行内部再突出实际变化的字符。两侧显示原文件行号，垂直滚动同步；长行可以各自横向滚动，代码支持选择和复制，并提供基础语法着色。

顶部显示分支/版本名称、变更文件数和 Git 统计的增删行数。文件列表显示文件名、所在目录、A/M/D 状态和每个文件的增删量；搜索框按名称或路径过滤，完整路径可悬停查看或复制。

- **统一对比**：在同一列展示新增与删除，行号栏同时显示两侧号码及增删符号。
- **上下箭头**：在改动块之间跳转；切换对比模式会保留当前改动块。
- **⌘F / ⌘G**：在代码中查找/查找下一个。搜索范围是已显示的改动及其上下文。
- **复制补丁**：复制所选文件完整的原始 Git 补丁；复制路径返回仓库相对路径。
- 首次打开自动选中一个文件；没有差异、搜索无结果、二进制文件、文件属性变化和超过 2 MB 的内容会显示对应说明。

比较采用 Git 的三行上下文。并排行按连续的删除/新增块顺序对齐，多出的一侧留空；字符突出显示使用公共前后缀，语法着色是通用的轻量规则。两个模式均展示同一份真实 Git 差异，不进行合并或修改工作区。重命名沿用此前的新增/删除展示方式。

## 提交日志

在关系图选中节点后，选择 **查看提交日志**，打开独立的原生历史窗口：

- 左侧按 Git 拓扑顺序展示提交标题、作者、提交时间、短 ID 和引用；上下方向键可切换选择。
- 右侧展示完整提交说明、作者与提交者、各自的时间和时区、完整提交 ID 及父提交；合并提交单独标识。
- 搜索支持提交说明、作者／邮箱、提交者、ID 和引用，忽略大小写；搜索范围是**当前已加载的提交**。
- 首次加载 200 条，可继续加载更早的提交。窗口固定在打开时选中的提交，即使分支后来更新，也不会混入新提交。
- 支持复制完整提交 ID 和原始提交说明；长文本自动换行，浅色／深色模式随系统变化。
- 读取失败可重试，已有列表会保留；整个日志窗口只读，不更改仓库或远端。

## 看哪个分支更新

左侧分支列表按分支头的 **提交者时间** 从新到旧排列，并标记“最新”；远程分支时间来自本机的远程跟踪引用，点击 **Fetch** 后更新。时间最新不意味着包含其他分支全部改动，分支比较会显示双方独有提交数。

关系图优先表达祖先关系：后代在上、祖先在下；同层和不同历史之间不保证严格按时间排序。默认箭头指向祖先，可能跨过收起的普通提交。关键提交数量由实际历史和 Git 的简化结果决定。

## 与 TortoiseGit 对齐的范围

固定参考版本 `acc10fc20afe36aabc4afbc5f1af33f31acae32e`，OGDF 子模块 `17f045b131851f5d32af184d5a7a864cec2bfc27`。

| 关系图能力 | 本版实现 |
| --- | --- |
| 历史简化 | `--simplify-by-decoration --parents`，分叉/合并模式加入 `--sparse`；隐藏标签时按源码条件收起线性节点 |
| 数据范围 | 全部引用、本地分支、HEAD、起点排除/终点包含；关系图取消 1200 节点上限，详细提交列表仍保留最近 1200 条 |
| 核心布局 | 原版 `SugiyamaLayout + OptimalRanking + MedianHeuristic + FastHierarchyLayout`，层间距 30、节点间距 25，其余上游默认值 |
| 长边和箭头 | 原 OGDF 折点、中心连线与框边裁切；8 点、π/8、3/5 凹口的描边箭头；支持反向 |
| 引用 | 本地、远程、轻量/附注标签、stash、bisect、notes、其他引用；子模块父项目索引及冲突指针标记 |
| 窗口操作 | 缩放、拖动、双选、筛选、查找、缩略图、导出和右键操作采用 AppKit 实现 |

源码依据：

- [布局配置](https://github.com/TortoiseGit/TortoiseGit/blob/acc10fc20afe36aabc4afbc5f1af33f31acae32e/src/TortoiseProc/RevisionGraph/RevisionGraphWnd.cpp#L123)
- [历史读取与简化](https://github.com/TortoiseGit/TortoiseGit/blob/acc10fc20afe36aabc4afbc5f1af33f31acae32e/src/TortoiseProc/RevisionGraph/RevisionGraphDlgFunc.cpp#L194)
- [框边裁切和箭头](https://github.com/TortoiseGit/TortoiseGit/blob/acc10fc20afe36aabc4afbc5f1af33f31acae32e/src/TortoiseProc/RevisionGraph/RevisionGraphDlgDraw.cpp#L235)
- [子模块指针](https://github.com/TortoiseGit/TortoiseGit/blob/acc10fc20afe36aabc4afbc5f1af33f31acae32e/src/Git/Git.cpp#L3885)

这是关系图核心算法与主要操作的移植，不能称为整个 Windows 窗口的逐像素复制：

- AppKit 字体测量、窗口、右键菜单和文件/差异浏览器与 MFC/GDI+ 不同；固定使用 macOS 等宽 12 点字体，没有移植小乌龟全局字体/主题配置页面。
- Command 代替 Windows Control；允许从框上开始拖动，使用指针锚定缩放。小乌龟原版主要从空白处拖动。
- 不支持 Windows EMF/WMF，补充 PDF；DOT/GV 是结构导出，重新用 Graphviz 渲染时坐标由 Graphviz 决定。
- 文件浏览器提供只读列表及 UTF-8 文本预览，超过 2 MB 或二进制文件不显示文本内容；它没有移植小乌龟独立 Repository Browser/Log/Diff 程序的全部编辑、检出、历史筛选、外部编辑器功能。提交日志使用可搜索的原生列表和详情窗口显示。
- 同版 OGDF 含并行和随机交叉优化：不同进程布局可能有少量差异；同次浏览使用缓存，缩放、拖动和窗口变化不重排节点。
- 上游算法没有保证任何图都零穿框或零重叠。其层距最多扩展到 300；极端宽分叉可能穿过同层宽框。本次合成测试中，307 节点图出现 2–4 处箭头/框相交，65 路密集分叉出现 105–108 处。保留原算法，不再添加会产生复杂绕路的第二套修线逻辑。常规 17 节点样例没有穿框；已测样例没有正长度共线重合。这些结果不是所有仓库的保证。

## 编译

要求 macOS 12+、Apple Command Line Tools、CMake 3.16+。应用运行不需要 CMake、Node.js 或联网；Git 使用 `/usr/bin/git`。

```sh
cd TeaGit
make
open build/TeaGit.app
```

默认同时构建 Apple Silicon 和 Intel。首次编译 OGDF 会耗时较长，之后复用静态库；若 CMake 不在 PATH，可以传 `make CMAKE=/完整路径/cmake`。`make clean` 保留 OGDF 缓存；修改架构或升级依赖后需要删除 `build/ogdf` 再编译。

```sh
make check
make self-test REPO=/你的/Git项目路径
```

测试覆盖真实 Git 解析、1312 条历史的简化、标签/范围筛选、原生布局、拖动缩放、双选、查找、缩略图、导出、文件与差异预览，以及临时仓库中的切换/引用删除。测试会创建可丢弃的本地仓库和本地裸远程，不修改用户的项目或服务器。

## 第三方源码

`Vendor/ogdf` 保留未修改的同版源码及原版权信息；`Vendor/ogdf-source-sha256.json` 记录 1866 个文件的校验值。实际依赖是 GPL v2/v3（含上游链接例外）的 OGDF 和 EPL 1.0 的 COIN-OR。许可证随应用打包于 Resources；旧 Dagre/Graphlib 已移除。分发链接后的应用需要遵循实际依赖许可，不能继续将它描述为仅使用 MIT 依赖。

## 开源许可准备

第三方许可及来源见 [THIRD_PARTY_NOTICES.txt](Resources/THIRD_PARTY_NOTICES.txt)，TortoiseGit／TortoiseSVN 的原作者声明见 [NOTICE_TORTOISEGIT.txt](Resources/NOTICE_TORTOISEGIT.txt)。OGDF 内嵌组件的许可原文也已补充到 Resources，构建时随应用打包。

TeaGit 自有部分的项目许可尚未正式确定。候选 GPL v3 文本、有限链接许可草案、需要确认的来源边界，以及源码／应用的分发步骤，见[开源许可与发布说明](docs/open-source/README.md)。草案不是已生效的授权，也不能替上游作者授予额外权限。

# TeaGit 开源许可与发布说明

核查日期：2026-09-28。本说明依据当前工作目录和固定上游版本编写，属于发布准备资料，不是法律意见或完整权属审计。

## 当前已经补齐的资料

- [第三方来源清单](../../Resources/THIRD_PARTY_NOTICES.txt)：列出依赖、版本、原许可、来源及独立项目声明。
- [TortoiseGit 原版权声明](../../Resources/NOTICE_TORTOISEGIT.txt)：保留六个参考文件中的 TortoiseGit／TortoiseSVN 署名及许可原文。
- [TortoiseGit 项目许可证](../../Resources/LICENSE_TORTOISEGIT.txt)：从固定版本取得的原文。
- [OGDF 内嵌组件声明](../../Resources/LICENSE_OGDF_COMPONENTS.txt)：保留 MiniSat、pugixml、Backward、ABACUS、Bandit、Snowhouse、TinyDir 的原声明；其中测试组件不代表都进入最终应用。
- [LGPL 2.1 全文](../../Resources/LICENSE_LGPL_v2.1.txt)：为 ABACUS 补齐，来源为 GNU 官方网站。
- [项目授权草案](LICENSING.md.example)和 [GPL v3 标准文本](GPL-3.0.txt)：供维护者选择后采用；目前不是 TeaGit 已生效的许可声明。

`Vendor/ogdf` 未改动。其现有清单中的 1866 个文件已逐一校验，均与清单记录一致；这项检查证明本地文件与既有清单一致，不等于对整个上游来源进行独立认证。保存的 `RevisionGraphWnd.cpp` 与本次从固定上游提交下载的文件一致。

## 1. 确定谁有权授权，以及选择哪个版本

先填写真正有权授权 TeaGit 自有部分的姓名或 GitHub 用户名，不要把上游作者的代码改署为自己的。如果有其他贡献者或公司所有的部分，需要有权按拟定条款发布这些部分。

建议以 **GPL v3** 作为当前组合的候选版本：OGDF 允许 v2 或 v3，已核实的六个 TortoiseGit 参考文件允许 v2 或更高版本。这里没有选择“GPL v3 或任意更高版本”，也不把所有第三方文件统一改成 GPL。

项目根目录尚未新增有效的 `LICENSE`，因为还需要确定自有代码的授权人，并处理下一节的链接许可。仅把仓库设为公开，或者放一份没有适用声明的许可证文本，不能替代有效授权。

## 2. 处理 COIN-OR 的链接许可

当前 `Makefile` 将 `libOGDF.a` 和 `libCOIN.a` 链接到同一个应用。COIN-OR 使用 EPL 1.0，不能假定其与纯 GPL 自动兼容。

OGDF 的 [原许可证](../../Resources/LICENSE_OGDF.txt)明确给 Osi、其所需库及列明的相关库提供链接例外。这个例外不能直接视为其他版权所有人也作出了同样授权。

草案包含针对 TeaGit 自有代码的有限链接许可：如果全部相关版权人同意，可以允许自有部分和当前随 OGDF 提供的 COIN-OR 库组合。该草案不修改 EPL，也不替 TortoiseGit、TortoiseSVN 或其他作者授予例外。

需要按来源逐项确认：

- **只参考功能、参数和不受著作权保护的思路，并自行实现的部分**：记录参考来源；权利人可以为自己的代码选择许可和链接例外。
- **实际复制、翻译或改写上游受保护代码的部分**：保留原作者、原许可和修改说明；确认其与当前链接组合的许可依据。若缺少许可依据，应取得相应授权，或用有明确权利来源的实现替换相关部分后再分发。

本次没有完成逐行衍生关系鉴定。不能通过补一句“原创”“参考实现”或“非官方”，就证明某段代码不存在上游权利。对具体边界存在争议时，适合请熟悉开源许可的律师核实这一点。

## 3. 把草案变成正式项目声明

完成上述确认后：

1. 将本目录 `GPL-3.0.txt` 原样复制为项目根目录 `LICENSE`，不要改写 GNU 的标准条款。
2. 将 `LICENSING.md.example` 填写、审核后作为根目录 `LICENSING.md`。仅在有权授予时采用其中的有限链接许可，并删除草案提示。
3. 在 README 中明确“TeaGit 自有部分采用 GPL v3，附有限链接许可；第三方部分遵循各自原许可”，并链接到这两个文件及第三方声明。
4. 自有源码中添加与正式声明一致的版权和许可头。含上游移植内容的文件还需保留相应上游版权、标明修改内容与实际日期；不要只添加自己的署名。
5. 将最终 `LICENSE`、`LICENSING.md` 同时放入应用的 Resources，并在“关于 TeaGit”中提供“许可证与第三方声明”的可见入口，以及版权、可再分发、无担保说明。目前只做了文档准备，尚未增加这一应用入口。

## 4. 来源应该具体到哪些内容

TortoiseGit 固定提交：`acc10fc20afe36aabc4afbc5f1af33f31acae32e`。

| 上游文件 | TeaGit 参考范围 | 本地主要位置 |
| --- | --- | --- |
| `src/TortoiseProc/RevisionGraph/RevisionGraphWnd.cpp` | OGDF 算法配置、布局参数、关系图交互 | `Sources/TGGraphLayout.mm`、`Sources/main.m`、`Sources/TGGraphTools.inc` |
| `src/TortoiseProc/RevisionGraph/RevisionGraphDlgFunc.cpp` | 历史读取、装饰简化、分叉合并筛选 | `Sources/main.m` |
| `src/TortoiseProc/RevisionGraph/RevisionGraphDlgDraw.cpp` | 框边裁切、箭头绘制 | `Sources/TGGraphLayout.mm`、`Sources/main.m` |
| `src/TortoiseProc/RevisionGraph/RevisionGraphDlg.cpp` | 图形窗口操作参考 | `Sources/main.m`、`Sources/TGGraphTools.inc` |
| `src/Git/Git.cpp` | 子模块引用等 Git 行为参考 | `Sources/main.m` |
| `Colors.cpp`（本地保留的参考副本） | 引用颜色参考 | `Sources/main.m` |

这是来源映射，不是对每个部分是否构成衍生作品的法律认定。参考文件可按上述路径在固定上游提交中查阅；原版权头已完整保留在 `Resources/NOTICE_TORTOISEGIT.txt`。内部历史副本和实现日志不随公开源码导出，也不是构建依赖；未经重新核对，不应把以后新增来源也归到这次记录。

OGDF 固定提交：`17f045b131851f5d32af184d5a7a864cec2bfc27`。保留 `Vendor/ogdf`、`Vendor/ogdf-source-sha256.json` 以及原有全部版权声明。TeaGit 图标的绘制源文件为 `Tools/GenerateAppIcon.m`；现有文件自称原创，这不等同于完成素材权属或商标检索。

## 5. GitHub 上怎么随版本分发

推荐每个 Release 同时提供应用压缩包和与该应用对应的完整源码包，并明确标出提交或 tag；用户应能从同一 Release 页面免费取得对应源码。源码包包含 `Sources/`、`Vendor/ogdf/`、构建文件、所需资源、工具及全部许可声明，不能只链接一个不断变化的默认分支。

当前依赖源码已直接存放在 `Vendor/ogdf`，应确认 GitHub 实际上传了这些文件。若以后改用子模块，不能假定 GitHub 自动生成的源码压缩包一定包含子模块内容。

构建说明应使用其他人可执行的路径，例如 `cd TeaGit && make`；将必要依赖和参数写清。发布前从完整源码包构建一次，核对应用内的许可文件。若发行渠道施加额外限制，还需核对是否与许可证冲突。

当前 Makefile 会将 `Resources/` 下的文件复制到应用中。本次新增的第三方文本可随重新构建进入应用；最终项目许可证、许可入口及对应版本下载地址仍需在正式采用许可、建立仓库和发布版本时补齐。

## 核查依据

- [TortoiseGit 固定版本项目许可证](https://github.com/TortoiseGit/TortoiseGit/blob/acc10fc20afe36aabc4afbc5f1af33f31acae32e/LICENSE)
- [TortoiseGit 固定版本 RevisionGraphWnd.cpp](https://github.com/TortoiseGit/TortoiseGit/blob/acc10fc20afe36aabc4afbc5f1af33f31acae32e/src/TortoiseProc/RevisionGraph/RevisionGraphWnd.cpp)
- [本地 OGDF 许可原文](../../Resources/LICENSE_OGDF.txt)
- [本地 EPL 1.0 许可原文](../../Resources/LICENSE_COIN_EPL_1.html)
- [GNU LGPL 2.1 官方全文](https://www.gnu.org/licenses/old-licenses/lgpl-2.1.txt)

本次没有发布 GitHub 仓库或对外分发应用；这些资料也不代表已经完成商业名称、专利或全部代码权属的审查。

## 发布候选包的本地路径检查

在独立工作树中选择一个**尚不存在**的构建目录（以下为示例），从内置源码重建 COIN、OGDF 和应用，不复制其他工作树的静态库。`make clean` 不会删除依赖库，不能替代干净构建。

```sh
candidate=build/rc-0.2.5
test ! -e "$candidate" && make BUILD_DIR="$candidate" app-zip-check
make BUILD_DIR="$candidate" check
```

`app-zip-check` 先验证本地签名，再创建不含扩展元数据的 ZIP，解压读取每个文件，检查文件清单、资源是否与源码一致，以及包括可执行文件在内的常见凭据特征和个人目录路径。只有通过后才把本次 ZIP 移到构建目录下的 `TeaGit-macOS.zip`。不要发布失败构建、临时 ZIP 或旧构建目录的包。该检查不等于公证、全面保密审计或许可授权；源码包也需要独立核对。

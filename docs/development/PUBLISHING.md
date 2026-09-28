# 首次上传 GitHub

TeaGit 的目标仓库为 [2017Rocke/TeaGit](https://github.com/2017Rocke/TeaGit)。如果维护自己的 fork，将下面的远程地址换成自己的仓库地址。

先准备不含个人配置的源码目录，再创建仓库并上传。项目尚未完成自有代码正式授权和链接许可确认时，可以先放在个人 Private 仓库中整理，完成[许可准备](../open-source/README.md)后再公开。仓库设为 Public 不会自动赋予别人开源许可。

## 生成可上传的源码目录

在原 TeaGit 项目目录中运行：

```sh
make public-check
python3 Tools/prepare_public.py --output ../TeaGit-public
```

输出目录必须不存在，工具不会覆盖已有目录。也可运行 `make public-source`，默认输出到 `dist/TeaGit-public-source`。修改原项目后需要重新导出到新的目录；已生成的副本不会自动同步。

导出采用允许清单：包括应用源码、全部 OGDF 依赖及其隐藏文件、许可证、图标源文件、测试、构建模板和开发文档。排除本地配置、密钥文件、`build/`、`dist/`、内部实现图解、历史日志和仓库预览图。后两类可能含个人路径或真实项目名称，不能随整个原目录直接上传。

以后如果主要在 GitHub 上维护，建议直接以公开源码目录作为新的开发仓库，避免同时维护两个版本。

## 在 GitHub 创建空仓库

1. 登录自己的 GitHub，打开 [创建仓库](https://github.com/new)。
2. Owner 选择自己的账户；Repository name 填 `TeaGit`。
3. 选择仓库可见性；许可尚未确定时先选 Private。
4. 不勾选自动生成 README、`.gitignore` 或许可证，以免与已有文件冲突。
5. 点击 Create repository，复制仓库的 HTTPS 或 SSH 地址。

## 上传首次提交

在导出的 `TeaGit-public` 目录中打开终端：

```sh
git init -b main
git config --local core.hooksPath .githooks
chmod +x .githooks/pre-commit
git add .
python3 Tools/prepare_public.py --staged
git diff --cached --stat
git status --short
git commit -m "Initial TeaGit source"
git remote add origin https://github.com/2017Rocke/TeaGit.git
git push -u origin main
```

检查失败时先修复，再重新 `git add` 和检查。如果 Git 提示缺少提交者身份，用自己的公开姓名及 GitHub 的隐私保护邮箱配置 `git config --local user.name` 和 `git config --local user.email`，不要填写密码或令牌。

HTTPS 推送使用本机 credential helper、GitHub CLI 的浏览器登录，或 GitHub Desktop 登录流程；GitHub 不接受账户密码作为 Git HTTPS 密码。已有 SSH 配置的开发者也可用 `git@github.com:2017Rocke/TeaGit.git`。令牌只交给认证工具或钥匙串，不写进远程地址和文件。

如果更习惯图形界面，可用 [GitHub Desktop](https://desktop.github.com/) 添加这个本地 Git 仓库、查看更改和发布；提交前仍先运行上面的暂存区检查。

## 哪些文件会公开

| 类型 | 处理 |
| --- | --- |
| 应用源码、构建工具、完整 OGDF 源码 | 提交，开发者可本地构建 |
| `config.local.mk.example` | 提交，只含架构、CMake 路径和并发数示例 |
| `config.local.mk`、`.env*` 实际配置 | 忽略，保留本地 |
| 私钥、令牌、证书、凭据文件 | 排除，不提交 |
| `build/` 和旧 `dist/` 包 | 排除；发布应用时单独创建 Release |
| 内部图解、历史日志、仓库截图 | 排除；如需公开，另行制作和审核 |
| 许可证与上游版权声明 | 必须保留 |

`.gitignore` 只防止默认加入未跟踪文件，不能清除已经提交的秘密，`git add -f` 也可以绕过它。若以前的提交泄露过凭据，先撤销或轮换凭据，再处理历史，不能只提交一次删除文件。本次准备的是未初始化 Git 的源码目录，没有可供扫描的旧提交历史。

## 上传后

- 在 GitHub 仓库里检查文件列表和 Actions 运行结果；开启账户／仓库可用的 Secret scanning 和 Push protection。
- 开发者通过 `git clone`、`make`、`open build/TeaGit.app` 上手，详细步骤见[开发指南](../../CONTRIBUTING.md)。
- 正式发布应用前完成许可确认，并在同一 Release 提供对应版本完整源码、构建方法、应用包及校验值。不要直接上传旧 `dist/` 包冒充本次已核验版本。
- 日后若添加签名或公证流程，把 CI 凭据放在 GitHub Actions Secrets 中，并在运行时读取；当前构建工作流无需这些凭据。

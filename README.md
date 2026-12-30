# wecage微信笼子

一个 Mac 应用，窗口里只有微信。微信（Linux 版）运行在独立、精简过的 Linux 虚拟机里，看不到这台 Mac 的文件；点击、滚动、按键都从虚拟机外部，经虚拟 USB 鼠标和键盘送进去。带一个可选的“回复助手”，用 DeepSeek 看懂群消息并回复。

安装和使用见 [使用说明.txt](使用说明.txt)。适用 Apple 芯片、macOS 14 或更新版本。

## 目录

| 位置 | 内容 |
|---|---|
| `mac/` | Mac 应用（Swift）。`Machine` 虚拟机，`Input` 外部输入，`API` 本机接口，`ReplyCore` 看屏幕、翻页、发送、DeepSeek，`Assistant` 回复助手和界面，`Stats` 数据面板 |
| `guest/` | 虚拟机系统：软件包清单、构建脚本、覆盖到系统里的文件 |
| `scripts/` | 测试、打包、图标 |
| `tests/` | 画出来的假微信和假 DeepSeek，测试不碰真微信 |
| `build/`、`out/` | 构建产物，不进 git |

## 构建

Mac 上需要 Xcode Command Line Tools。

```bash
bash scripts/test.sh
```

```bash
bash scripts/package.sh dmg
```

安装包在 `out/`，版本号取自 `mac/Info.plist`。

打包前 `build/guest/` 里要有虚拟机系统：`kernel`、`initrd`、`system.tar.xz`、`system.version`、`packages.tsv`。它们太大，不在仓库里。重新做一份要在 Debian arm64 上以 root 运行 `guest/build.sh <mmdebstrap> <空目录>`，再用 `scripts/pack-guest.sh <那个目录> <打包目录> <项目文件夹>` 放进来。只改 Mac 应用时不用重做；也可以从已装好的应用里取：`微信笼子.app/Contents/Resources/`。

## 不要提交

DeepSeek 密钥、本机接口令牌和微信数据都在 `~/Library/Application Support/WeChatCage`，不在项目里。测试数据请用假的群名和昵称。

## 许可证

本仓库的代码按 [MIT 许可证](LICENSE) 开源。微信由应用首次启动时从腾讯官网下载，虚拟机里的 Debian 软件包也各有自己的许可证，都不在 MIT 范围内。本项目与腾讯无关。

# JieTune · 洁律

适用于 Magisk / KernelSU 的 CPU 和 GPU 调频模块，使用 FreqMind 在 ARM64 设备上决策和在线学习。

**[下载完整模块](https://github.com/RuSheng920/JieTune/releases/latest)** · [管理端](https://github.com/RuSheng920/JieTune-App) · [训练模型](https://github.com/RuSheng920/FreqMind)

## 安装

在模块管理器里选择 Release 附件中的 JieTune_v*.zip 并重启。GitHub 自动生成的 Source code 压缩包不含模型和 APK。Android 12+ 使用新版管理端，Android 8–11 使用兼容版。授予管理端 Root 权限后选择调度模式。

从 FreqForge 升级时保持模块 ID freqforge、包名 com.freqforge 和原签名。相同策略沿用训练进度，更换策略时在模块目录 state/ai-previous 中保留上一版备份。版本显示从 1.0 重新开始，内部升级编号继续递增。

## 独立发布

三个仓库各自维护版本。模块只从正式 Release 下载以下文件，校验 manifest.json 和模型卡后组装。

| 仓库 | 发布物 |
| --- | --- |
| FreqMind | FreqMind.zip，含设备程序、策略与模型卡 |
| JieTune-App | JieTune.apk、JieTune-legacy.apk |
| JieTune | 完整模块 ZIP、update.json、versions.json 和更新说明 |

发布 APP 或模型时按对应仓库的说明运行 publish.py。脚本会触发模块工作流。工作流未启用时，在同一父目录检出本仓库 main，组件发布后自动调用本地 release.py。发布机需要 Python 3.11+、Git 和已登录的 GitHub CLI。

维护者也可以在干净的最新 main 上运行 `python release.py`。它读取两个组件的最新正式版本以及 module 目录的 Git 树摘要，有变化才发布。初版 v1.0，此后按 v1.1、v1.2 递增。实际版本以 Release 的 versions.json 和包内 module.prop 为准，源码中的版本是打包模板。每个版本使用新标签，请勿覆盖既有附件。

设备更新入口为 [update.json](https://github.com/RuSheng920/JieTune/releases/latest/download/update.json)。

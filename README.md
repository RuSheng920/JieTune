<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/banner-dark.svg">
    <source media="(prefers-color-scheme: light)" srcset="docs/assets/banner-light.svg">
    <img src="docs/assets/banner-light.svg" alt="JieTune · 洁律" width="100%">
  </picture>

  <p><strong>适用于 Magisk / KernelSU 的 CPU 与 GPU 自适应调频模块</strong><br>设备端 <code>freqmindd</code> 基于 FreqMind D3QN 多层模型在 ARM64 上实时决策、在线学习并按应用微调</p>

  <p>
    <a href="https://github.com/RuSheng920/JieTune/releases/latest"><img src="https://img.shields.io/github/v/release/RuSheng920/JieTune?style=flat-square&color=14b8a6&label=Release" alt="Release"></a>
    <a href="https://github.com/RuSheng920/JieTune/actions/workflows/release.yml"><img src="https://github.com/RuSheng920/JieTune/actions/workflows/release.yml/badge.svg" alt="JieTune release"></a>
    <img src="https://img.shields.io/badge/Magisk_%2F_KernelSU-支持-14b8a6?style=flat-square" alt="Magisk / KernelSU">
    <img src="https://img.shields.io/badge/ABI-ARM64-0ea5e9?style=flat-square" alt="ARM64">
    <img src="https://img.shields.io/badge/Android-8.0%2B-10b981?style=flat-square" alt="Android">
    <img src="https://img.shields.io/badge/License-GPL--3.0-3b82f6?style=flat-square" alt="License: GPL-3.0">
  </p>

  <p>
    <a href="#-安装与升级">安装与升级</a> ·
    <a href="#-调度模式">调度模式</a> ·
    <a href="#-按应用智能微调">按应用微调</a> ·
    <a href="#-核心机制">核心机制</a> ·
    <a href="#-命令行-cli">命令行 CLI</a> ·
    <a href="#-组件与自动发布">组件与发布</a>
  </p>

  <p>
    <a href="https://github.com/RuSheng920/JieTune/releases/latest"><b>⬇ 下载完整模块</b></a> &nbsp;·&nbsp;
    <a href="https://github.com/RuSheng920/JieTune-App">管理端 App</a> &nbsp;·&nbsp;
    <a href="https://github.com/RuSheng920/FreqMind">训练模型 FreqMind</a> &nbsp;·&nbsp;
    <a href="https://github.com/RuSheng920/JieTune/releases/latest/download/update.json">在线更新 update.json</a>
  </p>
</div>

---

> [!IMPORTANT]
> 请下载 **Release 附件中的 `JieTune_v*.zip`** 刷入。GitHub 自动生成的 *Source code* 压缩包**不含模型与 APK**，不能直接作为完整模块安装。本仓库源码本身不存放模型权重和 APK，它们在打包发布时从 FreqMind 与 JieTune-App 的正式 Release 下载并校验 SHA-256 后注入。

## ✨ 特性一览

| 特性 | 说明 |
| --- | --- |
| **端侧 AI 在线决策** | `ai` 默认模式下由内置 ARM64 程序 `bin/freqmindd` 每轮推理 CPU/GPU 上限，支持设备端小样本在线学习（`AI_TRAIN=0` 可只推理不学习） |
| **按应用独立微调** | 把指定应用策略设为 `ai` 即可单独参与智能调节；守护进程把亮屏前台包名传给模型，为不同应用积累专属画像（最多 32 项，仅存本机） |
| **双重频率上限** | 按簇角色百分比封顶（`modes.conf`），叠加全局绝对上限（`MAX_CPU_KHZ` / `MAX_GPU_MHZ`，`0` 为不限） |
| **场景化调度** | 息屏策略（`SCREEN_OFF_MODE`）、前台游戏模式与退出宽限（`GAME_MODE` / `GAME_GRACE`）、应用专属策略（`apps.policy`）优先于游戏名单 |
| **训练自动避让游戏** | 可选 `AI_PAUSE_ON_GAME=1`：白名单游戏在前台及退出宽限期内暂停学习、入池与随机探索，推理与温控照常运行 |
| **账本安全恢复** | `ledger.sh` 记录节点原值与本模块写入值，恢复时**只回滚当前值仍等于本模块写入值的节点**，不覆盖系统或其他模块的并发改写 |
| **模型可信与冷回退** | 加载前校验模型卡与 `policy.txt` 哈希；模型或策略不可用时自动冷回退到 `AI_COLD_FALLBACK`（默认 `balance`） |
| **双入口管理** | 原生 Android 管理端（新版 COUI + 兼容版双 APK），KernelSU 操作按钮（`action.sh`）可拉起守护并打开管理端，另附 `webroot/index.html` WebUI |

## 📲 安装与升级

1. 前往 [Releases](https://github.com/RuSheng920/JieTune/releases/latest) 下载完整模块附件（二选一）：
   - **`JieTune_v*.zip`**（不带 `-log`）：日常正式版，默认关闭调度数据采集，在线更新只推此包。
   - **`JieTune_v*-log.zip`**：Log 采集版，刷入后默认开启调度数据采集，用于收集运行数据；可随时在管理端日志页开关，详见 [LOG.md](https://github.com/RuSheng920/JieTune/blob/main/LOG.md)。
2. 在 Magisk 或 KernelSU 的模块管理器中选择该 ZIP 刷入并**重启**。
3. 安装管理端并按系统版本选择：

| 系统版本 | 对应管理端 APK | 说明 |
| --- | --- | --- |
| Android 12 及以上 | `JieTune.apk`（新版 COUI 界面） | [JieTune-App Releases](https://github.com/RuSheng920/JieTune-App/releases/latest)（正式模块包内已注入对应两版 APK） |
| Android 8 – 11 | `JieTune-legacy.apk`（兼容版界面） | 同上 |

4. 授予管理端 **Root 权限**，选择调度模式（默认 `ai` 智能调频）。

> [!NOTE]
> **从 FreqForge 平滑升级**：模块 ID 保持 `freqforge`、包名保持 `com.freqforge`，沿用原维护机签名。相同策略直接沿用已有在线训练进度；更换策略时旧策略与进度备份到模块目录 `state/ai-previous/`。升级保留 `config.conf`、`apps.policy` 和 `games.txt`。展示版本从 `1.0` 重新开始，内部 `versionCode` 继续递增（从 `20000` 起）。

## 🎛 调度模式

`modes.conf` 定义各簇上限占硬件最高频的百分比。模块按 CPU 簇硬件最高频占比自动判定角色：`>=95%` 为超大核、`>=70%` 为大核、`>=50%` 为中核、其余为小核。

| 模式 | 超大核 | 大核 | 中核 | 小核 | GPU | 典型用途 |
| --- | :---: | :---: | :---: | :---: | :---: | --- |
| `ai` | * | * | * | * | * | **默认**：由 `freqmindd` 每轮实时给出百分比，按 `AI_SHAPE_MODE`（默认 `balance`）折算簇形状 |
| `max` | 100% | 100% | 100% | 100% | 100% | 满血释放 |
| `turbo` | 90% | 85% | 80% | 75% | 90% | 游戏前台默认模式（`GAME_MODE=turbo`） |
| `performance` | 80% | 75% | 70% | 65% | 80% | 高性能负载 |
| `balance` | 70% | 65% | 60% | 55% | 65% | 日常均衡 / AI 冷回退默认 |
| `powersave` | 55% | 50% | 45% | 40% | 45% | 省电优先 |
| `eco` | 45% | 40% | 35% | 30% | 35% | 息屏默认（`SCREEN_OFF_MODE=eco`） |

> `ai` 行在 `modes.conf` 中的数值仅作 APP 展示用的形状基准；真实生效百分比由 `bin/freqmindd` 每轮决策给出。

## 🎯 按应用智能微调

在智能模式下，守护进程会把亮屏前台包名传给 FreqMind，实现「同一台手机、不同应用不同曲线」：

- **开启方式**：在应用策略（`apps.policy` 或 CLI `policy-set <包名> ai`）中把目标应用设为 `ai`。应用专属策略优先于游戏名单，未单独指定的游戏默认仍走 `GAME_MODE`（默认 `turbo`）。
- **样本积累与幅度**：手机端根据前台期间的整机负载估算应用需求（后台活动也可能影响结果）。每个应用按轻载、CPU 密集、GPU 密集和双高负载分别记录，各场景的 CPU、GPU 各积累 **4 个有效样本**后独立微调，通常在模型档位附近上下调整最多 **6 个百分点**。最终频点仍由硬件支持列表、最低频率和用户设置决定。
- **训练边界**：关闭训练或触发游戏暂停时，已有记录仍可用于推理，但权重与应用记录停止更新。切换前台、息屏、无法识别包名以及手动执行 `ai step` 时均会断开连续训练样本。
- **空闲让位与系统压力保护**：空闲时本轮轮询最多延长 **1 秒**（总间隔不超过 60 秒）；当内存/IO/CPU 系统压力或电池温度达到保护条件时，设备端会暂缓在线更新。

`freqforge ai status` 与应用画像相关的状态字段：

| 字段 | 含义 |
| --- | --- |
| `profile_samples` | 当前应用在当前负载场景积累的有效样本数 |
| `profile_apps` / `profile_scenes` | 应用和场景画像总数 |
| `train_reason` | 上次训练状态。telemetry 表示关键遥测缺失，context 表示系统压力或电池保护，thermal 表示温控，session 表示等待连续样本 |
| `train_samples` / `invalid_samples` | 累计入池经验和因遥测异常跳过的次数 |
| `replay` / `archive` | 近期池和长期池占用，容量分别为 512 和 4096 条 |
| `active_lr` / `active_eps_pct` | 上次采用的学习率和探索百分比 |
| `td_mae` / `reward_ema` / `rollbacks` | 最近一次更新的平均绝对 TD 误差、平滑奖励和异常回退次数 |
| `context_deferred=1` | 设备系统压力或电池状态触发暂停（本轮暂缓在线更新） |
| `extra_delay` | 模型建议本轮延长轮询的秒数（需开启提示输出时追加） |

守护进程的 `status` 在当前生效模式为 `ai` 且连续样本被丢弃时，附带可选的 `ai_sample_break`。`interval` 表示相邻采样间隔或开机计时异常，`no_opp` 表示没有可用频点，`floor` 表示最低频率挡住目标，`unconfirmed` 表示上限写入或回读未确认，`cpu_lower`、`cpu_higher`、`gpu_lower`、`gpu_higher` 表示外部上限与上次目标不一致。该键来自守护状态，区别于 `freqforge ai status` 的模型画像输出。

> 应用记录仅保存在本机 `state/ai/profiles.bin`；执行 `freqforge ai reset` 会同时清空在线权重、回放池和应用记录。

## ⚙ 核心机制

```mermaid
flowchart LR
    A["定时唤醒 / 场景变化<br/>INTERVAL=3s"] --> B{"场景与前台判定"}
    B -->|"息屏"| C["SCREEN_OFF_MODE<br/>默认 eco"]
    B -->|"应用专属策略优先<br/>如设为 ai 则带包名进入模型"| P["应用策略 apps.policy<br/>可选按应用微调"]
    B -->|"未命中应用策略且命中游戏白名单<br/>或处于 GAME_GRACE 宽限"| D["GAME_MODE<br/>默认 turbo"]
    B -->|"默认路径"| F{"当前 MODE_CURRENT"}
    F -->|"ai"| G["freqmindd 推理<br/>模型卡校验 + 温控/压力安全层"]
    G --> H["按 AI_SHAPE_MODE<br/>折算各簇百分比"]
    F -->|"固定模式"| I["modes.conf 百分比"]
    C --> J["应用百分比与绝对上限"]
    D --> J
    P --> J
    H --> J
    I --> J
    J --> K["写入 sysfs / 记录账本 ledger<br/>可选 WALT high_perf 上限"]
    K --> L["停止 / 卸载 / restore<br/>仅回滚未被外部改写的节点"]
```

<details>
<summary><b>📂 模块目录与默认配置（点击展开）</b></summary>

```text
module/
├── bin/freqforge        # 纯 POSIX sh 入口：载入 lib/*.sh 并分发命令（兼容手机 mksh）
├── bin/freqmindd        # 发布时从 FreqMind 注入的 ARM64 推理与在线学习程序
├── lib/
│   ├── common.sh        # 配置读写、锁、日志轮转、前台与亮屏探测
│   ├── ledger.sh        # sysfs 原值账本与安全恢复
│   ├── hw.sh            # 节点探测、簇角色判定、百分比封顶写入
│   ├── ai.sh            # freqmindd 接入、模型卡校验、freqforge ai 子命令
│   ├── daemon.sh        # 守护主循环、游戏/息屏/前台应用决策与执行
│   └── commands.sh      # status / usage 等 CLI 文本输出
├── ai/                  # 发布时注入 policy.txt、model.bin 与 model.json
├── app/                 # 发布时注入 FreqForge.apk（新版）与 FreqForge-legacy.apk（兼容版）
├── config.conf          # 默认运行配置
├── modes.conf           # 模式百分比表
├── apps.policy          # 应用专属策略
├── games.txt            # 游戏白名单
├── service.sh           # 开机启动入口（含 BOOT_GRACE=45s 开机宽限）
├── action.sh            # KernelSU 操作按钮：拉起守护并打开管理端
├── webroot/index.html   # WebUI
└── state/               # 运行期状态（ai/ 在线权重与 profiles.bin、ai-previous/ 旧策略备份）
```

常用配置键（`freqforge set <键> <值>` 修改 `config.conf`）：

| 配置键 | 默认值 | 作用 |
| --- | --- | --- |
| `MODE_CURRENT` | `ai` | 当前调度模式 |
| `INTERVAL` | `3` | 轮询间隔（秒） |
| `BOOT_GRACE` | `45` | 开机宽限秒数（范围内不动节点） |
| `SCREEN_OFF_MODE` | `eco` | 息屏策略：`eco` / `hold`（不限制）/ 其它模式名 |
| `GAME_MODE` / `GAME_GRACE` | `turbo` / `10` | 游戏前台模式 / 退出后台宽限秒数 |
| `AI_ENABLED` | `1` | 允许 `ai` 模式（`0` 时即使选 `ai` 也回退） |
| `AI_TRAIN` | `1` | 在线学习总开关（`0` = 只推理，保留已训练权重） |
| `AI_PAUSE_ON_GAME` | `0` | 白名单游戏期间自动暂停训练（不改变 `AI_TRAIN`） |
| `THERMAL_CUSTOM` | `0` | 开启后全局温控墙覆盖 AI、固定预设、游戏、应用策略和息屏受管模式。关闭后 AI 沿用模型保护，固定模式按原预设运行 |
| `THERMAL_SOFT_C` | `80` | 芯片软限频，40–120°C。CPU 上限 75%，GPU 上限 70% |
| `THERMAL_HARD_C` | `92` | 芯片硬降档，41–120°C，须高于软限频温度。两者同为 120°C 时硬降档优先。CPU 和 GPU 上限降至 30%，连续 3 次触发后冷却 10 步 |
| `THERMAL_BATTERY_C` | `42` | 电池软限频与训练暂停，30–120°C。调高会延迟保护，建议保留默认值 |
| `THERMAL_ASSIST_C` | `75` | AI 负载反馈与随机探索截止温度，35–120°C，实际取此值与 AI 软限频温度的较低值 |
| `AI_TRAIN_THERMAL` / `AI_TRAIN_TEMP_C` | `1` / `80` | 独立的芯片温度训练暂停开关与温控墙，40–120°C。关闭仍保留调频、电池、遥测和压力保护 |
| `AI_SHAPE_MODE` | `balance` | 模型输出 CPU 百分比折算簇形状的基准模式 |
| `AI_COLD_FALLBACK` | `balance` | 模型二进制或策略不可用时的冷回退模式 |
| `GPU_CAP` / `WALT_CAP` | `1` / `0` | 是否控制 GPU 上限 / 是否写 WALT `high_perf` cap（仅 `governor=walt`） |
| `FIGHT_EXTERNAL` | `1` | 外部把已接管的上限抬到目标以上时，`1` 重新压回，`0` 让位。两种设置都保留外部更低的上限 |
| `MAX_CPU_KHZ` / `MAX_GPU_MHZ` | `0` / `0` | 全局 CPU kHz / GPU MHz 绝对上限（`0` = 不限） |
| `LOG_SCOPE` / `LOG_MAX_KB` | `standard` / `256` | 日志详细度（`warnings` / `standard` / `detail`）与轮转阈值 |

</details>

## ⌨ 命令行 CLI

模块入口为 `/data/adb/modules/freqforge/bin/freqforge`。AI 和全局自定义温控均使用内置的 `freqmindd`。

温度使用整数摄氏度，芯片取 CPU、SoC 和 GPU 中最高的有效读数。设置在下一轮生效，开关关闭时保留阈值。固定模式只检测温度并收紧原上限，不启动学习。禁用调度、开机宽限、息屏保持和未接管的 GPU 沿用原行为。模块不修改系统温控服务。

支持 AaTempSpoof 的运行时会自动读取 `/dev/aatempspoof/real_batt_temp`。该文件按 0.1°C 计，读数无效、不可读或超过 180 秒未更新时回退至系统电池温度。电池保护、训练保护、调试记录和 App 使用相同的选源规则。芯片温区独立采样，排除 `cpu-hw-trip-*` 等阈值节点。

CPU 按频表向下选档，缺少可用频点或下限挡住目标时跳过写入。GPU 在 KGSL 和支持 Hz 上限的 GPU/Mali devfreq 节点中选择一条路径，持有期间不切换写入节点。可用 `status` 查看 CPU 行末的当前上限（kHz）和独立的 `gpu_max_mhz` 字段。当前上限与目标可能不同。管理器创建 `disable` 或 `remove` 标志后，守护在下一轮恢复仍由本模块持有的节点并退出。

120°C 是输入上限。要提高软限频温度，请先提高硬降档温度。AI 模式仍会在最迟 80°C 软限频、92°C 硬降档。过高的阈值会延迟模块干预，尤其不要把输入上限当作电池的安全工作温度。

用 `freqforge set THERMAL_SOFT_C 70`、`freqforge set THERMAL_HARD_C 85` 设定阈值，再用 `freqforge set THERMAL_CUSTOM 1` 启用。用 `freqforge set AI_TRAIN_THERMAL 0` 可单独关闭芯片高温暂停训练。`status` 和 `ai status` 返回小写配置键及运行时能力标记 `thermal_supported=1`。守护进程的 `status` 还返回 `thermal_level`（off、normal、soft、battery、hard、unknown）和剩余冷却步数 `thermal_cooldown`。若缺少能力标记，请更新配套模块和运行时。

```sh
MOD=/data/adb/modules/freqforge/bin/freqforge

$MOD status                          # 查看 key=value 状态与 cpu| / gpu| 行
$MOD mode balance                    # 切换当前模式
$MOD policy-set com.example.app ai   # 让指定应用单独参与 AI 智能微调
$MOD ai status                       # 查看模型与应用画像状态
$MOD ai info                         # 查看模型卡与策略信息（含 ai_policy_sha=）
$MOD set AI_PAUSE_ON_GAME 1          # 游戏期间自动暂停训练
$MOD restore                         # 立即按账本安全恢复节点
```

<details>
<summary><b>📜 完整命令列表</b></summary>

| 命令 | 说明 |
| --- | --- |
| `run` / `stop` | 前台运行守护进程 / 停止守护并恢复节点 |
| `status` | `key=value` 状态 + `cpu\|` / `gpu\|` 行 |
| `modes` / `mode <模式>` | 列出模式表 / 切换当前模式 |
| `on` / `off` | 启用 / 关闭限频 |
| `policies` | 列出应用策略 |
| `policy-set <包> <模式>` / `policy-del <包>` | 设置 / 删除应用专属策略 |
| `games` | 列出游戏白名单 |
| `game-add <包>` / `game-del <包>` | 添加 / 移除游戏白名单 |
| `apps` / `fg` | 列出已安装应用 / 输出当前前台包名 |
| `nodes` | 输出 sysfs 节点当前值 |
| `log [n]` | 查看日志尾部 |
| `debug on\|off\|status\|tail [n]\|clear` | 开关调度数据采集 / 查询状态 / 查看或清空采集记录 |
| `set <键> <值>` | 修改 `config.conf` |
| `ai <status\|info\|check\|on\|off\|reset\|step>` | 模型状态 / 模型卡 / 校验 / 开关 / 重置（含应用记录） / 取一步动作 |
| `restore` | 立即按账本恢复节点 |
| `version` | 输出版本号 |

</details>

## 📦 组件与自动发布

三个仓库各自独立维护版本。本模块只从正式 Release 下载以下组件，校验 `manifest.json` 和模型卡后组装：

| 仓库 | 发布物 | 在模块中的角色 |
| --- | --- | --- |
| [FreqMind](https://github.com/RuSheng920/FreqMind) | `FreqMind.zip`（含设备程序 `freqmindd`、策略 `policy.txt`、FP32 模型 `model.bin` 与模型卡 `model.json`） | AI 决策与在线学习内核 |
| [JieTune-App](https://github.com/RuSheng920/JieTune-App) | `JieTune.apk`、`JieTune-legacy.apk` | 注入模块 `app/` 目录的两版管理端 |
| **JieTune**（本仓库） | 完整模块 `JieTune_v*.zip`、`update.json`、`versions.json` 和更新说明 | 最终交付给用户的刷机包 |
| **JieTune**（本仓库） | Log 采集版 `JieTune_v*-log.zip` | 同一正式 Release 内的数据采集包，默认开启采集 |

**版本规则**：初版 `v1.0`，此后按 `v1.1`、`v1.2` 递增；内部 `versionCode` 从 `20000` 起递增。实际版本以 Release 的 `versions.json` 和包内 `module.prop` 为准（源码中的 `v1.0` 是打包模板，由 `release.py` 打包时统一改写）。每个版本使用新标签，**请勿覆盖既有 tag 或 Release 附件**。

设备 OTA / 模块管理器更新入口：
[https://github.com/RuSheng920/JieTune/releases/latest/download/update.json](https://github.com/RuSheng920/JieTune/releases/latest/download/update.json)

<details>
<summary><b>🛠 维护者发布流程（点击展开）</b></summary>

- **云端工作流（已启用）**：只维护 `main` 分支。`.github/workflows/release.yml` 每 15 分钟运行一次（cron `8,23,38,53 * * * *`），并在推送到 `main` 且改动 `module/**`、`tests/**`、`release.py` 或工作流文件时自动触发；工作流先跑全部 Shell 回归测试和打包单测，再调用 `release.py` 检查是否需要发布。
- **组件联动**：FreqMind 与 JieTune-App 推送 `main` 后由各自的 `release.yml` 自动构建并发布正式组件 Release；本仓库每 15 分钟轮询最新正式组件，组件就绪后自动打包，同时上传正式版 `JieTune_v*.zip` 和 Log 采集版 `JieTune_v*-log.zip`。`update.json` 始终只指向正式版。
- **手动执行**：维护者可在干净且已推送到 `origin/main` 的 `main` 分支上运行：

  ```powershell
  python release.py
  ```

  `release.py` 会读取 FreqMind 与 JieTune-App 的最新正式版本以及 `module` 目录的 Git 树摘要（`module` 目录树哈希），与上次 `versions.json` 对比，有变化才递增模块次版本并创建新 tag；完全相同不会重复发布。
- **运行环境要求**：Python 3.11+、Git、已登录的 GitHub CLI（`gh`）。

</details>

---

## 📄 许可证

本仓库自身的 Shell 脚本（`module/`、`tests/`）、WebUI 模板（`module/webroot/`）、打包脚本 `release.py` 与文档采用 **[GNU General Public License v3.0（GPL-3.0）](LICENSE)** 授权。

- 你可以自由使用、修改和再分发上述 GPL-3.0 模块脚本，也可以用于商业用途；但对外分发修改版时必须继续以 **GPL-3.0** 开源、提供对应完整源码，并保留原有版权与许可证声明。
- **官方 Release 包内注入的模型与 App 不随 GPL-3.0 重新授权**：打包时注入的模型组件（`ai/policy.txt`、`ai/model.bin`、`ai/model.json`、`bin/freqmindd`，来自 [FreqMind](https://github.com/RuSheng920/FreqMind)）和内置 APK（`app/FreqForge.apk`、`app/FreqForge-legacy.apk`，来自 [JieTune-App](https://github.com/RuSheng920/JieTune-App)）是独立作品，各自适用 **[PolyForm Strict License 1.0.0](https://github.com/RuSheng920/FreqMind/blob/main/LICENSE)**（源码可见、非开源协议）。它们与模块脚本属于单纯聚合（aggregate）：你可以**原样转发作者构建的官方未修改 `JieTune_v*.zip` / `*-log.zip`**（该原样随附权限已由对应组件 LICENSE 明确授予），但**未经作者书面许可，不得抽取、修改模型或 APK，也不得将其放入二改模块包中再次发布**。
- 本仓库源码本身不包含模型权重和 APK；直接从源码使用/二改 GPL-3.0 脚本部分完全遵循 GPL-3.0 即可。

> 本段中文说明仅供参考：GPL-3.0 部分以 [LICENSE](LICENSE) 英文原文为准；模型与 App 部分以其各自仓库 `LICENSE` 英文文本为准。

---

<div align="center">
  <sub>作者：<a href="https://github.com/RuSheng920">凡世如笙</a> · 兼容身份：模块 ID <code>freqforge</code> / 包名 <code>com.freqforge</code></sub><br>
  <sub><a href="https://github.com/RuSheng920/JieTune">JieTune 模块</a> · <a href="https://github.com/RuSheng920/JieTune-App">JieTune-App 管理端</a> · <a href="https://github.com/RuSheng920/FreqMind">FreqMind 模型</a></sub>
</div>

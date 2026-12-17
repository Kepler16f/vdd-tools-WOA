# vdd-tools-WOA

面向 **Windows 11 ARM64（Windows on ARM）** 的原生虚拟显示器（IddCx / UMDF）驱动方案与配套 **Tauri v2** 桌面工具箱，用于在**保持 Secure Boot 开启、无需关闭驱动签名强制或开启测试签名**的前提下，为远程桌面 / 串流场景（当前主要适配网易 UU 远程）提供稳定、任意分辨率的虚拟显示器支持。

---

## 核心特性

### 1. ARM64 原生虚拟显示驱动（`uu-idd-arm64`）
- **WHQL 宿主 + ROOT 持久设备**：通过 `devgen /add /bus ROOT` 创建重启不丢失的 `ROOT\DEVGEN\GAMEVIEWERIDDDRIVER` 设备节点，将自研 ARM64 UMDF 2.25 / IddCx 1.2 驱动挂载于已通过 WHQL 签名的宿主驱动之下，**Secure Boot 可全程保持开启**。
- **EDID 身份与任意分辨率解耦**：插屏时按控制端请求上报 Dell（`DELD0E6`）或 Lenovo EDID 身份，同时在 `ParseMonitorDescription`、`GetDefaultDescriptionModes` 与 `QueryTargetModes` 中返回自定义的任意分辨率模式表（支持 `200×200` 至 `8192×4320`、总像素不超过 8K、刷新率 `1–240 Hz`）。
- **防闪烁、防死循环与防 DWM 卡死**：
  - 支持 `0x30C010`（`IOCTL_PREPARE_MODES`）插屏前预暂存与 `0x30C00C` 运行中就地更新（`IddCxMonitorUpdateModes`，绝不触发热拔插循环）。
  - **尾沿去抖定时器**：模式变更采用 800ms 稳定窗口 + 2000ms 冷却间隔，并由 Win32 线程池定时器（`CreateThreadpoolTimer`）兜底提交，既消除 Windows 分屏（Snap）导致的模式风暴闪烁，又确保单次分辨率更新不会丢失。
  - **幂等插拔**：`0x30C004`（PlugIn）与 `0x30C008`（PlugOut）均支持幂等调用，防止锁屏重连或断连清理时触发客户端重试风暴。
  - **非阻塞 SwapChain 停止**：`SwapChainProcessor` 采用 `shared_ptr` 生命周期管理，`StopProcessor` 最多有界等待 500ms（50×10ms），避免无限阻塞 DWM 显示线程。
  - **双通道诊断日志**：低频生命周期事件写入无锁内存环形缓冲（通过 `IOCTL 0x30C3C0` 读取，避开 UU 占用的 `0x30C014`）；控制路径写穿日志记录至 `C:\ProgramData\uu-vdd-io.log` 并按 512 KB 自动轮转（`uu-vdd-io.log.old`）。
- **开机兜底自愈**：通过 `SYSTEM / AtStartup` 计划任务 `UU-ARM64-VDD-Boot` 运行 `ensure-vdd.ps1`，并在 `devcon update` 后二次校验 UMDF DLL SHA-256，防止系统或驱动更新还原 DLL。

### 2. 桌面端工具箱（`uu-vdd-toolbox`）
- **原生 ARM64 轻量化架构**：Tauri v2（Rust 后端 + 静态 HTML/CSS/JS 前端，依赖系统 WebView2，无 Node 构建打包负担）。
- **模块化注册表**：通过编译期注册表 `DRIVER_MODULES` 与 `APP_PROVIDERS` 统一管理驱动维护模块与应用补丁提供方，前端按后端状态自动渲染。
- **异步非阻塞执行**：状态检测、驱动安装/回滚、补丁与诊断命令均通过 `spawn_blocking` 异步执行，不阻塞 UI 线程。
- **严格哈希门禁与安全回滚**：应用补丁脚本仅在目标可执行文件与补丁产物**均精确命中固定 SHA-256** 时才执行写入，非已知版本返回 `UNSUPPORTED` 且绝不强行覆盖；支持独立回滚应用或全量回滚驱动。
- **Windows 原生体验**：
  - 支持在界面内一键 UAC 提权重启（通过 `--elevated` 安全移交单实例互斥量）。
  - 支持跟随系统 / 浅色 / 深色主题实时切换、原子配置持久化、窗口尺寸记忆。
  - 支持创建直接指向主程序的桌面快捷方式，通过原生 `.lnk` 头部的 `RunAsUser` 标志（`0x2000`）实现管理员启动。

---

## 目录结构

```text
vdd-tools-WOA/
├── README.md
├── .gitignore
├── uu-vdd-toolbox/                 # Tauri v2 桌面工具箱
│   ├── frontend/                   # 静态前端（index.html / style.css / app.js / icons）
│   ├── src-tauri/                  # Rust 后端（Cargo.toml / tauri.conf.json / src/main.rs）
│   ├── tools/make_icons.py         # 图标生成脚本
│   ├── 启动工具箱.bat
│   └── 以管理员身份启动.bat
└── uu-idd-arm64/                   # ARM64 虚拟屏驱动、脚本与研究文档
    ├── superscreen/
    │   ├── driver/                 # 当前任意分辨率驱动源码 (Driver.cpp / Driver.h / Modes.h / Public.h)
    │   ├── baseline/               # 改造前基线源码
    │   ├── tests.cpp               # Modes 解析与边界单元测试
    │   └── build.ps1               # MSVC ARM64 + WDK 编译脚本
    ├── app/                        # 底层 IOCTL 命令行测试工具 (idd_test.exe 源码)
    ├── scripts/                    # 驱动部署、开机兜底、补丁验证与回滚脚本
    │   ├── install-root-vdd.ps1
    │   ├── ensure-vdd.ps1
    │   ├── verify-root.ps1
    │   ├── rollback-root.ps1
    │   ├── patch-uu.ps1
    │   └── rollback-uu.ps1
    ├── verification/               # 驱动源码补丁 diff 与验证记录
    └── analysis/                   # 反汇编、IOCTL 验证与压力测试脚本
```

---

## 使用前准备（环境要求）

- **操作系统**：Windows 11 ARM64（已在 `10.0.22631` 验证，Secure Boot 开启）。
- **运行时依赖**（使用预编译 Release）：
  - Microsoft Edge WebView2 Runtime（Windows 11 通常已自带）。
  - 如需执行驱动部署/修复（`install-root-vdd.ps1`）：需在驱动存储区预置 WHQL 签名的宿主驱动包（`spacedeskdisplay.inf`），以及 WDK ARM64 工具 `devgen.exe`、`devcon.exe`。
  - 如需读取驱动内存环形日志（`read-log.py`）：需安装 Python 3（可通过环境变量 `UU_VDD_PYTHON` 指定路径）。

---

## 快速开始

### 方式一：使用 Release 预编译包

1. 从 [Releases](https://github.com/Kepler16f/vdd-tools-WOA/releases) 下载对应版本的压缩包。
2. 解压至本地工作目录（工具箱会自动从可执行文件上级目录查找 `uu-idd-arm64\scripts`，也可通过环境变量 `UU_VDD_PROJECT` 指定路径）。
3. 运行 `uu-vdd-toolbox.exe`（或双击 `启动工具箱.bat` / `以管理员身份启动.bat`）：
   - **状态总览**：查看虚拟显示设备、UMDF DLL 哈希、服务及开机任务状态。
   - **驱动维护**：点击「验证当前状态」或提权后点击「检查并修复驱动」。
   - **诊断工具**：可通过内置工具直接执行 `status / plug / modes / out` 自检并查看环形日志与 IOCTL 日志。

### 方式二：从源码构建

#### 1. 编译 ARM64 驱动与单元测试

需安装 Visual Studio 2022 BuildTools（ARM64 C++ 工具链）及对应版本的 Windows SDK / WDK（置于 `uu-idd-arm64/wdkroot/`）：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\uu-idd-arm64\superscreen\build.ps1 -Source driver
```

脚本会先编译并运行 `superscreen/tests.cpp`（10,000 组随机模式/边缘包测试），通过后输出 `uu-idd-arm64/superscreen/out-driver/GameViewerIddDriver.dll`。将其复制到 `uu-idd-arm64/build-flex/GameViewerIddDriver.dll`，并在更新驱动源码后同步更新 `uu-vdd-toolbox/src-tauri/src/main.rs` 中的 `EXPECTED_DRIVER_HASH`。

#### 2. 编译桌面工具箱

需安装 Rust ARM64 工具链（`rustup` stable MSVC）：

```powershell
# 可选：前端语法检查
node --check .\uu-vdd-toolbox\frontend\app.js

# 构建 Release
cd .\uu-vdd-toolbox\src-tauri
cargo build --release --locked
```

编译产物位于 `uu-vdd-toolbox/src-tauri/target/release/uu-vdd-toolbox.exe`。

---

## IOCTL 接口约定

驱动暴露设备接口 GUID `{C5710012-F569-4079-8414-564AB6328347}`：

| IOCTL 代码 | 名称 | 说明 |
|---|---|---|
| `0x30C004` | `IOCTL_CHANGER_IDD_PLUG_IN` | 插入虚拟显示器（幂等；已存在时就地更新模式） |
| `0x30C008` | `IOCTL_CHANGER_IDD_PLUG_OUT` | 拔出虚拟显示器（幂等；未插屏也返回成功） |
| `0x30C00C` | `IOCTL_CHANGER_IDD_UPDATE_MONITOR_MODE` | 更新模式列表（无屏时预暂存，有屏时去重+防抖后就地更新） |
| `0x30C010` | `IOCTL_PREPARE_MODES` | 插屏前预暂存分辨率模式列表 |
| `0x30C3C0` | `IOCTL_CHANGER_IDD_GET_LOG` | 读取驱动内无锁环形诊断日志 |

> 注意：`0x30C014` 为控制端保留功能号，本驱动不占用该编号。

---

## 卸载与回滚

可在工具箱界面内点击「回滚到原版」，或以管理员身份运行：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\uu-idd-arm64\scripts\rollback-root.ps1
```

回滚脚本会注销开机任务 `UU-ARM64-VDD-Boot`、移除 `ROOT\DEVGEN\GAMEVIEWERIDDDRIVER` 设备、恢复原版签名 UMDF DLL，并清理工具箱部署的临时运行目录（如仅需还原应用文件请使用 `rollback-uu.ps1`）。

---

## 声明与开源协议

- 虚拟显示驱动代码基于 Microsoft Indirect Display Driver 示例（[MS-PL](uu-idd-arm64/superscreen/LICENSE)）及开源 IddCx 方案修改。
- 本仓库**不包含**任何第三方闭源商业软件的原始或修改后可执行文件、私有签名证书或微软 WDK 二进制安装包。
- 修改系统驱动与设备节点具有一定风险，请在操作前确认已备份重要数据，仅用于个人学习与设备兼容性调试。

# UU 远程 · ARM64 虚拟屏工具箱

Tauri v2 原生 ARM64 桌面工具箱，用图形界面封装本机已验证的 UU 虚拟屏修复链路（WHQL 宿主 + 自研 UMDF 驱动 + UU 服务端/客户端补丁）。前端为无构建依赖的静态页面，通过 WebView2 与 Rust 后端 IPC 通信。

## 启动

- 双击 `启动工具箱.bat`（普通权限启动，修复/回滚时可在界面内一键 UAC 提权）。
- 或双击 `以管理员身份启动.bat`（直接 UAC 提权启动）。
- 构建产物：`src-tauri/target/release/uu-vdd-toolbox.exe`。

## 功能

### 状态总览
虚拟显示 ROOT 设备、UMDF 驱动哈希（对比固定值 `412FDC66…`）、UU 服务、开机兜底任务、当前权限。

### 驱动维护（驱动模块 `arm64-vdd`）
- **验证当前状态**：`verify-root.ps1`
- **检查并修复驱动**：`install-root-vdd.ps1`（缺失 WHQL 包时会自动尝试暂存；重建 ROOT 设备、替换 UMDF DLL、注册 `UU-ARM64-VDD-Boot`）
- **回滚到原版**（危险操作，二次确认）：`rollback-root.ps1`（先停 UU，恢复签名 spacedesk DLL 与原版 UU 文件，仅删除工具箱自己安装的文件，重启 UU）

### 应用修复（应用提供方 `uu-remote`）
- **自动发现 UU 安装目录**：环境变量 `UU_VDD_UU_PATH` → 常见安装目录 → 卸载注册表（HKLM 64/32 位、HKCU）→ 运行中的 UU 进程 → 桌面/开始菜单快捷方式；校验目录中同时存在 `GameViewerServer.exe` 与 `GameViewer.exe`。不会改动桌面已有的 `UU远程.lnk`。
- **检查安装与补丁状态**：`patch-uu.ps1 -CheckOnly`
- **检查并应用补丁**：`patch-uu.ps1`（仅在补丁产物与当前文件都命中固定哈希时写入；停止服务后恢复/重启；非已知版本输出 `UNSUPPORTED` 且不覆盖）
- **重启 UU 服务**
- **还原 UU 原版文件**（危险操作，二次确认）：`rollback-uu.ps1`（使用校验过的原版备份恢复服务端/客户端，不影响虚拟屏驱动）

固定哈希（`scripts/patch-uu.ps1`、`rollback-uu.ps1` 中强制校验）：

| 文件 | 状态 | SHA256 |
|---|---|---|
| 驱动 DLL | 当前 | `412FDC66EE39B94FE6F610688E9BFD1113BD58761204B0A8D03E6CD97395C945` |
| GameViewerServer.exe | 官方原版 | `176BF27FFF5EFA29A5710C5C9C765DD352B04F5C2FAC1FC444248ACFA47A843E` |
| GameViewerServer.exe | 已打补丁 | `DF8AEA6854285C5C31C986652D6009BE305C55B9A78D9548F922D7D5DD192554` |
| GameViewer.exe | 官方原版 | `C5A6F76BDDAB932B4C6EE69FE699CB74B3AC53F2564FCB8FFF12CECE0E27A093` |
| GameViewer.exe | 早期兼容版 | `CC51DD4F5F544C6F3F3CC5C091E6276F0BEB05BB1F0CA49B40E3BEEB3EFDC5B5` |
| GameViewer.exe | 已打补丁 | `28C5E0629A0EAADB7152330052071669FED2859BE18D21170091F249B805256C` |

### 诊断工具
- 驱动底层 IOCTL 自检：`status / plug / modes / out`
- 驱动环形日志（`0x30C3C0`）、IOCTL 日志 `C:\ProgramData\uu-vdd-io.log`、验证文档

### 设置
- **主题**：跟随系统 / 浅色 / 深色，选择后立即生效并原子写入 `%APPDATA%\com.local.uuvdd.toolbox\settings.json`（临时文件 + rename）。跟随系统使用 `prefers-color-scheme`，系统主题变化时界面实时响应；同时同步原生窗口标题栏主题。
- **图标**：固定使用默认「极光」图标（`frontend/icons/aurora.*`），设置页不提供图标选择。
- **桌面快捷方式**：创建 / 更新 `桌面\UU 虚拟屏工具箱.lnk`，直接指向 exe 并使用默认图标；可选「以管理员身份启动」——通过原生 `.lnk` 的 `RunAsUser` 标志（等同快捷方式「以管理员身份运行」勾选）实现 UAC 提权，不使用容易被拦截的隐藏 PowerShell 包装；不会修改已有 `UU远程.lnk`。
- **模块框架信息**：显示驱动项目目录、配置文件路径、已注册模块列表。
- **窗口大小记忆**：默认 1040×700（适配 1280×800 屏幕），自动记录窗口宽高与最大化状态（写入同一 `settings.json` 的 `window_width` / `window_height` / `window_maximized`），下次启动恢复并居中显示；启动后 1.5 秒内的系统尺寸钳制不会覆盖已保存尺寸。
- **单实例**：使用 Windows 命名互斥量（`Local\UUVDDToolboxSingleInstance`）；重复启动不会创建新窗口，只唤醒并前置已有窗口后退出。

## 模块化框架

后端在 `src-tauri/src/main.rs` 维护两张编译期注册表：

- `DRIVER_MODULES: &[ModuleDef]` —— 驱动修复模块（当前：`arm64-vdd`）
- `APP_PROVIDERS: &[ModuleDef]` —— 应用修复提供方（当前：`uu-remote`）

```rust
struct ModuleDef {
    kind: &'static str,          // "driver" | "app"
    id: &'static str,            // 唯一标识，前端操作按 id 分发
    name: &'static str,
    summary: &'static str,
    accent: &'static str,
    actions: &'static [ActionDef], // id / label / description / danger / requires_admin
    inspect: fn(&Status) -> ModuleRuntime, // 探测路径、状态文本、ok/warn/err
    run: fn(&str) -> Result<String, String>, // 执行 inspect/repair/rollback 等动作
}
```

- `get_modules` 统一返回 `{ drivers, apps, status, project_root }`，前端「驱动维护」「应用修复」页面完全按返回值自动渲染，不需要为新应用修改界面代码。
- `run_module_action(module_id, action_id)` 统一校验模块/动作存在性，危险动作由前端弹出二次确认，`requires_admin` 的动作在非管理员权限下直接拒绝并引导 UAC 提权重启。
- 子进程统一带超时（60–300 秒）、退出码检查、UTF-8 输出解码；PowerShell 脚本输出异常会带退出码返回前端。
- 新增应用提供方步骤：
  1. 在 `uu-idd-arm64/scripts/` 下实现 `*-check.ps1` / `*-patch.ps1` / `*-rollback.ps1`（或任意可执行探测/修复逻辑），所有写操作自行做路径发现、哈希校验与备份；
  2. 在 `main.rs` 增加 `XXX_ACTIONS`、`inspect_xxx(&Status)`、`run_xxx_action(action)`；
  3. 将 `ModuleDef` 条目加入 `APP_PROVIDERS`（新驱动加入 `DRIVER_MODULES`）；
  4. 如需要新的状态字段，扩展 `Status` 与 `get_status_inner`（或让 `inspect` 自行探测）。界面、控制台、权限门禁与确认弹窗自动生效。

## 目录结构

```
C:\dev\vd\
├── uu-idd-arm64\                  # 驱动源码、脚本、验证文档（后端默认项目目录）
│   ├── scripts\
│   │   ├── patch-uu.ps1           # 路径发现 + 哈希校验 + UU 补丁
│   │   ├── rollback-uu.ps1        # 仅还原 UU 原版文件
│   │   ├── install-root-vdd.ps1   # 驱动安装/修复
│   │   ├── verify-root.ps1
│   │   ├── rollback-root.ps1      # 驱动 + UU 全量回滚
│   │   └── ensure-vdd.ps1         # 开机兜底
│   └── backup\scripts-pre-toolbox-20261217\  # 工具箱改造前的脚本备份
└── uu-vdd-toolbox\                # 本工具箱
    ├── frontend\                  # 静态前端（index.html / style.css / app.js / icons\aurora.*）
    ├── src-tauri\                 # Rust 后端与 Tauri 配置
    ├── tools\make_icons.py        # 默认图标生成脚本（PNG + ICO + 窗口用 RGBA）
    ├── 启动工具箱.bat
    └── 以管理员身份启动.bat
```

## 路径与环境变量

- 项目目录自动发现：从 exe 位置向上查找同级 `uu-idd-arm64\scripts`，兜底 `C:\dev\vd\uu-idd-arm64`；可用环境变量 `UU_VDD_PROJECT` 覆盖。
- UU 安装目录探测：优先环境变量 `UU_VDD_UU_PATH`。
- Python（仅诊断读驱动日志用）：默认 ARM64 Python 路径，可用 `UU_VDD_PYTHON` 覆盖。

## 开发与构建

```powershell
# 前端语法检查
node --check frontend/app.js

# 重新生成图标（需要 Pillow）
& "$env:LOCALAPPDATA\Programs\Python\Python314-arm64\python.exe" -I tools/make_icons.py

# 构建前先关闭正在运行的实例
Stop-Process -Name uu-vdd-toolbox -Force -ErrorAction SilentlyContinue
cd src-tauri
cargo check --locked
cargo build --release --locked
```

依赖：Rust stable（ARM64 MSVC）、WebView2 Runtime、VS BuildTools + WDK NuGet（仅重新编译驱动时需要）。Tauri 依赖已在 `Cargo.lock` 锁定。

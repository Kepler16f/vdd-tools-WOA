# UU 远程虚拟屏 — Windows 11 ARM64 原生驱动方案

## 一、结论（2026-12-16 22:5x 最新状态）

1. **驱动本体**：`build-flex/GameViewerIddDriver.dll`（PE32+ ARM64，导出 `FxDriverEntryUm`）是任意分辨率版本。`PlugInMonitor` 按 UU 请求的 `MonitorEDID`（0=Dell、1=Lenovo）创建带 EDID 身份的显示器（`MONITOR\DELD0E6`），同时 `ParseMonitorDescription` / `GetDefaultDescriptionModes` / `QueryTargetModes` 返回 flex 暂存的任意模式表。模式表通过 `0x30C010`（插屏前预暂存）或 `0x30C00C`（运行中更新，去重后 `IddCxMonitorUpdateModes` 立即生效）下发；不热拔插显示器。**显示器已存在时 `0x30C004` 插屏变为幂等**（就地应用暂存模式并返回成功），避免锁屏后 UU 的重试风暴。swapchain 停止有界等待（50×10ms）。
2. **重启后设备不再丢失**：设备是 **`ROOT\DEVGEN\GAMEVIEWERIDDDRIVER`**（`devgen /add /bus ROOT`）。ROOT 设备写入 `Enum\ROOT`，重启由 PnP 重新枚举并自动绑定已入库的 WHQL `oem109.inf`。22:02 的真实重启已确认设备仍为 `Status OK`。
3. **启动兜底**：`UU-ARM64-VDD-Boot` 计划任务为 **SYSTEM / AtStartup**，运行 `C:\Program Files\UU-VDD\ensure-vdd.ps1`；设备被删或 DLL 被覆盖时自动重建。实测“删除设备 → 运行任务 → 设备恢复 OK”。
4. Secure Boot 保持开启；未用测试签名，也未关闭驱动签名强制。仍是“WHQL 宿主包 + 替换其 UMDF 用户态 DLL”。

## 二、三个问题与修法

### 1. 重启后设备消失（已修复）

- 旧设备是 `devgen /add /bus SWD` 创建的软件设备，SWD 重启即失效；旧脚本又对幽灵节点（`Present=False`）判断为“设备存在”，跳过重建。
- 修复：`ROOT` 枚举设备 + 启动兜底任务。

### 2. 新的任意分辨率驱动装不上（已修复）

- 新驱动之前按普通驱动包安装，自带 INF + 自签 catalog；本机 WHQL 强制，`pnputil` 报 `0x800B0100`。
- 修复：不装它的 INF，继续替换 WHQL spacedesk 宿主的 UMDF 服务 DLL。该文件是 DriverStore 硬链接（属主 TrustedInstaller），替换时按需 `takeown` + `icacls`。
- 安装脚本在 `devcon update` 之后会重新校验 DLL 哈希；如果 PnP 重新链接把旧 DLL 放回来，会自动重新写入。

### 3. 第一帧后卡死、整机黑屏（已修复）

- 现象：能出第一帧，随后几乎无法操作，最终电脑黑屏。
- 证据：`C:\ProgramData\uu-vdd-flex.log` 记录了连续 45/49 个模式更新和 **608 次 departure/arrival**；显示事件日志每约 2 秒出现一次 `SDC_FORCE_MODE_ENUMERATION`。旧实现每次 `0x30C00C` 都强制重插显示器，活跃 swapchain 被反复销毁 → 显示栈卡死/黑屏。
- 修复：
  1. 驱动支持 **`0x30C010` 插屏前预暂存**：UU 原始流程就是“先配置模式，再插屏”，arrival 时直接暴露安卓分辨率。
  2. 运行中的 `0x30C00C` 只调用 `IddCxMonitorUpdateModes`，**绝不 departure/arrival**；相同模式表直接去重返回。
  3. 服务端恢复为 `df8aea`（13 处防卸载补丁，保留 UU 原始“预配置→插屏”顺序）；`display301` 的 4 处“先插屏再更新”补丁已退役，因为正是它制造了插屏后的模式更新循环。

### 4. 调整缩放比例时偶发卡死（本轮修复）

- 现象：基本可用后，调整显示缩放比例偶发卡死。
- 证据：23:00–23:06 期间系统日志出现多次 `SetDisplayConfig(...SDC_FORCE_MODE_ENUMERATION)`，无 GPU 超时或崩溃；锁屏时 `SetDisplayConfig` 返回 5 是系统限制，与驱动无关。
- 根因（两个竞态）：
  1. `UnassignSwapChain` 原来 `WaitForSingleObject(thread, INFINITE)`；缩放/DWM 重配显示会触发 swapchain 回收或重建，若 worker 正在 IddCx 调用中，DWM 线程被无限阻塞 → 卡死。
  2. 缩放重配期间 UU 可能下发 `0x30C00C`，旧代码在活跃显示器上调用 `IddCxMonitorUpdateModes` 并替换 `snapshot()`（模式查询回调读取同一列表），计数/填充两次查询之间可能不一致。
- 修复：
  1. `SwapChainProcessor` 改为 `shared_ptr` 生命周期；`StopProcessor` 只发停止信号并最多等待 100ms，必要时让 worker 异步退出，绝不 `INFINITE` 阻塞显示线程。
  2. 活跃期 `0x30C00C` 保持“相同去重、列表变化时 `publish + IddCxMonitorUpdateModes` 立即生效”，仍不 departure/arrival。（曾尝试活跃期只暂存 `deferred-active`，已回退。）
  3. **（拔插循环的真正根因）** flex 驱动曾忽略 `MonitorEDID`，始终创建无 EDID 的 `Default_Monitor`。反汇编 UU 驱动/服务端可见：UU 原版驱动在 `MonitorEDID<2` 时用 Dell/Lenovo EDID 创建显示器，服务端 `0x30C010`(配置模式) 后调用带 25 次重试的 plug 包装，并周期检查显示器身份；`Default_Monitor` 不符合预期，导致约每 2–3 秒一轮：`0x30C010` → `0x30C004`×26 次 `c0000033`(EXISTS) → `0x30C008` → `0x30C004`，最终看门狗复位（LiveKernelEvent `0x1b8`、Kernel-Power 41/142）。修复：恢复 EDID 身份 + Parse 回调返回 flex 模式表。
  4. **（同时保留的防撞号修复）** 诊断 GET_LOG 曾占用 **`0x30C014`**（UU 自己的功能号）。已移到未占用的 **`0x30C3C0`**（function 0x10F0），`0x30C014` 恢复 `STATUS_NOT_IMPLEMENTED`（GetLastError=1）；虽然它不是拔插循环根因，但仍是必须避免的冲突。
  5. 驱动内诊断改为无锁内存环形日志，通过 `0x30C3C0` 读取，不在 DWM/显示线程做文件 IO。

### 5. 锁屏后再次陷入插拔循环（本轮修复）

- 现象：缩放/超级屏正常后，切后台自动锁屏，解锁后（或锁屏期间）又出现反复插拔并最终卡死。
- 日志：`00:53` 起每 2–3 秒一轮 `0x30C010(hasMonitor=1)` → `0x30C004`×26 次 `c0000033` → `0x30C008` → `0x30C004`；这次显示器身份已是 `DELD0E6`，且 `0x30C014` 已返回 `c0000002`，所以原因是 UU 在锁屏/显示变更后无条件重跑“配置模式→插屏”，而我们对已存在的显示器返回 `MONITOR_EXISTS`，触发 UU 的 25 次重试与强制 out/in。
- 修复：`PlugInMonitor` 在显示器已存在时变为**幂等**——用 `IddCxMonitorUpdateModes` 就地应用 `0x30C010` 暂存的模式表并返回成功，不再返回 `MONITOR_EXISTS`，也不再 out/in。
- 验证：模拟 UU 的连续“配置→plug”（首次 + 4 次重复）全部一次成功，环形日志记录 `plug idempotent idx=0 count=3 status=00000000`，无 `30c008` 拔出。

### 6. 与 UU/其他应用分屏时虚拟屏闪烁、断连后不退屏（本轮修复）

- 现象：把 UU 与其他应用 Windows 分屏（Snap）后，虚拟屏反复闪烁；断开远程连接后无法退出、显示器不还原。
- 日志：分屏期间 UU 每秒 3–5 次下发 `0x30C010`+plug；即使列表相同已去重，45/49 两种列表来回切换仍每次调用 `IddCxMonitorUpdateModes` → DWM 重配 → 闪烁。断连时 UU 连续调用 `0x30C008`，显示器已不存在时旧代码返回 `c0000034`，UU 认为清理失败。
- 修复：
  1. 新增模式**去抖**：不同模式表必须在 800ms 内保持稳定、且距上次实际应用 ≥2s 才调用 IddCx；快速来回切换只暂存（`debounced`），不重配 DWM，因此不闪。
  2. `0x30C008` plug-out 幂等：无显示器时也返回成功（`out idempotent none`），UU 断连清理能完成并还原显示器。
- 验证：A/B 模式表以 150ms 间隔交替 10 次，日志几乎全是 `debounced/dedup`，稳定后才 `update applied` 一次；连续两次 plug-out 均成功。

## 三、任意分辨率的实现要点

- `PlugInMonitor` 在 `MonitorEDID<2` 时传入对应 Dell/Lenovo EDID（与 UU 原版驱动一致），`MonitorEDID>=2` 时仍可创建无 EDID 显示器用于测试。
- `IddRustDeskParseMonitorDescription` 返回全局 `g_parseModeList`（由 `0x30C010`/`0x30C00C` 设置），因此 EDID 身份与任意模式可以同时成立。
- `EvtIddCxMonitorGetDefaultDescriptionModes` / `EvtIddCxMonitorQueryTargetModes` 返回驱动内的 `flex::List`。
- `0x30C010`（`IOCTL_PREPARE_MODES`）只暂存，不碰当前显示器；下一次 `0x30C004` arrival 用暂存列表作为默认模式表。
- 若 `0x30C004` 到达时显示器已存在（锁屏/显示变更后的 UU 重试），不再返回 `MONITOR_EXISTS`，而是把暂存列表用 `IddCxMonitorUpdateModes` 就地应用并返回成功（`plug idempotent`）。
- `0x30C00C`（`IOCTL_CHANGER_IDD_UPDATE_MONITOR_MODE`）：
  - 无显示器时按预暂存处理；
  - 有显示器且列表未变 → 直接返回；
  - 列表变化 → `IddCxMonitorUpdateModes` 更新目标模式，不重插。
- 实测：预暂存 `[1080x2400@60, 1440x3200@60, 1920x1080@60]` 后插屏，GDI 模式表包含这三项；连续 10 次 `0x30C00C` 更新后监视器实例 ID 不变（`no_replug True`）。
- 活跃期不同模式更新：日志 `update applied idx=0 status=00000000`，随后 Windows 正常重配 swapchain（assign/unassign 9–35ms），不会触发 UU 重试插拔。

## 四、交付物

| 文件 | 说明 |
|---|---|
| `build-flex/GameViewerIddDriver.dll` | **当前稳定版驱动**，sha256 `412fdc66ee39b94fe6f610688e9bfd1113bd58761204b0a8d03e6cd97395c945` |
| `build/GameViewerIddDriver.edid.dll` | 旧 EDID 驱动，sha256 `dc1f9612...`，备用 |
| `superscreen/driver/` | 驱动源码 |
| `verification/DIFF-driver-flex.patch` | 相对 `superscreen/baseline` 的源码 diff（需按本轮改动重新生成） |
| `scripts/install-root-vdd.ps1` | 安装/迁移：ROOT 设备 + DLL 替换 + 哈希复核 + 启动任务 |
| `scripts/ensure-vdd.ps1` | 启动兜底脚本（部署到 `C:\Program Files\UU-VDD\`） |
| `scripts/verify-root.ps1` | 重启后自检 |
| `scripts/rollback-root.ps1` | 回滚 |
| `patched/GameViewerServer.exe` | 服务端 `df8aea...`（13 处防卸载补丁，原始预配置顺序） |
| `repair-20261216/display301/GameViewerServer.exe.display301.bak` | 已退役的 29f621 显示补丁版本备份 |
| `repair-20261216/rootfix/spacedesk-flex-replug-444217.dll` | 上一版“重插”驱动备份 |

## 五、部署 / 升级步骤

```powershell
# 管理员
powershell -ExecutionPolicy Bypass -File C:\dev\vd\uu-idd-arm64\scripts\install-root-vdd.ps1
# 重启后自检
powershell -ExecutionPolicy Bypass -File C:\dev\vd\uu-idd-arm64\scripts\verify-root.ps1
```

安装脚本：确认 WHQL 包在库 → 部署 `C:\Program Files\UU-VDD\` → 停设备替换两个 UMDF DLL → 创建/绑定 ROOT 设备 → 设置 FriendlyName → `devcon update` 后复核 DLL 哈希（必要时重写）→ 注册 SYSTEM 启动任务。

## 六、验证结果

- 22:02 真实重启后：`ROOT\DEVGEN\GAMEVIEWERIDDDRIVER` `Status OK`、`DriverInfPath=oem109.inf`、`ConfigFlags=0`；接口存在；`idd_test status` → `DEVICE_CREATED=1`。
- 启动兜底：`devcon remove` 后运行任务 → `creating ROOT device ... final status=OK present=True`。
- 预暂存：`0x30C010` 后插屏，虚拟适配器 GDI 模式表 = `1080x2400@60, 1280x720@60, 1440x3200@60, 1920x1080@60`。
- 无重插：10 次 `0x30C00C` 后监视器实例仍是 `MONITOR\Default_Monitor\...\0007`。
- 压力：40 次活跃模式更新均在毫秒级返回，设备保持 `DEVICE_CREATED=1`。
- 活跃模式更新：`0x30C00C` 不同列表 → `update applied`，无 deferral、无重插；随后 DWM 正常重配 swapchain。
- 重新配置压力：10 轮 extend/internal 全部返回（最慢 2.1s，属 Windows 显示重配本身）；`proc stop requested` 与 `proc run exit` 计数一致（19/19），无 worker 卡住。
- 诊断日志改为内存环形缓冲，`IOCTL 0x30C3C0` 可读回（已实测返回 45 字节）；`0x30C014` 恢复返回 `ERROR_INVALID_FUNCTION`。
- EDID 身份 + 任意模式：预暂存 `[1080x2400,1440x3200,1920x1080]` 后以 `edid=0` 插屏，显示器实例为 `MONITOR\DELD0E6\...`（Dell EDID），GDI 模式表同时包含 `1080x2400@60, 1280x720@60, 1440x3200@60, 1920x1080@60`。
- 拔插循环日志证据：`C:\ProgramData\uu-vdd-io.log` 每轮含 `ioctl 30c014 -> c0000023`、26×`ioctl 30c004 -> c0000033`、`ioctl 30c008 -> 00000000`、`ioctl 30c004 -> 00000000`；修复后该循环条件消失。

## 七、UU 补丁状态（升级会覆盖）

- `GameViewerServer.exe`：`df8aea6854285c5c31c986652d6009be305c55b9a78d9548f922d7d5dd192554`（13 处：阻止移除设备/卸载 INF/删除 DLL，固定 adapter 数=1，更新/安装 thunk 返回 true）。
- `GameViewer.exe`：`28c5e0629a0eaadb7152330052071669fed2859be18d21170091f249b805256c`（无线副屏架构检查放行）。
- 升级后重新应用：`scripts/apply-uu-patch.ps1`（服务端），客户端用 `repair-20261216/wireless` 的补丁产物。

## 八、已知限制

- UU 若在已插屏后再次发送**不同的**模式表，驱动会 `publish + IddCxMonitorUpdateModes` 立即生效（相同列表去重）。
- 自定义 IOCTL 绝不能占用 UU 的功能号（0x1001–0x1005 已被 UU 使用，对应 0x30C004/8/C/10/14）；诊断用 0x30C3C0（function 0x10F0）。
- 诊断日志：`IOCTL 0x30C3C0` 读内存环形日志；控制路径（IOCTL 线程）另写 `C:\ProgramData\uu-vdd-io.log`（写穿，硬复位后仍可追溯插拔/更新序列）。
- 使用 EDID 身份（`MonitorEDID=0/1`）时监视器实例为 `DELD0E6`/对应型号；仅当 UU 传入 `MonitorEDID>=2` 时才创建 `Default_Monitor`。适配器名仍是 `GameViewer Virtual Display Adapter`。
- 诊断日志在驱动内存环形缓冲中（重启驱动后清空），通过 `IOCTL 0x30C3C0` 读取；IOCTL 控制路径同时写 `C:\ProgramData\uu-vdd-io.log`，用于硬复位后排查。
- 每次安装/`devcon update` 可能重置 UMDF 硬链接 ACL；安装和兜底脚本已带 `takeown` 重试与哈希复核。
- 在锁屏/安全桌面下 `SetDisplayConfig` 会被系统拒绝（错误 5），这不是驱动故障。
- 不要清除 Secure Boot 密钥或 TPM；不要把 BitLocker 恢复密钥发给任何人。

## 九、回滚

```powershell
powershell -ExecutionPolicy Bypass -File C:\dev\vd\uu-idd-arm64\scripts\rollback-root.ps1
```

删除启动任务和 ROOT 设备、还原 spacedesk 原始 UMDF DLL、删除 `C:\Program Files\UU-VDD`、还原 UU 原版文件（`backup\*.orig`）。保留 UU 补丁用 `-KeepUU`。

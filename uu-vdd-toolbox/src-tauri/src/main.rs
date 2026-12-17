#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

use serde::{Deserialize, Serialize};
use std::fs;
use std::io::Read;
use std::os::raw::c_void;
use std::os::windows::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::ptr::null_mut;
use std::sync::{Mutex, OnceLock};
use std::time::{Duration, Instant};
use tauri::{AppHandle, Manager, Theme};

const NO_WINDOW: u32 = 0x08000000;
const FALLBACK_PROJECT: &str = r"C:\dev\vd\uu-idd-arm64";
const EXPECTED_DRIVER_HASH: &str =
    "412FDC66EE39B94FE6F610688E9BFD1113BD58761204B0A8D03E6CD97395C945";
const SHORTCUT_NAME: &str = "UU 虚拟屏工具箱.lnk";
const PS_UTF8: &str =
    "[Console]::OutputEncoding=[System.Text.Encoding]::UTF8; $OutputEncoding=[System.Text.Encoding]::UTF8; ";

const THEME_IDS: [&str; 3] = ["system", "light", "dark"];
const ICON_RGBA: &[u8] = include_bytes!("../../frontend/icons/aurora-256.rgba");
const ICON_ICO: &[u8] = include_bytes!("../../frontend/icons/aurora.ico");

#[link(name = "shell32")]
extern "system" {
    fn IsUserAnAdmin() -> i32;
}

fn is_admin() -> bool {
    unsafe { IsUserAnAdmin() != 0 }
}

fn project_root() -> PathBuf {
    if let Ok(v) = std::env::var("UU_VDD_PROJECT") {
        let p = PathBuf::from(v);
        if p.join("scripts").is_dir() {
            return p;
        }
    }
    if let Ok(exe) = std::env::current_exe() {
        for anc in exe.ancestors().skip(1).take(8) {
            for cand in [anc.join("uu-idd-arm64"), anc.join("..").join("uu-idd-arm64")] {
                if cand.join("scripts").is_dir() {
                    return cand;
                }
            }
        }
    }
    PathBuf::from(FALLBACK_PROJECT)
}

fn scripts_dir() -> PathBuf {
    project_root().join("scripts")
}

fn python_exe() -> String {
    if let Ok(p) = std::env::var("UU_VDD_PYTHON") {
        if Path::new(&p).is_file() {
            return p;
        }
    }
    if let Ok(local_app_data) = std::env::var("LOCALAPPDATA") {
        let py_root = PathBuf::from(local_app_data).join("Programs").join("Python");
        if let Ok(entries) = fs::read_dir(&py_root) {
            let mut candidates: Vec<(bool, String, PathBuf)> = entries
                .flatten()
                .filter_map(|e| {
                    let name = e.file_name().to_string_lossy().to_string();
                    let exe = e.path().join("python.exe");
                    if exe.is_file() {
                        let is_arm64 = name.to_ascii_lowercase().contains("arm64");
                        Some((is_arm64, name, exe))
                    } else {
                        None
                    }
                })
                .collect();
            candidates.sort_by(|a, b| b.0.cmp(&a.0).then_with(|| b.1.cmp(&a.1)));
            if let Some((_, _, exe)) = candidates.into_iter().next() {
                return exe.to_string_lossy().to_string();
            }
        }
    }
    "python.exe".to_string()
}

fn ps_quote(s: &str) -> String {
    format!("'{}'", s.replace('\'', "''"))
}

fn run_cmd(mut cmd: Command, timeout: Duration) -> Result<String, String> {
    cmd.creation_flags(NO_WINDOW);
    cmd.stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());
    let mut child = cmd.spawn().map_err(|e| format!("启动进程失败: {}", e))?;
    let mut stdout = child.stdout.take();
    let mut stderr = child.stderr.take();
    let out_thread = std::thread::spawn(move || {
        let mut buf = Vec::new();
        if let Some(mut s) = stdout.take() {
            let _ = s.read_to_end(&mut buf);
        }
        buf
    });
    let err_thread = std::thread::spawn(move || {
        let mut buf = Vec::new();
        if let Some(mut s) = stderr.take() {
            let _ = s.read_to_end(&mut buf);
        }
        buf
    });
    let start = Instant::now();
    let status = loop {
        match child.try_wait() {
            Ok(Some(st)) => break Some(st),
            Ok(None) => {
                if start.elapsed() > timeout {
                    let _ = child.kill();
                    let _ = child.wait();
                    break None;
                }
                std::thread::sleep(Duration::from_millis(100));
            }
            Err(e) => return Err(format!("等待进程失败: {}", e)),
        }
    };
    let out = out_thread.join().unwrap_or_default();
    let err = err_thread.join().unwrap_or_default();
    let mut text = String::from_utf8_lossy(&out).to_string();
    let e = String::from_utf8_lossy(&err).to_string();
    if !e.trim().is_empty() {
        if !text.is_empty() {
            text.push('\n');
        }
        text.push_str(&e);
    }
    let text = text.trim().to_string();
    match status {
        Some(st) => {
            if st.success() {
                Ok(text)
            } else {
                let code = st
                    .code()
                    .map(|c| c.to_string())
                    .unwrap_or_else(|| "?".to_string());
                if text.is_empty() {
                    Err(format!("进程退出码 {}", code))
                } else {
                    Err(format!("{}\n(退出码 {})", text, code))
                }
            }
        }
        None => Err(format!(
            "操作超时（{} 秒）已终止。{}",
            timeout.as_secs(),
            if text.is_empty() {
                String::new()
            } else {
                format!("\n{}", text)
            }
        )),
    }
}

fn ps_inline(script: &str, timeout_secs: u64) -> Result<String, String> {
    let wrapped = format!("{}{}", PS_UTF8, script);
    let mut c = Command::new("powershell.exe");
    c.args([
        "-NoProfile",
        "-NonInteractive",
        "-ExecutionPolicy",
        "Bypass",
        "-Command",
        &wrapped,
    ]);
    run_cmd(c, Duration::from_secs(timeout_secs))
}

fn ps_file(path: &Path, args: &[&str], timeout_secs: u64) -> Result<String, String> {
    let arg_text = args
        .iter()
        .map(|a| ps_quote(a))
        .collect::<Vec<_>>()
        .join(" ");
    let script = format!("& {} {}", ps_quote(&path.to_string_lossy()), arg_text);
    ps_inline(script.trim(), timeout_secs)
}

fn run_py(script: &Path) -> Result<String, String> {
    let mut c = Command::new(python_exe());
    c.args(["-I", &script.to_string_lossy()]);
    run_cmd(c, Duration::from_secs(60))
}

fn idd(args: &[&str]) -> Result<String, String> {
    let mut c = Command::new(project_root().join("build").join("idd_test.exe"));
    c.args(args);
    run_cmd(c, Duration::from_secs(30))
}

fn open_with_shell(path: &str) -> Result<String, String> {
    ps_inline(
        &format!("Start-Process -FilePath {}; 'OPENED'", ps_quote(path)),
        30,
    )
}

fn pick(text: &str, key: &str) -> String {
    let prefix = format!("{}=", key);
    for line in text.lines() {
        let line = line.trim();
        if let Some(v) = line.strip_prefix(&prefix) {
            return v.trim().to_string();
        }
    }
    String::new()
}

// ---------------------------------------------------------------------------
// Status
// ---------------------------------------------------------------------------

#[derive(Debug, Serialize, Clone)]
struct Status {
    device: String,
    driver: String,
    service: String,
    task: String,
    server: String,
    client: String,
    admin: bool,
    uu_path: String,
    uu_path_found: bool,
    server_state: String,
    client_state: String,
    server_expected: String,
    client_expected: String,
    driver_expected: String,
    driver_ok: bool,
    artifacts_ok: bool,
    project_root: String,
}

fn get_status_inner() -> Result<Status, String> {
    let script = r#"
$ErrorActionPreference='SilentlyContinue'
function Sha($p){ if(Test-Path -LiteralPath $p -PathType Leaf){(Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToUpperInvariant()} else {'MISSING'} }
$d=Get-PnpDevice -InstanceId 'ROOT\DEVGEN\GAMEVIEWERIDDDRIVER'
Write-Output ('DEVICE=' + $(if($d){$d.Status}else{'MISSING'}))
Write-Output ('DRIVER=' + (Sha 'C:\Windows\System32\drivers\UMDF\spacedeskDisplayUmode1_4.dll'))
$s=Get-Service GameViewerService -ErrorAction SilentlyContinue
Write-Output ('SERVICE=' + $(if($s){[string]$s.Status}else{'MISSING'}))
$t=Get-ScheduledTask -TaskName 'UU-ARM64-VDD-Boot' -ErrorAction SilentlyContinue
Write-Output ('TASK=' + $(if($t){[string]$t.State}else{'MISSING'}))
$admin=([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
Write-Output ('ADMIN=' + $admin)
"#;
    let text = ps_inline(script, 30)?;
    let uu = ps_file(&scripts_dir().join("patch-uu.ps1"), &["-CheckOnly"], 60).unwrap_or_default();
    let driver = pick(&text, "DRIVER");
    let driver_ok = driver.eq_ignore_ascii_case(EXPECTED_DRIVER_HASH);
    let uu_path = pick(&uu, "UU_PATH");
    let uu_path_found = pick(&uu, "UU_PATH_FOUND") == "YES" && !uu_path.is_empty() && uu_path != "MISSING";
    let mut server_state = pick(&uu, "SERVER_STATE");
    let mut client_state = pick(&uu, "CLIENT_STATE");
    if server_state.is_empty() {
        server_state = "UNKNOWN".into();
    }
    if client_state.is_empty() {
        client_state = "UNKNOWN".into();
    }
    Ok(Status {
        device: {
            let v = pick(&text, "DEVICE");
            if v.is_empty() { "MISSING".into() } else { v }
        },
        driver,
        service: {
            let v = pick(&text, "SERVICE");
            if v.is_empty() { "MISSING".into() } else { v }
        },
        task: {
            let v = pick(&text, "TASK");
            if v.is_empty() { "MISSING".into() } else { v }
        },
        server: pick(&uu, "SERVER_CURRENT"),
        client: pick(&uu, "CLIENT_CURRENT"),
        admin: pick(&text, "ADMIN").eq_ignore_ascii_case("true"),
        uu_path,
        uu_path_found,
        server_state,
        client_state,
        server_expected: pick(&uu, "SERVER_EXPECTED"),
        client_expected: pick(&uu, "CLIENT_EXPECTED"),
        driver_expected: EXPECTED_DRIVER_HASH.to_string(),
        driver_ok,
        artifacts_ok: pick(&uu, "ARTIFACTS_OK") == "YES",
        project_root: project_root().to_string_lossy().to_string(),
    })
}

#[tauri::command]
async fn get_status() -> Result<Status, String> {
    tauri::async_runtime::spawn_blocking(get_status_inner)
        .await
        .map_err(|e| format!("后台任务失败: {}", e))?
}

// ---------------------------------------------------------------------------
// Module / provider registry (compile-time)
// ---------------------------------------------------------------------------

struct ActionDef {
    id: &'static str,
    label: &'static str,
    description: &'static str,
    danger: bool,
    requires_admin: bool,
}

struct ModuleRuntime {
    detected: bool,
    path: String,
    state: &'static str,
    status: String,
    detail: String,
}

struct ModuleDef {
    kind: &'static str,
    id: &'static str,
    name: &'static str,
    summary: &'static str,
    accent: &'static str,
    actions: &'static [ActionDef],
    inspect: fn(&Status) -> ModuleRuntime,
    run: fn(&str) -> Result<String, String>,
}

#[derive(Debug, Serialize, Clone)]
struct ActionInfo {
    id: String,
    label: String,
    description: String,
    danger: bool,
    requires_admin: bool,
}

#[derive(Debug, Serialize, Clone)]
struct ModuleInfo {
    kind: String,
    id: String,
    name: String,
    summary: String,
    accent: String,
    detected: bool,
    detected_path: String,
    status: String,
    state: String,
    detail: String,
    actions: Vec<ActionInfo>,
}

#[derive(Debug, Serialize, Clone)]
struct ModulesResponse {
    drivers: Vec<ModuleInfo>,
    apps: Vec<ModuleInfo>,
    status: Status,
    project_root: String,
}

const VDD_ACTIONS: &[ActionDef] = &[
    ActionDef {
        id: "inspect",
        label: "验证当前状态",
        description: "检查 ROOT 设备、UMDF DLL、兜底任务与 Secure Boot",
        danger: false,
        requires_admin: false,
    },
    ActionDef {
        id: "repair",
        label: "检查并修复驱动",
        description: "重建 ROOT 设备、替换 UMDF DLL、注册开机兜底任务",
        danger: false,
        requires_admin: true,
    },
    ActionDef {
        id: "rollback",
        label: "回滚到原版",
        description: "移除虚拟显示设备与启动任务，还原签名 DLL 和 UU 原版文件",
        danger: true,
        requires_admin: true,
    },
];

const UU_ACTIONS: &[ActionDef] = &[
    ActionDef {
        id: "inspect",
        label: "检查安装与补丁状态",
        description: "自动发现 UU 安装目录，校验服务端/客户端哈希",
        danger: false,
        requires_admin: false,
    },
    ActionDef {
        id: "repair",
        label: "检查并应用补丁",
        description: "仅在版本与固定哈希匹配时应用服务端防卸载与客户端架构检查补丁",
        danger: false,
        requires_admin: true,
    },
    ActionDef {
        id: "restart",
        label: "重启 UU 服务",
        description: "重启 GameViewerService 服务",
        danger: false,
        requires_admin: true,
    },
    ActionDef {
        id: "rollback",
        label: "还原 UU 原版文件",
        description: "停止 UU，使用校验过的原版备份恢复服务端和客户端（不影响虚拟屏驱动）",
        danger: true,
        requires_admin: true,
    },
];

const DRIVER_MODULES: &[ModuleDef] = &[ModuleDef {
    kind: "driver",
    id: "arm64-vdd",
    name: "ARM64 虚拟显示驱动",
    summary: "WHQL 宿主 + 自研 UMDF 驱动：ROOT 持久设备、EDID 身份、模式去抖、幂等插拔",
    accent: "#4f8cff",
    actions: VDD_ACTIONS,
    inspect: inspect_vdd,
    run: run_vdd_action,
}];

const APP_PROVIDERS: &[ModuleDef] = &[ModuleDef {
    kind: "app",
    id: "uu-remote",
    name: "UU 远程",
    summary: "自动发现安装路径，校验并修补服务端防卸载与客户端 ARM64 架构检查",
    accent: "#8b5cf6",
    actions: UU_ACTIONS,
    inspect: inspect_uu,
    run: run_uu_action,
}];

fn short_hash(h: &str) -> String {
    if h.is_empty() || h == "MISSING" {
        return "缺失".into();
    }
    let n = h.len().min(12);
    format!("{}…", &h[..n])
}

fn state_label(st: &str) -> &'static str {
    match st {
        "PATCHED" => "已打补丁",
        "NOT_PATCHED" => "未打补丁",
        "UNKNOWN_VERSION" => "版本不匹配",
        "MISSING" => "文件缺失",
        _ => "未知",
    }
}

fn inspect_vdd(s: &Status) -> ModuleRuntime {
    let detected = !s.device.is_empty() && s.device != "MISSING";
    let ok = s.device == "OK" && s.driver_ok && s.task == "Ready";
    let state = if ok {
        "ok"
    } else if detected {
        "warn"
    } else {
        "err"
    };
    let driver_text = if s.driver_ok {
        "哈希匹配".to_string()
    } else if s.driver.is_empty() || s.driver == "MISSING" {
        "二进制缺失".to_string()
    } else {
        format!("{} 不匹配", short_hash(&s.driver))
    };
    let status_text = format!("设备 {} · 驱动 {}", s.device, driver_text);
    let detail = format!(
        "UMDF: {}\n兜底任务: {} · UU 服务: {}",
        s.driver, s.task, s.service
    );
    ModuleRuntime {
        detected,
        path: r"C:\Windows\System32\drivers\UMDF\spacedeskDisplayUmode1_4.dll".into(),
        state,
        status: status_text,
        detail,
    }
}

fn inspect_uu(s: &Status) -> ModuleRuntime {
    let detected = s.uu_path_found && !s.uu_path.is_empty();
    let ok = detected
        && s.server_state == "PATCHED"
        && s.client_state == "PATCHED"
        && s.artifacts_ok;
    let state = if ok {
        "ok"
    } else if detected {
        "warn"
    } else {
        "err"
    };
    let status_text = if detected {
        format!(
            "服务端 {} · 客户端 {}",
            state_label(&s.server_state),
            state_label(&s.client_state)
        )
    } else {
        "未检测到安装目录".to_string()
    };
    let detail = if detected {
        format!(
            "安装路径: {}\n补丁产物校验: {} · 服务端 {} · 客户端 {}",
            s.uu_path,
            if s.artifacts_ok { "通过" } else { "失败" },
            short_hash(&s.server),
            short_hash(&s.client)
        )
    } else {
        "未找到 GameViewerServer.exe / GameViewer.exe；可设置环境变量 UU_VDD_UU_PATH 指向 UU 的 bin 目录后重试".into()
    };
    ModuleRuntime {
        detected,
        path: s.uu_path.clone(),
        state,
        status: status_text,
        detail,
    }
}

fn module_info(def: &ModuleDef, status: &Status) -> ModuleInfo {
    let rt = (def.inspect)(status);
    ModuleInfo {
        kind: def.kind.into(),
        id: def.id.into(),
        name: def.name.into(),
        summary: def.summary.into(),
        accent: def.accent.into(),
        detected: rt.detected,
        detected_path: rt.path,
        status: rt.status,
        state: rt.state.into(),
        detail: rt.detail,
        actions: def
            .actions
            .iter()
            .map(|a| ActionInfo {
                id: a.id.into(),
                label: a.label.into(),
                description: a.description.into(),
                danger: a.danger,
                requires_admin: a.requires_admin,
            })
            .collect(),
    }
}

#[tauri::command]
async fn get_modules() -> Result<ModulesResponse, String> {
    tauri::async_runtime::spawn_blocking(|| {
        let status = get_status_inner()?;
        let root = status.project_root.clone();
        Ok(ModulesResponse {
            drivers: DRIVER_MODULES.iter().map(|d| module_info(d, &status)).collect(),
            apps: APP_PROVIDERS.iter().map(|d| module_info(d, &status)).collect(),
            status,
            project_root: root,
        })
    })
    .await
    .map_err(|e| format!("后台任务失败: {}", e))?
}

fn run_vdd_action(action: &str) -> Result<String, String> {
    let scripts = scripts_dir();
    match action {
        "inspect" => ps_file(&scripts.join("verify-root.ps1"), &[], 60),
        "repair" => ps_file(&scripts.join("install-root-vdd.ps1"), &[], 300),
        "rollback" => ps_file(&scripts.join("rollback-root.ps1"), &[], 180),
        other => Err(format!("驱动模块不支持操作: {}", other)),
    }
}

fn run_uu_action(action: &str) -> Result<String, String> {
    let scripts = scripts_dir();
    match action {
        "inspect" => ps_file(&scripts.join("patch-uu.ps1"), &["-CheckOnly"], 60),
        "repair" => ps_file(&scripts.join("patch-uu.ps1"), &[], 120),
        "restart" => ps_inline(
            "$s=Get-Service GameViewerService -ErrorAction SilentlyContinue; \
             if(!$s){ Write-Output 'UU_SERVICE_MISSING' } else { \
             Stop-Service GameViewerService -Force -ErrorAction SilentlyContinue; \
             Start-Sleep -Seconds 2; \
             Start-Service GameViewerService -ErrorAction Stop; \
             Write-Output ('UU_SERVICE_RESTARTED=' + [string](Get-Service GameViewerService).Status) }",
            60,
        ),
        "rollback" => ps_file(&scripts.join("rollback-uu.ps1"), &[], 120),
        other => Err(format!("UU 模块不支持操作: {}", other)),
    }
}

#[tauri::command]
async fn run_module_action(module_id: String, action_id: String) -> Result<String, String> {
    tauri::async_runtime::spawn_blocking(move || {
        let def = DRIVER_MODULES
            .iter()
            .chain(APP_PROVIDERS.iter())
            .find(|m| m.id == module_id)
            .ok_or_else(|| format!("未知模块: {}", module_id))?;
        let act = def
            .actions
            .iter()
            .find(|a| a.id == action_id)
            .ok_or_else(|| format!("模块 {} 不支持操作: {}", module_id, action_id))?;
        if act.requires_admin && !is_admin() {
            return Err("该操作需要管理员权限，请点击右上角「以管理员身份重启」后重试".into());
        }
        (def.run)(action_id.as_str())
    })
    .await
    .map_err(|e| format!("后台任务失败: {}", e))?
}

// ---------------------------------------------------------------------------
// Diagnostics
// ---------------------------------------------------------------------------

#[tauri::command]
async fn run_tool(tool: String) -> Result<String, String> {
    tauri::async_runtime::spawn_blocking(move || match tool.as_str() {
        "ring_log" => run_py(&project_root().join("analysis").join("read-log.py")),
        "io_log" => ps_inline(
            "$p='C:\\ProgramData\\uu-vdd-io.log'; if(Test-Path -LiteralPath $p){ Get-Content -LiteralPath $p -Tail 60 } else { Write-Output ('日志文件尚不存在: ' + $p) }",
            30,
        ),
        "open_io_log" => {
            let p = r"C:\ProgramData\uu-vdd-io.log";
            if !Path::new(p).is_file() {
                return Err(format!("日志文件尚不存在: {}", p));
            }
            open_with_shell(p)
        }
        "open_verify" => {
            let p = project_root().join("verification").join("VERIFICATION.txt");
            if !p.is_file() {
                return Err(format!("验证文档不存在: {}", p.to_string_lossy()));
            }
            open_with_shell(&p.to_string_lossy())
        }
        "idd_status" => idd(&["status"]),
        "idd_plug" => idd(&["plug", "0", "0"]),
        "idd_modes" => idd(&[
            "modes", "0", "1080", "2400", "60", "1440", "3200", "60", "1920", "1080", "60",
        ]),
        "idd_out" => idd(&["out", "0"]),
        other => Err(format!("未知诊断工具: {}", other)),
    })
    .await
    .map_err(|e| format!("后台任务失败: {}", e))?
}

#[tauri::command]
async fn elevate(app: AppHandle) -> Result<String, String> {
    if is_admin() {
        return Ok("ALREADY_ADMIN".into());
    }
    let exe = std::env::current_exe().map_err(|e| e.to_string())?;
    let exe_str = exe.to_string_lossy().to_string();
    let out = tauri::async_runtime::spawn_blocking(move || {
        ps_inline(
            &format!(
                "Start-Process -FilePath {} -ArgumentList '--elevated' -Verb RunAs; 'ELEVATE_REQUESTED'",
                ps_quote(&exe_str)
            ),
            60,
        )
    })
    .await
    .map_err(|e| format!("后台任务失败: {}", e))??;

    // UAC was approved and the elevated child is starting with `--elevated`.
    // Release the single-instance mutex immediately so the elevated child can
    // acquire it without waking this non-admin window, then exit cleanly.
    release_single_instance();
    let app_clone = app.clone();
    std::thread::spawn(move || {
        std::thread::sleep(Duration::from_millis(150));
        app_clone.exit(0);
    });
    Ok(out)
}

// ---------------------------------------------------------------------------
// Settings, appearance, desktop shortcut
// ---------------------------------------------------------------------------

fn default_window_width() -> f64 {
    1040.0
}
fn default_window_height() -> f64 {
    700.0
}
fn clamp_window_size(width: f64, height: f64) -> (f64, f64) {
    let w = if width.is_finite() {
        width.clamp(900.0, 3840.0)
    } else {
        default_window_width()
    };
    let h = if height.is_finite() {
        height.clamp(600.0, 2400.0)
    } else {
        default_window_height()
    };
    (w.round(), h.round())
}

#[derive(Debug, Clone, Serialize, Deserialize)]
struct Settings {
    theme: String,
    shortcut_admin: bool,
    #[serde(default = "default_window_width")]
    window_width: f64,
    #[serde(default = "default_window_height")]
    window_height: f64,
    #[serde(default)]
    window_maximized: bool,
}

impl Default for Settings {
    fn default() -> Self {
        Self {
            theme: "system".into(),
            shortcut_admin: true,
            window_width: default_window_width(),
            window_height: default_window_height(),
            window_maximized: false,
        }
    }
}

fn settings_dir(app: &AppHandle) -> Result<PathBuf, String> {
    app.path().app_config_dir().map_err(|e| e.to_string())
}

fn settings_file(app: &AppHandle) -> Result<PathBuf, String> {
    Ok(settings_dir(app)?.join("settings.json"))
}

fn sanitize_settings(s: Settings) -> Settings {
    let (w, h) = clamp_window_size(s.window_width, s.window_height);
    Settings {
        theme: if THEME_IDS.contains(&s.theme.as_str()) {
            s.theme
        } else {
            "system".into()
        },
        shortcut_admin: s.shortcut_admin,
        window_width: w,
        window_height: h,
        window_maximized: s.window_maximized,
    }
}

fn validate_settings(s: Settings) -> Result<Settings, String> {
    if !THEME_IDS.contains(&s.theme.as_str()) {
        return Err(format!("无效主题: {}", s.theme));
    }
    Ok(s)
}

fn load_settings(app: &AppHandle) -> Settings {
    let path = match settings_file(app) {
        Ok(p) => p,
        Err(_) => return Settings::default(),
    };
    let text = match fs::read_to_string(&path) {
        Ok(t) => t,
        Err(_) => return Settings::default(),
    };
    serde_json::from_str::<Settings>(&text)
        .map(sanitize_settings)
        .unwrap_or_default()
}

fn save_settings_file(app: &AppHandle, s: &Settings) -> Result<(), String> {
    let dir = settings_dir(app)?;
    fs::create_dir_all(&dir).map_err(|e| format!("创建配置目录失败: {}", e))?;
    let path = dir.join("settings.json");
    let tmp = dir.join("settings.json.tmp");
    let json = serde_json::to_string_pretty(s).map_err(|e| e.to_string())?;
    fs::write(&tmp, json.as_bytes()).map_err(|e| format!("写入配置失败: {}", e))?;
    if fs::rename(&tmp, &path).is_err() {
        let _ = fs::remove_file(&tmp);
        fs::write(&path, json.as_bytes()).map_err(|e| format!("写入配置失败: {}", e))?;
    }
    Ok(())
}

fn materialize_icon(app: &AppHandle) -> Result<PathBuf, String> {
    let dir = settings_dir(app)?;
    fs::create_dir_all(&dir).map_err(|e| format!("创建配置目录失败: {}", e))?;
    let dst = dir.join("icon.ico");
    let same = fs::read(&dst)
        .map(|old| old == ICON_ICO)
        .unwrap_or(false);
    if !same {
        fs::write(&dst, ICON_ICO).map_err(|e| format!("写入图标失败: {}", e))?;
    }
    Ok(dst)
}

fn apply_appearance(app: &AppHandle, s: &Settings) {
    let _ = materialize_icon(app);
    if let Some(win) = app.get_webview_window("main") {
        let theme = match s.theme.as_str() {
            "light" => Some(Theme::Light),
            "dark" => Some(Theme::Dark),
            _ => None,
        };
        let _ = win.set_theme(theme);
        let img = tauri::image::Image::new_owned(ICON_RGBA.to_vec(), 256, 256);
        let _ = win.set_icon(img);
    }
}

fn desktop_dir() -> Result<String, String> {
    let out = ps_inline("[Environment]::GetFolderPath('Desktop')", 20)?;
    let line = out
        .lines()
        .map(|l| l.trim())
        .find(|l| !l.is_empty())
        .unwrap_or("")
        .to_string();
    if line.is_empty() {
        Err("无法获取桌面路径".into())
    } else {
        Ok(line)
    }
}

fn write_shortcut(app: &AppHandle, admin: bool) -> Result<ShortcutInfo, String> {
    let desktop = desktop_dir()?;
    let exe = std::env::current_exe().map_err(|e| e.to_string())?;
    let exe_str = exe.to_string_lossy().to_string();
    let ico = materialize_icon(app)?;
    let ico_str = format!("{},0", ico.to_string_lossy());
    let workdir = exe
        .parent()
        .map(|p| p.to_string_lossy().to_string())
        .unwrap_or_default();
    let lnk = Path::new(&desktop).join(SHORTCUT_NAME);
    let lnk_str = lnk.to_string_lossy().to_string();
    // Always target the exe directly. Using a hidden PowerShell wrapper was
    // fragile (Defender can quarantine such links); elevation is expressed with
    // the native ShellLink RunAsUser flag below.
    let script = format!(
        "$ErrorActionPreference='Stop'; \
         $wsh=New-Object -ComObject WScript.Shell; \
         $sc=$wsh.CreateShortcut({lnk}); \
         $sc.TargetPath={target}; \
         $sc.Arguments=''; \
         $sc.WorkingDirectory={workdir}; \
         $sc.IconLocation={icon}; \
         $sc.Description={desc}; \
         $sc.Save(); \
         Write-Output ('SHORTCUT_PATH=' + {lnk})",
        lnk = ps_quote(&lnk_str),
        target = ps_quote(&exe_str),
        workdir = ps_quote(&workdir),
        icon = ps_quote(&ico_str),
        desc = ps_quote("UU 远程 ARM64 虚拟屏工具箱"),
    );
    let out = ps_inline(&script, 30)?;
    if !lnk.is_file() {
        return Err(format!("快捷方式创建后未找到: {}\n{}", lnk_str, out));
    }
    // ShellLinkHeader: magic 0x4C at offset 0, LinkFlags DWORD at offset 20.
    // Setting bit 0x2000 (RunAsUser) is the same as the shortcut's
    // "Run as administrator" checkbox.
    let mut bytes = fs::read(&lnk).map_err(|e| format!("读取快捷方式失败: {}", e))?;
    if bytes.len() >= 24 && bytes[0..4] == [0x4c, 0x00, 0x00, 0x00] {
        let mut flags = u32::from_le_bytes([bytes[20], bytes[21], bytes[22], bytes[23]]);
        if admin {
            flags |= 0x2000;
        } else {
            flags &= !0x2000;
        }
        bytes[20..24].copy_from_slice(&flags.to_le_bytes());
        fs::write(&lnk, &bytes).map_err(|e| format!("写入快捷方式标志失败: {}", e))?;
    } else {
        return Err("快捷方式文件头无效".into());
    }
    let exists = lnk.is_file();
    if !exists {
        return Err(format!("快捷方式创建后未找到: {}", lnk_str));
    }
    Ok(ShortcutInfo {
        name: SHORTCUT_NAME.to_string(),
        path: lnk_str,
        exists,
        admin,
    })
}

#[derive(Debug, Serialize)]
struct ShortcutInfo {
    name: String,
    path: String,
    exists: bool,
    admin: bool,
}

#[tauri::command]
fn get_settings(app: AppHandle) -> Result<Settings, String> {
    Ok(load_settings(&app))
}

#[tauri::command]
async fn save_settings(app: AppHandle, settings: Settings) -> Result<Settings, String> {
    let app_clone = app.clone();
    let s = tauri::async_runtime::spawn_blocking(move || {
        let old = load_settings(&app_clone);
        let mut s = validate_settings(settings)?;
        // Window geometry is owned by the native window saver, not the frontend form.
        s.window_width = old.window_width;
        s.window_height = old.window_height;
        s.window_maximized = old.window_maximized;
        save_settings_file(&app_clone, &s)?;
        if old.shortcut_admin != s.shortcut_admin {
            if let Ok(desktop) = desktop_dir() {
                if Path::new(&desktop).join(SHORTCUT_NAME).is_file() {
                    let _ = write_shortcut(&app_clone, s.shortcut_admin);
                }
            }
        }
        Ok::<Settings, String>(s)
    })
    .await
    .map_err(|e| format!("后台任务失败: {}", e))??;
    apply_appearance(&app, &s);
    Ok(s)
}

#[tauri::command]
async fn create_desktop_shortcut(app: AppHandle, admin: bool) -> Result<ShortcutInfo, String> {
    tauri::async_runtime::spawn_blocking(move || {
        let mut s = load_settings(&app);
        s.shortcut_admin = admin;
        let s = validate_settings(s)?;
        save_settings_file(&app, &s)?;
        write_shortcut(&app, admin)
    })
    .await
    .map_err(|e| format!("后台任务失败: {}", e))?
}

#[tauri::command]
async fn get_shortcut_info(app: AppHandle) -> Result<ShortcutInfo, String> {
    tauri::async_runtime::spawn_blocking(move || {
        let desktop = desktop_dir()?;
        let path = Path::new(&desktop).join(SHORTCUT_NAME);
        let s = load_settings(&app);
        Ok(ShortcutInfo {
            name: SHORTCUT_NAME.to_string(),
            path: path.to_string_lossy().to_string(),
            exists: path.is_file(),
            admin: s.shortcut_admin,
        })
    })
    .await
    .map_err(|e| format!("后台任务失败: {}", e))?
}

#[link(name = "kernel32")]
extern "system" {
    fn CreateMutexW(attrs: *mut c_void, initial_owner: i32, name: *const u16) -> *mut c_void;
    fn CloseHandle(handle: *mut c_void) -> i32;
    fn GetLastError() -> u32;
}
#[link(name = "user32")]
extern "system" {
    fn FindWindowW(class_name: *const u16, window_name: *const u16) -> *mut c_void;
    fn ShowWindow(hwnd: *mut c_void, cmd_show: i32) -> i32;
    fn SetForegroundWindow(hwnd: *mut c_void) -> i32;
    fn IsIconic(hwnd: *mut c_void) -> i32;
}

static INSTANCE_MUTEX: Mutex<usize> = Mutex::new(0);

fn release_single_instance() {
    if let Ok(mut guard) = INSTANCE_MUTEX.lock() {
        let h = *guard;
        *guard = 0;
        if h != 0 {
            unsafe {
                CloseHandle(h as *mut c_void);
            }
        }
    }
}

/// Acquires the single-instance mutex for this process. When launched with
/// `--elevated` from an existing non-admin instance, waits briefly for the old
/// instance to release its handle and exit. Otherwise, wakes the existing
/// window and exits before Tauri creates another webview.
fn acquire_single_instance() {
    let wait_for_handover = std::env::args().any(|a| a == "--elevated");
    let name: Vec<u16> = "Local\\UUVDDToolboxSingleInstance\0".encode_utf16().collect();
    let max_attempts = if wait_for_handover { 100 } else { 1 };

    for attempt in 0..max_attempts {
        let handle = unsafe { CreateMutexW(null_mut(), 0, name.as_ptr()) };
        let err = unsafe { GetLastError() };
        if !handle.is_null() && err != 183 {
            if let Ok(mut guard) = INSTANCE_MUTEX.lock() {
                *guard = handle as usize;
            }
            return;
        }
        // Must close our handle before retrying so we don't keep the named
        // kernel mutex alive while waiting for the previous process to exit.
        if !handle.is_null() {
            unsafe {
                CloseHandle(handle);
            }
        }
        // If failure is neither ERROR_ALREADY_EXISTS (183) nor ERROR_ACCESS_DENIED (5)
        // (e.g. an elevated instance owns the mutex), allow startup rather than blocking.
        if err != 183 && err != 5 {
            return;
        }
        if attempt + 1 < max_attempts {
            std::thread::sleep(Duration::from_millis(50));
        }
    }

    let title: Vec<u16> = "UU 远程 · ARM64 虚拟屏工具箱\0".encode_utf16().collect();
    unsafe {
        let hwnd = FindWindowW(std::ptr::null(), title.as_ptr());
        if !hwnd.is_null() {
            if IsIconic(hwnd) != 0 {
                ShowWindow(hwnd, 9);
            } else {
                ShowWindow(hwnd, 5);
            }
            SetForegroundWindow(hwnd);
        }
    }
    std::process::exit(0);
}

static RESIZE_READY_AT: OnceLock<Instant> = OnceLock::new();
static LAST_RESIZE_SAVE: Mutex<Option<Instant>> = Mutex::new(None);

fn can_save_resize() -> bool {
    let Some(ready) = RESIZE_READY_AT.get() else {
        return false;
    };
    if Instant::now() < *ready {
        return false;
    }
    let Ok(mut last) = LAST_RESIZE_SAVE.lock() else {
        return false;
    };
    if let Some(t) = *last {
        if t.elapsed() < Duration::from_millis(250) {
            return false;
        }
    }
    *last = Some(Instant::now());
    true
}

fn save_window_state(app: &AppHandle, window: &tauri::Window, allow_size: bool) {
    let maximized = window.is_maximized().unwrap_or(false);
    let minimized = window.is_minimized().unwrap_or(false);
    let mut s = load_settings(app);
    if allow_size && !maximized && !minimized {
        let scale = window.scale_factor().unwrap_or(1.0);
        if let Ok(size) = window.inner_size() {
            let logical = size.to_logical::<f64>(scale);
            let (w, h) = clamp_window_size(logical.width, logical.height);
            s.window_width = w;
            s.window_height = h;
        }
    }
    s.window_maximized = maximized;
    let _ = save_settings_file(app, &s);
}

fn main() {
    acquire_single_instance();
    tauri::Builder::default()
        .setup(|app| {
            let handle = app.handle().clone();
            let s = load_settings(&handle);
            if let Some(win) = app.get_webview_window("main") {
                let _ = win.set_size(tauri::LogicalSize::new(s.window_width, s.window_height));
                if s.window_maximized {
                    let _ = win.maximize();
                } else {
                    let _ = win.center();
                }
            }
            apply_appearance(&handle, &s);
            // Ignore resize events fired while the window is first being laid out;
            // otherwise OS clamping during startup overwrites the remembered size.
            let _ = RESIZE_READY_AT.set(Instant::now() + Duration::from_millis(1500));
            Ok(())
        })
        .on_window_event(|window, event| {
            if window.label() != "main" {
                return;
            }
            match event {
                tauri::WindowEvent::Resized(_) => {
                    if can_save_resize() {
                        save_window_state(window.app_handle(), window, true);
                    }
                }
                tauri::WindowEvent::CloseRequested { .. } => {
                    save_window_state(window.app_handle(), window, true);
                }
                _ => {}
            }
        })
        .invoke_handler(tauri::generate_handler![
            get_status,
            get_modules,
            run_module_action,
            run_tool,
            elevate,
            get_settings,
            save_settings,
            create_desktop_shortcut,
            get_shortcut_info
        ])
        .run(tauri::generate_context!())
        .expect("Tauri application error");
}

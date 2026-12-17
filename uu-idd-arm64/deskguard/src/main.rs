#![windows_subsystem = "windows"]
use std::{env, os::windows::process::CommandExt, path::PathBuf, process::Command, sync::Mutex};
use serde_json::Value;
static SERIAL: Mutex<()> = Mutex::new(());
fn operation(action: &str) -> Result<Value,String> {
    let _guard=SERIAL.try_lock().map_err(|_|"已有检测或操作正在进行")?;
    match action {
        "status"|"pause"|"resume"|"stage"|"client"|"server"|"undo_client"|"undo_server"=>{},
        _=>return Err("不支持此操作".into())
    }
    let dir=env::current_exe().map_err(|e| e.to_string())?.parent().unwrap().to_owned();
    let cmd=format!("$action='{}';$profileData='{}';\n{}",action,include_str!("profile.json").trim(),include_str!("tools.ps1"));
    let sys=PathBuf::from(env::var_os("SystemRoot").ok_or("Windows 目录不可用")?).join("System32");
    let ps=sys.join(r"WindowsPowerShell\v1.0\powershell.exe");
    let res=Command::new(ps).current_dir(&sys)
        .creation_flags(0x08000000).env("DESKGUARD_HOME",dir)
        .args(["-NoProfile","-NonInteractive","-NoLogo","-Command",&cmd])
        .output().map_err(|e|e.to_string())?;
    if !res.status.success() {
        return Err(String::from_utf8_lossy(&res.stderr).trim().chars().take(360).collect());
    }
    serde_json::from_slice(&res.stdout).map_err(|e|format!("读取系统信息失败：{e}"))
}
#[tauri::command]
async fn run(action:String)->Result<Value,String>{
    tauri::async_runtime::spawn_blocking(move || operation(&action)).await.map_err(|e|e.to_string())?
}
fn main(){
    if env::args().nth(1).as_deref()==Some("--diagnose") {
        match operation("status"){
            Ok(v)=>println!("{}",v),
            Err(err)=>{eprintln!("{}",err);std::process::exit(1)}
        }
        return
    }
    tauri::Builder::default().invoke_handler(tauri::generate_handler![run])
        .run(tauri::generate_context!()).expect("DeskGuard 启动失败");
}

fn main() {
    println!("cargo:rerun-if-changed=../../frontend/icons");
    tauri_build::build()
}

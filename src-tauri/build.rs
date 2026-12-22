fn main() {
    println!("cargo:rerun-if-changed=../build/web");
    tauri_build::build()
}

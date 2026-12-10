// The Crystal binary links this cdylib through an `-Wl,-rpath` pointing at the
// cargo target directory. Without an explicit install name, macOS records the
// build-script staging path instead, which changes hash on every dependency
// edit and leaves previously built binaries unable to find the library.
fn main() {
    println!("cargo:rerun-if-changed=build.rs");
    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("macos") {
        println!("cargo:rustc-cdylib-link-arg=-Wl,-install_name,@rpath/libdisto_ble.dylib");
    }
}

fn main() {
    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("macos") {
        // Godot signs both slices when it exports the app bundle.
        println!("cargo:rustc-cdylib-link-arg=-Wl,-headerpad,1000");
        println!("cargo:rustc-cdylib-link-arg=-Wl,-install_name,@rpath/libmarathon_assist.dylib");
    }
}

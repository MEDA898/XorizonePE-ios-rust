//! A mobile process never launches a native compiler child.
pub fn compile_child(args:impl IntoIterator<Item=std::ffi::OsString>)->Option<i32>{
 if args.into_iter().next()?.as_os_str()=="--compile-wasm-module" {
  eprintln!("native Wasm compiler is unavailable in the mobile interpreter");
  Some(1)
 } else {None}
}

include!("config.rs");
#[cfg(not(feature = "compiler"))]
fn run() -> anyhow::Result<i32> {
    let engine = wasmtime::Engine::new(&config()?)?;
    // This immutable input is produced by precompile in the same CI job, not from disk or user input.
    let bytes = include_bytes!(env!("HORIZON_PULLEY_COMPONENT"));
    let component = unsafe { wasmtime::component::Component::deserialize(&engine, bytes)? };
    let mut store = wasmtime::Store::new(&engine, ());
    store.set_fuel(100_000)?;
    let linker = wasmtime::component::Linker::new(&engine);
    let instance = linker.instantiate(&mut store, &component)?;
    let value = instance.get_typed_func::<(), (i32,)>(&mut store, "value")?;
    let (result,) = value.call(&mut store, ())?;
    value.post_return(&mut store)?;
    Ok(result)
}
#[cfg(not(feature = "compiler"))]
#[no_mangle]
pub extern "C" fn horizon_pulley_probe() -> i32 {
    run().unwrap_or_else(|e| { eprintln!("{e:#}"); -1 })
}

fn config() -> anyhow::Result<wasmtime::Config> {
    let mut c = wasmtime::Config::new();
    c.target("pulley64")?
        .wasm_component_model(true)
        .consume_fuel(true)
        .signals_based_traps(false)
        .memory_guard_size(0)
        .memory_reservation(0)
        .memory_reservation_for_growth(0);
    Ok(c)
}

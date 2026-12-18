include!("config.rs");
fn main() -> anyhow::Result<()> {
    let target = std::env::args_os().nth(1).ok_or_else(|| anyhow::anyhow!("missing output path"))?;
    let engine = wasmtime::Engine::new(&config()?)?;
    let component = r#"(component
        (core module $m
            (func (export "value") (result i32) i32.const 42))
        (core instance $i (instantiate $m))
        (func (export "value") (result s32)
            (canon lift (core func $i "value"))))"#;
    std::fs::write(target, engine.precompile_component(component.as_bytes())?)?;
    if let Some(path)=std::env::args_os().nth(2) {
        let output=std::env::args_os().nth(3).ok_or_else(|| anyhow::anyhow!("missing original output"))?;
        let source=std::fs::read(path)?;
        std::fs::write(output, engine.precompile_component(&source)?)?;
        println!("Original Orbital Laser component precompiled to Pulley");
    }
    Ok(())
}

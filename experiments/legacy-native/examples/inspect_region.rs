//! Read a single column's surface from a user's copy. Never write the region.
use hpe_legacy_lab::anvil::read_chunk;
use std::{env, error::Error, fs::File};

fn main() -> Result<(), Box<dyn Error>> {
    let args: Vec<_> = env::args().skip(1).collect();
    if args.len() != 3 {
        return Err("usage: inspect_region <region-file> <block-x> <block-z>".into());
    }
    let x: i32 = args[1].parse()?;
    let z: i32 = args[2].parse()?;
    let mut region = File::open(&args[0])?;
    let chunk = read_chunk(&mut region, x.div_euclid(16), z.div_euclid(16))?;
    for y in (0..256).rev() {
        if let Some((id, data)) =
            chunk.block(x.rem_euclid(16) as usize, y, z.rem_euclid(16) as usize)
        {
            if id != 0 {
                println!("x={x} y={y} z={z} id={id} metadata={data}");
                return Ok(());
            }
        }
    }
    println!("empty column");
    Ok(())
}

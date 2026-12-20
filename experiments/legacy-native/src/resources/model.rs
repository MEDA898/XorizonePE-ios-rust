use super::{
    source::{resource, Source},
    MaterialSpec, Result, TILE, TILE_BYTES,
};
use serde_json::Value;
use std::{
    collections::{HashMap, HashSet},
    io::Cursor,
    sync::Arc,
};

const FACES: [&str; 6] = ["east", "west", "up", "down", "south", "north"];

fn material(id: u8) -> (&'static str, &'static [&'static str]) {
    match id {
        1 => ("stone", &["variant=stone"]),
        2 => ("grass", &["snowy=false"]),
        3 => ("dirt", &["variant=dirt", "snowy=false"]),
        4 => ("cobblestone", &[]),
        5 => ("planks", &["variant=oak"]),
        12 => ("sand", &["variant=sand"]),
        17 => ("log", &["variant=oak", "axis=y"]),
        18 => (
            "leaves",
            &["variant=oak", "decayable=true", "check_decay=false"],
        ),
        _ => unreachable!(),
    }
}

pub(super) fn default_spec(id: u8) -> MaterialSpec<'static> {
    let (blockstate, properties) = material(id);
    // Some packs use separate files for these wood species.
    let fallback_blockstate = match id {
        5 => Some("oak_planks"),
        17 => Some("oak_log"),
        18 => Some("oak_leaves"),
        _ => None,
    };
    MaterialSpec { slot_id: id, blockstate, properties, fallback_blockstate, foliage_tint: id == 18 }
}

fn variant<'a>(json: &'a Value, props: &[&str]) -> Option<&'a str> {
    let variants = json.get("variants")?.as_object()?;
    let candidate = variants
        .iter()
        .filter(|(state, _)| {
            state.is_empty() || *state == "normal" || state.split(',').all(|s| props.contains(&s))
        })
        .max_by_key(|(state, _)| {
            if state.is_empty() || *state == "normal" {
                0
            } else {
                state.split(',').count()
            }
        })?
        .1;
    let choices = candidate
        .as_array()
        .map(|a| a.as_slice())
        .unwrap_or_else(|| std::slice::from_ref(candidate));
    let choice = choices.iter().find(|v| {
        ["x", "y"]
            .iter()
            .all(|k| v.get(k).is_none_or(|r| r.as_i64() == Some(0)))
    })?;
    resource(choice.get("model")?.as_str()?)
}

fn image(data: &[u8]) -> Option<Vec<u8>> {
    use png::{ColorType, Decoder, Limits, Transformations};
    let mut decoder = Decoder::new(Cursor::new(data));
    decoder.set_limits(Limits {
        bytes: 8 * 1024 * 1024,
    });
    decoder.set_transformations(Transformations::EXPAND | Transformations::STRIP_16);
    let mut reader = decoder.read_info().ok()?;
    let (w, h) = (reader.info().width as usize, reader.info().height as usize);
    if !(1..=512).contains(&w)
        || h < w
        || h % w != 0
        || h > 4096
        || reader.info().animation_control.is_some()
    {
        return None;
    }
    let bytes = reader.output_buffer_size()?;
    if bytes > 8 * 1024 * 1024 {
        return None;
    }
    let mut raw = vec![0; bytes];
    let frame = reader.next_frame(&mut raw).ok()?;
    let mut pixels = Vec::with_capacity(w * w * 4);
    for px in raw[..frame.buffer_size()]
        .chunks_exact(frame.color_type.samples())
        .take(w * w)
    {
        match frame.color_type {
            ColorType::Rgb => pixels.extend([px[0], px[1], px[2], 255]),
            ColorType::Rgba => pixels.extend(px),
            ColorType::Grayscale => pixels.extend([px[0], px[0], px[0], 255]),
            ColorType::GrayscaleAlpha => pixels.extend([px[0], px[0], px[0], px[1]]),
            _ => return None,
        }
    }
    (pixels.len() == w * w * 4).then_some(pixels)
}

fn texture<'a>(bindings: &'a HashMap<String, String>, mut key: &'a str) -> Option<&'a str> {
    for _ in 0..16 {
        match key.strip_prefix('#') {
            Some(k) => key = bindings.get(k)?.as_str(),
            None => return resource(key),
        }
    }
    None
}

fn coordinates(face: &Value) -> Option<([f64; 4], u64)> {
    let mut uv = [0., 0., 16., 16.];
    if let Some(value) = face.get("uv") {
        let coords = value.as_array()?;
        if coords.len() != 4 {
            return None;
        }
        for (n, item) in coords.iter().enumerate() {
            uv[n] = item.as_f64()?;
            if !(0.0..=16.0).contains(&uv[n]) {
                return None;
            }
        }
    }
    let rotation = match face.get("rotation") {
        Some(v) => v.as_u64()?,
        None => 0,
    };
    matches!(rotation, 0 | 90 | 180 | 270).then_some((uv, rotation))
}

// All six output tiles are oriented with their first row at the top. Straight
// alpha source-over supports coincident base and tinted overlay faces.
fn paint(output: &mut [u8], pixels: &[u8], face: &Value, foliage_tint: bool) -> Option<()> {
    let (uv, rotation) = coordinates(face)?;
    let width = ((pixels.len() / 4) as f64).sqrt() as usize;
    let tint: [u32; 3] = if face
        .get("tintindex")
        .and_then(Value::as_i64)
        .is_some_and(|n| n >= 0)
    {
        if foliage_tint {
            [97, 166, 77]
        } else {
            [141, 194, 88]
        }
    } else {
        [255; 3]
    };
    for (i, dst) in output.chunks_exact_mut(4).enumerate() {
        let u = ((i % TILE) as f64 + 0.5) / TILE as f64;
        let v = ((i / TILE) as f64 + 0.5) / TILE as f64;
        let (u, v) = match rotation {
            90 => (1. - v, u),
            180 => (1. - u, 1. - v),
            270 => (v, 1. - u),
            _ => (u, v),
        };
        let coord = |p: f64, a: f64, b: f64| {
            (((a + p * (b - a)) * width as f64 / 16.) as usize).min(width - 1)
        };
        let off = (coord(u, uv[0], uv[2]) + width * coord(v, uv[1], uv[3])) * 4;
        let a = pixels[off + 3] as u32;
        if a == 0 {
            continue;
        }
        let under = dst[3] as u32 * (255 - a) / 255;
        for ch in 0..3 {
            let color = pixels[off + ch] as u32 * tint[ch] / 255;
            dst[ch] = ((color * a + dst[ch] as u32 * under) / (a + under)) as u8;
        }
        dst[3] = (a + under) as u8;
    }
    Some(())
}

#[derive(Default)]
pub(super) struct Models {
    images: HashMap<String, Arc<[u8]>>,
    documents: HashMap<String, Option<Arc<Value>>>,
    cache_bytes: usize,
}

impl Models {
    fn document(&mut self,src:&mut Source,path:String)->Result<Option<Arc<Value>>> {
        if let Some(v)=self.documents.get(&path) {return Ok(v.clone())}
        let value=src.json(&path)?.map(Arc::new);
        self.documents.insert(path,value.clone());
        Ok(value)
    }

    fn pixels(&mut self, src: &mut Source, key: &str) -> Result<Option<Arc<[u8]>>> {
        if let Some(data) = self.images.get(key) {
            return Ok(Some(data.clone()));
        }
        let path = format!("assets/minecraft/textures/{key}.png");
        let Some(bytes) = src.read(&path, 2 * 1024 * 1024)? else {
            return Ok(None);
        };
        let Some(decoded) = image(&bytes) else {
            return Ok(None);
        };
        self.cache_bytes += decoded.len();
        if self.cache_bytes > 16 * 1024 * 1024 {
            return Err(super::Error::Limit);
        }
        let data: Arc<[u8]> = decoded.into();
        self.images.insert(key.to_owned(), data.clone());
        Ok(Some(data))
    }

    pub(super) fn cube(&mut self, src: &mut Source, spec: &MaterialSpec<'_>) -> Result<Option<Vec<u8>>> {
        let mut root = None;
        for name in std::iter::once(spec.blockstate).chain(spec.fallback_blockstate) {
            let Some(name) = resource(name) else { continue };
            if let Some(state) = self.document(src,format!("assets/minecraft/blockstates/{name}.json"))? {
                if let Some(model) = variant(&state, spec.properties) {
                    root = Some(model.to_owned());
                    break;
                }
            }
        }
        let Some(mut current) = root else {
            return Ok(None);
        };
        let mut visited = HashSet::new();
        let mut bindings = HashMap::new();
        let mut elements = None;
        loop {
            if !current.contains('/') {
                current = format!("block/{current}");
            }
            if visited.len() >= 16 || !visited.insert(current.clone()) {
                return Ok(None);
            }
            let Some(json) = self.document(src,format!("assets/minecraft/models/{current}.json"))? else {
                return Ok(None);
            };
            if let Some(map) = json.get("textures").and_then(Value::as_object) {
                for (k, v) in map {
                    let Some(s) = v.as_str() else { return Ok(None) };
                    bindings.entry(k.clone()).or_insert_with(|| s.to_owned());
                }
            }
            if elements.is_none() {
                elements = json.get("elements").cloned();
            }
            let Some(parent) = json.get("parent") else {
                break;
            };
            let Some(next) = parent.as_str().and_then(resource) else {
                return Ok(None);
            };
            current = next.to_owned();
        }
        let Some(Value::Array(elements)) = elements else {
            return Ok(None);
        };
        if elements.is_empty() || elements.len() > 4 {
            return Ok(None);
        }
        let mut result = vec![0; 6 * TILE_BYTES];
        let mut seen = [false; 6];
        for element in elements {
            let end = |key: &str, expected: f64| {
                element
                    .get(key)
                    .and_then(Value::as_array)
                    .is_some_and(|a| a.len() == 3 && a.iter().all(|n| n.as_f64() == Some(expected)))
            };
            if !end("from", 0.) || !end("to", 16.) || element.get("rotation").is_some() {
                return Ok(None);
            }
            let Some(faces) = element.get("faces").and_then(Value::as_object) else {
                return Ok(None);
            };
            for (index, side) in FACES.iter().enumerate() {
                let Some(face) = faces.get(*side) else {
                    continue;
                };
                let Some(key) = face
                    .get("texture")
                    .and_then(Value::as_str)
                    .and_then(|s| texture(&bindings, s))
                else {
                    return Ok(None);
                };
                let Some(image) = self.pixels(src, key)? else {
                    return Ok(None);
                };
                if paint(
                    &mut result[index * TILE_BYTES..(index + 1) * TILE_BYTES],
                    &image,
                    face,
                    spec.foliage_tint,
                )
                .is_none()
                {
                    return Ok(None);
                }
                seen[index] = true;
            }
        }
        Ok(seen.iter().all(|v| *v).then_some(result))
    }
}

use super::{
    source::{resource, Source},
    Result,
};
use lewton::inside_ogg::OggStreamReader;
use serde_json::Value;
use std::{collections::HashMap, io::Cursor};

/// A small, bounded PCM WAV. AVAudioPlayer has no dependency on an Ogg backend.
fn decode(data: &[u8], gain: f32, pitch: f32) -> Option<Vec<u8>> {
    let mut ogg = OggStreamReader::new(Cursor::new(data)).ok()?;
    let channels = ogg.ident_hdr.audio_channels as u16;
    let rate = ogg.ident_hdr.audio_sample_rate;
    if !(1..=2).contains(&channels) || !(8000..=48000).contains(&rate) {
        return None;
    }
    let max = channels as usize * rate as usize * 3;
    let mut samples = Vec::new();
    let serial = ogg.stream_serial();
    while let Some(packet) = ogg.read_dec_packet_itl().ok()? {
        if samples.len() + packet.len() > max || ogg.stream_serial() != serial {
            return None;
        }
        samples.extend(packet);
    }
    if samples.is_empty() {
        return None;
    }
    let rate = ((rate as f32 * pitch) as u32).clamp(8000, 96000);
    let n = (samples.len() * 2) as u32;
    let mut bytes = Vec::with_capacity(n as usize + 44);
    bytes.extend(b"RIFF");
    bytes.extend((n + 36).to_le_bytes());
    bytes.extend(b"WAVEfmt ");
    bytes.extend(16u32.to_le_bytes());
    bytes.extend(1u16.to_le_bytes());
    bytes.extend(channels.to_le_bytes());
    bytes.extend(rate.to_le_bytes());
    bytes.extend((rate * channels as u32 * 2).to_le_bytes());
    bytes.extend((channels * 2).to_le_bytes());
    bytes.extend(16u16.to_le_bytes());
    bytes.extend(b"data");
    bytes.extend(n.to_le_bytes());
    for sample in samples {
        bytes.extend(((sample as f32 * gain) as i16).to_le_bytes());
    }
    Some(bytes)
}

fn event(
    src: &mut Source,
    all: &Value,
    key: &str,
    depth: u8,
    budget: &mut u8,
) -> Result<Option<Vec<u8>>> {
    if depth > 6 {
        return Ok(None);
    }
    let Some(entries) = all
        .get(key)
        .or_else(|| all.get(format!("minecraft:{key}")))
        .and_then(|v| v.get("sounds"))
        .and_then(Value::as_array)
    else {
        return Ok(None);
    };
    for item in entries {
        if *budget == 0 {
            break;
        }
        *budget -= 1;
        let Some(name) = item
            .as_str()
            .or_else(|| item.get("name")?.as_str())
            .and_then(resource)
        else {
            continue;
        };
        match item.get("type").and_then(Value::as_str).unwrap_or("file") {
            "event" => {
                if let Some(v) = event(src, all, name, depth + 1, budget)? {
                    return Ok(Some(v));
                }
            }
            "file" => {
                let Some(data) =
                    src.read(&format!("assets/minecraft/sounds/{name}.ogg"), 512 * 1024)?
                else {
                    continue;
                };
                let val = |k: &str| item.get(k).and_then(Value::as_f64).unwrap_or(1.) as f32;
                if let Some(wav) = decode(
                    &data,
                    val("volume").clamp(0., 2.),
                    val("pitch").clamp(0.5, 2.),
                ) {
                    return Ok(Some(wav));
                }
            }
            _ => {}
        }
    }
    Ok(None)
}

pub(super) fn load(src: &mut Source) -> Result<HashMap<(u8, u8), Vec<u8>>> {
    let mut sounds = HashMap::new();
    if let Some(all) = src.json("assets/minecraft/sounds.json")? {
        for (group, kind) in ["stone", "grass", "gravel", "wood", "sand"]
            .iter()
            .enumerate()
        {
            for (action, suffix) in ["break", "place", "step"].iter().enumerate() {
                let key = format!("block.{kind}.{suffix}");
                if let Some(wav) = event(src, &all, &key, 0, &mut 16)? {
                    sounds.insert((group as u8, action as u8), wav);
                }
            }
        }
    }
    Ok(sounds)
}

pub(super) fn group(id: u8) -> Option<u8> {
    match id {
        1 | 4 => Some(0),
        2 | 18 => Some(1),
        3 => Some(2),
        5 | 17 => Some(3),
        12 => Some(4),
        _ => None,
    }
}

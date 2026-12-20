//! Optional caller-owned menu art. Never decode an arbitrary archive path
//! provided by the UI and never keep a file handle after package selection.
use super::source::Source;
use png::{ColorType, Decoder, Limits, Transformations};
use std::io::Cursor;

pub struct Art {
    pub width: usize,
    pub height: usize,
    pub rgba: Vec<u8>,
}

fn decode(index: usize, bytes: Vec<u8>) -> Option<Art> {
    let mut decoder = Decoder::new(Cursor::new(bytes));
    decoder.set_limits(Limits {
        bytes: 8 * 1024 * 1024,
    });
    decoder.set_transformations(Transformations::EXPAND | Transformations::STRIP_16);
    let mut reader = decoder.read_info().ok()?;
    let info = reader.info();
    let (width, height) = (info.width as usize, info.height as usize);
    if info.animation_control.is_some() || width == 0 || height == 0 {
        return None;
    }
    match index {
        0..=5 if width == height && (16..=512).contains(&width) => (),
        6 | 10 if width == height && width % 16 == 0 && (128..=512).contains(&width) => (),
        7 if width <= 1024 && height <= 256 && width >= height => (),
        8..=9 if width <= 512 && height <= 128 && width >= height => (),
        _ => return None,
    }
    let mut data = vec![0; reader.output_buffer_size()?];
    let frame = reader.next_frame(&mut data).ok()?;
    let mut rgba = Vec::with_capacity(width * height * 4);
    for color in data[..frame.buffer_size()].chunks_exact(frame.color_type.samples()) {
        match frame.color_type {
            ColorType::Rgb => rgba.extend([color[0], color[1], color[2], 255]),
            ColorType::Rgba => rgba.extend_from_slice(color),
            ColorType::Grayscale => rgba.extend([color[0], color[0], color[0], 255]),
            ColorType::GrayscaleAlpha => rgba.extend([color[0], color[0], color[0], color[1]]),
            _ => return None,
        }
    }
    (rgba.len() == width * height * 4).then_some(Art {
        width,
        height,
        rgba,
    })
}

pub(super) fn load(source: &mut Source) -> [Option<Art>; 11] {
    std::array::from_fn(|index| {
        let path = match index {
            0..=5 => format!("assets/minecraft/textures/gui/title/background/panorama_{index}.png"),
            6 => "assets/minecraft/textures/font/ascii.png".to_owned(),
            7 => "assets/horizon/textures/gui/title/logo.png".to_owned(),
            8 => "assets/horizon/textures/gui/title/button.png".to_owned(),
            9 => "assets/horizon/textures/gui/title/button_pressed.png".to_owned(),
            10 => "assets/minecraft/textures/font/unicode_page_04.png".to_owned(),
            _ => return None,
        };
        // Optional UI assets use only the residual read budget. A missing,
        // oversized or damaged image never makes a playable pack unusable.
        decode(index, source.read(&path, 2 * 1024 * 1024).ok()??)
    })
}

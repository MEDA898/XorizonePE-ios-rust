use horizon_client_render::assets::Assets;
use horizon_core::position::BlockPos;

#[test]
fn accepts_original_registry_models_and_textures() {
    // A missing fixture fails this test; it must never silently skip.
    let path = std::env::var_os("VOXEL_RENDER_FIXTURE").expect("generate the fixture before testing");
    let path = std::path::Path::new(&path);
    let assets = Assets::load(path).expect("Horizon must load the original registry and tags");
    let id = assets.registry.default_state("voxel:lab_stone").expect("our block ID");
    let rendered = assets.reload(path).expect("Horizon must bake the original textures and models");
    let model = rendered.model_catalog.collect(id, BlockPos::new(0, 0, 0)).expect("original model");
    assert!(!model.is_empty());
    let layer = rendered.sprite_layers["voxel:block/lab_stone"] as usize;
    let size = rendered.sprite_size as usize;
    let offset = layer * size * size * 4;
    let pixels = rendered.pixels.get();
    assert!(pixels[offset..offset + size * size * 4].chunks_exact(4).any(|p| p[1] > 140 && p[0] < 60 && p[3] == 255),
            "expected original turquoise pixels, not the missing-texture fallback");
}

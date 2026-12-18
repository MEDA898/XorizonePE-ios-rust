"""Generate a small original render-loader fixture, not a playable resource pack."""
import argparse
import json
from pathlib import Path
import struct
import shutil
import zlib

BASE = {"bedrock": (51, 49, 67), "dirt": (133, 87, 67), "stone": (95, 106, 122),
        "sand": (211, 171, 108), "oak_planks": (221, 130, 61), "bricks": (165, 75, 96)}
TERRAIN = {"grass_block":(65,153,95),"oak_log":(108,69,55),"oak_leaves":(40,120,77),"short_grass":(89,178,99)}
FLUID = {"water_still": (31, 98, 167), "water_flow": (40, 134, 184),
         "water_overlay": (51, 172, 199), "lava_still": (218, 63, 24),
         "lava_flow": (248, 104, 35)}
GALLERY = {
    "oak_stairs": {"facing": "north", "half": "top", "shape": "inner_left"},
    "stone_slab": {"type": "top"}, "anvil": {"facing": "east"},
    "torch": {}, "lantern": {}, "oak_fence": {"north": "true", "east": "true"},
    "oak_fence_gate": {"facing": "west", "open": "true"},
    "iron_bars": {"north": "true", "south": "true"}, "cobweb": {},
    "grindstone": {"face": "wall", "facing": "west"}, "ladder": {"facing": "west"},
    "amethyst_cluster": {"facing": "east"},
}
REQUIRED_IDENTIFIERS = ['air', 'cave_air', 'void_air', 'water', 'lava', 'stone', 'cobblestone', 'obsidian', 'basalt', 'soul_soil', 'blue_ice', 'ice', 'frosted_ice', 'snow', 'snow_block', 'powder_snow', 'dirt', 'grass_block', 'mycelium', 'podzol', 'farmland', 'dirt_path', 'mud', 'clay', 'sponge', 'wet_sponge', 'fire', 'soul_fire', 'redstone_wire', 'comparator', 'repeater', 'redstone_torch', 'redstone_wall_torch', 'redstone_block', 'redstone_lamp', 'observer', 'piston', 'sticky_piston', 'piston_head', 'moving_piston', 'tnt', 'magma_block', 'soul_sand', 'bubble_column', 'kelp', 'kelp_plant', 'seagrass', 'tall_seagrass', 'cactus', 'cactus_flower', 'sugar_cane', 'bamboo', 'bamboo_sapling', 'scaffolding', 'melon', 'pumpkin', 'carved_pumpkin', 'jack_o_lantern', 'barrier', 'cake', 'flower_pot', 'cauldron', 'water_cauldron', 'lava_cauldron', 'powder_snow_cauldron', 'dragon_egg', 'tripwire', 'tripwire_hook', 'slime_block', 'honey_block', 'hopper', 'note_block', 'chorus_plant', 'chorus_flower', 'end_stone', 'vine', 'lily_pad', 'small_dripleaf', 'big_dripleaf', 'big_dripleaf_stem', 'pointed_dripstone', 'ladder', 'sweet_berry_bush', 'torchflower', 'pitcher_plant', 'pitcher_crop', 'moss_block', 'short_grass', 'tall_grass', 'fern', 'large_fern', 'dead_bush', 'netherrack', 'soul_campfire', 'campfire', 'light', 'sculk_sensor', 'calibrated_sculk_sensor', 'sculk_shrieker', 'sculk_catalyst', 'sculk', 'sculk_vein', 'lectern', 'target', 'daylight_detector', 'lever', 'beehive', 'bee_nest', 'composter', 'respawn_anchor', 'end_portal_frame', 'crafter', 'copper_bulb', 'glow_lichen', 'hanging_roots', 'mangrove_roots', 'big_dripleaf', 'nether_portal', 'chain_command_block', 'frogspawn', 'turtle_egg', 'sniffer_egg', 'sea_pickle', 'coarse_dirt', 'rooted_dirt', 'crimson_nylium', 'warped_nylium']
NAMESPACE = "minecraft"  # Wire identifiers expected by Horizon, not copied assets.

def write_json(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, sort_keys=True) + "\n", encoding="utf-8")

def texture(path, rgb, alpha=255, size=16):
    path.parent.mkdir(parents=True, exist_ok=True)
    def chunk(name, body):
        return struct.pack(">I", len(body)) + name + body + struct.pack(">I", zlib.crc32(name + body))
    rows = bytearray()
    for y in range(size):
        rows.append(0)
        for x in range(size):
            shade = 14 if (x // 4 + y // 4) % 2 else -8
            rows.extend([max(0, min(255, v + shade)) for v in rgb] + [alpha])
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0))
                     + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b""))

def draw_gui(path, w, h, rects):
    """Paint original interface sprites, in vanilla-compatible rectangles."""
    path.parent.mkdir(parents=True, exist_ok=True)
    pixels = bytearray(w * h * 4)
    for x, y, rw, rh, rgba in rects:
        for j in range(y, min(h, y + rh)):
            lo = (j * w + x) * 4
            n = min(w - x, rw)
            pixels[lo:lo + n * 4] = bytes(rgba) * n
    raw = b"".join(b"\0" + pixels[y*w*4:(y+1)*w*4] for y in range(h))
    def chunk(name, body):
        return struct.pack(">I", len(body)) + name + body + struct.pack(">I", zlib.crc32(name + body))
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w,h,8,6,0,0,0))
                     + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))

def build_interface(gui):
    ink = (17, 30, 44, 255)
    teal = (79, 163, 157, 255)
    panel = (207, 228, 223, 255)
    recess = (100, 133, 135, 255)
    def slot(x, y):
        return [(x,y,17,17,ink),(x+1,y+1,15,15,recess)]
    def sprite(name,w,h,rects):
        draw_gui(gui / (name + ".png"), w,h,rects)
    for name, fill in [("button", (37,75,81,255)), ("button_highlighted", (51,117,115,255)),
                       ("button_disabled",(54,65,74,255))]:
        sprite("sprites/widget/"+name,200,20,[(0,0,200,20,ink),(1,1,198,18,teal),(2,2,196,16,fill)])
    for name in ("tab_items","tab_item_search","tab_inventory"):
        rects=[(0,0,195,136,ink),(2,2,191,132,panel)]
        if name != "tab_inventory":
            for y in range(5):
                for x in range(9): rects += slot(8+x*18,17+y*18)
        for x in range(9): rects += slot(8+x*18,111)
        sprite("container/creative_inventory/"+name,256,256,rects)
    rects=[(0,0,176,166,ink),(2,2,172,162,panel)]
    for y in (83,101,119,141):
        for x in range(9): rects += slot(7+x*18,y)
    for y in range(4): rects += slot(7,7+y*18)
    for y in range(2):
        for x in range(2): rects += slot(97+x*18,17+y*18)
    rects += slot(153,27)
    sprite("container/inventory",256,256,rects)
    rects=[(0,0,182,22,ink),(1,1,180,20,teal)]
    for x in range(9): rects += slot(3+x*20,3)
    sprite("sprites/hud/hotbar",182,22,rects)
    sprite("sprites/hud/hotbar_selection",24,23,[(0,0,24,23,teal),(2,2,20,19,(0,0,0,0))])
    sprite("sprites/hud/crosshair",15,15,[(7,2,1,11,panel),(2,7,11,1,panel)])

def nbt_payload(kind, value):
    if kind in (1, 3, 5):
        return struct.pack({1: ">b", 3: ">i", 5: ">f"}[kind], value)
    if kind == 8:
        data = value.encode("ascii")
        return struct.pack(">H", len(data)) + data
    if kind == 9:
        item_type, entries = value
        return struct.pack(">Bi", item_type, len(entries)) + b"".join(nbt_payload(item_type, item) for item in entries)
    if kind == 10:
        return b"".join(bytes((tag,)) + nbt_payload(8, key) + nbt_payload(tag, val)
                        for key, (tag, val) in value.items()) + b"\0"
    if kind in (7, 11, 12):
        return struct.pack(">i", len(value)) + struct.pack(">" + {7: "b", 11: "i", 12: "q"}[kind] * len(value), *value)
    raise ValueError(f"unsupported NBT kind {kind}")

def write_nbt(path, entries):
    path.write_bytes(b"\x0a\0\0" + nbt_payload(10, entries))

def shape(cube):
    end = int(cube)
    coords = [0, 0x3ff0000000000000] if cube else [0]
    return {**{axis: (12, coords) for axis in "xyz"},
            "canonical": (1, 2 if cube else 1), "occupied": (7, [1] if cube else []),
            "cube": (1, end), "cube_axes": (1, 7 if cube else 0),
            "discrete_min": (11, [0] * 3), "discrete_max": (11, [end] * 3)}

def write_physics(root, names, registry_states, non_solid):
    states = [{
        "id": (8, entry["id"]), "properties": (10, {k: (8, v) for k, v in entry["properties"].items()})
    } for entry in registry_states]
    header = {"DataVersion": (3, 5023), "states": (9, (10, states))}
    collisions = {**header, "shapes": (9, (10, [shape(False), shape(True)])),
                  "cached_shapes": (11, [int(e["id"] not in non_solid) for e in registry_states])}
    for file in ("cached-collision.nbt", "occlusion.nbt"):
        write_nbt(root / file, collisions)
    normal = {label: (5, val) for label, val in {
        "friction": 0.6, "speedFactor": 1.0, "jumpFactor": 1.0,
        "bounceRestitution": 0.0, "fallDistanceReduction": 0.0}.items()}
    write_nbt(root / "movement-properties.nbt", {**header,
              "blocks": (10, {name: (10, {**normal, "fenceGate": (1, 0)}) for name in names})})
    write_json(root / "block-behaviours.json", {
        "states": [[63 if e["id"] not in non_solid else 0, 0] for e in registry_states],
        "fluids": [f"minecraft:{n}" for n in ("empty","flowing_water","water","flowing_lava","lava")],
        "items": {name: {"class":["BlockItem"],"fields":{"block":name}} for name in names if name not in non_solid},
        "blocks": [{"name": name, "class": ["Block"]} for name in names],
    })
    write_json(root / "gameplay-facts.json", {
        "states": [{"id": i, "item": e["id"], "solidRender": e["id"] not in non_solid, "canOcclude": e["id"] not in non_solid}
                   for i, e in enumerate(registry_states)],
    })

def build(root):
    root.mkdir(parents=True, exist_ok=False)
    (root / "worldgen").mkdir()
    write_json(root / "horizon-resources.json",
               {"schema": 7, "minecraft": "26.3", "data_version": 5023, "voxel_fixture": "render-loader-v1"})
    names = list(dict.fromkeys([f"{NAMESPACE}:air", *(f"{NAMESPACE}:{name}" for name in BASE),
              *(f"{NAMESPACE}:{name}" for name in GALLERY), "voxel:lab_stone",
              *(f"{NAMESPACE}:{name}" for name in REQUIRED_IDENTIFIERS),
              "minecraft:oak_log", "minecraft:oak_leaves", "minecraft:short_grass"]))
    liquids = {"minecraft:water", "minecraft:lava"}
    air = {"minecraft:air", "minecraft:cave_air", "minecraft:void_air"}
    properties = {f"{NAMESPACE}:{name}": props for name, props in GALLERY.items()}
    properties["minecraft:oak_leaves"] = {"distance":"1","persistent":"false","waterlogged":"false"}
    properties["minecraft:oak_log"] = {"axis":"y"}
    properties["minecraft:scaffolding"] = {"distance":"7","bottom":"false"}
    for piston in ("piston", "sticky_piston"):
        properties[f"minecraft:{piston}"] = {"extended":"false","facing":"north"}
    states = []
    defaults = {}
    for name in names:
        defaults[name] = len(states)
        for props in ([{"level":str(i)} for i in range(16)] if name in liquids else [properties.get(name, {})]):
            states.append({"id":name,"properties":props})
    facts = [[state["id"], state["id"] in air, state["id"] in liquids, state["id"].split(":")[1], state]
             for state in states]
    write_json(root / "model-states.json", {
        name: {"schema": {key: {"named": [value]} for key, value in properties.get(name, {}).items()},
               "states": [properties.get(name, {})]}
        for name in [*(f"{NAMESPACE}:{n}" for n in BASE), *(f"{NAMESPACE}:{n}" for n in GALLERY), *(f"{NAMESPACE}:{n}" for n in TERRAIN), "voxel:lab_stone"]
    })
    write_json(root / "facts.json", {"states": facts, "defaults": defaults})
    tags = {f"{NAMESPACE}:{key}": json.dumps({"values": names[1:]})
            for key in ["blocks_motion_in_heightmap", "blocks_motion_in_heightmap_no_leaves", "blocks_fluid_flow"]}
    for key in ["trapdoors", "climbable", "can_glide_through", "fences", "walls",
                "suppresses_bounce", "causes_suffocation", "soul_speed_blocks",
                "fall_damage_resetting", "inside_step_sound_blocks",
                "combination_step_sound_blocks", "crystal_sound_blocks"]:
        tags[f"{NAMESPACE}:{key}"] = json.dumps({"values": []})
    write_json(root / "block-tags.json", tags)
    write_physics(root, names, states, air | liquids)
    for fluid in ("water", "lava"):
        write_json(root / "data/minecraft/tags/fluid" / f"{fluid}.json",
                  {"values": [f"minecraft:{fluid}", f"minecraft:flowing_{fluid}"]})
    for folder in ("recipe", "worldgen/biome"):
        (root / "data/minecraft" / folder).mkdir(parents=True, exist_ok=True)
    # Some IPA signers discard empty directories. Horizon opens recipe/ even
    # when this test world ships no recipes; non-JSON notes are not loaded.
    (root / "data/minecraft/recipe/VOXEL-LAB-README.txt").write_text(
        "The Horizon PE demo has no crafting recipes. Keep this directory when repackaging.\n", encoding="utf-8"
    )
    for file in ("entity-types.json", "command-registries.json"):
        write_json(root / file, {})
    models = ["end_crystal","ender_dragon","arrow","trident","armor_stand","cushion",
              "leash_knot","wind_charge","shulker_bullet","wither_skull","evoker_fangs","standing_banner"]
    write_json(root / "entity-models.json", {**{f"minecraft:{name}#main": {} for name in models},
                                             "minecraft:standing_banner#flag": {}})
    write_json(root / "creative-tabs.json", {"schema": 2, "tabs": [
        {"id": "minecraft:building_blocks", "type": "CATEGORY",
         "name": "itemGroup.buildingBlocks", "icon": '{count:1,id:"minecraft:stone"}',
         "items": [f'{{count:1,id:"{name}"}}' for name in
                   ("voxel:lab_stone", "minecraft:stone", "minecraft:dirt", "minecraft:oak_planks")],
         "row": "TOP", "column": 0},
        {"id": "minecraft:inventory", "type": "INVENTORY", "icon": '{count:1,id:"minecraft:dirt"}',
         "row": "BOTTOM", "column": 6},
    ]})
    for dimension, minimum, height in [("the_nether", 0, 256), ("the_end", 0, 256)]:
        write_json(root / "data/minecraft/dimension_type" / f"{dimension}.json",
                  {"min_y":minimum, "height":height, "logical_height":height, "attributes":{}})
    write_json(root / "landing-definitions.json", {name: {"fall":"Block", "bounce":False} for name in names})
    attributes = {"max_health":20.0,"air_drag_modifier":1.0,"friction_modifier":1.0,"bounciness":0.0,"camera_distance":4.0,"movement_speed":0.1,"sneaking_speed":0.3,
                  "gravity":0.08,"jump_strength":0.42,"scale":1.0,"burning_time":1.0,
                  "step_height":0.6,"block_interaction_range":4.5,"entity_interaction_range":3.0,
                  "attack_damage":1.0,"attack_speed":4.0,"max_absorption":0.0,"armor":0.0,"armor_toughness":0.0,
                  "knockback_resistance":0.0,"blast_knockback_resistance":0.0,"attack_knockback":0.0,
                  "movement_efficiency":0.0,"water_movement_efficiency":0.0,"oxygen_bonus":0.0,
                  "luck":0.0,"mining_efficiency":0.0,"block_break_speed":1.0,
                  "submerged_mining_speed":0.2,"sweeping_damage_ratio":0.0,"explosion_knockback_resistance":0.0,"safe_fall_distance":3.0,"fall_damage_multiplier":1.0}
    bases = {f"minecraft:{key}": struct.pack(">d", value).hex() for key,value in attributes.items()}
    write_json(root / "attributes.json", {"data_version":5023,
        "attributes":[{"id":key,"default":value,"syncable":True} for key,value in bases.items()],
        "entities":{"minecraft:player":bases}})
    write_json(root / "player-float-ids.json", {"health":9,"absorption":15})
    write_json(root / "damage-catalog.json", {"data_version":5023,"types":[
       {"id":f"minecraft:{name}","exhaustion":"00000000","scaling":"never","effects":"hurt",
        "death_message_type":"default","message_id":name}
       for name in ["fall","stalagmite","starve","generic","in_wall","out_of_world","drown","in_fire","on_fire","lava"]]})
    # Local test protocol IDs only; deliberately not vanilla wire IDs.
    def ids(values):
        return {"entries": {name: {"protocol_id":i} for i,name in enumerate(values)}}
    write_json(root / "registries.json", {
        "minecraft:block":ids(names), "minecraft:item":ids(names),
        "minecraft:entity_type":ids(["minecraft:player", "minecraft:item"]),
        "minecraft:fluid":ids([f"minecraft:{n}" for n in ("empty","flowing_water","water","flowing_lava","lava")]),
    })
    write_json(root / "commands.json", {"type":"root","children":{}})
    write_json(root / "items.json", {name: {"minecraft:max_stack_size": 64} for name in names[1:]})
    write_json(root / "data/minecraft/timeline/day.json", {"period_ticks": 24000, "tracks": {}})
    write_json(root / "data/minecraft/dimension_type/overworld.json",
               {"min_y": -64, "height": 384, "logical_height": 384, "attributes": {}})
    write_json(root / "data/minecraft/worldgen/biome/plains.json",
               {"temperature": 0.6, "downfall": 0.4, "has_precipitation": False})
    write_json(root / "render-definitions.json", {name: {"rule": "never", "can_occlude": i != 0, "bars_tag": False}
                                                  for i, name in enumerate(names)})
    assets = root / "assets"
    write_json(assets / "pack.mcmeta", {"language": {
        "ru_ru": {"name": "Русский", "region": "Россия", "bidirectional": False},
        "en_us": {"name": "English", "region": "US", "bidirectional": False}
    }})
    # Original fixture interface. The bundled DejaVu font is redistributable
    # under its accompanying license and covers both English and Russian.
    font_sources = Path(__file__).resolve().parent / "font"
    font_dir = assets / NAMESPACE / "font"
    font_dir.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(font_sources / "DejaVuSansMono.ttf", font_dir / "lab.ttf")
    shutil.copyfile(font_sources / "LICENSE-DejaVu.txt", font_dir / "LICENSE-DejaVu.txt")
    write_json(font_dir / "default.json", {
        "providers": [{"type": "ttf", "file": "minecraft:lab.ttf",
                       "size": 9, "oversample": 2, "shift": [0, 0]}],
    })
    block_labels = {
        "stone": ("Stone", "Камень"), "dirt": ("Dirt", "Земля"),
        "lab_stone": ("Lab stone", "Камень лаборатории"),
    }
    interface = {
        "menu.singleplayer": ("Singleplayer", "Одиночная игра"),
        "menu.multiplayer": ("Multiplayer", "Сетевая игра"),
        "menu.options": ("Options", "Настройки"),
        "menu.game": ("Game Menu", "Игра"),
        "menu.returnToGame": ("Back to Game", "Вернуться в игру"),
        "menu.returnToMenu": ("Save and Quit", "Сохранить и выйти"),
        "menu.disconnect": ("Disconnect", "Отключиться"),
        "menu.savingLevel": ("Saving world", "Сохранение мира"),
        "gui.advancements": ("Advancements", "Достижения"),
        "gui.stats": ("Statistics", "Статистика"),
        "options.worldOptions.button": ("World Options", "Мир"),
        "options.worldOptions.title": ("World Options", "Параметры мира"),
        "tutorial.move.title": ("Move", "Движение"),
        "tutorial.move.description": ("Use the stick to walk", "Используй джойстик"),
        "tutorial.look.title": ("Look around", "Осмотрись"),
        "tutorial.look.description": ("Swipe to turn", "Проведи по экрану"),
        "tutorial.find_tree.title": ("Find a tree", "Найди дерево"),
        "tutorial.find_tree.description": ("Collect wood", "Добудь древесину"),
        "tutorial.punch_tree.title": ("Break a log", "Сломай бревно"),
        "tutorial.punch_tree.description": ("Hold to break", "Удерживай для добычи"),
        "tutorial.open_inventory.title": ("Open inventory", "Открой инвентарь"),
        "tutorial.open_inventory.description": ("Tap inventory", "Нажми на его значок"),
        "tutorial.craft_planks.title": ("Make planks", "Создай доски"),
        "tutorial.craft_planks.description": ("Check recipes", "Проверь рецепты"),
        "options.title": ("Options", "Настройки"),
        "options.language": ("Language", "Язык"),
        "options.languageWarning": ("Some translations may be incomplete.", "Некоторые переводы неполны."),
        "options.controls": ("Controls", "Управление"),
        "options.video": ("Video Settings", "Графика"),
        "options.sounds": ("Audio", "Звук"),
        "options.accessibility.title": ("Accessibility", "Доступность"),
        "selectWorld.edit": ("Edit", "Изменить"),
        "selectWorld.delete": ("Delete", "Удалить"),
        "selectWorld.recreate": ("Re-create", "Воссоздать"),
        "selectWorld.search": ("Search worlds", "Поиск миров"),
        "selectWorld.version": ("Version", "Версия"),
        "selectWorld.gameMode.survival.line1": ("Gather and explore", "Добывай ресурсы"),
        "selectWorld.gameMode.survival.line2": ("Build a shelter", "и строй убежище"),
        "menu.quit": ("Quit Game", "Выйти из игры"),
        "selectWorld.title": ("Select World", "Выбор мира"),
        "selectWorld.create": ("Create New World", "Создать мир"),
        "selectWorld.select": ("Play Selected World", "Играть"),
        "selectWorld.newWorld": ("New World", "Новый мир"),
        "selectWorld.enterName": ("World Name", "Название мира"),
        "createWorld.tab.game.title": ("Game", "Игра"),
        "createWorld.tab.world.title": ("World", "Мир"),
        "createWorld.tab.more.title": ("More", "Ещё"),
        "options.generic_value": ("%s: %s", "%s: %s"),
        "options.difficulty": ("Difficulty", "Сложность"),
        "options.difficulty.peaceful": ("Peaceful", "Мирная"),
        "options.difficulty.easy": ("Easy", "Лёгкая"),
        "options.difficulty.normal": ("Normal", "Нормальная"),
        "options.difficulty.hard": ("Hard", "Сложная"),
        "options.difficulty.normal.info": ("Standard difficulty.", "Обычная сложность."),
        "selectWorld.gameMode": ("Game Mode", "Режим игры"),
        "selectWorld.gameMode.survival": ("Survival", "Выживание"),
        "selectWorld.gameMode.creative": ("Creative", "Творческий"),
        "selectWorld.gameMode.hardcore": ("Hardcore", "Хардкор"),
        "selectWorld.allowCommands": ("Allow Commands", "Разрешить команды"),
        "options.on": ("On", "Вкл."),
        "options.off": ("Off", "Выкл."),
        "gui.cancel": ("Cancel", "Отмена"),
        "gui.done": ("Done", "Готово"),
        "container.inventory": ("Inventory", "Инвентарь"),
        "container.creative": ("Creative inventory", "Инвентарь творчества"),
        "container.creative.search": ("Search", "Поиск"),
        "itemGroup.buildingBlocks": ("Building blocks", "Строительные блоки"),
    }
    for i, language in enumerate(("en_us", "ru_ru")):
        write_json(assets / NAMESPACE / "lang" / f"{language}.json", {
            **{key: value[i] for key, value in interface.items()},
            **{f"block.minecraft.{key}": block_labels[key][i] for key in ("stone", "dirt")},
        })
        write_json(assets / "voxel" / "lang" / f"{language}.json",
                   {"block.voxel.lab_stone": block_labels["lab_stone"][i]})
    texroot = assets / NAMESPACE / "textures"
    build_interface(texroot / "gui")
    for channel, color in {"grass": (75, 156, 100), "foliage": (53, 121, 92), "dry_foliage": (138, 107, 58)}.items():
        texture(texroot / "colormap" / f"{channel}.png", color, size=256)
    for face in range(6):
        texture(texroot / "gui/title/background" / f"panorama_{face}.png", (45 + face * 9, 94, 144))
    texture(texroot / "gui/title/background/panorama_overlay.png", (0, 0, 0), alpha=0)
    for name, rgb in {**BASE, **FLUID}.items():
        texture(assets / NAMESPACE / "textures/block" / f"{name}.png", rgb)
    for stage in range(10):
        for prefix in ("destroy_stage", "destroy_oit_stage"):
            texture(assets / NAMESPACE / "textures/block" / f"{prefix}_{stage}.png", (24, 21, 29), (stage + 1) * 17)
    for ns, name, rgb in [(NAMESPACE, n, c) for n, c in {**BASE, **TERRAIN}.items()] + [(NAMESPACE, n, (81, 92, 123)) for n in GALLERY] + [("voxel", "lab_stone", (22, 177, 154))]:
        uv = {face: {"texture": "#all", "cullface": face} for face in
              ("north", "south", "east", "west", "up", "down")}
        tex = f"{ns}:block/{name}"
        texture(assets / ns / "textures/block" / f"{name}.png", rgb)
        write_json(assets / ns / "models/block" / f"{name}.json",
                   {"textures": {"all": tex, "particle": tex}, "elements": [{"from": [0, 0, 0], "to": [16, 16, 16], "faces": uv}]})
        write_json(assets / ns / "blockstates" / f"{name}.json", {"variants": {"": {"model": tex}}})
        write_json(assets / ns / "items" / f"{name}.json",
                   {"model": {"type": "minecraft:model", "model": tex}})

if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("output", type=Path)
    build(cli.parse_args().output)


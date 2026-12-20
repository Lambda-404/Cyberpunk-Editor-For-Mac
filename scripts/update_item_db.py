#!/usr/bin/env python3
"""Builds the Patch 2.5 bilingual (zh-cn + en-us) item database JSON with real TweakDBIDs,
Cyberware slot areas, SlotParts, and Patch 2.5 player-usable flags.

Sources:
1. DisplayNames.json & ItemClasses.json & Cyberware.json from Deweh/CyberCAT-SimpleGUI.
2. tweakdbstr.kark from WolvenKit (+ local Patch 2.5 tweakdb*.bin) for 100% real TweakDBID strings.
3. Local macOS Cyberpunk 2077 lang_zh-cn_text.archive & lang_en_text.archive for official zh-cn names.
"""

import json
import os
import re
import struct
import subprocess
import tempfile
import zlib

DISPLAY_NAMES_URLS = [
    "https://cdn.jsdelivr.net/gh/Deweh/CyberCAT-SimpleGUI@master/CP2077SaveEditor/Resources/DisplayNames.json",
    "https://raw.githubusercontent.com/Deweh/CyberCAT-SimpleGUI/master/CP2077SaveEditor/Resources/DisplayNames.json",
]
ITEM_CLASSES_URLS = [
    "https://cdn.jsdelivr.net/gh/Deweh/CyberCAT-SimpleGUI@master/CP2077SaveEditor/Resources/ItemClasses.json",
    "https://raw.githubusercontent.com/Deweh/CyberCAT-SimpleGUI/master/CP2077SaveEditor/Resources/ItemClasses.json",
]
CYBERWARE_URLS = [
    "https://cdn.jsdelivr.net/gh/Deweh/CyberCAT-SimpleGUI@master/CP2077SaveEditor/Resources/Cyberware.json",
    "https://raw.githubusercontent.com/Deweh/CyberCAT-SimpleGUI/master/CP2077SaveEditor/Resources/Cyberware.json",
]

GAME_DIR = "/Applications/Cyberpunk 2077"

CURATED_ZH = {
    "Eurodollars": "欧元 (Eddies)",
    "Common Item Components": "普通物品组件",
    "Uncommon Item Components": "精良物品组件",
    "Rare Item Components": "稀有物品组件",
    "Epic Item Components": "史诗物品组件",
    "Legendary Item Components": "传说物品组件",
}

EXCLUDED_ID_MARKERS = (
    "Items.Base_",
    "Items.CPO_",
    "Items.w_",
    "_Left_Hand",
    "_Retrofix",
    "_Unbreakable",
    "_NPC",
    "Enemy",
    "_Test",
    "_Dummy",
    "_Debug",
    "StatsShard",
    "_Holo",
    "_Prototype",
    "VHard_",
    "Hard_",
    "Normal_",
    "q000_",
    "mq0",
    "sq0",
)


def fetch_json(urls: list[str], cache_path: str | None = None) -> dict:
    if cache_path and os.path.exists(cache_path) and os.path.getsize(cache_path) > 100:
        with open(cache_path, "r", encoding="utf-8") as f:
            return json.load(f)
    last_err = None
    for url in urls:
        try:
            raw = subprocess.check_output(
                ["curl", "-fsSL", "--retry", "2", "--connect-timeout", "15", "--max-time", "60", url]
            )
            if cache_path:
                os.makedirs(os.path.dirname(cache_path), exist_ok=True)
                with open(cache_path, "wb") as f:
                    f.write(raw)
            return json.loads(raw.decode("utf-8"))
        except Exception as err:
            print(f"Mirror failed ({url}): {err}")
            last_err = err
    raise RuntimeError(f"All mirrors failed: {last_err}")


def read_cr2w_string(buf: bytes, pos: int) -> tuple[str, int]:
    b0 = buf[pos]
    pos += 1
    is_utf8 = (b0 & 0x80) != 0
    length = b0 & 0x3F
    shift = 6
    if (b0 & 0x40) != 0:
        while True:
            b = buf[pos]
            pos += 1
            length |= (b & 0x7F) << shift
            shift += 7
            if (b & 0x80) == 0:
                break
    if length == 0:
        return "", pos
    if is_utf8:
        s = buf[pos : pos + length].decode("utf-8", errors="replace")
        return s, pos + length
    s = buf[pos : pos + length * 2].decode("utf-16-le", errors="replace")
    return s, pos + length * 2


def parse_onscreens_cr2w(raw: bytes) -> dict[tuple[int, str], str]:
    if raw[:4] != b"CR2W":
        return {}
    tables = [struct.unpack_from("<III", raw, 40 + i * 12) for i in range(10)]
    str_off = tables[0][0]
    name_off, name_cnt = tables[1][0], tables[1][1]
    names = []
    for i in range(name_cnt):
        o, _ = struct.unpack_from("<II", raw, name_off + i * 8)
        end = raw.find(b"\x00", str_off + o)
        names.append(raw[str_off + o : end].decode("utf-8", errors="replace"))

    if "localizationPersistenceOnScreenEntries" not in names:
        return {}

    chunk_off, chunk_cnt = tables[4][0], tables[4][1]
    entries_map: dict[tuple[int, str], str] = {}
    for ci in range(chunk_cnt):
        tn, _, _, dsz, doff, _, _ = struct.unpack_from("<HHIIIII", raw, chunk_off + ci * 24)
        if names[tn] != "localizationPersistenceOnScreenEntries":
            continue
        p = doff + 1
        end = doff + dsz
        while p + 4 <= end:
            pname_idx = struct.unpack_from("<H", raw, p)[0]
            p += 2
            if pname_idx == 0:
                break
            _ = struct.unpack_from("<H", raw, p)[0]
            p += 2
            psize = struct.unpack_from("<I", raw, p)[0]
            prop_end = p + psize
            p += 4
            if names[pname_idx] == "entries":
                count = struct.unpack_from("<I", raw, p)[0]
                p += 4
                for _ in range(count):
                    p += 1
                    pkey = 0
                    skey = ""
                    female = ""
                    male = ""
                    while p + 2 <= prop_end:
                        fn = struct.unpack_from("<H", raw, p)[0]
                        p += 2
                        if fn == 0:
                            break
                        _ = struct.unpack_from("<H", raw, p)[0]
                        p += 2
                        fsz = struct.unpack_from("<I", raw, p)[0]
                        fend = p + fsz
                        fstart = p + 4
                        fname = names[fn]
                        if fname == "primaryKey":
                            pkey = struct.unpack_from("<Q", raw, fstart)[0]
                        elif fname == "secondaryKey":
                            skey, _ = read_cr2w_string(raw, fstart)
                        elif fname == "femaleVariant":
                            female, _ = read_cr2w_string(raw, fstart)
                        elif fname == "maleVariant":
                            male, _ = read_cr2w_string(raw, fstart)
                        p = fend
                    text = female or male
                    if text:
                        entries_map[(pkey, skey)] = text
            p = prop_end
    return entries_map


def extract_archive_onscreens(archive_path: str, ooz_bin: str) -> dict[tuple[int, str], str]:
    result: dict[tuple[int, str], str] = {}
    with open(archive_path, "rb") as f:
        hdr = f.read(40)
        if hdr[:4] != b"RDAR":
            return result
        _, _, idx_pos, *_ = struct.unpack_from("<4sIQI", hdr, 0)
        f.seek(idx_pos)
        _, _, _, fe_cnt, fs_cnt, _ = struct.unpack("<IIQIII", f.read(28))
        f.seek(idx_pos + 28 + fe_cnt * 56)
        segs = [struct.unpack("<QII", f.read(16)) for _ in range(fs_cnt)]
        candidates = sorted(segs, key=lambda s: s[2], reverse=True)[:15]
        for off, zsz, sz in candidates:
            if sz < 10_000:
                continue
            f.seek(off)
            chunk = f.read(zsz)
            if chunk[:4] != b"KARK":
                continue
            with tempfile.NamedTemporaryFile(delete=False) as tf1, tempfile.NamedTemporaryFile(delete=False) as tf2:
                tf1.write(chunk)
                tf1.close()
                tf2.close()
                try:
                    subprocess.check_call(
                        [ooz_bin, tf1.name, tf2.name],
                        stdout=subprocess.DEVNULL,
                        stderr=subprocess.DEVNULL,
                    )
                    raw = open(tf2.name, "rb").read()
                    parsed = parse_onscreens_cr2w(raw)
                    if parsed:
                        result.update(parsed)
                finally:
                    if os.path.exists(tf1.name):
                        os.unlink(tf1.name)
                    if os.path.exists(tf2.name):
                        os.unlink(tf2.name)
    return result


def build_en_to_zh_map(root_dir: str) -> dict[str, str]:
    ooz_bin = os.path.join(root_dir, "scripts", ".cache", "ooz", "ooz_decompress")
    en_archives = [
        os.path.join(GAME_DIR, "archive", "Mac", "content", "lang_en_text.archive"),
        os.path.join(GAME_DIR, "archive", "Mac", "ep1", "lang_en_text.archive"),
    ]
    zh_archives = [
        os.path.join(GAME_DIR, "archive", "Mac", "content", "lang_zh-cn_text.archive"),
        os.path.join(GAME_DIR, "archive", "Mac", "ep1", "lang_zh-cn_text.archive"),
    ]
    if not (os.path.exists(ooz_bin) and os.path.exists(en_archives[0]) and os.path.exists(zh_archives[0])):
        print("Local macOS game archives or ooz_decompress not found; skipping zh-cn extraction.")
        return {}

    en_all: dict[tuple[int, str], str] = {}
    for p in en_archives:
        if os.path.exists(p):
            en_all.update(extract_archive_onscreens(p, ooz_bin))

    zh_all: dict[tuple[int, str], str] = {}
    for p in zh_archives:
        if os.path.exists(p):
            zh_all.update(extract_archive_onscreens(p, ooz_bin))

    en_to_zh: dict[str, str] = {}
    zh_by_pk = {k[0]: v for k, v in zh_all.items()}
    for key, en_text in en_all.items():
        zh_text = zh_all.get(key) or zh_by_pk.get(key[0])
        if zh_text and en_text:
            en_clean = en_text.strip()
            zh_clean = zh_text.strip()
            if en_clean and zh_clean:
                en_to_zh.setdefault(en_clean, zh_clean)
                en_to_zh.setdefault(en_clean.lower(), zh_clean)

    print(f"Extracted {len(en_all)} en-us and {len(zh_all)} zh-cn localization entries")
    return en_to_zh


def build_tweakdb_id_map(root_dir: str) -> dict[str, str]:
    cache_dir = os.path.join(root_dir, "scripts", ".cache")
    ooz_bin = os.path.join(cache_dir, "ooz", "ooz_decompress")
    kark_path = os.path.join(cache_dir, "tweakdbstr.kark")
    raw_path = os.path.join(cache_dir, "tweakdbstr.raw")

    strings: set[str] = set()
    if os.path.exists(kark_path) and os.path.exists(ooz_bin) and not os.path.exists(raw_path):
        subprocess.check_call([ooz_bin, kark_path, raw_path])

    if os.path.exists(raw_path):
        raw = open(raw_path, "rb").read()
        for m in re.finditer(rb"[A-Za-z0-9_.\-/]+", raw):
            s = m.group(0).decode("ascii", errors="ignore")
            if len(s) >= 4:
                strings.add(s)

    for p in [
        os.path.join(GAME_DIR, "r6", "cache", "tweakdb.bin"),
        os.path.join(GAME_DIR, "r6", "cache", "tweakdb_ep1.bin"),
    ]:
        if os.path.exists(p):
            d = open(p, "rb").read()
            for m in re.finditer(rb"(?:Items|Ammo|AttachmentSlots)\.[A-Za-z0-9_.\-]+", d):
                strings.add(m.group(0).decode("ascii", errors="ignore"))

    id_map: dict[str, str] = {}
    for s in strings:
        b = s.encode("utf-8")
        key = str((zlib.crc32(b) & 0xFFFFFFFF) | (len(b) << 32))
        id_map[key] = s
    print(f"Indexed {len(id_map)} TweakDBID strings")
    return id_map


def compute_is_player_usable(tweak_id: str, raw_type: str, en_name: str, zh_name: str, slot_parts: list) -> bool:
    if not en_name and not zh_name:
        return False
    if en_name == "None" or zh_name == "None":
        return False
    if tweak_id:
        for marker in EXCLUDED_ID_MARKERS:
            if marker in tweak_id:
                return False
        if tweak_id.startswith("Items.q") or tweak_id.startswith("Items.mq") or tweak_id.startswith("Items.sq"):
            return False

    if raw_type in ("Weapon", "WeaponItem"):
        # Weapons without SlotParts have no 3D receiver/barrel mesh and appear invisible in hand
        return len(slot_parts) > 0

    if raw_type == "Cyberware":
        if not tweak_id:
            return False
        return tweak_id.startswith(("Items.Advanced", "Items.IconicAdvanced", "Items.HauntedCyberdeck_"))

    if raw_type == "Part" and "Program" in tweak_id:
        # Exclude 1.x tierless legacy programs; keep 2.x Lvl1..4PlusPlus & Iconic/BlackWall programs
        return ("Lvl" in tweak_id) or ("Iconic" in tweak_id) or ("BlackWall" in tweak_id)

    return True


def main() -> None:
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    cache_dir = os.path.join(root, "scripts", ".cache")
    out_dir = os.path.join(root, "Sources", "CyberSaveCore", "Resources")
    os.makedirs(out_dir, exist_ok=True)
    out_path = os.path.join(out_dir, "ItemDatabase25.json")

    print("Loading DisplayNames, ItemClasses, Cyberware...")
    dn_raw = fetch_json(DISPLAY_NAMES_URLS, os.path.join(cache_dir, "DisplayNames.json"))
    en_names = dn_raw.get("en-us", {})
    ic_raw = fetch_json(ITEM_CLASSES_URLS, os.path.join(cache_dir, "ItemClasses.json"))
    cw_raw = fetch_json(CYBERWARE_URLS, os.path.join(cache_dir, "Cyberware.json"))

    en_to_zh = build_en_to_zh_map(root)
    tweak_id_map = build_tweakdb_id_map(root)

    all_keys = set(ic_raw.keys()) | set(en_names.keys())
    items = {}
    zh_matched = 0
    id_matched = 0
    player_usable_count = 0

    for key in sorted(all_keys, key=lambda k: int(k) if k.isdigit() else 0):
        ic = ic_raw.get(key, {})
        en_name = en_names.get(key, "").strip()
        zh_name = ""
        if en_name:
            zh_name = CURATED_ZH.get(en_name) or en_to_zh.get(en_name) or en_to_zh.get(en_name.lower(), "")
            if zh_name:
                zh_matched += 1

        tweak_id = tweak_id_map.get(key, "")
        if tweak_id:
            id_matched += 1

        item_type = ic.get("Type", "General")
        is_single = bool(ic.get("IsSingleInstance", False))
        is_plus = int(ic.get("IsItemPlus", 0) or 0)
        quality = ic.get("Quality", "") or ""
        slot_parts = ic.get("SlotParts") or []
        cw_area = cw_raw.get(key, "")

        usable = compute_is_player_usable(tweak_id, item_type, en_name, zh_name, slot_parts)
        if usable:
            player_usable_count += 1

        entry: dict = {
            "t": item_type,
            "s": is_single,
        }
        if tweak_id:
            entry["id"] = tweak_id
        if usable:
            entry["pl"] = True
        if cw_area:
            entry["cw"] = cw_area
        if en_name:
            entry["en"] = en_name
        if zh_name:
            entry["zh"] = zh_name
        if is_plus != 0:
            entry["ip"] = is_plus
        if quality:
            entry["q"] = quality
        if slot_parts:
            entry["p"] = [[int(sp["ItemPartPreset"]), int(sp["Slot"])] for sp in slot_parts if "ItemPartPreset" in sp and "Slot" in sp]

        items[key] = entry

    payload = {
        "version": "2.5",
        "source": "CyberCAT-SimpleGUI + WolvenKit tweakdbstr + Official macOS Patch 2.5 zh-cn/en-us",
        "items": items,
    }

    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(payload, f, ensure_ascii=False, separators=(",", ":"))

    size_kb = os.path.getsize(out_path) / 1024.0
    print(f"Wrote {len(items)} items (id={id_matched}, en={len(en_names)}, zh={zh_matched}, playerUsable={player_usable_count}) to {out_path} ({size_kb:.1f} KB)")


if __name__ == "__main__":
    main()

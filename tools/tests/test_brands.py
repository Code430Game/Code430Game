"""Shop sign brands (add-shop-signs 2.1, 2.3): the base brands file and the validator's rules."""

import json
from pathlib import Path

from pack_tools.validate import REPO_ROOT, contrast_ratio, validate_pack, validate_root

BASE_DIR = REPO_ROOT / "game" / "content" / "base"
BASE_BRANDS = json.loads((BASE_DIR / "brands.v0.json").read_text(encoding="utf-8"))
STOREFRONT_SCHEMA = json.loads(
    (REPO_ROOT / "docs" / "pack-format" / "storefronts.schema.v0.json").read_text(encoding="utf-8")
)
CATEGORIES = STOREFRONT_SCHEMA["properties"]["bays"]["items"]["properties"]["category"]["enum"]
TONES = ["clean", "gritty", "dystopia", "fallback"]

MANIFEST = {
    "schema_version": 1,
    "id": "test.brands",
    "name": "Test brands",
    "version": "1.0.0",
    "type": "story",
    "engine_api": 0,
    "license": "CC-BY-SA-4.0",
    "attribution": ["Test by tests"],
    "supported_modes": ["clean", "gritty", "dystopia"],
    "max_descriptors": {},
    "content": [{"type": "brands", "path": "brands.v0.json"}],
    "story": {"map": "code430.ottawa-centretown"},
    "dependencies": [{"id": "code430.ottawa-centretown", "version": "^0.1"}],
}


def _brand(bid: str = "test.brand", **extra) -> dict:
    brand = {
        "id": bid,
        "kind": "set",
        "category": "cafe",
        "icon": "cup",
        "style": {"bg": "#000000", "fg": "#ffffff", "form": "fascia", "font": "bold"},
        "variants": {"fallback": {"name": "TEST CAFE", "slogan": "Coffee."}},
    }
    brand.update(extra)
    return brand


def _errors(tmp_path: Path, brands: dict) -> list[str]:
    pack = tmp_path / "p"
    pack.mkdir()
    (pack / "pack.json").write_text(json.dumps(MANIFEST), encoding="utf-8")
    (pack / "brands.v0.json").write_text(json.dumps(brands), encoding="utf-8")
    reports = validate_root(tmp_path)
    assert len(reports) == 1
    return reports[0].errors


def test_base_pack_validates() -> None:
    report = validate_pack(BASE_DIR)
    assert report.errors == []
    assert report.warnings == []


def test_every_base_brand_has_every_tone_and_a_unique_id() -> None:
    ids = [b["id"] for b in BASE_BRANDS["brands"]]
    assert len(ids) == len(set(ids))
    for brand in BASE_BRANDS["brands"]:
        assert sorted(brand["variants"]) == sorted(TONES), brand["id"]
        assert all(v.get("slogan") for v in brand["variants"].values()), brand["id"]


def test_palette_and_brand_styles_are_readable() -> None:
    pairs = [tuple(p) for p in BASE_BRANDS["palette"]]
    pairs += [(b["style"]["bg"], b["style"]["fg"]) for b in BASE_BRANDS["brands"]]
    assert len(BASE_BRANDS["palette"]) >= 16
    assert all(contrast_ratio(bg, fg) >= 4.5 for bg, fg in pairs)


def test_mad_lib_words_cover_every_storefront_category_in_every_tone() -> None:
    words = BASE_BRANDS["madlib"]["words"]
    assert sorted(words) == sorted(CATEGORIES)
    for category, by_tone in words.items():
        assert sorted(by_tone) == sorted(TONES), category


def test_common_ottawa_chains_have_a_parody_and_each_chain_only_one() -> None:
    # The chains that show up most in the Ottawa packs' storefronts (Wikidata ids).
    common = {
        "Q175106",
        "Q37158",
        "Q244457",
        "Q38076",
        "Q1820137",
        "Q451476",
        "Q1080670",
        "Q845263",
    }
    chains = [c for b in BASE_BRANDS["brands"] for c in b.get("chains", [])]
    assert common <= set(chains)
    assert len(chains) == len(set(chains))


def test_set_brands_cover_the_common_categories() -> None:
    sets: dict[str, int] = {}
    for brand in BASE_BRANDS["brands"]:
        if brand["kind"] == "set":
            sets[brand["category"]] = sets.get(brand["category"], 0) + 1
    common = [
        "restaurant",
        "fast_food",
        "cafe",
        "bar",
        "bakery",
        "convenience",
        "grocery",
        "hair_beauty",
        "clothes",
        "auto",
        "books_gifts",
        "health",
    ]
    assert all(sets.get(c, 0) >= 3 for c in common), sets


def test_low_contrast_style_is_an_error(tmp_path: Path) -> None:
    grey = _brand(style={"bg": "#777777", "fg": "#888888", "form": "fascia", "font": "bold"})
    errors = _errors(tmp_path, {"brands": [grey]})
    assert any("contrast" in e and "test.brand" in e for e in errors)


def test_low_contrast_tone_colours_are_an_error(tmp_path: Path) -> None:
    brand = _brand(variants={"fallback": {"name": "X", "bg": "#ffffff", "fg": "#eeeeee"}})
    assert any("test.brand/fallback" in e for e in _errors(tmp_path, {"brands": [brand]}))


def test_parody_needs_its_chains(tmp_path: Path) -> None:
    errors = _errors(tmp_path, {"brands": [_brand(kind="parody")]})
    assert any("needs the chains" in e for e in errors)


def test_variant_beyond_the_packs_limits_is_an_error(tmp_path: Path) -> None:
    brand = _brand(
        variants={
            "fallback": {"name": "X"},
            "clean": {"name": "X", "descriptors": {"profanity": "strong"}},
        }
    )
    assert any(
        "exceed what mode 'clean' allows" in e for e in _errors(tmp_path, {"brands": [brand]})
    )


def test_a_pack_may_ship_only_brands(tmp_path: Path) -> None:
    override = _brand("base.pucks", kind="parody", chains=["Q175106"])
    assert _errors(tmp_path, {"brands": [override]}) == []


def test_name_field_is_capped_for_the_sign(tmp_path: Path) -> None:
    brand = _brand(variants={"fallback": {"name": "X" * 25}})
    assert _errors(tmp_path, {"brands": [brand]})

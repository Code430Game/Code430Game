"""Choose a facade from authored overrides, OSM tags, use and street context.

POI centres are joined to the smallest footprint covering them, including its boundary.
The entrance and its storefront face provide the street evidence after openings are placed.
"""

from __future__ import annotations

import re
import zlib
from collections import defaultdict
from typing import TYPE_CHECKING

from shapely import STRtree
from shapely.geometry import Point, Polygon

from osm_import.buildings import SHOPFRONT_AMENITIES, Building, BuildingsResult
from osm_import.houses import HOUSE_KINDS

if TYPE_CHECKING:
    from osm_import.projection import Projector
    from osm_import.storefronts import Bay

STYLES = (
    "brick_row",
    "stone_heritage",
    "apartment_block",
    "office_glass",
    "office_precast",
    "institutional",
    "industrial",
    "house",
)
SOURCES = ("tag", "use", "place", "override", "default")
APARTMENTS = {"apartments", "residential", "dormitory"}
OFFICES = {"office", "commercial"}
CIVIC = {
    "cathedral",
    "church",
    "chapel",
    "mosque",
    "synagogue",
    "temple",
    "place_of_worship",
    "school",
    "kindergarten",
    "college",
    "university",
    "hospital",
    "clinic",
    "government",
    "civic",
    "public",
    "townhall",
    "courthouse",
    "community_centre",
    "social_facility",
    "library",
    "post_office",
    "police",
    "fire_station",
}
INDUSTRIAL = {"industrial", "warehouse", "factory", "garage", "garages", "shed"}
OUTBUILDINGS = {"garage", "garages", "shed"}
GENERIC_KINDS = {"", "yes"}
RESIDENTIAL_STREETS = {"residential", "living_street", "unclassified"}
MAIN_STREETS = {"primary", "secondary", "tertiary"}
SHOP_STREETS = MAIN_STREETS | {"trunk", "pedestrian"}
TOWER_M = 30.0
TOWER_LEVELS = 10
MIDRISE_M = 12.0
MIDRISE_LEVELS = 4
LOW_BUILDING_M = 9.0
LOW_BUILDING_LEVELS = 3
TINY_FOOTPRINT_M2 = 30.0
SMALL_FOOTPRINT_M2 = 250.0
LARGE_FOOTPRINT_M2 = 1000.0
NO_VALUE = {"", "no", "false", "none", "0"}
NAMED_COLOURS = {
    "white": "#e6e6e0",
    "black": "#1f1f1f",
    "grey": "#8c8c8c",
    "gray": "#8c8c8c",
    "red": "#993329",
    "brown": "#735238",
    "beige": "#ccb894",
    "yellow": "#d9bf59",
    "blue": "#4d6b9e",
    "green": "#598061",
    "cream": "#e6d9b3",
    "tan": "#c2a880",
    "orange": "#ffa500",
    "purple": "#800080",
    "pink": "#ffc0cb",
    "silver": "#c0c0c0",
}


def _colour(value: str) -> str | None:
    text = value.strip().lower()
    if text in NAMED_COLOURS:
        return NAMED_COLOURS[text]
    hex_code = text.removeprefix("#")
    if re.fullmatch(r"[0-9a-f]{6}", hex_code):
        return "#" + hex_code
    if re.fullmatch(r"[0-9a-f]{3}", hex_code):
        return "#" + "".join(c * 2 for c in hex_code)
    return None


def _poi_use(tags: dict) -> str:
    if tags.get("amenity") in CIVIC or tags.get("office") in {
        "government",
        "educational_institution",
    }:
        return "institutional"
    if tags.get("office", "").lower() not in NO_VALUE:
        return "office"
    if (
        tags.get("shop", "").lower() not in NO_VALUE | {"vacant"}
        or tags.get("amenity") in SHOPFRONT_AMENITIES
    ):
        return "brick_row"
    return ""


def _frontage(b: Building, bays: list[Bay]) -> tuple[str, bool]:
    road_class = b.entrance_road_class
    if b.entrance is None or not bays:
        return road_class, False
    edge = b.entrance["edge"]
    ring = b.rings[0]
    wall = {ring[edge], ring[(edge + 1) % len(ring)]}
    for bay in bays:
        # Storefront faces are oriented independently of the footprint's ring order.
        if {bay.face.a, bay.face.b} == wall and bay.face.seg is not None:
            return road_class or bay.face.seg.road_class, True
    return road_class, False


def _shops(tall: bool, midrise: bool) -> str:
    """Shops below: a low row reads as brick_row; taller buildings keep their own style (the
    shader still draws the shopfront ground floor from the bays)."""
    if tall:
        return "office_glass"
    return "apartment_block" if midrise else "brick_row"


def _select_style(b: Building, area: float, bays: list[Bay], uses: set[str]) -> tuple[str, str]:
    tall = b.height_m >= TOWER_M or b.levels >= TOWER_LEVELS
    midrise = b.height_m >= MIDRISE_M or b.levels >= MIDRISE_LEVELS
    material = b.material.strip()
    if material == "brick":
        return ("apartment_block" if b.kind in APARTMENTS or midrise else "brick_row"), "tag"
    if material in {"stone", "sandstone", "limestone", "marble"}:
        return "stone_heritage", "tag"
    if material == "glass":
        return "office_glass", "tag"
    if material == "concrete":
        return ("apartment_block" if b.kind in APARTMENTS else "office_precast"), "tag"
    if material == "wood":
        return "house", "tag"
    if any(
        b.osm_tags.get(key, "").strip().lower() not in NO_VALUE for key in ("heritage", "historic")
    ):
        return "stone_heritage", "tag"

    if b.house is not None or b.kind in HOUSE_KINDS:
        return "house", "use"
    if b.kind in APARTMENTS:
        return "apartment_block", "use"
    if b.kind in CIVIC:
        return "institutional", "use"
    if b.kind in INDUSTRIAL:
        return "industrial", "use"
    if b.kind in OFFICES:
        return ("office_glass" if tall else "office_precast"), "use"
    if b.kind == "retail" and bays:
        return _shops(tall, midrise), "use"
    uses = uses | {_poi_use(b.osm_tags)}
    if "institutional" in uses:
        return "institutional", "use"
    if "office" in uses:
        return ("office_glass" if tall else "office_precast"), "use"
    if "brick_row" in uses:
        return _shops(tall, midrise), "use"

    road_class, frontage_bays = _frontage(b, bays)
    if frontage_bays and road_class in SHOP_STREETS:
        return _shops(tall, midrise), "place"
    if tall:
        return "office_glass", "place"

    low = b.height_m < LOW_BUILDING_M or 0 < b.levels <= LOW_BUILDING_LEVELS
    small = TINY_FOOTPRINT_M2 <= area < SMALL_FOOTPRINT_M2
    if b.kind in GENERIC_KINDS and low and area >= TINY_FOOTPRINT_M2:
        if small and road_class in RESIDENTIAL_STREETS:
            return "house", "place"
        if road_class in MAIN_STREETS:
            return ("house" if small else "apartment_block"), "place"
    if area >= LARGE_FOOTPRINT_M2:
        return ("apartment_block" if midrise else "industrial"), "place"
    if b.name:
        return "institutional", "place"
    if area < TINY_FOOTPRINT_M2 and not midrise:
        return "industrial", "place"
    return ("house" if low and small and not midrise else "apartment_block"), "default"


def build_facades(
    buildings: BuildingsResult,
    proj: Projector,
    bays: list[Bay],
    poi_elements: list[dict],
    overrides: dict,
) -> dict:
    """Set a facade for every building and return counts by style and source."""
    footprints = [Polygon(b.rings[0], b.rings[1:]) for b in buildings.buildings]
    footprint_index = STRtree(footprints)
    uses = defaultdict(set)
    for element in poi_elements:
        use = _poi_use(element.get("tags", {}))
        pos = element.get("center") or element
        if not use or pos.get("lat") is None or pos.get("lon") is None:
            continue
        point = Point(proj.to_local(pos["lat"], pos["lon"]))
        covering = footprint_index.query(point, predicate="covered_by")
        if len(covering):
            idx = min(covering, key=lambda i: (footprints[i].area, buildings.buildings[i].id))
            uses[idx].add(use)

    bays_by_building = defaultdict(list)
    for bay in bays:
        bays_by_building[bay.face.building].append(bay)
    styles = dict.fromkeys(STYLES, 0)
    sources = dict.fromkeys(SOURCES, 0)
    for idx, b in enumerate(buildings.buildings):
        colour = _colour(b.colour)
        if b.id in overrides:
            override = overrides[b.id]
            style, source = override["style"], "override"
            colour = override.get("colour", colour)
        else:
            area = footprints[idx].area
            style, source = _select_style(b, area, bays_by_building[b.id], uses[idx])
            if style == "brick_row":
                if b.kind in OUTBUILDINGS:
                    style, source = "industrial", "use"
                elif area < TINY_FOOTPRINT_M2:
                    style, source = "industrial", "place"
        b.facade = {
            "style": style,
            "source": source,
            "colour": colour,
            "variant": zlib.crc32(b.id.encode("utf-8")),
        }
        styles[style] += 1
        sources[source] += 1
    return {"facade_styles": styles, "facade_sources": sources}

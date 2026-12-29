"""Builds GuideFusion's walking maps (Maps/*.lua) from Shortest Path Forever's walking data.

    python tools/build_maps.py <shortest-path-forever checkout> [map ids]

Source: https://github.com/cjber/shortest-path-forever (GPL-3.0-or-later), walkable cells baked
from the game's own terrain. The result is derived data under the same licence.
Requires: pip install lupa numpy scipy

One tile is 533.33 yd wide, cut into 67 x 67 cells (about 8 yd). A node is a cell's base surface
(0..4488) or an extra floor above or below it (4489..). Binary layout before zlib and Base64:

    u16 floors, u16 links
    4489 x u8              extra floors per cell; the floor nodes follow in cell order
    (4489 + floors) x u8   surface of each node: 0 none, 1 ground, 2 water
    (4489 + floors) x u8   steps to the 8 neighbouring base surfaces, one bit per direction
    (4489 + floors) x u8   steps to the first floor of the 8 neighbouring cells, likewise
    links x                every other step: u16 node, u8 dx+128, u8 dy+128,
                           u8 layer (0 base, i the cell's i-th floor), u8 cost in yards (0: distance)
"""
from __future__ import annotations

import base64
import re
import struct
import sys
import zlib
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path
from typing import Any

import lupa.lua51 as lua51
import numpy as np
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components

OUTPUT = Path(__file__).resolve().parent.parent / "Maps"
TILE = 1600 / 3
DX = (1, -1, 0, 0, 1, 1, -1, -1)
DY = (0, 0, 1, -1, 1, -1, 1, -1)
DIRECTIONS = {step: d for d, step in enumerate(zip(DX, DY))}
MIN_REGION = 400       # nodes; smaller regions one cannot walk out of and back are roofs and ledges
MAX_STEP_COST = 30     # yards; dearer steps (deep drops, lifts) keep their own cost
LIFT_COST = 60         # yards a lift ride counts as
FILE_BYTES = 900_000   # the client reads several medium files more smoothly than one huge file

SETUP = """
Path = nil
function LOAD(source, name, ns) assert(loadstring(source, "@" .. name))("SPF", ns) end
C_EncodingUtil = { DecodeBase64 = function(s) return PY_BASE64(s) end,
    DecompressString = function(s) return PY_INFLATE(s) end }
Enum = { CompressionMethod = { Zlib = 1 } }
debugprofilestop = function() return 0 end
NS = { Docks = {}, Routes = {}, Links = {} }
setmetatable(NS, { __index = function(t, k) local v = setmetatable({}, { __index = function() return nil end }) rawset(t, k, v) return v end })
rawset(NS, "broken", false)
"""

EXPORT = """
function TILE_DATA(st, k)
    local G = NS.PathGrid
    local val = G.grid(st, k)
    if not val then return nil end
    local C2 = st.C * st.C
    local at, moves, links = st.at[k], st.moves[k], st.links[k]
    local classes, masks, cells, out = {}, {}, {}, {}
    for n = 1, C2 do classes[n], masks[n] = string.char(val[n]), string.char(moves[n] % 256) end
    local n = C2
    while at[n + 1] do
        cells[#cells + 1] = at[n + 1] .. "," .. val[n + 1]
        n = n + 1
    end
    for node = 0, n - 1 do
        local list = links[node + 1]
        if list then
            local gx = math.floor(k / st.ny) * st.C + math.floor((node < C2 and node or at[node + 1]) / st.C)
            local gy = k % st.ny * st.C + (node < C2 and node or at[node + 1]) % st.C
            for e = 1, #list do
                local entry = list[e]
                local dx, dy = entry % 16 - 8, math.floor(entry / 16) % 16 - 8
                local tx, ty = gx + dx, gy + dy
                if tx >= 0 and ty >= 0 and tx < st.GX and ty < st.GY then
                    local tk = math.floor(tx / st.C) * st.ny + math.floor(ty / st.C)
                    if G.grid(st, tk) then
                        local target = G.surface(st, tk, (tx % st.C) * st.C + ty % st.C,
                            math.floor(entry / 256) % 64 - 1, st.z[k][node + 1])
                        if target then
                            out[#out + 1] = node .. "," .. tk .. "," .. target .. "," .. math.floor(entry / 16384) % 2048
                        end
                    end
                end
            end
        end
    end
    return table.concat(classes), table.concat(masks), table.concat(cells, ";"), table.concat(out, ";")
end
function DOCKS(map)
    local out = {}
    for id, dock in pairs(NS.Docks) do
        if dock.map == map and dock.walk and dock.walk.z then
            out[#out + 1] = table.concat({ id, dock.site, dock.walk.x, dock.walk.y, dock.walk.z }, "|")
        end
    end
    return table.concat(out, "\\n")
end
"""


def open_source(root: Path, map_id: int) -> Any:
    lua = lua51.LuaRuntime(encoding="latin-1")
    g = lua.globals()
    g.PY_BASE64 = lambda s: base64.b64decode(s).decode("latin-1")
    g.PY_INFLATE = lambda s: zlib.decompress(s.encode("latin-1")).decode("latin-1")
    lua.execute(SETUP)
    parts = sorted((root / "Nav").glob(f"Nav{map_id}_*.lua"))
    for path in [root / f"Nav/Nav{map_id}.lua", *parts, root / "Data/Transports.lua", root / "Routing/PathGrid.lua"]:
        g.LOAD(path.read_bytes().decode("latin-1"), path.name, g.NS)
    lua.execute(EXPORT)
    return lua


def build(root: Path, map_id: int) -> str:
    lua = open_source(root, map_id)
    g = lua.globals()
    st = lua.eval(f"NS.PathGrid.State({map_id})")
    data = lua.eval(f"ShortestPathForeverPathData[{map_id}]")
    size, nx, ny = int(data.cells), int(data.nx), int(data.ny)
    c2 = size * size

    classes: dict[int, np.ndarray] = {}
    masks: dict[int, np.ndarray] = {}
    floors: dict[int, list[tuple[int, int]]] = {}
    links: dict[int, list[tuple[int, int, int, int]]] = {}
    for k in range(nx * ny):
        tile = g.TILE_DATA(st, k)
        if tile is None:
            continue
        cls, mask, cells, out = (part.encode("latin-1") for part in tile)
        classes[k] = np.frombuffer(cls, np.uint8).copy()
        masks[k] = np.frombuffer(mask, np.uint8).copy()
        floors[k] = [tuple(map(int, f.split(b","))) for f in cells.split(b";") if f]
        links[k] = [tuple(map(int, e.split(b","))) for e in out.split(b";") if e]

    # Lifts: join the boarding points of one site.
    sites: dict[str, list[tuple[int, int]]] = {}
    for line in sorted(filter(None, g.DOCKS(map_id).split("\n"))):
        _, site, x, y, z = line.split("|")
        k, cell = lua.eval("NS.PathGrid.locate")(st, float(x), float(y))
        node = lua.eval("function(st,k,c,z) return (NS.PathGrid.standing(st,k,c,z)) end")(st, k, cell, float(z))
        if node is None:
            print(f"  map {map_id}: no ground at {site}")
            continue
        sites.setdefault(site, []).append((int(k), int(node)))
    lifts = 0
    for stops in sites.values():
        for a, b in zip(stops, stops[1:]):
            links[a[0]].append((a[1], *b, LIFT_COST))
            links[b[0]].append((b[1], *a, LIFT_COST))
            lifts += 1

    # Global node numbers for the region search.
    offset, total = {}, 0
    for k in sorted(classes):
        offset[k] = total
        total += c2 + len(floors[k])
    local = np.arange(c2)
    cx, cy = local // size, local % size
    sources, targets = [], []
    for k, mask in masks.items():
        for d in range(8):
            chosen = np.nonzero((mask >> d) & 1)[0]
            x, y = cx[chosen] + DX[d] + (k // ny) * size, cy[chosen] + DY[d] + (k % ny) * size
            tiles = (x // size) * ny + y // size
            cell = (x % size) * size + y % size
            valid = np.zeros(len(chosen), bool)
            goal = np.zeros(len(chosen), np.int64)
            for t in np.unique(tiles):
                if int(t) in classes:
                    here = tiles == t
                    valid[here] = classes[int(t)][cell[here]] != 0
                    goal[here] = offset[int(t)] + cell[here]
            mask[chosen[~valid]] &= np.uint8(~(1 << d) & 255)
            sources.append(offset[k] + chosen[valid])
            targets.append(goal[valid])
    for k, items in links.items():
        if items:
            array = np.array(items, np.int64)
            sources.append(offset[k] + array[:, 0])
            targets.append(np.array([offset[int(t)] for t in array[:, 1]]) + array[:, 2])
    a, b = np.concatenate(sources), np.concatenate(targets)
    _, region = connected_components(coo_matrix((np.ones(len(a), np.int8), (a, b)), (total, total)),
                                     directed=True, connection="strong")
    sizes = np.bincount(region)
    keep = sizes[region] >= MIN_REGION
    exists = np.concatenate([np.concatenate([classes[k], [f[1] for f in floors[k]]]) for k in sorted(classes)]) != 0

    # New layer numbers after pruning.
    layer_of: dict[int, dict[int, int]] = {}
    kept_floors: dict[int, list[int]] = {}
    for k in classes:
        layer_of[k], kept_floors[k] = {}, []
        per_cell: dict[int, int] = {}
        for i, (cell, _) in enumerate(floors[k]):
            if keep[offset[k] + c2 + i]:
                per_cell[cell] = per_cell.get(cell, 0) + 1
                layer_of[k][c2 + i] = per_cell[cell]
                kept_floors[k].append(c2 + i)

    def position(k: int, node: int) -> tuple[int, int]:
        cell = node if node < c2 else floors[k][node - c2][0]
        return (k // ny) * size + cell // size, (k % ny) * size + cell % size

    entries: list[str] = []
    for k in sorted(classes):
        base_keep = keep[offset[k]:offset[k] + c2]
        cls, mask = classes[k], masks[k]
        cls[~base_keep] = 0
        mask[~base_keep] = 0
    for k in sorted(classes):
        cls, mask = classes[k], masks[k]
        if not cls.any() and not kept_floors[k]:
            continue
        for d in range(8):
            chosen = np.nonzero((mask >> d) & 1)[0]
            for n in chosen[_blocked(chosen, d, k, cx, cy, size, ny, classes)]:
                mask[n] &= ~(1 << d) & 255
        number = {node: c2 + i for i, node in enumerate(kept_floors[k])}
        count = c2 + len(number)
        to_base, to_floor, surfaces = bytearray(count), bytearray(count), bytearray(count)
        to_base[:c2], surfaces[:c2] = mask.tobytes(), cls.tobytes()
        per_cell = bytearray(c2)
        for node, new in number.items():
            cell, surface = floors[k][node - c2]
            surfaces[new] = surface
            per_cell[cell] += 1
        others = set()
        for node, t, target, cost in links[k]:
            if not (keep[offset[k] + node] and keep[offset[t] + target]):
                continue
            (x, y), (tx, ty) = position(k, node), position(t, target)
            step, source_node = (tx - x, ty - y), number.get(node, node)
            layer = 0 if target < c2 else layer_of[t][target]
            if step in DIRECTIONS and layer <= 1 and cost <= MAX_STEP_COST:
                (to_floor if layer else to_base)[source_node] |= 1 << DIRECTIONS[step]
            else:
                assert max(map(abs, step)) < 128
                others.add((source_node, step[0] + 128, step[1] + 128, layer, min(cost, 255)))
        raw = struct.pack("<HH", len(number), len(others)) + bytes(per_cell + surfaces + to_base + to_floor)
        raw += b"".join(struct.pack("<HBBBB", *link) for link in sorted(others))
        entries.append(f'tiles[{k}]="{base64.b64encode(zlib.compress(raw, 9)).decode()}"\n')

    source = re.search(r"-- Source: ([^,]+)", (root / f"Nav/Nav{map_id}.lua").read_text(encoding="utf-8")).group(1)
    write(map_id, source, f"size = {size}, nx = {nx}, ny = {ny}, x0 = {data.cx0 * TILE!r}, y0 = {data.cy0 * TILE!r}", entries)
    return (f"map {map_id}: {len(entries)} tiles, {int((keep & exists).sum())} nodes kept, "
            f"{int((~keep & exists).sum())} dropped, {lifts} lifts, {sum(map(len, entries)) / 1e6:.1f} MB")


def _blocked(chosen: np.ndarray, d: int, k: int, cx: np.ndarray, cy: np.ndarray, size: int, ny: int,
             classes: dict[int, np.ndarray]) -> np.ndarray:
    """Steps whose target was pruned."""
    x, y = cx[chosen] + DX[d] + (k // ny) * size, cy[chosen] + DY[d] + (k % ny) * size
    tiles, cell = (x // size) * ny + y // size, (x % size) * size + y % size
    blocked = np.ones(len(chosen), bool)
    for t in np.unique(tiles):
        if int(t) in classes:
            here = tiles == t
            blocked[here] = classes[int(t)][cell[here]] == 0
    return blocked


def write(map_id: int, source: str, header: str, entries: list[str]) -> None:
    for old in OUTPUT.glob(f"Map{map_id}_*.lua"):
        old.unlink()
    intro = ("-- Generated by tools/build_maps.py, do not edit. Licence: GPL-3.0-or-later (Maps/LICENSE.txt).\n"
             f"-- Derived from Shortest Path Forever by Cillian Berragan and contributors; source: {source}.\n"
             "local _, ns = ...\n")
    part, length, index = [], 0, 1
    first = f"ns.Maps = ns.Maps or {{}}\nns.Maps[{map_id}] = {{ {header}, tiles = {{}} }}\n"

    def flush() -> None:
        nonlocal part, length, index
        body = intro + (first if index == 1 else "") + f"local tiles = ns.Maps[{map_id}].tiles\n" + "".join(part)
        (OUTPUT / f"Map{map_id}_{index}.lua").write_text(body, encoding="utf-8", newline="\n")
        part, length, index = [], 0, index + 1

    for entry in entries:
        if length + len(entry) > FILE_BYTES and part:
            flush()
        part.append(entry)
        length += len(entry)
    flush()


if __name__ == "__main__":
    checkout = Path(sys.argv[1])
    maps = [int(value) for value in sys.argv[2:]] or [0, 1, 2991]
    with ProcessPoolExecutor(max_workers=3) as pool:
        for line in pool.map(build, [checkout] * len(maps), maps):
            print(line, flush=True)

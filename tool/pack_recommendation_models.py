"""Pack normalized simulation parameters. Does not access game files."""
import argparse
import hashlib
import json
import pathlib
import struct

def pack(data):
    out = bytearray(b"AXM1" + struct.pack("<I", len(data)))
    positions = {}
    pos = 0
    while pos < len(data):
        flag_at = len(out)
        out.append(0)
        flags = 0
        for bit in range(8):
            if pos >= len(data):
                break
            key = data[pos:pos+3]
            previous = positions.get(key, -1)
            size = 0
            distance = pos - previous
            if len(key) == 3 and previous >= 0 and 0 < distance <= 65535:
                while size < 258 and pos + size < len(data) and data[previous + size] == data[pos + size]:
                    size += 1
            if size >= 3:
                flags |= 1 << bit
                out.extend((distance & 255, distance >> 8, size - 3))
                end = pos + size
            else:
                out.append(data[pos])
                end = pos + 1
            while pos < end:
                if pos + 3 <= len(data):
                    positions[data[pos:pos+3]] = pos
                pos += 1
        out[flag_at] = flags
    return bytes(out)

def normalize_identifiers(value):
    # Source paths used only as equality keys become opaque, stable IDs.
    if isinstance(value, str) and value.startswith('/Game/'):
        return 'effect_' + hashlib.sha256(value.encode()).hexdigest()[:24]
    if isinstance(value, list):
        return [normalize_identifiers(v) for v in value]
    if isinstance(value, dict):
        return {normalize_identifiers(k): normalize_identifiers(v) for k, v in value.items()}
    return value

def main():
 parser = argparse.ArgumentParser()
 parser.add_argument("source", type=pathlib.Path)
 parser.add_argument("destination", type=pathlib.Path)
 args = parser.parse_args()
 args.destination.mkdir(parents=True, exist_ok=True)
 for path in sorted(args.source.glob("g[12]_*.json")):
    data = json.loads(path.read_text())
    data.pop("planGaps", None)
    for ability in data.get("abilities", []):
        if "damageType" in ability:
            ability["damageType"] = ability["damageType"].split("/")[-1]
    if "plans" in data:
        sets, indices = [], {}
        for plan in data["plans"]:
            rolls = plan.pop("rolls", None)
            if rolls is not None:
                key = json.dumps(rolls, sort_keys=True, separators=(",", ":"))
                if key not in indices:
                    indices[key] = len(sets)
                    sets.append(rolls)
                plan["rollSet"] = indices[key]
        data["rollSets"] = sets
    raw = json.dumps(normalize_identifiers(data), separators=(",", ":"), ensure_ascii=False).encode()
    (args.destination / (path.stem + ".axm")).write_bytes(pack(raw))
 for path in args.source.glob("constants*.json"):
    (args.destination / path.name).write_bytes(path.read_bytes())

if __name__ == '__main__':
 main()

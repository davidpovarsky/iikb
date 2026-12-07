"""Pack a UTF-8 ranked context TSV into HXC1; never download or retain user input."""
import pathlib, struct, sys
source, destination = map(pathlib.Path, sys.argv[1:3])
rows = {}
for line in source.read_text().splitlines():
    f = line.split("\t")
    if len(f) > 1: rows[f[0]] = f[1:]
data = bytearray(); offsets = [0]
for key, choices in sorted(rows.items(), key=lambda x: x[0].encode()):
    data.extend("\t".join([key, *choices]).encode())
    offsets.append(len(data))
destination.write_bytes(b"HXC1" + struct.pack("<I", len(rows)) + struct.pack("<" + "I" * len(offsets), *offsets) + data)

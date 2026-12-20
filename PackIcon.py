"""Bundle the ten pre-rendered PNG representations in Apple's ICNS format."""
from pathlib import Path
import struct

def chunk(tag, data):
    return struct.pack('>4sI', tag.encode('ascii'), 8+len(data)) + data

base = Path('build/Cove.iconset')
parts = []
for size, tags in [(16, ('icp4','ic11')), (32, ('icp5','ic12')), (128, ('ic07','ic13')),
                   (256, ('ic08','ic14')), (512, ('ic09','ic10'))]:
    for tag, suffix in zip(tags, ('','@2x')):
        png = (base / f'icon_{size}x{size}{suffix}.png').read_bytes()
        parts.append(chunk(tag, png))
Path('build/Cove.app/Contents/Resources/Cove.icns').write_bytes(chunk('icns', b''.join(parts)))

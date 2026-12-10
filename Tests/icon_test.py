"""Verify the built macOS bundle's actual icon, with stdlib only."""
import pathlib
import plistlib
import struct

root = pathlib.Path(__file__).resolve().parents[1]
bundle = root / 'dist' / 'Apply Pocket.app' / 'Contents'
info = plistlib.loads((bundle / 'Info.plist').read_bytes())
assert info.get('CFBundleIconFile') == 'AppIcon', 'Bundle must declare AppIcon'
data = (bundle / 'Resources' / 'AppIcon.icns').read_bytes()
assert data[:4] == b'icns', 'Native ICNS header required'
assert struct.unpack('>I', data[4:8])[0] == len(data), 'ICNS length must match'
frames = set()
offset = 8
while offset < len(data):
    kind, length = struct.unpack('>4sI', data[offset:offset+8])
    assert length >= 8
    frames.add(kind)
    offset += length
assert offset == len(data)
assert {b'ic07', b'ic08', b'ic09', b'ic10'}.issubset(frames), frames
# iconutil may emit legacy small-icon chunks or modern PNG chunks.
assert frames.intersection({b'ic04', b'icp4'}), 'Missing 16px icon'
assert frames.intersection({b'ic05', b'icp5'}), 'Missing 32px icon'
print('PASS: bundle icon declared, valid native ICNS, 16–1024px representations')

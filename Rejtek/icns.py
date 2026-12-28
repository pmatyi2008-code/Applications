import struct,pathlib
def chunk(name,data):return name.encode()+struct.pack('>I',len(data)+8)+data
data=b''
for size,kind in zip([16,32,128,256,512],['icp4','icp5','ic07','ic08','ic09']):
    for suffix,k in [('',kind),('@2x',{'icp4':'ic11','icp5':'ic12','ic07':'ic13','ic08':'ic14','ic09':'ic10'}[kind])]:
        data+=chunk(k,pathlib.Path(f'build/Rejtek.iconset/icon_{size}x{size}{suffix}.png').read_bytes())
pathlib.Path('build/volume/Rejtek.app/Contents/Resources/Rejtek.icns').write_bytes(chunk('icns',data))

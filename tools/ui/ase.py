"""Minimal Aseprite (.ase/.aseprite) reader: layers, cels (raw/compressed/linked), RGBA/indexed/gray."""
import struct, zlib, sys, os, json
from PIL import Image

def read(path):
    b = open(path, 'rb').read()
    size, magic, nframes, W, H, depth = struct.unpack_from('<IHHHHH', b, 0)
    assert magic == 0xA5E0, hex(magic)
    trans = b[28]
    off = 128
    layers, frames, palette, tags = [], [], {}, []
    for fi in range(nframes):
        fsize, fmagic, oldc, dur = struct.unpack_from('<IHHH', b, off)
        newc = struct.unpack_from('<I', b, off + 12)[0]
        nch = newc or oldc
        p = off + 16
        cels = {}
        for _ in range(nch):
            csize, ctype = struct.unpack_from('<IH', b, p)
            d = p + 6
            if ctype == 0x2004:
                flags, ltype, child, _, _, blend, opac = struct.unpack_from('<HHHHHHB', b, d)
                nl = struct.unpack_from('<H', b, d + 16)[0]
                name = b[d + 18:d + 18 + nl].decode('utf-8', 'replace')
                layers.append(dict(name=name, flags=flags, type=ltype, child=child, opacity=opac, visible=bool(flags & 1)))
            elif ctype == 0x2005:
                li, x, y, op, ct, z = struct.unpack_from('<HhhBHh', b, d)
                q = d + 16
                if ct in (0, 2):
                    w, h = struct.unpack_from('<HH', b, q)
                    raw = b[q + 4:p + csize]
                    if ct == 2:
                        raw = zlib.decompress(raw)
                    cels[li] = dict(x=x, y=y, w=w, h=h, data=raw, op=op)
                elif ct == 1:
                    cels[li] = dict(link=struct.unpack_from('<H', b, q)[0])
            elif ctype == 0x2019:
                n, first, last = struct.unpack_from('<III', b, d)
                q = d + 20
                for i in range(first, last + 1):
                    fl, r, g, bb, a = struct.unpack_from('<HBBBB', b, q)
                    q += 6
                    if fl & 1:
                        q += 2 + struct.unpack_from('<H', b, q)[0]
                    palette[i] = (r, g, bb, a)
            elif ctype == 0x2018:
                nt = struct.unpack_from('<H', b, d)[0]
                q = d + 10
                for _ in range(nt):
                    a0, a1 = struct.unpack_from('<HH', b, q)
                    nl = struct.unpack_from('<H', b, q + 17)[0]
                    tags.append(dict(name=b[q + 19:q + 19 + nl].decode(), frm=a0, to=a1))
                    q += 19 + nl
            p += csize
        frames.append(dict(cels=cels, dur=dur))
        off += fsize
    return dict(W=W, H=H, depth=depth, trans=trans, layers=layers, frames=frames, palette=palette, tags=tags)

def cel_image(doc, cel):
    w, h, d = cel['w'], cel['h'], cel['data']
    if doc['depth'] == 32:
        return Image.frombytes('RGBA', (w, h), d[:w * h * 4])
    if doc['depth'] == 16:
        im = Image.frombytes('LA', (w, h), d[:w * h * 2]); return im.convert('RGBA')
    im = Image.new('RGBA', (w, h))
    px = [doc['palette'].get(i, (0, 0, 0, 0)) if i != doc['trans'] else (0, 0, 0, 0) for i in d[:w * h]]
    im.putdata(px); return im

def resolve(doc, fi, li):
    c = doc['frames'][fi]['cels'].get(li)
    while c is not None and 'link' in c:
        c = doc['frames'][c['link']]['cels'].get(li)
    return c

if __name__ == '__main__':
    doc = read(sys.argv[1]); out = sys.argv[2]
    os.makedirs(out, exist_ok=True)
    print('size', doc['W'], doc['H'], 'depth', doc['depth'], 'frames', len(doc['frames']), 'tags', doc['tags'])
    for i, L in enumerate(doc['layers']):
        print('layer', i, L['name'], 'type', L['type'], 'child', L['child'], 'visible', L['visible'])
    for fi in range(len(doc['frames'])):
        comp = Image.new('RGBA', (doc['W'], doc['H']))
        for li, L in enumerate(doc['layers']):
            c = resolve(doc, fi, li)
            if c is None or L['type'] != 0:
                continue
            im = cel_image(doc, c)
            layer_img = Image.new('RGBA', (doc['W'], doc['H'])); layer_img.alpha_composite(im, (max(c['x'],0), max(c['y'],0)))
            layer_img.save(os.path.join(out, 'f%02d_l%02d_%s.png' % (fi, li, ''.join(ch if ch.isalnum() else '_' for ch in L['name']))))
            if L['visible']:
                comp.alpha_composite(im, (max(c['x'],0), max(c['y'],0)))
        comp.save(os.path.join(out, 'frame_%02d.png' % fi))

"""Map a local fast-start MP4's complete audio/video chunks to decode deadlines.

Read only the header of a local prefix. No network or player dependencies.
"""
import json
import struct
import sys
from pathlib import Path


def uint(data, at, size=4):
    if at + size > len(data):
        raise ValueError("short field")
    return int.from_bytes(data[at:at+size], 'big')


def boxes(data):
    off = 0
    while off < len(data):
        n, kind = struct.unpack_from('>I4s', data, off)
        header = 8
        if n == 1:
            n, header = uint(data, off+8, 8), 16
        if n < header or off+n > len(data):
            raise ValueError('incomplete box')
        yield kind, data[off+header:off+n]
        off += n


def chunks(track):
    media = dict(boxes(track))[b'mdia']
    md = dict(boxes(media))
    if md[b'hdlr'][8:12] not in (b'vide', b'soun'):
        return
    hdr = md[b'mdhd']
    scale = uint(hdr, 20 if hdr[0] else 12)
    table = dict(boxes(dict(boxes(md[b'minf']))[b'stbl']))
    wide = b'co64' in table
    offsets = table[b'co64' if wide else b'stco']
    mapping = list(struct.iter_unpack('>III', table[b'stsc'][8:]))
    times = iter(struct.iter_unpack('>II', table[b'stts'][8:]))
    sizes = table[b'stsz']
    fixed = uint(sizes, 4)
    sample = run = ticks = remaining = 0
    for i, (pos,) in enumerate(struct.iter_unpack('>Q' if wide else '>I', offsets[8:]), 1):
        while run+1 < len(mapping) and mapping[run+1][0] <= i:
            run += 1
        start = ticks / scale
        for _ in range(mapping[run][1]):
            if remaining == 0:
                remaining, delta = next(times)
            remaining -= 1
            ticks += delta
            pos += fixed or uint(sizes, 12+sample*4)
            sample += 1
        yield pos, start
    if sample != uint(sizes, 8):
        raise ValueError('sample count mismatch')


def index(data, total, step, duration):
    moov = next(b for k,b in boxes(memoryview(data)) if k == b'moov')
    result = [duration] * ((total+step-1)//step+1)
    for kind, track in boxes(moov):
        if kind == b'trak':
            for end, start in chunks(track):
                if end > total or end <= 0:
                    raise ValueError('invalid media offset')
                j = (end-1)//step
                result[j] = min(result[j],start)
    if result[-2] >= duration or min(result) != 0:
        raise ValueError('incomplete timeline')
    for i in range(len(result)-2,-1,-1):
        result[i] = min(result[i],result[i+1])
    return result


if __name__ == '__main__':
    folder, total, size, duration, count = sys.argv[1:]
    size = int(size)
    prefix = b''.join((Path(folder)/f'{i*size}.part').read_bytes() for i in range(int(count)))
    print(json.dumps(index(prefix,int(total),size,float(duration))))

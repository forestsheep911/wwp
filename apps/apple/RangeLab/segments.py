"""Synthetic per-lane sensitivity test. No network or transfer code."""
from heapq import heappush, heappop
from statistics import median
from pathlib import Path
from random import Random
from reserve import timeline, evaluate
import sys


def model(size, seed, rolling, stream, count, setup=.35, slow=True):
    """Four simulated lanes. Tick = 256 KiB. First 8 MiB stay in 1 MiB requests."""
    rng = Random(seed)
    # Use the same lane speed history for every request-size choice.
    profiles = [[rng.uniform(.065, .15) for _ in range(4)] for _ in range(600)]
    if slow:
        for start in range(4, 600, 9):
            lane = rng.randrange(4)
            for row in profiles[start:start+3]:
                row[lane] = .008
    available = [(0., i) for i in range(4)]
    arrival = []
    requests = 0
    while len(arrival) < count:
        t, lane = heappop(available)
        if not rolling and requests % 4 == 0:
            t = max([t] + [v for v, _ in available])
            available = sorted((t, k) for _, k in available)
        # Limit speculation to 32 MiB past the earliest hole.
        if len(arrival) >= 128:
            t = max(t, max(arrival[:len(arrival)-127]))
        t += setup
        n = min(4 if len(arrival) < 32 else size*4, count-len(arrival))
        for _ in range(n):
            left = .25
            while left > 1e-9:
                i = int(t // 15)
                speed = profiles[i][lane]
                seconds = min(left/speed, (i+1)*15-t)
                t += seconds
                left -= seconds*speed
            arrival.append(t)
        if not stream:
            arrival[-n:] = [t]*n
        heappush(available, (t, lane))
        requests += 1
    ready = 0.
    for t in arrival:
        ready = max(ready,t)
        yield 1,ready


def trial(deadlines, size, seed, rolling, stream, slow):
    events = list(model(size,seed,rolling,stream,4*300,slow=slow))
    wait, deficit = evaluate(events,deadlines,30,600,45)
    return wait, max(0,deficit-wait), events[-1][1]


if __name__ == '__main__':
    _, deadlines = timeline(Path(sys.argv[1]),Path(sys.argv[2]))
    assert deadlines[1199] > 600
    print('slow rolling stream MiB median_wait median_stall worst_stall median_300MiB_s')
    for slow in (False,True):
        for rolling, stream in [(False,False),(True,False),(True,True)]:
            for size in (1,2,4,8):
                wait, stall, done = zip(*(trial(deadlines,size,s,rolling,stream,slow) for s in range(20)))
                print(int(slow),int(rolling),int(stream),size,
                      *[round(x,1) for x in (median(wait),median(stall),max(stall),median(done))])

"""Offline only. ffprobe -show_entries packet=dts_time,size,pos -of csv=p=0."""
import argparse
import bisect
from pathlib import Path

MIB = 1 << 20


def timeline(packets, log):
    batches = []
    for line in log.read_text().splitlines():
        if line.startswith('206 '):
            _, count, _, lanes, _, speed, _, elapsed = line.split()
            if not batches:
                origin = float(elapsed) - int(lanes) / float(speed)
            batches.append((int(count), float(elapsed) - origin))
    if not batches:
        raise ValueError('No completed batches')
    # Earliest decode deadline in each 256 KiB interval. Include audio and video.
    deadlines = [float('inf')] * (4 * batches[-1][0])
    with packets.open() as src:
        for row in src:
            if not row.strip():
                continue
            dts, size, pos = row.split(',')[:3]
            index = (int(pos) + int(size) - 1) // (MIB // 4)
            if index < len(deadlines):
                deadlines[index] = min(deadlines[index], max(0, float(dts)))
    if not any(d < float('inf') for d in deadlines[-4:]):
        raise ValueError('Packet index does not cover trace')
    for i in range(len(deadlines)-2, -1, -1):
        deadlines[i] = min(deadlines[i], deadlines[i+1])
    return batches, deadlines


def evaluate(events, deadlines, target, horizon, cap):
    # Completed-batch timestamps only. No assumptions about partial arrivals.
    times = [t for n,t in events for _ in range(n)]
    goal = bisect.bisect_left(deadlines, target)
    if (not goal or goal > len(times) or goal >= len(deadlines) or
            deadlines[min(len(times), len(deadlines))-1] < horizon):
        raise ValueError('Insufficient trace')
    wait = min(times[goal-1], cap)
    deficit = max(t-d for t,d in zip(times,deadlines) if d < horizon)
    return wait, deficit


def grouped(batches, size):
    previous = 0
    for count, elapsed in batches:
        visible = count // size * size
        if visible > previous:
            yield (visible - previous)*4, elapsed
            previous = visible


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('packets', type=Path)
    parser.add_argument('log', type=Path)
    parser.add_argument('--horizon', type=float, default=2760)
    parser.add_argument('--cap', type=float, default=45)
    parser.add_argument('--schedule', type=Path)
    args = parser.parse_args()
    batches, deadlines = timeline(args.packets, args.log)
    print('target_s common_play_s stall_s (fixed arrivals rounded down to 1/2/4/8 MiB)')
    for target in (5,15,30,45,60,90,120,300):
        rows = [evaluate(grouped(batches, size),deadlines,target,args.horizon,args.cap)
                for size in (1,2,4,8)]
        print(target, round(rows[0][0],2),*[round(max(0,s-rows[0][0]),2) for _,s in rows])
    if args.schedule:
        args.schedule.write_text(''.join(f'{elapsed:.3f} {count*MIB} {deadlines[count*4]:.3f}\n'
            for count,elapsed in batches[:-1] if deadlines[count*4] <= args.horizon+30))

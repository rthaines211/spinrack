#!/usr/bin/env python3
"""How often LCS and its server wake the Mac, with the window open and closed.

A wake up out of idle is what costs battery while nothing happens. Takes about a
minute and a half. Nobody should be reading, and no scan should be going on.

  python3 tools/measure_wakeups.py <pid of LCS> <pid of LCS Server>

`pgrep -fl "LCS"` shows the pids: with a test copy beside the real LCS, take care
to pick the right two.
"""
import os, re, subprocess, sys, time

SECONDS = int(os.environ.get('LCS_SECONDS', 30))


def parse(out, pids):
    """{pid: (wake ups, energy impact, % CPU)} of the last sample in top's text."""
    found = {}
    for line in out.split('\n'):
        cells = line.split()
        if len(cells) == 4 and cells[0].rstrip('*-+') in pids:
            numbers = [float(re.sub(r'[^0-9.]', '', c) or 0) for c in cells[1:]]
            found[cells[0].rstrip('*-+')] = tuple(numbers)  # later samples win
    return found


def measure(what, pids):
    input(f'{what}, then press Return. ')
    time.sleep(5)  # what the click itself set off
    command = ['top', '-c', 'd', '-l', '2', '-s', str(SECONDS),
               '-stats', 'pid,idlew,power,cpu']
    for pid in pids:
        command += ['-pid', pid]
    found = parse(subprocess.run(command, capture_output=True, text=True,
                                 check=True).stdout, pids)
    total = 0
    for pid, name in zip(pids, ('LCS', 'LCS Server')):
        if pid not in found:
            sys.exit(f'{name} ({pid}) is not running.')
        wakes, power, cpu = found[pid]
        total += wakes
        print(f'  {name}: {wakes / SECONDS:.1f} wake ups a second, '
              f'energy impact {power:.1f}, {cpu:.1f} % CPU')
    return total / SECONDS


if __name__ == '__main__':
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    opened = measure('Open the LCS window', sys.argv[1:])
    closed = measure('Close the LCS window and the menu bar panel', sys.argv[1:])
    print(f'{opened:.1f} a second with the window open, {closed:.1f} with it closed.')

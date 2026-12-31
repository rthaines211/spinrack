#!/usr/bin/env python3
"""How long LCS takes for a page with its window open, and with it closed.

macOS slows down apps it thinks nobody uses (App Nap). LCS asks it not to while
it serves; this shows whether that works. Takes about four minutes.

  LCS_PASSWORD='…' python3 tools/measure_page_times.py [http://127.0.0.1:8081]
"""
import base64, json, os, statistics, sys, time, urllib.request

URL = (sys.argv[1] if len(sys.argv) > 1 else 'http://127.0.0.1:8081').rstrip('/')
IDLE = float(os.environ.get('LCS_IDLE', 60))  # App Nap starts after a while
PAGES = int(os.environ.get('LCS_PAGES', 20))
PAUSE = float(os.environ.get('LCS_PAUSE', 2))  # as long as a quick reader takes
AUTH = 'Basic ' + base64.b64encode(
    ('spinrack:' + os.environ.get('LCS_PASSWORD', '')).encode()).decode()


def get(path):
    request = urllib.request.Request(URL + path, headers={'Authorization': AUTH})
    with urllib.request.urlopen(request, timeout=60) as answer:
        return answer.read()


def comic():
    """The longest one, so that few pages are asked for twice."""
    best = (0, None)
    for series in json.loads(get('/sync?since=0'))['series']:
        for issue in series.get('issues') or []:
            pages = issue.get('file_pages') or issue.get('total_pages') or 0
            best = max(best, (pages, issue['id']))
    if not best[0]:
        sys.exit('No comic with pages in this library.')
    return best[1], best[0]


def measure(what, comic_id, pages):
    input(f'{what}, then press Return. ')
    print(f'  waiting {IDLE:.0f} s, so that macOS takes the app for idle…')
    time.sleep(IDLE)
    took = []
    for i in range(PAGES):
        start = time.monotonic()
        get(f'/comics/{comic_id}/pages/{i % pages}')
        took.append((time.monotonic() - start) * 1000)
        time.sleep(PAUSE)
    print(f'  middle {statistics.median(took):.0f} ms, slowest {max(took):.0f} ms')
    return statistics.median(took)


ident, count = comic()
get(f'/comics/{ident}/pages/0')  # the first one opens the file
opened = measure('Open the LCS window and leave it in front', ident, count)
closed = measure('Close the LCS window (LCS keeps running)', ident, count)
print('Not slowed down.' if closed <= opened * 1.5 + 5 else
      'SLOWER with the window closed: macOS is slowing LCS down.')

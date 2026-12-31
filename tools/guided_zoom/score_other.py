"""Scores before.json and after.json against comics the rules were not made on.

    python3 score_other.py OUT_DIR PAGES_DIR

truth_other.txt was marked by eye on a 10% grid, so it says which panels there
are, not where their edges run: a step counts at half overlap.
"""
import json, os, sys
from PIL import Image
OUT, PAGES = sys.argv[1:3]
def truth():
    T = {}
    for l in open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'truth_other.txt')):
        n, b = l.split(':', 1); out = []
        for s in map(str.strip, b.split('/')):
            if ':' in s:  # a row: top-bottom:cuts across
                y, x = s.split(':'); a, c = map(float, y.split('-')); xs = [0] + [float(v) for v in x.split(',') if v] + [100]
                out += [([p, a, q, c], False) for p, q in zip(xs, xs[1:])]
            else:
                out.append((list(map(float, s.lstrip('?').split())), s[0] == '?'))
        T[n] = out
    return T
area=lambda a:(a[2]-a[0])*(a[3]-a[1]); inter=lambda a,b:max(0,min(a[2],b[2])-max(a[0],b[0]))*max(0,min(a[3],b[3])-max(a[1],b[1]))
iou=lambda a,b:inter(a,b)/(area(a)+area(b)-inter(a,b))
SZ={}
def judge(n,t,p):
    if n not in SZ: SZ[n]=Image.open(os.path.join(PAGES, n + '.jpg')).size
    w,h=SZ[n]; p=[[b[0]*100/w,b[1]*100/h,b[2]*100/w,b[3]*100/h] for b in p]
    need=[i for i,(q,o) in enumerate(t) if not o]
    if len(p)<2: return dict(ok=len(need)<2,miss=len(need) if len(need)>1 else 0,extra=0,order=False,whole=len(need)>1)
    pairs=sorted(((iou(b,q),j,i) for j,b in enumerate(p) for i,(q,_) in enumerate(t)),reverse=True); mb={};mi=set()
    for v,j,i in pairs:
        if v>=.5 and j not in mb and i not in mi: mb[j]=i;mi.add(i)
    seq=[mb[j] for j in range(len(p)) if j in mb and mb[j] in need]
    m=len(need)-len(seq);e=len(p)-len(mb);o=seq!=sorted(seq)
    return dict(ok=not(m or e or o),miss=m,extra=e,order=o,whole=False)
T = truth(); names = sorted(T)
sets = {'all': names, **{k: [n for n in names if n[0] in v] for k, v in {'Captain Aero': 'A', 'Baffling Mysteries': 'B', 'Outworlders': 'WX', "Arthur's Curios": 'C'}.items()},
        'looked at': names[::2], 'set aside': names[1::2]}
for k in ('before', 'after'):
    P = json.load(open(os.path.join(OUT, k + '.json'))); R = {n: judge(n, T[n], P[n]) for n in T}
    for s, ns in sets.items():
        t = lambda key: sum(R[n][key] for n in ns)
        print(f"{k:7}{s:20}{t('ok'):3} of {len(ns)} pages right ({t('ok') / len(ns):.0%}), {t('miss')} skipped, {t('extra')} extra, {t('order')} in the wrong order, {t('whole')} shown whole")

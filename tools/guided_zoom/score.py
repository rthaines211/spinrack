"""Scores before.json and after.json (from measure_test.dart) against truth.json.

    python3 score.py OUT_DIR
"""
import json, os, sys
T = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'truth.json')))
area = lambda a: (a[2] - a[0]) * (a[3] - a[1])
inter = lambda a, b: max(0, min(a[2], b[2]) - max(a[0], b[0])) * max(0, min(a[3], b[3]) - max(a[1], b[1]))
for name in ('before', 'after'):
    P = json.load(open(os.path.join(sys.argv[1], name + '.json')))
    right = missed = extra = order = whole = 0; cut = []; wrong = []
    for n, t in T.items():
        p = P[n] if len(P[n]) > 1 else []  # the app shows a page with one panel whole
        if not p:
            right += len(t) == 1; whole += len(t) > 1
            if len(t) > 1: wrong.append(n)
            continue
        seq = []; bad = 0
        for b in p:
            iou, i = max(((inter(b, g) / (area(b) + area(g) - inter(b, g)), i) for i, g in enumerate(t) if i not in seq), default=(0, -1))
            if iou >= .6: seq.append(i); cut.append(1 - inter(b, t[i]) / area(t[i]))
            else: bad += 1
        m, o = len(t) - len(seq), seq != sorted(seq)
        missed += m; extra += bad; order += o
        if m or bad or o: wrong.append(n)
        else: right += 1
    print(f"{name}: {right} of {len(T)} pages right ({right / len(T):.0%}); {whole} shown whole; of {sum(map(len, T.values()))} panels {missed} skipped, "
          f"{extra} extra; {order} pages in the wrong order; {sum(c > .03 for c in cut) / len(cut):.0%} of panels cut by more than 3%")
    print('  not right:', ' '.join(wrong))

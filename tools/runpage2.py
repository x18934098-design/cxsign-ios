import io, re, sys

p = sys.argv[1]
h = io.open(p, encoding='utf-8', errors='replace').read()
labels = sorted(set(re.findall(r'aria-label="([^"]{3,60})"', h)))
print('labels:', labels[:40])
for kw in ('queued', 'in progress', 'Waiting'):
    m = re.search(kw, h, re.I)
    if m:
        print(kw, '->', h[max(0, m.start() - 120): m.start() + 160].replace('\n', ' ')[:260])
# job 状态图标
for m in re.finditer(r'octicon-([a-z-]+)', h):
    pass
print('states:', sorted(set(re.findall(r'octicon-([a-z-]+)', h)))[:30])
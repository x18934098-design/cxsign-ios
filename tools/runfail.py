import io, re, sys

p = sys.argv[1]
h = io.open(p, encoding='utf-8', errors='replace').read()
print('len', len(h))


def clean(seg):
    txt = re.sub(r'<[^>]+>', ' ', seg)
    return re.sub(r'\s+', ' ', txt).strip()


# 失败/成功图标旁的步骤名
for icon in ('octicon-x', 'octicon-check', 'octicon-skip'):
    for m in re.finditer(icon, h):
        seg = h[m.start(): m.start() + 1200]
        print(icon, '::', clean(seg)[:160])

print('--- messages ---')
for m in re.finditer(r'"message":"([^"]{8,300})"', h):
    print('msg:', m.group(1)[:300])
for m in re.finditer(r'Process completed with exit code \d+', h):
    print('exit:', m.group(0))
for m in re.finditer(r'was not started|not acquired|spending|error', h, re.I):
    seg = h[max(0, m.start() - 120): m.start() + 160]
    print('kw:', clean(seg)[:220])
    break
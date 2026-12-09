import io, re, sys

path = sys.argv[1] if len(sys.argv) > 1 else 'work/actions.html'
h = io.open(path, encoding='utf-8', errors='replace').read()
ids = re.findall(r'/actions/runs/(\d+)', h)
nums = re.findall(r'"runNumber":(\d+)', h)
pairs = []
for a, b in zip(ids, nums):
    if (a, b) not in pairs:
        pairs.append((a, b))
for a, b in pairs[:10]:
    print('run %s id %s' % (b, a))
print('total ids', len(set(ids)))
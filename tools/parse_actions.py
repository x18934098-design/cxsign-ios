import io, re, sys

path = sys.argv[1] if len(sys.argv) > 1 else 'work/actions.html'
h = io.open(path, encoding='utf-8', errors='replace').read()
print('size', len(h))
keys = ('runNumber', 'conclusion', 'displayTitle', 'headSha')
seen = []
for m in re.finditer(r'"(runNumber|conclusion|status|displayTitle|headSha)"\s*:\s*("(?:[^"]*)"|\d+)', h):
    s = m.group(0)
    if s in seen:
        continue
    seen.append(s)
    print(s)
    if len(seen) > 24:
        break
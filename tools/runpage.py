import io, re, sys

p = sys.argv[1]
h = io.open(p, encoding='utf-8', errors='replace').read()
q = chr(34)
key = q + 'runNumber' + q
i = h.find(key)
print('len', len(h), 'runNumber at', i)
if i > 0:
    print(h[max(0, i - 300): i + 600].replace('\n', ' '))
for m in re.finditer(r'<strong>([^<]{2,80})</strong>', h):
    print('strong:', m.group(1).strip())
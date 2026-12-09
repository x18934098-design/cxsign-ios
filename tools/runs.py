import io, re, sys

path = sys.argv[1] if len(sys.argv) > 1 else 'work/actions.html'
h = io.open(path, encoding='utf-8', errors='replace').read()
i = h.find('"workflowRuns":')
seg = h[i:i + 12000]
runs = re.split(r'\{"name":"build-ipa"', seg)
for r in runs[1:8]:
    n = re.search(r'"runNumber":(\d+)', r)
    st = re.search(r'"state":\{"status":"([A-Z_]+)"', r)
    cc = re.search(r'"conclusion":"([A-Z_]+)"', r)
    jid = re.search(r'"id":"(\d+)"', r)
    print('run %s id %s %s %s' % (n.group(1) if n else '?',
                                  jid.group(1) if jid else '?',
                                  st.group(1) if st else '?',
                                  cc.group(1) if cc else '-'))
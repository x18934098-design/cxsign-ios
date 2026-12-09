import io, re, subprocess, time, sys

URL = 'https://github.com/x18934098-design/cxsign-ios/actions'
OUT = 'work/actions.html'
TARGET = sys.argv[1] if len(sys.argv) > 1 else '17'


def fetch():
    for _ in range(4):
        r = subprocess.run(['curl.exe', '-s', '-m', '40', '-L', '-o', OUT, '-w', '%{http_code}', URL],
                           capture_output=True, text=True)
        code = (r.stdout or '').strip()
        if code == '200':
            return True
        time.sleep(8)
    return False


def status_of(run_no):
    try:
        h = io.open(OUT, encoding='utf-8', errors='replace').read()
    except OSError:
        return None
    # 在每个 run 的 JSON 片段里找 runNumber 与邻近的 status/conclusion
    for m in re.finditer(r'"runNumber":' + run_no + r'\b', h):
        seg = h[m.start(): m.start() + 3000]
        st = re.search(r'"status":"([A-Z_]+)"', seg)
        cc = re.search(r'"conclusion":"([A-Z_]+)"', seg)
        return (st.group(1) if st else '?', cc.group(1) if cc else '-')
    return None


for i in range(24):
    if not fetch():
        print('fetch failed', flush=True)
        time.sleep(30)
        continue
    s = status_of(TARGET)
    print('poll %d -> %s' % (i, s), flush=True)
    if s and s[0] == 'WORKFLOW_RUN_STATUS_COMPLETED':
        print('DONE', s, flush=True)
        break
    time.sleep(40)
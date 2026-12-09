"""反复触发 build-ipa，直到某一次真的拿到 macOS runner 并编译成功。

GitHub 现在给这个仓库的 macOS runner 是抽奖式的：
有的 run 十几分钟就拿到机器（run 21），有的排一个多小时直接
`The job was not acquired by Runner`。所以只能刷：每次空提交触发一个新 run，
盯着状态，失败就再来一次，成功就把产物发布出去（workflow 里 `latest` 闸门
保证只有分支最新的那次会发布）。
"""

import re
import subprocess
import sys
import time

REPO = 'x18934098-design/cxsign-ios'
ACTIONS = 'https://github.com/%s/actions?query=branch%%3Amain' % REPO
CWD = r'C:\Users\fengwei\Downloads\随地大小签\ChaoxingSigner-iOS'

RUN_RE = re.compile(r'"runNumber":(\d+)')
STAT_RE = re.compile(r'"state":\{"status":"([A-Z_]+)"')
CONC_RE = re.compile(r'"conclusion":"([A-Z_]+)"')


def curl(url, tries=8, timeout=30):
    for i in range(tries):
        p = subprocess.run(['curl.exe', '-s', '--http1.1', '-m', str(timeout), '-L', url],
                           capture_output=True)
        if p.returncode == 0 and len(p.stdout) > 20000:
            return p.stdout.decode('utf-8', 'replace')
        time.sleep(4 + i * 2)
    return None


def git(*args):
    p = subprocess.run(['git'] + list(args), cwd=CWD, capture_output=True, text=True)
    print('git', ' '.join(args), '->', p.returncode, (p.stderr or '').strip()[:200])
    return p.returncode


def newest_run():
    html = curl(ACTIONS)
    if not html:
        return None
    i = html.find('"workflowRuns":')
    seg = html[i:i + 20000]
    m = RUN_RE.search(seg)
    return int(m.group(1)) if m else None


def run_state(n):
    html = curl(ACTIONS)
    if not html:
        return ('UNKNOWN', '')
    blk = html.split('"runNumber":%d' % n)
    if len(blk) < 2:
        return ('GONE', '')
    tail = blk[1][:4000]
    s = STAT_RE.search(tail)
    c = CONC_RE.search(tail)
    return (s.group(1) if s else '?', c.group(1) if c else '-')


def main(attempts=8):
    git('config', 'user.name', 'cxsign')
    git('config', 'user.email', 'cxsign@local')
    for a in range(1, attempts + 1):
        git('commit', '--allow-empty', '-q', '-m', 'ci retry %d' % a)
        if git('push', 'origin', 'main') != 0:
            time.sleep(60)
            continue
        time.sleep(20)
        n = newest_run()
        print('attempt %d -> run %s' % (a, n), flush=True)
        if not n:
            time.sleep(120)
            continue
        started = time.time()
        while time.time() - started < 45 * 60:
            st, cc = run_state(n)
            print('  run %d %s %s (+%dm)' % (n, st, cc, (time.time() - started) / 60), flush=True)
            if st.endswith('COMPLETED'):
                print('RESULT run %d %s' % (n, cc), flush=True)
                if cc.endswith('SUCCESS'):
                    print('SUCCESS at run %d' % n, flush=True)
                    return 0
                break
            time.sleep(60)
        time.sleep(60)
    print('GAVE UP', flush=True)
    return 1


if __name__ == '__main__':
    sys.exit(main())
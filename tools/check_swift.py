import glob, io, sys

NL = chr(10)
DQ = chr(34)
BS = chr(92)


def strip(src):
    out = []
    i = 0
    n = len(src)
    in_s = False
    in_lc = False
    in_bc = False
    while i < n:
        c = src[i]
        if in_lc:
            out.append(c if c == NL else ' ')
            if c == NL:
                in_lc = False
            i += 1
            continue
        if in_bc:
            if src[i:i + 2] == '*/':
                out.append('  ')
                in_bc = False
                i += 2
                continue
            out.append(NL if c == NL else ' ')
            i += 1
            continue
        if in_s:
            if c == BS:
                out.append('  ')
                i += 2
                continue
            if c == DQ:
                in_s = False
            out.append(' ')
            i += 1
            continue
        if src[i:i + 2] == '//':
            in_lc = True
            out.append('  ')
            i += 2
            continue
        if src[i:i + 2] == '/*':
            in_bc = True
            out.append('  ')
            i += 2
            continue
        if c == DQ:
            in_s = True
            out.append(' ')
            i += 1
            continue
        out.append(c)
        i += 1
    return ''.join(out)


problems = 0
files = sorted(glob.glob('ChaoxingSigner/**/*.swift', recursive=True))
for f in files:
    raw = io.open(f, encoding='utf-8').read()
    if raw.startswith(chr(0xFEFF)):
        print('BOM', f)
        problems += 1
    if '\r' in raw:
        print('CRLF', f)
        problems += 1
    s = strip(raw)
    for a, b in (('{', '}'), ('(', ')'), ('[', ']')):
        if s.count(a) != s.count(b):
            print('UNBALANCED %s %s %d/%d' % (f, a, s.count(a), s.count(b)))
            problems += 1
    # 去掉空白后行数差异用来发现被截断的文件
    if not raw.rstrip().endswith('}'):
        print('TAIL-NOT-BRACE', f)
        problems += 1
print('files', len(files), 'problems', problems)
import io

p = '.github/workflows/build-ipa.yml'
t = io.open(p, encoding='utf-8').read()
t = t.replace('ci-error-${{ matrix.os }}.txt', 'ci-error-macos-15.txt')
t = t.replace('os: ${{ matrix.os }}', 'os: macos-15')
t = t.replace('name: ChaoxingSigner-unsigned-${{ matrix.os }}', 'name: ChaoxingSigner-unsigned')
t = t.replace('build: ${{ matrix.os }}', 'build: macos-15')
gate = "if: steps.build.outcome == 'success' && steps.latest.outputs.ok == 'true'"
t = t.replace("if: steps.build.outcome == 'success'", gate)
io.open(p, 'w', encoding='utf-8', newline='\n').write(t)
print('matrix left', t.count('matrix'), 'gate', t.count('latest.outputs.ok'))
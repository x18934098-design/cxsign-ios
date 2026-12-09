import plistlib

path = 'ChaoxingSigner/Resources/Info.plist'
with open(path, 'rb') as f:
    d = plistlib.load(f)
d['CFBundleShortVersionString'] = '1.1.0'
d['CFBundleVersion'] = '2'
with open(path, 'wb') as f:
    plistlib.dump(d, f, sort_keys=False)
print(d['CFBundleShortVersionString'], d['CFBundleVersion'])
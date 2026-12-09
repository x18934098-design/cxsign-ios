import io, os

p = os.path.join("ChaoxingSigner", "Resources", "Info.plist")
t = io.open(p, encoding="utf-8").read()
t = t.replace("<string>1.1.4</string>", "<string>1.1.5</string>").replace("<string>7</string>", "<string>8</string>")
io.open(p, "w", encoding="utf-8", newline="\n").write(t)
for line in t.splitlines():
    if "VersionString" in line or "<string>1." in line or "<string>8</string>" in line:
        print(line.strip())
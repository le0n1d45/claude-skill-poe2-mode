#!/usr/bin/env python3
"""PoB codes and planner files. Run with: python3 -I pobcode.py ...

  decode CODE.txt BUILD.xml     turn a pasted PoB code into XML
  encode BUILD.xml CODE.txt     XML to PoB code (checks the round trip)
  show BUILD.xml                level, skills with supports, items, notes
  diff OLD.build NEW.build      what changed between two planner files
"""
import base64, html, json, re, sys, zlib


def decode(src, dst):
    code = "".join(open(src, encoding="utf-8").read().split())
    xml = zlib.decompress(base64.urlsafe_b64decode(code + "=" * (-len(code) % 4)))
    open(dst, "wb").write(xml)
    print("wrote", dst, len(xml), "bytes")


def encode(src, dst):
    xml = open(src, "rb").read()
    if not xml:
        sys.exit("empty XML: " + src)
    code = base64.urlsafe_b64encode(zlib.compress(xml, 9)).decode()
    assert zlib.decompress(base64.urlsafe_b64decode(code)) == xml
    open(dst, "w").write(code)
    print("wrote", dst, len(code), "characters, round trip ok")


def show(src):
    t = open(src, encoding="utf-8").read()
    head = re.search(r"<Build [^>]*>", t)
    print(head.group(0)[:300] if head else "no Build element")
    print("--- skills")
    for skill in re.findall(r"<Skill [^>]*>(.*?)</Skill>", t, re.S):
        names = [html.unescape(n) for n in re.findall(r'nameSpec="([^"]*)"', skill)]
        if names:
            print("  " + " + ".join(names))
    print("--- items (all stored; the Slot lines say which are worn)")
    for num, body in re.findall(r'<Item [^>]*id="(\d+)"[^>]*>(.*?)</Item>', t, re.S):
        print("  [%s] %s" % (num, " | ".join(html.unescape(body).strip().split("\n")[:3])))
    for slot in re.findall(r"<Slot [^>]*/>", t):
        if 'itemId="0"' not in slot:
            print("  " + html.unescape(slot))
    notes = re.search(r"<Notes>(.*?)</Notes>", t, re.S)
    if notes:
        print("--- notes\n" + html.unescape(notes.group(1)).strip())


def diff(old, new):
    a, b = json.load(open(old)), json.load(open(new))
    for key in sorted(set(a) | set(b)):
        x, y = a.get(key), b.get(key)
        if isinstance(x, list) and isinstance(y, list):
            # the exporter's ordering is random, so compare as sorted sets
            sx = sorted(json.dumps(v, sort_keys=True) for v in x)
            sy = sorted(json.dumps(v, sort_keys=True) for v in y)
            if sx == sy:
                print(key, "same")
                continue
            print(key, "CHANGED")
            for v in sorted(set(sx) - set(sy)):
                print("   - " + v)
            for v in sorted(set(sy) - set(sx)):
                print("   + " + v)
        else:
            print(key, "same" if x == y else "CHANGED: %r -> %r" % (x, y))


if __name__ == "__main__":
    commands = {"decode": (decode, 2), "encode": (encode, 2), "show": (show, 1), "diff": (diff, 2)}
    if len(sys.argv) < 2 or sys.argv[1] not in commands or len(sys.argv) - 2 != commands[sys.argv[1]][1]:
        sys.exit(__doc__)
    commands[sys.argv[1]][0](*sys.argv[2:])

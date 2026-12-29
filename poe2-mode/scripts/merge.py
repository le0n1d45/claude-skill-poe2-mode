#!/usr/bin/env python3
"""Put several PoB builds into one as loadouts (tree, items, skills and config per title).

  python3 -I merge.py OUT.xml [--main "Skill Name"] "Title=stage1.xml" "Title=stage2.xml" ...

Takes the active tree, item set, skill set and config set of each file. Item text is copied unchanged.
The merged build opens on the first stage. --main puts that skill's group first in every skill set.
"""
import copy, sys, xml.etree.ElementTree as ET


def active(parent, tag, attr, by_id=True):
    found = parent.findall(tag)
    want = parent.get(attr, "1")
    if by_id:
        return next((e for e in found if e.get("id") == want), found[0])
    return found[int(want) - 1]


def main(argv):
    out = argv.pop(0)
    skill = None
    if argv and argv[0] == "--main":
        skill, argv = argv[1], argv[2:]
    stages = [a.split("=", 1) for a in argv]
    if not stages:
        sys.exit(__doc__)
    roots = [ET.parse(path).getroot() for _, path in stages]
    base = copy.deepcopy(roots[0])
    for tag in ("Tree", "Items", "Skills", "Config"):
        section = base.find(tag)
        for child in list(section):
            section.remove(child)
    next_item, notes = 1, []
    for i, ((title, _), r) in enumerate(zip(stages, roots), 1):
        ids = {}
        for item in r.find("Items").findall("Item"):
            new = copy.deepcopy(item)
            ids[item.get("id")] = str(next_item)
            new.set("id", str(next_item))
            next_item += 1
            base.find("Items").append(new)
        sets = {
            "Tree": copy.deepcopy(active(r.find("Tree"), "Spec", "activeSpec", by_id=False)),
            "Items": copy.deepcopy(active(r.find("Items"), "ItemSet", "activeItemSet")),
            "Skills": copy.deepcopy(active(r.find("Skills"), "SkillSet", "activeSkillSet")),
            "Config": copy.deepcopy(active(r.find("Config"), "ConfigSet", "activeConfigSet")),
        }
        for tag, element in sets.items():
            element.set("title", title)
            if tag != "Tree":
                element.set("id", str(i))
            if tag in ("Tree", "Items"):
                for node in element.iter():
                    if node.get("itemId") not in (None, "0"):
                        node.set("itemId", ids.get(node.get("itemId"), "0"))
            base.find(tag).append(element)
        if skill:
            groups = sets["Skills"]
            match = [s for s in groups if any(g.get("nameSpec") == skill for g in s)]
            if match:
                groups.remove(match[0])
                groups.insert(0, match[0])
        text = (r.findtext("Notes") or "").strip()
        if text:
            notes.append(f"===== {title} =====\n{text}")
    for tag, attr in (("Tree", "activeSpec"), ("Items", "activeItemSet"),
                      ("Skills", "activeSkillSet"), ("Config", "activeConfigSet")):
        base.find(tag).set(attr, "1")
    build = base.find("Build")
    first = roots[0].find("Build")
    build.set("mainSocketGroup", "1" if skill else first.get("mainSocketGroup", "1"))
    build.set("characterLevelAutoMode", "true")
    for child in list(build):
        if child.tag in ("PlayerStat", "MinionStat", "FullDPSSkill"):
            build.remove(child)
    n = base.find("Notes")
    if n is None:
        n = ET.SubElement(base, "Notes")
    n.text = "Pick a stage from the Loadouts dropdown at the top.\n\n" + "\n\n".join(notes) + "\n"
    ET.ElementTree(base).write(out, encoding="UTF-8", xml_declaration=True)
    print("wrote", out, "with", len(stages), "loadouts")


if __name__ == "__main__":
    main(sys.argv[1:])

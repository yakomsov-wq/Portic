#!/usr/bin/env python3
"""Выбирает симулятор: simctl list devices -j | pick_simulator.py <имя> <старшая версия iOS>. Берёт самую новую подверсию."""
import json, re, sys

name, major = sys.argv[1:]
found = []
for runtime, devices in json.load(sys.stdin)["devices"].items():
    version = re.search(r"iOS-(\d+)-(\d+)", runtime)
    if version and version[1] == major:
        found += [(int(version[2]), d["udid"]) for d in devices if d["name"] == name]
if not found:
    sys.exit(f"Нет симулятора {name} с iOS {major}")
print(max(found)[1])

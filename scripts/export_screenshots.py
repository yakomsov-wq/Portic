#!/usr/bin/env python3
"""Достаёт скриншоты из .xcresult: export_screenshots.py <Tests.xcresult> <папка> <приставка>"""
import json, re, subprocess, sys, tempfile
from pathlib import Path

result, target, prefix = sys.argv[1], Path(sys.argv[2]), sys.argv[3]
target.mkdir(parents=True, exist_ok=True)
with tempfile.TemporaryDirectory() as raw:
    subprocess.run(["xcrun", "xcresulttool", "export", "attachments", "--path", result, "--output-path", raw], check=True)
    for test in json.loads((Path(raw) / "manifest.json").read_text()):
        for item in test["attachments"]:
            name = item.get("suggestedHumanReadableName", item["exportedFileName"])
            # Наши имена вида demo-01-detail. Остальное Xcode снимает сам при ошибках, складываем отдельно.
            if match := re.match(r"((?:demo|app|big)-\d\d-[a-z0-9-]+?)_\d+_", name):
                (Path(raw) / item["exportedFileName"]).rename(target / f"{prefix}-{match[1]}.png")
            elif item.get("isAssociatedWithFailure") and Path(name).suffix in (".png", ".jpg", ".jpeg", ".txt"):
                (target / "failures").mkdir(exist_ok=True)
                label = re.sub(r"\W+", "-", test["testIdentifier"])
                (Path(raw) / item["exportedFileName"]).rename(target / "failures" / f"{label}-{name.replace('/', '-')}")
print(*sorted(p.name for p in target.iterdir()), sep="\n")

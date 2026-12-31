#!/usr/bin/env python3
"""Записывает новую версию в source.json для AltStore Classic.

  update_source.py --ipa Portic.ipa --repo владелец/Portic --tag v0.1.0 --notes "Что нового"

Описание приложения лежит в altstore.json, а версия, дата, размер и ссылка берутся из самой сборки.
Формат: https://faq.altstore.io/developers/make-a-source
"""
import argparse, json, plistlib, re, zipfile
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
parser = argparse.ArgumentParser()
for name in ("ipa", "repo", "tag", "notes"):
    parser.add_argument(f"--{name}", required=True)
parser.add_argument("--date", default=datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"))
args = parser.parse_args()

with zipfile.ZipFile(args.ipa) as ipa:
    info = plistlib.loads(ipa.read("Payload/Portic.app/Info.plist"))
if args.tag != "v" + info["CFBundleShortVersionString"]:
    raise SystemExit(f"Тег {args.tag}, а внутри IPA версия {info['CFBundleShortVersionString']}")

target = ROOT / "source.json"
old = json.loads(target.read_text())["apps"][0]["versions"] if target.exists() else []
raw = f"https://raw.githubusercontent.com/{args.repo}/main/"
text = (ROOT / "altstore.json").read_text().replace("{raw}", raw).replace("{repo}", args.repo)
source = json.loads(text)
app = source["apps"][0]
app["bundleIdentifier"] = info["CFBundleIdentifier"]
version = {
    "version": info["CFBundleShortVersionString"],
    "buildVersion": info["CFBundleVersion"],
    "date": args.date,
    "localizedDescription": args.notes.strip(),
    "downloadURL": f"https://github.com/{args.repo}/releases/download/{args.tag}/Portic.ipa",
    "size": Path(args.ipa).stat().st_size,
    "minOSVersion": info["MinimumOSVersion"],
}
app["versions"] = [version] + [v for v in old if v["version"] != version["version"]]

# Всё, о чём AltStore предупреждает пользователя: entitlements и описания доступа.
app["appPermissions"] = {"entitlements": [], "privacy": {k: v for k, v in info.items() if re.fullmatch(r"NS\w+UsageDescription", k)}}
target.write_text(json.dumps(source, ensure_ascii=False, indent=2) + "\n")
print(json.dumps(version, ensure_ascii=False, indent=2))

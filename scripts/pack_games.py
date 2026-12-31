#!/usr/bin/env python3
"""Собирает архивы игр и catalog.json.

  python3 scripts/pack_games.py          упаковать игры и переписать catalog.json
  python3 scripts/pack_games.py --check  проверить, что catalog.json совпадает с архивами

Архив с тем же номером версии менять нельзя: у людей он уже скачан, а sha256 в каталоге другой.
Изменили игру, поднимите version в games/games.json.
"""
import hashlib, json, sys, zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GAMES, DIST, COVERS = ROOT / "games", ROOT / "games/dist", ROOT / "games/covers"
CATALOG = ROOT / "catalog.json"


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def pack(folder, target):
    """Одинаковые файлы всегда дают одинаковый архив: порядок и даты фиксированы."""
    with zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as archive:
        for path in sorted(p for p in folder.rglob("*") if p.is_file() and not p.name.startswith(".")):
            info = zipfile.ZipInfo(path.relative_to(folder).as_posix(), (2026, 1, 1, 0, 0, 0))
            info.compress_type, info.external_attr = zipfile.ZIP_DEFLATED, 0o100644 << 16
            archive.writestr(info, path.read_bytes())


def cover(name):
    path = COVERS / name
    return f"games/covers/{name}?v={sha256(path)[:8]}"


def build():
    DIST.mkdir(exist_ok=True)
    published = {g["id"]: g for g in json.loads(CATALOG.read_text())["games"]} if CATALOG.exists() else {}
    entries = []
    for game in json.loads((GAMES / "games.json").read_text()):
        folder = GAMES / game.pop("folder")
        for needed in ("index.html", "LICENSE.txt"):
            if not (folder / needed).is_file():
                sys.exit(f"{game['id']}: нет файла {needed}")
        archive = DIST / f"{game['id']}-{game['version']}.zip"
        fresh = archive.with_suffix(".tmp")
        pack(folder, fresh)
        old = published.get(game["id"])
        if old and "--force" not in sys.argv and old["version"] == game["version"] and old["sha256"] != sha256(fresh):
            fresh.unlink()
            sys.exit(f"{game['id']}: файлы изменились, поднимите version в games/games.json")
        fresh.replace(archive)
        entries.append(game | {
            "size": archive.stat().st_size,
            "sha256": sha256(archive),
            "url": f"games/dist/{archive.name}",
            "cover": cover(f"{game['id']}.jpg"),
            "coverTall": cover(f"{game['id']}-tall.jpg"),
            "coverWide": cover(f"{game['id']}-wide.jpg"),
        })
    CATALOG.write_text(json.dumps({"schema": 1, "games": entries}, ensure_ascii=False, indent=2) + "\n")
    for entry in entries:
        print(f"{entry['id']} {entry['version']}: {entry['size'] / 1000:.0f} КБ, {entry['sha256'][:12]}")


def check():
    bad = []
    for game in json.loads(CATALOG.read_text())["games"]:
        archive = ROOT / game["url"]
        if not archive.is_file():
            bad.append(f"{game['id']}: нет архива {game['url']}")
            continue
        if archive.stat().st_size != game["size"] or sha256(archive) != game["sha256"]:
            bad.append(f"{game['id']}: размер или sha256 не совпадает")
        names = zipfile.ZipFile(archive).namelist()
        bad += [f"{game['id']}: в архиве нет {n}" for n in ("index.html", "LICENSE.txt") if n not in names]
        bad += [f"{game['id']}: нет обложки {game[k]}" for k in ("cover", "coverTall", "coverWide")
                if not (ROOT / game[k].split("?")[0]).is_file()]
    if bad:
        sys.exit("\n".join(bad))
    print("catalog.json совпадает с архивами")


check() if "--check" in sys.argv else build()

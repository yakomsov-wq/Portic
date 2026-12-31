#!/usr/bin/env python3
"""Локальный сервер для тестов в симуляторе. Слушает только localhost:8765.

  /...                       файлы репозитория, в том числе настоящий catalog.json
  /update/catalog.json       тот же каталог, но у 2048 вышла новая версия
  /demo/catalog.json         выдуманные игры для сравнения с макетом
  /slow/<КБ в секунду>/...   тот же файл, но медленно
  /hang/<байт>/...           отдаёт столько байт и дальше еле капает
  /status/<код>              ответ с этим кодом
  /count/<имя>               сколько раз запрашивали /hit/<имя>
"""
import hashlib, io, json, mimetypes, re, sys, threading, time, zipfile
from collections import Counter
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8765
hits, lock = Counter(), threading.Lock()

PAGE = """<!doctype html><meta charset=utf-8><title>{title}</title>
<style>html,body{{margin:0;height:100%;background:#000 url(cover.jpg) center/cover}}</style>"""

# id, название, описание, автор, обложка, размер в МБ, управление, где зависнет загрузка (МБ)
DEMO = [
    ("lighthouse", "Маяк", "Веди корабли к берегу и не дай свету погаснуть.", "Студия Берег", "lighthouse", 126, None),
    ("gambit", "Гамбит", "Шахматные этюды на несколько минут, по одному в день.", "Е4", "pawns", 34, None),
    ("balance", "Равновесие", "Складывай камни так, чтобы башня устояла на ветру.", "Тихая вода", "stones", 18, None),
    ("orbit", "Орбита", "Проведи зонд между кольцами и вернись домой.", "Перигей", "planet", 48, 31),
    ("dunes", "Дюны", "Найди дорогу по тени, пока солнце не село.", "Песок", "dunes", 74, 9),
]
archives = {}


def demo_catalog():
    games = []
    for id, title, text, author, cover, size, stall in DEMO:
        target = size * 1_000_000
        page = PAGE.format(title=title).encode()
        picture = (ROOT / f"Tests/Demo/covers/{cover}-tall.jpg").read_bytes()
        data = io.BytesIO()
        with zipfile.ZipFile(data, "w", zipfile.ZIP_STORED) as archive:
            archive.writestr("index.html", page)
            archive.writestr("cover.jpg", picture)
            archive.writestr("LICENSE.txt", "Выдуманная игра для скриншотов.")
            archive.writestr("data.bin", bytes(target - len(page) - len(picture) - 1000))
        archives[id] = data.getvalue()
        path = f"demo/{id}.zip"
        games.append({
            "id": id, "title": title, "description": text, "author": author, "license": "Открытая",
            "source": "https://example.com/" + id, "engine": "html5", "version": "1.0.0", "size": len(archives[id]),
            "sha256": hashlib.sha256(archives[id]).hexdigest(),
            "url": f"/hang/{stall * 1_000_000 + 400_000}/{path}" if stall else f"/{path}",
            "cover": f"/Tests/Demo/covers/{cover}.jpg", "coverTall": f"/Tests/Demo/covers/{cover}-tall.jpg",
            "coverWide": f"/Tests/Demo/covers/{cover}-wide.jpg",
            "controls": "Одним пальцем", "orientation": "any", "needsInternet": False,
        })
    return json.dumps({"schema": 1, "games": games}, ensure_ascii=False).encode()


def updated_catalog():
    catalog = json.loads((ROOT / "catalog.json").read_text())
    for game in catalog["games"]:
        for key in ("url", "cover", "coverTall", "coverWide"):
            game[key] = "/" + game[key]
        if game["id"] == "2048":
            game["version"] = "9.0.0"
    return json.dumps(catalog, ensure_ascii=False).encode()


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *args): pass
    def do_HEAD(self): self.answer(body=False)
    def do_GET(self): self.answer(body=True)

    def find(self, path):
        if path == "demo/catalog.json": return DEMO_CATALOG
        if path == "update/catalog.json": return updated_catalog()
        if match := re.fullmatch(r"demo/([a-z]+)\.zip", path): return archives.get(match[1])
        file = (ROOT / path).resolve()
        return file.read_bytes() if file.is_file() and file.is_relative_to(ROOT) else None

    def simple(self, status, data, kind="text/plain"):
        self.send_response(status)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Access-Control-Allow-Origin", "*")
        self.end_headers()
        self.wfile.write(data)

    def answer(self, body):
        path, speed, stall = self.path.split("?")[0].lstrip("/"), None, None
        if match := re.fullmatch(r"hit/(\w+)", path):
            with lock: hits[match[1]] += 1
            return self.simple(200, b"ok")
        if match := re.fullmatch(r"count/(\w+)", path): return self.simple(200, str(hits[match[1]]).encode())
        if match := re.fullmatch(r"status/(\d+)", path): return self.simple(int(match[1]), b"")
        if match := re.match(r"slow/(\d+)/", path): speed, path = int(match[1]) * 1000, path[match.end():]
        if match := re.match(r"hang/(\d+)/", path): stall, path = int(match[1]), path[match.end():]
        data = self.find(path)
        if data is None: return self.simple(404, b"")

        tag = '"' + hashlib.sha256(data).hexdigest()[:16] + '"'
        start, status = 0, 200
        wanted = re.fullmatch(r"bytes=(\d+)-(\d*)", self.headers.get("Range", ""))
        if wanted and self.headers.get("If-Range", tag) == tag and int(wanted[1]) < len(data):
            start, status = int(wanted[1]), 206
        end = min(int(wanted[2]) + 1, len(data)) if status == 206 and wanted[2] else len(data)
        self.send_response(status)
        self.send_header("Content-Type", mimetypes.guess_type(path)[0] or "application/octet-stream")
        self.send_header("Content-Length", str(end - start))
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("ETag", tag)
        if status == 206: self.send_header("Content-Range", f"bytes {start}-{end - 1}/{len(data)}")
        self.end_headers()
        if not body: return
        step = max(1, speed // 20) if speed else 1 << 20
        try:
            position = start
            while position < end:
                size = min(step, end - position)
                if stall is not None:
                    if position >= stall: size = 1
                    else: size = min(size, stall - position)
                self.wfile.write(data[position:position + size])
                position += size
                if speed: time.sleep(0.05)
                elif stall is not None and position >= stall: time.sleep(5)
        except (BrokenPipeError, ConnectionResetError):
            self.close_connection = True


DEMO_CATALOG = demo_catalog()
if __name__ == "__main__":
    print(f"http://localhost:{PORT}/catalog.json", flush=True)
    server = ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
    server.daemon_threads = True
    server.serve_forever()

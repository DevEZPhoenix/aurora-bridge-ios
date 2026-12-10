"""Puente local de vídeos para Aurora Bridge; Python 3.11+, sin dependencias."""
import argparse
import hashlib
import hmac
import json
import secrets
import shutil
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

EXTENSIONS = {".mp4", ".mov", ".m4v"}
MAX_SIZE = 1024 ** 3


def catalog(root):
    root = Path(root).resolve(strict=True)
    files = {}
    entries = []
    for candidate in sorted(root.rglob("*")):
        try:
            path = candidate.resolve(strict=True)
            if not path.is_relative_to(root) or not path.is_file() or path.suffix.lower() not in EXTENSIONS:
                continue
            size = path.stat().st_size
            if size > MAX_SIZE:
                continue
            relative = path.relative_to(root).as_posix()
            identity = hashlib.sha256(relative.encode("utf-8")).hexdigest()
            files[identity] = path
            entries.append(dict(id=identity, name=path.stem, size=size, ext=path.suffix.lower()[1:]))
        except OSError:
            continue
    return entries, files


def make_handler(root, token):
    root = Path(root).resolve(strict=True)

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass  # No imprimir cabeceras ni códigos de acceso.

        def do_GET(self):
            auth = self.headers.get("Authorization", "")
            if not hmac.compare_digest(auth.encode(), ("Bearer " + token).encode()):
                self.send_error(401)
                return
            entries, files = catalog(root)
            if self.path == "/library":
                data = json.dumps(entries, ensure_ascii=False).encode("utf-8")
                self.send_response(200)
                self.send_header("Content-Type", "application/json; charset=utf-8")
                self.send_header("Content-Length", str(len(data)))
                self.send_header("Cache-Control", "no-store")
                self.end_headers()
                self.wfile.write(data)
                return
            identity = self.path.removeprefix("/video/") if self.path.startswith("/video/") else ""
            path = files.get(identity)
            if path is None:
                self.send_error(404)
                return
            try:
                # Resolver de nuevo antes de abrir evita servir enlaces fuera de la carpeta.
                path = path.resolve(strict=True)
                if not path.is_relative_to(root):
                    self.send_error(404)
                    return
                with path.open("rb") as source:
                    import os
                    size = os.fstat(source.fileno()).st_size
                    if size > MAX_SIZE:
                        self.send_error(413)
                        return
                    self.send_response(200)
                    self.send_header("Content-Type", "video/quicktime" if path.suffix.lower() == ".mov" else "video/mp4")
                    self.send_header("Content-Length", str(size))
                    self.send_header("Cache-Control", "no-store")
                    self.end_headers()
                    shutil.copyfileobj(source, self.wfile)
            except (BrokenPipeError, ConnectionResetError):
                pass
            except OSError:
                self.send_error(404)

    return Handler


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--folder", required=True, type=Path, help="Carpeta de vídeos que quieres compartir")
    parser.add_argument("--host", default="127.0.0.1", help="IPv4 local del PC para conectar el iPhone")
    parser.add_argument("--port", type=int, default=8765)
    args = parser.parse_args()
    if not args.folder.is_dir():
        parser.error("La carpeta no existe")
    token = secrets.token_urlsafe(24)
    server = ThreadingHTTPServer((args.host, args.port), make_handler(args.folder, token))
    print(f"Dirección: http://{args.host}:{args.port}", flush=True)
    print(f"Código: {token}", flush=True)
    print("Usa una red privada de confianza. El puente usa HTTP local. Ctrl+C para detener.", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()

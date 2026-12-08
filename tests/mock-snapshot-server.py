"""Local HTTP repository for the fork-only Nexus2 upload test."""
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

class Repository(SimpleHTTPRequestHandler):
    def do_PUT(self):
        target = Path(self.translate_path(self.path))
        target.parent.mkdir(parents=True, exist_ok=True)
        remaining = int(self.headers["Content-Length"])
        with target.open("wb") as output:
            while remaining:
                data = self.rfile.read(min(remaining, 65536))
                if not data:
                    raise EOFError("Interrupted upload")
                output.write(data)
                remaining -= len(data)
        self.send_response(201)
        self.end_headers()

ThreadingHTTPServer(("127.0.0.1", 18080), Repository).serve_forever()

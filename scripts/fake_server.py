#!/usr/bin/env python3
"""Local server for live checks: python3 scripts/fake_server.py [port]

/ok  /slow (2 s)  /500  /403  /hang (30 s)  /toggle (200 or 500, switched by /flip)
"""
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

state = {"up": False}


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        path = self.path.split("?")[0]
        if path == "/flip":
            state["up"] = not state["up"]
        time.sleep({"/slow": 2, "/hang": 30}.get(path, 0))
        code = {"/500": 500, "/403": 403, "/toggle": 200 if state["up"] else 500}.get(path, 200)
        try:
            self.send_response(code)
            self.send_header("Content-Length", "0")
            self.end_headers()
        except BrokenPipeError:
            pass

    def log_message(self, *args):
        pass


if __name__ == "__main__":
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8099
    ThreadingHTTPServer(("127.0.0.1", port), Handler).serve_forever()

#!/usr/bin/env python3
"""Mock Fwozen API for gate.sh tests. Behavior selected by FIRST path segment of the query's
`repo` value (e.g. repo=thawed/x). Modes: thawed, frozen, error503, missingheader, hang."""
import json
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):  # quiet
        pass

    def do_GET(self):
        q = parse_qs(urlparse(self.path).query)
        repo = (q.get('repo') or ['thawed/x'])[0]
        mode = repo.split('/')[0]

        if mode == 'hang':
            time.sleep(30)
            return
        if mode == 'error503':
            self.send_response(503)
            self.end_headers()
            self.wfile.write(b'{"error":{"code":"maintenance"}}')
            return

        body = {
            'frozen': mode == 'frozen',
            'allowDeployments': mode != 'frozen',
            'reason': 'Black Friday freeze' if mode == 'frozen' else None,
            'endsAt': '2026-12-01T09:00:00.000Z' if mode == 'frozen' else None,
        }
        self.send_response(200)
        self.send_header('content-type', 'application/json')
        if mode != 'missingheader':
            self.send_header('Fwozen-Frozen', 'true' if mode == 'frozen' else 'false')
        self.end_headers()
        self.wfile.write(json.dumps(body).encode())


if __name__ == '__main__':
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8199
    ThreadingHTTPServer(('127.0.0.1', port), Handler).serve_forever()

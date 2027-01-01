from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from functools import partial
from pathlib import Path
import sys, json

class FixtureHandler(SimpleHTTPRequestHandler):
    def do_GET(self):
        if self.path == '/api/admin/studio/state':
            authorization=self.headers.get('Authorization')
            accepted=authorization in ['Bearer fixture-backend-secret-test-only-12345','Bearer malformed-backend-secret-test-only-12345']
            self.send_response(200 if accepted else 401)
            self.send_header('Content-Type','application/json');self.end_headers()
            state={'games':[], 'server_time':1800000000} if authorization=='Bearer fixture-backend-secret-test-only-12345' else {}
            self.wfile.write(json.dumps(state).encode());return
        super().do_GET()

server = ThreadingHTTPServer(('127.0.0.1', 0), partial(FixtureHandler, directory=sys.argv[1]))
Path(sys.argv[2]).write_text(str(server.server_port))
server.serve_forever()

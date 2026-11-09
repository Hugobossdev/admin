from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

root = Path('/home/hugo/Bureau/miadounou/admin/build/web')

class Handler(SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header('Cache-Control', 'no-store')
        super().end_headers()

print('Miadounou Admin build/web on http://localhost:3001', flush=True)
ThreadingHTTPServer(('127.0.0.1', 3001), partial(Handler, directory=str(root))).serve_forever()

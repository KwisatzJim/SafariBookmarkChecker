from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import os
import subprocess
import tempfile
import threading


class Fixture(BaseHTTPRequestHandler):
    release_stalled_requests = threading.Event()
    cancellation_started = threading.Event()

    def log_message(self, *args):
        pass

    def respond(self, status, length=0, location=None, typed=True):
        self.send_response(status)
        self.send_header('Content-Length', str(length))
        if typed:
            self.send_header('Content-Type', 'application/octet-stream')
        if location:
            self.send_header('Location', location)
        self.end_headers()
        self.wfile.flush()

    def do_HEAD(self):
        if self.path == '/cancel':
            self.cancellation_started.set()
            self.release_stalled_requests.wait(8)
        elif self.path == '/cancel-ready':
            self.respond(200 if self.cancellation_started.wait(5) else 500)
        else:
            self.respond(410 if self.path == '/gone' else 404)

    def do_GET(self):
        if self.path == '/redirect':
            self.respond(302, location='/head404')
        elif self.path in ('/headers-only', '/untyped-prefix'):
            if self.headers.get('Range') != 'bytes=0-0':
                self.respond(400)
                return
            # Both responses ignore Range and advertise 64 MiB. The typed
            # response sends no body. The untyped response sends only a
            # short prefix for Foundation's MIME sniffing.
            typed = self.path == '/headers-only'
            self.respond(200, length=64 * 1024 * 1024, typed=typed)
            if not typed:
                try:
                    self.wfile.write(b'<html><body>' + b'fixture ' * 256)
                    self.wfile.flush()
                except (BrokenPipeError, ConnectionResetError):
                    return
            self.release_stalled_requests.wait(8)
        elif self.path == '/missing':
            self.respond(404)
        else:
            self.respond(200)


def main():
    project = Path(__file__).resolve().parents[1]
    env = dict(os.environ)
    env.setdefault('DEVELOPER_DIR', '/Applications/Xcode.app/Contents/Developer')
    with tempfile.TemporaryDirectory() as directory:
        build = Path(directory)
        executable = build / 'BookmarkProbeValidation'
        subprocess.run(
            ['xcrun', 'swiftc', '-swift-version', '6', '-parse-as-library',
             '-module-cache-path', str(build / 'ModuleCache'),
             str(project / 'SafariBookmarkChecker/Bookmark.swift'),
             str(project / 'SafariBookmarkChecker/BookmarkValidator.swift'),
             str(project / 'Tests/BookmarkProbeValidation.swift'),
             '-o', str(executable)],
            env=env, check=True,
        )
        with ThreadingHTTPServer(('127.0.0.1', 0), Fixture) as server:
            threading.Thread(target=server.serve_forever, daemon=True).start()
            try:
                subprocess.run(
                    [str(executable), f'http://127.0.0.1:{server.server_port}'],
                    check=True, timeout=25,
                )
            finally:
                Fixture.release_stalled_requests.set()
                server.shutdown()


if __name__ == '__main__':
    main()

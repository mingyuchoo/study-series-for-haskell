import sys
from functools import partial
from http import HTTPStatus
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import quote


class DocumentHandler(SimpleHTTPRequestHandler):
    def __init__(self, *args, document_name, **kwargs):
        self.document_path = f"/{quote(document_name)}"
        super().__init__(*args, **kwargs)

    def send_head(self):
        if self.path.partition("?")[0] == "/":
            self.send_response(HTTPStatus.FOUND)
            self.send_header("Location", self.document_path)
            self.send_header("Content-Length", "0")
            self.end_headers()
            return None

        return super().send_head()


def main():
    project_root = Path(__file__).resolve().parent.parent
    document = project_root / "2013-04-17-functors,_applicatives,_and_monads_in_pictures.html"
    if not document.is_file():
        sys.exit(f"HTML document not found: {document}")

    host, port = "127.0.0.1", 8000
    url = f"http://{host}:{port}/"
    handler = partial(
        DocumentHandler, directory=str(project_root), document_name=document.name
    )

    try:
        server = ThreadingHTTPServer((host, port), handler)
    except OSError as error:
        sys.exit(f"Could not start the server at {url}: {error}")

    with server:
        try:
            print(url, flush=True)
            server.serve_forever()
        except KeyboardInterrupt:
            return


if __name__ == "__main__":
    main()

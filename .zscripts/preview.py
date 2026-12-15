#!/usr/bin/env python3
"""Static preview server for the design prototypes in design_preview/.

The phone prototypes are plain HTML with local fonts, so they need nothing more
than a file server. Two details matter for the in-app preview pane:

* it binds 0.0.0.0 so the proxied preview URL can reach it,
* "/" serves the current prototype instead of handing back a directory listing.

Usage:  python3 .zscripts/preview.py [--port 8080] [--page fluid-motion.html]
"""

from __future__ import annotations

import argparse
import http.server
import os
import posixpath
from functools import partial

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PREVIEW_DIR = os.path.join(REPO_ROOT, "design_preview")


class PreviewHandler(http.server.SimpleHTTPRequestHandler):
    """Serve the preview directory, mapping "/" onto the chosen prototype."""

    extensions_map = {
        **http.server.SimpleHTTPRequestHandler.extensions_map,
        ".ttf": "font/ttf",
        ".otf": "font/otf",
        ".woff": "font/woff",
        ".woff2": "font/woff2",
        ".html": "text/html; charset=utf-8",
        ".js": "text/javascript; charset=utf-8",
    }

    default_page = "fluid-motion.html"

    def _resolve_default_page(self) -> None:
        path = posixpath.normpath(self.path.split("?", 1)[0].split("#", 1)[0])
        if path in ("/", "/index.html", "."):
            self.path = "/" + self.default_page

    def do_GET(self) -> None:  # noqa: N802 (http.server naming)
        self._resolve_default_page()
        super().do_GET()

    def do_HEAD(self) -> None:  # noqa: N802
        self._resolve_default_page()
        super().do_HEAD()

    def end_headers(self) -> None:
        # Design work changes constantly; never let the preview pane cache a
        # previous revision of a prototype.
        self.send_header("Cache-Control", "no-store, max-age=0")
        super().end_headers()

    def log_message(self, fmt: str, *args) -> None:  # keep the log tail readable
        if self.path not in ("/favicon.ico",):
            super().log_message(fmt, *args)


def main() -> None:
    parser = argparse.ArgumentParser(description="Serve the Lab Wizard design previews.")
    parser.add_argument("--port", type=int, default=int(os.environ.get("PORT", "8080")))
    parser.add_argument("--page", default="fluid-motion.html", help="page served at /")
    parser.add_argument("--host", default="0.0.0.0")
    args = parser.parse_args()

    if not os.path.isfile(os.path.join(PREVIEW_DIR, args.page)):
        raise SystemExit(f"missing preview page: design_preview/{args.page}")

    handler = partial(PreviewHandler, directory=PREVIEW_DIR)
    PreviewHandler.default_page = args.page

    os.chdir(PREVIEW_DIR)
    with http.server.ThreadingHTTPServer((args.host, args.port), handler) as httpd:
        print(f"Lab Wizard design preview → http://{args.host}:{args.port}/  ({args.page})", flush=True)
        try:
            httpd.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == "__main__":
    main()

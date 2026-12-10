import json
import tempfile
import threading
import unittest
import urllib.error
import urllib.request
from pathlib import Path
from http.server import ThreadingHTTPServer
from bridge import make_handler


class BridgeTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        (self.root / "demo.mp4").write_bytes(b"test-video-bytes")
        (self.root / "private.txt").write_text("not shared")
        self.server = ThreadingHTTPServer(("127.0.0.1", 0), make_handler(self.root, "test-token"))
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()
        self.base = f"http://127.0.0.1:{self.server.server_port}"

    def tearDown(self):
        self.server.shutdown()
        self.server.server_close()
        self.thread.join()
        self.temp.cleanup()

    def get(self, path, token="test-token"):
        req = urllib.request.Request(self.base + path, headers={"Authorization": "Bearer " + token})
        return urllib.request.urlopen(req, timeout=5)

    def test_authentication(self):
        with self.assertRaises(urllib.error.HTTPError) as result:
            self.get("/library", "wrong")
        self.assertEqual(result.exception.code, 401)

    def test_catalog_and_download(self):
        with self.get("/library") as response:
            videos = json.load(response)
        self.assertEqual(len(videos), 1)
        self.assertEqual(videos[0]["name"], "demo")
        with self.get("/video/" + videos[0]["id"]) as response:
            self.assertEqual(response.read(), b"test-video-bytes")

    def test_paths_not_exposed(self):
        for path in ["/private.txt", "/video/../private.txt", "/video/%2e%2e%2fprivate.txt"]:
            with self.assertRaises(urllib.error.HTTPError) as result:
                self.get(path)
            self.assertEqual(result.exception.code, 404)

    def test_catalog_refresh(self):
        (self.root / "second.MOV").write_bytes(b"second")
        with self.get("/library") as response:
            self.assertEqual(len(json.load(response)), 2)


if __name__ == "__main__":
    unittest.main()

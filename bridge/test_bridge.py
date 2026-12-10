import json
import tempfile
import threading
import unittest
import urllib.error
import urllib.request
from pathlib import Path
from http.server import ThreadingHTTPServer
from bridge import make_handler, Pairing


class BridgeTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        (self.root / "demo.mp4").write_bytes(b"test-video-bytes")
        (self.root / "private.txt").write_text("not shared")
        self.pairing = Pairing("test-token", pin="1234")
        self.server = ThreadingHTTPServer(("127.0.0.1", 0), make_handler(self.root, "test-token", self.pairing))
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

    def test_pair_then_download_catalog(self):
        req = urllib.request.Request(self.base + "/pair", data=b'{"pin":"1234"}', headers={"Content-Type": "application/json"})
        with urllib.request.urlopen(req, timeout=5) as response:
            token = json.load(response)["token"]
        with self.get("/library", token) as response:
            self.assertEqual(len(json.load(response)), 1)

    def test_malformed_pairing(self):
        req = urllib.request.Request(self.base + "/pair", data=b'[]')
        with self.assertRaises(urllib.error.HTTPError) as result:
            urllib.request.urlopen(req, timeout=5)
        self.assertEqual(result.exception.code, 400)


class PairingTests(unittest.TestCase):
    def test_pin_expires(self):
        now = [0]
        pairing = Pairing("token", pin="0123", now=lambda: now[0])
        self.assertEqual(pairing.exchange("0123")[0], 200)
        now[0] = 600
        self.assertEqual(pairing.exchange("0123")[0], 410)

    def test_failed_attempts_throttled_then_recover(self):
        now = [0]
        pairing = Pairing("token", pin="0123", now=lambda: now[0])
        for _ in range(5):
            self.assertEqual(pairing.exchange("wrong")[0], 401)
        self.assertEqual(pairing.exchange("0123")[0], 429)
        now[0] = 61
        self.assertEqual(pairing.exchange("0123")[0], 200)


if __name__ == "__main__":
    unittest.main()

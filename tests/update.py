"""Use the actual built installer and a simulated GitHub response, never the network."""
import hashlib
import json
import runpy
import sys
import urllib.request
from pathlib import Path
from urllib.error import HTTPError

package = Path("dist/Steam-LinFix-installer.tar.gz").read_bytes()
asset = dict(name="Steam-LinFix-installer.tar.gz", size=len(package), state="uploaded",
             digest="sha256:" + hashlib.sha256(package).hexdigest())
release = dict(tag_name="v1.2.3", draft=False, prerelease=False, assets=[asset])
requests = []


class Response:
    def __init__(self, data):
        self.data = data

    def __enter__(self):
        return self

    def __exit__(self, *args):
        pass

    def read(self, size):
        return self.data[:size]


class GitHub:
    def open(self, req, timeout):
        url = req.full_url
        requests.append(url)
        if url == "https://api.github.com/repos/just1elio/steam-linfix/releases/latest":
            if scenario == "unpublished":
                raise HTTPError(url, 404, "Not Found", {}, None)
            if scenario == "offline":
                raise urllib.error.URLError("offline")
            return Response(json.dumps(release).encode())
        assert url == "https://github.com/just1elio/steam-linfix/releases/download/v1.2.3/" + asset["name"]
        return Response(package if scenario != "corrupt" else b"X" + package[1:])


urllib.request.build_opener = lambda *args: GitHub()
scenario = sys.argv[1]
if scenario == "missing":
    release["assets"] = []
if scenario == "preview":
    release["prerelease"] = True
if scenario == "nohash":
    asset.pop("digest")
if scenario == "malformed":
    package = b"bad archive"
    asset.update(size=len(package), digest="sha256:" + hashlib.sha256(package).hexdigest())
sys.argv = sys.argv[2:]
runpy.run_path(sys.argv[0], run_name="__main__")
assert len(requests) == (1 if scenario == "offline" else 2)

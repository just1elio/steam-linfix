# Steam LinFix. Copyright (C) 2026 Elio. SPDX-License-Identifier: AGPL-3.0-only
"""Install the latest stable release, including when repairing the same version."""
import base64
import hashlib
from http.client import IncompleteRead, RemoteDisconnected
import io
import json
import re
import shutil
import subprocess
import ssl
import sys
import tarfile
import tempfile
from pathlib import Path
from urllib.error import HTTPError, URLError
from urllib.parse import quote, urlsplit
from urllib.request import HTTPRedirectHandler, Request, build_opener

REPO = "just1elio/steam-linfix"
API = "https://api.github.com/repos/" + REPO + "/releases/latest"
ASSET = "Steam-LinFix-installer.tar.gz"
LIMIT = 64 * 1024 * 1024
REQUIRED = {"install.sh", "uninstall.sh", "backend/main.lua", "backend/userfix.lua",
            "backend/menu-addition.js", "defaults/defaults.json", "defaults/fix.so"}


class GitHubRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        url = urlsplit(newurl)
        if url.scheme != "https" or url.netloc not in {
            "api.github.com", "github.com", "release-assets.githubusercontent.com",
            "objects.githubusercontent.com"
        }:
            raise ValueError("Unexpected download redirect.")
        return super().redirect_request(req, fp, code, msg, headers, newurl)


def fetch(url, limit):
    req = Request(url, headers={"User-Agent": "Steam-LinFix-Updater"})
    with build_opener(GitHubRedirect).open(req, timeout=30) as response:
        data = response.read(limit + 1)
    if not data or len(data) > limit:
        raise ValueError("Invalid download size.")
    return data


def download():
    release = json.loads(fetch(API, 2 * 1024 * 1024))
    if release["draft"] or release["prerelease"]:
        raise ValueError("No stable release available.")
    matches = [a for a in release["assets"] if a["name"] == ASSET and a["state"] == "uploaded"]
    if len(matches) != 1:
        raise ValueError("The latest release is missing " + ASSET)
    asset = matches[0]
    digest = asset.get("digest") or ""
    if not re.fullmatch(r"sha256:[0-9a-f]{64}", digest) or not 0 < asset["size"] <= LIMIT:
        raise ValueError("Missing or invalid GitHub asset checksum or size.")
    tag = quote(release["tag_name"], safe="")
    url = f"https://github.com/{REPO}/releases/download/{tag}/{ASSET}"
    data = fetch(url, asset["size"])
    if len(data) != asset["size"] or "sha256:" + hashlib.sha256(data).hexdigest() != digest:
        raise ValueError("Installer verification failed.")
    return data


def unpack(data, dest):
    # Read the embedded payload only. Never launch the desktop file or setup UI again.
    with tarfile.open(fileobj=io.BytesIO(data), mode="r:gz") as archive:
        item = archive.next()
        if not item or item.name != "Steam-LinFix-installer.desktop" or not item.isfile() or not 0 < item.size <= 2*LIMIT:
            raise ValueError("Invalid installer archive.")
        desktop = archive.extractfile(item).read()
    payload = base64.b64decode(b"".join(line[3:] for line in desktop.splitlines()
                                       if line.startswith(b"#P ")), validate=True)
    seen = set()
    total = 0
    with tarfile.open(fileobj=io.BytesIO(payload), mode="r:gz") as archive:
        for item in archive:
            if item.isdir():
                continue
            if not item.isfile() or not item.name.startswith("installer/"):
                raise ValueError("Unexpected archive entry.")
            name = item.name[len("installer/"):]
            if name in ("setup.sh", "update.py"):
                continue
            total += item.size
            if (name in seen or total > LIMIT or item.size <= 0 or
                    (name not in REQUIRED and not re.fullmatch(r"defaults/[^/]+", name))
                    or name in ("defaults/.", "defaults/..")):
                raise ValueError("Invalid installer contents.")
            seen.add(name)
            target = dest / name
            target.parent.mkdir(exist_ok=True)
            with target.open("xb") as out:
                shutil.copyfileobj(archive.extractfile(item), out)
    if not REQUIRED <= seen:
        raise ValueError("Incomplete installer.")
    config = json.loads((dest / "defaults/defaults.json").read_bytes())
    if "fix.so" not in config.get("files", []) or not config.get("line"):
        raise ValueError("Missing default settings.")


def update(install):
    try:
        data = download()
    except HTTPError:
        raise
    except (URLError, ConnectionError, TimeoutError, IncompleteRead, RemoteDisconnected) as exc:
        # Only a fresh install can fall back. Never bypass TLS or checksum failures.
        reason = getattr(exc, "reason", exc)
        if not install or isinstance(reason, ssl.SSLError):
            raise
        subprocess.run(["bash", str(Path(__file__).with_name("install.sh"))], check=True)
        return
    with tempfile.TemporaryDirectory(prefix="steam-linfix-") as tmp:
        dest = Path(tmp)
        unpack(data, dest)
        script = str(dest / "install.sh")
        subprocess.run(["bash", "-n", script], check=True)
        subprocess.run(["bash", script], check=True)


if __name__ == "__main__":
    try:
        update(sys.argv[1:] == ["install"])
    except HTTPError as e:
        sys.exit("No published release or installer found." if e.code == 404 else
                 f"GitHub returned HTTP {e.code}. Please try again later.")
    except (OSError, ValueError, KeyError, TypeError, tarfile.TarError, EOFError,
            subprocess.CalledProcessError) as e:
        sys.exit(f"Update failed: {e}")

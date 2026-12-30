#!/usr/bin/env python3
"""Zips PackRat/ and uploads it to CurseForge as a release, with this version's notes."""
import json, os, re, sys, time, urllib.error, urllib.request, uuid, zipfile

SITE = os.environ.get("CF_SITE", "https://wow.curseforge.com")
PROJECT = "1898281"
KEY = os.environ.get("CF_API_KEY", "").strip()  # a pasted secret often ends in a line break
FOREVER = 88568  # CurseForge's "game version type" for WoW Forever


def fail(message):
    sys.exit("::error::" + message)


def read(path):
    with open(path, encoding="utf-8-sig") as f:
        return f.read().replace("\r\n", "\n")


def call(path, data=None, content_type=None):
    headers = {"x-api-token": KEY, "User-Agent": "PackRat-release"}
    if content_type:
        headers["Content-Type"] = content_type
    try:
        with urllib.request.urlopen(urllib.request.Request(SITE + path, data, headers), timeout=120) as r:
            return json.load(r)
    except urllib.error.HTTPError as e:
        fail("CurseForge said %s: %s" % (e.code, e.read().decode(errors="replace")[:500]))


if not KEY:
    fail("The CF_API_KEY secret is missing")

toc = read("PackRat/PackRat.toc")
version = re.search(r"^## Version:\s*(\S+)", toc, re.M).group(1)
interface = int(re.search(r"^## Interface:\s*(\d+)", toc, re.M).group(1))
game = "%d.%d.%d" % (interface // 10000, interface // 100 % 100, interface % 100)

notes = re.search(r"^## Pack Rat v%s\n(.*?)(?=^## |\Z)" % re.escape(version), read("CHANGELOG.md"), re.M | re.S)
if not notes or not notes.group(1).strip():
    fail("CHANGELOG.md has no notes for " + version)

ids = [v["id"] for v in call("/api/game/wow/versions") if v["gameVersionTypeID"] == FOREVER and v["name"] == game]
if not ids:
    fail("CurseForge has no WoW Forever version " + game)

with zipfile.ZipFile("PackRat.zip", "w", zipfile.ZIP_DEFLATED) as z:
    for folder, _, files in sorted(os.walk("PackRat")):
        for name in sorted(files):
            z.write(os.path.join(folder, name))

metadata = {
    "displayName": "Pack Rat v" + version,
    "gameVersions": ids,
    "releaseType": "release",
    "changelog": notes.group(1).strip(),
    "changelogType": "markdown",
}
edge = uuid.uuid4().hex
with open("PackRat.zip", "rb") as f:
    body = b"".join([
        ('--%s\r\nContent-Disposition: form-data; name="metadata"\r\n\r\n' % edge).encode(),
        json.dumps(metadata).encode(),
        ('\r\n--%s\r\nContent-Disposition: form-data; name="file"; filename="PackRat.zip"\r\n'
         'Content-Type: application/zip\r\n\r\n' % edge).encode(),
        f.read(),
        ("\r\n--%s--\r\n" % edge).encode(),
    ])
result = call("/api/projects/%s/upload-file" % PROJECT, body, "multipart/form-data; boundary=" + edge)
print("Uploaded Pack Rat v%s for %s, CurseForge file %s" % (version, game, result["id"]))

"""Validate the exact static directory uploaded to Pages, without network access."""

import json
import re
import struct
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import unquote, urljoin, urlsplit
from xml.etree import ElementTree

ROOT = Path(__file__).resolve().parent / "public"
# Pages URLs are case-sensitive even on a case-insensitive checkout.
FILES = {path.relative_to(ROOT).as_posix() for path in ROOT.rglob("*") if path.is_file()}
HOME = "https://lu-zhengda.github.io/fold/"
LATEST = "https://github.com/lu-zhengda/fold/releases/latest"


def require(condition, message):
    if not condition:
        raise SystemExit(message)


class Page(HTMLParser):
    def __init__(self):
        super().__init__()
        self.in_head = False
        self.bing_tags = []
        self.google_tags = []
        self.ids = set()
        self.urls = []
        self.fields = {}
        self.collect = None

    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        if tag in ("head", "body"):
            self.in_head = tag == "head"
        if "id" in a:
            self.ids.add(a["id"])
        for key in ("href", "src"):
            if key in a:
                self.urls.append(a[key])
        if "srcset" in a:
            self.urls.extend(item.strip().split(" ")[0] for item in a["srcset"].split(","))
        if tag == "meta":
            if a.get("name") == "msvalidate.01":
                require(self.in_head, "Bing verification must be in <head>")
                self.bing_tags.append(a.get("content"))
            if a.get("name") == "google-site-verification":
                require(self.in_head, "Google verification must be in <head>")
                self.google_tags.append(a.get("content"))
            self.fields[a.get("property", a.get("name"))] = a.get("content", "")
        if tag == "link":
            self.fields[a.get("rel")] = a.get("href", "")
        if tag == "a" and "download" in a.get("class", "").split():
            self.fields["download"] = a.get("href")
        if tag == "title" or (tag == "script" and a.get("type") == "application/ld+json"):
            self.collect = tag

    def handle_data(self, data):
        if self.collect:
            self.fields[self.collect] = data.strip()

    def handle_endtag(self, tag):
        if tag == "head":
            self.in_head = False
        if tag == self.collect:
            self.collect = None


def check_url(url):
    require(url, "Empty link or asset URL")
    target = urlsplit(urljoin(HOME, url))
    if target.netloc != urlsplit(HOME).netloc:
        require(target.scheme == "https" and target.netloc, f"Unexpected URL {url}")
        return
    path = unquote(target.path)
    require(path.startswith("/fold/"), f"Outside project site: {url}")
    name = path[len("/fold/"):] or "index.html"
    require(name in FILES and ROOT in (ROOT / name).resolve().parents, f"Missing asset: {url}")
    if target.fragment:
        require(unquote(target.fragment) in page.ids, f"Missing anchor: {url}")


page = Page()
page.feed((ROOT / "index.html").read_text())
page.close()
require(page.bing_tags == ["35E64F329BCFF538F6612297A442FCBF"],
        "Expected exactly one matching Bing verification tag")
require(page.google_tags == ["IBqdV9aHddkKjitGYIK5drm7v_cNhh1giMiYsEMXEpc"],
        "Expected exactly one matching Google verification tag")
fields = page.fields
for key in ("title", "description", "canonical", "icon", "stylesheet", "og:title",
            "og:type", "og:url", "og:description", "og:image", "twitter:card",
            "twitter:title", "twitter:description", "twitter:image", "script"):
    require(fields.get(key, "").strip(), f"Missing {key}")
require(fields["canonical"] == fields["og:url"] == HOME, "Incorrect canonical URL")
require(fields["og:image"] == fields["twitter:image"] == HOME + "share.png", "Wrong card URL")
require(fields.get("download") == LATEST, "Download must point to the latest release")
app = json.loads(fields["script"])
require(app["@type"] == "SoftwareApplication" and app["operatingSystem"] == "macOS"
        and app["offers"]["price"] == 0 and app["downloadUrl"] == LATEST, "Invalid app data")
for url in page.urls + [fields["og:image"]]:
    check_url(url)
for css in ROOT.rglob("*.css"):
    for url in re.findall(r"""url\(\s*['"]?([^'")\s]+)""", css.read_text()):
        check_url(urljoin(css.relative_to(ROOT).as_posix(), url))
with (ROOT / "share.png").open("rb") as image:
    require(struct.unpack(">II", image.read(24)[16:]) == (1200, 630), "Wrong card dimensions")
sitemap = ElementTree.parse(ROOT / "sitemap.xml")
require(sitemap.findtext("{*}url/{*}loc") == HOME, "Incorrect sitemap location")
require("Sitemap: " + HOME + "sitemap.xml" in (ROOT / "robots.txt").read_text().splitlines(),
        "Incorrect robots sitemap")
print("Site check passed")

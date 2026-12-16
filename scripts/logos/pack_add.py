#!/usr/bin/env python3
"""Adds services' logos to Pausely/Resources/BrandIcons.pack, the logos the app ships with.

    python3 scripts/logos/pack_add.py claude.ai coupang.com …      # add the ones the pack lacks
    python3 scripts/logos/pack_add.py --replace claude.ai           # fetch again and replace
    python3 scripts/logos/pack_add.py --check claude.ai coupang.com # report only, write nothing
    python3 scripts/logos/pack_add.py --list                        # every domain in the pack
    python3 scripts/logos/pack_add.py --save /tmp/look a.com b.com  # write PNGs to look at first …
    python3 scripts/logos/pack_add.py --load /tmp/look              # … then pack the ones kept

Each logo is the service's own, in the order the app asks (ServiceLogoView's LogoStore): the touch
icon at the root of its site (with and without www.), the favicon, then the icons its front page
names in its head. Unlike the app, which asks nothing of any other server, this tool also takes a
head icon kept on the service's own image server (Naver's pstatic.net, Melon's melon.co.kr): it runs
on a developer's Mac, so no one's list is revealed, and the page that names it is the service's
own (a front page that lands on another site is not read). The largest that reads as an image of
32 pixels or more is kept, made a PNG of at most 64 by 64 with macOS `sips`, and written
under the domain, as the rest of the pack is. Nothing about anyone is sent: a plain browser-like
request for a public image.

The pack: "PBI1", a little-endian UInt32 count, then for each logo a UInt16 domain length, the
domain in UTF-8, a UInt32 image length and the PNG (BundledBrandIcons reads it).
"""
import argparse, html, pathlib, re, struct, subprocess, sys, tempfile, urllib.parse

ROOT = pathlib.Path(__file__).resolve().parents[2]
PACK = ROOT / "Pausely/Resources/BrandIcons.pack"
AGENT = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.6 Safari/605.1.15"


def read_pack():
    blob = PACK.read_bytes()
    assert blob[:4] == b"PBI1", "not a brand icon pack"
    count, offset, entries = struct.unpack("<I", blob[4:8])[0], 8, {}
    for _ in range(count):
        size = struct.unpack("<H", blob[offset:offset + 2])[0]; offset += 2
        domain = blob[offset:offset + size].decode(); offset += size
        length = struct.unpack("<I", blob[offset:offset + 4])[0]; offset += 4
        entries[domain] = blob[offset:offset + length]; offset += length
    assert offset == len(blob), "the pack has bytes after its last logo"
    return entries


def write_pack(entries):
    out = bytearray(b"PBI1") + struct.pack("<I", len(entries))
    for domain, image in entries.items():
        name = domain.encode()
        out += struct.pack("<H", len(name)) + name + struct.pack("<I", len(image)) + image
    PACK.write_bytes(bytes(out))


VERBOSE = False


def fetch(url, limit=2_000_000):
    """(final address, body) for a 2xx answer, else (None, None). By curl: once this Python (Xcode's)
    has made a request itself, every sips it starts dies on a signal (seen 2026-12-16)."""
    with tempfile.NamedTemporaryFile() as body:
        for _ in range(2):
            run = subprocess.run(["/usr/bin/curl", "-sL", "--proto", "=https", "-A", AGENT, "-H", "Accept: */*", "-m", "30",
                                  "--max-filesize", str(limit), "-o", body.name, "-w", "%{http_code} %{url_effective}", url],
                                 capture_output=True, text=True)
            code, _, final = run.stdout.partition(" ")
            if run.returncode == 0 and code.startswith("2"):
                return final, pathlib.Path(body.name).read_bytes()[:limit]
            if VERBOSE:
                print(f"    {url}: {code or 'no answer'} (curl {run.returncode})")
            if run.returncode == 0:
                return None, None
    return None, None


def own_site(url, domain):
    host = (urllib.parse.urlparse(url).hostname or "").lower()
    return host == domain or host.endswith("." + domain)


LINK_TAG = re.compile(r"<link\b[^>]*>", re.IGNORECASE)
ATTRIBUTE = re.compile(r"""([a-zA-Z-]+)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))""")


def page_icons(text):
    """(size, address) of every icon a page links to, read by pattern: an HTML parser stopped at an
    early </head> or an unclosed script (melon.com) and missed the touch icon after it."""
    icons = []
    for tag in LINK_TAG.findall(text):
        values = {m.group(1).lower(): next(g for g in m.groups()[1:] if g is not None) for m in ATTRIBUTE.finditer(tag)}
        rel, href = values.get("rel", "").lower(), html.unescape(values.get("href", ""))
        if "icon" in rel and "mask-icon" not in rel and href:
            sizes = re.findall(r"(\d+)x\d+", values.get("sizes", ""))
            icons.append((max(map(int, sizes)) if sizes else (180 if "apple" in rel else 0), href))
    return icons


def sips(*arguments):
    """sips, asked again when it crashes: on this Mac it sometimes dies on a signal (exit -11) with an
    image it reads the next time."""
    for _ in range(4):
        run = subprocess.run(["/usr/bin/sips", *arguments], capture_output=True, text=True,
                             env={"PATH": "/usr/bin:/bin", "HOME": str(pathlib.Path.home())})
        if run.returncode >= 0:
            return run
    return run


def as_png(data, folder):
    """The image as a PNG of at most 64 by 64, and its width before, or (None, width) if it is not one."""
    # sips tells an icon file from its name, not its bytes: name it from the bytes.
    head = data[:16].lstrip()
    kind = ("png" if head.startswith(b"\x89PNG") else "ico" if head.startswith(b"\x00\x00\x01\x00")
            else "jpg" if head.startswith(b"\xff\xd8") else "gif" if head.startswith(b"GIF8")
            else "webp" if head[:4] == b"RIFF" and data[8:12] == b"WEBP"
            else "svg" if b"<svg" in data[:600].lower() else None)
    if kind is None:
        return None, 0
    source, target = pathlib.Path(folder) / f"in.{kind}", pathlib.Path(folder) / "out.png"
    source.write_bytes(data)
    target.unlink(missing_ok=True)
    probe = sips("-g", "pixelWidth", "-g", "pixelHeight", str(source))
    sizes = re.findall(r"pixel(?:Width|Height): (\d+)", probe.stdout)
    if probe.returncode != 0 or len(sizes) != 2:
        return None, 0
    width, height = map(int, sizes)
    if min(width, height) < 32:
        return None, width
    edge = min(64, width, height)
    made = sips("-s", "format", "png", "-z", str(edge), str(edge), str(source), "--out", str(target))
    if made.returncode != 0 or not target.exists():
        return None, width
    return target.read_bytes(), width


def logo(domain):
    tried = [f"https://{domain}/apple-touch-icon.png", f"https://www.{domain}/apple-touch-icon.png", f"https://{domain}/favicon.ico"]
    declared = set()
    for page in (f"https://{domain}/", f"https://www.{domain}/"):
        final, body = fetch(page, 400_000)
        if not body or not own_site(final, domain):
            continue
        named = sorted(page_icons(body.decode("utf-8", "replace")), key=lambda icon: -icon[0])
        declared = {urllib.parse.urljoin(final, href) for _, href in named}
        tried += [urllib.parse.urljoin(final, href) for _, href in named]
        break
    best = (None, 0, None)
    with tempfile.TemporaryDirectory() as folder:
        for url in dict.fromkeys(tried):
            final, data = fetch(url)
            if not data or not (own_site(final or url, domain) or url in declared):
                continue
            png, width = as_png(data, folder)
            if VERBOSE:
                print(f"    {final or url}: {len(data)} bytes, {width}px, {'kept' if png else 'not an image of 32px or more'}")
            if png and width > best[1]:
                best = (png, width, final or url)
            if best[1] >= 120:
                break
    return best


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("domains", nargs="*")
    parser.add_argument("--replace", action="store_true")
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--list", action="store_true")
    parser.add_argument("--verbose", action="store_true")
    parser.add_argument("--save", metavar="DIR", help="write each logo to DIR/<domain>.png to look at, not to the pack")
    parser.add_argument("--load", metavar="DIR", help="add every DIR/<domain>.png (looked at first) to the pack")
    args = parser.parse_args()
    global VERBOSE
    VERBOSE = args.verbose
    entries = read_pack()
    if args.list:
        print("\n".join(sorted(entries)))
        return
    if args.load:
        folder = pathlib.Path(args.load)
        for image in sorted(folder.glob("*.png")):
            if image.stem in entries and not args.replace:
                print(f"{image.stem}: already in the pack")
                continue
            entries[image.stem] = image.read_bytes()
            print(f"{image.stem}: added")
        write_pack(entries)
        return
    added, failed = 0, []
    for domain in args.domains:
        domain = domain.lower().removeprefix("www.")
        if domain in entries and not args.replace:
            print(f"{domain}: already in the pack")
            continue
        png, width, source = logo(domain)
        if not png:
            failed.append(domain)
            print(f"{domain}: NO LOGO on its own site")
            continue
        print(f"{domain}: {width}px from {source}", flush=True)
        if args.save:
            pathlib.Path(args.save).mkdir(parents=True, exist_ok=True)
            (pathlib.Path(args.save) / f"{domain}.png").write_bytes(png)
        elif not args.check:
            entries[domain] = png
            added += 1
    if added:
        write_pack(entries)
    print(f"{added} written, {len(failed)} without a logo: {' '.join(failed)}")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()

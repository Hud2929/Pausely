#!/usr/bin/env python3
"""Reads companies' own pages about cancelling, for the cancel guides (scripts/cancel/guides.py).

    python3 scripts/cancel/page.py read URL [--find WORD …] [--render] [--all]
        The page's text and its links. By default only the lines near words about cancelling;
        --find gives other words, --all the whole page. --render loads it in a throwaway headless
        Chrome, for pages that are empty without scripts.
    python3 scripts/cancel/page.py help HOST "cancel subscription"
        Searches a help centre that runs on Zendesk through its public article API
        (HOST such as help.brevo.com). Prints each article's address, title and the lines about cancelling.
    python3 scripts/cancel/page.py sitemap DOMAIN
        The site's own list of its pages (robots.txt, sitemap.xml, on its help subdomains too): those about
        cancelling first, then billing, membership, terms and contact.
    python3 scripts/cancel/page.py probe URL …
        Whether an address exists: asks for it and for a made-up address beside it. "exists" when the
        two answer differently, "unproven" when the site answers everything alike (a sign-in wall or a
        one-page app), "gone" for 404/410 or no such domain.

Every page is asked for once and kept in ~/Library/Caches/pausely-pages for 14 days. The request is
a plain browser-like one that carries nothing about anyone. A site that refuses is left alone.
"""
import contextlib, fcntl, gzip, hashlib, http.client, html, html.parser, json, os, pathlib, re, shutil, socket, ssl, subprocess, sys, tempfile, time
import urllib.error, urllib.parse, urllib.request

CACHE = pathlib.Path(os.environ.get("PAUSELY_PAGE_CACHE", pathlib.Path.home() / "Library/Caches/pausely-pages"))
AGENT = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.6 Safari/605.1.15"
IPHONE = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.6 Mobile/15E148 Safari/604.1"
# A page that only says a program may not look. Its words are not the company's.
WALL = re.compile(r"just a moment|attention required|verify you are (?:a )?human|enable javascript and cookies|access denied|pardon our interruption|checking your browser|unusual traffic|we(?:.re| are) (?:having|experiencing) (?:a )?technical (?:issue|difficult)|^technical issue", re.I)
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
KEEP = 14 * 86400
ABOUT = r"cancel|unsubscri|terminat|auto-?renew|turn off|downgrad|deactivat|end (?:your|my) (?:sub|plan|member)|kündig|résili|resili|annul|disdi|disdett|opzeg|avslut|uppsäg|opsig|oppsig|解約|退会|해지|취소|取消|退订|إلغاء|отмен"
ZENDESK = re.compile(r"^https://([^/]+)/hc/(?:([A-Za-z-]+)/)?articles/(\d+)")


def fetch(url, timeout=20, agent=AGENT):
    """(status, final address, body). status is an int, or text when nothing answered."""
    key = CACHE / hashlib.sha256((url if agent == AGENT else "iphone " + url).encode()).hexdigest()[:32]
    if key.exists() and time.time() - key.stat().st_mtime < KEEP:
        saved = json.loads(gzip.decompress(key.read_bytes()))
        if not saved["body"].startswith(("\x1f\ufffd", "%PDF-")): return saved["status"], saved["final"], saved["body"]
    try:
        safe = urllib.parse.quote(url, safe=":/?#[]@!$&'()*+,;=%~")
        request = urllib.request.Request(safe, headers={
            "User-Agent": agent, "Accept": "text/html,application/json,*/*;q=0.8", "Accept-Language": "en,*;q=0.5"})
        with urllib.request.urlopen(request, timeout=timeout, context=ssl.create_default_context()) as answer:
            charset = answer.headers.get_content_charset() or "utf-8"
            try: raw = answer.read(6_000_000)
            except http.client.IncompleteRead as cut: raw = cut.partial
            if raw[:2] == b"\x1f\x8b":   # some servers zip a page nobody asked to have zipped
                raw = gzip.decompress(raw)
            if raw[:5] == b"%PDF-": raw, charset = pdf_text(raw), "utf-8"
            try: body = raw.decode(charset, "replace")
            except LookupError: body = raw.decode("utf-8", "replace")
            status, final = answer.status, answer.geturl()
    except urllib.error.HTTPError as error:
        status, final, body = error.code, error.geturl() or url, ""
    except urllib.error.URLError as error:
        status = "no such domain" if isinstance(error.reason, socket.gaierror) else f"no answer: {str(error.reason)[:60]}"
        final, body = url, ""
    except Exception as error:   # a broken certificate, a cut connection, a malformed answer
        status, final, body = f"no answer: {str(error)[:60]}", url, ""
    if isinstance(status, int) or status == "no such domain":
        save(key, status, final, body)
    return status, final, body


def pdf_text(raw):
    """A PDF's words as a bare page, read by macOS's own PDFKit."""
    with tempfile.TemporaryDirectory() as folder:
        file = pathlib.Path(folder) / "page.pdf"; file.write_bytes(raw)
        reader = pathlib.Path(folder) / "read.swift"
        reader.write_text('import PDFKit\nprint(PDFDocument(url: URL(fileURLWithPath: CommandLine.arguments[1]))?.string ?? "")')
        done = subprocess.run(["xcrun", "swift", str(reader), str(file)], capture_output=True, timeout=90)
    words = re.sub(r"\s+", " ", done.stdout.decode("utf-8", "replace"))
    return ("<html><body>" + "".join(f"<p>{html.escape(s)}</p>" for s in re.split(r"(?<=[.;:])\s", words)) + "</body></html>").encode()


def save(key, status, final, body):
    CACHE.mkdir(parents=True, exist_ok=True)
    part = key.with_suffix(f".{os.getpid()}")
    part.write_bytes(gzip.compress(json.dumps({"status": status, "final": final, "body": body}).encode(), 5))
    part.replace(key)


@contextlib.contextmanager
def one_of(places):
    """Waits for one of a few places, shared by every process, so that Chromes never pile up."""
    CACHE.mkdir(parents=True, exist_ok=True)
    while True:
        for place in range(places):
            lock = open(CACHE / f"render-{place}.lock", "w")
            try: fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except OSError: lock.close(); continue
            try: yield
            finally: lock.close()
            return
        time.sleep(0.4)


def render(url):
    """The page after its scripts ran, in a Chrome with an empty profile of its own."""
    key = CACHE / ("r" + hashlib.sha256(url.encode()).hexdigest()[:31])
    if key.exists() and time.time() - key.stat().st_mtime < KEEP:
        return json.loads(gzip.decompress(key.read_bytes()))["body"]
    if not pathlib.Path(CHROME).exists():
        return ""
    profile = tempfile.mkdtemp(prefix="pausely-page-")
    try:
      with one_of(1):
        body = subprocess.run([CHROME, "--headless=new", f"--user-data-dir={profile}", "--no-first-run", "--disable-gpu",
                               "--disable-extensions", "--mute-audio", "--virtual-time-budget=9000", "--timeout=20000",
                               "--dump-dom", url], capture_output=True, timeout=45).stdout.decode("utf-8", "replace")
    except subprocess.TimeoutExpired:
        body = ""
    finally:
        shutil.rmtree(profile, ignore_errors=True)
    if body:
        save(key, 200, url, body)
    return body


class Text(html.parser.HTMLParser):
    SKIP = {"script", "style", "noscript", "svg", "template"}
    LINES = {"p", "div", "li", "br", "tr", "h1", "h2", "h3", "h4", "h5", "h6", "section", "article", "td", "ul", "ol", "summary", "dt", "dd"}

    def __init__(self, base):
        super().__init__(convert_charrefs=True)
        self.base, self.out, self.links, self.skipping, self.link = base, [], [], 0, None

    def handle_starttag(self, tag, attrs):
        hidden = dict(attrs).get("data-cfemail")
        if hidden:   # an address a browser writes out by itself: the first byte is the key to the rest
            try: self.out.append(" " + bytes(b ^ bytes.fromhex(hidden)[0] for b in bytes.fromhex(hidden)[1:]).decode() + " ")
            except (ValueError, IndexError): pass
        if tag in self.SKIP: self.skipping += 1
        if tag in self.LINES: self.out.append("\n")
        if tag == "a":
            href = dict(attrs).get("href")
            self.link = [urllib.parse.urljoin(self.base, href), ""] if href and not href.startswith(("#", "javascript:")) else None

    def handle_endtag(self, tag):
        if tag in self.SKIP and self.skipping: self.skipping -= 1
        if tag in self.LINES: self.out.append("\n")
        if tag == "a" and self.link:
            self.links.append((self.link[0], " ".join(self.link[1].split())))
            self.link = None

    def handle_data(self, data):
        if self.skipping: return
        self.out.append(data)
        if self.link: self.link[1] += data


def strip(body, base):
    parser = Text(base)
    try: parser.feed(body)
    except Exception: pass
    lines = [" ".join(line.split()) for line in "".join(parser.out).split("\n")]
    return [line for line in lines if line], parser.links


def embedded(body):
    """Words kept in a page's own data (Next.js and the like), for help centres that draw with scripts."""
    found = []
    for script in re.findall(r"<script[^>]*(?:application/(?:ld\+)?json|__NEXT_DATA__)[^>]*>(.*?)</script>", body, re.S | re.I):
        for piece in re.findall(r'"((?:[^"\\]|\\.){25,})"', script):
            try: piece = json.loads(f'"{piece}"')
            except Exception: continue
            if re.search(ABOUT, piece, re.I):
                found += strip(piece, "")[0] if "<" in piece else [" ".join(piece.split())]
    return found


def page(url, rendered=False):
    """(status, final address, lines, links) of a page. A Zendesk article comes from its public API."""
    article = ZENDESK.match(url)
    if article:
        host, language, number = article.groups()
        status, final, body = fetch(f"https://{host}/api/v2/help_center/{(language or 'en-us').lower()}/articles/{number}.json")
        if status == 200:
            try:
                data = json.loads(body)["article"]
                lines, links = strip(data.get("body") or "", url)
                return 200, data.get("html_url") or url, [data.get("title") or data.get("name") or ""] + lines, links
            except (ValueError, KeyError): pass
    if rendered:
        body = render(url)
        lines, links = strip(body, url)
        return (200 if body else "nothing rendered"), url, lines + embedded(body), links
    status, final, body = fetch(url)
    lines, links = strip(body, final)
    return status, final, lines + embedded(body), links


def walled(lines):
    """Whether these are the words of a refusal, not of the page."""
    return len(" ".join(lines)) < 1500 and any(WALL.search(line) for line in lines)


def on_an_iphone(url):
    """What goes wrong with an address opened on an iPhone, or None. Some sites send every phone to a front page."""
    parts = urllib.parse.urlsplit(url)
    if parts.path in ("", "/"): return None
    status, final, _ = fetch(url, agent=IPHONE)
    desk_status, desk, _ = fetch(url)
    if status in (404, 410) and desk_status == 200: return f"answers {status} on an iPhone"
    end, desk_end = urllib.parse.urlsplit(final), urllib.parse.urlsplit(desk)
    if end.path in ("", "/") and not end.query and desk_end.path not in ("", "/"): return f"an iPhone is sent to a front page: {final}"
    return None


def near(lines, pattern, around=4):
    keep = set()
    for i, line in enumerate(lines):
        if re.search(pattern, line, re.I): keep.update(range(max(0, i - around), min(len(lines), i + around + 1)))
    return [lines[i] for i in sorted(keep)]


def show(url, words, rendered, everything):
    status, final, lines, links = page(url, rendered)
    print(f"{status} {final}")
    if walled(lines): print("(the site refuses programs: this is its refusal, not the page. Leave it; use WebSearch, evidence 'search')")
    pattern = "|".join(re.escape(w) for w in words) if words else ABOUT
    body = lines if everything else near(lines, pattern)
    text = "\n".join(line[:600] for line in body)
    print(text[:9000] or ("(no text: " + ("the site shows a program nothing" if rendered else "try --render") + ")" if len(lines) < 5 else "(nothing about cancelling on it: --all shows everything)"))
    useful = [(u, t) for u, t in links if re.search(pattern + "|billing|subscription|account|membership", u + " " + t, re.I)]
    seen = set()
    for address, title in useful:
        if address in seen or len(seen) >= 30: continue
        seen.add(address)
        print(f"link: {address}  [{title[:80]}]")


def search_help(host, query):
    status, _, body = fetch(f"https://{host}/api/v2/help_center/articles/search.json?per_page=6&query={urllib.parse.quote(query)}")
    try: results = json.loads(body)["results"] if status == 200 else []
    except (ValueError, KeyError): results = []
    if not results: print(f"{status}: not a Zendesk help centre, or nothing found")
    for item in results:
        lines, links = strip(item.get("body") or "", item["html_url"])
        print(f"== {item['html_url']}  [{item.get('title') or item.get('name')}]  updated {str(item.get('updated_at'))[:10]}")
        print("\n".join(line[:500] for line in near(lines, ABOUT, 3))[:2500])


def sitemap(domain):
    """[address] of a site's own pages about cancelling and what is near it, most to the point first."""
    found, waiting, read = {}, [], set()
    for host in (domain, f"www.{domain}", f"help.{domain}", f"support.{domain}"):
        status, _, body = fetch(f"https://{host}/robots.txt", 10)
        if status == "no such domain": continue
        named = re.findall(r"(?im)^\s*sitemap:\s*(https?://\S+)", body) if status == 200 else []
        waiting += named or [f"https://{host}/sitemap.xml"]
    useful = lambda address: not re.search(r"help|support|faq|article|page|legal|kb|docs|post_type=page", address, re.I)
    waiting = sorted(dict.fromkeys(waiting), key=useful)
    while waiting and len(read) < 14:
        address = waiting.pop(0)
        if address in read: continue
        read.add(address)
        status, _, body = fetch(address, 12)
        if status != 200: continue
        inside = [html.unescape(u.strip()) for u in re.findall(r"<loc>\s*(?:<!\[CDATA\[)?([^<\]]+)", body)]
        if "<sitemapindex" in body[:3000]:
            english = [u for u in inside if not re.search(r"[/_-](?:de|fr|es|it|pt|ja|ko|nl|pl|sv|tr|zh|ru|da|fi|nb|cs)(?:[-_/.]|$)", u, re.I)]
            waiting = sorted(dict.fromkeys(waiting + (english or inside)), key=useful)
            continue
        for u in inside:
            path = urllib.parse.urlsplit(u).path + "?" + urllib.parse.urlsplit(u).query
            rank = 0 if re.search(r"cancel|k[uü]e?ndig|r[eé]sili|unsubscri|opzeg|disdi|auto-?renew|\u89e3\u7d04|\ud574\uc9c0", path, re.I) else \
                   1 if re.search(r"billing|subscription|membership|manage-(?:my|your)|abo(?:nn?ement)?\b", path, re.I) else \
                   2 if re.search(r"terms|conditions|agb|cgv|contact|faq", path, re.I) else 3
            if rank < 3 and len(path) < 200: found.setdefault(u, rank + ("/blog" in path or "/news" in path) * 3)
    return sorted(found, key=lambda u: (found[u], len(u)))


def probe(url):
    """One of exists, unproven, gone, unclear, with why."""
    status, final, body = fetch(url)
    if status in (404, 410) or status == "no such domain": return "gone", str(status)
    if not isinstance(status, int) or status >= 500: return "unclear", str(status)
    parts = urllib.parse.urlsplit(url)
    if parts.path in ("", "/"): return "exists", f"{status}, the front page"
    folder = parts.path.rstrip("/").rsplit("/", 1)[0]
    control = urllib.parse.urlunsplit((parts.scheme, parts.netloc, folder + "/zq-no-such-page-7731", "", ""))
    status2, final2, body2 = fetch(control)
    if status2 in (404, 410): return "exists", f"{status}; a made-up address beside it is {status2}"
    if status != status2: return "exists", f"{status}; a made-up address beside it gives {status2}"
    bare = lambda address, own: re.sub(r"[?#].*", "", address).replace(own, "")
    if bare(final, parts.path) != bare(final2, folder + "/zq-no-such-page-7731"):
        return "exists", f"goes to {final[:120]}; a made-up one goes to {final2[:120]}"
    title = lambda text: (re.search(r"<title[^>]*>(.*?)</title>", text, re.S | re.I) or [None, ""])[1].strip()
    if title(body) and title(body2) and title(body) != title(body2): return "exists", f"its own title: {html.unescape(title(body))[:90]}"
    return "unproven", f"{status}; the site answers a made-up address the same way"


def main():
    if len(sys.argv) < 3: sys.exit(__doc__)
    command, rest = sys.argv[1], sys.argv[2:]
    if command == "read":
        words = rest[rest.index("--find") + 1:] if "--find" in rest else []
        show(rest[0], [w for w in words if not w.startswith("--")], "--render" in rest, "--all" in rest)
    elif command == "help": search_help(rest[0], rest[1] if len(rest) > 1 else "cancel subscription")
    elif command == "sitemap": print("\n".join(sitemap(rest[0])[:30]) or "no sitemap, or nothing about cancelling in it")
    elif command == "probe":
        for url in rest: print(*probe(url), url, on_an_iphone(url) or "same on an iPhone", sep=" | ")
    else: sys.exit(__doc__)


if __name__ == "__main__":
    main()

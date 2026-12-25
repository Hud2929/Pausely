#!/usr/bin/env python3
"""The cancel guides: for each service, the exact place it is cancelled and the exact steps.

    python3 scripts/cancel/guides.py todo                 # services in the catalog with no guide
    python3 scripts/cancel/guides.py stale [DAYS]         # guides last checked more than DAYS ago (180)
    python3 scripts/cancel/guides.py check FILE.json      # checks a file of guides against the pages they cite
    python3 scripts/cancel/guides.py merge FILE.json …    # checked guides → scripts/cancel/research.json
    python3 scripts/cancel/guides.py build                # research.json → Pausely/Resources/CancelGuides.json
    python3 scripts/cancel/guides.py brief FILE.in.json   # what the leads say, service by service, to write from
    python3 scripts/cancel/guides.py show NAME            # one guide as a person would read it

A guide (FILE.json is a list of them):

    {"name": "Brevo",                    exactly as the catalog writes it
     "way": "online",                    how it is cancelled, see WAYS
     "link": {"url": "…", "opens": "account", "proof": "…"},   see OPENS; the best page to send someone to
     "steps": [{"do": "open", "on": "My plan"}, …],            see STEPS; "on" is the button's own words
     "notice": {"count": 30, "unit": "day"} or null,           notice the company requires before renewal
     "access": "end" | "now" | null,     after cancelling: works to the end of the paid period, or stops
     "stores": ["apple", "google"],      stores it says it can also be billed through
     "source": "https://…",              the company's own page the steps were read from
     "evidence": "page",                 see EVIDENCE
     "quote": "…",                       its own words, copied exactly, that prove the way and the last step
     "region": "US" or null,             when the steps hold for one country only
     "sites": {"CA": "www.audible.ca"},  countries whose own site cancels at the same path (optional)
     "erases": true | false,             required when a step deletes or closes something: whether what the person
                                         keeps there (files, passwords, servers, records) is gone for good
     "note": "…"}                        for the next researcher; never shown

`check` reads the cited page again and fails a guide whose quote or button names are not on it, whose link
is gone, or whose "cancel" or "account" link nothing proves. That is why nobody can write one from memory.
"""
import concurrent.futures, datetime, difflib, html, json, pathlib, re, sys, unicodedata, urllib.parse
sys.path.insert(0, str(pathlib.Path(__file__).parent))
import page

ROOT = pathlib.Path(__file__).resolve().parents[2]
RESEARCH = pathlib.Path(__file__).with_name("research.json")
SHIPPED = ROOT / "Pausely/Resources/CancelGuides.json"

WAYS = {"online": "in a browser, by the person", "app": "only inside the service's own app",
        "email": "by writing to an address", "phone": "by calling", "chat": "through live chat",
        "form": "with a form or a support ticket", "letter": "by post", "person": "at a branch or club",
        "manager": "through the account manager or by contract notice", "store": "sold only inside its phone app, so only Apple or Google bills it", "none": "nothing recurring to cancel"}
OPENS = {"cancel": "the page where cancelling happens", "account": "the signed-in page that has the cancel button or leads to it",
         "help": "the company's page that says how", "contact": "the company's contact page or form", "site": "its front page or sign-in"}
EVIDENCE = {"page": "the company's own page was read", "search": "the company's page refuses programs; its words came from a search result",
            "contact": "the company publishes no way to cancel; this is its own support contact", "none": "nothing recurring to cancel"}
# do → whether it takes "on". The app has one translated sentence for each (CancelGuide.swift).
STEPS = {"signIn": True, "signInOwn": True, "pick": True, "openApp": True, "open": True, "tap": True, "arrow": True, "choose": True, "scroll": True, "turnOff": True, "confirm": True, "type": True,
         "menu": False, "profile": False, "gear": False, "more": False, "pencil": False, "pickPlan": False, "reason": False, "finish": False,
         "resume": False, "agree": False, "save": False, "owner": False, "browser": False, "desktop": False, "verify": False, "call": True, "email": True, "chat": True, "form": True, "write": True,
         "visit": False, "ask": False, "manager": False, "return": False,
         "admin": False, "each": False, "number": False, "card": False, "agent": False, "contract": False, "typeAsked": False, "fill": False, "mailedForm": False, "booked": False,
         "emailedLink": False, "pickOne": False, "pickAccount": False, "newAgent": False, "registered": False, "subject": True, "sms": True}
# Only the app's own Amazon steps name what is picked: in a guide it was always a description, in English for everyone.
APP_ONLY = {"pick"}
ERASING = re.compile(r"\bdelet|clos\w* (my |your |the )?(account|company|organi)|terminat|destroy|deactivat|erase|remove (my |your )?account", re.I)
DESCRIBES = re.compile(r"\b(icon|avatar|logo|toggle for|next to|login link|confirmation link|options on|link (in|to|from))\b|^(organi[sz]ation|workspace|company) name$|^(click )?here$|[“”\[\]]", re.I)
QUOTED = {"type", "open", "tap", "arrow", "choose", "scroll", "turnOff", "confirm"}
CONTACTS = {"call", "email", "write"}
SWIFT_ROW = re.compile(r'\.init\("((?:[^"\\]|\\.)*)", \.(\w+), (nil|"[^"]*")\)')


def unnamed(do, on):
    """Whether "on" describes something instead of naming it: the sentence around it is translated, "on" never is."""
    described = re.match(r"(the|your|its|a|an)\s", on)   # "Your Account" is a heading, "your account" is not
    return (do == "call" and (len(re.sub(r"\D", "", on)) < 3 or re.search(r"\bext|\bx ?\d|,", on, re.I)) or do == "email" and not re.fullmatch(r"[^@\s]+@[^@\s]+\.\w+", on)
            or do == "write" and (described or not re.search(r"\d", on)) or do in ("signIn", "form", "chat") and described
            or do in ("open", "tap", "choose", "type") and (described or DESCRIBES.search(on)) or do in ("form", "chat") and re.search(r"[“”]|\.(com|net|co|de)\b", on) or do == "signIn" and re.search(r"\bas\b|,| and ", on))


def catalog():
    """Every service the app names: the catalog's rows, then known services the catalog has no row for."""
    text = (ROOT / "Pausely/Services/CatalogData.swift").read_text(encoding="utf-8")
    rows = [{"name": re.sub(r'\\(.)', r'\1', n), "category": c, "link": None if l == "nil" else l.strip('"')} for n, c, l in SWIFT_ROW.findall(text)]
    known = (ROOT / "Pausely/Services/ServiceDatabase.swift").read_text(encoding="utf-8")
    have = {plain(row["name"]) for row in rows}
    for name, link in re.findall(r'name: "([^"]+)"(?:, cancelURL: "([^"]+)")?', known):
        if plain(name) not in have: rows.append({"name": name, "category": "known", "link": link or None}); have.add(plain(name))
    return rows


def plain(name):
    name = unicodedata.normalize("NFKD", name.lower()).replace("+", " plus ").replace("&", " and ")
    return re.sub(r"[^\w]", "", "".join(c for c in name if not unicodedata.combining(c)))


_domains = None
def site_domain(row):
    """The service's own domain, the way the app finds it for the logo (ServiceDomains.domain)."""
    global _domains
    if _domains is None:
        text = (ROOT / "Pausely/DesignSystem/ServiceDomainsData.swift").read_text(encoding="utf-8")
        _domains = dict(re.findall(r'"([^"]+)": "([^"]+)"', text))
    known = _domains.get(row["name"].lower())
    if known: return known
    host = urllib.parse.urlsplit(row["link"] or "").netloc.lower()
    return None if not host or host == "apps.apple.com" else base(host)


def base(host):
    labels = host.lower().split(":")[0].split(".")
    second = {"co", "com", "org", "net", "ac", "gov", "edu", "ne", "or"}
    return ".".join(labels[-3:] if len(labels) >= 3 and len(labels[-1]) == 2 and labels[-2] in second else labels[-2:])


def squeeze(text):
    text = html.unescape(unicodedata.normalize("NFKC", text)).lower()
    return re.sub(r"[^\w@+]+", " ", re.sub("[’‘']", "", text)).strip()


def text_of(url):
    """Everything a page says, squeezed, and its links. Tries the page after its scripts when it is bare."""
    status, final, lines, links = page.page(url)
    if status in (404, 410) or status == "no such domain": return status, "", []
    if len(" ".join(lines)) < 1500 and "/hc/" not in url:
        _, _, more, more_links = page.page(url, rendered=True)
        lines, links = lines + more, links + more_links
    if page.walled(lines): return status, "", links
    return status, squeeze("\n".join(lines)), links


def bare(url): return re.sub(r"[?#].*$", "", url).rstrip("/").replace("://www.", "://")


def problems(guide, names):
    """What is wrong with a guide, in words; empty when nothing is."""
    bad, say = [], lambda text: bad.append(text)
    name, way, link = guide.get("name"), guide.get("way"), guide.get("link")
    steps, source, evidence = guide.get("steps") or [], guide.get("source"), guide.get("evidence")
    if name not in names: return [f"no service called {name!r}"]
    if way not in WAYS: say(f"way {way!r} is not one of {list(WAYS)}")
    if evidence not in EVIDENCE: say(f"evidence {evidence!r} is not one of {list(EVIDENCE)}")
    for step in steps:
        do, on = step.get("do"), step.get("on")
        if do not in STEPS: say(f"step {do!r} is not one of {list(STEPS)}"); continue
        if do in APP_ONLY: say(f"{do} is the app's own: use pickOne, pickAccount or pickPlan"); continue
        if STEPS[do] != bool(on): say(f"step {do!r} " + ("needs" if STEPS[do] else "takes no") + ' "on"')
        if on and (len(on) > 70 or "\n" in on) and do != "write": say(f"{on!r} is too long for a button's name")
        if on and unnamed(do, on): say(f"{do} {on!r} describes it: use a step that says so (number, card, agent, contract, fill, signInOwn, admin, pickOne, pickAccount, typeAsked, emailedLink, verify)")
    if len(steps) > 9: say("more than 9 steps: keep the ones a person needs")
    if way in ("none", "store"):
        if steps: say(f"way {way!r} takes no steps: the app says it itself")
        if way == "store" and "apple" not in (guide.get("stores") or []): say("a store-only app on iPhone has apple among its stores")
    elif len(steps) < 2: say("a guide needs at least 2 steps")
    if any(ERASING.search(step.get("on") or "") for step in steps) and not isinstance(guide.get("erases"), bool):
        say("a step deletes or closes something: say in erases whether what is kept there is gone for good")
    needs = {"phone": {"call", "number", "card", "agent"}, "email": {"email"}, "form": {"form", "fill", "mailedForm"}, "chat": {"chat", "sms"},
             "manager": {"manager", "email", "write"}, "letter": {"write", "contract"}, "person": {"visit"}}.get(way)
    if needs and not needs & {step.get("do") for step in steps}: say(f"way {way!r} needs one of these steps: {sorted(needs)}")
    if any(step.get("do") == "finish" for step in steps[:-1]) and steps[-1].get("do") not in ("each", "return", "ask", "save"): say("finish says it is cancelled: nothing but each, return or ask comes after it")
    if set((link or {}).get("url", "").split("/")[-1:]) & {"pricing", "buy"} and link.get("opens") == "help": say("a price or shop page is opens 'site'")
    notice = guide.get("notice")
    if notice and (notice.get("unit") not in ("day", "month") or not isinstance(notice.get("count"), int)): say("notice is {count, unit: day|month}")
    if guide.get("access") not in ("end", "now", None): say("access is end, now or null")
    if set(guide.get("stores") or []) - {"apple", "google", "amazon", "roku"}: say("stores are apple, google, amazon, roku")
    if way != "none" and not str(source or "").startswith("https://"): say("source must be an https address"); return bad
    if not link or not str(link.get("url", "")).startswith("https://") or link.get("opens") not in OPENS:
        say(f"link needs an https url and opens: {list(OPENS)}"); return bad
    if not source: return bad

    status, text, links = text_of(source)
    if not text and status in (404, 410, "no such domain"): say(f"source is gone ({status}): {source}")
    quote = squeeze(guide.get("quote") or "")
    readable = len(text) > 300
    if way != "none" or evidence == "page":
        if len(quote) < 15: say("quote the page's own words (15 letters or more)")
        elif readable and quote not in text: say("quote is not on the source page word for word")
    if evidence == "page" and not readable: say("the source page can't be read here, so evidence is 'search' (or cite a page that can)")
    if evidence == "search" and readable and status == 200 and quote and quote in text: say("the source page can be read: evidence is 'page'")
    if readable:
        for step in steps:
            if step.get("do") in QUOTED and step.get("on") and squeeze(step["on"]) not in text: say(f"{step['on']!r} is not on the source page")
            if step.get("do") in CONTACTS and step.get("on"):
                want = re.sub(r"\D", "", step["on"])[-7:] if step["do"] == "call" else squeeze(step["on"])
                have = re.sub(r"\D", "", text) if step["do"] == "call" else text + " " + squeeze(" ".join(a for a, _ in links))
                if want not in have: say(f"{step['on']!r} is not on the source page")

    url, opens = link["url"], link["opens"]
    verdict, why = page.probe(url)
    named = any(bare(url) == bare(address) for address, _ in links) or squeeze(re.sub(r"^https://(www\.)?", "", bare(url))) in text
    if verdict == "gone" and not named: say(f"link is gone ({why}): {url}")
    if verdict == "gone" and named: say(f"the source names the link but it answers {why}: use another")
    phone = page.on_an_iphone(url)
    if phone: say(f"{phone}: use the page a phone gets, or the help page")
    front = urllib.parse.urlsplit(url).path in ("", "/") and not urllib.parse.urlsplit(url).fragment
    if opens in ("cancel", "account", "help", "contact") and front and urllib.parse.urlsplit(url).netloc.startswith("www."): say(f"{url} is a front page: opens is 'site'")
    if opens in ("cancel", "account") and verdict != "exists" and not named:
        say(f"nothing proves {url} ({verdict}: {why}); use a page the source links to, or the help page")
    guide["link"]["proof"] = "named on the source page" if named else f"{verdict}: {why}"
    return bad


def brief(path):
    """The lines about cancelling of each service's own articles, and the links in them."""
    for row in load(path):
        print(f"\n######## {row['name']}  ({row['category']}, {row.get('domain')}, site link {row.get('link')})")
        leads = row.get("leads") or {}
        for address, title in (leads.get("articles") or [])[:3]:
            _, _, lines, links = page.page(address)
            print(f"== {address}  [{title}]")
            print("\n".join(line[:320] for line in page.near(lines, page.ABOUT, 3))[:1900])
            for link, words in [pair for pair in links if re.search(r"account|billing|subscri|cancel|member|setting|plan", " ".join(pair), re.I)][:6]: print(f"link: {link[:170]} [{words[:50]}]")
        others = [pair for pair in leads.get("pages") or [] if re.search(r"cancel|terms|agb|cgv|help|support|faq|contact|billing", " ".join(pair), re.I)]
        if others: print("other own pages: " + " · ".join(address for address, _ in others[:7]))


def load(path): return json.loads(pathlib.Path(path).read_text(encoding="utf-8"))


def check(path):
    guides, names = load(path), {row["name"] for row in catalog()}
    failed = 0
    for guide in guides:
        bad = problems(guide, names)
        if bad: failed += 1; print(f"✗ {guide.get('name')}\n    " + "\n    ".join(bad))
        guide["problems"] = bad
    pathlib.Path(path).write_text(json.dumps(guides, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
    print(f"{len(guides) - failed} of {len(guides)} pass")
    return failed == 0


def judged(path):
    """A file's guides with what is wrong with each, checked now."""
    names = {row["name"] for row in catalog()}
    return [(guide, problems(guide, names)) for guide in load(path)]


def merge(paths):
    research = load(RESEARCH) if RESEARCH.exists() else {}
    today, kept, refused = datetime.date.today().isoformat(), 0, []
    with concurrent.futures.ProcessPoolExecutor(5) as pool:
        for path, results in zip(paths, pool.map(judged, paths)):
            for guide, bad in results:
                if bad: refused.append(f"{guide.get('name')} ({pathlib.Path(path).name}): {bad[0]}"); continue
                guide.pop("problems", None); guide.setdefault("checked", today)
                research[guide["name"]] = guide; kept += 1
    RESEARCH.write_text(json.dumps(research, ensure_ascii=False, indent=1, sort_keys=True) + "\n", encoding="utf-8")
    print(f"{kept} merged, {len(refused)} refused; {len(research)} in all")
    print("\n".join("  " + line for line in refused))


def build():
    research, rows = load(RESEARCH), catalog()
    names = {row["name"] for row in rows}
    fields = ("way", "steps", "notice", "access", "stores", "source", "evidence", "region", "sites", "erases", "checked")
    guides = []
    for name in sorted(names & set(research)):
        guide = research[name]
        guides.append({"name": name, "link": guide["link"]["url"], "opens": guide["link"]["opens"],
                       **{field: guide[field] for field in fields if guide.get(field)}})
    lines = ",\n".join(json.dumps(guide, ensure_ascii=False, separators=(",", ":"), sort_keys=True) for guide in guides)
    comment = "Generated by scripts/cancel/guides.py from scripts/cancel/research.json. Do not edit by hand."
    SHIPPED.write_text('{"comment":"' + comment + '","guides":[\n' + lines + "\n]}\n", encoding="utf-8")
    print(f"{len(guides)} guides shipped; {len(names) - len(guides)} services have none")


def main():
    if len(sys.argv) < 2: sys.exit(__doc__)
    command, rest = sys.argv[1], sys.argv[2:]
    research = load(RESEARCH) if RESEARCH.exists() else {}
    if command == "check": sys.exit(0 if check(rest[0]) else 1)
    elif command == "brief": brief(rest[0])
    elif command == "merge": merge(rest)
    elif command == "build": build()
    elif command == "todo": print("\n".join(row["name"] for row in catalog() if row["name"] not in research))
    elif command == "stale":
        limit = (datetime.date.today() - datetime.timedelta(days=int(rest[0]) if rest else 180)).isoformat()
        print("\n".join(sorted(name for name, guide in research.items() if guide["checked"] < limit)))
    elif command == "show": print(json.dumps(research.get(" ".join(rest)), ensure_ascii=False, indent=1))
    else: sys.exit(__doc__)


if __name__ == "__main__":
    main()

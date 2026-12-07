#!/usr/bin/env python3
"""Builds the price book the app ships (Pausely/Resources/PriceBook.json) from the price research.

    python3 scripts/prices/build_price_book.py            # write the book, print what went in and what didn't
    python3 scripts/prices/build_price_book.py --check    # exit 1 if the book on disk is not what the research gives

The research (`research_2026-12-06.json`, kept beside this script) is four batches of prices, each read
from the service's own page on 2026-12-06, and a second reader's check of every page. Only what that
reader confirmed is shipped: a service in a country goes in when its pair is listed under
`verification.confirmed`, and never when it is under `wrong` or `unverifiable` or not listed at all.

A refresh is a data change: put the new research beside this script, point RESEARCH at it, add any new
service to SERVICES, run this, and run the unit tests (PriceBookTests read the research too).

Every figure in the book keeps the page it was read from and the day. What this script changes is
only which plans are offered, never a price:
  - plans whose figure is a per-month share of a yearly bill ("billed yearly, per month") are left out:
    saved as monthly they would remind someone every month of a bill that comes once a year;
  - a plan billed every 4 weeks is left out (Pausely has no 4-week cycle);
  - a "from" price (the lowest of several tiers) and a prepaid year that does not renew are left out.
"""
import json, pathlib, re, sys, urllib.parse

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parents[1]
RESEARCH = HERE / "research_2026-12-06.json"
BOOK = ROOT / "Pausely/Resources/PriceBook.json"

COUNTRIES = {
    "United States": "US", "Canada": "CA", "United Kingdom": "GB", "Germany": "DE", "France": "FR",
    "Spain": "ES", "Australia": "AU", "South Korea": "KR", "Japan": "JP", "Mexico": "MX",
}

# The research's name for a service → the book's id and the names a person or the catalog uses for it.
# The first name is the catalog's. A name here is matched whole (any case): "Spotify Family" is not
# "Spotify", because its price is not Spotify Premium Individual's.
SERVICES = {
    "Netflix": ("netflix", ["Netflix"]),
    "Disney+": ("disney-plus", ["Disney+", "Disney Plus"]),
    "HBO Max (Max)": ("hbo-max", ["Max", "HBO Max"]),
    "Amazon Prime membership": ("amazon-prime", ["Amazon Prime"]),
    "Apple TV (formerly Apple TV+)": ("apple-tv", ["Apple TV+", "Apple TV", "Apple TV Plus"]),
    "YouTube Premium": ("youtube-premium", ["YouTube Premium"]),
    "Paramount+": ("paramount-plus", ["Paramount+", "Paramount Plus"]),
    "Crunchyroll": ("crunchyroll", ["Crunchyroll"]),
    "Hulu": ("hulu", ["Hulu"]),
    "Peacock": ("peacock", ["Peacock"]),
    "Spotify Premium": ("spotify", ["Spotify", "Spotify Premium"]),
    "Apple Music": ("apple-music", ["Apple Music", "애플 뮤직"]),
    "YouTube Music Premium": ("youtube-music-premium", ["YouTube Music Premium", "YouTube Music"]),
    "Amazon Music Unlimited": ("amazon-music-unlimited", ["Amazon Music Unlimited"]),
    "Tidal": ("tidal", ["Tidal"]),
    "Audible": ("audible", ["Audible"]),
    "Kindle Unlimited (now Kindle+)": ("kindle-plus", ["Kindle Unlimited", "Kindle+"]),
    "Apple One": ("apple-one", ["Apple One"]),
    "ChatGPT Plus": ("chatgpt", ["ChatGPT Plus", "ChatGPT"]),
    "Claude Pro": ("claude", ["Claude Pro", "Claude"]),
    "Google One / Google AI Pro": ("google-one", ["Google One", "Google AI Pro"]),
    "iCloud+": ("icloud-plus", ["iCloud+", "iCloud"]),
    "Microsoft 365 Personal": ("microsoft-365", ["Microsoft 365", "Microsoft 365 Personal"]),
    "Dropbox Plus": ("dropbox", ["Dropbox"]),
    "Adobe Creative Cloud (Creative Cloud Pro / All Apps and Photography)":
        ("adobe-creative-cloud", ["Adobe Creative Cloud", "Adobe Creative Cloud All Apps", "Creative Cloud"]),
    "Canva Pro": ("canva", ["Canva Pro", "Canva"]),
    "Notion Plus": ("notion", ["Notion", "Notion Plus"]),
    "1Password Individual": ("1password", ["1Password"]),
    "NordVPN": ("nordvpn", ["NordVPN"]),
    "GitHub Copilot Pro": ("github-copilot", ["GitHub Copilot", "GitHub Copilot Pro"]),
    "Perplexity Pro": ("perplexity", ["Perplexity Pro"]),
    "Grammarly Pro": ("grammarly", ["Grammarly Premium", "Grammarly Pro", "Grammarly"]),
    "Duolingo Super": ("duolingo", ["Duolingo"]),
    "LinkedIn Premium Career": ("linkedin-premium", ["LinkedIn Premium Career"]),
    "X Premium": ("x-premium", ["X Premium"]),
    "Discord Nitro": ("discord-nitro", ["Discord Nitro"]),
    "Telegram Premium": ("telegram-premium", ["Telegram Premium"]),
    "Zoom Pro (Zoom Workplace Pro)": ("zoom", ["Zoom", "Zoom Pro", "Zoom Workplace Pro"]),
    "Xbox Game Pass (Ultimate and PC)": ("xbox-game-pass", ["Xbox Game Pass", "PC Game Pass", "Game Pass"]),
    "PlayStation Plus": ("playstation-plus", ["PlayStation Plus", "PS Plus"]),
    "Nintendo Switch Online": ("nintendo-switch-online", ["Nintendo Switch Online"]),
    "Apple Arcade": ("apple-arcade", ["Apple Arcade"]),
    "Apple Fitness+": ("apple-fitness-plus", ["Apple Fitness+"]),
    "Apple News+": ("apple-news-plus", ["Apple News+"]),
    "Strava": ("strava", ["Strava"]),
    # Not "Peloton": that row may be the bike's All-Access membership, which these app plans are not.
    "Peloton App": ("peloton-app", ["Peloton App+", "Peloton App", "Peloton App One"]),
    "Calm": ("calm", ["Calm"]),
    "Headspace": ("headspace", ["Headspace"]),
    "MyFitnessPal Premium": ("myfitnesspal", ["MyFitnessPal", "MyFitnessPal Premium"]),
    "Uber One": ("uber-one", ["Uber One", "UberOne", "Uber Eats Pass"]),
    "DoorDash DashPass": ("dashpass", ["DoorDash DashPass", "DashPass"]),
    "Walmart+": ("walmart-plus", ["Walmart+"]),
    "Instacart+": ("instacart-plus", ["Instacart+"]),
    "YouTube TV": ("youtube-tv", ["YouTube TV"]),
    "The New York Times digital": ("new-york-times", ["New York Times", "The New York Times"]),
    "Snapchat+": ("snapchat-plus", ["Snapchat+"]),
    # Korea. The English name first (the catalog's), then the Korean one, so either finds it.
    "Coupang Wow membership / 쿠팡 와우 멤버십 [shopping]": ("coupang-wow", ["Coupang Wow", "쿠팡 와우", "쿠팡 와우 멤버십"]),
    "Naver Plus Membership / 네이버플러스 멤버십 [shopping]":
        ("naver-plus", ["Naver Plus Membership", "네이버플러스 멤버십", "네이버플러스", "Naver Plus"]),
    "TVING / 티빙 [entertainment]": ("tving", ["TVING", "티빙"]),
    "Wavve / 웨이브 [entertainment]": ("wavve", ["Wavve", "웨이브"]),
    "Watcha / 왓챠 [entertainment]": ("watcha", ["Watcha", "왓챠"]),
    "Laftel / 라프텔 [entertainment]": ("laftel", ["Laftel", "라프텔"]),
    "Melon / 멜론 [music]": ("melon", ["Melon", "멜론"]),
    "Genie Music / 지니뮤직 [music]": ("genie-music", ["Genie Music", "지니뮤직", "지니"]),
    "FLO / 플로 [music]": ("flo", ["FLO", "플로"]),
    "VIBE / 바이브 [music]": ("vibe", ["VIBE", "바이브"]),
    "Bugs / 벅스 [music]": ("bugs", ["Bugs", "벅스"]),
    "Millie's Library / 밀리의 서재 [reading]": ("millie", ["Millie's Library", "밀리의 서재"]),
    "Ridi Select / 리디셀렉트 [reading]": ("ridi-select", ["Ridi Select", "리디셀렉트"]),
    "Welaaa / 윌라 [reading]": ("welaaa", ["Welaaa", "윌라"]),
    "Kakao Emoticon Plus / 이모티콘 플러스 [other]":
        ("kakao-emoticon-plus", ["Kakao Emoticon Plus", "이모티콘 플러스", "카카오 이모티콘 플러스"]),
    "Kakao Talk Drawer Plus, now sold as Talk Cloud / 톡서랍 플러스 → 톡클라우드 [cloud storage]":
        ("kakao-talk-cloud", ["Kakao Talk Cloud", "톡클라우드", "Talk Cloud", "톡서랍 플러스", "Talk Drawer Plus"]),
    "Naver MYBOX / 네이버 MYBOX [cloud storage]": ("naver-mybox", ["Naver MYBOX", "네이버 MYBOX", "MYBOX", "마이박스"]),
    "Baemin Club / 배민클럽 [food]": ("baemin-club", ["Baemin Club", "배민클럽"]),
    "Yogiyo Yogipass X / 요기패스X [food]": ("yogipass-x", ["Yogipass X", "요기패스X", "요기패스"]),
    "Kurly Members / 컬리멤버스 [shopping]": ("kurly-members", ["Kurly Members", "컬리멤버스"]),
    "Shinsegae Universe Club / 신세계 유니버스 클럽 [shopping]": ("shinsegae-universe", ["Shinsegae Universe Club"]),
    "T Universe / T 우주 (우주패스) [other]": ("t-universe", ["T Universe", "T 우주", "우주패스"]),
    "Toss Prime / 토스프라임 [other]": ("toss-prime", ["Toss Prime", "토스프라임"]),
    "Class101+ / 클래스101+ [education]": ("class101-plus", ["Class101+", "클래스101+"]),
    "Socar Passport / 쏘카 패스포트 [other]": ("socar-passport", ["Socar Passport", "쏘카 패스포트"]),
    # The Korea batch read these two from Apple's Korean pages as well; their figures must agree.
    "iCloud+ (Apple) / iCloud+ [cloud storage] (extra)": ("icloud-plus", []),
    "Apple Music / 애플 뮤직 [music] (extra)": ("apple-music", []),
}

# Plans left out, by a phrase in the plan's name or its period, and why.
LEFT_OUT = [
    (lambda p: p["period"] not in ("month", "year"), "billed every 4 weeks: Pausely has no 4-week cycle"),
    (lambda p: "billed yearly, per month" in p["plan"] or "billed annually, per user per month" in p["plan"]
               or p["plan"] == "Plus (billed yearly)",
     "a per-month share of a yearly bill: saved as monthly it would be wrong every month"),
    (lambda p: "shown as 'From'" in p["plan"] or p["plan"].endswith("(from)"), "a 'from' price, not a plan's price"),
    (lambda p: "does not auto-renew" in p["plan"], "a prepaid year that does not renew"),
]

# The plan the research named as the one most people have, where its words are not exactly a plan's
# name. Only a plan named here or exactly by the research is ever filled in for the person.
STANDARD = {
    ("Claude Pro", "United States"): "Pro (monthly)",
    ("Dropbox Plus", "Canada"): "Plus (billed monthly)",
    ("1Password Individual", "United States"): "Individual (billed monthly)",
    ("1Password Individual", "Canada"): "Individual (billed monthly)",
    ("1Password Individual", "Germany"): "Individual (billed monthly)",
    ("1Password Individual", "France"): "Individual (billed monthly)",
    ("1Password Individual", "Spain"): "Individual (billed monthly)",
    ("NordVPN", "Canada"): "Complete (1-month plan)",
    ("Zoom Pro (Zoom Workplace Pro)", "United States"): "Workplace Pro (billed monthly)",
    ("Zoom Pro (Zoom Workplace Pro)", "Canada"): "Workplace Pro (billed monthly)",
    # "All Access" was its every-4-weeks plan, which is left out: nothing is filled in.
    ("The New York Times digital", "Canada"): None,
    ("Wavve / 웨이브 [entertainment]", "South Korea"): "스탠다드 (Standard)",
    ("Ridi Select / 리디셀렉트 [reading]", "South Korea"): "리디셀렉트 월 정기결제",
    ("Welaaa / 윌라 [reading]", "South Korea"): "윌라 베이직 (Basic, monthly)",
    ("Kakao Emoticon Plus / 이모티콘 플러스 [other]", "South Korea"): "이모티콘 플러스 1개월 (web payment)",
    ("Kurly Members / 컬리멤버스 [shopping]", "South Korea"): "컬리멤버스",
    ("Toss Prime / 토스프라임 [other]", "South Korea"): "토스프라임",
}

# A plan's name for a reader of its market's language ("local"), beside the name as the research wrote it
# ("name", shown to everyone else). Three sources, in this order:
#   1. the market's `local_names` in the research: names read on the service's own page in that language,
#      with the pages in `local_names_sources`;
#   2. LOCAL below: a plan whose bracket is a fact about the price (how it is billed, where it is paid,
#      what it plays on), said in the market's language so it is not lost; or a name whose English the
#      service itself keeps, with a period note dropped or said in the language;
#   3. the research's own "스탠다드 (Standard)" (the market's words, then a translation) or
#      "Essential (에센셜)" (a translation, then the market's words): the market's words.
# A bracket naming a fact (FACT_WORDS) is never dropped by rule 3: it must be decided in LOCAL.
MARKET_SCRIPT = {"South Korea": "[가-힣]", "Japan": "[぀-ヿ一-鿿]"}
FACT_WORDS = re.compile(r"(?i)\b(monthly|annual|yearly|month|months|year|web|website|app|in-app|store|mobile|device|"
                        r"devices|billed|payment|paid|flac)\b")
LOCAL = {
    # (book id, country, plan as read, period): the plan's name in the market's language.
    ("adobe-creative-cloud", "KR", "Creative Cloud 모든 앱 (All Apps, annual, billed monthly)", "month"):
        "Creative Cloud 모든 앱 (연간 약정, 매월 결제)",
    ("adobe-creative-cloud", "KR", "포토그래피 (Photography 1TB, annual, billed monthly)", "month"):
        "포토그래피 1TB (연간 약정, 매월 결제)",
    ("apple-arcade", "KR", "Apple Arcade (monthly)", "month"): "Apple Arcade",
    ("apple-tv", "KR", "Apple TV monthly", "month"): "Apple TV",
    ("bugs", "KR", "모바일 무제한 듣기 자동결제 (mobile-only unlimited)", "month"): "모바일 무제한 듣기 자동결제",
    ("bugs", "KR", "무제한 듣기 자동결제 (unlimited)", "month"): "무제한 듣기 자동결제",
    ("bugs", "KR", "무제한 듣기+오프라인 재생 자동결제 (unlimited plus offline)", "month"): "무제한 듣기+오프라인 재생 자동결제",
    ("bugs", "KR", "Premium 무제한 듣기 자동결제 (FLAC)", "month"): "Premium 무제한 듣기 자동결제 (FLAC)",
    ("canva", "KR", "Pro (yearly)", "year"): "Pro (연간)",
    ("canva", "KR", "Pro (monthly)", "month"): "Pro (월간)",
    ("disney-plus", "KR", "프리미엄 연간 (Premium annual)", "year"): "프리미엄 연간",
    ("flo", "KR", "모바일 무제한 듣기 정기결제 (mobile-only unlimited)", "month"): "모바일 무제한 듣기 정기결제",
    ("flo", "KR", "무제한 듣기 정기결제 (unlimited, any device)", "month"): "무제한 듣기 정기결제",
    ("flo", "KR", "무제한 듣기+오프라인 재생 정기결제 (unlimited plus offline)", "month"): "무제한 듣기+오프라인 재생 정기결제",
    ("genie-music", "KR", "스마트 음악감상 (mobile only)", "month"): "스마트 음악감상 (모바일 전용)",
    ("genie-music", "KR", "음악감상 (all devices)", "month"): "음악감상 (모든 기기)",
    ("genie-music", "KR", "초고음질 음악감상 (mobile only)", "month"): "초고음질 음악감상 (모바일 전용)",
    ("kakao-emoticon-plus", "KR", "이모티콘 플러스 1개월 (web payment)", "month"): "이모티콘 플러스 1개월 (웹 결제)",
    ("laftel", "KR", "베이직 (Basic, paid on the Laftel website)", "month"): "베이직 (웹사이트 결제)",
    ("laftel", "KR", "프리미엄 (Premium, paid on the Laftel website)", "month"): "프리미엄 (웹사이트 결제)",
    ("laftel", "KR", "베이직 (Basic, Google in-app)", "month"): "베이직 (Google 인앱 결제)",
    ("laftel", "KR", "베이직 (Basic, Apple in-app)", "month"): "베이직 (Apple 인앱 결제)",
    ("melon", "KR", "모바일 스트리밍클럽 정기결제 (mobile-only unlimited streaming)", "month"): "모바일 스트리밍클럽 정기결제",
    ("melon", "KR", "Hi-Fi 스트리밍클럽 정기결제 (FLAC streaming)", "month"): "Hi-Fi 스트리밍클럽 정기결제",
    ("microsoft-365", "KR", "Microsoft 365 Personal", "year"): "Microsoft 365 Personal (연간)",
    ("microsoft-365", "KR", "Microsoft 365 Personal", "month"): "Microsoft 365 Personal (월간)",
    ("microsoft-365", "KR", "Microsoft 365 Premium", "year"): "Microsoft 365 Premium (연간)",
    ("microsoft-365", "KR", "Microsoft 365 Premium", "month"): "Microsoft 365 Premium (월간)",
    ("millie", "KR", "월 정기구독 (Web)", "month"): "월 정기구독 (웹 결제)",
    ("millie", "KR", "연 정기구독 (Web)", "year"): "연 정기구독 (웹 결제)",
    ("millie", "KR", "월 정기구독 (Apple App Store)", "month"): "월 정기구독 (App Store 결제)",
    ("millie", "KR", "연 정기구독 (Apple App Store)", "year"): "연 정기구독 (App Store 결제)",
    ("naver-plus", "KR", "월간 이용권 (Monthly)", "month"): "월간 이용권",
    ("naver-plus", "KR", "연간 이용권 (Annual)", "year"): "연간 이용권",
    ("playstation-plus", "KR", "Special (스페셜, the Extra tier)", "month"): "스페셜",
    ("playstation-plus", "KR", "Essential (12-month plan)", "year"): "에센셜 (12개월)",
    ("welaaa", "KR", "윌라 베이직 (Basic, monthly)", "month"): "윌라 베이직 (월간)",
    ("welaaa", "KR", "윌라 베이직 (Basic, annual)", "year"): "윌라 베이직 (연간)",
    ("x-premium", "KR", "Basic (web)", "month"): "Basic (웹 결제)",
    ("x-premium", "KR", "Premium (web)", "month"): "Premium (웹 결제)",
    ("x-premium", "KR", "Premium+ (web)", "month"): "Premium+ (웹 결제)",
    ("x-premium", "KR", "Premium (web, annual)", "year"): "Premium (웹 결제, 연간)",
    # Japan: no new reading; only an English note the Japanese name already says (月額, 年額) is dropped.
    ("kindle-plus", "JP", "Kindle+ 月額 (monthly)", "month"): "Kindle+ 月額",
    ("disney-plus", "JP", "スタンダード 年額 (Standard annual)", "year"): "スタンダード 年額",
    ("disney-plus", "JP", "プレミアム 年額 (Premium annual)", "year"): "プレミアム 年額",
}


def local_name(sid, country, plan, researched):
    """The plan's name for a reader of the market's language, or None when it is the name as read."""
    if plan["name"] in researched:
        return researched[plan["name"]]
    key = (sid, COUNTRIES[country], plan["name"], plan["period"])
    if key in LOCAL:
        return LOCAL[key]
    script = MARKET_SCRIPT.get(country)
    match = re.fullmatch(r"(.+?) \(([^()]+)\)", plan["name"]) if script else None
    if not match:
        return None
    outer, inner = match.groups()
    if re.search(script, outer) and not re.search(script, inner):
        if FACT_WORDS.search(inner):
            sys.exit(f"{sid} {country}: {plan['name']!r} has a fact in its bracket: say it in LOCAL")
        return outer
    if not re.search(script, outer) and re.search(script, inner) and not re.search(r"[A-Za-z\s,]", inner):
        return inner
    return None


# Prices read by hand for the first-run grid (TallyCatalog, 2026-11-10 and 11), each from the service's
# own page. One stays: where the research has a confirmed price for the same service and currency,
# the research wins. The checker found the research's Disney+ US figures were bundle prices; this one,
# $12.49, is the standalone plan with ads the same page lists (the checker read it there on 2026-12-06).
HAND = [
    {"service": "disney-plus", "country": "US", "currency": "USD", "source": "https://www.disneyplus.com/en-us",
     "checked": "2026-11-11", "plans": [{"name": "Disney+ (With Ads)", "price": "12.49", "period": "month"}],
     "standard": "Disney+ (With Ads)"},
]
# The other fifteen hand-read services, by currency: each is replaced by a confirmed research price.
HAND_REPLACED = {
    "netflix": ["USD", "CAD", "GBP", "EUR", "AUD"], "spotify": ["USD", "CAD", "GBP", "EUR", "AUD"],
    "apple-music": ["USD", "CAD", "GBP", "EUR", "AUD"], "icloud-plus": ["USD", "CAD", "GBP", "EUR", "AUD"],
    "hbo-max": ["USD"], "apple-tv": ["USD", "CAD", "GBP", "EUR"], "paramount-plus": ["CAD"],
    "google-one": ["CAD"], "playstation-plus": ["USD"], "audible": ["USD"], "microsoft-365": ["USD"],
    "claude": ["USD"], "discord-nitro": ["USD"], "dropbox": ["CAD"], "uber-one": ["USD"],
}


def build():
    batches = json.loads(RESEARCH.read_text(encoding="utf-8"))
    services = {}          # id -> {"id", "names", "markets": {(country, currency): market}}
    shipped, dropped, plans_out, ambiguous = [], [], [], []
    used_local = set()

    def entry(research_name):
        if research_name not in SERVICES:
            sys.exit(f"no entry in SERVICES for {research_name!r}")
        sid, names = SERVICES[research_name]
        service = services.setdefault(sid, {"id": sid, "names": [], "markets": {}})
        for name in names:
            if name not in service["names"]:
                service["names"].append(name)
        return service

    for batch in batches:
        check = batch["verification"]
        confirmed = {(c["service"], c["country"]) for c in check["confirmed"]}
        wrong = {(c["service"], c["country"]) for c in check["wrong"]}
        unverifiable = {(c["service"], c["country"]) for c in check["unverifiable"]}
        known = set()
        for item in batch["research"]["services"]:
            service = entry(item["service"])
            for market in item["markets"]:
                pair = (item["service"], market["country"])
                known.add(pair)
                if pair in wrong:
                    dropped.append((batch["batch"], *pair, "wrong"))
                    continue
                if pair in unverifiable:
                    dropped.append((batch["batch"], *pair, "unverifiable"))
                    continue
                if pair not in confirmed:
                    dropped.append((batch["batch"], *pair, "not listed by the checker"))
                    continue
                kept_plans = []
                for plan in market["plans"]:
                    reason = next((why for test, why in LEFT_OUT if test(plan)), None)
                    if reason:
                        plans_out.append((item["service"], market["country"], plan["plan"], reason))
                    else:
                        kept = {"name": plan["plan"], "price": plan["price"], "period": plan["period"]}
                        local = local_name(service["id"], market["country"], kept, market.get("local_names", {}))
                        if local is not None:
                            used_local.add((service["id"], COUNTRIES[market["country"]], kept["name"], kept["period"]))
                        if local is not None and local != kept["name"]:
                            kept = {"name": kept["name"], "local": local, "price": kept["price"], "period": kept["period"]}
                        kept_plans.append(kept)
                if not kept_plans:
                    sys.exit(f"every plan of {pair} was left out")
                named = market.get("most_common_plan", "")
                names = [p["name"] for p in kept_plans]
                if pair in STANDARD:
                    standard = STANDARD[pair]
                elif named in names:
                    standard = named
                elif named:
                    sys.exit(f"{pair}: standard plan {named!r} is not a plan's name; add it to STANDARD")
                else:
                    standard = None
                if standard is not None and standard not in names:
                    sys.exit(f"{pair}: STANDARD names {standard!r}, which is not shipped")
                if standard is not None and names.count(standard) > 1:
                    # Microsoft 365 Personal is sold by the month and by the year under one name: which
                    # one most people have, the page does not say, so neither is filled in.
                    ambiguous.append((item["service"], market["country"], standard))
                    standard = None
                country = COUNTRIES[market["country"]]
                key = (country, market["currency"])
                provenance = {"batch": batch["batch"], "service": item["service"], "country": market["country"]}
                if key in service["markets"]:
                    earlier = service["markets"][key]
                    same = sorted((p["price"], p["period"]) for p in earlier["plans"]) == \
                        sorted((p["price"], p["period"]) for p in kept_plans)
                    if not same:
                        sys.exit(f"{service['id']} {key}: two research readings disagree")
                    earlier["research"].append(provenance)
                    shipped.append((batch["batch"], *pair, "same as an earlier reading"))
                    continue
                service["markets"][key] = {
                    "country": country, "currency": market["currency"],
                    "source": market["source_url"], "checked": market["checked_on"],
                    "standard": standard, "plans": kept_plans, "research": [provenance],
                }
                shipped.append((batch["batch"], *pair, "shipped"))
        for pair in sorted(confirmed - known):
            sys.exit(f"confirmed pair {pair} matches no research entry by name; match it or drop it by hand")

    for hand in HAND:
        service = services[hand["service"]]
        key = (hand["country"], hand["currency"])
        if key in service["markets"]:
            sys.exit(f"hand price {hand['service']} {key} is replaced by research; remove it from HAND")
        service["markets"][key] = {
            "country": hand["country"], "currency": hand["currency"], "source": hand["source"],
            "checked": hand["checked"], "standard": hand["standard"], "plans": hand["plans"], "hand": True,
        }
    for sid, currencies in HAND_REPLACED.items():
        for currency in currencies:
            if not any(cur == currency for (_, cur) in services[sid]["markets"]):
                sys.exit(f"hand price {sid} {currency} is not replaced by research; move it to HAND")

    for service in services.values():
        for market in service["markets"].values():
            url = urllib.parse.urlparse(market["source"])
            assert url.scheme == "https" and url.netloc, market["source"]
            assert len(market["checked"]) == 10, market["checked"]
            # A local name never makes two plans read alike: in a won market no two plans share the name a
            # Korean reader sees; anywhere, two plans sharing a name differ in how often they are charged
            # (Microsoft 365 by the month and by the year), which the app adds to tell them apart.
            shown = [(p.get("local", p["name"]), p["period"]) for p in market["plans"]]
            if len(set(shown)) != len(shown):
                sys.exit(f"{service['id']} {market['country']}: two plans read alike: {shown}")
            if market["currency"] == "KRW" and len({name for name, _ in shown}) != len(shown):
                sys.exit(f"{service['id']} KR: two plans share a Korean name: {shown}")
    unused = set(LOCAL) - used_local
    if unused:
        sys.exit(f"LOCAL names a plan the book does not ship: {sorted(unused)}")

    book = {
        "comment": "Generated by scripts/prices/build_price_book.py from scripts/prices/research_2026-12-06.json. "
                   "Do not edit by hand.",
        "services": [
            {"id": s["id"], "names": s["names"],
             "markets": sorted(s["markets"].values(), key=lambda m: (m["country"], m["currency"]))}
            for s in sorted(services.values(), key=lambda s: s["id"]) if s["markets"]
        ],
    }
    return book, shipped, dropped, plans_out, ambiguous


def main():
    book, shipped, dropped, plans_out, ambiguous = build()
    text = json.dumps(book, ensure_ascii=False, indent=1, sort_keys=False) + "\n"
    if "--check" in sys.argv:
        if not BOOK.exists() or BOOK.read_text(encoding="utf-8") != text:
            print("PriceBook.json is not what the research gives: run python3 scripts/prices/build_price_book.py")
            sys.exit(1)
        print("PriceBook.json matches the research")
        return
    BOOK.parent.mkdir(parents=True, exist_ok=True)
    BOOK.write_text(text, encoding="utf-8")

    priced = [s for s in book["services"] if s["markets"]]
    markets = [m for s in priced for m in s["markets"]]
    print(f"wrote {BOOK.relative_to(ROOT)}")
    print(f"services with a price: {len(priced)} (of {len(SERVICES) - 2} researched)")
    print(f"markets shipped: {len(markets)} ({sum(1 for m in markets if m.get('hand'))} hand-read)")
    print(f"research pairs shipped: {sum(1 for s in shipped if s[3] == 'shipped')}, "
          f"duplicates merged: {sum(1 for s in shipped if s[3] != 'shipped')}")
    by_currency = {}
    for s in priced:
        for m in s["markets"]:
            by_currency.setdefault(m["currency"], set()).add(s["id"])
    print("services by currency: " + ", ".join(f"{c} {len(v)}" for c, v in sorted(by_currency.items())))
    print(f"won prices (plans): {sum(len(m['plans']) for m in markets if m['currency'] == 'KRW')}")
    for currency in ("KRW", "JPY", "MXN"):
        plans = [p for m in markets if m["currency"] == currency for p in m["plans"]]
        print(f"{currency} plans with a name in the market's language beside the name as read: "
              f"{sum(1 for p in plans if 'local' in p)} of {len(plans)}")
    print(f"research pairs dropped: {len(dropped)}")
    for d in dropped:
        print("   ", " | ".join(d))
    print(f"plans left out: {len(plans_out)}")
    for p in plans_out:
        print("   ", " | ".join(p))
    print(f"named plans that are several plans (nothing filled in): {len(ambiguous)}")
    for a in ambiguous:
        print("   ", " | ".join(a))


if __name__ == "__main__":
    main()

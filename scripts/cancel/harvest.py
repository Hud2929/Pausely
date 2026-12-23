#!/usr/bin/env python3
"""Gathers, for each catalog service, the official pages most likely to say how it is cancelled.

    python3 scripts/cancel/harvest.py OUT.json            # every service in the catalog
    python3 scripts/cancel/harvest.py OUT.json "Netflix"  # only these

For a service at example.com it asks help.example.com and support.example.com for articles about
cancelling (Zendesk's public article API, and Intercom's search page), and reads the front page for
its own links to help, billing, terms, contact and cancelling. These are leads for whoever writes the
guide (`guides.py`), not answers.
"""
import concurrent.futures, json, pathlib, re, sys, urllib.parse
sys.path.insert(0, str(pathlib.Path(__file__).parent))
import page
from guides import catalog, site_domain

LINKS = re.compile(r"cancel|kündig|résili|help|support|faq|hilfe|aide|ayuda|soporte|terms|conditions|agb|cgv|contact|billing", re.I)
CONTENT = r"cancel|terminat|unsubscri|end your|kündig|résili|downgrad|renew"


def leads(domain, link):
    found = {"articles": [], "pages": []}
    hosts = [f"help.{domain}", f"support.{domain}"]
    if link:
        host = urllib.parse.urlsplit(link).netloc
        if re.match(r"help|support|hc\.|faq", host) and host not in hosts: hosts.append(host)
    front_status, _, _, front = page.page(f"https://www.{domain}/")
    if front_status != 200: front_status, _, _, front = page.page(f"https://{domain}/")
    seen = set()
    for address, title in front:
        host = urllib.parse.urlsplit(address).netloc
        if address in seen or not address.startswith("http") or not LINKS.search(address + " " + title): continue
        seen.add(address)
        if domain in host or re.search(r"zendesk|intercom|freshdesk|helpscout|gitbook|notion", host): found["pages"].append([address[:200], title[:60]])
        if re.search(r"zendesk\.com|intercom\.help", host) or re.match(r"(help|support|helpcenter|kb|faq|care)\.", host):
            if host not in hosts: hosts.append(host)
    for host in hosts[:5]:
        status, _, body = page.fetch(f"https://{host}/api/v2/help_center/articles/search.json?per_page=8&query=cancel%20subscription", 12)
        if status == "no such domain": continue
        try: results = json.loads(body)["results"] if status == 200 else []
        except (ValueError, KeyError, TypeError): results = []
        for item in results:
            name = item.get("title") or item.get("name") or ""
            if re.search(CONTENT, name + " " + (item.get("body") or ""), re.I): found["articles"].append([item["html_url"], name[:90]])
        if not results:
            status, final, _, links = page.page(f"https://{host}/en/?q=cancel+subscription")
            if status == 200:
                for address, title in links:
                    if "/articles/" in address and re.search(CONTENT, title + address, re.I): found["articles"].append([address.split("?")[0], title[:90]])
    unique = {}
    for address, title in found["articles"]: unique.setdefault(address, title)
    ranked = sorted(unique.items(), key=lambda pair: not re.search(r"cancel|kündig|résili", pair[1], re.I))
    return {"articles": [list(pair) for pair in ranked[:8]], "pages": found["pages"][:14]}


def main():
    out = pathlib.Path(sys.argv[1]); only = set(sys.argv[2:])
    rows = [row for row in catalog() if not only or row["name"] in only]
    done = json.loads(out.read_text()) if out.exists() else {}
    domains = {}
    for row in rows:
        domain = site_domain(row)
        if domain and domain not in done: domains.setdefault(domain, row["link"])
    print(f"{len(rows)} services, {len(domains)} sites to ask", flush=True)
    with concurrent.futures.ThreadPoolExecutor(48) as pool:
        waiting = {pool.submit(leads, domain, link): domain for domain, link in domains.items()}
        for count, future in enumerate(concurrent.futures.as_completed(waiting), 1):
            try: done[waiting[future]] = future.result()
            except Exception as error: done[waiting[future]] = {"articles": [], "pages": [], "error": str(error)[:80]}
            if count % 100 == 0:
                print(count, flush=True); out.write_text(json.dumps(done, ensure_ascii=False))
    out.write_text(json.dumps(done, ensure_ascii=False, indent=1))
    print(sum(bool(v["articles"]) for v in done.values()), "sites with articles about cancelling")


if __name__ == "__main__":
    main()

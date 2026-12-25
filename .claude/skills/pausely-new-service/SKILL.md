---
name: pausely-new-service
description: Adds a subscription service to Pausely's catalog with everything it needs - no duplicate, its category, its real logo, and a checked cancel guide (the exact cancel page, or the exact steps). Use whenever a service is added, renamed or removed in CatalogData.swift, when someone says a service is missing or "add X", when a cancel link or cancel steps are wrong or missing, when LinkCheckTests or CancelGuideTests fail, and to refresh old guides.
---

# A new service in Pausely

The owner's rule (2026-12-22): every subscription in the catalog, "every single one", has an exact link to
the page where it is cancelled, "not the page itself but cancel page", and where no link can get there,
the exact steps, specific to that service. A service without a checked guide fails `CancelGuideTests`.

## Adding a service

1. **Is it there already?** Search `Pausely/Services/CatalogData.swift` for the name, its old names and its
   Korean or Japanese name (`otherNames`). One row per service; a plan is not a row.
2. **Row.** `.init("Name", .category, "https://its-own-site/")` in the category's block. This link is the
   service's *site* (its logo and "Open" use it). The cancel page goes in the guide, never here.
3. **Logo.** `python3 scripts/logos/pack_add.py --save <new dir> domain.com`, look at the picture, then
   `--load <new dir>`. One run at a time.
4. **Guide.** Follow "Writing a guide" below into a file `new.json`, then:

       python3 scripts/cancel/guides.py check new.json     # must say all pass
       # second reader: see "The second reader"
       python3 scripts/cancel/guides.py merge new.json
       python3 scripts/cancel/guides.py build

5. **Counts and links.** `CatalogTests.testOneRowPerService` holds the number of services;
   `StoreListingTests` keeps the store text within 100 of it. `python3 scripts/links/check_links.py`.
6. **Tests.** `-only-testing:PauselyTests/CancelGuideTests -only-testing:PauselyTests/CancelHelpTests
   -only-testing:PauselyTests/CatalogTests -only-testing:PauselyTests/LinkCheckTests
   -only-testing:PauselyTests/StoreListingTests`.

Several services: do step 4 for all of them in one file. For more than about 15, split them between agents,
each with its own file, and merge one file at a time.

## Writing a guide

The format is at the top of `scripts/cancel/guides.py`. Read that first. Work in this order and stop at
the first that gives an answer:

1. **Leads**, if you were given some: `guides.py brief FILE.in.json` prints what they say. Otherwise `python3 scripts/cancel/harvest.py leads.json "Name"`.
2. **The company's own article on cancelling**: `page.py read URL`, with `--render` when it comes back
   bare; `page.py help HOST "cancel subscription"` where the help centre is a Zendesk one.
3. **The site's own list of pages**: `page.py sitemap DOMAIN` finds articles the front page does not link.
4. **WebSearch** (`mode: "standard"`): `<service> how to cancel subscription`, with `allowed_domains` set to
   the company's domain when the first results are other people's pages. Search in the country's language
   for a service of one country (解約, 해지, kündigen, résilier). A session has 1,000 searches,
   shared by all its agents, and gets about 100 back an hour: keep them for sites that refuse programs.
5. **Its terms**: the clause on cancelling, ending or not renewing. This is where a business service says
   "written notice 30 days before the end of the term", and how to give it.
6. **Its contact page**, when it publishes no way to cancel: `evidence: "contact"`, `way` email, form, chat or
   phone, the address from that page, and `{"do":"ask"}`. That is an honest answer. A guess is not.
   Only after its terms, its FAQ (folded answers need `--render`) and its account address have been read: "no published
   way" was the commonest mistake in the first 1,200 guides, and the answer usually stood in the terms.

What makes a guide right:

- **The company's own words only.** Never from memory, and never steps or phone numbers from other sites:
  search results for "cancel X" are full of made-up support numbers.
- **The best link.** `cancel` when the company's page names an address where cancelling happens; else
  `account`, the signed-in page with the button; else `help`, the article itself; `site` only when nothing
  deeper can be proven. Look at the `link:` lines `page.py read` prints: the article's own "Go to your Account
  page" is usually the best link there is. Try likely addresses with `page.py probe`.
- **Billed by the company itself.** The app already gives the steps for anything billed by Apple, Google Play
  or Amazon. Write the steps for someone who pays the company directly and list the stores in `stores`. When
  it is sold only inside its phone app and so billed only by Apple or Google, the way is `store`: no steps (the app
  shows Apple's own), `stores` filled in, the link and quote from the company's page or its App Store page. The way
  is `app`, with `{"do":"openApp"}`, only when the company bills by itself and cancels nowhere but in its app.
- **For a phone's browser.** When the article gives several routes (phone, desktop, app), take the one that
  works in a browser on an iPhone. `{"do":"browser"}` first when its app can't cancel.
- **Ending the plan, not the account.** Deleting an account can destroy data or lose a balance. Use it only when the
  company says that is how the plan ends. For pay-as-you-go, what stops the charges is the way.
- **`erases`** is asked for whenever a step deletes or closes something. `true`: files, passwords, backups, servers,
  podcasts, client records kept there are gone for good, and the app says so in red above the steps. Set it too when no
  step says delete but the company says ending the plan deletes what is kept ("deleted 30 days after the end"). `false`: only a plan,
  a seat or an empty account ends (a meal kit, YouTube's "Deactivate"). Look first for a way that ends the plan and keeps them.
- **The button's exact words**, in the language of the page, in the order they are pressed, from signing in to
  the last confirmation. Not "go to settings" but `{"do":"open","on":"Settings"}`. Leave out advice, offers and
  surveys; `reason` covers "tell us why", `finish` "follow the rest until it says cancelled".
- **The right service.** A row that is a plan of another ("Framer Basic") is cancelled where that service is.
  Rows of one company with one procedure get the same guide.
- **A contract has a notices clause.** For a business service read the terms for *notice*, *non-renewal* and
  *termination*, and then for how a notice must be given and to which address. "Notices must be in writing to
  legal@…" or by post is the way; an email to support would not count. (Three of the first fifty guides were
  wrong this way or the next.)
- **It has to work on an iPhone.** `page.py probe` says when a phone is sent to a front page instead.
- **Look for the deadline** ("the day before your next billing date", "5 days before delivery"): that is
  `notice`. And for the stores the company names: that is `stores`. Both were the commonest gaps.
- **A step names, it never describes**: the sentence is translated and what it names is not. With no number on the page
  use `number`, `card` or `agent`; an address that stands in the contract is `contract`; a site of the customer's own is
  `signInOwn` with the company's name; an administrator is `admin`; one server, project or show among several is `pickOne`,
  "your workspace" or company `pickAccount`; a link that comes by mail `emailedLink`; a name to type is `typeAsked`, a password
  or email `verify`. A subject line it asks for is `subject`, a text message `sms`, registered post `registered`. The check refuses the rest.
- **An icon has no words**: a pencil is `pencil`, three dots `more`, a gear `gear`, an arrow or caret beside a button
  `arrow` on that button's words. Never "pencil icon" as if it were written there.
- **A box to tick** is `agree`, a Save button without a name `save`, a word to type `type`, a password or address asked again `verify`,
  a page that only works as the desktop website `desktop`.
- **`notice` counts back in the app**: "Cancel by Apr 10. It renews on May 10 and asks for notice before that: 30 days." So it is
  what the page asks for before a renewal, never how long the end of the contract takes afterwards.
- **`region` and `sites`**: steps read on one country's site carry its `region`. Where the company has a site of its own in other
  countries with the same cancel path (Audible, Amazon), `sites` names each host, and only those that were seen to work.
- **`roku` in `stores`** only if the service says Roku can bill it *and* lets Roku cancel it. Disney+, Hulu, ESPN and Sling are
  cancelled with themselves even then (support.roku.com/article/manage-or-cancel-subscriptions).
- **Business days** become calendar days that are never too few (5 business days: 7).
- **Accounts of different ages** can have different buttons: take the ones most people see.
- **`none`** only for something that never charges again: a free service, a free loyalty card, a one-time
  purchase. Its quote says so.
- **A service that has closed**: say so in `note` and use what its site still says.

## The second reader

Someone who did not write the guide reads it, opening the source again, and tries to show it is wrong:
the wrong service or plan, a missing or extra press, a button that belongs to another task (deleting the
account, pausing), a link that does not go where it says, a notice period missed, a store-only service given
web steps. Fix what is wrong and run `check` again. A guide nobody but its writer read is not merged.

## Refreshing

    python3 scripts/cancel/guides.py stale 180     # guides last checked more than 180 days ago
    python3 scripts/cancel/guides.py todo          # services with no guide

Rewrite those as above. `page.py` keeps a page for 14 days in `~/Library/Caches/pausely-pages`.

Nothing here is pushed or submitted without the owner's word.

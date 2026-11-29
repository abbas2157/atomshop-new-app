# Build prompt — Reviews in the Atomshop customer app

Give this whole file to whoever builds the Flutter screens. The server side is live; nothing here
needs a backend change.

**API contract:** `docs/reviews-api.md` (in this repo) (read it — this prompt does not repeat the field
lists). **Rules:** `docs/review-system-plan.md` in the **atomshop server repo**.

---

## What you are building

Three screens and one entry point, so a customer can rate the seller who served them, the product
they bought, and — on a cash purchase — the Brand Partner.

Atomshop reads every review before anyone sees it. The app must never imply a review is public the
moment it is sent.

## The rule, in the words the app should use

> After an order is **completed**, you can review the **seller**, the **product**, and — if you
> paid cash — the **brand**.

Never invent this rule in the app. `GET api/account/reviews/pending` already says which orders
qualify and which targets are still open; `can_write` is false when they have already reviewed that
target or the window has closed.

---

## 1. "My reviews" (`GET api/account/reviews/pending`, `GET api/account/reviews`)

Reached from the account menu, and from the push described in §4.

Two sections:

**Waiting for your review** — one card per open target, from `pending`. Each card: the business or
product name, a line saying which it is ("The seller who served you" / "The product you bought" /
"The brand"), the order title, and a **Write a review** button. Use `waiting` for a badge on the
menu item.

**What you have written** — from `index`. Each: stars, the target name, the date, the words, any
photos, and a state chip from `status_label`:

| status | chip | tone |
|---|---|---|
| `pending` | Waiting to be shown | amber |
| `published` | Showing | green |
| `hidden` | Not shown | grey |

A hidden review gets no explanation beyond the chip — the server deliberately sends none. If they
tap it, offer "Contact support", nothing more.

Every card has **Change it**, which opens the form in edit mode.

Empty state: *"You have not written a review yet. Once an order is completed it appears here."*

## 2. The review form (`POST api/account/reviews`)

**One target per submission.** To rate the seller and the product, that is two trips — the list
makes the choice, the form does one job. Do not build a three-rating form; the proof files would
then belong to nothing in particular.

- **Stars, 1–5**, large tap targets, with the chosen value in words beside them
  (Poor · Not great · Okay · Good · Excellent). The words matter: a colour alone is not a rating.
- **A comment box.** Required only when `rules.comment_required`; honour `comment_min` /
  `comment_max` as a live counter. Under it: *"Please do not put your phone number, CNIC or address
  here — everyone can read a review."*
- **Add proof** when `rules.files_max > 0`: camera or gallery, up to `files_max`, each under
  `file_mb` MB, types from `rules.file_types`. Show thumbnails with a remove button.
- **Before sending**, a quiet line: *"Atomshop checks every review before it goes up."* — driven by
  `rules.moderated`, not hard-coded.
- Tell them their name shows as "Ahmed K.", never in full.

**Build the whole form from `rules`.** They are admin settings and change without an app release.
If you hard-code 1000 characters or 4 files, the app will one day refuse what the server accepts,
or accept what it refuses.

### Edit mode (`POST api/account/reviews/{uuid}`)

Same form, pre-filled. Two things to say plainly:

- A review that was showing **goes back to waiting** when changed. Say so before they save.
- Files sent on an edit are **added**, not replaced.

### Errors

A refusal is `422` with a human `message` and `data.reason`. **Show `message`**; branch on `reason`:

| reason | what to do |
|---|---|
| `already` | they reviewed this already — refresh the list |
| `window` | the time to review has passed — remove the card |
| `not_completed` | the order is not finished — refresh |
| `off`, `kind_off` | reviews are paused — hide the entry point |
| `not_yours`, `no_target`, `brand_not_cash`, `not_catalogue` | should not happen from a card the list gave you; log it |

## 3. Reviews on a product or seller screen (`GET api/reviews/{type}/{id}`)

Public, no token. `{type}` is `seller`, `brand` or `product`.

- A summary block: the average large, stars, the count, and the five-bar spread.
- Then the reviews: stars, `name` (already shortened — never show a full name), *Verified buyer*
  badge, the date, the words, photo thumbnails that open full screen, and the business's `reply` in
  an indented block when present.
- Paginate on scroll.

**Show nothing at all when `summary.count` is 0** — no empty block, no "0 reviews". A product with
no reviews should look like a product without a review section. The server sends 0 both when there
are none and when Atomshop has reviews switched off; the app does not need to tell those apart.

Product and seller cards already carry `rating` / `rating_count` (and `api/products/{id}` has a
`reviews` block), so show stars on a card **without** calling this endpoint. Call it only when they
open the reviews.

## 4. Push notifications

Three types arrive with `screen: reviews`:

| `type` | when | where to go |
|---|---|---|
| `review_invite` | their order was completed | My reviews, scrolled to that order (`order_id`, `order_type`) |
| `review_published` | Atomshop showed their review | My reviews, highlighting `review_uuid` |
| `review_reply` | the seller or brand answered them | the same, opened on that review's reply |

One invite per order, never a reminder.

## 5. Proof files

`files[].url` is a plain authenticated `GET` that streams the file. A **published** review's files
open for anyone; a waiting or hidden one's only for its author. Do not cache these beyond the
session — they are not on a public bucket.

---

## Please do not

- Build a "report this review" button. There is no endpoint, and moderation is Atomshop's.
- Show a rating you calculated yourself. The server's average is the one buyers and the business
  both see.
- Say "your review is live" after a successful POST. Read `status` — it is almost always `pending`.
- Show a reviewer's full name anywhere. `name` is already `Ahmed K.`; there is no other field.

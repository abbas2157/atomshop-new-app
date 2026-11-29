# Customer app — reviews

What the Atomshop app needs to let a customer review a seller, a Brand Partner or a product, and to
show a rating on a profile or product screen.

Every response is the usual envelope: `{ success, message, data }`.
Rules: `docs/review-system-plan.md` · TRD `docs/trd/2026-11-29-reviews-phase-2-customers.md`

---

## The rule, so the app can explain it

> After an order is **completed**, the customer can review the **seller** who served them, the
> **product** they bought, and — only when the order was **paid in cash** — the **Brand Partner**.

No purchase, no review. Every review waits for Atomshop before anyone sees it (unless admin has
switched that off, which `rules.moderated` tells you).

---

## 1. What can I review? — `GET api/account/reviews/pending`

`auth:sanctum`.

```json
{ "success": true, "data": {
  "waiting": 2,
  "orders": [{
    "order_type": "Custom", "order_id": 2379,
    "title": "Galaxy A36 128GB", "kind": "cash",
    "completed_at": "2026-11-20", "window_closed": false,
    "targets": [
      { "type": "seller",  "id": 488, "name": "Ali Mobiles", "review": null, "can_write": true },
      { "type": "product", "id": 169, "name": "Galaxy A36",  "review": { "uuid": "…", "status": "pending" }, "can_write": false },
      { "type": "brand",   "id": 12,  "name": "Samsung",     "review": null, "can_write": true }
    ]
  }],
  "rules": {
    "enabled": true, "comment_required": false, "comment_min": 0, "comment_max": 1000,
    "files_max": 4, "file_mb": 4, "file_types": ["jpg","jpeg","png","webp","pdf"],
    "moderated": true
  }
}}
```

- `waiting` is how many targets are still open — use it for a badge.
- `can_write` is already false when they have reviewed that target or the window has closed; do not
  work it out yourself.
- **Build the form from `rules`.** They are admin settings and can change without an app release.

## 2. Write one — `POST api/account/reviews`

`multipart/form-data` when there are files, otherwise JSON.

| Field | | |
|---|---|---|
| `order_type` | required | `Normal` or `Custom`, straight from `pending` |
| `order_id` | required | |
| `target_type` | required | `seller`, `brand` or `product` |
| `target_id` | required | |
| `rating` | required | 1–5 |
| `comment` | optional | unless `rules.comment_required` |
| `files[]` | optional | up to `rules.files_max`, each ≤ `rules.file_mb` MB |

**One target per request.** To rate the seller and the product, send two.

Success returns the review (§4). A refusal is `422` with a plain message and
`data.reason` — `already`, `window`, `not_completed`, `not_yours`, `kind_off`, `off`,
`brand_not_cash`, `not_catalogue`. Show `message`; `reason` is for your own branching.

## 3. Change one — `POST api/account/reviews/{uuid}`

Same fields minus the order and target. Files sent here are **added**, not replaced.

A review that was showing goes **back to waiting** — say so, so nobody thinks their review vanished.

## 4. My reviews — `GET api/account/reviews`

`?per_page=` up to 50.

```json
{ "uuid": "…", "target_type": "seller", "target_id": 488, "target_name": "Ali Mobiles",
  "order_type": "Custom", "order_id": 2379,
  "rating": 5, "comment": "…",
  "status": "pending", "status_label": "Waiting to be shown", "can_edit": true,
  "files": [{ "uuid": "…", "url": "https://…/reviews/file/…", "kind": "image" }],
  "reply": null, "created_at": "2026-11-29" }
```

`status` is `pending | published | hidden`; `status_label` is the words to show. A hidden review is
**not** explained to the customer beyond "Not shown" — if they ask, they contact support.

## 5. A seller's, brand's or product's reviews — `GET api/reviews/{type}/{id}`

Public, no token. `{type}` is `seller`, `brand` or `product`. `?per_page=` up to 50.

```json
{ "summary": { "count": 23, "average": 4.3, "stars": {"5":14,"4":5,"3":2,"2":1,"1":1} },
  "reviews": [{ "uuid": "…", "rating": 5, "comment": "…", "name": "Ahmed K.",
                "verified_buyer": true, "files": [{"url":"…","kind":"image"}],
                "reply": "Thank you!", "created_at": "2026-11-20" }],
  "pagination": { "page": 1, "per_page": 10, "total": 23, "last_page": 3 } }
```

An empty `summary.count` with no reviews means either nothing is published **or** Atomshop has
reviews switched off — the app shows nothing either way, so it does not need to tell them apart.

`name` is already shortened to `Ahmed K.` — never ask for or show a reviewer's full name.

## 6. Where ratings already appear

- `GET api/products/{id}` → a `reviews` block: `{ count, average, stars }`
- `GET api/app/sellers`, `…/sellers/{slug}` → `rating`, `rating_count`
- `GET api/app/brands/{slug}` → `rating`, `rating_count`

A rating there means you can show stars on a card without calling §5; call §5 only when the
customer opens the reviews.

## 7. Proof files

`files[].url` is a normal `GET` that streams the file. A **published** review's files open for
anyone; a waiting or hidden one's open only for its author (with their token) and for Atomshop
staff. Nothing is on a public bucket, so do not cache these URLs beyond the session.

## 8. The invite

When an order is completed the customer gets a push with `type: review_invite` and
`screen: reviews`, plus `order_id` and `order_type`. Open the reviews screen, scrolled to that
order. One per order; there is no reminder.

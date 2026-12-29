# Bookly — Firestore Data Model

Frozen reference for the whole project.

- **Live** fields/collections exist in the current app and MUST NOT be renamed,
  removed, or retyped.
- **Agreed** fields are reviewed and approved at A4; they are additive and get
  populated as the owning feature (B2 friends, B4 ratings/recommender) lands.
- **Migration** notes mark the few pre-freeze corrections that change existing
  shapes; apply them while freezing, before B-work starts.

## Conventions

- Document IDs are Firestore auto-IDs unless stated otherwise.
- All dates are stored as Firestore `Timestamp`.
- A field typed `uid` holds a Firebase Auth user id (the `users` document ID).
- `?` marks a nullable/optional field.
- `*Lower` fields are lowercased copies kept for case-insensitive **prefix**
  search (`>=`/`<` range queries). Firestore has no substring/full-text search;
  anything beyond prefix needs an external index (e.g. Algolia/Typesense).
- Clients read with `userId`-filtered queries; offline reads are served from the
  persistent cache (web uses IndexedDB, enabled in `main.dart`).

---

## Current collections

### `users` — doc ID = Auth `uid`

| Field          | Type      | Status | Notes                                     |
|----------------|-----------|--------|-------------------------------------------|
| `email`        | string    | Live   |                                           |
| `createdAt`    | Timestamp | Live   |                                           |
| `role`         | string    | Live   | `'user'` \| `'librarian'` \| `'admin'`    |
| `libraryId`    | string?   | Live   | Set for librarians: library they manage   |
| `displayName`  | string     | Migration | B2/B3: shown in search, friend & review lists; backfill existing users from the email local-part |
| `usernameLower`| string     | Migration | B2: lowercased search name; backfill derived + de-duplicated (see uniqueness note) |
| `photoUrl`     | string?    | Agreed    | Optional avatar                           |
| `favoriteGenres`| string[]? | Agreed    | B4: expressed interests; solves cold-start. Values come from the shared genre enum (see Genre vocabulary) |

`displayName`/`usernameLower` are captured at sign-up and **backfilled for
pre-freeze accounts** (`displayName` from the email local-part, `usernameLower`
derived from it and de-duplicated). Without the backfill a B2 search over
`usernameLower` silently drops every existing user. User search runs on
`usernameLower`, never `email` (privacy).

**`usernameLower` uniqueness:** treated as a non-unique search name by default —
a search may return several matches, which is acceptable. If unique handles are
required instead, Firestore has no unique constraint: add a `usernames`
reservation collection (doc ID = `usernameLower` → `{ uid }`) claimed in the
sign-up transaction. Decide before B2 starts; it changes the sign-up flow.

### `books` — doc ID = auto

| Field          | Type      | Status | Notes                                     |
|----------------|-----------|--------|-------------------------------------------|
| `title`        | string    | Live   |                                           |
| `author`       | string    | Live   |                                           |
| `coverUrl`     | string?   | Live   | Google Books thumbnail; rewrite to `https` |
| `description`  | string?   | Live   |                                           |
| `publishedDate`| string?   | Live   | As returned by Google Books               |
| `pageCount`    | number?   | Live   |                                           |
| `genre`        | string?   | Live   | First category                            |
| `categories`   | string[]? | Live   | Raw Google Books categories               |
| `googleBooksId`| string?   | Live   | Source volume id; used for de-duplication |
| `retired`      | bool?     | Live   | `true` when no copies remain in any library |
| `datasetBookId`| number?   | Live   | Optional goodbooks-10k book id. `recommender/` matches books by title and author, so it is only needed when that fails |
| `titleLower`   | string    | Agreed | Prefix search; write on create/update     |
| `authorLower`  | string?   | Agreed | Prefix search by author                   |
| `rentalCount`  | number?   | Agreed | B4 popularity/trending; increment on rent |
| `ratingAvg`    | number?   | Agreed | B4: mean of `reviews.rating` (see maintenance below) |
| `ratingCount`  | number?   | Agreed | B4: number of reviews                     |

Current `searchBooks` fetches up to 200 books and filters by substring
client-side — fine for a seeded catalog, but it does not scale. Prefix queries
over `titleLower`/`authorLower` are the Firestore-native replacement; keep the
external-index option open if real substring search is required.

**Genre vocabulary:** `genre`/`categories` hold raw Google Books strings
("Fiction / Fantasy / Epic"), while B4 cold-start matches `users.favoriteGenres`.
Both sides must resolve to one fixed genre enum — either onboarding and book
ingestion write normalized values, or B4 normalizes categories to the enum at
read time — otherwise the join mostly misses.

### `libraries` — doc ID = auto

| Field  | Type   | Status | Notes        |
|--------|--------|--------|--------------|
| `name` | string | Live   | Display name |

#### `libraries/{libraryId}/books/{bookId}` — doc ID = `bookId`

Per-library stock summary so catalog lists (and offline snapshots) don't read
the whole `copies` subcollection to show "3 of 5 available here".

| Field           | Type   | Status | Notes                                                       |
|-----------------|--------|--------|-------------------------------------------------------------|
| `copyCount`     | number | Agreed | Total copies; maintained in the add/remove/reserve/return transactions |
| `availableCount`| number | Agreed | Copies with `copyStatus == 'available'`; same transaction   |

#### `libraries/{libraryId}/books/{bookId}/copies/{copyId}` — doc ID = auto

Physical copies of a book held by a library. This is the reserve-then-collect
core of the upgrade, so the status is modelled explicitly.

| Field               | Type       | Status    | Notes                                   |
|---------------------|------------|-----------|-----------------------------------------|
| `bookTitle`         | string     | Live      | Denormalized for display                |
| `createdAt`         | Timestamp  | Live      | `serverTimestamp()`                     |
| `rentedBy`          | uid?       | Live      | Holder while reserved or rented, else `null` |
| `reservedAt`        | Timestamp? | Live      | Set when a copy is reserved             |
| `available`         | bool       | Migration | **Deprecated.** Keep as a derived mirror of `copyStatus == 'available'` during transition so existing `where('available', true)` queries keep working |
| `copyStatus`        | string     | Agreed    | `'available'` \| `'reserved'` \| `'rented'` — source of truth |
| `reservationExpiresAt`| Timestamp?| Agreed  | Hold expiry; lets an uncollected reservation auto-release |

**Migration:** backfill `copyStatus` from `available`, and set each parent
`libraries/{lib}/books/{bookId}` summary's `copyCount`/`availableCount` from its
copies. A scheduled job (or TTL + client check) releases copies whose
`reservationExpiresAt` has passed.

**Availability moves atomically.** `copyStatus` (truth), `available` (deprecated
mirror) and the parent `availableCount` are three views of one fact, so every
transition writes all three in a single transaction:

- **reserve** (`available → reserved`): `copyStatus = 'reserved'`,
  `available = false`, `availableCount -= 1`; set `rentedBy`/`reservedAt`.
- **return** (`rented → available`): `copyStatus = 'available'`,
  `available = true`, `availableCount += 1`; clear `rentedBy`.
- **auto-release** (`reserved → available`, hold expired): same writes as return
  (`copyStatus = 'available'`, `available = true`, `availableCount += 1`, clear
  `rentedBy`) — otherwise the aggregate drifts for exactly the copies that time
  out.

Keep `available` in sync until all readers have moved to `copyStatus`.

### `rentals` — doc ID = auto

| Field         | Type       | Status    | Notes                               |
|---------------|------------|-----------|-------------------------------------|
| `userId`      | uid        | Live      | Renter                              |
| `bookId`      | string     | Live      | → `books`                           |
| `bookTitle`   | string     | Live      | Denormalized for display            |
| `bookCoverUrl`| string?    | Migration | Relax from required `string`; empty today, should allow null to match `books.coverUrl` |
| `rentalDate`  | Timestamp  | Live      | Creation time (named per-collection; the rest use `createdAt`) |
| `dueDate`     | Timestamp  | Live      | Drives the calendar/due view        |
| `returnedDate`| Timestamp? | Live      | Set on return                       |
| `status`      | string     | Live      | `'active'` \| `'returned'` (may gain `'reserved'` if a pickup step is added, mirroring `copyStatus`) |
| `libraryId`   | string     | Migration | Required for new rentals (library pickup is the point); optional retained only for legacy mobile records |
| `copyId`      | string     | Migration | Required for new rentals; optional only for legacy records |

### `reviews` — see B4 below (live; likes are not stored yet)

### `recommendations` — doc ID = Auth `uid`, or `popular`

Written only by `recommender/run_job.py` (user-based KNN); the app only reads.
`popular` is the fallback for users without their own list.

| Field       | Type      | Status | Notes                                     |
|-------------|-----------|--------|-------------------------------------------|
| `books`     | map[]     | Live   | `{ bookId, score }`, best first; `score` is the predicted rating (1–5), `null` in `popular`. Empty when the user has too few ratings |
| `updatedAt` | Timestamp | Live   | When the job last ran                     |

---

## Reserved collections (pre-agreed, not yet built)

### B2 — Friends

#### `friendRequests` — doc ID = sorted pair `{minUid}_{maxUid}`

The sorted-pair ID enforces one pending request per pair in **either**
direction (no duplicates/spam); direction lives in the fields.

| Field        | Type      | Notes                                       |
|--------------|-----------|---------------------------------------------|
| `fromUserId` | uid       | Sender                                       |
| `toUserId`   | uid       | Recipient                                    |
| `status`     | string    | `'pending'` \| `'accepted'` \| `'declined'`  |
| `createdAt`  | Timestamp |                                              |
| `respondedAt`| Timestamp?| Set when accepted/declined                   |

**Lifecycle:** the single per-pair doc moves `pending → accepted → declined` and
is never duplicated. A re-request after a decline overwrites the same doc back to
`pending` (the rules must allow this transition, or the pair is blocked forever).
On **accept**, delete the request doc — the `friends` edges below become the
source of truth, and deleting frees the ID so the pair can re-friend after a
later unfriend; a kept `accepted` doc would block a fresh request.

#### `users/{uid}/friends/{friendUid}` — doc ID = friend's `uid`

Written for both users when a request is accepted (symmetric edges).

| Field   | Type      | Notes               |
|---------|-----------|---------------------|
| `since` | Timestamp | When they connected |

### B4 — Ratings & reviews

#### `reviews` — doc ID = `{userId}_{bookId}`

The deterministic ID enforces one review per (user, book) at the database level
and makes edit/delete a direct doc reference instead of a query.

| Field       | Type       | Notes                        |
|-------------|------------|------------------------------|
| `bookId`    | string     | → `books`                    |
| `userId`    | uid        | Author                       |
| `userDisplayName`| string? | Denormalized author name (snapshot of `users.displayName`) so a review list skips an N+1 user lookup |
| `rating`    | number     | 1–5                          |
| `text`      | string?    | Optional review body         |
| `createdAt` | Timestamp  |                              |
| `updatedAt` | Timestamp? | Set on edit                  |

`books.ratingAvg`/`ratingCount` are maintained from `reviews` in the same
transaction as the review write/edit/delete (or by a Blaze Cloud Function
trigger on `reviews`, which is already budgeted). **A delete must decrement
`ratingCount` and recompute `ratingAvg`.**

---

## Indexes to expect

Firestore prompts for a composite index the first time each query runs:

- `reviews` by `bookId` (a book's reviews) and by `userId` (a user's reviews).
- `friendRequests` by `toUserId` + `status` (incoming) and by `fromUserId` +
  `status` (sent).
- `books` ordered by `rentalCount` (trending) and by `titleLower` (search).

## Security rules (scope by `uid`)

- `rentals`, `friends`: a user may only write/delete their own rows
  (`request.auth.uid` matches the owner field or path segment).
- `reviews/{reviewId}`: on **create/update**, bind the ID to the caller, not
  just the `userId` field — otherwise a user can write doc `victimUid_bookId`
  with their own uid in the field and squat the victim's slot. Require
  `reviewId == request.auth.uid + '_' + request.resource.data.bookId`. On
  **delete** there is no `request.resource`, so authorize on the existing doc
  instead: `resource.data.userId == request.auth.uid`.
- `friendRequests/{reqId}`: the caller's uid must be one of the two ID halves,
  and `fromUserId`/`toUserId` must match those halves. Allow the
  `declined → pending` re-request transition and let an owner delete their own
  accepted/declined doc.
- `recommendations`: a user may read only their own document and `popular`; no
  client writes. Ready-made rules: `docs/firestore_rules_to_add.txt`.
- `users`: self-write own profile; `usernameLower`/`displayName` world-readable,
  `email` not exposed to search.
- `copies` and the `libraries/{lib}/books/{bookId}` counters: written only
  through server-validated transactions; clients do not flip `copyStatus` or the
  counts directly outside the reserve/return paths.

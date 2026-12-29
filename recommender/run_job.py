"""Calculates recommendations and saves them for the app.

    python run_job.py --key KEY.json           # show the results
    python run_job.py --key KEY.json --write   # save them
    python run_job.py --key KEY.json --write --watch   # keep them up to date

Only books in Bookly's own catalogue are used and recommended. Every run looks
them up in the dataset again, so newly added books are picked up by themselves.

Reads `books`, `reviews` and `rentals`, and writes:
    recommendations/{uid}     one list per user who wrote a review
    recommendations/popular   the fallback for everyone else
    books/{id}                only ratingAvg and ratingCount, only if they are wrong
"""

import argparse
import threading
import time

import numpy as np
from firebase_admin import firestore
from scipy import sparse

import dataset
import firestore_client
from knn import UserKNN, top_books
from matching import match_books

POPULAR = "popular"
BATCH = 250

# The collections the job reads, and the only fields it needs from them.
FIELDS = {
    "books": [
        "title",
        "author",
        "retired",
        "datasetBookId",
        "ratingAvg",
        "ratingCount",
    ],
    "reviews": ["userId", "bookId", "rating"],
    "rentals": ["userId", "bookId"],
}

# Changes to these alone are no reason to calculate again.
AVERAGE_FIELDS = {"ratingAvg", "ratingCount"}

CHECK_SECONDS = 1
SETTLE_SECONDS = 2
RECONNECT_SECONDS = 5


def compute(books, reviews, rentals, dataset_ratings, n=15):
    """Pure calculation, no Firestore.

    books:           {book id: data}
    reviews:         list of review data (userId, bookId, rating)
    rentals:         list of rental data (userId, bookId)
    dataset_ratings: DataFrame with user_id, book_id, rating
    Returns ({uid: [{bookId, score}]}, [{bookId, score}] of popular books).
    """
    book_ids = list(books)
    column = {book_id: i for i, book_id in enumerate(book_ids)}
    hidden = np.array([books[b].get("retired") is True for b in book_ids], dtype=bool)

    # Two documents for one dataset book: the first keeps the dataset ratings.
    dataset_column = {}
    for book_id, i in column.items():
        dataset_id = books[book_id].get("datasetBookId")
        if dataset_id is not None:
            dataset_column.setdefault(int(dataset_id), i)

    # One rating per (user, book); skip broken or orphaned reviews.
    own = {}
    for review in reviews:
        uid, book_id = review.get("userId"), review.get("bookId")
        rating = review.get("rating")
        if uid and book_id in column and is_valid_rating(rating):
            own[uid, column[book_id]] = float(rating)
    uids = sorted({uid for uid, _ in own})
    own_row = {uid: i for i, uid in enumerate(uids)}

    # Bookly users come first, dataset users below them.
    known = dataset_ratings[dataset_ratings["book_id"].isin(dataset_column)]
    dataset_users, dataset_rows = np.unique(known["user_id"], return_inverse=True)
    rows = np.concatenate([[own_row[uid] for uid, _ in own], dataset_rows + len(uids)])
    cols = np.concatenate([[c for _, c in own], known["book_id"].map(dataset_column)])
    values = np.concatenate([list(own.values()), known["rating"]])
    shape = (len(uids) + len(dataset_users), len(book_ids))
    matrix = sparse.csr_matrix(
        (values.astype(np.float32), (rows.astype(int), cols.astype(int))), shape=shape
    )

    # The books with the most ratings of 4 or 5.
    liked = np.bincount(matrix.indices[matrix.data >= 4], minlength=len(book_ids))
    popular = [
        {"bookId": book_ids[i], "score": None}
        for i in np.argsort(-liked, kind="stable")
        if liked[i] > 0 and not hidden[i]
    ][:n]

    rented = {}
    for rental in rentals:
        if rental.get("bookId") in column:
            rented.setdefault(rental.get("userId"), []).append(column[rental["bookId"]])

    result = {}
    if uids:
        model = UserKNN(matrix)
        for start in range(0, len(uids), BATCH):
            chunk = np.arange(start, min(start + BATCH, len(uids)))
            for row, scores in zip(chunk, model.score(matrix[chunk], own_rows=chunk)):
                scores.ranking[hidden] = -np.inf
                scores.ranking[rented.get(uids[row], [])] = -np.inf
                result[uids[row]] = [
                    {
                        "bookId": book_ids[i],
                        "score": round(float(scores.predicted[i]), 2),
                    }
                    for i in top_books(scores, n)
                ]
    return result, popular


def is_valid_rating(rating):
    return isinstance(rating, (int, float)) and 1 <= rating <= 5


def wrong_averages(books, reviews):
    """{book id: correct ratingAvg and ratingCount} for books that need it.

    The app updates both with every review, but an app version that forgets to
    would leave them wrong for good.
    """
    ratings = {}
    for review in reviews:
        if is_valid_rating(review.get("rating")):
            ratings.setdefault(review.get("bookId"), []).append(review["rating"])

    wrong = {}
    for book_id, book in books.items():
        own = ratings.get(book_id, [])
        average = sum(own) / len(own) if own else 0
        saved_average = book.get("ratingAvg") or 0
        saved_count = book.get("ratingCount") or 0
        if saved_count != len(own) or abs(saved_average - average) > 0.001:
            wrong[book_id] = {"ratingAvg": average, "ratingCount": len(own)}
    return wrong


def pick_fields(name, data):
    return {field: data.get(field) for field in FIELDS[name] if field in data}


def read_all(db):
    """{collection name: {document id: data}}"""
    return {
        name: {doc.id: doc.to_dict() for doc in db.collection(name).select(f).stream()}
        for name, f in FIELDS.items()
    }


class Job:
    """Calculates everything from the given data and saves what changed."""

    def __init__(self, db, count, write):
        self.collection = db.collection("recommendations")
        self.db = db
        self.count = count
        self.write = write
        self.ratings = dataset.load_ratings()
        self.titles = dataset.load_titles()
        # Someone who deleted all their reviews must not keep an old list.
        self.known = {doc.id for doc in self.collection.select([]).stream()}
        self.last = {}  # what the previous run calculated

    def run(self, data):
        """Returns ({uid: books} that changed since the last run, all books)."""
        books = {book_id: dict(book) for book_id, book in data["books"].items()}
        self.fix_averages(books, data["reviews"].values())
        for book_id, dataset_id in match_books(books, self.titles).items():
            books[book_id]["datasetBookId"] = dataset_id

        lists, popular = compute(
            books,
            list(data["reviews"].values()),
            list(data["rentals"].values()),
            self.ratings,
            self.count,
        )
        for uid in self.known:
            lists.setdefault(uid, [])
        lists[POPULAR] = popular

        changed = {u: items for u, items in lists.items() if self.last.get(u) != items}
        if self.write:
            now = firestore.SERVER_TIMESTAMP
            firestore_client.write_all(
                self.db,
                [
                    (self.collection.document(uid), {"books": items, "updatedAt": now})
                    for uid, items in changed.items()
                ],
            )
        self.known.update(lists)
        self.last = lists
        return changed, books


    def fix_averages(self, books, reviews):
        wrong = wrong_averages(books, reviews)
        for book_id, right in wrong.items():
            book = books[book_id]
            old = f"{book.get('ratingAvg') or 0:.2f} from {book.get('ratingCount') or 0}"
            new = f"{right['ratingAvg']:.2f} from {right['ratingCount']}"
            action = "Corrected" if self.write else "Would correct"
            print(f"{action} the average of {book.get('title')}: {old} -> {new}")
        if self.write:
            collection = self.db.collection("books")
            firestore_client.write_all(
                self.db, [(collection.document(i), right) for i, right in wrong.items()]
            )


def without_averages(data):
    return {
        **data,
        "books": {
            book_id: {k: v for k, v in book.items() if k not in AVERAGE_FIELDS}
            for book_id, book in data["books"].items()
        },
    }


def print_books(books, review_count):
    unknown = [b.get("title") for b in books.values() if b.get("datasetBookId") is None]
    print(
        f"{len(books)} books in Bookly, {len(books) - len(unknown)} found in the "
        f"dataset. {review_count} reviews."
    )
    if unknown:
        print("Not in the dataset, so KNN has too few ratings to recommend them:")
        for name in unknown:
            print(f"  {name}")


def print_lists(lists, books):
    def title(item):
        return books[item["bookId"]].get("title")

    for uid, items in lists.items():
        if uid == POPULAR:
            continue
        if items:
            print(f"\n{uid}")
            for item in items[:5]:
                print(f"  {item['score']:.1f}  {title(item)}")
        else:
            print(f"\n{uid}\n  not enough ratings yet, the app shows its fallback")
    if POPULAR in lists:
        names = ", ".join(str(title(i)) for i in lists[POPULAR][:5])
        print(f"\nPopular: {names}")


def watch(db, job, last_data):
    """Run the job again whenever a rating, book or rental changes."""
    data = {}
    changed = threading.Event()

    def listen(name):
        def on_snapshot(docs, changes, read_time):
            data[name] = {doc.id: pick_fields(name, doc.to_dict()) for doc in docs}
            changed.set()

        return db.collection(name).on_snapshot(on_snapshot)

    listeners = {name: listen(name) for name in FIELDS}
    print("\nWatching for new ratings and books. Press Ctrl+C to stop.")
    try:
        while True:
            for name, listener in listeners.items():
                if not listener.is_active:
                    print(f"Lost the connection to {name}, connecting again ...")
                    listener.close()
                    time.sleep(RECONNECT_SECONDS)
                    listeners[name] = listen(name)

            if not changed.wait(timeout=CHECK_SECONDS):
                continue
            # One review changes two documents, so let things settle first.
            time.sleep(SETTLE_SECONDS)
            changed.clear()
            current = dict(data)
            # Ignores changes KNN does not use, such as a book's description.
            if len(current) < len(FIELDS):
                continue
            if without_averages(current) == without_averages(last_data):
                continue

            print(f"\n[{time.strftime('%H:%M:%S')}] Something changed, calculating ...")
            try:
                lists, books = job.run(current)
            except Exception as error:  # such as no internet: keep watching
                print(f"That did not work, trying again: {error}")
                time.sleep(RECONNECT_SECONDS)
                changed.set()
                continue
            last_data = current
            print_lists(lists, books)
            if not lists:
                print("No list changed.")
            elif job.write:
                print(f"\nSaved {len(lists)} documents.")
            else:
                print("\nNot saved. Add --write to save.")
    except KeyboardInterrupt:
        print("\nStopped.")
    finally:
        for listener in listeners.values():
            listener.close()


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--count", type=int, default=15, help="books per user")
    parser.add_argument(
        "--watch",
        action="store_true",
        help="keep running and calculate again whenever something changes",
    )
    firestore_client.add_arguments(parser)
    args = parser.parse_args()

    db = firestore_client.connect(args.key)
    data = read_all(db)
    job = Job(db, args.count, args.write)
    lists, books = job.run(data)
    print_books(books, len(data["reviews"]))
    print_lists(lists, books)
    if args.write:
        print(f"\nSaved {len(lists)} documents.")
    else:
        print("\nNothing was changed. Add --write to save this.")

    if args.watch:
        watch(db, job, data)


if __name__ == "__main__":
    main()

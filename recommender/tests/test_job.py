import pandas as pd

from import_books import plan_import
from matching import match_books, match_key
from run_job import compute, wrong_averages

# Dataset books 1-6. Readers 1-20 love 1, 2, 5, 6; readers 21-40 love 3, 4.
FANS = {1: 5, 2: 5, 3: 1, 4: 1, 5: 5, 6: 4}
OTHERS = {1: 1, 2: 1, 3: 5, 4: 5, 5: 1, 6: 2}
RATINGS = pd.DataFrame(
    [
        (user, book, rating)
        for user in range(1, 41)
        for book, rating in (FANS if user <= 20 else OTHERS).items()
    ],
    columns=["user_id", "book_id", "rating"],
)
BOOKS = {f"b{i}": {"title": f"Book {i}", "datasetBookId": i} for i in range(1, 7)}


def review(uid, book_id, rating):
    return {"userId": uid, "bookId": book_id, "rating": rating}


ANA = [review("ana", "b1", 5), review("ana", "b2", 4), review("ana", "b3", 1)]


def ids(items):
    return [item["bookId"] for item in items]


def test_recommends_bookly_ids():
    result, popular = compute(BOOKS, ANA, [], RATINGS)
    assert ids(result["ana"]) == ["b5", "b6"]
    assert all(1 <= item["score"] <= 5 for item in result["ana"])
    assert len(popular) == 6


def test_skips_rented_and_retired_books():
    rentals = [{"userId": "ana", "bookId": "b5"}, {"userId": "ana", "bookId": "gone"}]
    result, _ = compute(BOOKS, ANA, rentals, RATINGS)
    assert ids(result["ana"]) == ["b6"]

    books = {**BOOKS, "b5": {**BOOKS["b5"], "retired": True}}
    result, popular = compute(books, ANA, [], RATINGS)
    assert ids(result["ana"]) == ["b6"]
    assert "b5" not in ids(popular)


def test_new_user_gets_an_empty_list():
    result, _ = compute(BOOKS, [review("new", "b1", 5)], [], RATINGS)
    assert result == {"new": []}


def test_ignores_broken_reviews():
    bad = [review("x", "missing", 5), review("x", "b1", 9), review("x", "b1", None), {}]
    result, _ = compute(BOOKS, bad, [], RATINGS)
    assert result == {}


def test_bookly_readers_are_neighbours_too():
    # "own" is not in the dataset, so only Bookly reviews can suggest it.
    books = {**BOOKS, "own": {"title": "Local book"}}
    reviews = list(ANA)
    for uid in [f"reader{i}" for i in range(20)]:
        reviews += [review(uid, "b1", 5), review(uid, "b2", 4), review(uid, "b3", 1)]
        reviews.append(review(uid, "own", 5))
    result, _ = compute(books, reviews, [], RATINGS)
    assert "own" in ids(result["ana"])


def test_works_without_linked_books_or_reviews():
    unlinked = {"a": {"title": "A"}}
    assert compute(unlinked, [], [], RATINGS) == ({}, [])


def entry(dataset_id, title, author, original=None):
    return {
        "datasetBookId": dataset_id,
        "title": title,
        "originalTitle": original,
        "author": author,
    }


TITLES = [
    entry(2, "Sorcerer's Stone", "J.K. Rowling", "Philosopher's Stone"),
    entry(7, "The Hobbit", "J.R.R. Tolkien"),
    entry(8, "Emma", "Jane Austen"),
]


def test_matching():
    assert match_key("The Hobbit", "J. R. R. Tolkien") == match_key(
        "The Hobbit (Middle-earth, #0)", "J.R.R. Tolkien"
    )
    books = {
        "old": {"title": "The Hobbit", "author": "J. R. R. Tolkien", "retired": True},
        "x": {"title": "The Hobbit", "author": "J. R. R. Tolkien"},
        "hp": {"title": "Philosopher's Stone", "author": "J. K. Rowling"},
        "other": {"title": "Emma", "author": "Somebody Else"},
        "empty": {},
    }
    assert match_books(books, TITLES) == {"x": 7, "hp": 2}


def test_a_new_book_is_used_on_the_next_run():
    titles = [entry(i, f"Book {i}", "A") for i in range(1, 7)]
    books = {f"b{i}": {"title": f"Book {i}", "author": "A"} for i in range(1, 6)}

    def run():
        for book_id, dataset_id in match_books(books, titles).items():
            books[book_id]["datasetBookId"] = dataset_id
        return ids(compute(books, ANA, [], RATINGS)[0]["ana"])

    assert run() == ["b5"]
    books["new"] = {"title": "Book 6", "author": "A"}
    assert run() == ["b5", "new"]


def test_import_adds_only_missing_books():
    new = [dict(TITLES[0]), dict(TITLES[2])]
    existing = {"hp": {"title": "Philosopher's Stone", "author": "J. K. Rowling"}}
    to_add, present = plan_import(existing, new, TITLES)
    assert [b["title"] for b in to_add] == ["Emma"]
    assert present == {"hp": 2}
    existing["e"] = to_add[0]
    assert plan_import(existing, new, TITLES)[0] == []


def test_finds_wrong_averages_only():
    books = {
        "it": {"ratingAvg": 4.5, "ratingCount": 2},
        "gatsby": {},
        "right": {"ratingAvg": 3.6666667, "ratingCount": 3},
        "no_reviews": {"title": "x"},
        "deleted_reviews": {"ratingAvg": 4, "ratingCount": 1},
    }
    reviews = [review(f"u{r}", "it", r) for r in (4, 5, 2)]
    reviews += [review(f"u{r}", "right", r) for r in (4, 5, 2)]
    reviews += [review("a", "gatsby", 5), review("b", "gatsby", None)]
    wrong = wrong_averages(books, reviews)
    assert set(wrong) == {"it", "gatsby", "deleted_reviews"}
    assert round(wrong["it"]["ratingAvg"], 2) == 3.67
    assert wrong["it"]["ratingCount"] == 3
    assert wrong["gatsby"] == {"ratingAvg": 5, "ratingCount": 1}
    assert wrong["deleted_reviews"] == {"ratingAvg": 0, "ratingCount": 0}

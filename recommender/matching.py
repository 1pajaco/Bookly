"""Finds out which Bookly books are in the dataset, by title and author."""

import unicodedata

from dataset import clean_title


def match_key(title, author):
    """Same key for 'J. R. R. Tolkien' and 'J.R.R. Tolkien'."""

    def simplify(text):
        text = unicodedata.normalize("NFKD", str(text or "")).lower()
        return "".join(c for c in text if c.isalnum())

    return simplify(clean_title(str(title or ""))), simplify(author)


def match_books(books, dataset_titles):
    """Return {Bookly book id: dataset book id} for books without a link.

    books:          {Bookly book id: data}
    dataset_titles: list of {datasetBookId, title, originalTitle, author},
                    most popular first
    """
    taken = {b.get("datasetBookId") for b in books.values()} - {None}
    unlinked = {}
    for book_id, book in books.items():
        if book.get("datasetBookId") is None:
            key = match_key(book.get("title"), book.get("author"))
            # With duplicates, prefer the one readers can see.
            if key not in unlinked or books[unlinked[key]].get("retired"):
                unlinked[key] = book_id

    matches = {}
    # Main titles first, so an original title cannot take another book's match.
    for field in ("title", "originalTitle"):
        for entry in dataset_titles:
            if not entry[field] or entry["datasetBookId"] in taken:
                continue
            key = match_key(entry[field], entry["author"])
            book_id = unlinked.pop(key, None)
            if book_id is not None:
                matches[book_id] = entry["datasetBookId"]
                taken.add(entry["datasetBookId"])
    return matches

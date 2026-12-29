"""Optional: adds popular goodbooks-10k books to Bookly's `books` collection.

    python import_books.py --key KEY.json --books 50           # preview
    python import_books.py --key KEY.json --books 50 --write   # do it

The recommender does NOT need this: run_job.py matches the books Bookly already
has. Use it only to fill the catalogue. A book Bookly already has is not added
again, and running the script twice adds nothing new.
"""

import argparse

import dataset
import firestore_client
from matching import match_books


def plan_import(existing, dataset_books, dataset_titles):
    """Return (books to add, {Bookly book id: datasetBookId} already there)."""
    wanted = {b["datasetBookId"] for b in dataset_books}
    matches = match_books(existing, dataset_titles)
    present = {b.get("datasetBookId") for b in existing.values()}
    present.update(matches.values())
    to_add = [b for b in dataset_books if b["datasetBookId"] not in present]
    return to_add, {k: v for k, v in matches.items() if v in wanted}


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--books", type=int, default=50)
    firestore_client.add_arguments(parser)
    args = parser.parse_args()

    db = firestore_client.connect(args.key)
    book_ids = dataset.most_rated(dataset.load_ratings(), args.books)
    dataset_books = dataset.load_books(book_ids)
    collection = db.collection("books")
    existing = {doc.id: doc.to_dict() for doc in collection.stream()}
    to_add, to_link = plan_import(existing, dataset_books, dataset.load_titles())

    print(f"Books in Bookly now: {len(existing)}")
    print(f"To add: {len(to_add)}")
    for book in to_add[:5]:
        print(f"  {book['title']} by {book['author']} ({book['genre']})")
    if len(to_add) > 5:
        print(f"  ... and {len(to_add) - 5} more")
    print(f"Already in Bookly: {len(to_link)}")
    for doc_id in to_link:
        print(f"  {existing[doc_id].get('title')}")

    if not args.write:
        print("\nNothing was changed. Add --write to save this.")
        return
    writes = [(collection.document(), book) for book in to_add]
    firestore_client.write_all(db, writes)
    print("\nSaved.")


if __name__ == "__main__":
    main()

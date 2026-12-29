# Bookly recommender

User-based KNN. It runs separately from the app, finds readers with similar
taste, and saves up to 15 books per user to `recommendations/{uid}`. The app
only reads that document.

| File                  | What it does                                          |
|-----------------------|-------------------------------------------------------|
| `knn.py`              | The algorithm                                         |
| `run_job.py`          | Calculates and saves the recommendations              |
| `matching.py`         | Finds Bookly's books in the dataset                   |
| `import_books.py`     | Optional: adds popular books to the catalogue         |
| `dataset.py`          | Downloads and reads goodbooks-10k                     |
| `firestore_client.py` | Connects to Firestore                                 |

## Setup

    cd recommender
    python3 -m venv .venv
    source .venv/bin/activate          # Windows: .venv\Scripts\activate
    pip install -r requirements.txt

    python -m pytest                   # tests, no Firebase needed

The dataset (about 90 MB) downloads itself to `data/` the first time.

## Running it on Firestore

1. In the Firebase console, open Project settings > Service accounts and choose
   "Generate new private key". Save the file **outside this repository**. It
   gives full access to the database, so never commit or share it.
2. Add `docs/firestore_rules_to_add.txt` to the Firestore rules.
3. Run the job:

       python run_job.py --key ~/bookly-key.json

It only **shows** the results. Add `--write` to save them. It writes the lists
to `recommendations`. It also compares every book's `ratingAvg` and
`ratingCount` with its reviews and corrects them if they are wrong. Nothing else
is changed.

### Watch mode

    python run_job.py --key ~/bookly-key.json --write --watch

Keeps running and calculates again a few seconds after a rating, book or rental
changes. It works while the computer is on and connected; press Ctrl+C to stop.
Run it on one computer at a time. The app reads a list when Recommendations is
opened, so open the page again to see the new one.

## Which books are used

Only books that are in Bookly's catalogue. Every run looks all of them up in
the 10,000 dataset books by title and author, so a book added since the last
run is included automatically. Run the job again after adding books or ratings.

A book that is not in the dataset (for example, one newer than 2017) can only be
recommended by KNN once at least 20 similar Bookly users have rated it.

## How it works

1. Every user's own average is subtracted from their ratings, so strict and
   generous readers are comparable.
2. Similarity is Pearson correlation over the books both users rated. It is 0
   below 3 shared books, and is lowered when there are few of them.
3. The 50 most similar users are the neighbours: dataset readers and other
   Bookly users.
4. The rating the user would give is predicted for every other book:
   `own average + sum(similarity * (rating - neighbour's average)) / sum(similarity)`.
   At least 20 of the neighbours must have rated the book.
5. The books with the highest predicted rating come first. Left out are books the
   user rated or rented, retired books, and books they would probably dislike
   (predicted below 3 and below their own average).

A user needs at least 3 ratings, and not all the same. Until then the app shows
books from the genres they rent, or popular books.

## Dataset

[goodbooks-10k](https://github.com/zygmuntz/goodbooks-10k) by Zygmunt Zając,
licensed CC BY-SA 4.0. Credit it wherever the project is presented. Its users
stay in the local file and are never written to Firestore.

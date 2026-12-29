"""Downloads and loads the goodbooks-10k dataset (CC BY-SA 4.0).

https://github.com/zygmuntz/goodbooks-10k
"""

import re
import urllib.request
from pathlib import Path

import pandas as pd

DATA_DIR = Path(__file__).parent / "data"
BASE_URL = "https://raw.githubusercontent.com/zygmuntz/goodbooks-10k/master/"
FILES = ["ratings.csv", "books.csv", "book_tags.csv", "tags.csv"]

# Reader tags -> the genres offered in lib/pages/book_admin_page.dart.
GENRE_TAGS = {
    "Science Fiction": ["science-fiction", "sci-fi", "scifi"],
    "Fantasy": ["fantasy", "epic-fantasy", "high-fantasy", "urban-fantasy"],
    "Mystery": ["mystery", "crime"],
    "Romance": ["romance", "chick-lit"],
    "Thriller": ["thriller", "suspense"],
    "Horror": ["horror"],
    "Historical": ["historical-fiction", "historical"],
    "Biography": ["biography", "memoir", "autobiography", "memoirs"],
    "Self-Help": ["self-help"],
    "Poetry": ["poetry"],
    "Drama": ["drama", "plays"],
    "Adventure": ["adventure"],
    "Comedy": ["humor", "comedy"],
    "Fiction": ["fiction"],
    "Non-fiction": ["non-fiction", "nonfiction"],
}
GENERAL_GENRES = ["Fiction", "Non-fiction"]


def download():
    """Fetch the files that are not there yet (about 90 MB in total)."""
    DATA_DIR.mkdir(exist_ok=True)
    for name in FILES:
        target = DATA_DIR / name
        if target.exists():
            continue
        print(f"Downloading {name} ...")
        partial = target.with_suffix(".part")
        urllib.request.urlretrieve(BASE_URL + name, partial)
        partial.replace(target)


def load_ratings():
    download()
    return pd.read_csv(DATA_DIR / "ratings.csv")  # user_id, book_id, rating


def most_rated(ratings, n):
    """IDs of the `n` books with the most ratings, most rated first."""
    return ratings["book_id"].value_counts(sort=True).index[:n].tolist()


def load_books(book_ids):
    """Bookly-style documents for the given dataset books, in that order."""
    download()
    books = pd.read_csv(DATA_DIR / "books.csv", dtype={"isbn": str})
    books = books.set_index("book_id", drop=False).loc[book_ids]
    genres = _genres(books["goodreads_book_id"])

    result = []
    for row in books.itertuples():
        title = clean_title(row.title)
        author = row.authors.split(",")[0].strip()
        year = row.original_publication_year
        genre = genres.get(row.goodreads_book_id)
        result.append(
            {
                "title": title,
                "titleLower": title.lower(),
                "author": author,
                "authorLower": author.lower(),
                "coverUrl": _cover_url(row.image_url, row.isbn),
                "description": None,  # the dataset has none
                "publishedDate": _year(year),
                "pageCount": None,
                "genre": genre,
                "categories": [genre] if genre else None,
                "googleBooksId": None,
                "datasetBookId": int(row.book_id),
            }
        )
    return result


def load_titles():
    """Titles and authors of all 10,000 books, most popular first."""
    download()
    books = pd.read_csv(DATA_DIR / "books.csv").sort_values("book_id")
    return [
        {
            "datasetBookId": int(row.book_id),
            "title": clean_title(row.title),
            # The first edition's title, such as "... Philosopher's Stone" for
            # a book listed under its American title.
            "originalTitle": None
            if pd.isna(row.original_title)
            else row.original_title,
            "author": row.authors.split(",")[0].strip(),
        }
        for row in books.itertuples()
    ]


def clean_title(title):
    """'Twilight (Twilight, #1)' -> 'Twilight'."""
    title = re.sub(r"\s*\([^()]*#[^()]*\)\s*$", "", title)
    return re.sub(r"\s+", " ", title).strip()


def _year(year):
    if pd.isna(year):
        return None
    return str(int(year)) if year > 0 else f"{-int(year)} BC"


def _cover_url(image_url, isbn):
    if "nophoto" not in image_url:
        return image_url
    if pd.isna(isbn):
        return None
    # books.csv dropped the leading zeros of the ISBNs.
    return f"https://covers.openlibrary.org/b/isbn/{isbn.zfill(10)}-M.jpg?default=false"


def _genres(goodreads_ids):
    tags = pd.read_csv(DATA_DIR / "tags.csv")
    lookup = {tag: genre for genre, names in GENRE_TAGS.items() for tag in names}
    tags["genre"] = tags["tag_name"].map(lookup)
    tags = tags.dropna(subset=["genre"])

    book_tags = pd.read_csv(DATA_DIR / "book_tags.csv")
    book_tags = book_tags[book_tags["goodreads_book_id"].isin(set(goodreads_ids))]
    merged = book_tags.merge(tags, on="tag_id")
    counts = merged.pivot_table(
        index="goodreads_book_id", columns="genre", values="count", aggfunc="sum"
    ).reindex(columns=list(GENRE_TAGS)).fillna(0)

    result = {}
    for book_id, row in counts.iterrows():
        specific = row.drop(GENERAL_GENRES)
        general = row[GENERAL_GENRES]
        # Prefer "Fantasy" to plain "Fiction" when enough readers agree on it.
        if specific.max() >= 0.3 * general.max():
            result[book_id] = specific.idxmax()
        else:
            result[book_id] = general.idxmax()
    return result

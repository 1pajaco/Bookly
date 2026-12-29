import threading
import time

import pytest

import run_job
from test_job import ANA, RATINGS


class Doc:
    def __init__(self, doc_id, data):
        self.id, self._data = doc_id, data

    def to_dict(self):
        return dict(self._data)


class Listener:
    def __init__(self, collection, callback):
        self.collection, self.callback = collection, callback
        self.is_active = True
        self.push()

    def push(self):
        docs = [Doc(i, d) for i, d in self.collection.docs.items()]
        self.callback(docs, [], None)

    def close(self):
        self.is_active = False
        if self in self.collection.listeners:
            self.collection.listeners.remove(self)


class Collection:
    def __init__(self):
        self.docs, self.listeners = {}, []

    def select(self, fields):
        return self

    def stream(self):
        return [Doc(i, d) for i, d in self.docs.items()]

    def document(self, doc_id):
        return self, doc_id

    def on_snapshot(self, callback):
        self.listeners.append(Listener(self, callback))
        return self.listeners[-1]

    def put(self, doc_id, data):
        self.docs[doc_id] = {**self.docs.get(doc_id, {}), **data}
        for listener in self.listeners:
            listener.push()


class Database:
    """Just enough of Firestore, in memory."""

    def __init__(self):
        self.collections, self.commits, self.fail_next = {}, [], False

    def collection(self, name):
        return self.collections.setdefault(name, Collection())

    def batch(self):
        return Batch(self)


class Batch:
    def __init__(self, db):
        self.db, self.writes = db, []

    def set(self, reference, data, merge):
        self.writes.append((reference, data))

    def commit(self):
        if self.db.fail_next:
            self.db.fail_next = False
            raise ConnectionError("offline")
        for (collection, doc_id), data in self.writes:
            collection.put(doc_id, data)
        self.db.commits.append([doc_id for (_, doc_id), _ in self.writes])


@pytest.fixture
def db(monkeypatch):
    titles = [
        {"datasetBookId": i, "title": f"Book {i}", "originalTitle": None, "author": "A"}
        for i in range(1, 7)
    ]
    monkeypatch.setattr(run_job.dataset, "load_ratings", lambda: RATINGS)
    monkeypatch.setattr(run_job.dataset, "load_titles", lambda: titles)
    monkeypatch.setattr(run_job, "CHECK_SECONDS", 0.02)
    monkeypatch.setattr(run_job, "SETTLE_SECONDS", 0.05)
    monkeypatch.setattr(run_job, "RECONNECT_SECONDS", 0.02)
    db = Database()
    for i in range(1, 6):
        db.collection("books").put(f"b{i}", {"title": f"Book {i}", "author": "A"})
    return db


def run_while(db, steps, monkeypatch):
    """Run watch() here and `steps` in another thread, then press Ctrl+C."""
    data = run_job.read_all(db)
    job = run_job.Job(db, 15, write=True)
    job.run(data)
    done, errors = threading.Event(), []

    def other_thread():
        try:
            steps()
        except BaseException as error:
            errors.append(error)
        done.set()


    class Changed(threading.Event):
        def wait(self, timeout=None):
            if done.is_set():
                raise KeyboardInterrupt
            return super().wait(timeout)

    thread = threading.Thread(target=other_thread)
    monkeypatch.setattr(run_job.threading, "Event", Changed)
    thread.start()
    run_job.watch(db, job, data)
    thread.join()
    if errors:
        raise errors[0]


def wait_for(condition):
    end = time.time() + 5
    while time.time() < end:
        if condition():
            return
        time.sleep(0.01)
    raise AssertionError("did not happen in time")


def books_of(db, uid):
    doc = db.collection("recommendations").docs.get(uid, {})
    return [item["bookId"] for item in doc.get("books", [])]


def add_reviews(db):
    for r in ANA:
        db.collection("reviews").put(f"ana_{r['bookId']}", r)


def test_new_ratings_and_books_update_the_list(db, monkeypatch):
    def steps():
        wait_for(lambda: db.collection("reviews").listeners)
        add_reviews(db)
        wait_for(lambda: books_of(db, "ana") == ["b5"])
        db.collection("books").put("new", {"title": "Book 6", "author": "A"})
        wait_for(lambda: books_of(db, "ana") == ["b5", "new"])

    run_while(db, steps, monkeypatch)
    assert not db.collection("reviews").listeners  # cleaned up


def test_unimportant_changes_are_ignored(db, monkeypatch):
    def steps():
        wait_for(lambda: db.collection("rentals").listeners)
        commits = len(db.commits)
        db.collection("books").put("b1", {"ratingAvg": 4.5, "description": "x"})
        time.sleep(0.3)
        assert len(db.commits) == commits

    run_while(db, steps, monkeypatch)


def test_survives_failed_save_and_lost_connection(db, monkeypatch):
    def steps():
        wait_for(lambda: db.collection("rentals").listeners)
        old = db.collection("reviews").listeners[0]
        old.is_active = False
        wait_for(lambda: db.collection("reviews").listeners not in ([], [old]))
        db.fail_next = True
        add_reviews(db)
        wait_for(lambda: books_of(db, "ana") == ["b5"])

    run_while(db, steps, monkeypatch)


def test_corrects_averages_without_running_in_circles(db, monkeypatch, capsys):
    def steps():
        wait_for(lambda: db.collection("rentals").listeners)
        add_reviews(db)  # like an app that forgets to update the book
        wait_for(lambda: db.collection("books").docs["b1"].get("ratingCount") == 1)
        time.sleep(0.4)

    run_while(db, steps, monkeypatch)
    books = db.collection("books").docs
    assert books["b1"] == {
        "title": "Book 1",
        "author": "A",
        "ratingAvg": 5,
        "ratingCount": 1,
    }
    assert "ratingAvg" not in books["b4"]
    assert capsys.readouterr().out.count("Something changed") == 1


def test_preview_changes_nothing(db):
    add_reviews(db)
    before = {k: dict(v) for k, v in db.collection("books").docs.items()}
    run_job.Job(db, 15, write=False).run(run_job.read_all(db))
    assert db.collection("books").docs == before
    assert db.commits == []

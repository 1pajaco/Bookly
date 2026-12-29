"""User-based KNN for book ratings.

Rows are users, columns are books, values are ratings from 1 to 5. A missing
entry means "not rated".
"""

from dataclasses import dataclass

import numpy as np
from scipy import sparse


@dataclass
class Result:
    """Scores for one user; every array has one entry per book."""

    predicted: np.ndarray  # predicted rating, NaN if too few neighbours rated it
    ranking: np.ndarray  # the same before limiting it to 1-5, -inf if not to be shown


class UserKNN:
    def __init__(self, ratings, k=50, min_common=3, shrink=50, min_raters=20):
        """
        ratings:    users x books sparse matrix with every possible neighbour
        k:          how many of the most similar users to use
        min_common: ignore users who share fewer rated books than this
        shrink:     lowers similarities that rest on only a few shared books
        min_raters: a book needs this many neighbours' ratings to be suggested;
                    with few, one or two lucky fans could put it on top
        """
        self.k = k
        self.min_common = min_common
        self.shrink = shrink
        self.min_raters = min_raters

        ratings = sparse.csr_matrix(ratings, dtype=np.float32)
        self.rated = ratings.copy()
        self.rated.data = np.ones_like(ratings.data)
        self.centred = _subtract_user_means(ratings)
        self.centred_sq = self.centred.copy()
        self.centred_sq.data = self.centred.data**2

    def similarities(self, targets):
        """Similarity of every known user (rows) to every target (columns).

        Pearson-style: each person's own average is subtracted first, so strict
        and generous raters are comparable. Only shared books count.
        """
        targets = sparse.csr_matrix(targets, dtype=np.float32)
        t_centred = _subtract_user_means(targets)
        t_sq = t_centred.copy()
        t_sq.data = t_centred.data**2
        t_rated = targets.copy()
        t_rated.data = np.ones_like(targets.data)

        dot = (self.centred @ t_centred.T).toarray()
        common = (self.rated @ t_rated.T).toarray()
        norm = np.sqrt((self.centred_sq @ t_rated.T).toarray()) * np.sqrt(
            (self.rated @ t_sq.T).toarray()
        )
        with np.errstate(divide="ignore", invalid="ignore"):
            sim = dot / norm * common / (common + self.shrink)
        sim[(common < self.min_common) | (norm < 1e-6)] = 0
        return sim

    def score(self, targets, own_rows=None):
        """Return one Result per row of `targets`.

        own_rows[i] is the row of target i inside the training matrix, so that
        nobody is their own neighbour. Use None if the targets are not in it.
        """
        targets = sparse.csr_matrix(targets, dtype=np.float32)
        sim = self.similarities(targets)

        # Skip people who rated nothing the target has not rated too. In a small
        # library they would fill up the k places and suggest no books.
        t_rated = targets.copy()
        t_rated.data = np.ones_like(targets.data)
        common = (self.rated @ t_rated.T).toarray()
        sim[common >= np.diff(self.rated.indptr)[:, None]] = 0

        if own_rows is not None:
            sim[own_rows, np.arange(targets.shape[0])] = 0
        return [
            self._score_one(sim[:, i], targets[i]) for i in range(targets.shape[0])
        ]

    def _score_one(self, sim, target):
        n_books = target.shape[1]
        predicted = np.full(n_books, np.nan)
        ranking = np.full(n_books, -np.inf)

        k = min(self.k, len(sim))
        neighbours = np.argpartition(-sim, k - 1)[:k]
        neighbours = neighbours[sim[neighbours] > 0]
        if len(neighbours) == 0:
            return Result(predicted, ranking)

        weights = sim[neighbours]
        raters = np.asarray(self.rated[neighbours].sum(axis=0)).ravel()
        weighted = self.centred[neighbours].T @ weights
        total = self.rated[neighbours].T @ weights

        # pred(a, p) = mean(a) + sum(sim * (rating - mean(b))) / sum(sim)
        own_mean = target.data.mean()
        ok = raters >= self.min_raters
        predicted[ok] = own_mean + weighted[ok] / total[ok]

        # Leave out books the user would probably dislike: below the middle of
        # the scale and also below their own average.
        with np.errstate(invalid="ignore"):
            show = ok & ((predicted >= 3) | (predicted > own_mean))
        ranking[show] = predicted[show]
        ranking[target.indices] = -np.inf  # already rated
        np.clip(predicted, 1, 5, out=predicted)
        return Result(predicted, ranking)


def _subtract_user_means(matrix):
    counts = np.diff(matrix.indptr)
    sums = np.asarray(matrix.sum(axis=1)).ravel()
    means = np.divide(sums, counts, out=np.zeros_like(sums), where=counts > 0)
    out = matrix.copy()
    out.data = matrix.data - np.repeat(means, counts).astype(np.float32)
    return out


def top_books(result, n):
    """Column numbers of the best `n` books, best first."""
    order = np.argsort(-result.ranking, kind="stable")[:n]
    return [int(i) for i in order if np.isfinite(result.ranking[i])]

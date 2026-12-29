import math

import numpy as np
import pytest
from scipy import sparse

from knn import UserKNN, top_books


def matrix(rows):
    return sparse.csr_matrix(np.array(rows, dtype=float))


def test_similarity_matches_hand_calculation():
    # Averages: 3 and 3. Differences: (2, 0, -2) and (1, 0, -1).
    model = UserKNN(matrix([[4, 3, 2]]), shrink=10)
    sim = model.similarities(matrix([[5, 3, 1]]))[0, 0]
    pearson = (2 * 1 + 2 * 1) / (math.sqrt(8) * math.sqrt(2))
    assert sim == pytest.approx(pearson * 3 / 13)


def test_opposite_taste_is_negative_and_too_few_books_is_zero():
    model = UserKNN(matrix([[1, 3, 5, 0], [0, 4, 2, 5]]))
    sim = model.similarities(matrix([[5, 3, 1, 0]]))[:, 0]
    assert sim[0] < 0
    assert sim[1] == 0  # only two shared books


def test_recommends_what_similar_readers_liked():
    readers = [[5, 5, 1, 1, 5, 1]] * 3 + [[1, 1, 5, 5, 1, 5]] * 3
    model = UserKNN(matrix(readers), k=3, min_raters=2)
    [result] = model.score(matrix([[5, 4, 1, 0, 0, 0]]))
    assert top_books(result, 5) == [4]  # not rated books, not disliked ones
    assert result.predicted[4] > 3 > result.predicted[3]


def test_user_is_not_their_own_neighbour():
    ratings = matrix([[5, 4, 1, 5], [1, 2, 5, 1]])
    [result] = UserKNN(ratings, min_raters=1).score(ratings[[0]], own_rows=[0])
    assert np.isnan(result.predicted).all()


def test_same_rating_for_everything_gives_nothing():
    model = UserKNN(matrix([[5, 4, 1, 5]] * 5), min_raters=2)
    [result] = model.score(matrix([[5, 5, 5, 0]]))
    assert top_books(result, 5) == []


def test_neighbours_without_new_books_do_not_take_the_places():
    same_books_only = [[5, 4, 1, 0]] * 10
    with_new_book = [[5, 4, 1, 5]] * 3
    model = UserKNN(matrix(same_books_only + with_new_book), k=5, min_raters=2)
    [result] = model.score(matrix([[5, 4, 1, 0]]))
    assert top_books(result, 5) == [3]


def test_prediction_matches_hand_calculation():
    # Both neighbours share books 0-2 with the user, whose average is 3.
    # Averages: 3.25 and 2.75, so book 3 is 1.75 above and 0.25 above.
    model = UserKNN(matrix([[4, 3, 1, 5], [4, 3, 1, 3]]), shrink=10, min_raters=2)
    user = matrix([[5, 3, 1, 0]])
    a, b = model.similarities(user)[:, 0]
    [result] = model.score(user)
    expected = 3 + (a * 1.75 + b * 0.25) / (a + b)
    assert result.predicted[3] == pytest.approx(expected)


def test_highest_prediction_comes_first():
    readers = [[5, 4, 1, 3, 5, 4]] * 5
    model = UserKNN(matrix(readers), min_raters=5)
    [result] = model.score(matrix([[5, 4, 1, 0, 0, 0]]))
    assert top_books(result, 5) == [4, 5]  # book 3 is below 3 and the average
    assert result.predicted[4] > result.predicted[5] > result.predicted[3]


def test_a_book_needs_enough_neighbours():
    # Everyone rated book 3, only two people rated book 4 and loved it.
    readers = [[5, 4, 1, 4, 0]] * 8 + [[5, 4, 1, 4, 5]] * 2
    model = UserKNN(matrix(readers), min_raters=3)
    [result] = model.score(matrix([[5, 4, 1, 0, 0]]))
    assert top_books(result, 5) == [3]

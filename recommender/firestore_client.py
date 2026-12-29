"""Connects to Firestore with a service account key."""

import os
import sys

import firebase_admin
from firebase_admin import credentials, firestore

BATCH_SIZE = 400  # Firestore allows 500 writes per batch


def add_arguments(parser):
    parser.add_argument(
        "--key",
        default=os.environ.get("GOOGLE_APPLICATION_CREDENTIALS"),
        help="path to the service account key "
        "(default: the GOOGLE_APPLICATION_CREDENTIALS variable)",
    )
    parser.add_argument(
        "--write",
        action="store_true",
        help="save to Firestore; without this the script only shows what it would do",
    )


def connect(key):
    if not key:
        sys.exit("No service account key. Pass --key PATH (see README.md).")
    credential = credentials.Certificate(key)
    firebase_admin.initialize_app(credential)
    print(f"Firebase project: {credential.project_id}")
    return firestore.client()


def write_all(db, writes):
    """Apply (reference, data) pairs in batches, merging into existing docs."""
    for start in range(0, len(writes), BATCH_SIZE):
        batch = db.batch()
        for reference, data in writes[start : start + BATCH_SIZE]:
            batch.set(reference, data, merge=True)
        batch.commit()

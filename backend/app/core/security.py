"""Cryptographic token hashing and constant-time comparison helpers."""

import hashlib
import hmac


def hash_credential(raw_token: str) -> str:
    """Return a SHA-256 hex digest for a participant secret credential."""
    return hashlib.sha256(raw_token.encode("utf-8")).hexdigest()


def verify_credential_hash(raw_token: str, expected_hash: str) -> bool:
    """Verify a raw credential against a stored SHA-256 hex digest in constant time."""
    candidate_hash = hash_credential(raw_token)
    return hmac.compare_digest(candidate_hash, expected_hash)

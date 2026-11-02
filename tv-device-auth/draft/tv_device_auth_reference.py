"""Synthetic, in-memory reference model for TV device authentication.

NOT production code: no Supabase access, no persistence, no HTTP server, no logging.
Used only to test protocol invariants without real data or credentials.
"""
from __future__ import annotations
import base64, hashlib, hmac, json, secrets, time
from dataclasses import dataclass
from typing import Optional


def b64u(raw: bytes) -> str:
    return base64.urlsafe_b64encode(raw).rstrip(b"=").decode("ascii")


def digest(secret: str) -> str:
    return hashlib.sha256(secret.encode("ascii")).hexdigest()


@dataclass
class Device:
    terminal_id: str
    secret_hash: str
    store_id: str
    active: bool = True


@dataclass
class Store:
    store_id: str
    approved: bool = True
    published: bool = True
    licensed: bool = True


class AuthError(Exception):
    pass


class SyntheticTVAuth:
    """Reference: callers inject a synthetic signing key and clock."""
    def __init__(self, signing_key: bytes, now=lambda: int(time.time())):
        if len(signing_key) < 32:
            raise ValueError("signing key must be at least 256 bits")
        self._key, self._now = signing_key, now
        self.devices: dict[str, Device] = {}
        self.stores: dict[str, Store] = {}
        self.pending: dict[str, dict] = {}
        self.requests_by_ip: dict[str, list[int]] = {}

    def new_pairing_request(self, ip_key: str, raw_secret: str, *, name: str) -> dict:
        # Production must generate secret client-side, transmit via HTTPS body,
        # enforce durable IP/device limits, and return it only to the device.
        if len(raw_secret) != 64 or any(c not in "0123456789abcdef" for c in raw_secret):
            raise AuthError("invalid device secret")
        now = self._now()
        recent = [t for t in self.requests_by_ip.get(ip_key, []) if t > now - 3600]
        if len(recent) >= 5:
            raise AuthError("rate limited")
        recent.append(now); self.requests_by_ip[ip_key] = recent
        terminal_id = "term_" + secrets.token_hex(12)
        token = b64u(secrets.token_bytes(32))
        self.pending[terminal_id] = {"token_hash": digest(token), "secret_hash": digest(raw_secret),
                                     "expires": now + 300, "name": name[:80]}
        # The pairing token is returned only for the authorized admin flow;
        # device secret is never echoed. Do not delete any other pending rows.
        return {"terminal_id": terminal_id, "pairing_token": token, "expires_at": now + 300}

    def approve_pairing(self, terminal_id: str, token: str, store_id: str) -> None:
        p = self.pending.get(terminal_id)
        if not p or p["expires"] <= self._now() or not hmac.compare_digest(p["token_hash"], digest(token)):
            raise AuthError("invalid or expired pairing")
        s = self.stores.get(store_id)
        if not s or not (s.approved and s.published and s.licensed):
            raise AuthError("store not eligible")
        self.devices[terminal_id] = Device(terminal_id, p["secret_hash"], store_id)
        del self.pending[terminal_id]  # one-use atomic consume in real DB

    def issue_session(self, terminal_id: str, raw_secret: str) -> str:
        d = self.devices.get(terminal_id)
        if not d or not d.active or not hmac.compare_digest(d.secret_hash, digest(raw_secret)):
            raise AuthError("unauthorized")
        s = self.stores.get(d.store_id)
        if not s or not (s.approved and s.published and s.licensed):
            raise AuthError("unauthorized")
        now = self._now()
        payload = {"sub": terminal_id, "aud": "tv-content", "iat": now, "exp": now + 300}
        body = b64u(json.dumps(payload, separators=(",", ":"), sort_keys=True).encode())
        sig = b64u(hmac.new(self._key, body.encode("ascii"), hashlib.sha256).digest())
        return body + "." + sig

    def read_content(self, session: str, *, requested_terminal: Optional[str] = None) -> dict:
        try:
            body, supplied_sig = session.split(".")
            expected = b64u(hmac.new(self._key, body.encode("ascii"), hashlib.sha256).digest())
            if not hmac.compare_digest(expected, supplied_sig): raise AuthError("unauthorized")
            claims = json.loads(base64.urlsafe_b64decode(body + "=" * (-len(body) % 4)))
        except (ValueError, json.JSONDecodeError):
            raise AuthError("unauthorized")
        terminal_id = claims.get("sub")
        if claims.get("aud") != "tv-content" or claims.get("exp", 0) <= self._now():
            raise AuthError("unauthorized")
        if requested_terminal is not None and requested_terminal != terminal_id:
            raise AuthError("unauthorized")
        d = self.devices.get(terminal_id)
        s = self.stores.get(d.store_id) if d else None
        if not d or not d.active or not s or not (s.approved and s.published and s.licensed):
            raise AuthError("unauthorized")
        # deliberately minimal allowlist, never arbitrary slug/store identifiers
        return {"display_name": "Synthetic Demo Store", "playlist": []}

    def revoke(self, terminal_id: str) -> None:
        self.devices[terminal_id].active = False

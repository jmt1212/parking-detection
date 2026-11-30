"""Akun lokal dan sesi PetraPark."""
import getpass
import hashlib
import hmac
import re
import secrets
import sqlite3
import time
from contextlib import closing
from pathlib import Path

from fastapi import APIRouter, Depends, HTTPException
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from pydantic import BaseModel

ACCOUNT_DB = Path(__file__).resolve().parent / "data" / "accounts.sqlite3"
router = APIRouter(prefix="/api/auth")
bearer = HTTPBearer(auto_error=False)
ITERATIONS = 600_000
SESSION_SECONDS = 12 * 3600


def initialize():
    ACCOUNT_DB.parent.mkdir(parents=True, exist_ok=True)
    with closing(sqlite3.connect(ACCOUNT_DB)) as db:
        db.executescript("""
            CREATE TABLE IF NOT EXISTS accounts (
                id INTEGER PRIMARY KEY, username TEXT UNIQUE NOT NULL,
                salt BLOB NOT NULL, password_hash BLOB NOT NULL,
                role TEXT NOT NULL CHECK(role IN ('user','admin'))
            );
            CREATE TABLE IF NOT EXISTS sessions (
                digest BLOB PRIMARY KEY, account_id INTEGER NOT NULL REFERENCES accounts(id),
                expires INTEGER NOT NULL
            );
        """)


class Credentials(BaseModel):
    username: str
    password: str


def hash_password(password, salt):
    return hashlib.pbkdf2_hmac("sha256", password.encode(), salt, ITERATIONS)


def create_account(db, credentials, role):
    username = credentials.username.strip().lower()
    if not re.fullmatch(r"[a-z0-9._-]{3,40}", username):
        raise HTTPException(400, "Gunakan 3–40 huruf, angka, titik, garis bawah, atau tanda hubung untuk nama pengguna.")
    if not 8 <= len(credentials.password) <= 128:
        raise HTTPException(400, "Kata sandi harus terdiri dari 8–128 karakter.")
    salt = secrets.token_bytes(16)
    try:
        account = db.execute(
            "INSERT INTO accounts(username, salt, password_hash, role) VALUES (?, ?, ?, ?)",
            (username, salt, hash_password(credentials.password, salt), role),
        )
    except sqlite3.IntegrityError:
        raise HTTPException(409, "Nama pengguna sudah dipakai.")
    return account.lastrowid


def token_digest(token):
    return hashlib.sha256(token.encode()).digest()


def issue_session(db, account_id, role):
    token = secrets.token_urlsafe(32)
    now = int(time.time())
    db.execute("DELETE FROM sessions WHERE expires <= ?", (now,))
    db.execute("INSERT INTO sessions VALUES (?, ?, ?)", (token_digest(token), account_id, now + SESSION_SECONDS))
    return {"token": token, "role": role}


@router.post("/login")
def login(body: Credentials):
    with closing(sqlite3.connect(ACCOUNT_DB)) as db, db:
        row = db.execute(
            "SELECT id, salt, password_hash, role FROM accounts WHERE username = ?",
            (body.username.strip().lower(),),
        ).fetchone()
        salt = row[1] if row else bytes(16)
        if len(body.password) > 128 or not hmac.compare_digest(hash_password(body.password, salt), row[2] if row else b""):
            raise HTTPException(401, "Nama pengguna atau kata sandi salah.")
        if row[3] != "admin":
            raise HTTPException(403, "Hanya admin yang dapat masuk.")
        return issue_session(db, row[0], row[3])


def optional_role(credentials: HTTPAuthorizationCredentials = Depends(bearer)):
    if credentials:
        with closing(sqlite3.connect(ACCOUNT_DB)) as db:
            row = db.execute(
                "SELECT role FROM sessions JOIN accounts ON accounts.id = sessions.account_id "
                "WHERE digest = ? AND expires > ?", (token_digest(credentials.credentials), int(time.time())),
            ).fetchone()
        if row:
            return row[0]
        raise HTTPException(401, "Silakan masuk kembali.")
    return None


def current_role(role: str = Depends(optional_role)):
    if role is None:
        raise HTTPException(401, "Silakan masuk kembali.")
    return role


def require_admin(role: str = Depends(current_role)):
    if role != "admin":
        raise HTTPException(403, "Hanya admin yang dapat mengelola parkir.")


@router.get("/me")
def me(role: str = Depends(current_role)):
    return {"role": role}


@router.post("/logout", status_code=204)
def logout(credentials: HTTPAuthorizationCredentials = Depends(bearer)):
    if credentials:
        with closing(sqlite3.connect(ACCOUNT_DB)) as db, db:
            db.execute("DELETE FROM sessions WHERE digest = ?", (token_digest(credentials.credentials),))


if __name__ == "__main__":
    initialize()
    username = input("Nama pengguna admin: ")
    password = getpass.getpass("Kata sandi admin (8–128 karakter): ")
    if password != getpass.getpass("Ulangi kata sandi: "):
        raise SystemExit("Kata sandi tidak cocok.")
    try:
        with closing(sqlite3.connect(ACCOUNT_DB)) as db, db:
            create_account(db, Credentials(username=username, password=password), "admin")
    except HTTPException as exc:
        raise SystemExit(exc.detail)
    print("Akun admin berhasil dibuat.")

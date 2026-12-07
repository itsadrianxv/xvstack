"""Read ReviewMate (agentic-review) comments from VS Code workspace storage.

Usage: py read_comments.py [project-root]

Prints every review recorded for the given project root (default: the current
working directory). Open threads are printed in full; resolved threads are
summarized on one line. The database is only read, never written.
"""

import json
import os
import shutil
import sqlite3
import sys
import tempfile
from pathlib import Path

KEY = "StefanPantic.agentic-review"
STORAGE = Path(os.environ.get("APPDATA", "")) / "Code" / "User" / "workspaceStorage"


def norm(path):
    return Path(path).resolve().as_posix().rstrip("/").lower()


def read_review_json(db):
    tmp = Path(tempfile.mkdtemp(prefix="reviewmate-"))
    try:
        for suffix in ("-wal", "-shm"):
            side = Path(str(db) + suffix)
            if side.exists():
                shutil.copy2(side, tmp / ("state.vscdb" + suffix))
        shutil.copy2(db, tmp / "state.vscdb")
        con = sqlite3.connect(tmp / "state.vscdb")
        try:
            row = con.execute(
                "SELECT value FROM ItemTable WHERE key = ?", (KEY,)
            ).fetchone()
        finally:
            con.close()
        if not row:
            return None
        return json.loads(row[0])
    except (sqlite3.Error, json.JSONDecodeError, OSError):
        return None
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def collect():
    reviews = {}
    if not STORAGE.is_dir():
        return reviews
    for ws in sorted(STORAGE.glob("*/state.vscdb")):
        data = read_review_json(ws)
        if not data:
            continue
        for root, revs in (data.get("agenticReview.reviews") or {}).items():
            for rev in revs or []:
                ident = (root, rev.get("id"))
                prev = reviews.get(ident)
                if prev is None or (rev.get("updatedAt") or "") > (
                    prev.get("updatedAt") or ""
                ):
                    reviews[ident] = rev
    return reviews


def print_thread(thread, root, full):
    anchor = thread.get("anchor") or {}
    rel = anchor.get("filePath") or "?"
    abs_path = root.rstrip("/") + "/" + rel
    kind = anchor.get("kind") or "?"
    source = anchor.get("source")
    tag = "RESOLVED" if thread.get("resolved") else "OPEN"
    src = ", source " + source if source else ""
    print()
    print("[" + tag + "] " + rel + " (" + kind + src + ")")
    print("    file: " + abs_path)
    comments = thread.get("comments") or []
    if full:
        for c in comments:
            when = (c.get("createdAt") or "")[:16].replace("T", " ")
            print("    " + (c.get("author") or "?") + " " + when + ": " + (c.get("body") or ""))
    elif comments:
        c = comments[0]
        body = (c.get("body") or "").replace("\n", " ")
        if len(body) > 100:
            body = body[:97] + "..."
        print("    " + (c.get("author") or "?") + ": " + body)


def print_reviews(root, revs):
    revs = sorted(
        revs,
        key=lambda r: r.get("updatedAt") or r.get("createdAt") or "",
        reverse=True,
    )
    print("Project: " + root)
    for rev in revs:
        threads = rev.get("threads") or []
        open_threads = [t for t in threads if not t.get("resolved")]
        done_threads = [t for t in threads if t.get("resolved")]
        head = (rev.get("headSha") or "")[:12]
        title = rev.get("name") or "review"
        print()
        print(
            "== "
            + title
            + " (branch "
            + str(rev.get("branch"))
            + ", head "
            + head
            + ", updated "
            + (rev.get("updatedAt") or "")[:10]
            + ")"
        )
        print(
            "    "
            + str(len(open_threads))
            + " open thread(s), "
            + str(len(done_threads))
            + " resolved"
        )
        for t in open_threads:
            print_thread(t, root, full=True)
        for t in done_threads:
            print_thread(t, root, full=False)


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    target = norm(sys.argv[1]) if len(sys.argv) > 1 else norm(os.getcwd())
    reviews = collect()
    matched_roots = sorted({root for (root, _) in reviews if norm(root) == target})
    revs = [r for (root, _), r in reviews.items() if norm(root) == target]
    if not revs:
        print("No ReviewMate reviews found for: " + target)
        known = sorted({root for (root, _) in reviews})
        if known:
            print("Projects that do have reviews:")
            for k in known:
                print("  " + k)
        else:
            print("No ReviewMate reviews found in VS Code storage at all.")
        return 0
    for root in matched_roots:
        print_reviews(root, [r for (rt, _), r in reviews.items() if rt == root])
    return 0


if __name__ == "__main__":
    sys.exit(main())

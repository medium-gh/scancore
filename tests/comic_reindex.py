"""Exercise series re-indexing in the real app on an isolated profile."""
import base64
import json
import os
from pathlib import Path
import sqlite3
import subprocess
import sys
import tempfile
import uuid
import zipfile
from contextlib import closing

sys.dont_write_bytecode = True
from backup_roundtrip import run
from schema_upgrade import STEPS, upgrade

PNG = base64.b64decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII=")


def check(app, work):
    profile = str(uuid.uuid4())
    original = work / "comic.db"
    with closing(sqlite3.connect(original)) as db, db:
        upgrade(db, len(STEPS))
        db.execute("INSERT INTO series(id, media, source, source_url, title) VALUES ('new','comic','new-source','/book','Green')")
        db.execute("INSERT INTO library(series_id, category, added_at) VALUES ('new','reading',10)")
        for index, number in enumerate(["1", "2.5", "3", "3", "", "6", "7"]):
            title = "Bonus" if not number else "Ch. " + number
            db.execute("INSERT INTO units(series_id,unit_key,idx,number,title,url) VALUES ('new',?,?,?,?,?)",
                       (str(index), index, number, title, "/new/" + str(index)))
    folder = work / "SCANCORE" / "Green"
    raw = folder / "Chapter 002.50"
    raw.mkdir(parents=True)
    for name in ("10.png", "2.png"):
        (raw / name).write_bytes(PNG)
    for name in ("Chapter 001", "Chapter 003", "Bonus", "Other", "Chapter 006", "6"):
        with zipfile.ZipFile(folder / (name + ".cbz"), "w") as archive:
            archive.writestr("1.png", PNG)
    (folder / "Chapter 007.cbz").write_bytes(b"broken")
    files = {p: p.read_bytes() for p in folder.rglob("*") if p.is_file()}
    run(app, profile, "import", original)
    probe = Path(__file__).with_name("app") / "ComicReindex.qml"
    for phase in ("link", "read"):
        start = {"probe": probe.resolve().as_uri(), "phase": phase, "root": work.as_posix()}
        log = work / (phase + ".log")
        env = {**os.environ, "SCANCORE_TEST_PROFILE": profile, "SCANCORE_START": json.dumps(start),
               "SCANCORE_LOG_FILE": str(log), "QT_QPA_PLATFORM": "offscreen", "QT_QUICK_BACKEND": "software"}
        proc = subprocess.run([app], env=env, timeout=80)
        if proc.returncode:
            raise RuntimeError(log.read_text(encoding="utf-8", errors="replace")[-2200:])
    assert files == {p: p.read_bytes() for p in folder.rglob("*") if p.is_file()}
    print("Re-index, relaunch, offline reading and unlink passed")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        check(Path(sys.argv[1]).resolve(), Path(tmp))

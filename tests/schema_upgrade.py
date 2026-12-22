"""Run the app's SQLite migration SQL against populated historical schemas."""

from pathlib import Path
import re
import sqlite3
import tempfile
import time


SOURCE = Path(__file__).resolve().parents[1] / "src/core/Database.cpp"
SCHEMA = SOURCE.read_text(encoding="utf-8").split("kMigrations[] = {", 1)[1].split("};", 1)[0]
STEPS = re.findall(r'R"\((.*?)\)"', SCHEMA, re.S)


def upgrade(db, target, interrupt=False):
    current = db.execute("PRAGMA user_version").fetchone()[0]
    for i in range(current, target):
        with db:
            db.execute("BEGIN")
            for statement in STEPS[i].split(";"):
                if statement.strip():
                    db.execute(statement)
                    if interrupt and i == target - 1:
                        raise InterruptedError
            db.execute(f"PRAGMA user_version = {i + 1}")


def populate(db, count):
    with db:
        db.executemany(
            "INSERT OR IGNORE INTO series(id, media, source, source_url, title) VALUES (?,?,?,?,?)",
            ((str(i), "comic", f"source-{i % 10}", f"/{i}", f"Title {i}") for i in range(count)),
        )
        db.execute("INSERT OR IGNORE INTO library(series_id, category, added_at) SELECT id, 'reading', 10 FROM series")
        db.execute("INSERT OR IGNORE INTO progress(series_id, unit_key, percent, updated_at) SELECT id, '1', 0.5, 20 FROM series")
        db.execute("INSERT OR IGNORE INTO downloads(series_id, unit_key, status, created_at) SELECT id, '1', 'queued', 30 FROM series")


def check(path, version, count):
    db = sqlite3.connect(path)
    upgrade(db, version)
    populate(db, count)
    if version >= 10:
        with db:
            db.execute("INSERT INTO music_plays(day, song, title, seconds) VALUES ('2026-01-01', 's', 'Song', 40)")
    try:
        upgrade(db, 14, interrupt=True)
    except InterruptedError:
        pass
    db.close()
    db = sqlite3.connect(path)
    assert db.execute("PRAGMA user_version").fetchone() == (13,)
    assert "priority" not in {row[1] for row in db.execute("PRAGMA table_info(downloads)")}
    start = time.monotonic()
    upgrade(db, len(STEPS))
    elapsed = time.monotonic() - start
    upgrade(db, len(STEPS))
    populate(db, count)
    for table in ("series", "library", "progress", "downloads"):
        assert db.execute(f"SELECT count(*) FROM {table}").fetchone() == (count,)
    assert db.execute("""
        SELECT count(*) FROM series s JOIN library l ON l.series_id=s.id
        JOIN progress p ON p.series_id=s.id JOIN downloads d ON d.series_id=s.id
        WHERE s.source='source-' || (CAST(s.id AS INTEGER) % 10)
          AND l.category='reading' AND p.percent=0.5 AND d.status='queued' AND d.priority=0
    """).fetchone() == (count,)
    if version >= 10:
        assert db.execute("SELECT day, device, song, title, seconds, plays FROM music_plays").fetchall() == [("2026-01-01", "", "s", "Song", 40, 0)]
    assert db.execute("SELECT count(*) FROM progress WHERE finished_at IS NULL").fetchone() == (count,)
    assert db.execute("PRAGMA quick_check").fetchone() == ("ok",)
    print(f"schema {version}, {count:,} entries, interrupted upgrade recovered in {elapsed:.3f}s")
    db.close()


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as folder:
        for schema, size in ((1, 1000), (8, 10000), (13, 50000)):
            check(Path(folder) / f"{schema}.db", schema, size)

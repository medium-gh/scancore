"""Exercise the real export, import and restart flow on a throwaway profile."""

import argparse
from contextlib import closing
import json
import os
from pathlib import Path
import sqlite3
import subprocess
import tempfile
import time
import uuid
import sys

sys.dont_write_bytecode = True
from schema_upgrade import populate, upgrade


def run(app, profile, mode, path, expect_failure=False, entries=0):
    probe = Path(__file__).with_name("app") / "BackupRoundTrip.qml"
    start = {"probe": probe.resolve().as_uri(), "backupMode": mode,
             "backupUrl": path.as_uri(), "expectFailure": expect_failure, "expectedEntries": entries}
    env = {**os.environ, "SCANCORE_TEST_PROFILE": profile, "SCANCORE_START": json.dumps(start),
           "QT_QPA_PLATFORM": "offscreen", "QT_QUICK_BACKEND": "software"}
    log = path.parent / "probe.log"
    env["SCANCORE_LOG_FILE"] = str(log)
    process = subprocess.run([app], env=env, timeout=120)
    if process.returncode:
        text = log.read_text(encoding="utf-8", errors="replace")[-2000:]
        for report in crash_reports(profile):
            text += "\n" + report.read_text(encoding="utf-8", errors="replace")
        raise RuntimeError(f"{mode} ended with {process.returncode}\n{text}")


def crash_reports(profile):
    """What the app wrote about its own crash: it can come after the work, while quitting."""
    data = Path(os.environ["APPDATA"], "qttest") if os.name == "nt" else Path.home() / ".qttest"
    return data.glob(f"**/*{uuid.UUID(profile).hex}/crashes/crash-*.txt")


def contents(path):
    with closing(sqlite3.connect(path)) as db:
        assert db.execute("PRAGMA quick_check").fetchone() == ("ok",)
        return db.execute("""
            SELECT s.id, s.title, s.source, s.source_url, l.category, p.percent, p.unit_key
            FROM series s JOIN library l ON l.series_id=s.id
            JOIN progress p ON p.series_id=s.id ORDER BY s.id
        """).fetchall()


def check(app, folder, size, version):
    profile = str(uuid.uuid4())
    original = folder / f"fixture-{size}.db"
    invalid = folder / f"invalid-{size}.db"
    result = folder / f"export-{size}.db"
    with closing(sqlite3.connect(original)) as db, db:
        upgrade(db, version)
        populate(db, size)
        db.execute("UPDATE downloads SET status='done'")
    with closing(sqlite3.connect(invalid)) as db, db:
        db.execute("CREATE TABLE unrelated(id INTEGER)")
    expected = contents(original)
    assert len(expected) == size
    run(app, profile, "import", invalid, expect_failure=True)
    run(app, profile, "preview", original, entries=size)
    started = time.monotonic()
    # Full restore upgrades legacy snapshots before merge is tested.
    run(app, profile, "import", original)
    run(app, profile, "export", result)
    assert contents(result) == expected
    run(app, profile, "import", result)
    run(app, profile, "export", result)
    assert contents(result) == expected
    if size == 1000:
        stale = folder / "stale.db"
        stale.write_bytes(result.read_bytes())
        with closing(sqlite3.connect(result)) as db, db:
            db.execute("DELETE FROM library WHERE series_id='0'")
            db.execute("INSERT INTO library_removed VALUES ('0', 200)")
            db.execute("UPDATE progress SET percent=.7, updated_at=200 WHERE series_id='1'")
            db.execute("INSERT INTO series_settings VALUES ('1', ?, 200)", ('{"pageMarks":[{"note":"Latest"}]}',))
        with closing(sqlite3.connect(stale)) as db, db:
            db.execute("UPDATE progress SET percent=.9, updated_at=300 WHERE series_id='2'")
            db.execute("INSERT INTO series_settings VALUES ('1', ?, 100)", ('{"pageMarks":[{"note":"Old"}]}',))
            db.execute("INSERT INTO prefs VALUES ('test.device', ?)", ('{"v":"foreign"}',))
        run(app, profile, "import", result)
        run(app, profile, "merge", stale)
        run(app, profile, "merge", stale)
        run(app, profile, "export", result)
        with closing(sqlite3.connect(result)) as db:
            assert not db.execute("SELECT 1 FROM library WHERE series_id='0'").fetchone()
            assert not db.execute("SELECT 1 FROM prefs WHERE key='test.device'").fetchone()
            assert db.execute("SELECT percent FROM progress WHERE series_id='1'").fetchone() == (.7,)
            assert db.execute("SELECT percent FROM progress WHERE series_id='2'").fetchone() == (.9,)
            assert "Latest" in db.execute("SELECT value FROM series_settings WHERE series_id='1'").fetchone()[0]
        # A normal merge respects newer deletions. Explicit recovery may
        # re-add a title without replaying other changes from that device.
        history = folder / "history.json"
        history.write_text(json.dumps({
            "format": "scancore-sync-export",
            "devices": [{
                "format": "scancore-sync", "device": {"id": "old-phone"},
                "library": {"0": ["reading", 1, 100], "1": ["other", 1, 9999999999999]},
                "removed": {"2": 9999999999999},
                "look": [{"theme": "old"}, 9999999999999],
            }],
        }), encoding="utf-8")
        before = contents(result)
        run(app, profile, "recover", history)
        run(app, profile, "export", result)
        assert [row for row in contents(result) if row[0] != "0"] == before
        with closing(sqlite3.connect(result)) as db:
            assert db.execute("SELECT changed_at FROM library WHERE series_id='0'").fetchone()[0] > 200
            assert not db.execute("SELECT 1 FROM library_removed WHERE series_id='0'").fetchone()
    print(f"{size:,} entries, two restores and exports in {time.monotonic() - started:.2f}s", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as work:
        for size, version in ((1000, 1), (10000, 8), (50000, 13)):
            check(args.app.resolve(), Path(work), size, version)

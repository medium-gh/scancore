"""Reading, lists and songs as a year is told from them: recorded, synced and cleared."""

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

ONE = "comic:test:one"


class App:
    def __init__(self, app, folder):
        self.app, self.folder, self.profile = app, folder, str(uuid.uuid4())
        self.shared = folder / "shared"
        self.devices = self.shared / "SCANCORE Sync" / "devices"
        self.devices.mkdir(parents=True)
        self.runs = 0

    def run(self, phase):
        self.runs += 1
        result = self.folder / f"library-{self.runs}.db"
        probe = Path(__file__).with_name("app") / "Recording.qml"
        start = {"probe": probe.resolve().as_uri(), "phase": phase, "folder": self.shared.as_uri(), "result": result.as_uri()}
        log = self.folder / f"{self.runs}-{phase}.log"
        env = {**os.environ, "SCANCORE_TEST_PROFILE": self.profile, "SCANCORE_START": json.dumps(start), "SCANCORE_LOG_FILE": str(log),
               "QT_QPA_PLATFORM": "offscreen", "QT_QUICK_BACKEND": "software"}
        if subprocess.run([self.app], env=env, timeout=60).returncode:
            raise RuntimeError(phase + "\n" + log.read_text(encoding="utf-8", errors="replace")[-2000:])
        self.library = result
        return self

    def rows(self, sql):
        with closing(sqlite3.connect(self.library)) as db:
            return db.execute(sql).fetchall()

    def synced(self):
        own = [f for f in self.devices.glob("*.json") if f.stem != "peer"]
        assert len(own) == 1, own
        return json.loads(own[0].read_text(encoding="utf-8"))


def peer(app, day, now):
    """Another device's year: a sitting with the same series, a list move and a song."""
    (app.devices / "peer.json").write_text(json.dumps({
        "format": "scancore-sync", "version": 1, "device": {"id": "peer", "name": "Peer"},
        "series": {ONE: {"media": "comic", "source": "test", "sourceUrl": "https://fixture.invalid/1", "title": "One"}},
        "progress": {ONE: {"c9": ["Chapter 9", "9", "", "", 1, 1, now - 500, now - 500]}},
        "year": {
            "sittings": [[ONE, now - 900, now - 500, 380, 1, 60], ["bad", now, now, 1, 1, 0], [ONE, now, now - 5, 1, 1, 0]],
            "lists": [[ONE, now - 950, "", "reading"]],
            "songs": [["p1", "Peer song", "C", ""]],
            "plays": [[day, 0, 200, 1], [day, 7, 5, 0]],
        }}), encoding="utf-8")


def check(program, folder):
    app = App(program, folder)
    before = int(time.time()) - 5
    app.run("read")
    now, day = int(time.time()), time.strftime("%Y-%m-%d")
    # One sitting with the two chapters read, none for those marked by hand.
    (series, start, end, units, offset), = app.rows("SELECT series_id, started_at, ended_at, units, utc_offset FROM sittings")
    assert series == ONE and before <= start <= end <= now and units == 2, (series, start, end, units)
    assert offset == (time.localtime().tm_gmtoff or 0) // 60
    finished = dict(app.rows("SELECT unit_key, finished_at FROM progress"))
    assert finished["c1"] and finished["c2"] and finished["c3"] is None and finished["c4"] is None, finished
    assert app.rows("SELECT from_list, to_list FROM list_moves ORDER BY at, rowid") in (
        [("", "planned"), ("planned", "reading")], [("", "reading")]), app.rows("SELECT * FROM list_moves")
    songs = {row[0]: row[1:] for row in app.rows("SELECT song, seconds, plays, artist, day FROM music_plays")}
    assert songs == {"s1": (75, 2, "A, B", day), "s2": (10, 0, "", day)}, songs
    year = app.synced()["year"]
    assert [row[0] for row in year["sittings"]] == [ONE] and year["sittings"][0][4] == 2
    assert year["songs"][0][:3] == ["s1", "Song", "A, B"] and [day, 0, 75, 2] in year["plays"]
    assert app.synced()["progress"][ONE]["c1"][7] == finished["c1"] and app.synced()["progress"][ONE]["c3"][7] == 0

    app.run("incognito")
    assert app.rows("SELECT DISTINCT series_id FROM sittings") == [(ONE,)]

    peer(app, day, now - 60)
    app.run("move")
    assert app.rows("SELECT seconds, units, utc_offset FROM sittings WHERE device = 'peer'") == [(380, 1, 60)]
    assert app.rows("SELECT from_list, to_list FROM list_moves WHERE device = 'peer'") == [("", "reading")]
    assert app.rows("SELECT title, seconds FROM music_plays WHERE device = 'peer'") == [("Peer song", 200)]
    assert app.rows("SELECT finished_at FROM progress WHERE unit_key = 'c9'") == [(now - 560,)]
    assert app.rows("SELECT to_list FROM list_moves ORDER BY at DESC LIMIT 1") == [("dropped",)]
    # Only its own rows go up from here.
    assert all(row[1] >= before for row in app.synced()["year"]["sittings"])
    assert [song[0] for song in app.synced()["year"]["songs"]] == ["s1", "s2"]

    # Cleared here, the other device's rows go too and stay gone.
    app.run("forget")
    assert app.rows("SELECT * FROM sittings") == app.rows("SELECT * FROM list_moves") == []
    app.run("again")
    assert app.rows("SELECT * FROM sittings") == app.rows("SELECT * FROM list_moves") == []
    assert app.synced()["year"]["sittings"] == [] and len(app.rows("SELECT * FROM music_plays")) == 3
    print("recording, sync and clearing passed", flush=True)


def ties(program, folder):
    """Two devices that changed the same thing in the same second end up with the same."""
    app = App(program, folder)
    app.run("read")
    at = int(time.time()) + 5

    def there(**what):
        (app.devices / "peer.json").write_text(json.dumps({
            "format": "scancore-sync", "version": 1, "device": {"id": "peer", "name": "Peer"},
            "series": {ONE: {"media": "comic", "source": "test", "sourceUrl": "https://fixture.invalid/1", "title": "One"}}, **what}), encoding="utf-8")
        app.run("nothing")
        return app.rows("SELECT category, favourite, lists FROM library")

    def entry(category, favourite=0, lists=(), when=at):
        return {ONE: [category, 1, when, favourite, list(lists)]}

    assert there(library=entry("reading"))[0][:2] == ("reading", 0)
    # The larger one wins on both sides, so the smaller changes nothing.
    assert there(library=entry("dropped", 1))[0][:2] == ("reading", 0)
    assert there(library=entry("reading", 1))[0][:2] == ("reading", 1)
    assert there(library=entry("reading"))[0][:2] == ("reading", 1)
    assert "Mine" in there(library=entry("reading", 1, ["Mine"]))[0][2]
    # From an app that sends neither: the same, so nothing changes.
    assert "Mine" in there(library={ONE: ["reading", 1, at]})[0][2]
    # Kept wins over taken out, whichever came first.
    assert len(there(removed={ONE: at})) == 1
    assert there(removed={ONE: at + 1}) == []
    assert len(there(library=entry("planned", when=at + 1))) == 1
    marks = "SELECT unit_key FROM bookmarks"
    there(bookmarks={ONE: {"c1": at}})
    there(bookmarksRemoved={ONE: {"c1": at}})
    assert app.rows(marks) == [("c1",)]
    there(bookmarksRemoved={ONE: {"c1": at + 1}})
    assert app.rows(marks) == []
    there(bookmarks={ONE: {"c1": at + 1}})
    assert app.rows(marks) == [("c1",)]
    print("changes in the same second passed", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("app")
    program = parser.parse_args().app
    for part in (check, ties):
        with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as work:
            part(program, Path(work))

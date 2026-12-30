#!/usr/bin/env python3
"""Self-check for shelf-export.py. Needs calibredb on the PATH and a user other than root.

In the image: docker run --rm -u 1000 -e HOME=/tmp -v "$PWD:/scripts:ro" --entrypoint python3 \
    ghcr.io/h3mul/calibre-web-nextgen:<tag> /scripts/test_shelf_export.py
"""
import json
import os
import sqlite3
import struct
import subprocess
import sys
import tempfile
import threading
import time
import zlib
from pathlib import Path

SCRIPT = Path(__file__).with_name("shelf-export.py")
assert os.getuid() != 0, "root can write to a read-only folder, so the check would prove nothing"

with tempfile.TemporaryDirectory() as root:
    root = Path(root)
    library, out, state = root / "lib", root / "sync/books", root / "sync/state"
    library.mkdir()
    env = {
        **os.environ,
        "CALIBRE_CONFIG_DIRECTORY": str(root / "config"),
        "LIBRARY": str(library),
        "EXPORT_DIR": str(out),
        "STATE_DIR": str(state),
        "QUERY": '#shelf:"=boox"',
        "TEMPLATE": "{author_sort}/{series:||/}{series_index:0>2s||. }{title}",
        "FORMATS": "epub,pdf",
    }

    def db(*args):
        command = ["calibredb", *args, "--with-library", str(library)]
        return subprocess.run(command, env=env, check=True, capture_output=True, text=True).stdout

    def add(title, author, *formats, **options):
        files = []
        for extension in formats:
            files.append(root / f"{title}.{extension}")
            files[-1].write_text(f"{title} {extension}")
        args = [f"--{key.replace('_', '-')}={value}" for key, value in options.items()]
        output = db("add", "--duplicates", str(files[0]), "--title", title, "--authors", author, *args)
        book = output.split("ids:")[1].split()[0]
        for file in files[1:]:
            db("add_format", book, str(file))
        return book

    def shelf(book, value):
        db("set_custom", "shelf", book, value)

    def write_access(allowed):
        for path in [library, *library.rglob("*")]:
            path.chmod((0o755 if path.is_dir() else 0o644) if allowed else (0o555 if path.is_dir() else 0o444))

    def run(code=0, **changes):
        write_access(False)
        before = sorted(library.rglob("*"))
        result = subprocess.run(
            [sys.executable, str(SCRIPT)], env={**env, **changes}, capture_output=True, text=True
        )
        assert result.returncode == code, result.stdout + result.stderr
        assert sorted(library.rglob("*")) == before, "the library folder changed"
        write_access(True)
        return result.stdout

    def files():
        return sorted(str(path.relative_to(out)) for path in out.rglob("*") if path.is_file())

    db("add_custom_column", "shelf", "Shelf", "text", "--is-multiple")
    cover = root / "cover.png"
    chunks = ((b"IHDR", struct.pack(">IIBBBBB", 9, 9, 8, 2, 0, 0, 0)), (b"IDAT", zlib.compress(bytes(28 * 9))), (b"IEND", b""))
    png = (struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data)) for kind, data in chunks)
    cover.write_bytes(b"\x89PNG\r\n\x1a\n" + b"".join(png))
    dune = add("Dune", "Frank Herbert", "pdf", "epub", series="Dune", series_index=1, cover=cover)
    wired = add("Wired 2026-01", "Wired", "pdf")
    twin = add("Wired 2026-01", "Wired", "pdf")
    text = add("Notes", "Nobody", "txt")
    other = add("Unmarked", "Nobody", "epub")
    for book in (dune, wired, twin, text):
        shelf(book, "boox, later")

    assert list(library.glob("*/Dune*/cover.jpg")), "the test book has no cover"
    run()
    name = "Herbert, Frank/Dune/01. Dune.epub"
    both = ["Wired/Wired 2026-01 (%s).pdf" % twin, "Wired/Wired 2026-01.pdf"]
    assert files() == sorted([name, *both]), files()  # one format, no cover, no series number, twins, no txt

    # An unrelated edit touches no file
    times = {file: (out / file).stat().st_mtime_ns for file in files()}
    db("set_metadata", other, "--field", "title:Still unmarked")
    assert run() == ""
    assert times == {file: (out / file).stat().st_mtime_ns for file in files()}

    # A foreign file stays, also when it has the name of a book
    foreign = out / "Herbert, Frank/Dune/01. The Dune Messiah.epub"
    foreign.write_text("mine")
    db("set_metadata", dune, "--field", "title:The Dune Messiah")
    run()
    assert foreign.read_text() == "mine"
    renamed = f"Herbert, Frank/Dune/01. The Dune Messiah ({dune}).epub"
    assert renamed in files() and name not in files(), files()
    foreign.unlink()

    # Marks removed and set while the export was not running; a deleted file comes back
    shelf(wired, "later")
    shelf(other, "boox")
    (out / renamed).unlink()
    renamed = "Herbert, Frank/Dune/01. The Dune Messiah.epub"  # free again without the foreign file
    run()
    assert files() == sorted([renamed, both[0], "Nobody/Still unmarked.epub"]), files()

    # Faults remove nothing
    exported = files()
    assert "WARNING" in run(QUERY='#nosuch:"=boox"')
    library.rename(root / "away")
    library.mkdir()
    run(code=1)
    assert not list(library.iterdir()), "created something in the empty library folder"
    library.rmdir()
    (root / "away").rename(library)
    assert files() == exported

    # One book fails: its file stays, the others go on, and the next run repeats it
    book_file = next(library.glob("Nobody/Still*/*.epub"))
    db("set_metadata", other, "--field", "tags:x")
    shelf(wired, "boox")
    book_file.rename(root / "hidden")
    assert "ERROR" in run(code=1)
    assert files() == sorted([*exported, both[1]]), files()
    (root / "hidden").rename(book_file)
    assert f"book {other}:" in run()

    # Waits while another program writes
    lock = sqlite3.connect(library / "metadata.db", isolation_level=None, check_same_thread=False)
    lock.execute("BEGIN EXCLUSIVE")
    threading.Timer(3, lambda: lock.execute("ROLLBACK")).start()
    started = time.monotonic()
    result = subprocess.run([sys.executable, str(SCRIPT)], env=env, capture_output=True, text=True)
    assert result.returncode == 0 and time.monotonic() - started > 2, result.stderr
    lock.close()

    # The last marked book stays
    for book in (dune, wired, twin, text, other):
        shelf(book, "later")
    exported = files()
    assert "WARNING" in run()
    assert files() == exported

    assert all(entry["sig"] for entry in json.loads((state / "manifest.json").read_text()).values())
    assert [path.name for path in state.iterdir()] == ["manifest.json"], "left something in the state folder"
print("ok")

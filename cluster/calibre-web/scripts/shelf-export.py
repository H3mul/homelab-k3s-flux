#!/usr/bin/env python3
"""Keep a folder in line with the books that a calibre search finds.

Copies new and changed books, one file each, and removes the files of books that the search no longer finds.
Never writes to the library, and removes only files that it wrote itself.
"""
import json
import os
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import time
from pathlib import Path

LIBRARY = Path(os.environ["LIBRARY"])
EXPORT_DIR = Path(os.environ["EXPORT_DIR"])
STATE_DIR = Path(os.environ["STATE_DIR"])  # same volume as EXPORT_DIR, but not inside it
QUERY = os.environ["QUERY"]
TEMPLATE = os.environ["TEMPLATE"]
FORMATS = os.environ["FORMATS"].lower().split(",")  # in order of preference
MANIFEST = STATE_DIR / "manifest.json"  # {book id: {"sig": what was exported, "files": [paths in EXPORT_DIR]}}
LOCK_TIMEOUT = 60


def log(*message):
    print("shelf-export:", *message, flush=True)


def snapshot(scratch):
    """Make a library in scratch: a copy of the database, and links to the book folders.

    calibredb writes to the library folder at every start, and creates an empty library where it finds none.
    """
    database = LIBRARY / "metadata.db"
    if not database.is_file():
        sys.exit(f"shelf-export: no library at {LIBRARY}")
    deadline = time.monotonic() + LOCK_TIMEOUT

    def check_time(*_):
        if time.monotonic() > deadline:
            raise TimeoutError(f"{database} stayed locked for {LOCK_TIMEOUT} seconds")

    source = sqlite3.connect(f"{database.as_uri()}?mode=ro", uri=True, timeout=5)
    copy = sqlite3.connect(scratch / "metadata.db")
    try:
        source.backup(copy, progress=check_time)
        if copy.execute("PRAGMA quick_check").fetchone()[0] != "ok":
            sys.exit("shelf-export: the copy of the database is damaged")
        if not copy.execute("SELECT count(*) FROM books").fetchone()[0]:
            sys.exit("shelf-export: the library has no books")
    finally:
        source.close()
        copy.close()
    for folder in LIBRARY.iterdir():
        if folder.is_dir() and not folder.name.startswith("."):
            (scratch / folder.name).symlink_to(folder)


def calibredb(library, command, *args):
    result = subprocess.run(
        ["calibredb", command, *args, "--with-library", str(library)], stdout=subprocess.PIPE, text=True, check=True
    )
    return result.stdout


def save(manifest):
    temporary = MANIFEST.with_suffix(".tmp")
    temporary.write_text(json.dumps(manifest, indent=1))
    os.replace(temporary, MANIFEST)


def remove(files):
    for name in files:
        path = EXPORT_DIR / name
        path.unlink(missing_ok=True)
        for folder in path.parents:
            if folder == EXPORT_DIR:
                break
            try:
                folder.rmdir()
            except OSError:  # not empty
                break


def free_name(name, book, manifest):
    """The name, or one with the book's number if the name belongs to another book or to a foreign file."""
    mine = manifest.get(book, {}).get("files", [])
    path = Path(name)
    for candidate in (name, str(path.with_name(f"{path.stem} ({book}){path.suffix}"))):
        taken = any(candidate in entry["files"] for other, entry in manifest.items() if other != book)
        if not taken and (candidate in mine or not (EXPORT_DIR / candidate).exists()):
            return candidate
    raise FileExistsError(f"{name} exists already, also with the book's number")


def export(library, book, extension, signature, manifest):
    old = manifest.get(book, {}).get("files", [])
    new = []
    if old and not extension:
        # Also looks like this while calibre renames the folder of the book
        raise RuntimeError(f"no longer has any of the formats {','.join(FORMATS)}; its exported file stays")
    if extension:
        with tempfile.TemporaryDirectory(dir=STATE_DIR, prefix="tmp-") as folder:
            calibredb(
                library, "export", book, "--to-dir", folder, "--template", TEMPLATE, "--formats", extension,
                "--dont-write-opf", "--dont-save-cover", "--dont-save-extra-files",
            )
            files = [path for path in Path(folder).rglob("*") if path.is_file()]
            if len(files) != 1:
                raise RuntimeError(f"expected one file, got {len(files)}")
            name = free_name(str(files[0].relative_to(folder)), book, manifest)
            # Recorded before the file is there: after a crash it still counts as ours
            manifest[book] = {"sig": None, "files": sorted({*old, name})}
            save(manifest)
            (EXPORT_DIR / name).parent.mkdir(parents=True, exist_ok=True)
            os.replace(files[0], EXPORT_DIR / name)
            new = [name]
    remove(set(old) - set(new))
    manifest[book] = {"sig": signature, "files": new}
    save(manifest)
    log(f"book {book}:", new[0] if new else f"none of the formats {','.join(FORMATS)}")


def main():
    EXPORT_DIR.mkdir(parents=True, exist_ok=True)
    STATE_DIR.mkdir(parents=True, exist_ok=True)
    for leftover in STATE_DIR.glob("tmp-*"):
        shutil.rmtree(leftover)
    manifest = json.loads(MANIFEST.read_text()) if MANIFEST.exists() else {}

    with tempfile.TemporaryDirectory() as scratch:
        library, config = Path(scratch, "library"), Path(scratch, "config")
        library.mkdir()
        config.mkdir()
        # File names get the real title. By default calibre uses the sort title: "Martian, The"
        (config / "tweaks.json").write_text('{"save_template_title_series_sorting": "strictly_alphabetic"}')
        os.environ["CALIBRE_CONFIG_DIRECTORY"] = str(config)
        snapshot(library)
        found = calibredb(library, "list", "--search", QUERY, "--fields", "last_modified,formats", "--for-machine")
        books = {str(book["id"]): book for book in json.loads(found)}

        # calibredb also finds nothing, without an error, when the column in the search does not exist
        if not books:
            if manifest:
                log(f"WARNING: no book matches {QUERY}; the exported files stay")
            return 0

        for book in [book for book in manifest if book not in books]:
            remove(manifest[book]["files"])
            del manifest[book]
            save(manifest)
            log(f"book {book}: removed")

        failed = 0
        for book, data in books.items():
            available = {Path(path).suffix[1:].lower() for path in data.get("formats", [])}
            extension = next((extension for extension in FORMATS if extension in available), None)
            signature = [data["last_modified"], TEMPLATE, extension]
            entry = manifest.get(book)
            if entry and entry["sig"] == signature and all((EXPORT_DIR / name).is_file() for name in entry["files"]):
                continue
            try:
                export(library, book, extension, signature, manifest)
            except (OSError, RuntimeError, subprocess.CalledProcessError) as error:
                failed += 1
                log(f"ERROR: book {book}: {error}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""Preview or replace literal text in selected ordinary home-directory files."""
import argparse, os, re, shutil, stat, tempfile
from pathlib import Path

p = argparse.ArgumentParser(description=__doc__)
p.add_argument("home")
p.add_argument("old")
p.add_argument("new")
p.add_argument("--apply", action="store_true")
a = p.parse_args()
root = Path(a.home)
if not root.is_absolute() or root.parent != Path("/home") or root.resolve() != root or not root.is_dir():
    p.error("Specify an existing real /home/USERNAME directory.")
if not a.old or not a.new or a.old.casefold() == a.new.casefold() or "\n" in a.old+a.new:
    p.error("Provide distinct nonempty single-line strings.")
pattern = re.compile(re.escape(a.old), re.IGNORECASE)
suffixes = {".txt", ".md", ".rst", ".conf", ".cfg", ".ini", ".toml", ".yaml", ".yml", ".json", ".desktop", ".sh", ".py", ".xml", ".css", ".html", ".js", ".ts"}
names = {".bashrc", ".bash_profile", ".profile", ".zshrc", ".zprofile", ".gitconfig"}
skip = {".git", ".ssh", ".gnupg", ".cache", ".local", ".mozilla", ".var", ".pki", ".password-store", ".venv", "venv", "node_modules", "__pycache__", "keyrings", "chromium", "google-chrome", "BraveSoftware", "discord", "Code", "Cache", "Trash"}
dev = root.stat().st_dev
backup = None
changed = errors = matches = 0
def onerror(e):
    global errors
    errors += 1
    print("SCAN ERROR:", e)
for directory, dirs, files in os.walk(root, followlinks=False, onerror=onerror):
    dirs[:] = [d for d in dirs if d not in skip and not (Path(directory)/d).is_symlink() and (Path(directory)/d).stat().st_dev == dev]
    for name in files:
        f = Path(directory)/name
        if name not in names and f.suffix.lower() not in suffixes:
            continue
        if any(s in name.lower() for s in ("secret", "credential", "token", "password", "private", "backup")):
            continue
        tmp = None
        try:
            st = f.lstat()
            if not stat.S_ISREG(st.st_mode) or st.st_dev != dev or st.st_nlink != 1 or st.st_size > 8*1024*1024 or st.st_mode & 0o7000:
                continue
            with f.open("rb") as stream:
                raw = stream.read()
            if b"\x00" in raw:
                continue
            try:
                original = raw.decode("utf-8")
            except UnicodeDecodeError:
                continue
            updated, n = pattern.subn(lambda _: a.new, original)
            if not n:
                continue
            matches += 1
            print(("MATCH" if a.apply else "PREVIEW"), repr(str(f)), n)
            if not a.apply:
                continue
            if backup is None:
                backup = Path(tempfile.mkdtemp(prefix="home-text-backup-", dir="/var/tmp"))
                print("Protected backup:", backup, flush=True)
            dest = backup / f.relative_to(root)
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(f, dest, follow_symlinks=False)
            fd, tmp = tempfile.mkstemp(prefix=".rename-text-", dir=directory)
            with os.fdopen(fd, "wb") as stream:
                stream.write(updated.encode("utf-8"))
                stream.flush()
                os.fsync(stream.fileno())
            shutil.copystat(f, tmp, follow_symlinks=False)
            os.chown(tmp, st.st_uid, st.st_gid)
            now = f.lstat()
            if (now.st_ino, now.st_dev, now.st_mtime_ns, now.st_size) != (st.st_ino, st.st_dev, st.st_mtime_ns, st.st_size):
                raise RuntimeError("File changed during scan; refusing replacement")
            os.replace(tmp, f)
            tmp = None
            changed += 1
        except (OSError, RuntimeError) as e:
            errors += 1
            print("ERROR:", repr(str(f)), e)
        finally:
            if tmp is not None:
                os.unlink(tmp)
print(f"Matching files: {matches}; changed: {changed}; errors: {errors}")
if backup:
    print("Backup directory:", backup)
if not a.apply:
    print("Preview only; use --apply after reviewing.")
raise SystemExit(bool(errors))

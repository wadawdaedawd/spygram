#!/usr/bin/env python3
"""Keep Bazel's local disk cache under a size cap by evicting its oldest files.

The disk cache (~/telegram-bazel-cache) is a pure content-addressed cache: removing an
entry only means that action is rebuilt once, while the Bazel output base and the
repository cache stay untouched, so incremental builds remain fast.  Run this before
and after a build (not while Bazel is writing to the cache).

Usage:
    GGTrimBazelCache.py [--max-gb 25] [--cache-dir DIR] [--dry-run]
"""

import argparse
import os
import stat
import sys
from pathlib import Path


def cache_files(root: Path):
    """Yield (mtime_ns, size, path) for regular files in the cache, excluding tmp/."""
    for dirpath, dirnames, filenames in os.walk(root):
        if Path(dirpath) == root:
            # Bazel writes in-progress entries and locks under tmp/; never touch it.
            dirnames[:] = [name for name in dirnames if name != "tmp"]
        for name in filenames:
            path = os.path.join(dirpath, name)
            try:
                info = os.lstat(path)
            except OSError:
                continue
            if not stat.S_ISREG(info.st_mode):
                continue
            yield (info.st_mtime_ns, info.st_size, path)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--max-gb", type=float, default=25.0,
                        help="maximum cache size in GiB (default: 25)")
    parser.add_argument("--cache-dir", default=os.path.expanduser("~/telegram-bazel-cache"),
                        help="Bazel disk cache directory")
    parser.add_argument("--dry-run", action="store_true",
                        help="report what would be removed, without deleting")
    args = parser.parse_args()

    root = Path(args.cache_dir).expanduser()
    if not root.is_dir():
        print(f"cache trim: {root} does not exist")
        return 0

    max_bytes = int(args.max_gb * 1024 ** 3)
    entries = list(cache_files(root))
    total = sum(size for _, size, _ in entries)
    if total <= max_bytes:
        print(f"cache trim: {total / 1024 ** 3:.2f} GiB / {args.max_gb:g} GiB, nothing to remove")
        return 0

    entries.sort(key=lambda item: item[0])
    removable = total - max_bytes
    removed_bytes = 0
    removed_count = 0
    for _, size, path in entries:
        if removed_bytes >= removable:
            break
        if not args.dry_run:
            try:
                os.unlink(path)
            except OSError:
                continue
        removed_bytes += size
        removed_count += 1

    action = "would remove" if args.dry_run else "removed"
    print(f"cache trim: {total / 1024 ** 3:.2f} GiB / {args.max_gb:g} GiB — "
          f"{action} {removed_count} files ({removed_bytes / 1024 ** 3:.2f} GiB), "
          f"kept {(total - removed_bytes) / 1024 ** 3:.2f} GiB")
    return 0


if __name__ == "__main__":
    sys.exit(main())

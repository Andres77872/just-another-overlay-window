"""Choose a release tag without creating one until the build passes."""

import os
import re
import subprocess

VERSION = re.compile(r"v0\.([1-9][0-9]*)\.(0|[1-9][0-9]*)")


def versions(tags):
    for tag in tags:
        match = VERSION.fullmatch(tag)
        if match:
            yield tuple(map(int, match.groups()))


def release_tag(tags, at_head, release_as=""):
    existing = max(versions(at_head), default=None)
    if existing:
        return "v0.%d.%d" % existing
    latest = max(versions(tags), default=None)
    if release_as:
        requested = "v" + release_as.removeprefix("v")
        match = VERSION.fullmatch(requested)
        if not match or match[2] != "0" or (latest and int(match[1]) <= latest[0]):
            raise ValueError("release_as must start a new minor version, e.g. v0.2.0")
        return requested
    if not latest:
        return "v0.1.0"
    return f"v0.{latest[0]}.{latest[1] + 1}"


if __name__ == "__main__":
    tags = subprocess.check_output(["git", "tag", "--list", "v0.*"], text=True).splitlines()
    current = subprocess.check_output(["git", "tag", "--points-at", "HEAD"], text=True).splitlines()
    try:
        print(release_tag(tags, current, os.getenv("RELEASE_AS", "")))
    except ValueError as error:
        raise SystemExit(str(error))

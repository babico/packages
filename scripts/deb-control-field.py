#!/usr/bin/env python3
"""Read a field from a remote .deb control file using a ranged download."""
import io
import lzma
import sys
import tarfile
import urllib.request
import gzip


def fetch_head(url, limit=4 * 1024 * 1024):
    req = urllib.request.Request(url, headers={"Range": f"bytes=0-{limit - 1}", "User-Agent": "packages-build"})
    with urllib.request.urlopen(req, timeout=60) as r:
        return r.read()


def parse_control(data):
    if not data.startswith(b"!<arch>\n"):
        raise ValueError("not a deb archive")
    pos = 8
    while pos + 60 <= len(data):
        hdr = data[pos:pos + 60]
        name = hdr[:16].decode("ascii", "replace").strip().rstrip("/")
        size_s = hdr[48:58].decode("ascii", "replace").strip()
        if not size_s:
            break
        size = int(size_s)
        body = data[pos + 60:pos + 60 + size]
        if name.startswith("control.tar"):
            if name.endswith(".xz"):
                comp = lzma.decompress(body)
            elif name.endswith(".gz"):
                comp = gzip.decompress(body)
            else:
                raise ValueError(f"unsupported control compression: {name}")
            with tarfile.open(fileobj=io.BytesIO(comp), mode="r:") as tf:
                for member in tf.getmembers():
                    if member.name in ("control", "./control"):
                        text = tf.extractfile(member).read().decode()
                        fields = {}
                        for line in text.splitlines():
                            if ":" in line and not line.startswith(" "):
                                k, v = line.split(":", 1)
                                fields[k.strip()] = v.strip()
                        return fields
            break
        pos += 60 + ((size + 1) // 2) * 2
    raise ValueError("control file not found")


def main():
    if len(sys.argv) < 3:
        print("usage: deb-control-field.py <url> <field>", file=sys.stderr)
        return 2
    url, field = sys.argv[1], sys.argv[2]
    fields = parse_control(fetch_head(url))
    print(fields.get(field, ""))
    return 0


if __name__ == "__main__":
    sys.exit(main())

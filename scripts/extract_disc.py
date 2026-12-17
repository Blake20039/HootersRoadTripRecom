#!/usr/bin/env python3
"""Extract the executables this port recompiles from the user's own disc image.

Resolves a .cue to its data track (or reads a .chd through the framework's
libchdr reader), walks the ISO9660 filesystem, reads
SYSTEM.CNF for the boot executable, and copies out the boot EXE plus every
other file that carries a PS-X EXE header. Prints one line per file:
    <name> <sha1> <size>
Nothing extracted here may be committed (see scripts/hooks/pre-commit).
"""
import argparse
import hashlib
import re
import struct
import sys
from pathlib import Path

RAW = 2352


def data_track(cue: Path) -> tuple[Path, int, int]:
    """Return (bin path, sector size, user-data offset) of the first data track."""
    current = None
    for line in cue.read_text(encoding="utf-8", errors="replace").splitlines():
        m = re.match(r'\s*FILE\s+"(.+)"\s+BINARY', line, re.I)
        if m:
            current = cue.parent / m.group(1)
            continue
        m = re.match(r"\s*TRACK\s+\d+\s+(\S+)", line, re.I)
        if m and current is not None:
            mode = m.group(1).upper()
            if mode == "MODE2/2352":
                return current, 2352, 24
            if mode == "MODE1/2352":
                return current, 2352, 16
            if mode in ("MODE1/2048", "MODE2/2048"):
                return current, 2048, 0
    sys.exit(f"extract_disc: no data track found in {cue}")


class Iso:
    def __init__(self, path: Path, sector_size: int, offset: int):
        self.f = open(path, "rb")
        self.ss, self.off = sector_size, offset

    def sector(self, lba: int) -> bytes:
        self.f.seek(lba * self.ss + self.off)
        return self.f.read(2048)

    def read(self, lba: int, size: int) -> bytes:
        out = bytearray()
        for i in range((size + 2047) // 2048):
            out += self.sector(lba + i)
        return bytes(out[:size])

    def files(self):
        pvd = self.sector(16)
        if pvd[1:6] != b"CD001":
            sys.exit("extract_disc: no ISO9660 volume descriptor at sector 16")
        root = pvd[156:190]
        out = []
        self._walk(struct.unpack_from("<I", root, 2)[0], struct.unpack_from("<I", root, 10)[0], "", out)
        return out

    def _walk(self, lba, size, prefix, out):
        data = self.read(lba, size)
        i = 0
        while i < len(data):
            ln = data[i]
            if ln == 0:
                i = (i // 2048 + 1) * 2048
                continue
            rec = data[i:i + ln]
            i += ln
            name = rec[33:33 + rec[32]]
            if name in (b"\x00", b"\x01"):
                continue
            name = name.decode("ascii", "replace").split(";")[0]
            elba, esz = struct.unpack_from("<I", rec, 2)[0], struct.unpack_from("<I", rec, 10)[0]
            full = f"{prefix}/{name}" if prefix else name
            if rec[25] & 2:
                self._walk(elba, esz, full, out)
            else:
                out.append((full, elba, esz))


class ChdIso(Iso):
    """The data track of a .chd, read through psxrecomp/tools/psx_chd.py."""

    def __init__(self, path: Path, framework: Path):
        sys.path.insert(0, str(framework / "tools"))
        import psx_chd  # the framework's own module, not one from the disc
        lib = psx_chd.find_libchdr(Path.cwd(), framework)
        if lib is None:
            sys.exit("extract_disc: " + psx_chd.unsupported_message(path))
        try:
            self.psx_chd, self.chd = psx_chd, psx_chd.ChdDisc(path, psx_chd.LibChdr(lib))
            track = self.chd.tracks[0]
            if track.is_audio:
                sys.exit(f"extract_disc: track 1 of {path} is not a data track")
            self.track = self.chd.read_track(track)
        except psx_chd.ChdError as exc:
            sys.exit(f"extract_disc: {exc}")
        self.off = 24 if track.cue_mode == "MODE2/2352" else 16

    def sector(self, lba: int) -> bytes:
        at = lba * RAW + self.off
        return self.track[at:at + 2048]


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("cue", type=Path, help=".cue or .chd")
    ap.add_argument("--out", type=Path, help="output directory (gitignored)")
    ap.add_argument("--framework", type=Path, help="psxrecomp tree (needed for a .chd)")
    ap.add_argument("--track-sha1", action="store_true",
                    help="only print the SHA-1 of a .chd's data track, as its .bin would have")
    args = ap.parse_args()
    if not args.track_sha1 and not args.out:
        ap.error("--out is required")

    if args.cue.suffix.lower() == ".chd":
        if not args.framework:
            ap.error("--framework is required for a .chd")
        iso = ChdIso(args.cue, args.framework)
        if args.track_sha1:
            print(hashlib.sha1(iso.track).hexdigest())
            return 0
    else:
        bin_path, ss, off = data_track(args.cue)
        iso = Iso(bin_path, ss, off)
    files = iso.files()
    by_name = {f[0].upper(): f for f in files}

    cnf = by_name.get("SYSTEM.CNF")
    if not cnf:
        sys.exit("extract_disc: SYSTEM.CNF not found")
    text = iso.read(cnf[1], cnf[2]).decode("ascii", "replace")
    m = re.search(r"BOOT\s*=\s*cdrom:\\?([^;\s]+)", text, re.I)
    if not m:
        sys.exit("extract_disc: no BOOT line in SYSTEM.CNF")
    boot = m.group(1).replace("\\", "/").upper()

    wanted = []
    for name, lba, size in files:
        if name.upper() == boot or iso.sector(lba)[:8] == b"PS-X EXE":
            wanted.append((name, lba, size))
    if not any(w[0].upper() == boot for w in wanted):
        sys.exit(f"extract_disc: boot executable {boot} not on disc")

    args.out.mkdir(parents=True, exist_ok=True)
    print(f"boot {boot}")
    for name, lba, size in wanted:
        data = iso.read(lba, size)
        dest = args.out / Path(name).name
        dest.write_bytes(data)
        print(f"{Path(name).name} {hashlib.sha1(data).hexdigest()} {size}")
    return 0


if __name__ == "__main__":
    sys.exit(main())

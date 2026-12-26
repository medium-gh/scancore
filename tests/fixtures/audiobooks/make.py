# Makes the audiobooks beside it, all of them silent: python make.py
# (Kept so that it can be seen what is in them; the tests only read the files.)
import os, struct, zlib

HERE = os.path.dirname(os.path.abspath(__file__))


def atom(kind, *bodies):
    body = b"".join(bodies)
    return struct.pack(">I", len(body) + 8) + kind + body


def full(kind, *bodies, version=0, flags=0):
    return atom(kind, struct.pack(">I", version << 24 | flags), *bodies)


def picture(colour, width=30, height=45):
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    rows = b"".join(b"\0" + bytes(colour) * width for _ in range(height))
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b"")


MATRIX = struct.pack(">9I", 0x10000, 0, 0, 0, 0x10000, 0, 0, 0, 0x40000000)
RATE = 8000
SILENCE = bytes.fromhex("00c800802380")  # one AAC frame of nothing, 1024 samples


# An .m4b of `seconds`: its chapters are a Nero list [(start, name)], in
# whatever order they are given.
def m4b(seconds, title, author, chapters=(), art=None, says=None):
    frames = seconds * RATE // 1024
    length = (says or seconds) * RATE

    def item(kind, flag, value):
        return atom(kind, atom(b"data", struct.pack(">II", flag, 0), value))

    esds = bytes.fromhex("03190000000411401500000000000000000000000502") + b"\x15\x88" + bytes.fromhex("060102")
    entry = atom(b"mp4a", bytes(6), struct.pack(">HIIHHHHI", 1, 0, 0, 1, 16, 0, 0, RATE << 16), full(b"esds", esds))

    def moov(at):
        stbl = atom(b"stbl", full(b"stsd", struct.pack(">I", 1), entry), full(b"stts", struct.pack(">III", 1, length // 1024, 1024)),
                    full(b"stsc", struct.pack(">IIII", 1, 1, length // 1024, 1)), full(b"stsz", struct.pack(">II", len(SILENCE), length // 1024)),
                    full(b"stco", struct.pack(">II", 1, at)))
        minf = atom(b"minf", full(b"smhd", bytes(4)), atom(b"dinf", full(b"dref", struct.pack(">I", 1), full(b"url ", flags=1))), stbl)
        mdia = atom(b"mdia", full(b"mdhd", struct.pack(">IIIIHH", 0, 0, RATE, length, 0x55C4, 0)),
                    full(b"hdlr", bytes(4) + b"soun" + bytes(12) + b"\0"), minf)
        trak = atom(b"trak", full(b"tkhd", struct.pack(">IIIII", 0, 0, 1, 0, length), bytes(8), struct.pack(">HHHH", 0, 0, 0x100, 0), MATRIX, bytes(8), flags=7), mdia)
        chpl = full(b"chpl", bytes(4), bytes([len(chapters)]),
                    *[struct.pack(">QB", int(start * 10000000), len(name.encode())) + name.encode() for start, name in chapters], version=1)
        tags = [item(b"\xa9nam", 1, title.encode()), item(b"\xa9ART", 1, author.encode()), item(b"\xa9alb", 1, title.encode())]
        if art:
            tags.append(item(b"covr", 14, art))
        meta = full(b"meta", full(b"hdlr", bytes(4) + b"mdirappl" + bytes(9)), atom(b"ilst", *tags))
        return atom(b"moov", full(b"mvhd", struct.pack(">IIIIIH", 0, 0, RATE, length, 0x10000, 0x100), bytes(10), MATRIX, bytes(24), struct.pack(">I", 2)),
                    trak, atom(b"udta", *([chpl] if chapters else []), meta))

    head = atom(b"ftyp", b"M4B \0\0\0\0M4B mp42isom")
    at = len(head) + len(moov(0)) + 8
    return head + moov(at) + atom(b"mdat", SILENCE * frames)


# An MP3 of `seconds`: MPEG 2.5, 8 kbit/s, 8000 Hz, one channel.
def mp3(seconds, title, album, author, track):
    def frame(kind, text):
        body = b"\x03" + text.encode()
        return kind + struct.pack(">I", len(body)) + b"\0\0" + body
    tags = frame(b"TIT2", title) + frame(b"TALB", album) + frame(b"TPE1", author) + frame(b"TRCK", str(track))
    size = len(tags)
    head = b"ID3\x03\0\0" + bytes([size >> 21 & 127, size >> 14 & 127, size >> 7 & 127, size & 127])
    return head + tags + (b"\xff\xe3\x18\xc4" + bytes(68)) * round(seconds / 0.072)


def write(path, data):
    path = os.path.join(HERE, path)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as out:
        out.write(data)


if __name__ == "__main__":
    # One file with chapters, out of order and one of them double.
    write("books/The Harbour.m4b", m4b(60, "The Harbour", "Ada Example", [(0, "Low Tide"), (40, "Storm"), (20, "The Boats"), (20, "")], picture((40, 90, 120))))
    # A folder of files: by their names, whatever their tags count.
    for name, track in (("Walk 1", 3), ("Walk 2", 2), ("Walk 10", 1)):
        write("books/A Long Walk/%s.mp3" % name, mp3(12, name, "A Long Walk", "Ben Example", track))
    write("books/A Long Walk/cover.png", picture((120, 70, 40)))
    # One in the folders of its discs.
    for disc, files in (("CD 1", ("01", "02")), ("CD 2", ("01",))):
        for name in files:
            write("books/Two Discs/%s/%s.mp3" % (disc, name), mp3(8, "", "Two Discs (%s)" % disc, "Cy Example", 1))
    # Damaged: one that is no sound at all, one cut off in the middle.
    write("books/Damaged/Noise.m4b", b"\0\0\0\x18ftypM4B " + bytes(range(256)) * 8)
    write("books/Damaged/Cut Short.m4b", m4b(6, "Cut Short", "Di Example", says=90))
    # A folder of music with a book in it.
    write("songs/A Song.mp3", mp3(8, "A Song", "Songs", "Someone", 1))
    write("songs/A Tale.m4b", m4b(30, "A Tale", "Ed Example"))

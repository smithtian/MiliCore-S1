"""MiliCore all-stop RV32 GDB remote server. One local debugger per session."""
import argparse
import select
import socket
import time

MASK = 0xffffffff


class TargetError(Exception):
    pass


def word(n):
    return n.to_bytes(4, "little").hex()


class Target:
    def __init__(self, link):
        self.link = link
        self.reader = link.makefile("rb")
        if self.reader.readline(32) != b"MC16\n":
            raise TargetError("Unknown transport")
        self.signature = self.cmd(13) & 0xffffff00
        if self.signature not in (0x4d431600, 0x4d431700):
            raise TargetError("Load a compatible debug bitstream first")
        self.hart = 1
        self.run_hart = 0
        self.bp = [None] * (2 if self.signature == 0x4d431700 else 1)
        self.stop = "T05thread:1;"

    def cmd(self, op=0, mask=0, idx=0, data=0):
        self.link.sendall(f"{op:x}{mask:x}{idx:02x}{data:08x}\n".encode())
        raw = self.reader.readline(32).strip()
        if len(raw) != 11:
            raise ConnectionError(f"Invalid link reply {raw!r}")
        # Uninitialized registers in simulation have no defined hardware value.
        return int(raw.lower().replace(b"x", b"0"), 16)

    def wait(self, status):
        end = time.monotonic() + 5
        while (status >> 32) & 15 != 15:
            if time.monotonic() >= end:
                raise TargetError("Halt timeout")
            status = self.cmd()
        return status

    def halt(self):
        return self.wait(self.cmd(1, 15))

    def reg(self, idx, value=None):
        if not 0 <= idx <= 32:
            raise TargetError("Unknown register")
        if idx == 0:
            return 0
        mask = 1 << (self.hart - 1)
        if value is None:
            return self.cmd(8 if idx == 32 else 6, mask, idx) & MASK
        if not 0 <= value <= MASK or (idx == 32 and value & 3):
            raise TargetError("Invalid register value")
        self.cmd(9 if idx == 32 else 7, mask, idx, value)

    def memory(self, addr, size, data=None):
        if not 0 <= size <= 2048 or not any(
                lo <= addr <= addr + size <= hi for lo, hi in
                [(0, 0x8000), (0x10000000, 0x10008000), (0x40000000, 0x50000000)]):
            raise TargetError("Outside RAM")
        mask = 1 << (self.hart - 1)
        out = bytearray()
        for base in range(addr & ~3, addr + size, 4):
            start, end = max(addr, base), min(addr + size, base + 4)
            if data is None:
                self.cmd(11, mask, 0, base)
            else:
                lanes = ((1 << (end - start)) - 1) << (start - base)
                part = int.from_bytes(data[start-addr:end-addr], "little")
                self.cmd(10, mask, 0, part << (8 * (start - base)))
                self.cmd(12, mask, lanes, base)
            deadline = time.monotonic() + 3
            while True:
                status = self.cmd(13) & MASK
                if status == self.signature:
                    break
                if status != self.signature + 1 or time.monotonic() > deadline:
                    raise TargetError("Memory transaction failed")
            if data is None:
                val = self.cmd(14) & MASK
                out.extend(val.to_bytes(4, "little")[start-base:end-base])
        return out.hex()

    def run(self, sock, step):
        tid = self.run_hart or self.hart
        sig = 5
        if step:
            self.wait(self.cmd(3, 1 << (tid - 1)))
        else:
            status = self.cmd(2, 15)
            while not (status >> 32) & 15:
                if select.select([sock], [], [], 0.005)[0]:
                    if sock.recv(1) != b"\x03":
                        raise ConnectionError("Debugger disconnected while running")
                    sig = 2
                    break
                status = self.cmd()
            bits = (status >> 32) & 15
            if bits:
                tid = (bits & -bits).bit_length()
            self.halt()
        self.hart = tid
        self.stop = f"T{sig:02x}thread:{tid};"
        return self.stop

    def handle(self, p, sock):
        if p.startswith("qSupported"):
            return "PacketSize=1000;hwbreak+"
        if p == "?":
            return self.stop
        if p == "qfThreadInfo":
            return "m1,2,3,4"
        if p == "qsThreadInfo":
            return "l"
        if p.startswith("qThreadExtraInfo,"):
            return f"hart {int(p.split(',')[1], 16)-1}".encode().hex()
        if p == "qC":
            return f"QC{self.hart}"
        if p == "qAttached":
            return "1"
        if p.startswith(("Hc", "Hg", "T")):
            tid = int(p[1:] if p[0] == "T" else p[2:], 16)
            if not -1 <= tid <= 4:
                return "E01"
            if p.startswith("Hg") and tid > 0:
                self.hart = tid
            if p.startswith("Hc"):
                self.run_hart = max(0, tid)
            return "OK"
        if p == "g":
            return "".join(word(self.reg(i)) for i in range(33))
        if p.startswith("p"):
            idx = int(p[1:], 16)
            return word(self.reg(idx)) if idx <= 32 else ""
        if p.startswith("P"):
            idx, raw = p[1:].split("=")
            if len(raw) != 8:
                return "E01"
            self.reg(int(idx, 16), int.from_bytes(bytes.fromhex(raw), "little"))
            return "OK"
        if p.startswith(("m", "M")):
            pair, _, raw = p[1:].partition(":")
            addr, length = (int(x, 16) for x in pair.split(","))
            if p[0] == "m":
                return self.memory(addr, length)
            data = bytes.fromhex(raw)
            if len(data) != length:
                return "E01"
            self.memory(addr, length, data)
            return "OK"
        if p.startswith(("Z0,", "Z1,", "z0,", "z1,")):
            _, a, n = p.split(",")
            pc = int(a, 16)
            if pc & 3 or not 0 <= pc <= MASK or n != "4":
                return "E01"
            if p[0] == "Z":
                if pc in self.bp:
                    return "OK"
                if None not in self.bp:
                    return "E22"
                slot = self.bp.index(None)
                self.cmd(4, 15, slot, pc)
                self.bp[slot] = pc
            elif pc in self.bp:
                slot = self.bp.index(pc)
                self.cmd(5, 15, 2 + slot)
                self.bp[slot] = None
            return "OK"
        if p.startswith(("s", "c")):
            if len(p) > 1:
                self.reg(32, int(p[1:], 16))
            return self.run(sock, p[0] == "s")
        if p in ("D", "k"):
            self.cmd(5, 15)
            self.cmd(2, 15)
            return "OK"
        return ""


def serve(target, sock, verbose):
    target.halt()
    target.cmd(5, 15)
    last = b""
    with sock.makefile("rb", buffering=0) as stream:
        while True:
            c = stream.read(1)
            if not c:
                return
            if c == b"-":
                sock.sendall(last)
            if c != b"$":
                continue
            data = bytearray()
            while (c := stream.read(1)) != b"#":
                if not c or len(data) > 4096:
                    raise ConnectionError("Incomplete or oversized packet")
                data.extend(c)
            if stream.read(1) + stream.read(1) != f"{sum(data)&255:02x}".encode():
                sock.sendall(b"-")
                continue
            sock.sendall(b"+")
            p = data.decode("latin1")
            try:
                response = target.handle(p, sock).encode()
            except (ValueError, TargetError) as error:
                print(error, flush=True)
                response = b"E01"
            if verbose:
                print(repr(p[:80]), response[:80], flush=True)
            last = b"$" + response + f"#{sum(response)&255:02x}".encode()
            sock.sendall(last)
            if p in ("D", "k"):
                return


def accept(port):
    with socket.create_server(("127.0.0.1", port)) as server:
        print(f"Listening on 127.0.0.1:{port}", flush=True)
        conn, _ = server.accept()
        conn.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        return conn


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--port", type=int, default=3333)
    ap.add_argument("--link", type=int, default=3334)
    ap.add_argument("--verbose", action="store_true")
    args = ap.parse_args()
    with accept(args.link) as link:
        link.settimeout(10)
        target = Target(link)
        with accept(args.port) as debugger:
            serve(target, debugger, args.verbose)


if __name__ == "__main__":
    main()

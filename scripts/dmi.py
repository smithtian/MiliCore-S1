"""Optional local virtual JTAG TAP. Map a DMI 0.13 subset to USER1."""
from gdb_server import Target, TargetError, accept


class DM:
    def __init__(self, target):
        self.t = target
        self.control = self.error = self.ack = self.step = 0
        self.data = [0, 0]
        self.status = [None]*4

    def access(self, address, write=False, value=0):
        if address in (4, 5):
            if write:
                self.data[address-4] = value
            return self.data[address-4]
        if address == 0x10 and write:
            self.control = value & 0x3ff0001
            if not value & 1:
                self.control = self.error = self.ack = self.step = 0
        h = self.control >> 16
        bit = 1 << h if h < 4 else 0
        if address == 0x10:
            if write and bit:
                if value >> 31:
                    self.t.halt()
                    self.ack &= ~bit
                elif value & (1 << 30):
                    self.status[h] = None
                    if self.step & bit:
                        self.t.wait(self.t.cmd(3, bit))
                    else:
                        self.t.cmd(2, bit)
                    self.ack |= bit
            return self.control
        if address == 0x11:
            state = 0xc000 if not bit else 0x300 if self.t.cmd() >> 32 & bit else 0xc00
            return 0x82 | state | (0x30000 if self.ack & bit else 0)
        if address == 0x16:
            if write and value & 0x700:
                self.error = 0
            return 2 | self.error << 8
        if address == 0x17 and write and not self.error:
            self.t.hart = h + 1
            if not bit or not self.t.cmd() >> 32 & bit:
                self.error = 4
            else:
                try:
                    self.abstract(value, h, bit)
                except TargetError:
                    self.error = 3
        return 0

    def abstract(self, command, h, bit):
        wr = bool(command & 0x10000)
        size = (command >> 20) & 7
        number = command & 0xffff
        if command >> 24 == 2 and size <= 2 and not command & 0x880000:
            n = 1 << size
            addr = self.data[1]
            if wr:
                self.t.memory(addr, n, self.data[0].to_bytes(4,'little')[:n])
            else:
                self.data[0] = int.from_bytes(bytes.fromhex(self.t.memory(addr,n)), 'little')
        elif command >> 24 or size != 2 or command & 0xc0000:
            self.error = 2
        elif not command & 0x20000:
            return
        elif 0x1000 <= number < 0x1020 or number == 0x7b1:
            idx = 32 if number == 0x7b1 else number-0x1000
            if wr:
                self.t.reg(idx,self.data[0])
            else:
                self.data[0] = self.t.reg(idx)
        elif number == 0x300 and wr and self.status[h] is not None and not (self.data[0]^self.status[h]) & 0x88:
            pass
        elif number == 0x300 and not wr:
            # Read mstatus using one real CSRRS in the halted hart's private
            # RAM. Save and restore the instruction, t0 and PC. This advances
            # cycle/retirement counters, as documented for this optional path.
            pc, t0 = self.t.reg(32), self.t.reg(5)
            scratch = 0x7000
            backup = bytes.fromhex(self.t.memory(scratch,4))
            try:
                self.t.memory(scratch,4,(0x300022f3).to_bytes(4,"little"))
                self.t.reg(32,scratch)
                self.t.wait(self.t.cmd(3,bit))
                if self.t.reg(32) != scratch+4:
                    raise TargetError("CSR step failed")
                self.data[0] = self.status[h] = self.t.reg(5)
            finally:
                self.t.memory(scratch,4,backup)
                self.t.reg(5,t0)
                self.t.reg(32,pc)
        elif number == 0x7b0:
            if wr:
                self.step = (self.step & ~bit) | (bit if self.data[0] & 4 else 0)
            cause = (self.t.cmd() >> (36 + 2*h)) & 3
            self.data[0] = 0x40000003 | ([3,3,2,4][cause]<<6) | (4 if self.step & bit else 0)
        elif not wr and number in (0x301,0xf14):
            self.data[0] = h if number==0xf14 else 0x40001101
        else:
            self.error = 3  # illegal CSR exception, not an unsupported command


# IEEE 1149.1 states: reset, idle, select/capture/shift/exit/pause/exit2/update DR and IR.
TRANSITIONS = [(1,0),(1,2),(3,9),(4,5),(4,5),(6,8),(6,7),(4,8),(1,2),
               (10,0),(11,12),(11,12),(13,15),(13,14),(11,15),(1,2)]


class Tap:
    def __init__(self, dm):
        self.dm = dm
        self.state = self.clock = self.reg = self.reply = 0
        self.width = self.ir = 1

    def drive(self, pins):
        clock, tms, tdi = pins>>2, (pins>>1)&1, pins&1
        rising = clock and not self.clock
        self.clock = clock
        if not rising:
            return
        state = self.state
        self.state = TRANSITIONS[state][tms]
        if state == 0:
            self.ir = 1
        elif state == 10:
            self.width, self.reg = 5, 1
        elif state == 3:
            self.width, self.reg = {1:(32,0x12000fff),16:(32,0x71),17:(41,self.reply)}.get(self.ir,(1,0))
        elif state in (4,11):
            self.reg = (self.reg >> 1) | tdi << (self.width-1)
        elif state == 15:
            self.ir = self.reg
        elif state == 8 and self.ir == 17 and self.reg & 3:
            address = self.reg >> 34
            value = self.dm.access(address, (self.reg & 3)==2, (self.reg >> 2)&0xffffffff)
            self.reply = address<<34 | value<<2

    def serve(self, sock):
        while data := sock.recv(4096):
            out = bytearray()
            for c in data:
                if 48 <= c <= 55:
                    self.drive(c-48)
                elif c == 82:
                    out.append(48+(self.reg & 1))
                elif c == 81:
                    return
            if out:
                sock.sendall(out)


if __name__ == '__main__':
    with accept(3334) as link:
        target = Target(link)
        with accept(9824) as adapter:
            Tap(DM(target)).serve(adapter)

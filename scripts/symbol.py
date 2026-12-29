"""Lookup a function or PC in the matching MiliCore ELF, without a toolchain."""
import argparse
from pathlib import Path
import struct


def functions(image):
    if image[:6] != b'\x7fELF\x01\x01' or image[18:20] != b'\xf3\0':
        raise ValueError('expected a little-endian RV32 ELF')
    table, = struct.unpack_from('<I', image, 32)
    stride, count = struct.unpack_from('<HH', image, 46)
    if stride != 40 or not count or table + count * stride > len(image):
        raise ValueError('invalid section table')
    sections = list(struct.iter_unpack('<10I', image[table:table + count * stride]))
    for section in sections:
        if section[1] != 2:  # SHT_SYMTAB
            continue
        offset, size, link = section[4:7]
        if link >= count or section[9] != 16 or offset + size > len(image):
            raise ValueError('invalid symbol table')
        start, length = sections[link][4:6]
        names = image[start:start + length]
        for key, pc, span, info, _, index in struct.iter_unpack('<IIIBBH', image[offset:offset + size]):
            if index and info & 15 == 2:
                end = names.index(b'\0', key)
                yield names[key:end].decode('utf-8'), pc, span


def resolve(path, query):
    entries = list(functions(path.read_bytes()))
    if query.lower().startswith('0x'):
        pc = int(query, 16)
        matches = {f'{name}+0x{pc-base:x}' for name, base, size in entries
                   if base <= pc < base + max(size, 1)}
    else:
        matches = {f'0x{pc:08x}' for name, pc, _ in entries if name == query}
    if len(matches) != 1:
        raise ValueError(f'expected one matching function for {query}, found {len(matches)}')
    return matches.pop()


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('elf', type=Path)
    parser.add_argument('query', help='exact function name or hexadecimal PC starting with 0x')
    args = parser.parse_args()
    try:
        print(resolve(args.elf, args.query))
    except (OSError, ValueError, struct.error) as exc:
        parser.error(str(exc))

"""AXI 寄存器读写库：/dev/mem 后端（板上 Linux）+ Fake 后端（离线测试）。

安全设计：
- 只允许访问注册过的 (基地址, 长度) 白名单区间；
- 偏移自动按 4 字节对齐校验；
- 写操作额外校验只写寄存器（由上层 tools_registry 的 dangerous 标志控制）。
"""
from __future__ import annotations

import mmap
from typing import Dict, Tuple, Optional


class RegBackend:
    def read32(self, base: int, offset: int) -> int:
        raise NotImplementedError

    def write32(self, base: int, offset: int, value: int):
        raise NotImplementedError

    def close(self):
        pass


class DevMemBackend(RegBackend):
    """Linux /dev/mem 后端。每个白名单区间一条 mmap（页对齐）。"""

    PAGE = 4096

    def __init__(self, regions: Dict[str, Tuple[int, int]]):
        # regions: {名字: (基地址, 长度)}
        self._regions = dict(regions)
        self._maps: Dict[str, tuple] = {}
        self._fd = open("/dev/mem", "r+b", buffering=0)
        for name, (base, length) in regions.items():
            page_base = base & ~(self.PAGE - 1)
            page_end = (base + length + self.PAGE - 1) & ~(self.PAGE - 1)
            size = page_end - page_base
            mm = mmap.mmap(self._fd.fileno(), size,
                           flags=mmap.MAP_SHARED,
                           offset=page_base)
            self._maps[name] = (mm, base - page_base)

    def _locate(self, base: int, offset: int):
        for name, (reg_base, length) in self._regions.items():
            if reg_base <= base < reg_base + length:
                mm, delta = self._maps[name]
                addr = delta + (base - reg_base) + offset
                if addr + 4 > mm.size():
                    raise ValueError(f"访问越界: base=0x{base:x} off=0x{offset:x}")
                return mm, addr
        raise PermissionError(f"基地址 0x{base:x} 不在白名单内")

    def read32(self, base, offset):
        if offset % 4:
            raise ValueError("偏移必须 4 字节对齐")
        mm, addr = self._locate(base, offset)
        return int.from_bytes(mm[addr:addr + 4], "little")

    def write32(self, base, offset, value):
        if offset % 4:
            raise ValueError("偏移必须 4 字节对齐")
        if not 0 <= value <= 0xFFFFFFFF:
            raise ValueError("写值必须是无符号 32 位")
        mm, addr = self._locate(base, offset)
        mm[addr:addr + 4] = value.to_bytes(4, "little")

    def close(self):
        for mm, _ in self._maps.values():
            mm.close()
        self._fd.close()


class FakeBackend(RegBackend):
    """内存字典后端：按 (base, offset) 存取，用于离线测试与演示。"""

    def __init__(self, regions: Dict[str, Tuple[int, int]],
                 init: Optional[Dict[Tuple[int, int], int]] = None):
        self._regions = dict(regions)
        self.mem: Dict[int, int] = {}          # key = base+offset
        for (b, o), v in (init or {}).items():
            self.mem[b + o] = v
        self.writes: list = []                 # 记录写历史便于断言

    def _check(self, base, offset):
        for _, (reg_base, length) in self._regions.items():
            if reg_base <= base < reg_base + length:
                return
        raise PermissionError(f"基地址 0x{base:x} 不在白名单内")

    def read32(self, base, offset):
        self._check(base, offset)
        return self.mem.get(base + offset, 0)

    def write32(self, base, offset, value):
        self._check(base, offset)
        self.mem[base + offset] = value & 0xFFFFFFFF
        self.writes.append((base, offset, value))


class RegIO:
    """面向寄存器映射的高层接口：绑定基地址，按偏移读写。

    对齐校验在这一层统一强制（两个后端共同的高层入口）。
    """

    def __init__(self, backend: RegBackend, base: int):
        self.backend = backend
        self.base = base

    def read(self, offset: int) -> int:
        if offset % 4:
            raise ValueError("偏移必须 4 字节对齐")
        return self.backend.read32(self.base, offset)

    def write(self, offset: int, value: int):
        if offset % 4:
            raise ValueError("偏移必须 4 字节对齐")
        self.backend.write32(self.base, offset, value)

# ZCU102 EdgeLLM bare-metal port - work report

Date: 2026-12-07. Task: adapt the KV260 `kv260_sdk.c` application to the
ZCU102 EdgeLLM BD, provide the linker/BSP adaptation, and build the ELF if the
toolchain allows. No board access; no tok/s claims; cloned repo untouched.

> Paths below refer to the original workspace `F:\FPGA\build\tmp\edgellm\zcu102_app`.
> The tracked source tree now lives at `F:\FPGA\edgellm\zcu102_app`; build outputs
> stay under `build/`. The evidence is otherwise unchanged.

## Result

| Item | Status |
| --- | --- |
| `zcu102_sdk.c` (ZCU102 adaptation) | done |
| `lscript.ld` for 1.9 GB low-DDR BSS + high-DDR reservation | done, layout checked |
| Vitis 2026.1.1 platform/BSP/FSBL/PMUFW | **done** (`APP_BUILD` / `PLATFORM_SETUP` OK) |
| ELF build | **done**, 673,672 B |
| `BOOT.bin` | **done**, 27,002,824 B |
| SD layout / boot switch / console | documented from XSA + repo board notes |

Completed on 2026-12-08 with Vitis Unified 2026.1.1 at
`G:\BaiduNetdiskDownload\2026.1.1`. The earlier block below is retained as
history; it is no longer the current state.

Root cause of the build block (evidence in `logs/server_dbg.out`):

```
java.lang.RuntimeException: Failed to copy sw directories
java.io.FileNotFoundException: Directory
  'E:\Vivado\2026.1\Vitis\data\emulation\platforms\zynqmp\sw\a53_linux\qemu'
  does not exist.
  at com.xilinx.rigel.services.platform.PlatformServiceUtils.copyDirectories
  at ...PlatformService.postProcessComponent
  at ...PlatformService.createPlatform
```

and `E:\Vivado\2026.1` contains **no** `aarch64-none-elf-gcc` (only
`gnu\microblaze`, `gnu\riscv`). So this Vitis install has the HLS/accelerated
components but not the embedded components.

## Files created

All under `F:\FPGA\build\tmp\edgellm\zcu102_app\` (`build/` is gitignored):

| File | Bytes | Notes |
| --- | --- | --- |
| `src/zcu102_sdk.c` | 20,309 | KV260 logic; ZCU102 UART/SD/address notes; high-DDR probe |
| `src/lscript.ld` | 7,825 | A53 template; `psu_ddr_1_MEM_0` reserved only; `ASSERT(_end <= 0x800000000)` |
| `scripts/create_platform.py` | 3,391 | platform + domain + xilffs + build |
| `scripts/create_app.py` | 2,862 | app component + source/lscript import + build |
| `scripts/make_boot_bin.ps1` | 1,687 | BIF generation + bootgen |
| `bif/BOOT.bif` | 215 | FSBL + PMUFW + PL bit + app ELF |
| `README.md` | 7,979 | build/boot instructions |
| `checks/stubs/*.h` | 8 files | BSP-accurate stubs for the host compile check |

Evidence kept: `logs/*.log`, `logs/server_dbg.out`, `checks/out/*`
(`syntax.log`, `zcu102_sdk.o`, `layout.map`, `link.log`, `lscript_host.ld`).

## Source changes versus `kv260_sdk.c`

Kept exactly: `EDGELLM_BASE_ADDR 0x1000000000`, register offsets
(`0x00/0x04/0x0c/0x80/0xC0`), model file names and sizes
(`first_bank`/`second_bank`), `region_1 = 0x800000000`, tokenizer, prompt loop,
`MAX_DECODE_LEN`, `NUM_TURN`, FATFS drive `0:`.

Changed:

1. `#include <string.h>` (`strcmp` was implicitly declared; GCC 14+ errors).
2. `region_1` is `(u64 *)0x800000000ULL` with a named `REGION_1_ADDR` macro;
   same address/type semantics.
3. `region_0` keeps the KV260 declaration (plain `.bss`, 8 KiB aligned). A
   custom section was tried and rejected: GCC emits it as PROGBITS, which
   produced a 1.9 GB object/ELF. `.bss` stays NOBITS.
4. Added a 64-word write/read probe at `0x800000000` before the 2 GiB read,
   plus startup prints of `region_0`/`region_1` addresses. Protects the
   high-DDR mapping assumption (`DDR_1_SIZE`) at bring-up.
5. `free_tokenizer()` is a no-op: vocab strings point into `vocab_space`, so
   the KV260 `free(t->vocab[i])` was invalid. `free()` of a static pointer
   after an error path was removed with it.
6. Comments document UART0/SD1 and the 2 GiB + 2 GiB DDR split.

No control-protocol or algorithmic change.

## Commands run

| # | Command | Exit | Result |
| --- | --- | --- | --- |
| 1 | `Expand-Archive edgellm_bd.xsa` | 0 | first XSA had no `.hwh` |
| 2 | same on second export (1,081,664 B) | 0 | `edgellm_bd.hwh` + `psu_init*` present |
| 3 | `vitis -s scripts/create_platform.py` (4 variants, fresh workspaces) | 0 (marker `PLATFORM_SETUP_FAILED`) | fails in `populateResources`, see above |
| 4 | server started manually, same create | - | Java stack trace captured |
| 5 | `uv run ... python -m py_compile scripts/*.py` | 0 | both scripts compile |
| 6 | `gcc -fsyntax-only -Wall -I checks/stubs src/zcu102_sdk.c` | 0 | 0 errors; 3 `printf` format warnings that are host-LLP64 artifacts (`u64` = `unsigned long` on AArch64 LP64) |
| 7 | `gcc -c -O2 -fno-common ... -o checks/out/zcu102_sdk.o` | 0 | 10,586 B, `region_0` is NOBITS |
| 8 | host link with `lscript.ld` (region names shortened for this binutils) | 1 | PE target cannot hold the addresses; map still produced |
| 9 | `bootgen -arch zynqmp -image <BIF> -o BOOT.bin -w on` | 0 | "Bootimage generated successfully" (28,384,240 B) with stand-in partitions |
| 10 | `git -C build/tmp/repos/llama-fpga status --porcelain` | 0 | empty: reference repo untouched |

Layout check (from `checks/out/layout.map`):

```
.text   0x0000000000000000
.data   0x0000000000006040
.bss    0x0000000000008000  size 0x723C4000
        region_0 = 0x118000
        __bss_end__ = 0x723CC000
```

`0x723CC000 < 0x80000000` leaves ~220 MiB for text/data/BSP objects, heap and
stacks. Heap/stack addresses in the host map are not trustworthy: the PE
linker does not advance the region cursor past a NOBITS output section. ELF
linkers do, so the real Vitis link places `.heap`/`.stack` after `.bss`.

## Resolved blockers and build evidence

All three earlier blockers are resolved:

1. **Vitis Embedded missing** -> Vitis Unified 2026.1.1 is available at
   `G:\BaiduNetdiskDownload\2026.1.1`; `scripts\vitis_app_env.bat` selects it.
2. **No EdgeLLM bitstream** -> routed 300 MHz bitstream at
   `F:\FPGA\build\export\edgellm_300mhz.bit` (26,510,998 B, MD5
   `b7b05da7108163015843013bc633415c`).
3. **No AArch64 toolchain** -> `aarch64-none-elf-gcc.exe` is present in the
   G: Vitis tree.

Build evidence:

```text
platform: PLATFORM_SETUP_OK
FSBL log: 246/246, Successfully built BSP
PMUFW log: 212/212
app: APP_BUILD_OK
ELF: F:\FPGA\build\tmp\edgellm\zcu102_app\ws\zcu102_edgellm_app\build\zcu102_edgellm_app.elf
    673,672 B; text 189,968; data 3,408; bss 1,916,582,592
BOOT.bin: F:\FPGA\build\tmp\edgellm\zcu102_app\out\BOOT.bin
    27,002,824 B, MD5 b4cf577b432318eecee858242f22ba2f
```

Reproduce:

```bat
call F:\FPGA\scripts\vitis_app_env.bat
set ZCU102_WS=F:/FPGA/build/tmp/edgellm/zcu102_app/ws
vitis -s F:\FPGA\build\tmp\edgellm\zcu102_app\scripts\create_platform.py
vitis -s F:\FPGA\build\tmp\edgellm\zcu102_app\scripts\create_app.py
```

Then:

```powershell
pwsh -File F:\FPGA\build\tmp\edgellm\zcu102_app\scripts\make_boot_bin.ps1 `
  -Elf F:\FPGA\build\tmp\edgellm\zcu102_app\ws\zcu102_edgellm_app\build\zcu102_edgellm_app.elf `
  -Bit F:\FPGA\build\export\edgellm_300mhz.bit
```

Note: `create_app.py` needs exclusive access to `ws`. Stop stale Vitis
`java` servers and remove `ws\_ide\.wsdata\.lock` before rerunning.

## Risks / follow-ups

- **FSBL/PMUFW provenance (resolved).** `make_boot_bin.ps1` now defaults to
  `ws\zcu102_edgellm\export\zcu102_edgellm\sw\boot\fsbl.elf` and `pmufw.elf`,
  both generated from `edgellm_bd.xsa`. Boot components from other platforms or
  older experiments are not used for this image.
- **High DDR assumption.** The app requires the full 2 GiB at `0x8_0000_0000`
  (llama0.bin is 1.965 GiB). A board with a different SODIMM still reports
  4 GiB, but only the dynamic-SPD FSBL path guarantees the full range is
  trained; keep `PSU_DYNAMIC_DDR_CONFIG_EN=1`.
- **FATFS read size.** Single `f_read` of 2.01 GiB relies on 32-bit FSIZE_t
  (non-exFAT) staying below 4 GiB. Both files satisfy that. If exFAT is ever
  enabled, recheck `use_lfn`/sector sizes.
- **Boot time.** The FSBL zeroes the 1.79 GiB BSS. Expect a visible delay
  before `Hello World`; that is not a hang.
- **Bitstream clock.** `clk_wiz_0` produces 300 MHz from a 100 MHz PL0 ref.
  The FSBL must program PL0 to 100 MHz (the XSA says 100); do not reuse an
  FSBL built for a different PL0 frequency.
- **Thin 300 MHz timing.** Routed WNS is **+0.053 ns** and WHS **+0.010 ns**.
  Board stability is unverified; use 290/280 MHz variants if 300 MHz fails,
  rather than increasing frequency.

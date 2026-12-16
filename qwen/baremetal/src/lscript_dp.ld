/******************************************************************************
 * lscript_dp.ld - Qwen3-8B EdgeLLM datapath PS application
 *
 * Target : psu_cortexa53_0 (AArch64, standalone BSP, XCZU9EG)
 *
 * The two packed model images live in two different ZynqMP DDR banks; the PS
 * and the PL both use the same 40-bit physical addresses (identity mapping):
 *
 *   core 0 : PS/PL 0x0_0000_0000 .. 0x0_7926_EFFF (2,032,594,944 B, DDR_LOW)
 *   core 1 : PS/PL 0x8_0000_0000 .. 0x8_7926_EFFF (2,032,594,944 B, DDR_HIGH)
 *
 * The PL masters are 40 bits wide and the BD maps M00/M01 identity to
 * HP0_DDR_LOW / HP2_DDR_HIGH; there is no 32-bit PL window or BD offset.
 *   free   : PS 0x0_7927_0000  .. 0x0_7FEF_FFFF   (113,836,032 B, DDR_LOW)
 *
 * All sections of this application go into that free low-DDR window, directly
 * above core 0's image.  The base is 64 KiB aligned so GNU ld cannot round the
 * first LOAD segment down into core 0's tail.
 *
 * Memory budget (the 16 MiB cap below is enforced), measured 2026-12-11:
 *
 *   .text .rodata .data .init* .mmu_tbl*      220 KiB (text=150,648, data=2,928)
 *   .bss  tokenizer blob (6 MiB cap) + misc    6.03 MiB (6,319,936)
 *   heap                                       1 MiB (1,048,576)
 *   stack (EL3+EL2+EL1+EL0)                    1 MiB (1,052,672)
 *   ------------------------------------------------------------------
 *   _end - base                              8,581,056 B = 0x82EFC0
 *
 * The previous base 0xF24D_E000/0xF260_0000 assumed one contiguous 4 GiB DDR
 * aperture.  The hardware does not have one: 0x8000_0000..0xBFFF_FFFF is the
 * PL aperture and 0xF000_0000..0xF7FF_FFFF is unassigned, so that window was
 * never backed by memory.  See qwen/baremetal/docs/ddr-map.md section 6.
 *
 * Derived from the Xilinx Cortex-A53 standalone linker template.
 ******************************************************************************/

_STACK_SIZE = DEFINED(_STACK_SIZE) ? _STACK_SIZE : 0x100000;   /* 1 MiB */
_HEAP_SIZE  = DEFINED(_HEAP_SIZE)  ? _HEAP_SIZE  : 0x100000;   /* 1 MiB */

_EL0_STACK_SIZE = DEFINED(_EL0_STACK_SIZE) ? _EL0_STACK_SIZE : 1024;
_EL1_STACK_SIZE = DEFINED(_EL1_STACK_SIZE) ? _EL1_STACK_SIZE : 2048;
_EL2_STACK_SIZE = DEFINED(_EL2_STACK_SIZE) ? _EL2_STACK_SIZE : 1024;

_QWEN_CODE_BASE = DEFINED(_QWEN_CODE_BASE) ? _QWEN_CODE_BASE : 0x79270000;
_QWEN_CODE_LEN  = 0x01000000;   /* 16 MiB, far below the 108,593,152 B free */

MEMORY
{
   qwen_ddr_free : ORIGIN = _QWEN_CODE_BASE, LENGTH = _QWEN_CODE_LEN
   psu_ocm_ram_0_MEM_0     : ORIGIN = 0xFFFC0000, LENGTH = 0x00040000
   psu_qspi_linear_0_MEM_0 : ORIGIN = 0xC0000000, LENGTH = 0x02000000
}

ENTRY(_vector_table)

SECTIONS
{
.vectors : {
   KEEP (*(.vectors))
} > qwen_ddr_free

.boot : {
   *(.boot)
} > qwen_ddr_free

.text : {
   *(.text)
   *(.text.*)
   *(.gnu.linkonce.t.*)
   *(.plt)
   *(.gnu_warning)
   *(.gcc_execpt_table)
   *(.glue_7)
   *(.glue_7t)
   *(.ARM.extab)
   *(.gnu.linkonce.armextab.*)
} > qwen_ddr_free

.init (ALIGN(64)) : {
   KEEP (*(.init))
} > qwen_ddr_free

.fini (ALIGN(64)) : {
   KEEP (*(.fini))
} > qwen_ddr_free

.note.gnu.build-id : {
   KEEP (*(.note.gnu.build-id))
} > qwen_ddr_free

.rodata : {
   . = ALIGN(64);
   __rodata_start = .;
   *(.rodata)
   *(.rodata.*)
   *(.gnu.linkonce.r.*)
   __rodata_end = .;
} > qwen_ddr_free

.rodata1 : {
   . = ALIGN(64);
   __rodata1_start = .;
   *(.rodata1)
   *(.rodata1.*)
   __rodata1_end = .;
} > qwen_ddr_free

.sdata2 : {
   . = ALIGN(64);
   __sdata2_start = .;
   *(.sdata2)
   *(.sdata2.*)
   *(.gnu.linkonce.s2.*)
   __sdata2_end = .;
} > qwen_ddr_free

.sbss2 : {
   . = ALIGN(64);
   __sbss2_start = .;
   *(.sbss2)
   *(.sbss2.*)
   *(.gnu.linkonce.sb2.*)
   __sbss2_end = .;
} > qwen_ddr_free

.data : {
   . = ALIGN(64);
   __data_start = .;
   *(.data)
   *(.data.*)
   *(.gnu.linkonce.d.*)
   *(.jcr)
   *(.got)
   *(.got.plt)
   __data_end = .;
} > qwen_ddr_free

.data1 : {
   . = ALIGN(64);
   __data1_start = .;
   *(.data1)
   *(.data1.*)
   __data1_end = .;
} > qwen_ddr_free

.got : {
   *(.got)
} > qwen_ddr_free

.got1 : {
   *(.got1)
} > qwen_ddr_free

.got2 : {
   *(.got2)
} > qwen_ddr_free

.ctors : {
   . = ALIGN(64);
   __CTOR_LIST__ = .;
   ___CTORS_LIST___ = .;
   KEEP (*crtbegin.o(.ctors))
   KEEP (*(EXCLUDE_FILE(*crtend.o) .ctors))
   KEEP (*(SORT(.ctors.*)))
   KEEP (*(.ctors))
   __CTOR_END__ = .;
   ___CTORS_END___ = .;
} > qwen_ddr_free

.dtors : {
   . = ALIGN(64);
   __DTOR_LIST__ = .;
   ___DTORS_LIST___ = .;
   KEEP (*crtbegin.o(.dtors))
   KEEP (*(EXCLUDE_FILE(*crtend.o) .dtors))
   KEEP (*(SORT(.dtors.*)))
   KEEP (*(.dtors))
   __DTOR_END__ = .;
   ___DTORS_END___ = .;
} > qwen_ddr_free

.fixup : {
   __fixup_start = .;
   *(.fixup)
   __fixup_end = .;
} > qwen_ddr_free

.eh_frame : {
   *(.eh_frame)
} > qwen_ddr_free

.eh_framehdr : {
   __eh_framehdr_start = .;
   *(.eh_framehdr)
   __eh_framehdr_end = .;
} > qwen_ddr_free

.gcc_except_table : {
   *(.gcc_except_table)
} > qwen_ddr_free

.mmu_tbl0 (ALIGN(4096)) : {
   __mmu_tbl0_start = .;
   *(.mmu_tbl0)
   __mmu_tbl0_end = .;
} > qwen_ddr_free

.mmu_tbl1 (ALIGN(4096)) : {
   __mmu_tbl1_start = .;
   *(.mmu_tbl1)
   __mmu_tbl1_end = .;
} > qwen_ddr_free

.mmu_tbl2 (ALIGN(4096)) : {
   __mmu_tbl2_start = .;
   *(.mmu_tbl2)
   __mmu_tbl2_end = .;
} > qwen_ddr_free

.ARM.exidx : {
   __exidx_start = .;
   *(.ARM.exidx*)
   *(.gnu.linkonce.armexidix.*.*)
   __exidx_end = .;
} > qwen_ddr_free

.preinit_array : {
   . = ALIGN(64);
   __preinit_array_start = .;
   KEEP (*(SORT(.preinit_array.*)))
   KEEP (*(.preinit_array))
   __preinit_array_end = .;
} > qwen_ddr_free

.init_array : {
   . = ALIGN(64);
   __init_array_start = .;
   KEEP (*(SORT(.init_array.*)))
   KEEP (*(.init_array))
   __init_array_end = .;
} > qwen_ddr_free

.fini_array : {
   . = ALIGN(64);
   __fini_array_start = .;
   KEEP (*(SORT(.fini_array.*)))
   KEEP (*(.fini_array))
   __fini_array_end = .;
} > qwen_ddr_free

.ARM.attributes : {
   __ARM.attributes_start = .;
   *(.ARM.attributes)
   __ARM.attributes_end = .;
} > qwen_ddr_free

.sdata : {
   . = ALIGN(64);
   __sdata_start = .;
   *(.sdata)
   *(.sdata.*)
   *(.gnu.linkonce.s.*)
   __sdata_end = .;
} > qwen_ddr_free

.sbss (NOLOAD) : {
   . = ALIGN(64);
   __sbss_start = .;
   *(.sbss)
   *(.sbss.*)
   *(.gnu.linkonce.sb.*)
   . = ALIGN(64);
   __sbss_end = .;
} > qwen_ddr_free

.tdata : {
   . = ALIGN(64);
   __tdata_start = .;
   *(.tdata)
   *(.tdata.*)
   *(.gnu.linkonce.td.*)
   __tdata_end = .;
} > qwen_ddr_free

.tbss : {
   . = ALIGN(64);
   __tbss_start = .;
   *(.tbss)
   *(.tbss.*)
   *(.gnu.linkonce.tb.*)
   __tbss_end = .;
} > qwen_ddr_free

.bss (NOLOAD) : {
   . = ALIGN(64);
   __bss_start__ = .;
   *(.bss)
   *(.bss.*)
   *(.gnu.linkonce.b.*)
   *(COMMON)
   . = ALIGN(64);
   __bss_end__ = .;
} > qwen_ddr_free

_SDA_BASE_ = __sdata_start + ((__sbss_end - __sdata_start) / 2 );
_SDA2_BASE_ = __sdata2_start + ((__sbss2_end - __sdata2_start) / 2 );

.heap (NOLOAD) : {
   . = ALIGN(64);
   _heap = .;
   HeapBase = .;
   _heap_start = .;
   . += _HEAP_SIZE;
   _heap_end = .;
   HeapLimit = .;
} > qwen_ddr_free

.comment : {
   *(.comment)
} > qwen_ddr_free

.stack (NOLOAD) : {
   . = ALIGN(64);
   _el3_stack_end = .;
   . += _STACK_SIZE;
   __el3_stack = .;
   _el2_stack_end = .;
   . += _EL2_STACK_SIZE;
   . = ALIGN(64);
   __el2_stack = .;
   _el1_stack_end = .;
   . += _EL1_STACK_SIZE;
   . = ALIGN(64);
   __el1_stack = .;
   _el0_stack_end = .;
   . += _EL0_STACK_SIZE;
   . = ALIGN(64);
   __el0_stack = .;
} > qwen_ddr_free

_end = .;

ASSERT(_end <= _QWEN_CODE_BASE + _QWEN_CODE_LEN,
       "PS image overflow: code+data+bss+heap+stack exceed the 16 MiB window")
ASSERT(_QWEN_CODE_BASE + _QWEN_CODE_LEN <= 0x100000000,
       "PS image window crosses 4 GiB")
}

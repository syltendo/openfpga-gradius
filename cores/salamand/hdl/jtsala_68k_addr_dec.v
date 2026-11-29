/*

FPGA compatible core of arcade hardware by LMN-san, OScherler, Raki.

This core is available for hardware compatible with MiSTer.
Other FPGA systems may be supported by the time you read this.
This work is not mantained by the MiSTer project. Please contact the
core authors for issues and updates.

(c) LMN-san, OScherler, Raki 2020–2026.
// SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
// JTCORES project edits: 2026-11-08.

The authors do not endorse or participate in illegal distribution
of copyrighted material. This work can be used with legally
obtained ROM dumps of games or with homebrew software for
the arcade platform.

This file license is GNU GPLv3.
You can read the whole license file at http://www.gnu.org/licenses/

*/

//================================================================================
//  68000 CPU Address Decoder -- Salamander (GX587 board)
//
//  Decode follows Salamander_cpu.v of the MiSTer Salamander core: /AS and
//  A23 gate the decode, A22/A21 are don't care on the PCB, so every region
//  mirrors every 2 MB in the space below 0x800000. Byte addresses:
//
//    prog_cs_n    0x000000-0x01FFFF   program ROM (128 KB)
//    data_cs_n    0x040000-0x07FFFF   data/mask ROM (256 KB)
//    workram_cs_n 0x080000-0x087FFF   work RAM (32 KB)
//    palram_cs_n  0x090000-0x091FFF   palette RAM
//    syscfg_cs    0x0A0000-0x0AFFFF   outlatch (even byte) / intlatch (odd)
//    io0_cs       0x0C0000-0x0C1FFF   sound latch write / DIPSW1 read
//    io1_cs       0x0C2000-0x0C3FFF   IN0 / IN1 / IN2 / DIPSW2 reads
//    vramcs1      0x100000-0x101FFF   video RAM  (VCS1_n)
//    vramcs2      0x102000-0x103FFF   color RAM  (VCS2_n)
//    chara        0x120000-0x12FFFF   char RAM   (CHACS_n)
//    objram       0x180000-0x180FFF   object RAM (OBJRAM_n)
//    vzure        0x190000-0x190FFF   scroll RAM (VZCS_n)
//
//  Video selects are active low, matching the video module's convention.
//================================================================================

`default_nettype none

module jtsala_68k_addr_dec(
    input        as_n,
    input [23:1] cpu_addr,

    output       prog_cs_n,
    output       data_cs_n,
    output       workram_cs_n,
    output       palram_cs_n,
    output       syscfg_cs,
    output       io0_cs,
    output       io1_cs,
    output       chara,
    output       vzure,
    output       vramcs1,
    output       vramcs2,
    output       objram
);

wire dec_en = ~as_n & ~cpu_addr[23];

assign prog_cs_n    = ~( dec_en & ( cpu_addr[20:17] == 4'b0000 ) );
assign data_cs_n    = ~( dec_en & ( cpu_addr[20:18] == 3'b001  ) );
assign workram_cs_n = ~( dec_en & ( cpu_addr[20:16] == 5'b01000 ) );
assign palram_cs_n  = ~( dec_en & ( cpu_addr[20:16] == 5'b01001 ) );
assign syscfg_cs    =  ( dec_en & ( cpu_addr[20:16] == 5'b01010 ) );
assign io0_cs       =  ( dec_en & ( cpu_addr[20:16] == 5'b01100 ) & ~cpu_addr[13] );
assign io1_cs       =  ( dec_en & ( cpu_addr[20:16] == 5'b01100 ) &  cpu_addr[13] );
assign vramcs1      = ~( dec_en & ( cpu_addr[20:16] == 5'b10000 ) & ~cpu_addr[13] );
assign vramcs2      = ~( dec_en & ( cpu_addr[20:16] == 5'b10000 ) &  cpu_addr[13] );
assign chara        = ~( dec_en & ( cpu_addr[20:16] == 5'b10010 ) );
assign objram       = ~( dec_en & ( cpu_addr[20:16] == 5'b11000 ) );
assign vzure        = ~( dec_en & ( cpu_addr[20:16] == 5'b11001 ) );

endmodule

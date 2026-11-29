// SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
// SPDX-License-Identifier: GPL-3.0-only
// Palette RAM CPU byte-lane adapter -- Salamander (GX587 board).
//
// The palette holds 2048 entries of 15 bits, stored as two bytes per
// entry. The 68000 reaches one byte at a time on its low data lane (MAME
// maps the palette device with umask16(0x00ff)): the even word of each
// pair carries the entry's high byte, the odd word the low byte. This
// adapter maps those byte accesses onto the 16-bit pal BRAM declared in
// mem.yaml: entry index = cpu_addr[12:2], byte lane chosen by
// cpu_addr[1]. The read-data byte mux lives in jtsala_main.
`default_nettype none

module jtsala_palram_if(
    input      [12:1] cpu_addr,
    input      [15:0] cpu_din,
    input             cs_n,
    input             rnw,
    input             lds_n,
    output     [11:1] pal_addr,
    output     [15:0] pal_din,
    output     [ 1:0] pal_we
);

wire wr     = &{ ~cs_n, ~rnw, ~lds_n };
wire hi_sel = ~cpu_addr[1];   // even word: high byte of the palette entry

assign pal_addr = cpu_addr[12:2];
assign pal_din  = hi_sel ? { cpu_din[7:0], 8'h00 } : { 8'h00, cpu_din[7:0] };
assign pal_we   = hi_sel ? { wr, 1'b0 } : { 1'b0, wr };

endmodule

`default_nettype wire

/* SPDX-License-Identifier: GPL-3.0-or-later */

// Small memories forced to MLAB instead of M10K blocks.
// The JP board mode (Japanese Gradius ROM version) needs the M10K
// budget for its program/addon/shared RAMs; these shallow memories
// (wave PROMs, volume tables, object table) fit MLABs fine.
// Interfaces and timing match jtframe_prom / jtframe_ram as used
// in this core (cen tied or read-enable, registered read).

// jtframe_prom equivalent, synchronous read.
module jtnemsis_prom_mlab #(parameter
    DW = 8,
    AW = 8,
    SIMHEX = "",
    SYNHEX = ""
)(
    input   clk,
    input   cen,
    input   [DW-1:0] data,
    input   [AW-1:0] rd_addr,
    input   [AW-1:0] wr_addr,
    input   we,
    output reg [DW-1:0] q
);

(* ramstyle = "MLAB, no_rw_check" *) reg [DW-1:0] mem[0:(2**AW)-1];

initial begin
`ifdef SIMULATION
    if( SIMHEX != "" ) $readmemh(SIMHEX, mem);
`else
    if( SYNHEX != "" ) $readmemh(SYNHEX, mem);
`endif
end

// No clock enable for writing, to allow correct operation during
// SPI downloading (same as jtframe_prom).
always @(posedge clk) begin
    if( cen ) q <= mem[rd_addr];
    if( we ) mem[wr_addr] <= data;
end

endmodule

// jtframe_ram equivalent for the object-table use (single address
// port, cen tied high there, registered read).
module jtnemsis_ram_mlab #(parameter
    DW = 8,
    AW = 11
)(
    input   clk,
    input   cen,
    input   [DW-1:0] data,
    input   [AW-1:0] addr,
    input   we,
    output reg [DW-1:0] q
);

(* ramstyle = "MLAB, no_rw_check" *) reg [DW-1:0] mem[0:(2**AW)-1];

always @(posedge clk) begin
    if( cen ) begin
        q <= mem[addr];
        if( we ) mem[addr] <= data;
    end
end

endmodule

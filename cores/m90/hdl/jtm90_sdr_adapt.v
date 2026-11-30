/* SPDX-License-Identifier: GPL-3.0-or-later
   Adapter between the M90 core's SDRAM read ports (Martin Donlon's
   MiSTer core) and a jtframe SDRAM bus.

   The M90 side raises req (a pulse from ga25_sdram, a level from
   rom_cache) with a byte address; the adapter issues one jtframe bus
   read, then pulses rdy for one cycle with the data. The chain is
   kept transparent: the 64-bit word returned holds the byte at the
   requested address in bits [7:0]. For 32-bit requests (sdr_64bit=0)
   the addressed 32-bit half, selected by addr[2], is returned in
   bits [31:0] (and duplicated in the upper half), which is what
   ga25_sdram consumes. */

module jtm90_sdr_adapt #(
    parameter AW = 16              // jtframe bus word-address width
)(
    input            clk,
    input            rst,
    // M90 side
    input     [24:0] sdr_addr,
    output reg[63:0] sdr_dout,
    input            sdr_req,
    output reg       sdr_rdy,
    input            sdr_64bit,
    input     [24:0] base,         // region base address to subtract
    // jtframe bus side
    output reg       bus_cs,
    output    [AW-1:0] bus_addr,
    input     [63:0] bus_data,
    input            bus_ok
);

reg  [24:0] rel_addr;
reg         is32;
reg  [ 1:0] state;

assign bus_addr = rel_addr[AW+2:3];

localparam IDLE=2'd0, READ=2'd1, DONE=2'd2;

always @(posedge clk) begin
    if (rst) begin
        state   <= IDLE;
        bus_cs  <= 0;
        sdr_rdy <= 0;
    end else begin
        sdr_rdy <= 0;
        case (state)
            IDLE: begin
                bus_cs <= 0;
                if (sdr_req) begin
                    rel_addr <= sdr_addr - base;
                    is32     <= ~sdr_64bit;
                    bus_cs   <= 1;
                    state    <= READ;
                end
            end
            READ: begin
                if (bus_ok) begin
                    if (is32)
                        sdr_dout <= rel_addr[2] ? {bus_data[31:0], bus_data[63:32]}
                                                : {bus_data[63:32], bus_data[31:0]};
                    else
                        sdr_dout <= bus_data;
                    bus_cs  <= 0;
                    sdr_rdy <= 1;
                    state   <= DONE;
                end
            end
            DONE: begin
                if (~sdr_req) state <= IDLE;
            end
            default: state <= IDLE;
        endcase
    end
end

endmodule

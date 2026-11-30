/* SPDX-License-Identifier: GPL-3.0-or-later
   Byte-wide, always-current reader for the M90 sample ROM, backed by
   an SDRAM bank through jtm90_sdr_adapt. The sound core changes the
   sample address at most every few hundred clocks (sample playback
   runs at ~7.8 kHz, and Z80 port accesses are tens of clocks apart),
   so a one-entry prefetch cache is transparent: after an address
   change the new byte lands within ~20 clocks and is then held. */

module jtm90_smp_reader(
    input             clk,
    input             rst,
    input      [16:0] addr,       // byte address wanted
    output reg [ 7:0] data,       // byte at addr
    // Donlon-style SDRAM request port (to jtm90_sdr_adapt)
    output     [24:0] sdr_addr,
    input      [63:0] sdr_data,
    output reg        sdr_req,
    input             sdr_rdy,
    output            sdr_64bit
);

assign sdr_64bit = 1'b1;
assign sdr_addr  = { 8'b0, req_addr };

reg  [16:0] req_addr;
reg  [16:0] fetched_addr;
reg  [ 2:0] lane;
reg         busy;

always @(posedge clk) begin
    if (rst) begin
        busy         <= 1'b0;
        sdr_req      <= 1'b0;
        data         <= 8'd0;
        req_addr     <= 17'd0;
        fetched_addr <= 17'h1ffff;
    end else if (sdr_rdy) begin
        busy         <= 1'b0;
        sdr_req      <= 1'b0;
        data         <= sdr_data[lane*8 +: 8];
        fetched_addr <= req_addr;
    end else if (!busy && addr != fetched_addr) begin
        busy     <= 1'b1;
        sdr_req  <= 1'b1;
        req_addr <= addr;
        lane     <= addr[2:0];
    end
end

endmodule

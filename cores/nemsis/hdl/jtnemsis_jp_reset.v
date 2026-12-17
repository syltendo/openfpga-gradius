/*

FPGA compatible core of arcade hardware by LMN-san, OScherler, Raki.

(c) LMN-san, OScherler, Raki 2020-2026.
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
//  JP board reset sequencing (Gradius Pocket addition)
//================================================================================
//
// A DIP/setting change only pulses the shell reset for a few dozen
// cycles, and every RAM keeps its contents. On the Nemesis board
// that is fine, but the JP board boots through the GX400 BIOS: it
// copies the game into program RAM chunk by chunk, uploads the
// sound data into the RAM shared with the Z80, and at the end of
// the loading countdown checks the Z80 self-test results in that
// shared RAM, restarting the whole load if they are not as
// expected. On hardware a warm reset left the countdown looping
// with no music, while a cold launch worked: the short pulse does
// not reproduce the cold-boot conditions the BIOS/sound handshake
// expects (stale shared RAM, CPUs and clock-enable/SDRAM state
// released at an arbitrary phase).
//
// In JP mode, stretch the internal reset to ~10ms after the shell
// reset falls and clear the sound shared RAM while it is held, so
// a warm reset releases both CPUs together into the same state as
// a cold launch. Nemesis mode passes the shell reset through
// unchanged and its sound RAM is not touched.

`default_nettype none

module jtnemsis_jp_reset(
    input         clk,
    input         rst,        // shell reset, short pulse on DIP change
    input         jp_mode,
    output        rst_int,    // reset for main/sound/video boards
    // Shared RAM clear engine, muxed over the Z80-side port in the
    // game shell while the JP reset is held (Z80 is in reset then)
    output        sram_clr,
    output [13:0] sram_clr_addr
);

reg [18:0] stretch_cnt = 19'd0;
reg        stretch     = 1'b0;
reg [13:0] clr_addr    = 14'd0;

assign rst_int       = rst | (jp_mode & stretch);
assign sram_clr      = jp_mode & rst_int;
assign sram_clr_addr = clr_addr;

always @(posedge clk) begin
    if( rst ) begin
        stretch_cnt <= 19'h7ffff;
        stretch     <= 1'b1;
    end else if( stretch ) begin
        if( stretch_cnt == 19'd0 )
            stretch <= 1'b0;
        else
            stretch_cnt <= stretch_cnt - 19'd1;
    end
    if( sram_clr )
        clr_addr <= clr_addr + 14'd1;
end

endmodule

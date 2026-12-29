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
//
// Cold launch sequencing in JP mode. The shell's settings word
// starts as an all-ones sentinel and PocketOS writes the composed
// Core Settings word after the core starts; the shell pulses the
// game reset whenever that word changes (jtframe_pocket_cfg
// dipsw_rst). Holding the JP launch until the first composed word
// is stable keeps that write from rebooting the board mid-boot.
// (Syl's double countdown, 2026-12-28, turned out to be the BIOS
// restarting the load after a failed Z80 self-test -- the GX400
// shared-RAM bus arbitration was not implemented; see
// snd_halt_req in jtnemsis_main.v. This hold is belt-and-braces
// for the settings write itself.) So in JP mode
// hold the internal reset from power-on until the first composed
// settings word has arrived and stayed stable for ~85ms (the
// stability wait also absorbs a composition delivered as several
// clustered writes, each of which would otherwise reboot the
// game). The composed word can never be all ones (see the
// Service Mode bit below), so the sentinel is an unambiguous
// "not written yet" marker. A
// five-second timeout after the shell reset falls bounds the
// hold if no settings word ever arrives; the game then boots on
// the sentinel exactly as before. The hold is one-shot: warm
// resets (a settings change in the menu) already have a composed
// word and are not delayed. Nemesis mode is not held, so the US
// and World boards keep their exact previous boot timing.
//
// Quality-of-life settings live on the status word since
// 2026-12-29, so the DIP word carries only the authentic
// switches and a QoL change never pulses the shell reset.
// Start Stage/Loop and 2P Controls reboot to attract through
// the rst_qol input instead (watch in jtnemsis_game): it is
// ORed in after the settings-write swallow below, so it is
// never mistaken for a late PocketOS composition, and it gets
// the same JP stretch and shared-RAM clear as a DIP change.
// The composed DIP word can still never be all ones: the
// Service Mode field mask clears bit 10 and neither of its
// values sets it, so the sentinel stays unambiguous.

`default_nettype none

module jtnemsis_jp_reset #(
    // Cycles at the 49.152 MHz core clock; parameters so the
    // testbench can scale the waits down.
    parameter [27:0] DIP_WAIT_MAX   = 28'd245_760_000, // 5 s
    parameter [22:0] DIP_STABLE_MAX = 23'd4_194_304    // ~85 ms
)(
    input         clk,
    input         rst,        // shell reset, short pulse on DIP change
    input         jp_mode,
    input         dl_start,   // new ROM download begins
    input  [31:0] dipsw,      // composed Core Settings word
    input         rst_qol,    // Stage/Loop/2P reboot watch (status word)
    output        rst_int,    // reset for main/sound/video boards
    // Shared RAM clear engine, muxed over the Z80-side port in the
    // game shell while the JP reset is held (Z80 is in reset then)
    output        sram_clr,
    output [13:0] sram_clr_addr
);

reg [18:0] stretch_cnt = 19'd0;
reg        stretch     = 1'b0;
reg [13:0] clr_addr    = 14'd0;

// Cold-launch hold state. None of it is cleared by the shell
// reset: the hold must survive the download reset, and a warm
// reset must not re-arm it.
reg        dip_seen    = 1'b0;  // composed word seen (not sentinel)
reg        boot_done   = 1'b0;  // hold released once, never again
reg        dip_timeout = 1'b0;
reg [27:0] wait_cnt    = 28'd0;
reg [22:0] stable_cnt  = 23'd0;
reg [31:0] dipsw_d     = 32'hffff_ffff;

wire cold_hold = jp_mode & ~boot_done & ~dip_timeout;

// Swallow a settings-write reset pulse that lands during the JP
// loading countdown (~20s): the new word applies live, and a
// late or repeated PocketOS composition must not restart the
// countdown. A pulse is recognised by a dipsw change within the
// last ~83us; genuine resets do not coincide with one.
reg [30:0] guard_cnt = 31'd0;   // cycles since rst_int fell
reg [12:0] dip_age   = 13'h1fff; // cycles since last dipsw change
reg        swallow   = 1'b0;
reg        rst_d     = 1'b0;
wire       swallow_now = jp_mode & boot_done &
                         guard_cnt != 31'd0 &
                         guard_cnt < 31'd1_228_800_000 &
                         dip_age < 13'd4096;
wire       rst_eff   = (rst & ~swallow & ~swallow_now) | rst_qol;

assign rst_int       = rst_eff | cold_hold | (jp_mode & stretch);
assign sram_clr      = jp_mode & rst_int;
assign sram_clr_addr = clr_addr;

always @(posedge clk) begin
    dipsw_d <= dipsw;
    rst_d   <= rst;
    if( dl_start ) begin
        // Fresh download: re-arm the cold-launch hold. Without
        // this, a Nemesis launch (or an earlier JP launch) spends
        // the one-shot before jp_mode ever asserts.
        dip_seen    <= 1'b0;
        boot_done   <= 1'b0;
        dip_timeout <= 1'b0;
        stable_cnt  <= 23'd0;
        wait_cnt    <= 28'd0;
        swallow     <= 1'b0;
        guard_cnt   <= 31'd0;
    end else if( dipsw != 32'hffff_ffff )
        dip_seen <= 1'b1;

    // Settings-write reset swallow (see above). guard_cnt runs
    // from the fall of rst_int; the 25s window covers the whole
    // countdown. 25s at 49.152MHz = 1,228,800,000 cycles.
    if( dipsw != dipsw_d )
        dip_age <= 13'd0;
    else if( dip_age != 13'h1fff )
        dip_age <= dip_age + 13'd1;
    if( rst_int )
        guard_cnt <= 31'd0;
    else if( guard_cnt < 31'd1_228_800_000 )
        guard_cnt <= guard_cnt + 31'd1;
    if( !rst )
        swallow <= 1'b0;
    else if( rst & ~rst_d & swallow_now )
        swallow <= 1'b1;

    // Stability: count cycles since the last settings-word change
    // once a composed word has been seen. Reaching the limit
    // releases the hold for good.
    // Stability counting is gated by jp_mode: jp_mode only
    // asserts at the download tail (prom_we), so counting before
    // that spent the one-shot during the download and the hold
    // never engaged (Syl, 2026-12-28: double countdown persisted
    // with the first hold build). If the word arrived during the
    // download, counting starts at jp_mode assertion and release
    // is delayed ~85ms past download end, word guaranteed in.
    if( !jp_mode || dipsw != dipsw_d || !dip_seen )
        stable_cnt <= 23'd0;
    else if( stable_cnt < DIP_STABLE_MAX )
        stable_cnt <= stable_cnt + 23'd1;
    if( !dl_start && jp_mode && dip_seen && stable_cnt >= DIP_STABLE_MAX )
        boot_done <= 1'b1;

    // Timeout: only runs once the shell has released the game
    // (download finished), so a settings word arriving during the
    // download sets dip_seen and the hold never engages.
    if( rst_eff ) begin
        wait_cnt    <= 28'd0;
        dip_timeout <= 1'b0;
    end else if( cold_hold ) begin
        if( wait_cnt >= DIP_WAIT_MAX )
            dip_timeout <= 1'b1;
        else
            wait_cnt <= wait_cnt + 28'd1;
    end

    // Keep the stretch loaded while the cold-launch hold is up, so
    // releasing the hold still gets the full ~10ms stretch and
    // shared-RAM clear before both CPUs start together.
    if( rst_eff | cold_hold ) begin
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

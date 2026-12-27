/*

FPGA compatible core of arcade hardware by LMN-san, OScherler, Raki.

This core is available for hardware compatible with MiSTer.
Other FPGA systems may be supported by the time you read this.
This work is not mantained by the MiSTer project. Please contact the
core authors for issues and updates.

(c) LMN-san, OScherler, Raki 2020-2026.
SPDX-License-Identifier: GPL-3.0-only

The authors do not endorse or participate in illegal distribution
of copyrighted material. This work can be used with legally
obtained ROM dumps of games or with homebrew software for
the arcade platform.

This file license is GNU GPLv3.
You can read the whole license file at http://www.gnu.org/licenses/

*/

//================================================================================
//  Start Stage / Start Loop auto-start (Gradius Pocket addition,
//  fork-only, not upstream; Syl, 2026-12-27)
//
//  Changing Start Stage or Start Loop in Core Settings reboots
//  the game, which used to mean sitting through the boot test /
//  loading screen and the title, then coin+start by hand before
//  the chosen stage even began. Choosing a stage in the Pocket
//  menu already expresses the intent to play it now, so this
//  module plays the normal inputs for the player: after the
//  reboot it pulses Coin A (5 frames every 90) and Start 1P
//  (5 frames every 30, offset 15 frames after each coin pulse)
//  until the program itself starts a game -- the in-game flag
//  write of 1 that also arms the Start Stage substitution
//  (game_started). No program patch, so the boot ROM checksum
//  and the Japan loading countdown are untouched; the sequence
//  simply waits them out through the normal input path.
//
//  Why repeated coin pulses: the three versions become ready
//  for a credit at very different times (68000 simulation of
//  the real programs: Nemesis and Nemesis World accept a coin
//  from about frame 450 after reset release, Gradius Japan
//  only from about frame 1470, after its BIOS loading
//  countdown and RAM test; coin pulses before that are ignored
//  by the program, not latched). Pulsing every 90 frames lands
//  the first accepted coin within 90 frames of readiness on
//  every version, and the Start pulse 15 frames later starts
//  the game long before the next coin pulse, so exactly one
//  credit is spent at the default 1/1 coin setting. A coin
//  ratio needing several coins per credit (Coin A 2/1, 4/1...)
//  simply takes a few more pulses; Free Play starts on the
//  Start pulse alone. The sequence gives up at frame 2400
//  (40 s) and leaves the original title/attract for a manual
//  coin/start rather than spraying inputs forever.
//
//  Scope guards, following the Toaplan auto-start pattern:
//  - Only a Start Stage / Start Loop change triggers it. Cold
//    boot keeps the original boot/title/attract flow: the
//    pre-write DIP sentinel and the composed default word both
//    read stage 1 / loop 1 here, matching the power-on value
//    of prev, and Start Stage/Loop are non-persistent, so a
//    launch never looks like a change. Ordinary setting
//    changes reboot too but leave the watched field unchanged,
//    so they keep the original flow as well. Choosing stage 1
//    or loop 1 by changing the setting does trigger it: the
//    intent was expressed.
//  - The change is latched the moment the field moves, even
//    with the Pocket menu open or Service Mode on; en is only
//    evaluated afterwards. The sequence proper starts once a
//    reboot has been seen and released AND the Pocket menu is
//    closed, so the frame count is aligned with the CPU
//    actually resuming. If no reboot follows the change within
//    600 menu-closed frames, it abandons instead of injecting
//    coin/start into a running game. A reset during the
//    sequence (PocketOS may reset the core again on menu exit
//    after a settings change) restarts it instead of
//    cancelling it.
//  - Never inject while Service Mode is on (en low): injection
//    stops the instant en drops, so coin/start cannot navigate
//    the service menu, but cancellation needs en low for 60
//    menu-closed frames, so a transient interact rewrite on
//    menu exit cannot kill the sequence silently. Toggling
//    Service Mode in the same menu session as the stage change
//    therefore neither loses nor wrongly fires it.
//  - The frame count freezes while the Pocket menu is open
//    (or the button pause is on), injection off, and resumes
//    where it stopped.
//  - game_started is the exact in-game flag write of 1, not
//    "flag nonzero": the boot RAM test marches 55/aa/ff
//    patterns through that byte (Nemesis/World around frame
//    300, Japan around frame 1330) and must not end the
//    sequence early. Attract/demo keeps the flag cleared, so
//    it never ends the sequence either; a manual coin+start
//    during the sequence ends it at once. It starts a 1P
//    game; player 2 joins or continues afterwards as usual,
//    untouched, because neither re-enters this path.
//
//  The module is deliberately NOT reset by rst: the reboot it
//  waits for would erase the trigger latch. Registers take
//  their power-on values from the declarations below.
//================================================================================

`default_nettype none

module jtnemsis_autostart(
    input         clk,
    input         rst,          // game reset (stretched), not a module reset
    input  [ 4:0] stage_loop,   // {start_stage, start_loop}, 0 = stage 1 loop 1
    input         frame_tick,   // vblank rising edge
    input         menu_open,    // Pocket menu open / button pause: freeze
    input         en,           // Service Mode off and no service button
    input         game_started, // in-game flag written with 1 (arm_wr)
    output        inject_coin,  // pulse Coin A (pressed level)
    output        inject_start, // pulse Start 1P (pressed level)
    output        active        // sequence armed or running (test/debug)
);

localparam IDLE = 2'd0, WAIT_RST = 2'd1, RUN = 2'd2;
reg [1:0]  state    = IDLE;
reg [4:0]  prev     = 5'd0;
reg        rst_seen = 1'b0;
reg [11:0] count    = 12'd0;  // frames since sequence start
reg [6:0]  phase90  = 7'd0;   // count mod 90, for coin pulses
reg [4:0]  phase30  = 5'd0;   // count mod 30, for Start pulses
reg [9:0]  wait_cnt = 10'd0;  // menu-closed frames waiting for reboot
reg [5:0]  en_bad   = 6'd0;   // frames en low after menu close

wire changed = stage_loop != prev;

always @(posedge clk) begin
    prev <= stage_loop;
    case( state )
        IDLE: begin
            if( changed ) begin
                state    <= WAIT_RST;
                rst_seen <= rst;
                wait_cnt <= 10'd0;
                en_bad   <= 6'd0;
            end
        end
        WAIT_RST: begin
            if( changed ) begin
                // Changed again: re-arm on the new value.
                rst_seen <= rst;
                wait_cnt <= 10'd0;
                en_bad   <= 6'd0;
            end else if( rst_seen & ~rst & ~menu_open & en ) begin
                state   <= RUN;
                count   <= 12'd0;
                phase90 <= 7'd0;
                phase30 <= 5'd0;
                en_bad  <= 6'd0;
            end else begin
                if( rst )
                    rst_seen <= 1'b1;
                if( frame_tick & ~menu_open ) begin
                    if( ~en ) begin
                        // Service Mode really on: cancel only
                        // after a sustained 60 frames.
                        if( en_bad >= 6'd59 )
                            state <= IDLE;
                        else
                            en_bad <= en_bad + 6'd1;
                    end else begin
                        en_bad <= 6'd0;
                        if( ~rst_seen & ~rst ) begin
                            // No reboot followed the change: do
                            // not inject into a running game.
                            if( wait_cnt >= 10'd599 )
                                state <= IDLE;
                            else
                                wait_cnt <= wait_cnt + 10'd1;
                        end
                    end
                end
            end
        end
        RUN: begin
            if( changed ) begin
                state    <= WAIT_RST;
                rst_seen <= rst;
                wait_cnt <= 10'd0;
                en_bad   <= 6'd0;
            end else if( rst ) begin
                state    <= WAIT_RST;  // reset again: restart
                rst_seen <= 1'b1;
                wait_cnt <= 10'd0;
                en_bad   <= 6'd0;
            end else if( game_started )
                state <= IDLE;          // game started: done
            else if( frame_tick & ~menu_open ) begin
                if( ~en & en_bad >= 6'd59 )
                    state <= IDLE;      // Service Mode sustained
                else if( count >= 12'd2399 )
                    state <= IDLE;      // give up, leave attract
                else begin
                    count   <= count + 12'd1;
                    phase90 <= phase90 == 7'd89 ? 7'd0 : phase90 + 7'd1;
                    phase30 <= phase30 == 5'd29 ? 5'd0 : phase30 + 5'd1;
                    en_bad  <= en ? 6'd0 : en_bad + 6'd1;
                end
            end
        end
        default: state <= IDLE;
    endcase
end

// Injection stops the instant en drops or the menu opens; only
// the cancellation waits out the grace period above. Coin
// pulses at frames 30, 120, 210, ... (phase90 30-34), Start
// pulses 15 frames after each coin pulse and every 30 frames
// in between (phase30 15-19), each 5 frames wide.
wire running = state == RUN & ~menu_open & en & ~rst;
assign inject_coin  = running & phase90 >= 7'd30 & phase90 < 7'd35;
assign inject_start = running & count >= 12'd45 &
                      phase30 >= 5'd15 & phase30 < 5'd20;
assign active = state != IDLE;

endmodule

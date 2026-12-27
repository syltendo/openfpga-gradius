/*

Stage-select bypass for the Salamander Pocket core
(Syl, 2026-12-27: "Go bypass Gradius, Salamander et Quarth").

Changing Start Stage or Start Loop in Core Settings reboots
the core (the Pocket shell pulses its reset on any DIP word
change), which meant waiting out the boot RAM test and the
title/attract, then coin+start by hand before the chosen
stage even began. This module plays those inputs for the
player, automatically, with no menu setting of its own:
choosing a stage in the Pocket menu already says "play
now", and Life Force (Japan) has no free menu slot anyway.
Cold boot and ordinary setting changes keep the original
flow, attract included.

Trigger: the stage/loop field (dipsw bits [26:22]) is
compared between Pocket menu open and menu close, so a
change made in the menu fires once when the menu closes,
and changing it back in the same session fires nothing.
A change seen while the menu is closed NEVER fires:
PocketOS composes the DIP word variable by variable from
all-ones at core load, so the field transits through
11111 before settling, and the original closed-menu
trigger read that boot transient as a stage change and
started a game by itself half a second after the title
(Syl, hardware, 2026-12-27). The baseline is only taken
when the menu opens while the game is running (!rst),
so a menu already open during load cannot arm it either.
The
sequence proper starts only once the reset has released
and the menu is closed, freezes while the menu is open
(injection off, frame count held), and restarts if the
core is reset again mid-sequence (PocketOS may reset once
more on menu exit after a settings change).

Timing, measured in 68000 simulation on all five versions
(Salamander D/J/Tecfri, Life Force US/Japan; identical
everywhere): the boot RAM test ignores every input -- no
button skips it, a coin held through it registers nothing
-- and coin+start first work at frame ~460 after reset
release, in the attract state, before the title screen.
How much of that boot has already run when the menu closes
depends on how long the menu stayed open (the CPU boots
behind the menu; only its frame IRQ is gated) and on Fast
Mode, so instead of one timed coin the sequence repeats a
90-frame cycle: coin for 5 frames, Start for 5 frames
15 and 45 frames later. Cycles start at frame 30, so a
boot that finished behind the menu is caught almost at
once, a prompt menu close lands its first accepted coin
at frame 480 and starts at 495, and the repeats also
cover coinage prices up to 4 coins per credit (arrival by
the 750 coin in simulation). The sequence gives up at
frame 810 and leaves the attract for a manual coin/start
rather than spraying inputs forever (coinage Disabled
ends there). It stops the moment jtsala_main reports a
real new-game init (started: the stage/loop substitution
completed), which the RAM test's marching patterns cannot
imitate, so no injected Start can ever reach a running
game as a join-in or buy-in. Injection ORs over the
logical player 1 coin/start after the Player 1 is pad
swap, so the chosen ship is the one that starts and
player 2 joins in game as usual; manual coin/start during
the sequence simply end it early via started.

Scope guards: never inject while Service Mode is on (DIP
or service button) -- injection stops the instant en
drops, and cancellation needs en low for 60 frames with
the menu closed so a menu-exit rewrite transient cannot
kill a legitimate sequence. Continue/buy-in and the
second player's join are untouched: they never pass
through a stage/loop change.

This file license is GNU GPLv3.
You can read the whole license file at http://www.gnu.org/licenses/

*/

`default_nettype none

module jtsala_autostart(
    input  wire        clk,
    input  wire        rst,        // rst_int (stretched game reset)
    input  wire        en,         // service normal and button released
    input  wire [ 4:0] stage_loop, // {start_loop, start_stage}
    input  wire        frame_tick, // vblank rising edge
    input  wire        menu_open,  // Pocket menu open: wait/freeze
    input  wire        started,    // real new-game init completed
    output wire        inj_coin,   // logical player 1 coin
    output wire        inj_start   // logical player 1 start
);
    localparam IDLE = 2'd0, WAIT = 2'd1, RUN = 2'd2;
    reg [1:0] state      = IDLE;
    reg [4:0] open_field = 5'd0;
    reg       session_ok = 1'b0; // menu opened while running
    reg       menu_z     = 1'b0;
    reg [9:0] count      = 10'd0;  // frames since sequence start
    reg [6:0] phase      = 7'd0;   // count mod 90, cycle position
    reg [5:0] en_bad     = 6'd0;   // frames en low, menu closed

    wire menu_close = menu_z & ~menu_open;
    wire trigger    = menu_close & session_ok &
                      (stage_loop != open_field);

    always @(posedge clk) begin
        menu_z     <= menu_open;
        if( menu_open & ~menu_z ) begin
            open_field <= stage_loop;
            session_ok <= !rst;
        end
        case( state )
            IDLE: begin
                if( trigger ) begin
                    state  <= WAIT;
                    en_bad <= 6'd0;
                end
            end
            WAIT: begin
                if( trigger ) begin
                    en_bad <= 6'd0;     // changed again: re-arm
                end else if( !rst & !menu_open & en ) begin
                    state  <= RUN;
                    count  <= 10'd0;
                    phase  <= 7'd0;
                    en_bad <= 6'd0;
                end else if( frame_tick & !menu_open & !en ) begin
                    // Service really on: cancel only after a
                    // sustained 60 frames, so a menu-exit
                    // interact rewrite transient cannot kill it.
                    if( en_bad >= 6'd59 )
                        state <= IDLE;
                    else
                        en_bad <= en_bad + 6'd1;
                end else if( en )
                    en_bad <= 6'd0;
            end
            RUN: begin
                if( rst | trigger ) begin
                    state  <= WAIT;  // reset/changed again: restart
                    en_bad <= 6'd0;
                end else if( started & count >= 10'd30 )
                    state <= IDLE;   // game started: done
                else if( frame_tick & !menu_open ) begin
                    if( !en & en_bad >= 6'd59 )
                        state <= IDLE;  // Service sustained
                    else if( count >= 10'd810 )
                        state <= IDLE;  // give up, leave attract
                    else begin
                        count  <= count + 10'd1;
                        phase  <= phase == 7'd89 ? 7'd0 :
                                  phase + 7'd1;
                        en_bad <= en ? 6'd0 : en_bad + 6'd1;
                    end
                end
            end
            default: state <= IDLE;
        endcase
    end

    // Injection stops the instant the menu opens or en drops
    // (no service-menu navigation); only the cancellation
    // waits out the grace period above.
    wire running = state == RUN & !menu_open & en;
    assign inj_coin  = running & phase >= 7'd30 & phase < 7'd35;
    assign inj_start = running &
                       ((phase >= 7'd45 & phase < 7'd50) |
                        (phase >= 7'd75 & phase < 7'd80));
endmodule

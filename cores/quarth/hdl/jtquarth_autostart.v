/* SPDX-License-Identifier: GPL-3.0-or-later
   Start Stage auto-start for the Quarth Pocket core
   (Syl, 2026-12-27: bypass warning/title on stage select).

   Changing Start Stage in the Pocket menu reboots the game
   onto the original flow, which meant waiting out the boot
   RAM/ROM tests and the attract/title cycle, then coin and
   Start by hand before the chosen stage began. Choosing a
   stage in the menu already says "play now", so this module
   plays those two inputs itself, with no extra menu setting
   and no program patch. Cold boot and ordinary setting
   changes keep the original attract/title flow untouched:
   only a Start Stage change made while the Pocket menu is
   open arms the sequence, and it only runs after the reboot
   that change causes has actually been seen, so it can
   never inject into a game already running.

   The program side (identical code in Block Hole and
   Quarth Japan, verified in the disassembly of both):
   there is no timed warning screen; boot is RAM/ROM tests
   and fixed delays, roughly sixty frames before the IRQ
   that reads inputs starts. A coin registers on release
   after a two-frame debounce in that IRQ, so the coin
   pulse is six frames and repeats a few times in case an
   early one lands inside the boot tests. Start is read as
   a level every frame during attract/title/demo, so a
   six-frame Start 1P pulse repeated every thirty frames
   starts the game as soon as a credit exists. A 1P start
   goes straight to the game in the normal solo mode,
   player 2 joining later as usual; the cooperation/versus
   selection screen only follows a 2P start, and this
   module never injects Start 2P, a direction or Shoot, so
   that screen and both two-player entries stay exactly as
   they were. The sequence stops the moment the program's
   real-game flag rises (ingame), so continue, player 2
   join and gameplay never see an injected input.

   Service Mode is never bypassed: injection stops the
   instant it is on, and the sequence cancels if it stays
   on for sixty frames after the menu closes (the grace
   covers menu-exit interact rewrites). The frame count
   freezes while the Pocket menu is open, so reopening the
   menu mid-sequence pauses it where it stands. Retries
   are bounded: four coin pulses at most, and the whole
   sequence gives up after 420 frames, leaving the
   original attract/title for a manual coin and Start
   instead of spraying inputs into the demo. A second
   reset during the sequence (PocketOS may reset again on
   menu exit) restarts it rather than cancelling it. */

module jtquarth_autostart(
    input         clk,
    input         rst,         // game reset (reboot)
    input         dip_pause,   // jtframe pause, active-low (low in menu)
    input         service,     // Service Mode DIP on
    input  [ 3:0] start_stage, // decoded Start Stage setting
    input         frame_tick,  // one pulse per video frame
    input         ingame,      // real game running (not attract/demo)
    output        coin_inject, // OR into coin 1, active high
    output        start_inject // OR into Start 1P, active high
);

localparam IDLE = 2'd0, WAIT = 2'd1, RUN = 2'd2;
reg [1:0] state;
reg [3:0] prev_stage;
reg       rst_seen;
reg [9:0] count;    // frames in WAIT (no reboot) or RUN
reg [5:0] phase;    // count mod 60, for coin/start windows
reg [5:0] svc_bad;  // frames service on after menu close

initial begin
    state      = IDLE;
    prev_stage = 4'd0;
    rst_seen   = 1'b0;
    count      = 10'd0;
    phase      = 6'd0;
    svc_bad    = 6'd0;
end

// Only a change made in the menu arms the sequence. The
// cold-boot interact writes happen with the menu closed, so
// they can never trigger it, and an ordinary setting change
// leaves the stage value alone.
wire stage_changed = !dip_pause && (start_stage != prev_stage);
wire frame_run     = frame_tick && dip_pause;

always @(posedge clk) begin
    prev_stage <= start_stage;
    case( state )
        IDLE: begin
            if( stage_changed ) begin
                state    <= WAIT;
                rst_seen <= rst;
                count    <= 10'd0;
                svc_bad  <= 6'd0;
            end
        end
        WAIT: begin
            if( stage_changed ) begin
                rst_seen <= rst;   // changed again: re-arm
                count    <= 10'd0;
                svc_bad  <= 6'd0;
            end else begin
                if( rst ) rst_seen <= 1'b1;
                if( ingame && rst_seen && !rst )
                    state <= IDLE; // started by hand already
                else if( rst_seen && !rst && dip_pause && !service ) begin
                    state   <= RUN;
                    count   <= 10'd0;
                    phase   <= 6'd0;
                    svc_bad <= 6'd0;
                end else if( frame_run ) begin
                    if( service ) begin
                        if( svc_bad >= 6'd59 ) state <= IDLE;
                        else svc_bad <= svc_bad + 6'd1;
                    end else begin
                        svc_bad <= 6'd0;
                        // No reboot seen: never inject into the
                        // running attract/game, just give up.
                        if( !rst_seen ) begin
                            if( count >= 10'd599 ) state <= IDLE;
                            else count <= count + 10'd1;
                        end
                    end
                end
            end
        end
        RUN: begin
            if( stage_changed ) begin
                state    <= WAIT;  // changed again: re-arm
                rst_seen <= rst;
                count    <= 10'd0;
                svc_bad  <= 6'd0;
            end else if( rst ) begin
                state    <= WAIT;  // reset again: restart
                rst_seen <= 1'b1;
                count    <= 10'd0;
                svc_bad  <= 6'd0;
            end else if( ingame ) begin
                state <= IDLE;     // game started: done
            end else if( frame_run ) begin
                if( service && svc_bad >= 6'd59 )
                    state <= IDLE; // Service Mode really on
                else if( count >= 10'd419 )
                    state <= IDLE; // give up, leave attract
                else begin
                    count   <= count + 10'd1;
                    phase   <= (phase == 6'd59) ? 6'd0 : phase + 6'd1;
                    svc_bad <= service ? svc_bad + 6'd1 : 6'd0;
                end
            end
        end
        default: state <= IDLE;
    endcase
end

// Injection stops the instant the menu opens or Service
// Mode turns on; only the cancellation waits out the grace.
// Coin: six-frame pulses at frames 30/90/150/210 (the first
// may land in the boot tests and be lost, later ones cover
// a slower boot or a multi-coin price; the sequence stops
// on ingame long before a spare credit can pile up, since
// Start is read as a level during attract/title/demo).
// Start 1P: six-frame pulses every thirty frames from
// frame 45. Nothing else is ever injected.
wire running = (state == RUN) && dip_pause && !service;
assign coin_inject  = running && (count < 10'd240) &&
                      (phase >= 6'd30) && (phase < 6'd36);
assign start_inject = running && (count >= 10'd45) &&
                      (((phase >= 6'd15) && (phase < 6'd21)) ||
                       ((phase >= 6'd45) && (phase < 6'd51)));

endmodule

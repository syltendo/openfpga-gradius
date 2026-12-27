/*

Salamander Pocket addition (fork-only, not upstream): Konami Code,
Life Force (Japan) only.

The arcade program has no Konami code, so the core recognises the
sequence on the pad and applies the NES-style effect itself:
Missile + 2 Options + Force Field, keeping the current weapon
choice and Speed. Sequence, on the Shot/Missile FUNCTIONS (after
PocketOS remap): Up Up Down Down Left Right Left Right Shot
Missile, each press within half a second of the previous one, any
wrong press resets (an Up press restarts at step 1). Once per life
per player: the allowance is re-armed by the main module on a new
game, on game over, and when the game strips the owned-equipment
byte at death. The detector only runs in the 3-button layout
(Life Force (Japan)); Salamander and Life Force (US) never see it.

Effect injection: unlike Gradius, the equipment state here cannot
be poked directly -- Options and the Force Field are objects the
program spawns from its power-up grant handlers (68000 sim,
2026-12-26: poking the owned byte 0x80389 / ship flags 0x80518 /
Option count 0x800ae spawns nothing). So the core drives the
program's own bar: for each item it writes the bar cursor byte
(0x8038e player 1 / 0x803ce player 2, even address = high lane)
through a borrowed work-RAM port on CPU-idle cycles, then holds
the Power-up input for three frames so the grant handler runs
exactly as if the player had selected the item. Items: Missile
(skipped if already owned), Option twice more, accumulating on
top of the Options already earned up to the program maximum of
4 total (68000 sim 2026-12-27: natural Option grants take the
shared count 0x800ae 0-1-2-3-4, a further grant is a no-op and
the count never drops; so 0/1/2 earned gain 2, 3 gains 1 to
reach 4, 4 gains none, existing Options are never lost),
Force Field (refreshing an active
shield is what the program does on a repeat grant). Cursor bits
differ per ship because the bar order does: Vic Viper Missile
0x02 / Option 0x10 / Force 0x20, Lord British Missile 0x01 /
Option 0x04 / Force 0x20. If the code is entered during the
button pause, the grant sequence runs on resume, when the program
can process it, and the whole grant FSM freezes while paused so
a pause mid-grant cannot make the program miss an item.

Success sound (Syl, 2026-12-27, same choice as Gradius): the
game's own power-up activation sound confirms the code, audible
immediately even in button pause. In normal play the program
already plays that sound itself for every granted item (voice
naming the item, then the activation sound), so nothing is
injected there. In pause the program is frozen and cannot, so
jtsala_konami_snd below replays the activation command once at
acceptance, through a 40-frame audio window in the shell, and
the program's own activation sounds are filtered out of the
resumed grant (suppress_55) so the confirmation is heard exactly
once, while the item voices still announce the equipment on
resume. A code entered with the equipment already full still
sounds, since the once-per-life allowance was spent and accepted
(the Force Field refresh grant still runs). Program evidence
(68000 sim of real activations, Life Force Japan): each item
activation enqueues a per-item voice index, then the grant
dispatcher at $69f8 tail-jumps to $4724, which enqueues index
$1a; the streamer table entry $1a is the single command byte
$55, written to the sound latch at $c0001 with a rising edge on
outlatch bit 3 (SNDINT) to interrupt the Z80.

This file license is GNU GPLv3.
You can read the whole license file at http://www.gnu.org/licenses/

*/

`default_nettype none

module jtsala_konami(
    input         rst,
    input         clk,
    input         pxl_cen,     // 6.144 MHz tick for the press window
    input         frame_tick,
    input         enable,      // LF JP, setting On, in game, menu closed, no service
    input         hold_timer,  // button pause: press window suspended
    input         rearm_a,     // pulse: player 1 allowance back
    input         rearm_b,     // pulse: player 2 allowance back
    input  [ 7:0] joy_a,       // active low, after Player 1 is swap
    input  [ 7:0] joy_b,
    input  [ 7:0] owned_a,     // tracked by main: 0x80389
    input  [ 7:0] owned_b,     // tracked by main: 0x803c9
    input  [ 7:0] opt_count,   // tracked by main: 0x800ae (shared)
    // RAM borrow interface (high byte lane of the work RAM)
    input         grant,       // CPU not accessing the work RAM
    output        inj_active,  // borrow the RAM port this cycle
    output [13:0] inj_addr,    // word index in the RAM
    output [ 7:0] inj_data,
    output        inj_we,
    output        power_a,     // forced Power-up input, player 1
    output        power_b,     // forced Power-up input, player 2
    output reg    triggered,   // one-cycle pulse, for tests/debug
    output reg    snd_req,     // one-cycle pulse: play the power-up
                               // activation sound now (pause only;
                               // in play the program plays it)
    output        suppress_55  // filter the program's activation
                               // sounds from the resumed grant
);

// Pressed functions per pad. joy bits (active low): 3 up, 2 down,
// 1 left, 0 right, 4 Shot, 5 Missile, 6 Shot+Missile, 7 Power-up.
wire [7:0] pressed_a = ~joy_a;
wire [7:0] pressed_b = ~joy_b;
reg  [7:0] pressed_a_d, pressed_b_d;
wire [7:0] edge_a = pressed_a & ~pressed_a_d;
wire [7:0] edge_b = pressed_b & ~pressed_b_d;

// Expected press per step: one-hot in joy bit positions.
function [7:0] expect_press(input [3:0] step);
    case( step )
        4'd0, 4'd1: expect_press = 8'b0000_1000;  // Up
        4'd2, 4'd3: expect_press = 8'b0000_0100;  // Down
        4'd4, 4'd6: expect_press = 8'b0000_0010;  // Left
        4'd5, 4'd7: expect_press = 8'b0000_0001;  // Right
        4'd8:       expect_press = 8'b0001_0000;  // Shot
        default:    expect_press = 8'b0010_0000;  // Missile
    endcase
endfunction

// Half a second per press at the 6.144 MHz pixel tick.
localparam [21:0] WINDOW = 22'd3072000;
reg [3:0]  step_a, step_b;
reg [21:0] timer_a, timer_b;
reg        used_a, used_b;

// Grant FSM: item 0 Missile, 1..2 Option, 3 Force Field.
localparam [1:0] S_IDLE  = 2'd0,
                 S_WRITE = 2'd1,  // write cursor byte (borrowed port)
                 S_POWER = 2'd2,  // hold Power-up 3 frames
                 S_GAP   = 2'd3;  // release 3 frames
reg [1:0] state;
reg [1:0] item;
reg [2:0] frames;
reg       target_b;    // 0 = player 1 ship, 1 = player 2 ship
reg [1:0] opt_grants;  // Option grants still to run
reg       hold_d;
reg       grant_sounded; // activation sound heard for this grant
reg       suppress_r;
reg [2:0] suppress_tail; // running frames of filtering after grant
assign suppress_55 = suppress_r;

wire [7:0] cursor_val = item == 2'd0 ? (target_b ? 8'h01 : 8'h02) :
                        item == 2'd3 ? 8'h20 :
                                       (target_b ? 8'h04 : 8'h10);
assign inj_active = grant & state == S_WRITE & !hold_timer;
assign inj_addr   = target_b ? 14'h01e7 : 14'h01c7; // 0x803ce / 0x8038e
assign inj_data   = cursor_val;
assign inj_we     = inj_active;
assign power_a    = state == S_POWER & !target_b;
assign power_b    = state == S_POWER &  target_b;

// Next item to grant, skipping owned Missile / unneeded Options.
function [1:0] first_item(input tgt_b, input [7:0] own_a,
                          input [7:0] own_b, input [1:0] opts);
    reg missile_owned;
    begin
        missile_owned = tgt_b ? own_b[0] : own_a[1];
        if( !missile_owned )   first_item = 2'd0;
        else if( opts != 2'd0 ) first_item = 2'd1;
        else                    first_item = 2'd3;
    end
endfunction

// Option grants to run: +2 accumulating, capped at the program
// maximum of 4 total Options (see header). Never negative, so
// earned Options are never removed.
function [1:0] opt_grants_for(input [7:0] count);
    opt_grants_for = count >= 8'd4 ? 2'd0 :
                     count == 8'd3 ? 2'd1 : 2'd2;
endfunction

always @(posedge clk) begin
    if( rst ) begin
        pressed_a_d <= 8'd0;
        pressed_b_d <= 8'd0;
        step_a <= 4'd0; step_b <= 4'd0;
        timer_a <= 22'd0; timer_b <= 22'd0;
        used_a <= 1'b0; used_b <= 1'b0;
        state <= S_IDLE;
        item <= 2'd0;
        frames <= 3'd0;
        target_b <= 1'b0;
        opt_grants <= 2'd0;
        triggered <= 1'b0;
        snd_req <= 1'b0;
        hold_d <= 1'b0;
        grant_sounded <= 1'b0;
        suppress_r <= 1'b0;
        suppress_tail <= 3'd0;
    end else begin
        pressed_a_d <= pressed_a;
        pressed_b_d <= pressed_b;
        triggered <= 1'b0;
        snd_req <= 1'b0;
        hold_d <= hold_timer;

        // Pause engaged after acceptance but before the program
        // could sound the first item: confirm now, in pause, and
        // filter the resumed grant's activation sounds.
        if( hold_timer & ~hold_d & state != S_IDLE & !grant_sounded ) begin
            snd_req <= 1'b1;
            grant_sounded <= 1'b1;
            suppress_r <= 1'b1;
            suppress_tail <= 3'd0;
        end

        // Filtering outlives the grant by a few running frames:
        // the streamer sends one queued byte per frame, so the
        // last item's activation byte can trail the FSM. Frames
        // only count while running, since the queue is frozen
        // in pause along with the program.
        if( suppress_r & state == S_IDLE & frame_tick & !hold_timer ) begin
            if( suppress_tail == 3'd0 )
                suppress_r <= 1'b0;
            else
                suppress_tail <= suppress_tail - 3'd1;
        end

        if( rearm_a ) used_a <= 1'b0;
        if( rearm_b ) used_b <= 1'b0;

        // --- sequence detectors (one per logical player) ---
        if( !enable || used_a || state != S_IDLE ) begin
            step_a <= 4'd0; timer_a <= 22'd0;
        end else if( edge_a != 8'd0 ) begin
            timer_a <= 22'd0;
            if( edge_a == expect_press(step_a) ) begin
                if( step_a == 4'd9 ) begin
                    step_a <= 4'd0;
                    used_a <= 1'b1;
                    target_b <= 1'b0;
                    opt_grants <= opt_grants_for(opt_count);
                    item <= first_item(1'b0, owned_a, owned_b,
                        opt_grants_for(opt_count));
                    state <= S_WRITE;
                    triggered <= 1'b1;
                    grant_sounded <= hold_timer;
                    suppress_r <= hold_timer;
                    suppress_tail <= 3'd0;
                    if( hold_timer ) snd_req <= 1'b1;
                end else
                    step_a <= step_a + 4'd1;
            end else if( edge_a == 8'b0000_1000 )
                step_a <= 4'd1;
            else
                step_a <= 4'd0;
        end else if( step_a != 4'd0 && pxl_cen && !hold_timer ) begin
            if( timer_a >= WINDOW ) begin
                step_a <= 4'd0; timer_a <= 22'd0;
            end else
                timer_a <= timer_a + 22'd1;
        end

        if( !enable || used_b || state != S_IDLE ) begin
            step_b <= 4'd0; timer_b <= 22'd0;
        end else if( edge_b != 8'd0 ) begin
            timer_b <= 22'd0;
            if( edge_b == expect_press(step_b) ) begin
                if( step_b == 4'd9 ) begin
                    step_b <= 4'd0;
                    used_b <= 1'b1;
                    target_b <= 1'b1;
                    opt_grants <= opt_grants_for(opt_count);
                    item <= first_item(1'b1, owned_a, owned_b,
                        opt_grants_for(opt_count));
                    state <= S_WRITE;
                    triggered <= 1'b1;
                    grant_sounded <= hold_timer;
                    suppress_r <= hold_timer;
                    suppress_tail <= 3'd0;
                    if( hold_timer ) snd_req <= 1'b1;
                end else
                    step_b <= step_b + 4'd1;
            end else if( edge_b == 8'b0000_1000 )
                step_b <= 4'd1;
            else
                step_b <= 4'd0;
        end else if( step_b != 4'd0 && pxl_cen && !hold_timer ) begin
            if( timer_b >= WINDOW ) begin
                step_b <= 4'd0; timer_b <= 22'd0;
            end else
                timer_b <= timer_b + 22'd1;
        end

        // --- grant FSM (frozen whole while button-paused, so a
        // pause mid-grant holds Power-up asserted and the program
        // still processes the item on resume) ---
        case( state )
            S_WRITE: if( inj_active ) begin
                        state <= S_POWER;
                        frames <= 3'd0;
                     end
            S_POWER: if( frame_tick & !hold_timer ) begin
                        if( frames == 3'd2 ) begin
                            state <= S_GAP;
                            frames <= 3'd0;
                            // Three running frames with Power-up
                            // held: the program granted the item
                            // and played its activation sound
                            // (filtered if already confirmed).
                            grant_sounded <= 1'b1;
                        end else
                            frames <= frames + 3'd1;
                     end
            S_GAP:   if( frame_tick & !hold_timer ) begin
                        if( frames == 3'd2 ) begin
                            frames <= 3'd0;
                            if( item == 2'd0 ) begin
                                item <= opt_grants != 2'd0 ? 2'd1 : 2'd3;
                                state <= S_WRITE;
                            end else if( item == 2'd1 || item == 2'd2 ) begin
                                opt_grants <= opt_grants - 2'd1;
                                if( opt_grants > 2'd1 ) begin
                                    item <= 2'd2;
                                    state <= S_WRITE;
                                end else begin
                                    item <= 2'd3;
                                    state <= S_WRITE;
                                end
                            end else begin
                                state <= S_IDLE;
                                if( suppress_r )
                                    suppress_tail <= 3'd4;
                            end
                        end else
                            frames <= frames + 3'd1;
                     end
            default: ;
        endcase
    end
end

endmodule

/*

Konami Code success-sound injector (fork-only, Life Force (Japan)
only in practice: requests only come from jtsala_konami above).

Replays the program's own power-up activation command on the
sound link between jtsala_main and jtsala_sound: command byte
$55 presented on sndcode (the latch the Z80 reads live at its
$A000 window, so the byte is held, not just pulsed) with a
rising edge on sndint (outlatch bit 3), exactly as the program
streamer does once per queued byte. Verified by 68000
simulation of real activations: voice byte first, then $55,
one byte per frame, SNDINT up then down within the frame.

The request is only injected after the link has been quiet
(SNDINT low, sndcode unchanged) for a sustained guard interval,
so it can never interleave with the program streamer's byte
sequence; any program sound activity restarts the guard. While
the Pocket menu is open the request is held, never injected
under the menu. The byte stays presented for at least 8192
master clocks (about 167 us, ample for the Z80 to take the
interrupt and read the latch) and until the program next
streams a byte or the 40-frame sound window ends, whichever
comes first; a program byte streamed after that minimum is
passed through with its own SNDINT edge, except activation
bytes ($55) while suppress_55 filters the resumed grant, whose
edges are swallowed so the confirmation is not doubled. Item
voices and every other command pass untouched, and with no
request pending the link is fully transparent, so the other
four versions are unchanged.

snd_window stays up for 40 frames from the injection: in button
pause the game shell ungates the sound clocks and unmutes the
outputs for that window only, so the confirmation is heard at
once while the game image stays frozen and dimmed. The request
is consumed by the single injection, so nothing replays on
resume.

This file license is GNU GPLv3.
*/

module jtsala_konami_snd(
    input         rst,
    input         clk,
    input         req,          // one-cycle pulse from jtsala_konami
    input         menu_closed,  // Pocket menu closed (dip_pause)
    input         frame_tick,   // one pulse per frame
    input         suppress_55,  // swallow program $55 edges
    input  [ 7:0] sndcode_in,   // program sound latch (level)
    input         sndint_in,    // program SNDINT level
    output [ 7:0] sndcode_out,
    output        sndint_out,
    output reg    snd_window    // unmute/ungate sound (button pause)
);

localparam [1:0] S_IDLE  = 2'd0,  // waiting for a request
                 S_GUARD = 2'd1,  // link quiet guard interval
                 S_PULSE = 2'd2;  // present $55, pulse SNDINT
reg [1:0]  state;
reg [11:0] guard_cnt;   // quiet cycles before injecting
reg [6:0]  phase_cnt;   // cycles per injection phase
reg [5:0]  window_cnt;  // frames left in the sound window
reg [12:0] hold_cnt;    // cycles $55 has been presented
reg        pending;
reg        override_r;  // presenting $55 on sndcode_out
reg        int_r;       // injected SNDINT level
reg [7:0]  code_d;
reg        int_d;

wire code_changed = sndcode_in != code_d;
wire int_rising   = sndint_in & ~int_d;
wire link_quiet   = !sndint_in & !code_changed;
wire hold_done    = hold_cnt >= 13'd8191;

assign sndcode_out = override_r ? 8'h55 : sndcode_in;
assign sndint_out  = override_r ? int_r :
                     (suppress_55 & sndcode_in == 8'h55) ? 1'b0 :
                     sndint_in;

always @(posedge clk) begin
    if( rst ) begin
        state      <= S_IDLE;
        guard_cnt  <= 12'd0;
        phase_cnt  <= 7'd0;
        window_cnt <= 6'd0;
        hold_cnt   <= 13'd0;
        pending    <= 1'b0;
        override_r <= 1'b0;
        int_r      <= 1'b0;
        snd_window <= 1'b0;
        code_d     <= 8'd0;
        int_d      <= 1'b0;
    end else begin
        code_d <= sndcode_in;
        int_d  <= sndint_in;
        if( req )
            pending <= 1'b1;

        // Sound window: 40 frames from the injection start.
        if( state == S_GUARD && guard_cnt == 12'd2047 && link_quiet
                && menu_closed ) begin
            snd_window <= 1'b1;
            window_cnt <= 6'd40;
        end else if( frame_tick && window_cnt != 6'd0 ) begin
            window_cnt <= window_cnt - 6'd1;
            if( window_cnt == 6'd1 ) begin
                snd_window <= 1'b0;
                override_r <= 1'b0;
                int_r      <= 1'b0;
            end
        end

        // Release the presented byte once the Z80 has had ample
        // time to read it and the program streams again, so the
        // program's own command goes through with its edge
        // (or is swallowed as a filtered $55, above).
        if( override_r && state == S_IDLE && hold_done &&
                (code_changed || int_rising) )
            override_r <= 1'b0;
        if( override_r && !hold_done )
            hold_cnt <= hold_cnt + 13'd1;

        case( state )
            S_IDLE: begin
                guard_cnt <= 12'd0;
                if( pending || req )
                    state <= S_GUARD;
            end
            S_GUARD: begin
                if( !menu_closed || !link_quiet )
                    guard_cnt <= 12'd0;
                else if( guard_cnt == 12'd2047 ) begin
                    state      <= S_PULSE;
                    phase_cnt  <= 7'd0;
                    hold_cnt   <= 13'd0;
                    override_r <= 1'b1;
                    int_r      <= 1'b0;
                    pending    <= 1'b0;
                end else
                    guard_cnt <= guard_cnt + 12'd1;
            end
            S_PULSE: begin  // $55 presented, SNDINT low, then the
                            // rising edge interrupts the Z80
                phase_cnt <= phase_cnt + 7'd1;
                if( phase_cnt == 7'd31 )
                    int_r <= 1'b1;
                else if( phase_cnt == 7'd95 ) begin
                    int_r <= 1'b0;
                    state <= S_IDLE;
                end
            end
            default: state <= S_IDLE;
        endcase
    end
end

endmodule

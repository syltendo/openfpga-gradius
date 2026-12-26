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
(skipped if already owned), Option up to a total of 2 (earned
Options beyond that are kept), Force Field (refreshing an active
shield is what the program does on a repeat grant). Cursor bits
differ per ship because the bar order does: Vic Viper Missile
0x02 / Option 0x10 / Force 0x20, Lord British Missile 0x01 /
Option 0x04 / Force 0x20. If the code is entered during the
button pause, the grant sequence runs on resume, when the program
can process it.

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
    output reg    triggered    // one-cycle pulse, for tests/debug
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
    end else begin
        pressed_a_d <= pressed_a;
        pressed_b_d <= pressed_b;
        triggered <= 1'b0;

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
                    opt_grants <= opt_count >= 8'd2 ? 2'd0 :
                                  2'd2 - opt_count[1:0];
                    item <= first_item(1'b0, owned_a, owned_b,
                        opt_count >= 8'd2 ? 2'd0 : 2'd2 - opt_count[1:0]);
                    state <= S_WRITE;
                    triggered <= 1'b1;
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
                    opt_grants <= opt_count >= 8'd2 ? 2'd0 :
                                  2'd2 - opt_count[1:0];
                    item <= first_item(1'b1, owned_a, owned_b,
                        opt_count >= 8'd2 ? 2'd0 : 2'd2 - opt_count[1:0]);
                    state <= S_WRITE;
                    triggered <= 1'b1;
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

        // --- grant FSM (waits out the button pause) ---
        case( state )
            S_WRITE: if( inj_active ) begin
                        state <= S_POWER;
                        frames <= 3'd0;
                     end
            S_POWER: if( frame_tick ) begin
                        if( frames == 3'd2 ) begin
                            state <= S_GAP;
                            frames <= 3'd0;
                        end else
                            frames <= frames + 3'd1;
                     end
            S_GAP:   if( frame_tick ) begin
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
                            end else
                                state <= S_IDLE;
                        end else
                            frames <= frames + 3'd1;
                     end
            default: ;
        endcase
    end
end

endmodule

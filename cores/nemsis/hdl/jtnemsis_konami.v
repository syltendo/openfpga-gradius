/*

Gradius Pocket addition (fork-only, not upstream): Konami Code.

The arcade program has no Konami code (it was created for the NES
port), so the core recognises the sequence on the pad and applies
the NES effect itself: Missile + 2 Options + Force Field, keeping
the current Double/Laser choice and Speed. Sequence, on the
Shot/Missile FUNCTIONS (after PocketOS remap, so a saved remap
keeps working): Up Up Down Down Left Right Left Right Shot Missile,
each press within half a second of the previous one, any wrong
press resets (an Up press restarts at step 1). Once per life: the
allowance is re-armed by the main module on a new game, on game
over, and when the game strips the power state at death.

Effect injection: the power state lives in work RAM at 0x602b4
(bits: 1 missile, 2 option, 3 laser, 4 double, 5 shield, 0 speed
max; JP addon RAM 0x702b4, same offset) and the Option count at
0x600b4 (JP 0x700b4), both even addresses = high byte lane. This
module borrows the RAM port only on cycles where the CPU is not
accessing that RAM (grant), reads the current byte, and writes it
back with the Missile/Option/Shield bits set; the Option count is
raised to 2 only if it is below 2, so a player who already earned
3 or 4 Options keeps them. If the CPU needs the RAM mid-sequence
the FSM simply waits; it never steals a CPU access.

This file license is GNU GPLv3.
You can read the whole license file at http://www.gnu.org/licenses/

*/

`default_nettype none

module jtnemsis_konami(
    input         rst,
    input         clk,
    input         pxl_cen,     // 6.144 MHz tick for the press window
    input         enable,      // setting On, in game, menu closed, no service
    input         hold_timer,  // button pause: press window suspended
    input         rearm,       // pulse: new life allowance (new game/death)
    input  [ 7:0] joystick1,   // active low, jtframe order
    input  [ 7:0] joystick2,
    // RAM borrow interface (high byte lane of the work/addon RAM)
    input         grant,       // CPU not accessing the target RAM
    input  [ 7:0] ram_q,       // current high-byte read data
    output        inj_active,  // borrow the RAM port this cycle
    output [14:0] inj_addr,    // word index in the RAM
    output [ 7:0] inj_data,
    output        inj_we,
    output reg    triggered    // one-cycle pulse, for tests/debug
);

// Pressed functions, either pad (alternating 2P: whoever is playing).
// joystick bits (active low): 3 up, 2 down, 1 left, 0 right,
// 4 Power-Up, 5 Shot, 6 Missile, 7 Shot+Missile combo.
wire [7:0] pressed = ~joystick1 | ~joystick2;
reg  [7:0] pressed_d;
wire [7:0] press_edge = pressed & ~pressed_d;

// Expected press per step: one-hot in joystick bit positions.
reg [7:0] expect_press;
reg [3:0] step;
always @(*) begin
    case( step )
        4'd0, 4'd1: expect_press = 8'b0000_1000;  // Up
        4'd2, 4'd3: expect_press = 8'b0000_0100;  // Down
        4'd4, 4'd6: expect_press = 8'b0000_0010;  // Left
        4'd5, 4'd7: expect_press = 8'b0000_0001;  // Right
        4'd8:       expect_press = 8'b0010_0000;  // Shot
        default:    expect_press = 8'b0100_0000;  // Missile
    endcase
end

// Half a second per press at the 6.144 MHz pixel tick.
localparam [21:0] WINDOW = 22'd3072000;
reg [21:0] timer;
reg        used;

// Injection FSM
localparam [2:0] S_IDLE    = 3'd0,
                 S_RD_PWR  = 3'd1,  // present power address
                 S_RD_PWR2 = 3'd2,  // capture read data
                 S_WR_PWR  = 3'd3,
                 S_RD_OPT  = 3'd4,
                 S_RD_OPT2 = 3'd5,
                 S_WR_OPT  = 3'd6;
reg [2:0] state;
reg [7:0] pwr_byte;
reg [7:0] opt_byte;
reg       presented;  // read address was granted for a full cycle

assign inj_active = grant & state != S_IDLE;
assign inj_addr   = (state == S_RD_OPT || state == S_RD_OPT2 ||
                     state == S_WR_OPT) ? 15'h005a   // 0x600b4 / 2
                                        : 15'h015a;  // 0x602b4 / 2
assign inj_data   = state == S_WR_OPT ? 8'd2
                                      : pwr_byte | 8'h26; // missile|option|shield
assign inj_we     = inj_active &
                    (state == S_WR_PWR ||
                     (state == S_WR_OPT & opt_byte < 8'd2));

always @(posedge clk) begin
    if( rst ) begin
        pressed_d <= 8'd0;
        step      <= 4'd0;
        timer     <= 22'd0;
        used      <= 1'b0;
        state     <= S_IDLE;
        pwr_byte  <= 8'd0;
        opt_byte  <= 8'd0;
        presented <= 1'b0;
        triggered <= 1'b0;
    end else begin
        pressed_d <= pressed;
        triggered <= 1'b0;

        if( rearm )
            used <= 1'b0;

        // --- sequence detector ---
        if( !enable || used || state != S_IDLE ) begin
            step  <= 4'd0;
            timer <= 22'd0;
        end else if( press_edge != 8'd0 ) begin
            timer <= 22'd0;
            if( press_edge == expect_press ) begin
                if( step == 4'd9 ) begin
                    step      <= 4'd0;
                    used      <= 1'b1;
                    state     <= S_RD_PWR;
                    triggered <= 1'b1;
                end else
                    step <= step + 4'd1;
            end else if( press_edge == 8'b0000_1000 )
                step <= 4'd1;       // Up restarts the sequence
            else
                step <= 4'd0;
        end else if( step != 4'd0 && pxl_cen && !hold_timer ) begin
            if( timer >= WINDOW ) begin
                step  <= 4'd0;
                timer <= 22'd0;
            end else
                timer <= timer + 22'd1;
        end

        // --- injection FSM (advances only on granted cycles) ---
        // The RAM read is synchronous: the address must be granted
        // for one full cycle before ram_q holds its byte, so the
        // capture states wait for `presented` (a grant gap while
        // the CPU retakes the RAM restarts that wait).
        if( grant ) begin
            case( state )
                S_RD_PWR:  begin state <= S_RD_PWR2; presented <= 1'b1; end
                S_RD_PWR2: if( presented ) begin
                               pwr_byte <= ram_q; state <= S_WR_PWR;
                               presented <= 1'b0;
                           end else
                               presented <= 1'b1;
                S_WR_PWR:  state <= S_RD_OPT;
                S_RD_OPT:  begin state <= S_RD_OPT2; presented <= 1'b1; end
                S_RD_OPT2: if( presented ) begin
                               opt_byte <= ram_q; state <= S_WR_OPT;
                               presented <= 1'b0;
                           end else
                               presented <= 1'b1;
                S_WR_OPT:  state <= S_IDLE;
                default:   ; // S_IDLE: detector may start the FSM this cycle
            endcase
        end else
            presented <= 1'b0;
    end
end

endmodule

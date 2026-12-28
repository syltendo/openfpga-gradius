/*

Gradius Pocket addition (fork-only, not upstream): Konami Code.

The arcade program has no Konami code (it was created for the NES
port), so the core recognises the sequence on the pad and applies
the NES effect itself, adapted to the arcade program: Missile +
2 more Options (accumulating up to the program maximum of 4, so
3 Options become 4 and 4 stay 4) + Force Field, keeping the
current Double/Laser choice and Speed. Sequence, on the
Shot/Missile FUNCTIONS (after PocketOS remap, so a saved remap
keeps working): Up Up Down Down Left Right Left Right Shot Missile,
each press within half a second of the previous one, any wrong
press resets (an Up press restarts at step 1). Once per life: the
allowance is re-armed by the main module on a new game, on game
over, and when the game strips the power state at death.

Effect injection: the equipment cannot be poked directly. The
power byte at 0x602b4 (JP addon RAM 0x702b4) and the Option count
at 0x600b4 (JP 0x700b4) are only the program's record: Missile,
Options and the Force Field are objects its power-up grant
handlers spawn (68000 sim + hardware, 2026-12-27: poking the
record bytes raised the rank but spawned nothing, so the code
sounded and granted no armament). So the core drives the
program's own power meter, exactly as Life Force (Japan) does:
it first reads the record bytes through a borrowed RAM port on
CPU-idle cycles to skip what is already owned (Missile bit 1,
Force Field bit 5) and to count the Options already owned: the
grant always adds 2 Options, capped at the program maximum of 4
(68000 sim of the US and World programs driving the meter Option
slot repeatedly: the count stops at 4; the Japan handler is the
same code by pattern), so existing Options are never lost and
never duplicated past the cap. It saves the player's meter
selection at 0x602ac (JP 0x702ac), then for each item writes
the meter index (2 Missile, 5 Option, 6 Force Field; identical layout in
Nemesis US, Nemesis World and Gradius JP) and holds the Power-up
input for three frames so the grant handler runs as if the
player had selected the item, with three released frames between
items for the program's edge detection. The saved meter selection
is restored at the end. The whole grant freezes while
button-paused, so a code entered in pause is granted on resume
when the program can process it, and a pause mid-grant cannot
make the program miss an item.

Success sound (Syl, 2026-12-27): the game's own power-up
activation sound confirms the code, audible immediately even in
button pause. In normal play the program plays that sound itself
for every granted item, so nothing is injected there. In pause
the program is frozen and cannot, so jtnemsis_konami_snd below
replays the activation command once at acceptance, through a
40-frame audio window in the shell, and the program's own
activation sounds are filtered out of the resumed grant
(suppress_1e) so the confirmation is heard exactly once. A code
entered with the equipment already full still sounds, since the
once-per-life allowance was spent and accepted.

This file license is GNU GPLv3.
You can read the whole license file at http://www.gnu.org/licenses/

*/

`default_nettype none

module jtnemsis_konami(
    input         rst,
    input         clk,
    input         pxl_cen,     // 6.144 MHz tick for the press window
    input         frame_tick,
    input         enable,      // setting On, in game, menu closed, no service
    input         ingame,      // abort a grant if the game ends
    input         hold_timer,  // button pause: window + grant frozen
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
    output        power_out,   // forced Power-up input, both pads
    output reg    triggered,   // one-cycle pulse, for tests/debug
    output reg    snd_req,     // one-cycle pulse: play the power-up
                               // activation sound now (pause / full)
    output        suppress_1e  // filter the program's activation
                               // sounds from the resumed grant
);

// Pressed functions, either pad (alternating 2P: whoever is playing).
// joystick bits (active low): 3 up, 2 down, 1 left, 0 right,
// 4 Power-Up, 5 Missile, 6 Shot, 7 Shot+Missile combo.
// (Hardware-proven under the YABX instance routing: Pocket B
// bottom = Shot arrives on bit 6, Pocket A right = Missile
// on bit 5, Syl 2026-12-28; the sequence therefore ends
// bit 6 then bit 5, physical B then A.)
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
        4'd8:       expect_press = 8'b0100_0000;  // Shot (B)
        default:    expect_press = 8'b0010_0000;  // Missile (A)
    endcase
end

// Half a second per press at the 6.144 MHz pixel tick.
localparam [21:0] WINDOW = 22'd3072000;
reg [21:0] timer;
reg        used;

// Grant FSM: read the record bytes, then drive the power meter.
localparam [3:0] S_IDLE    = 4'd0,
                 S_RD_PWR  = 4'd1,  // present power address
                 S_RD_PWR2 = 4'd2,  // capture read data
                 S_RD_OPT  = 4'd3,
                 S_RD_OPT2 = 4'd4,
                 S_RD_MTR  = 4'd5,
                 S_RD_MTR2 = 4'd6,
                 S_WRITE   = 4'd7,  // write meter index (borrowed)
                 S_POWER   = 4'd8,  // hold Power-up 3 frames
                 S_GAP     = 4'd9,  // release 3 frames
                 S_RESTORE = 4'd10; // write the saved meter back
reg [3:0] state;
reg [7:0] pwr_byte;
reg [7:0] meter_saved;
reg       presented;  // read address was granted for a full cycle
reg [1:0] item;       // 0 Missile, 1 Option, 2 Force Field
reg [1:0] opt_grants; // Option grants still to run
reg [2:0] frames;
reg       hold_d;
reg       sounded;    // activation sound heard for this grant
reg       suppress_r;
reg [2:0] suppress_tail; // running frames of filtering after grant
assign suppress_1e = suppress_r;

wire ram_state = state == S_RD_PWR  || state == S_RD_PWR2 ||
                 state == S_RD_OPT  || state == S_RD_OPT2 ||
                 state == S_RD_MTR  || state == S_RD_MTR2 ||
                 state == S_WRITE   || state == S_RESTORE;
assign inj_active = grant & ram_state & !hold_timer & enable;
assign inj_addr   = (state == S_RD_OPT || state == S_RD_OPT2) ? 15'h005a :
                    (state == S_RD_PWR || state == S_RD_PWR2) ? 15'h015a :
                                                                 15'h0156;
assign inj_data   = state == S_RESTORE ? meter_saved :
                    item == 2'd0 ? 8'd2 :   // Missile
                    item == 2'd1 ? 8'd5 :   // Option
                                   8'd6;    // Force Field
assign inj_we     = inj_active &
                    (state == S_WRITE || state == S_RESTORE);
assign power_out  = state == S_POWER & !hold_timer & enable;

// Option grants to run, from the record read: always add 2,
// capped at the program maximum of 4 Options (0->2, 1->3, 2->4,
// 3->4, 4->4). A count above the maximum (never produced by the
// program) grants none and loses none.
wire [1:0] opt_needed = opt_byte >= 8'd4 ? 2'd0 :
                        opt_byte == 8'd3 ? 2'd1 : 2'd2;
reg [7:0] opt_byte;

always @(posedge clk) begin
    if( rst ) begin
        pressed_d <= 8'd0;
        step      <= 4'd0;
        timer     <= 22'd0;
        used      <= 1'b0;
        state     <= S_IDLE;
        pwr_byte  <= 8'd0;
        opt_byte  <= 8'd0;
        meter_saved <= 8'd0;
        presented <= 1'b0;
        item      <= 2'd0;
        opt_grants <= 2'd0;
        frames    <= 3'd0;
        hold_d    <= 1'b0;
        sounded   <= 1'b0;
        suppress_r <= 1'b0;
        suppress_tail <= 3'd0;
        triggered <= 1'b0;
        snd_req   <= 1'b0;
    end else begin
        pressed_d <= pressed;
        triggered <= 1'b0;
        snd_req   <= 1'b0;
        hold_d    <= hold_timer;

        if( rearm )
            used <= 1'b0;

        // Pause engaged after acceptance but before the program
        // could sound the first item: confirm now, in pause, and
        // filter the resumed grant's activation sounds.
        if( hold_timer & ~hold_d & state != S_IDLE & !sounded ) begin
            snd_req    <= 1'b1;
            sounded    <= 1'b1;
            suppress_r <= 1'b1;
            suppress_tail <= 3'd0;
        end

        // Filtering outlives the grant by a few running frames:
        // the streamer sends one queued byte per frame, so the
        // last item's activation byte can trail the FSM.
        if( suppress_r & state == S_IDLE & frame_tick & !hold_timer ) begin
            if( suppress_tail == 3'd0 )
                suppress_r <= 1'b0;
            else
                suppress_tail <= suppress_tail - 3'd1;
        end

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
                    presented <= 1'b0;
                    triggered <= 1'b1;
                    sounded   <= hold_timer;
                    suppress_r <= hold_timer;
                    suppress_tail <= 3'd0;
                    if( hold_timer ) snd_req <= 1'b1;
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

        // --- grant FSM (frozen in pause / menu, aborted on game over) ---
        // The RAM read is synchronous: the address must be granted
        // for one full cycle before ram_q holds its byte, so the
        // capture states wait for `presented` (a grant gap while
        // the CPU retakes the RAM restarts that wait).
        if( !ingame && state != S_IDLE ) begin
            state      <= S_IDLE;
            suppress_r <= 1'b0;
        end else if( enable && !hold_timer ) begin
            case( state )
                S_RD_PWR:  if( grant ) begin
                               state <= S_RD_PWR2; presented <= 1'b1;
                           end
                S_RD_PWR2: if( grant ) begin
                               if( presented ) begin
                                   pwr_byte <= ram_q;
                                   state <= S_RD_OPT; presented <= 1'b0;
                               end else presented <= 1'b1;
                           end else presented <= 1'b0;
                S_RD_OPT:  if( grant ) begin
                               state <= S_RD_OPT2; presented <= 1'b1;
                           end
                S_RD_OPT2: if( grant ) begin
                               if( presented ) begin
                                   opt_byte <= ram_q;
                                   state <= S_RD_MTR; presented <= 1'b0;
                               end else presented <= 1'b1;
                           end else presented <= 1'b0;
                S_RD_MTR:  if( grant ) begin
                               state <= S_RD_MTR2; presented <= 1'b1;
                           end
                S_RD_MTR2: if( grant ) begin
                               if( presented ) begin
                                   meter_saved <= ram_q;
                                   presented <= 1'b0;
                                   opt_grants <= opt_needed;
                                   if( !pwr_byte[1] ) begin
                                       item <= 2'd0; state <= S_WRITE;
                                   end else if( opt_needed != 2'd0 ) begin
                                       item <= 2'd1; state <= S_WRITE;
                                   end else if( !pwr_byte[5] ) begin
                                       item <= 2'd2; state <= S_WRITE;
                                   end else begin
                                       // Already full: nothing to
                                       // grant, but the accepted
                                       // code still sounds.
                                       state <= S_IDLE;
                                       if( !sounded ) snd_req <= 1'b1;
                                       sounded <= 1'b1;
                                       if( suppress_r )
                                           suppress_tail <= 3'd4;
                                   end
                               end else presented <= 1'b1;
                           end else presented <= 1'b0;
                S_WRITE:   if( grant ) begin
                               state <= S_POWER; frames <= 3'd0;
                           end
                S_POWER:   if( frame_tick ) begin
                               if( frames == 3'd2 ) begin
                                   state <= S_GAP; frames <= 3'd0;
                                   sounded <= 1'b1; // program queued it
                               end else frames <= frames + 3'd1;
                           end
                S_GAP:     if( frame_tick ) begin
                               if( frames == 3'd2 ) begin
                                   frames <= 3'd0;
                                   if( item == 2'd0 ) begin
                                       if( opt_grants != 2'd0 ) begin
                                           item <= 2'd1; state <= S_WRITE;
                                       end else if( !pwr_byte[5] ) begin
                                           item <= 2'd2; state <= S_WRITE;
                                       end else state <= S_RESTORE;
                                   end else if( item == 2'd1 ) begin
                                       opt_grants <= opt_grants - 2'd1;
                                       if( opt_grants > 2'd1 )
                                           state <= S_WRITE;
                                       else if( !pwr_byte[5] ) begin
                                           item <= 2'd2; state <= S_WRITE;
                                       end else state <= S_RESTORE;
                                   end else
                                       state <= S_RESTORE;
                               end else frames <= frames + 3'd1;
                           end
                S_RESTORE: if( grant ) begin
                               state <= S_IDLE;
                               if( suppress_r ) suppress_tail <= 3'd4;
                           end
                default:   ; // S_IDLE: detector may start the FSM
            endcase
        end else
            presented <= 1'b0;
    end
end

endmodule

/*

Gradius Pocket addition (fork-only): Konami Code success sound.

Syl chose the game's own power-up activation sound as the code
confirmation, audible immediately even while button-paused, so
the sequence can be entered calmly in pause and confirmed
without resuming. The program plays that sound by enqueueing
index 0x1e in its sound queue; the streamer then writes the
single command byte 0x1e to the sound latch at 0x5c001 and
toggles /SOUND_ON (latch at 0x5e004) to interrupt the Z80.
Verified identical in Nemesis, Nemesis World and Gradius Japan
(move.b #$1e,D7 before the enqueue jump in all three programs,
and by 68000 simulation of a real power-up activation).

This module replays exactly that latch sequence with byte 0x1e,
so the Z80 driver plays its own power-up sound over the music,
which keeps running in normal play. It is only requested when
the program cannot sound the grant itself (button pause, or
equipment already full): in normal play the program's own grant
handlers play the sound for every item. While suppress_1e is up
(the resumed grant after a pause confirmation) the program's
own 0x1e bytes are swallowed -- /DATA held high so the byte is
never latched and /SOUND_ON held high through the streamer's
toggle so no interrupt edge reaches the Z80 -- so the
confirmation is heard exactly once. It only injects after the
sound latch has been idle (/DATA and /SOUND_ON both high) for a
sustained guard interval, so it can never interleave with the
program streamer's own byte sequence (which runs once per
frame and completes in a few CPU cycles); any program sound
activity restarts the guard. While the Pocket menu is open the
request is held, never injected under the menu.

snd_window stays up for 40 frames from the injection: in button
pause the game shell ungates the sound clocks and unmutes the
outputs for that window only, so the confirmation is heard at
once while the game image stays frozen and dimmed. The grant
itself is immediate in pause too (the RAM injection does not
need the game loop), and no second sound plays on resume: the
request is consumed by the single injection. A code entered
with the equipment already full still plays the sound, since
the once-per-life allowance was spent and accepted.

This file license is GNU GPLv3.
*/

module jtnemsis_konami_snd(
    input         rst,
    input         clk,
    input         req,          // one-cycle pulse from jtnemsis_konami
    input         menu_closed,  // Pocket menu closed (dip_pause)
    input         frame_tick,   // one pulse per frame
    input         suppress_1e,  // swallow program 0x1e bytes
    input  [ 7:0] prog_byte,    // program sound byte (cpu_dout low)
    input         data_n_in,    // program /DATA from address decode
    input         sound_on_in,  // program /SOUND_ON latch output
    output        data_n_out,
    output        sound_on_out,
    output        db_override,  // drive sound_db with 0x1e
    output reg    snd_window    // unmute/ungate sound (button pause)
);

localparam [2:0] S_IDLE  = 3'd0,  // waiting for a request
                 S_GUARD = 3'd1,  // latch idle guard interval
                 S_DATA  = 3'd2,  // /DATA low, byte presented
                 S_HOLD  = 3'd3,  // /DATA high again (byte latched)
                 S_IRQLO = 3'd4,  // /SOUND_ON low
                 S_IRQHI = 3'd5;  // /SOUND_ON high (rising edge = IRQ)
reg [2:0]  state;
reg [11:0] guard_cnt;   // idle cycles before injecting
reg [5:0]  phase_cnt;   // cycles per injection phase
reg [5:0]  window_cnt;  // frames left in the sound window
reg        pending;

wire latch_idle = data_n_in & sound_on_in;

// Swallow a program 0x1e while suppressing: hold /DATA high so
// the byte never latches, and hold /SOUND_ON high through the
// streamer's low-then-high toggle so no IRQ edge is produced.
// The swallow ends once the toggle has been observed complete,
// releasing both lines at their idle levels with no edge.
reg swallow, saw_low;
wire prog_1e = suppress_1e & !data_n_in & prog_byte == 8'h1e;
always @(posedge clk) begin
    if( rst ) begin
        swallow <= 1'b0;
        saw_low <= 1'b0;
    end else if( prog_1e ) begin
        swallow <= 1'b1;
        saw_low <= 1'b0;
    end else if( swallow && !sound_on_in )
        saw_low <= 1'b1;
    else if( swallow && saw_low && sound_on_in ) begin
        swallow <= 1'b0;
        saw_low <= 1'b0;
    end
end

assign db_override  = state == S_DATA || state == S_HOLD;
assign data_n_out   = state == S_DATA ? 1'b0 :
                      (swallow || prog_1e) ? 1'b1 : data_n_in;
assign sound_on_out = (state == S_IRQLO) ? 1'b0 :
                      (state == S_IRQHI) ? 1'b1 :
                      (swallow || prog_1e) ? 1'b1 : sound_on_in;

always @(posedge clk) begin
    if( rst ) begin
        state      <= S_IDLE;
        guard_cnt  <= 12'd0;
        phase_cnt  <= 6'd0;
        window_cnt <= 6'd0;
        pending    <= 1'b0;
        snd_window <= 1'b0;
    end else begin
        if( req )
            pending <= 1'b1;

        // Sound window: 40 frames from the injection start.
        if( state == S_GUARD && guard_cnt == 12'd2047 && latch_idle
                && menu_closed ) begin
            snd_window <= 1'b1;
            window_cnt <= 6'd40;
        end else if( frame_tick && window_cnt != 6'd0 ) begin
            window_cnt <= window_cnt - 6'd1;
            if( window_cnt == 6'd1 )
                snd_window <= 1'b0;
        end

        case( state )
            S_IDLE: begin
                guard_cnt <= 12'd0;
                if( pending || req )
                    state <= S_GUARD;
            end
            S_GUARD: begin
                if( !menu_closed || !latch_idle )
                    guard_cnt <= 12'd0;
                else if( guard_cnt == 12'd2047 ) begin
                    state     <= S_DATA;
                    phase_cnt <= 6'd0;
                    pending   <= 1'b0;
                end else
                    guard_cnt <= guard_cnt + 12'd1;
            end
            S_DATA: begin   // present 0x1e, /DATA low
                phase_cnt <= phase_cnt + 6'd1;
                if( phase_cnt == 6'd31 ) begin
                    state     <= S_HOLD;
                    phase_cnt <= 6'd0;
                end
            end
            S_HOLD: begin   // /DATA high: byte latched on the edge
                phase_cnt <= phase_cnt + 6'd1;
                if( phase_cnt == 6'd31 ) begin
                    state     <= S_IRQLO;
                    phase_cnt <= 6'd0;
                end
            end
            S_IRQLO: begin  // /SOUND_ON low, as the streamer does
                phase_cnt <= phase_cnt + 6'd1;
                if( phase_cnt == 6'd31 ) begin
                    state     <= S_IRQHI;
                    phase_cnt <= 6'd0;
                end
            end
            S_IRQHI: begin  // rising edge interrupts the Z80
                phase_cnt <= phase_cnt + 6'd1;
                if( phase_cnt == 6'd31 ) begin
                    state     <= S_IDLE;
                    phase_cnt <= 6'd0;
                end
            end
            default: state <= S_IDLE;
        endcase
    end
end

endmodule

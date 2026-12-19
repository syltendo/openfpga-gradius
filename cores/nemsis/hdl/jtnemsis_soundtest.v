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
//  Sound Test: BGM injection into the sound board link.
//
//  Dedicated Sound Test menu entry only (active-low dipsw[31]
//  mode bit, set by that entry's preset; dipsw[30:27] is the
//  starting track). The first track auto-plays ~1.5 s after
//  reset (the Nemesis Z80 ROM self-initialises; the main
//  program sends no sound-init code), then the D-pad or either
//  analog stick (docked pads) moves the selection instantly --
//  deadzone with hysteresis, auto-repeat while held -- and B
//  toggles play/stop, with no core reset. The game's own sound
//  link is gated once ready, so attract demo SFX do not overlay
//  the music; coin/start are blocked in jtnemsis_game and a
//  black track-list screen replaces the attract demo
//  (jtnemsis_soundtest_overlay). Normal entries never inject:
//  there is no Core Settings track select.
//
//  Track codes were mapped in 68000 simulation (2026-12-19) by
//  logging every write to the sound latch ($5C001) across
//  attract, all seven stages, boss warp, ending, game over and
//  name entry, on Nemesis (World) and Gradius (Japan): both
//  versions use identical codes, so one entry on the Nemesis
//  ROM serves both (the JP board would need its ~24 s upload
//  before injecting). BGM/jingle slots are $40-$4D; $46 is a
//  full-length unused "Spare BGM" and $47 a short unused
//  jingle, both offered here. Code $00 stops all channels,
//  $82 clears the fade flag and prefixes every BGM start in
//  game. The Z80 reads the latch only in its IRQ handler, so
//  each code replicates the game's drain sequence, one code
//  per frame: sound_on_n low, data_n pulse with the code,
//  sound_on_n high (rising edge = Z80 IRQ).
//================================================================================

`default_nettype none

module jtnemsis_soundtest(
    input         clk,
    input         rst,
    input         vblank,
    input         mode,        // dedicated Sound Test entry (~dipsw[31])
    input  [ 3:0] dip_track,   // starting track 1-14, else 1
    input  [ 7:0] db_game,
    input         data_n_game,
    input         sound_on_n_game,
    input         btn_right,   // active-high pressed levels, pad 1
    input         btn_left,
    input         btn_down,
    input         btn_up,
    input         btn_b,
    input  [15:0] joyana_l,    // {Y,X} signed bytes, centre 0
    input  [15:0] joyana_r,
    output [ 7:0] db,
    output        data_n,
    output        sound_on_n,
    output [ 3:0] track,       // current track 1-14 (overlay)
    output        playing,
    output        ready_o
);

function [7:0] track_code(input [3:0] t);
    case( t )
        4'd1:  track_code = 8'h40; // Credit
        4'd2:  track_code = 8'h41; // Beginning of the History
        4'd3:  track_code = 8'h4b; // Challenger 1985
        4'd4:  track_code = 8'h42; // Beat Back
        4'd5:  track_code = 8'h44; // Blank Mask
        4'd6:  track_code = 8'h45; // Free Flyer
        4'd7:  track_code = 8'h4c; // Mazed Music
        4'd8:  track_code = 8'h43; // Mechanical Globule
        4'd9:  track_code = 8'h4d; // Final Attack
        4'd10: track_code = 8'h49; // Aircraft Carrier
        4'd11: track_code = 8'h48; // Game Over
        4'd12: track_code = 8'h4a; // Historic Soldier
        4'd13: track_code = 8'h46; // Spare BGM (unused)
        4'd14: track_code = 8'h47; // Unused jingle
        default: track_code = 8'h00;
    endcase
endfunction

function [3:0] track_next(input [3:0] t);
    track_next = t >= 4'd14 ? 4'd1 : t + 4'd1;
endfunction

function [3:0] track_prev(input [3:0] t);
    track_prev = t <= 4'd1 ? 4'd14 : t - 4'd1;
endfunction

reg        vblank_d;
reg [10:0] frames;
reg        done;
reg [17:0] pulse;
reg        active;
reg [ 7:0] pulse_code;
reg [ 3:0] track_reg;
reg        playing_reg;
reg [ 4:0] btn_d;
// Code sequence engine: one code per frame, like the game's
// drain. Play = $00,$82,code; stop = $00.
reg        seq_pending;
reg [ 1:0] seq_step;
reg [ 1:0] seq_len;
reg [ 7:0] seq_code;

assign track   = track_reg;
assign playing = playing_reg;

// The Nemesis sound ROM self-initialises at reset and the main
// program sends no sound-init code; ~90 frames is a comfortable
// margin before the first injection and link gating.
wire ready = frames >= 11'd90;
assign ready_o = ready & mode;
wire auto_want = mode & playing_reg & ~done & ready & ~seq_pending;

wire [4:0] btn = {btn_b, btn_up, btn_down, btn_left, btn_right};
wire [4:0] btn_edge = btn & ~btn_d;
wire ev_play = mode & btn_edge[4];                 // B

// Navigation: D-pad levels OR either analog stick past a
// deadzone (signed axes, centre 0, right/down positive).
// Hysteresis: a direction engages beyond +/-48 and releases
// inside +/-24, so a resting or drifting stick cannot wander
// the selection. While held, the step repeats after ~350 ms
// and then every ~120 ms (frame-counted on vblank).
wire signed [7:0] ana_lx = joyana_l[ 7:0];
wire signed [7:0] ana_ly = joyana_l[15:8];
wire signed [7:0] ana_rx = joyana_r[ 7:0];
wire signed [7:0] ana_ry = joyana_r[15:8];
wire ana_next_on  = ana_lx >  8'sd48 || ana_ly >  8'sd48 ||
                    ana_rx >  8'sd48 || ana_ry >  8'sd48;
wire ana_next_off = ana_lx <  8'sd24 && ana_ly <  8'sd24 &&
                    ana_rx <  8'sd24 && ana_ry <  8'sd24;
wire ana_prev_on  = ana_lx < -8'sd48 || ana_ly < -8'sd48 ||
                    ana_rx < -8'sd48 || ana_ry < -8'sd48;
wire ana_prev_off = ana_lx > -8'sd24 && ana_ly > -8'sd24 &&
                    ana_rx > -8'sd24 && ana_ry > -8'sd24;
reg ana_next_held, ana_prev_held;
always @(posedge clk) begin
    if( rst || !mode ) begin
        ana_next_held <= 1'b0;
        ana_prev_held <= 1'b0;
    end else begin
        if( ana_next_on )       ana_next_held <= 1'b1;
        else if( ana_next_off ) ana_next_held <= 1'b0;
        if( ana_prev_on )       ana_prev_held <= 1'b1;
        else if( ana_prev_off ) ana_prev_held <= 1'b0;
    end
end
wire nav_next = mode & (btn_right | btn_down | ana_next_held);
wire nav_prev = mode & (btn_left  | btn_up   | ana_prev_held);
reg        nav_next_d, nav_prev_d;
reg [ 5:0] nav_timer;
reg        ev_next_r, ev_prev_r;
// D-pad presses step immediately on the button edge (a tap
// shorter than a frame must not be lost); the frame FSM below
// handles stick steps and auto-repeat for both. fired_* stops
// the frame FSM from stepping a second time for a held D-pad
// press that already stepped on its edge.
wire dpad_next_edge = mode & (btn_edge[0] | btn_edge[2]);
wire dpad_prev_edge = mode & (btn_edge[1] | btn_edge[3]);
reg  fired_next, fired_prev;
wire ev_next = ev_next_r | dpad_next_edge;
wire ev_prev = ev_prev_r | (dpad_prev_edge & ~dpad_next_edge);
always @(posedge clk) begin
    if( rst ) begin
        fired_next <= 1'b0;
        fired_prev <= 1'b0;
    end else begin
        if( dpad_next_edge )       fired_next <= 1'b1;
        else if( vblank & ~vblank_d ) fired_next <= 1'b0;
        if( dpad_prev_edge )       fired_prev <= 1'b1;
        else if( vblank & ~vblank_d ) fired_prev <= 1'b0;
    end
end
always @(posedge clk) begin
    ev_next_r <= 1'b0;
    ev_prev_r <= 1'b0;
    if( rst ) begin
        nav_next_d <= 1'b0;
        nav_prev_d <= 1'b0;
        nav_timer  <= 6'd0;
    end else if( vblank & ~vblank_d ) begin
        nav_next_d <= nav_next;
        nav_prev_d <= nav_prev;
        if( (nav_next & ~nav_next_d & ~fired_next) ||
            (nav_prev & ~nav_prev_d & ~fired_prev) ) begin
            // Fresh stick push (or direction change): step now.
            ev_next_r <= nav_next & ~nav_next_d & ~fired_next;
            ev_prev_r <= nav_prev & ~nav_prev_d & ~fired_prev &
                         ~(nav_next & ~nav_next_d & ~fired_next);
            nav_timer <= 6'd0;
        end else if( nav_next || nav_prev ) begin
            if( nav_timer == 6'd21 || nav_timer == 6'd28 ||
                nav_timer == 6'd35 || nav_timer == 6'd42 ) begin
                ev_next_r <= nav_next;
                ev_prev_r <= nav_prev & ~nav_next;
            end
            if( nav_timer != 6'd42 ) nav_timer <= nav_timer + 6'd1;
            else                     nav_timer <= 6'd35;
        end else begin
            nav_timer <= 6'd0;
        end
    end
end


always @(posedge clk) begin
    vblank_d <= vblank;
    btn_d    <= btn;
    if( rst ) begin
        frames      <= 11'd0;
        done        <= 1'b0;
        pulse       <= 18'd0;
        active      <= 1'b0;
        pulse_code  <= 8'd0;
        seq_pending <= 1'b0;
        seq_step    <= 2'd0;
        seq_len     <= 2'd0;
        seq_code    <= 8'd0;
        track_reg   <= (dip_track >= 4'd1 && dip_track <= 4'd14)
                       ? dip_track : 4'd1;
        playing_reg <= 1'b1;
    end else begin
        if( vblank & ~vblank_d & frames != 11'h7ff )
            frames <= frames + 11'd1;
        // Pulse engine: one code, four ~1.3 ms phases.
        if( active ) begin
            pulse <= pulse + 18'd1;
            if( pulse == 18'd262143 ) active <= 1'b0;
        end else if( seq_pending & vblank & ~vblank_d ) begin
            active     <= 1'b1;
            pulse      <= 18'd0;
            pulse_code <= seq_step == 2'd0 ? 8'h00 :
                          seq_step == 2'd1 ? 8'h82 : seq_code;
            if( seq_step + 2'd1 >= seq_len ) begin
                seq_pending <= 1'b0;
                seq_step    <= 2'd0;
            end else begin
                seq_step <= seq_step + 2'd1;
            end
        end
        // Selection events queue a fresh sequence (pre-ready
        // changes just move the selection; auto-play follows).
        if( ev_next || ev_prev ) begin
            track_reg   <= ev_next ? track_next(track_reg)
                                   : track_prev(track_reg);
            playing_reg <= 1'b1;
            if( ready ) begin
                seq_pending <= 1'b1;
                seq_step    <= 2'd0;
                seq_len     <= 2'd3;
                seq_code    <= track_code(
                    ev_next ? track_next(track_reg)
                            : track_prev(track_reg));
                done        <= 1'b1;
            end
        end else if( ev_play ) begin
            playing_reg <= ~playing_reg;
            if( ready ) begin
                seq_pending <= 1'b1;
                seq_step    <= 2'd0;
                seq_len     <= playing_reg ? 2'd1 : 2'd3;
                seq_code    <= track_code(track_reg);
                done        <= 1'b1;
            end
        end else if( auto_want ) begin
            seq_pending <= 1'b1;
            seq_step    <= 2'd0;
            seq_len     <= 2'd3;
            seq_code    <= track_code(track_reg);
            done        <= 1'b1;
        end
    end
end

// In dedicated mode, once ready, gate the game's sound link
// entirely: attract demo SFX would otherwise overlay the music
// and the demo cycle's $00 would stop it. Idle link state is
// data_n/sound_on_n high, as between the game's own sends.
wire gate_game = mode & ready;

// Four phases per code, replicating the game's drain writes:
// sound_on_n low, data_n low with the code on the bus (the
// sound board captures it on data_n rising), data_n high, then
// sound_on_n high (rising edge raises the Z80 IRQ, which reads
// the latched code).
wire [1:0] phase = pulse[17:16];
assign db         = active    ? pulse_code :
                    gate_game ? 8'h00      : db_game;
assign data_n     = active    ? (phase != 2'd1) :
                    gate_game ? 1'b1       : data_n_game;
assign sound_on_n = active    ? (phase == 2'd3) :
                    gate_game ? 1'b1       : sound_on_n_game;

endmodule

`default_nettype wire

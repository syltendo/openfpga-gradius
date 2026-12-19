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
//  Two ways in, same injection mechanism:
//  - Core Settings track select (dipsw[30:27], 0 = Off): the
//    selected track is injected once attract mode is up (~8.5 s
//    after reset, 1 s after the program's own sound init at
//    ~7.5 s, detected on the game link) and again ~5 s after
//    each game over. Injection never happens while a game runs
//    (ingame shadow from jtsala_main); starting a game retakes
//    the music with the game's own stage BGM command.
//  - Dedicated Sound Test menu entries (dipsw[31] mode bit, set
//    by those entries' presets): the first track auto-plays
//    after boot, then Left/Right (or Up/Down) change track
//    instantly and B toggles play/stop, with no core reset.
//    The game's own sound link is gated once its sound init
//    has passed, so attract demo SFX/voices do not overlay the
//    music; coin/start are blocked in jtsalamand_game, so the
//    attract loop runs forever as a listening screen.
//
//  Track codes were mapped in 68000 simulation by logging every
//  write to the sound latch ($0C0001) across attract, all six
//  stages, bosses, ending and game over, on Salamander (D),
//  Life Force (US) and Life Force (Japan): Salamander/Life
//  Force US share one code set, Life Force Japan (japan) has
//  another, with its own stage 2/4/5 themes (Thunderbolt /
//  Slash Fighter / Combat) and no mapped Peace Again, so track
//  8 is skipped there. Jingles play once; stage/boss themes
//  loop in the sound driver as in game. Code 00 is the sound
//  driver's stop command (the program sends FF, FF, 00 for
//  sound init/stop at boot).
//================================================================================

`default_nettype none

module jtsala_soundtest(
    input         clk,
    input         rst,
    input         vblank,
    input         mode,        // dedicated Sound Test entry (dipsw[31])
    input         japan,       // Life Force (Japan) code set / titles
    input         ingame,
    input  [ 3:0] dip_track,   // Core Settings track select, 0 = Off
    input  [ 7:0] sndcode_game,
    input         sndint_game,
    input         btn_right,   // active-high pressed levels, pad 1
    input         btn_left,
    input         btn_down,
    input         btn_up,
    input         btn_b,
    output [ 7:0] sndcode,
    output        sndint,
    output [ 3:0] track,       // current track 1-9 (overlay)
    output        playing
);

function [7:0] track_code(input [3:0] t, input jp);
    if( jp ) begin // Life Force (Japan)
        case( t )
            4'd1: track_code = 8'h07; // Power of Anger
            4'd2: track_code = 8'h09; // Thunderbolt
            4'd3: track_code = 8'h17; // Planet Ratis
            4'd4: track_code = 8'h1f; // Slash Fighter
            4'd5: track_code = 8'h0c; // Combat
            4'd6: track_code = 8'h1d; // Destroy Them All
            4'd7: track_code = 8'h16; // Poison of Snake (boss)
            4'd8: track_code = 8'h18; // Peace Again unmapped -> Crystal Forever
            4'd9: track_code = 8'h18; // Crystal Forever (game over)
            default: track_code = 8'h00;
        endcase
    end else begin // Salamander / Life Force (US)
        case( t )
            4'd1: track_code = 8'h46; // Power of Anger
            4'd2: track_code = 8'h49; // Fly High
            4'd3: track_code = 8'h56; // Planet Ratis
            4'd4: track_code = 8'h43; // Starfield
            4'd5: track_code = 8'h42; // Burn the Wind
            4'd6: track_code = 8'h5c; // Destroy Them All
            4'd7: track_code = 8'h55; // Poison of Snake (boss)
            4'd8: track_code = 8'h47; // Peace Again (ending)
            4'd9: track_code = 8'h57; // Crystal Forever (game over)
            default: track_code = 8'h00;
        endcase
    end
endfunction

function [3:0] track_next(input [3:0] t, input jp);
    if( t >= 4'd9 )      track_next = 4'd1;
    else if( jp && t == 4'd7 ) track_next = 4'd9; // skip unmapped Peace Again
    else                 track_next = t + 4'd1;
endfunction

function [3:0] track_prev(input [3:0] t, input jp);
    if( t <= 4'd1 )      track_prev = 4'd9;
    else if( jp && t == 4'd9 ) track_prev = 4'd7;
    else                 track_prev = t - 4'd1;
endfunction

reg        vblank_d;
reg        sndint_d;
reg [10:0] frames;       // vblank count since reset / game over / init
reg        done;         // injected for this attract spell (setting mode)
reg        init_ff;      // program sent FF (sound init) this boot
reg        init_done;    // program then sent 00: sound board ready
reg        boot_done;    // first attract spell of this boot is over
reg [17:0] pulse;        // injection pulse phase counter (~5 ms)
reg        active;
reg [ 7:0] pulse_code;
reg [ 3:0] track_reg;
reg        playing_reg;
reg [ 4:0] btn_d;

assign track   = track_reg;
assign playing = playing_reg;

// Inject as early as safely possible. The program's own sound
// init (FF, FF, 00) lands at frame ~451 (~7.5 s) on all five
// versions; injecting before it would be stopped by that 00.
// Detect the sequence on the game link and inject 60 frames
// (~1 s) after it, so the track starts at ~8.5 s instead of
// waiting out a fixed 660-frame (~11 s) margin. The 660-frame
// path remains as a fallback if the sequence is ever missed.
// After a game over (setting mode), wait 300 frames (~5 s) so
// the game-over jingle is not cut short.
wire ready = init_done & (frames >= 11'd60);
wire auto_want = mode ? (playing_reg & ~done & (ready | (frames >= 11'd660)))
                      : ((dip_track != 4'd0) & ~ingame & ~done &
                         ( (!boot_done & ready) |
                           (boot_done & (frames >= 11'd300)) |
                           (frames >= 11'd660) ));

wire [4:0] btn = {btn_b, btn_up, btn_down, btn_left, btn_right};
wire [4:0] btn_edge = btn & ~btn_d;
wire ev_next = mode & (btn_edge[0] | btn_edge[2]); // Right / Down
wire ev_prev = mode & (btn_edge[1] | btn_edge[3]); // Left / Up
wire ev_play = mode & btn_edge[4];                 // B

always @(posedge clk) begin
    vblank_d <= vblank;
    sndint_d <= sndint_game;
    btn_d    <= btn;
    if( rst ) begin
        frames      <= 11'd0;
        done        <= 1'b0;
        init_ff     <= 1'b0;
        init_done   <= 1'b0;
        boot_done   <= 1'b0;
        pulse       <= 18'd0;
        active      <= 1'b0;
        pulse_code  <= 8'd0;
        // Dedicated entries preset dip_track to the first track;
        // a track chosen in Core Settings is honoured as the
        // starting track. Track 8 does not exist on Life Force
        // (Japan).
        track_reg   <= dip_track == 4'd0 ? 4'd1 :
                       (japan && dip_track == 4'd8) ? 4'd9 : dip_track;
        playing_reg <= 1'b1;
    end else begin
        // Sound-init sequence detection on the game's own link:
        // a sndint rise carrying FF, then a later rise carrying 00.
        if( sndint_game & ~sndint_d & ~init_done ) begin
            if( sndcode_game == 8'hff )
                init_ff <= 1'b1;
            else if( sndcode_game == 8'h00 && init_ff ) begin
                init_done <= 1'b1;
                frames    <= 11'd0;
            end
        end
        if( ingame && !mode ) begin
            frames    <= 11'd0;
            done      <= 1'b0;
            boot_done <= 1'b1;
        end else if( vblank & ~vblank_d & frames != 11'h7ff &&
                     !(sndint_game & ~sndint_d & ~init_done &&
                       sndcode_game == 8'h00 && init_ff) ) begin
            frames <= frames + 11'd1;
        end
        // Injection pulse engine: one trigger at a time, ~5 ms.
        if( active ) begin
            pulse <= pulse + 18'd1;
            if( pulse == 18'd262143 ) begin
                active    <= 1'b0;
                done      <= 1'b1;
                boot_done <= 1'b1;
            end
        end else if( ev_next || ev_prev ) begin
            track_reg   <= ev_next ? track_next(track_reg, japan)
                                   : track_prev(track_reg, japan);
            playing_reg <= 1'b1;
            if( ready ) begin
                active     <= 1'b1;
                pulse      <= 18'd0;
                pulse_code <= track_code(
                    ev_next ? track_next(track_reg, japan)
                            : track_prev(track_reg, japan), japan);
                done       <= 1'b1;
            end
        end else if( ev_play ) begin
            playing_reg <= ~playing_reg;
            if( ready ) begin
                active     <= 1'b1;
                pulse      <= 18'd0;
                pulse_code <= playing_reg ? 8'h00
                                          : track_code(track_reg, japan);
                done       <= 1'b1;
            end
        end else if( auto_want ) begin
            active     <= 1'b1;
            pulse      <= 18'd0;
            pulse_code <= track_code(mode ? track_reg : dip_track, japan);
        end
    end
end

// In dedicated mode, once the program's sound init has passed,
// gate its sound link entirely: attract demo SFX and voices
// would otherwise overlay the music. Before init_done the link
// passes through so the FF/00 init reaches the sound board.
wire gate_game = mode & init_done;

// Three phases: sndint low, then code + sndint high (the sound
// board edge-detects the rise), then low again. The game pulses
// sndint for a few NOPs; ~1.7 ms per phase is comfortably inside
// what the Z80 IRQ handler accepts, and the mux only overrides
// the link for the ~5 ms of the pulse.
wire phase_hi = active & (pulse[17:16] == 2'd1);
assign sndcode = active    ? pulse_code :
                 gate_game ? 8'h00      : sndcode_game;
assign sndint  = active    ? phase_hi   :
                 gate_game ? 1'b0       : sndint_game;

endmodule

`default_nettype wire

/* SPDX-License-Identifier: GPL-3.0-or-later
   Button pause (R) for the Bomberman Pocket core.

   Pressing R freezes the game through the same pause_rq path as
   the Pocket menu pause (vblank interrupt gate in m90.sv, sound
   clocks gated), but the frozen image stays visible, dimmed to
   exactly 3/4 brightness per channel so the pause reads at a
   glance, and the audio output is muted. Pressing R again
   resumes at full brightness with the music. Either pad can
   pause (handheld pad 1, docked pad 2 in co-op).

   R presses are ignored while the Pocket menu is open
   (dip_pause low): opening the menu during a button pause
   stacks the menu pause (plain black, no JT logo) on top, and
   closing it returns to the dimmed frozen image until R is
   pressed again. A reset clears the pause, so a
   settings-change reboot from the menu always boots running,
   never stuck paused. Attract and service mode pause like a
   game. */

module jtm90_pause(
    input         clk,
    input         rst,
    input         pause_btn,  // R pressed level, either pad
    input         dip_pause,  // jtframe pause, active-low (low in menu)
    input  [ 7:0] r_in,
    input  [ 7:0] g_in,
    input  [ 7:0] b_in,
    input  [15:0] al_in,
    input  [15:0] ar_in,
    output        btn_paused, // button pause active
    output [ 7:0] r_out,
    output [ 7:0] g_out,
    output [ 7:0] b_out,
    output [15:0] al_out,
    output [15:0] ar_out
);

reg paused_r;
reg pause_btn_d;
assign btn_paused = paused_r;

always @(posedge clk) begin
    if( rst ) begin
        paused_r    <= 1'b0;
        pause_btn_d <= 1'b0;
    end else begin
        pause_btn_d <= pause_btn;
        if( pause_btn & ~pause_btn_d & dip_pause )
            paused_r <= ~paused_r;
    end
end

// Exact 3/4 scaling per channel, no colour shift. The dim only
// applies with the Pocket menu closed: in the menu the plain
// black background wins, exactly as before this feature.
function [7:0] dim75;
    input [7:0] c;
    reg [9:0] t;
    begin
        t = {2'b00, c} + {1'b0, c, 1'b0};
        dim75 = t[9:2];
    end
endfunction

wire dim = paused_r & dip_pause;
assign r_out  = dim ? dim75(r_in) : r_in;
assign g_out  = dim ? dim75(g_in) : g_in;
assign b_out  = dim ? dim75(b_in) : b_in;
assign al_out = paused_r ? 16'd0 : al_in;
assign ar_out = paused_r ? 16'd0 : ar_in;

endmodule

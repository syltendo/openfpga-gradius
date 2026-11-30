/* SPDX-License-Identifier: GPL-3.0-or-later
   Quarth / Block Hole colour mixer and palette, from decoryah's
   MiSTer core (Arcade-BlockHole_MiSTer, GPL-3.0), following MAME's
   screen_update for the board:
     layer B (tilemap 2) opaque at the back, layer A (tilemap 1),
     the sprites, the fix layer (tilemap 0) in front;
     a sprite whose colour bit 4 is set is behind layer A's opaque
     pixels; pen 15 of a sprite whose colour bit 7 is set is a
     shadow (MAME's 0.6 factor).
   The palette is 1,024 xBGR_555 entries, two bytes each, high byte
   first, at CPU 5800-5FFF: the CPU's even and odd bytes live in two
   RAMs so the video reads an entry at once. */

module jtquarth_colmix(
    input               rst,
    input               clk,
    input               pxl_cen,

    // CPU interface
    input               pal_we,
    input       [10:0]  cpu_addr,
    input       [ 7:0]  cpu_dout,
    output      [ 7:0]  pal_dout,

    // layer pixels
    input       [ 7:0]  lyrf_pxl,
    input               lyrf_blnk_n,
    input       [11:0]  lyra_pxl,
    input               lyra_blnk_n,
    input       [11:0]  lyrb_pxl,
    input               lyrb_blnk_n,
    input       [11:0]  lyro_pxl,
    input               lyro_blnk_n,
    input               shadow,

    output reg  [ 7:0]  red,
    output reg  [ 7:0]  green,
    output reg  [ 7:0]  blue
);

wire        o_behind = lyro_pxl[8] && lyra_blnk_n; // colour bit 4: behind layer A
reg  [ 9:0] idx;
reg         dim;

always @* begin
    if      (lyrf_blnk_n)               idx = {3'b000, lyrf_pxl[7:5], lyrf_pxl[3:0]};
    else if (lyro_blnk_n && !o_behind)  idx = {2'b11,  lyro_pxl[7:4], lyro_pxl[3:0]};
    else if (lyra_blnk_n)               idx = {3'b010, lyra_pxl[7:5], lyra_pxl[3:0]};
    else                                idx = {3'b100, lyrb_pxl[7:5], lyrb_pxl[3:0]};
    dim = !lyrf_blnk_n && shadow && !o_behind;
end

// ---------------------------------------------------------------- palette
wire [7:0] ph_cpu, pl_cpu, ph_q, pl_q;
reg        pal_a0;

jtframe_dual_ram #(.DW(8), .AW(10)) u_pal_hi(
    .clk0( clk ), .data0( cpu_dout ), .addr0( cpu_addr[10:1] ),
    .we0 ( pal_we && !cpu_addr[0] ), .q0( ph_cpu ),
    .clk1( clk ), .data1( 8'd0 ), .addr1( idx ),
    .we1 ( 1'b0 ), .q1( ph_q )
);
jtframe_dual_ram #(.DW(8), .AW(10)) u_pal_lo(
    .clk0( clk ), .data0( cpu_dout ), .addr0( cpu_addr[10:1] ),
    .we0 ( pal_we && cpu_addr[0] ), .q0( pl_cpu ),
    .clk1( clk ), .data1( 8'd0 ), .addr1( idx ),
    .we1 ( 1'b0 ), .q1( pl_q )
);

always @(posedge clk) pal_a0 <= cpu_addr[0];
assign pal_dout = pal_a0 ? pl_cpu : ph_cpu;

// xBGR_555 to 8 bits a channel (MAME's pal5bit), and MAME's shadow
// (PALETTE_DEFAULT_SHADOW_FACTOR 0.6, here 154 / 256)
wire [14:0] c15 = {ph_q[6:0], pl_q};
function [7:0] ex5( input [4:0] v, input d );
    reg [ 7:0] e;
    reg [15:0] m;
    begin
        e   = {v, v[4:2]};
        m   = e * 8'd154;
        ex5 = d ? m[15:8] : e;
    end
endfunction

// the picture two dots after the layers' pixels (the palette read,
// then one more dot), as in decoryah's core
reg [7:0] r1, g1, b1;
always @(posedge clk) begin
    if( pxl_cen ) begin
        r1 <= ex5(c15[ 4: 0], dim);
        g1 <= ex5(c15[ 9: 5], dim);
        b1 <= ex5(c15[14:10], dim);
        red   <= r1;
        green <= g1;
        blue  <= b1;
    end
end

endmodule

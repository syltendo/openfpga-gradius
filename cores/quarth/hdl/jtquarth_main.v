/* SPDX-License-Identifier: GPL-3.0-or-later
   Quarth / Block Hole (Konami GX973) main board for jtframe.
   Board decode and CPU wiring follow decoryah's MiSTer core
   (Arcade-BlockHole_MiSTer, GPL-3.0), itself written from
   MAME's blockhl.cpp. The ROM lives in SDRAM bank 0; the CPU
   stalls on rom_ok and on the video chips' ROM-read dtack,
   the jtframe pattern used by the Aliens core. */

module jtquarth_main(
    input               rst,
    input               clk,
    input               cen24,
    output              cpu_cen,

    output reg  [15:0]  rom_addr,
    input       [ 7:0]  rom_data,
    output reg          rom_cs,
    input               rom_ok,
    // Work RAM (framework BRAM, addressed by main_addr[12:0])
    output              ram_we,
    input       [ 7:0]  ram_dout,

    output      [ 7:0]  cpu_dout,
    output              cpu_we,
    // cabinet I/O
    input       [ 1:0]  cab_1p,
    input       [ 1:0]  coin,
    input               service,
    input       [ 6:0]  joystick1,
    input       [ 6:0]  joystick2,
    input       [23:0]  dipsw,
    // Pocket additions: button/menu pause freeze, Start Stage
    input               freeze,
    input       [ 3:0]  start_stage,
    output              ingame,

    // From video
    input               rst8,
    input               irq_n,
    input       [ 7:0]  tilesys_dout,
    input       [ 7:0]  objsys_dout,
    input       [ 7:0]  pal_dout,
    input               tilesys_rom_dtack,
    input               obj_romrd,
    input               obj_ok,

    // To video
    output              rmrd,
    output              pal_we,
    output              tilesys_cs,
    output              objsys_cs,
    // To sound
    output reg  [ 7:0]  snd_latch,
    output reg          snd_irq,
    // Debug
    output      [ 7:0]  st_dout
);

wire [ 7:0] cpu_dout_raw;
wire [23:0] cpu_a24;
wire [15:0] A     = cpu_a24[15:0];
wire [ 7:0] lines = cpu_a24[23:16];
wire        dtack;
reg  [ 7:0] cpu_din;
reg         rst_cmb;

assign rmrd     = lines[6];
wire   pal_view = !lines[5];

// ------------------------------------------------------------------ decode
// (decoryah's blockhl_core, from MAME's main_map)
wire io_lat   = (A == 16'h1F84);
wire io_sirq  = (A == 16'h1F88);
wire io_wdog  = (A == 16'h1F8C);
wire io_in    = (A >= 16'h1F94) && (A <= 16'h1F98);
wire io_w     = io_lat | io_sirq | io_wdog;
wire io_sel   = cpu_we ? io_w : io_in;
wire vid_win  = (A[15:14] == 2'b00) && !io_sel;
wire obj_win  = vid_win && ((A[13:3] == 11'b11_1000_0000_0) || (A[13:10] == 4'b1111)); // 3800-3807, 3C00-3FFF
wire obj_cs_w = obj_win && (cpu_we || !rmrd);
wire tile_cs_w= vid_win && !obj_cs_w;
wire pal_cs   = (A[15:11] == 5'b01011) && pal_view;   // 5800-5FFF while bank bit 5 is clear
wire ram_cs   = (A[15:13] == 3'b010) && !pal_cs;      // 4000-5FFF
wire rom_sel  = A[15] || (A[15:13] == 3'b011);        // 6000-7FFF banked, 8000-FFFF fixed

assign tilesys_cs = tile_cs_w;
assign objsys_cs  = obj_cs_w;
assign pal_we     = pal_cs & cpu_we;
assign ram_we     = ram_cs & cpu_we;

// ROM address: banked window translated through the CPU's SETLINES
// output; outside ROM cycles the bus carries the plain CPU address
// (it also addresses the work RAM BRAM and the video chips)
wire [15:0] rom_a = A[15] ? A : {1'b0, lines[1:0], A[12:0]};
always @(*) begin
    rom_cs   = rom_sel && !cpu_we;
    rom_addr = rom_cs ? rom_a : A;
end

// The CPU waits for SDRAM ROM data, for tile-ROM reads through the
// K052109 (its own dtack), and for sprite-ROM reads through the
// K051960 (data ready when the SDRAM bus answers)
wire obj_wait = objsys_cs && !cpu_we && obj_romrd;
assign dtack = (~rom_cs | rom_ok) & tilesys_rom_dtack & (~obj_wait | obj_ok);

// ------------------------------------------------------------------ inputs
// MAME's ports, active low (decoryah's in_p1/in_p2/dsw3 composition).
// jtframe joystick bits: 0 right, 1 left, 2 down, 3 up, 4/5/6 the
// buttons; already active low. Starts/coins/service from jtframe
// are active low too, so they pass through without inversion:
// inverting them made both Starts (and both coins and service)
// read as permanently pressed, auto-starting 2P in Free Play and
// 1P on the first coin (Syl, 2026-12-31).
// One Shoot line on the board: any of the three button bits fires it
// (active-low AND), and it feeds all three of MAME's button bits.
wire shoot1 = joystick1[4] & joystick1[5] & joystick1[6];
wire shoot2 = joystick2[4] & joystick2[5] & joystick2[6];
wire [7:0] in_p1 = { cab_1p[0],
                     shoot1, shoot1, shoot1,
                     joystick1[2], joystick1[3], joystick1[0], joystick1[1] };
wire [7:0] in_p2 = { cab_1p[1],
                     shoot2, shoot2, shoot2,
                     joystick2[2], joystick2[3], joystick2[0], joystick2[1] };
wire [7:0] dsw1  = dipsw[ 7: 0];
wire [7:0] dsw2  = dipsw[15: 8];
wire [7:0] dsw3  = { dipsw[23:20], 1'b1, service, coin[1], coin[0] };

reg [7:0] port_q;
always @(posedge clk) begin
    case (A[3:0])
        4'h4:    port_q <= dsw3;
        4'h5:    port_q <= in_p1;
        4'h6:    port_q <= in_p2;
        4'h7:    port_q <= dsw1;
        default: port_q <= dsw2;
    endcase
end

always @* begin
    cpu_din = 8'hFF;
    if      (io_in)       cpu_din = port_q;
    else if (objsys_cs)   cpu_din = objsys_dout;
    else if (tilesys_cs)  cpu_din = tilesys_dout;
    else if (pal_cs)      cpu_din = pal_dout;
    else if (ram_cs)      cpu_din = ram_dout;
    else if (rom_sel)     cpu_din = rom_data;
end


// ------------------------------------------------------------------
// Pocket addition: Start Stage 0-9 (non-persistent Core Setting on
// spare status bits 27:24, decoded in jtquarth_game). The program
// keeps each player's progress in a BCD byte ($3884 / $3894, tens
// digit = stage, units = area) in the video window, cleared to
// zero by the playfield init, which then immediately re-reads it
// for scroll speed, pattern complexity and the stage display.
// Substituting that single zero write with the chosen stage in the
// tens digit therefore gives a faithful arrival, except for the
// scroll speed ($3883 / $3893), which the program initialises
// from the difficulty rank alone and only increments at stage
// changes: the speed init write is substituted too, with
// min(7, base + stage), the played-game value. Music depends on
// the area digit only, so area 0 needs no work.
//
// Arming is locked to a real game: the program sets $4080 to
// exactly 1 for a real game ($8EF5, both versions) and clears it
// for attract/demo ($8BA1), and writes the difficulty rank to
// $40C2. The exact value matters: the boot RAM test sweeps work
// RAM $4000-$5FFF with 00/55/AA/FF and an incrementing pattern,
// so $4080 sees 00, 55, AA, FF, 80 before the even video RAM
// test (the "RAM G23" chip) writes its 00 pattern over the
// counters $3884/$3894. Decoding any nonzero flag as a game
// armed the substitution during that test, the counters landed
// as stage<<4 instead of 00, and the readback reported
// "RAM G23 BAD" whenever a nonzero Start Stage was selected
// (stage 0 substituted 00 and passed). Only the exact 1 the
// program writes for a real game arms; every other flag write
// disarms. A rising game flag arms both players;
// a speed init write (value = rank, or rank-1 in versus) re-arms
// that player, which covers player 2 joining mid-game. Continue
// and life loss never clear the counter, so they keep the current
// stage. The stage-end BCD increment (99 -> 00 at the ending)
// cannot be substituted: by then the arm is long consumed, and
// the speed increment writes base+stage+1, never a base value.
wire        flag_wr  = cpu_we && ram_cs && A == 16'h4080;
wire        rank_wr  = cpu_we && ram_cs && A == 16'h40c2;
wire        cnt1_wr  = cpu_we && A == 16'h3884 && cpu_dout_raw == 8'h00;
wire        cnt2_wr  = cpu_we && A == 16'h3894 && cpu_dout_raw == 8'h00;
wire        spd1_wr  = cpu_we && A == 16'h3883;
wire        spd2_wr  = cpu_we && A == 16'h3893;

reg         ingame_r;
reg  [ 1:0] rank_r;
reg         arm1, arm2;
reg         cnt1_wr_d, cnt2_wr_d;
assign ingame = ingame_r;

wire [3:0]  stage_cap = start_stage > 4'd9 ? 4'd9 : start_stage;
wire        spd1_init = spd1_wr && ingame_r &&
                        (cpu_dout_raw[1:0] == rank_r ||
                         cpu_dout_raw == {6'd0, rank_r} - 8'd1) &&
                        cpu_dout_raw < 8'd4;
wire        spd2_init = spd2_wr && ingame_r &&
                        (cpu_dout_raw[1:0] == rank_r ||
                         cpu_dout_raw == {6'd0, rank_r} - 8'd1) &&
                        cpu_dout_raw < 8'd4;
wire [4:0]  spd1_sum  = {1'b0, cpu_dout_raw[3:0]} + {1'b0, stage_cap};
wire [4:0]  spd2_sum  = {1'b0, cpu_dout_raw[3:0]} + {1'b0, stage_cap};

always @(posedge clk) begin
    if( rst ) begin
        ingame_r  <= 1'b0;
        rank_r    <= 2'd0;
        arm1      <= 1'b0;
        arm2      <= 1'b0;
        cnt1_wr_d <= 1'b0;
        cnt2_wr_d <= 1'b0;
    end else begin
        cnt1_wr_d <= cnt1_wr;
        cnt2_wr_d <= cnt2_wr;
        if( rank_wr ) rank_r <= cpu_dout_raw[1:0];
        if( flag_wr ) begin
            // Exact 1 only: the boot RAM test writes 55/AA/FF/80
            // to $4080 (see above) and must never read as a game.
            ingame_r <= cpu_dout_raw == 8'd1;
            if( cpu_dout_raw == 8'd1 && !ingame_r ) begin
                arm1 <= 1'b1;
                arm2 <= 1'b1;
            end
            if( cpu_dout_raw != 8'd1 ) begin
                arm1 <= 1'b0;
                arm2 <= 1'b0;
            end
        end
        if( spd1_init ) arm1 <= 1'b1;
        if( spd2_init ) arm2 <= 1'b1;
        // Disarm on the falling edge of the counter write strobe,
        // so the substitution holds for the whole write cycle.
        if( cnt1_wr_d && !cnt1_wr && arm1 ) arm1 <= 1'b0;
        if( cnt2_wr_d && !cnt2_wr && arm2 ) arm2 <= 1'b0;
    end
end

assign cpu_dout = cnt1_wr && arm1 && ingame_r ? {stage_cap, 4'd0} :
                  cnt2_wr && arm2 && ingame_r ? {stage_cap, 4'd0} :
                  spd1_init ? (spd1_sum > 5'd7 ? 8'd7 : {3'd0, spd1_sum}) :
                  spd2_init ? (spd2_sum > 5'd7 ? 8'd7 : {3'd0, spd2_sum}) :
                  cpu_dout_raw;

// ------------------------------------------------------------------ sound
always @(posedge clk, posedge rst) begin
    if( rst ) begin
        snd_latch <= 8'd0;
        snd_irq   <= 1'b0;
    end else begin
        snd_irq <= cpu_we && io_sirq;
        if( cpu_we && io_lat ) snd_latch <= cpu_dout_raw;
    end
end

assign st_dout = lines;

// ------------------------------------------------------------------ CPU
always @(posedge clk) rst_cmb <= rst | rst8;

jtkcpu u_cpu(
    .rst    ( rst_cmb   ),
    .clk    ( clk       ),
    .cen2   ( cen24     ),
    .cen_out( cpu_cen   ),

    .halt   ( 1'b0      ),
    .dtack  ( dtack     ),
    .nmi_n  ( 1'b1      ),
    .irq_n  ( irq_n | freeze ),
    .firq_n ( 1'b1      ),
    .pcbad  (           ),
    .buserror(          ),

    .din    ( cpu_din   ),
    .dout   ( cpu_dout_raw ),
    .addr   ( cpu_a24   ),
    .we     ( cpu_we    )
);

endmodule

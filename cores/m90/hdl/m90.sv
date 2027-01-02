//============================================================================
//  Irem M90 for MiSTer FPGA - Main module
//
//  Copyright (C) 2023 Martin Donlon
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 2 of the License, or (at your option)
//  any later version.
//
//  This program is distributed in the hope that it will be useful, but WITHOUT
//  ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
//  FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for
//  more details.
//
//  You should have received a copy of the GNU General Public License along
//  with this program; if not, write to the Free Software Foundation, Inc.,
//  51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA.
//============================================================================

import board_pkg::*;

// Power Boost session gate + init-value substitution decode.
// Factored out of m90 so the gate sequences (credit arm,
// Vs clear, Normal re-arm, per-layout init bursts) can be
// unit-tested without a full game simulation; see
// ver/bbmanw/tb_power_boost_gate.v.
module power_boost_gate (
    input clk_sys,
    input reset_n,
    input power_boost,
    input unlimited_lives,
    input world_game,
    input dyn_game,
    input jpn_game,
    input boot_done,
    input credit_arm,
    input credit_seen,
    input feat_wr_lo,
    input feat_wr_hi,
    input [15:0] feat_addr,
    input [7:0] feat_lo,
    input [7:0] feat_hi,
    output reg boost_armed,
    output flame_sub_lo,
    output bombs_sub_lo,
    output flame_sub_hi,
    output bombs_sub_hi,
    output count_sub_lo,
    output count_sub_hi,
    output speed_sub_lo,
    output lives_sub_lo,
    output lives_sub_hi,
    output [7:0] lives_sub_val
);
wire world_any_wr = (world_game & feat_wr_lo & (feat_addr == 16'h0B2A)) |
                    (dyn_game   & feat_wr_hi & (feat_addr == 16'h0B1E)) |
                    (jpn_game   & feat_wr_lo & (feat_addr == 16'h0B12));
wire [7:0] world_any_val = feat_wr_hi ? feat_hi : feat_lo;
wire vs_wr = world_any_wr & (world_any_val == 8'd6);
wire normal_wr = world_any_wr & (world_any_val == 8'd0) &
                 boot_done & credit_seen;

wire flame_wr_w = feat_wr_lo & (feat_lo == 8'd2) &
                  ((feat_addr == 16'h0BB6) | (feat_addr == 16'h0BC6) |
                   (feat_addr == 16'h0BD6) | (feat_addr == 16'h0BE6));
wire bombs_wr_w = feat_wr_lo & (feat_lo == 8'd1) &
                  ((feat_addr == 16'h0BB8) | (feat_addr == 16'h0BC8) |
                   (feat_addr == 16'h0BD8) | (feat_addr == 16'h0BE8));
wire flame_wr_d = feat_wr_lo & (feat_lo == 8'd2) &
                  ((feat_addr == 16'h0BBE) | (feat_addr == 16'h0BCE) |
                   (feat_addr == 16'h0BDE) | (feat_addr == 16'h0BEE));
wire bombs_wr_d = feat_wr_lo & (feat_lo == 8'd1) &
                  ((feat_addr == 16'h0BC0) | (feat_addr == 16'h0BD0) |
                   (feat_addr == 16'h0BE0) | (feat_addr == 16'h0BF0));
wire flame_wr_j = feat_wr_hi & (feat_hi == 8'd2) &
                  ((feat_addr == 16'h0BAC) | (feat_addr == 16'h0BBC) |
                   (feat_addr == 16'h0BCC) | (feat_addr == 16'h0BDC));
wire bombs_wr_j = feat_wr_hi & (feat_hi == 8'd1) &
                  ((feat_addr == 16'h0BAE) | (feat_addr == 16'h0BBE) |
                   (feat_addr == 16'h0BCE) | (feat_addr == 16'h0BDE));
// Unlimited Lives (Lives list top option, dipsw[22]
// active-low in jtm90_game.v): in the Normal game only
// (same session gate: armed on credit/Normal announce,
// cleared on Vs world=6, so Vs matches still end), a
// lives decrement write (new = shadow-1) is substituted
// back to the shadow value, so the displayed count never
// drops and game over by lives never happens, for every
// human slot in coop. Init writes and extra-life
// increments pass through and update the shadow. Lives
// fields: World A0BB3+0x10n (hi lane of 0BB2+0x10n),
// Dynablaster A0BBB+0x10n (hi lane of 0BBA+0x10n),
// Japan A0BAA+0x10n (lo lane).
wire lives_wr_w = feat_wr_hi &
                  ((feat_addr == 16'h0BB2) | (feat_addr == 16'h0BC2) |
                   (feat_addr == 16'h0BD2) | (feat_addr == 16'h0BE2));
wire lives_wr_d = feat_wr_hi &
                  ((feat_addr == 16'h0BBA) | (feat_addr == 16'h0BCA) |
                   (feat_addr == 16'h0BDA) | (feat_addr == 16'h0BEA));
wire lives_wr_j = feat_wr_lo &
                  ((feat_addr == 16'h0BAA) | (feat_addr == 16'h0BBA) |
                   (feat_addr == 16'h0BCA) | (feat_addr == 16'h0BDA));
wire lives_wr = (world_game & lives_wr_w) |
                (dyn_game   & lives_wr_d) |
                (jpn_game   & lives_wr_j);
wire [1:0] lives_idx = feat_addr[5:4];
wire [7:0] lives_val = (jpn_game & feat_wr_lo) ? feat_lo : feat_hi;
reg [7:0] lives_shadow [0:3];
wire [7:0] lives_old = lives_shadow[lives_idx];
wire lives_dec = lives_wr & (lives_old != 8'd0) &
                 (lives_val == lives_old - 8'd1);
wire lives_on = unlimited_lives & boost_armed & lives_dec;
assign lives_sub_lo = lives_on & jpn_game;
assign lives_sub_hi = lives_on & ~jpn_game;
assign lives_sub_val = lives_old;
wire boost_on = power_boost & boost_armed;
// The +1 skate is built into Power Boost itself: no
// separate Speed Up setting exists.
wire speed_on = boost_on;
// Skate count (lives+1, stock 0) and cached object
// speed word (+0x1C, stock 0x0040, +0x10 per skate) must both
// be substituted; count alone does not move the player and
// speed alone desyncs on the first skate pickup.
wire count_wr_w = feat_wr_lo & (feat_lo == 8'd0) &
                  ((feat_addr == 16'h0BB4) | (feat_addr == 16'h0BC4) |
                   (feat_addr == 16'h0BD4) | (feat_addr == 16'h0BE4));
wire count_wr_d = feat_wr_lo & (feat_lo == 8'd0) &
                  ((feat_addr == 16'h0BBC) | (feat_addr == 16'h0BCC) |
                   (feat_addr == 16'h0BDC) | (feat_addr == 16'h0BEC));
wire count_wr_j = feat_wr_hi & (feat_hi == 8'd0) &
                  ((feat_addr == 16'h0BAA) | (feat_addr == 16'h0BBA) |
                   (feat_addr == 16'h0BCA) | (feat_addr == 16'h0BDA));
wire speed_wr_w = feat_wr_lo & (feat_lo == 8'h40) &
                  ((feat_addr == 16'h111C) | (feat_addr == 16'h115C) |
                   (feat_addr == 16'h119C) | (feat_addr == 16'h11DC));
wire speed_wr_dj = feat_wr_lo & (feat_lo == 8'h40) &
                  ((feat_addr == 16'h109C) | (feat_addr == 16'h10DC) |
                   (feat_addr == 16'h111C) | (feat_addr == 16'h115C));
assign count_sub_lo = speed_on & ((world_game & count_wr_w) |
                                  (dyn_game   & count_wr_d));
assign count_sub_hi = speed_on & jpn_game & count_wr_j;
assign speed_sub_lo = speed_on & ((world_game & speed_wr_w) |
                                  ((dyn_game | jpn_game) & speed_wr_dj));
assign flame_sub_lo = boost_on & ((world_game & flame_wr_w) |
                                  (dyn_game   & flame_wr_d));
assign bombs_sub_lo = boost_on & ((world_game & bombs_wr_w) |
                                  (dyn_game   & bombs_wr_d));
assign flame_sub_hi = boost_on & jpn_game & flame_wr_j;
assign bombs_sub_hi = boost_on & jpn_game & bombs_wr_j;

integer li;
always @(posedge clk_sys) begin
    if (!reset_n) begin
        boost_armed <= 1'b0;
        for (li=0; li<4; li=li+1)
            lives_shadow[li] <= 8'd0;
    end else begin
        if (lives_wr)
            lives_shadow[lives_idx] <= lives_on ? lives_old
                                                : lives_val;
        if (credit_arm | normal_wr)
            boost_armed <= 1'b1;
        if (vs_wr)
            boost_armed <= 1'b0;
    end
end
endmodule

module m90 (
    input clk_sys,
    input clk_ram,

    input reset_n,
    output ce_pix,
    output ce_pix2,

    input board_cfg_t board_cfg,
    
    input z80_reset_n,

    output [7:0] R,
    output [7:0] G,
    output [7:0] B,

    output HSync,
    output VSync,
    output HBlank,
    output VBlank,

    output [15:0] AUDIO_L,
    output [15:0] AUDIO_R,

    input [3:0] coin,
    input [3:0] start_buttons,
    
    input [9:0] p1_input,
    input [9:0] p2_input,
    input [9:0] p3_input,
    input [9:0] p4_input,

    input [23:0] dip_sw,

    input [2:0] start_world,
    input japan_layout,
    input power_boost,
    input unlimited_lives,

    input pause_rq,
    output cpu_paused,

    input cpu_turbo,

    output [24:0] sdr_bg_addr,
    input [63:0] sdr_bg_dout,
    output sdr_bg_req,
    input sdr_bg_rdy,
    output sdr_bg_64bit,

    output reg [24:0] sdr_cpu_addr,
    input [63:0] sdr_cpu_dout,
    output reg sdr_cpu_req,
    input sdr_cpu_rdy,

    input clk_bram,
    input bram_wr,
    input [7:0] bram_data,
    input [19:0] bram_addr,
    input [4:0] bram_cs,

    // Sample ROM served from SDRAM by the top (see sound.sv)
    output [16:0] sample_addr_o,
    input [7:0] sample_data_i,

    input ioctl_download,
    input [15:0] ioctl_index,
	input ioctl_wr,
	input [26:0] ioctl_addr,
	input [7:0] ioctl_dout,
	
    input ioctl_upload,
    output [7:0] ioctl_upload_index,
	output [7:0] ioctl_din,
	input ioctl_rd,
    output ioctl_upload_req,

    input [19:0]     hs_address,
    input [7:0]      hs_din,
    output [7:0]      hs_dout,
    input hs_write,
    input hs_read,

    input [1:0] dbg_en_layers,
    input dbg_solid_sprites
);

assign ioctl_upload_index = 8'd1;

wire [15:0] rgb_color = palram_dout;
assign R = { rgb_color[4:0], rgb_color[4:2] };
assign G = { rgb_color[9:5], rgb_color[9:7] };
assign B = { rgb_color[14:10], rgb_color[14:12] };

reg paused = 0;
assign cpu_paused = paused;

always @(posedge clk_sys) begin
    if (pause_rq & ~paused) begin
        if (vsync) begin
            paused <= 1;
        end
    end else if (~pause_rq & paused) begin
        paused <= ~vsync;
    end
end


wire ce_6m;
wire ce_13m;
jtm90_frac_cen #(2) pixel_cen
(
    .clk(clk_sys),
    .cen_in(1),
    .n(10'd5),
    .m(10'd18),
    .cen({ce_6m, ce_13m})
);

// 2x pixel clock enable (13.33 MHz) for the framework's pxl2_cen,
// which must run at twice the pixel rate (see jtframe game_test.v).
assign ce_pix2 = ce_13m;

wire ce_8m, ce_16m;
jtm90_frac_cen #(2) cpu_cen
(
    .clk(clk_sys),
    .cen_in(1),
    .n(10'd1),
    .m(10'd3),
    .cen({ce_8m, ce_16m})
);
wire clock = clk_sys;


wire dma_busy;

wire [15:0] cpu_mem_out;
wire [19:0] cpu_mem_addr;

logic [15:0] cpu_mem_in;

/* Global signals from schematics */
wire cpu_n_mreq, cpu_n_mstb, cpu_n_intak;
wire cpu_n_ube, cpu_r_w, cpu_n_iostb;

wire IOWR = ~cpu_n_iostb & ~cpu_r_w; // IO Write
wire IORD = ~cpu_n_iostb & cpu_r_w; // IO Read
wire MWR = ~cpu_n_mreq & ~cpu_n_mstb & ~cpu_r_w; // Mem Write
wire MRD = ~cpu_n_mreq & cpu_n_iostb & cpu_r_w; // Mem Read

wire INTACK = ~cpu_n_intak;

wire [19:0] cpu_word_addr = { cpu_mem_addr[19:1], 1'b0 };
wire [15:0] cpu_rom_data;
wire [15:0] cpu_ram_dout;
wire [19:0] cpu_rom_addr;

wire cpu_rom_memrq;
wire cpu_ram_memrq;
wire ga25_memrq;
wire palram_memrq;

wire [7:0] snd_latch_dout;
wire snd_latch_rdy;

reg [15:0] deferred_ce;
wire ga25_busy;
wire cpu_rom_ready;


always @(posedge clk_sys) begin
    if (!reset_n) begin
        deferred_ce <= 16'd0;
    end else begin
        if (ce_16m) begin
            if (~cpu_rom_ready) begin
                deferred_ce <= deferred_ce + 16'd1;
            end else if (|deferred_ce) begin 
                deferred_ce <= deferred_ce - 16'd1;
            end
        end
    end
end

// Pocket pause gates the vblank interrupt below instead of
// ce_cpu: adding ~paused to the CPU clock enable blew the
// Pocket fit (3534 LABs vs 1848, CI 51468965603), while the
// game logic is frame-driven from n_intp0, so holding the
// interrupt freezes play like other jtframe cores.
wire ce_cpu = cpu_rom_ready & (ce_16m | cpu_turbo | |deferred_ce);


// --- Pocket addition (fork-only): Start World ---
// All three games keep world (0-5) and stage-in-world (0-5) as
// separate work-RAM bytes, but at different addresses per game
// (found by disassembly of the three ROMs, sim-validated):
//   Bomber Man World sets (board_cfg.rom_2mbit=0):
//     world A0B2A, stage A0B2B (player copies A0BBE/A0BBF, area
//     table offset A0B32 = 2*(world*16+stage)). A new Normal
//     game writes world=0 twice: game init, then area init
//     before the WORLD MAP / AREA display.
//   Dynablaster / Atomic Punk (rom_2mbit=1, japan_layout=0):
//     world A0B1F, stage A0B20, plus two saved world copies
//     A0B21/A0B23 (one per cabinet side) that the game restores
//     world from before each stage. New-game init writes all
//     three zero in a row; substituting all three starts the
//     game in the selected world in either cabinet mode, and a
//     continue restores the saved (selected) world, which is
//     the stock-equivalent progression. Their A0B2A is a
//     stage-display byte, not a world index.
//   Bomberman (Japan) (rom_2mbit=1, japan_layout=1, told apart
//     from Dynablaster by a ROM fingerprint in jtm90_game.v --
//     both sets share board cfg 0x90):
//     world A0B12, stage A0B13, no saved copy; new-game init
//     writes world=0 once (Battle init writes world=6, never
//     substituted), and a continue writes no world byte.
// Substituting the selected world for the zero write(s) starts
// the game in that world with its own tileset and progression.
// Neither first game names its worlds (the debug menu says
// SELECT ROUND / ROUND NO 1-6, the stage intro STAGE x-y), so
// the presets label them World 1..World 6.
//
// Arming: a credit is consumed when a credits byte takes a BCD
// decrement by one (start/join/continue; Free Play keeps 0x99
// and decrements to 0x98). Credits bytes: A0055-A0058 (World
// sets), A0051-A0054 (Dynablaster/Atomic Punk), A0045 single
// shared byte (Japan). Attract stays stock: World attract init
// writes world=0 with no credit consumed, and the first games'
// demos write world=1/2/3 (Japan 1/6/2), never zero. A continue
// or mid-game join consumes a credit but the lives init write
// that follows (lives bytes A0BB3+0x10n World, A0BBB+0x10n
// Dynablaster, A0BAA+0x10n Japan) disarms before any world
// write, so continue/join are stock. For the World sets,
// decrements are ignored until the first attract-init world=0
// write, so boot RAM-test pattern clears cannot arm
// substitution for the demo; the first games need no such gate
// (their demos never write world/saved zero, so even a boot-time
// false arm can only affect the first new game, as intended --
// and gating would break a quick coin+start during the title
// screen, before the first demo writes its world).
wire        feat_ram_wr = cpu_ram_memrq & MWR & (cpu_mem_addr[19:16] == 4'hA);
wire        feat_wr_lo  = feat_ram_wr & ~cpu_mem_addr[0];
wire        feat_wr_hi  = feat_ram_wr & ~cpu_n_ube;
wire [15:0] feat_addr   = { cpu_mem_addr[15:1], 1'b0 };
wire [ 7:0] feat_lo     = cpu_mem_out[ 7:0];
wire [ 7:0] feat_hi     = cpu_mem_out[15:8];

reg  [ 7:0] credits_shadow [0:3];
reg         world_armed    = 1'b0;
reg         boot_done      = 1'b0;
reg         credit_seen    = 1'b0;
integer fi;
initial begin
    for (fi=0; fi<4; fi=fi+1)
        credits_shadow[fi]=8'd0;
end

wire world_game = ~board_cfg.rom_2mbit;
wire dyn_game   =  board_cfg.rom_2mbit & ~japan_layout;
wire jpn_game   =  board_cfg.rom_2mbit &  japan_layout;
// Credits bytes, per layout (feat_addr is the even word address;
// an odd byte is the high lane of the word below it):
//   World: A0055-A0058 = word 0054 hi, 0056 lo/hi, 0058 lo
//   Dyn:   A0051-A0054 = word 0050 hi, 0052 lo/hi, 0054 lo
//   Japan: A0045       = word 0044 hi (single shared byte)
wire        credits_wr_w = (feat_wr_hi & (feat_addr == 16'h0054)) |
                           (feat_wr_lo & (feat_addr == 16'h0056)) |
                           (feat_wr_hi & (feat_addr == 16'h0056)) |
                           (feat_wr_lo & (feat_addr == 16'h0058));
wire        credits_wr_d = (feat_wr_hi & (feat_addr == 16'h0050)) |
                           (feat_wr_lo & (feat_addr == 16'h0052)) |
                           (feat_wr_hi & (feat_addr == 16'h0052)) |
                           (feat_wr_lo & (feat_addr == 16'h0054));
wire        credits_wr_j =  feat_wr_hi & (feat_addr == 16'h0044);
wire        credits_wr   = world_game ? credits_wr_w :
                           dyn_game   ? credits_wr_d : credits_wr_j;
wire [ 1:0] credits_idx_w = (feat_addr == 16'h0054) ? 2'd0 :
                            (feat_addr == 16'h0058) ? 2'd3 :
                            feat_wr_hi ? 2'd2 : 2'd1;
wire [ 1:0] credits_idx_d = (feat_addr == 16'h0050) ? 2'd0 :
                            (feat_addr == 16'h0054) ? 2'd3 :
                            feat_wr_hi ? 2'd2 : 2'd1;
wire [ 1:0] credits_idx = world_game ? credits_idx_w :
                          dyn_game   ? credits_idx_d : 2'd0;
wire [ 7:0] credits_val = feat_wr_hi ? feat_hi : feat_lo;
wire [ 7:0] credits_old = credits_shadow[credits_idx];
// A consumed credit is a BCD decrement by one (01->00, 10->09,
// 99->98 in Free Play). Requiring that exact step keeps boot
// RAM-test pattern clears and attract-init credit clears from
// arming substitution for the demo.
wire        credits_consumed = (credits_old != 8'd0) &
    (credits_old[3:0] <= 4'd9) & (credits_old[7:4] <= 4'd9) &
    (credits_val == (credits_old[3:0] == 4'd0 ?
                     credits_old - 8'd7 : credits_old - 8'd1));
// World=0 init writes, per layout. Dynablaster's world A0B1F
// and saved copies A0B21/A0B23 are odd bytes (high lanes of
// words 0B1E/0B20/0B22); the stage byte A0B20 is the low lane
// of word 0B20 and never matches. Japan's world A0B12 and the
// World sets' A0B2A are even bytes (low lanes).
wire world_wr_w = feat_wr_lo & (feat_addr == 16'h0B2A) & (feat_lo == 8'd0);
// Boot is over once the game first writes its world byte
// (attract init, after the RAM test) in any layout; the
// Power Boost gate ignores credit/world activity before
// that, so RAM-test patterns cannot arm it.
wire boot_wr = (world_game & feat_wr_lo & (feat_addr == 16'h0B2A)) |
               (dyn_game   & feat_wr_hi & (feat_addr == 16'h0B1E)) |
               (jpn_game   & feat_wr_lo & (feat_addr == 16'h0B12));
wire world_wr_d = feat_wr_hi & (feat_hi == 8'd0) &
                  ((feat_addr == 16'h0B1E) | (feat_addr == 16'h0B20) |
                   (feat_addr == 16'h0B22));
wire world_wr_j = feat_wr_lo & (feat_addr == 16'h0B12) & (feat_lo == 8'd0);
// Lives init writes (nonzero), per layout: World A0BB3+0x10n
// (high lanes of 0BB2+0x10n), Dynablaster A0BBB+0x10n (high
// lanes of 0BBA+0x10n), Japan A0BAA+0x10n (low lanes). Gating
// by layout matters: e.g. Dynablaster's A0BBA is its lives-DIP
// value byte, written nonzero as a low lane.
wire lives_wr_w = feat_wr_hi & (feat_hi != 8'd0) &
                  ((feat_addr == 16'h0BB2) | (feat_addr == 16'h0BC2) |
                   (feat_addr == 16'h0BD2) | (feat_addr == 16'h0BE2));
wire lives_wr_d = feat_wr_hi & (feat_hi != 8'd0) &
                  ((feat_addr == 16'h0BBA) | (feat_addr == 16'h0BCA) |
                   (feat_addr == 16'h0BDA) | (feat_addr == 16'h0BEA));
wire lives_wr_j = feat_wr_lo & (feat_lo != 8'd0) &
                  ((feat_addr == 16'h0BAA) | (feat_addr == 16'h0BBA) |
                   (feat_addr == 16'h0BCA) | (feat_addr == 16'h0BDA));
wire lives_wr   = world_game ? lives_wr_w :
                  dyn_game   ? lives_wr_d : lives_wr_j;

wire world_sel  = (start_world != 3'd0) & (start_world <= 3'd5);
wire world_sub_lo = world_armed & world_sel &
                    ((world_game & world_wr_w) | (jpn_game & world_wr_j));
wire world_sub_hi = world_armed & world_sel & dyn_game & world_wr_d;

// --- Pocket addition (fork-only): Unlimited Lives ---
// Top option of the Lives list (dipsw[22], active-low;
// numeric options keep bit 22 set = stock). Normal game
// only, coop included; Vs is stock so matches still end.
// See power_boost_gate for the decrement substitution.
//
// --- Pocket addition (fork-only): Power Boost ---
// Persistent Off/On (dipsw[21], active-low, see jtm90_game.v).
// In the Normal (campaign) game only, every human player
// starts and respawns each stage with 2 bombs, flame
// length 3 and +1 skate speed instead of the stock
// 1 bomb / flame 2 / base speed. Vs is
// unchanged, Difficulty and Lives stay separate settings,
// and the stage timer is not touched at all.
// Mechanism: substitute the stock init values at the CPU
// RAM write, like Start World. Player structs are 0x10
// apart; flame is lives+3 and bombs lives+5 in every
// layout (sim-validated init bursts: joined, lives,
// flame=2, bombs=1):
//   World: lives A0BB3+0x10n, flame A0BB6, bombs A0BB8
//     (flame/bombs even bytes, low lanes)
//   Dynablaster/Atomic Punk: lives A0BBB+0x10n,
//     flame A0BBE, bombs A0BC0 (low lanes)
//   Japan: lives A0BAA+0x10n, flame A0BAD, bombs A0BAF
//     (odd bytes, high lanes)
// Only the exact stock init values are substituted
// (flame 2->3, bombs 1->2), so power-up pickups, which
// write higher values, and every other field (lives,
// speed, timer) pass through untouched. All four slots
// are substituted: in Normal an unjoined slot is inert,
// and a mid-game join or continue init gets the boost
// like a fresh start; Vs slots (human and CPU) are
// excluded by the session gate below.
// Session gate: armed when a credit is consumed (same
// BCD-decrement detection as Start World, boot-gated on
// the World sets) and re-armed when the world byte is
// written 0 after a credit has been inserted, which is
// how every Normal game announces itself before its
// player init burst. The world=0
// re-arm matters on the World sets, where the mode
// flow can write world=6 (the Vs announcement) after
// the credit is consumed and before Normal init, which
// would otherwise leave the gate disarmed for the
// whole Normal game. Cleared when the world byte is
// written 6, which is how both Vs games announce battle
// mode before their player init burst (Japan battle
// init writes world=6; Dynablaster/Atomic Punk have no
// Vs mode and never write it). The boot RAM test (which
// writes every pattern value through these addresses)
// is never armed: on the World sets the world=0 arm is
// boot-gated, and the first games' attract demos never
// write world=0. Known limit: after a Normal game
// over, the session stays armed until the next Vs game
// or reset, so an attract demo that re-inits player
// structs could show the boost; gameplay is unaffected.
wire boost_armed;
wire flame_sub_lo, bombs_sub_lo, flame_sub_hi, bombs_sub_hi;
wire count_sub_lo, count_sub_hi, speed_sub_lo;
wire lives_sub_lo, lives_sub_hi;
wire [7:0] lives_sub_val;
power_boost_gate u_power_boost_gate (
    .clk_sys     ( clk_sys     ),
    .reset_n     ( reset_n     ),
    .power_boost ( power_boost ),
    .unlimited_lives ( unlimited_lives ),
    .world_game  ( world_game  ),
    .dyn_game    ( dyn_game    ),
    .jpn_game    ( jpn_game    ),
    .boot_done   ( boot_done   ),
    .credit_arm  ( credits_wr & boot_done &
                   credits_consumed ),
    .credit_seen ( credit_seen ),
    .feat_wr_lo  ( feat_wr_lo  ),
    .feat_wr_hi  ( feat_wr_hi  ),
    .feat_addr   ( feat_addr   ),
    .feat_lo     ( feat_lo     ),
    .feat_hi     ( feat_hi     ),
    .boost_armed ( boost_armed ),
    .flame_sub_lo( flame_sub_lo),
    .bombs_sub_lo( bombs_sub_lo),
    .flame_sub_hi( flame_sub_hi),
    .bombs_sub_hi( bombs_sub_hi),
    .count_sub_lo( count_sub_lo),
    .count_sub_hi( count_sub_hi),
    .speed_sub_lo( speed_sub_lo),
    .lives_sub_lo( lives_sub_lo),
    .lives_sub_hi( lives_sub_hi),
    .lives_sub_val( lives_sub_val)
);
wire [15:0] ram_din = {
    world_sub_hi ? {5'd0, start_world} :
    lives_sub_hi ? lives_sub_val :
    flame_sub_hi ? 8'd3 :
    bombs_sub_hi ? 8'd2 :
    count_sub_hi ? 8'd1 : cpu_mem_out[15:8],
    lives_sub_lo ? lives_sub_val :
    world_sub_lo ? {5'd0, start_world} :
    flame_sub_lo ? 8'd3 :
    bombs_sub_lo ? 8'd2 :
    count_sub_lo ? 8'd1 :
    speed_sub_lo ? 8'h50 : cpu_mem_out[7:0]
};

always @(posedge clk_sys) begin
    if (!reset_n) begin
        world_armed    <= 1'b0;
        boot_done      <= 1'b0;
        credit_seen    <= 1'b0;
        for (fi=0; fi<4; fi=fi+1)
            credits_shadow[fi] <= 8'd0;
    end else begin
        if (boot_wr)
            boot_done <= 1'b1;
        if (credits_wr) begin
            if (boot_done &
                ((credits_val > credits_old) | credits_consumed))
                credit_seen <= 1'b1;
            if (boot_done & credits_consumed)
                world_armed <= 1'b1;
            credits_shadow[credits_idx] <= credits_val;
        end
        if (|coin)
            credit_seen <= 1'b1;
        if (lives_wr)
            world_armed <= 1'b0;
    end
end

wire hs_access = hs_read | hs_write;
assign hs_dout = hs_address[0] ? cpu_ram_dout[15:8] : cpu_ram_dout[7:0];

singleport_ram #(.widthad(15), .width(8), .name("CPU0")) cpu_ram_0(
    .clock(clk_sys),
    .address(hs_access ? hs_address[15:1] : cpu_mem_addr[15:1]),
    .q(cpu_ram_dout[7:0]),
    .wren(hs_access ? (hs_write & ~hs_address[0]) : (cpu_ram_memrq & MWR & ~cpu_mem_addr[0])),
    .data(hs_access ? hs_din : ram_din[7:0])
);

singleport_ram #(.widthad(15), .width(8), .name("CPU1")) cpu_ram_1(
    .clock(clk_sys),
    .address(hs_access ? hs_address[15:1] : cpu_mem_addr[15:1]),
    .q(cpu_ram_dout[15:8]),
    .wren(hs_access ? (hs_write & hs_address[0]) : (cpu_ram_memrq & MWR & ~cpu_n_ube)),
    .data(hs_access ? hs_din : ram_din[15:8])
);

rom_cache rom_cache(
    .clk(clk_sys),
    .ce(1),
    .reset(~reset_n),

    .clk_ram(clk_ram),
    
    .sdr_addr(sdr_cpu_addr),
    .sdr_data(sdr_cpu_dout),
    .sdr_req(sdr_cpu_req),
    .sdr_rdy(sdr_cpu_rdy),

    .read(MRD & cpu_rom_memrq),
    .rom_word_addr(cpu_rom_addr[19:1]),
    .rom_data(cpu_rom_data),
    .rom_ready(cpu_rom_ready)
);

wire rom0_ce, rom1_ce, ram_cs2;

reg [3:0] bank_select = 4'd0;


// TODO - needs to be adjusted
wire [7:0] switches_p1 = { p1_input[4], p1_input[5], p1_input[6], p1_input[7],      p1_input[3], p1_input[2], p1_input[1], p1_input[0] };
wire [7:0] switches_p2 = { p2_input[4], p2_input[5], p2_input[6], p2_input[7],      p2_input[3], p2_input[2], p2_input[1], p2_input[0] };
wire [7:0] switches_p3 = { p3_input[4], p3_input[5], coin[2],     start_buttons[2], p3_input[3], p3_input[2], p3_input[1], p3_input[0] };
wire [7:0] switches_p4 = { p4_input[4], p4_input[5], coin[3],     start_buttons[3], p4_input[3], p4_input[2], p4_input[1], p4_input[0] };

wire [15:0] switches_p1_p2 = { ~switches_p2, ~switches_p1 };
wire [15:0] switches_p3_p4 = { ~switches_p4, ~switches_p3 };

wire [15:0] flags = { 8'h00, 1'b0, 1'b1, 1'b1 /*TEST*/, 1'b1 /*R*/, ~coin[1:0], ~start_buttons[1:0] };

wire NL = dip_sw[8];

reg sound_reset = 0;

// TODO BANK, CBLK, NL
always @(posedge clk_sys) begin
    if (~reset_n) begin
        bank_select <= 4'd0;
    end else begin
        if (IOWR && cpu_word_addr == 8'h04) bank_select <= cpu_mem_out[3:0];
    end
end

wire [15:0] ga25_dout, palram_dout;

// mux io and memory reads
always_comb begin
    if (INTACK) begin
        cpu_mem_in = { 8'd0, int_vector };
    end else if (MRD) begin
        if (ga25_memrq) cpu_mem_in = ga25_dout;
        else if (palram_memrq) cpu_mem_in = palram_dout;
        else if (cpu_rom_memrq) cpu_mem_in = cpu_rom_data;
        else cpu_mem_in = cpu_ram_dout;
    end else if (IORD) begin
        case ({cpu_word_addr[7:0]})
        8'h00: cpu_mem_in = switches_p1_p2;
        8'h02: cpu_mem_in = flags;
        8'h04: cpu_mem_in = ~dip_sw[15:0];
        8'h06: cpu_mem_in = switches_p3_p4;
        default: cpu_mem_in = 16'hffff;
        endcase
    end else begin
        cpu_mem_in = 16'hffff;
    end
end

wire int_req;
wire [7:0] int_vector;

V35 v35(
    .clk(clk_sys),
    .ce(ce_cpu),

    // Pins
    .n_reset(reset_n),
    .ready(~ga25_busy),
    .n_poll(1),

    .n_ube(cpu_n_ube),
    .r_w(cpu_r_w),
    .n_iostb(cpu_n_iostb),
    .n_mstb(cpu_n_mstb),
    .n_mreq(cpu_n_mreq),

    .n_intak(cpu_n_intak),
    .intreq(0),
    .nmi(0),

    .n_intp0(vblank & ~paused),
    .n_intp1(1),
    .n_intp2(1),

    .addr(cpu_mem_addr),
    .dout(cpu_mem_out),
    .din(cpu_mem_in),

    .turbo(cpu_turbo),

    .secure(board_cfg.secure),
    .secure_wr(bram_wr & bram_cs[0]),
    .secure_addr(bram_addr[7:0]),
    .secure_byte(bram_data[7:0])
);

address_translator address_translator(
    .A(cpu_mem_addr),
    .board_cfg(board_cfg),
    .cpu_rom_memrq(cpu_rom_memrq),
    .cpu_ram_memrq(cpu_ram_memrq),
    .rom_addr(cpu_rom_addr),

    .ga25_memrq,
    .palram_memrq,

    .bank_select
);

wire vblank, hblank, vsync, hsync;

assign HSync = hsync;
assign HBlank = hblank;
assign VSync = vsync;
assign VBlank = vblank;

wire [10:0] ga25_color;

singleport_ram #(.widthad(11), .width(16), .name("PALRAM")) palram(
    .clock(clk_sys),
    .address(palram_memrq ? cpu_mem_addr[11:1] : ga25_color),
    .q(palram_dout),
    .wren(MWR & palram_memrq),
    .data(cpu_mem_out)
);



GA25 ga25(
    .clk(clk_sys),
    .clk_ram(clk_ram),

    .ce(ce_13m),
    .ce_pix(ce_pix),

    .reset(~reset_n),

    .paused(1'b0),

    .mem_cs(ga25_memrq),
    .mem_wr(MWR),
    .mem_rd(MRD),
    .io_wr(IOWR),

    .busy(ga25_busy),

    .addr(cpu_mem_addr),
    .cpu_din(cpu_mem_out),
    .cpu_dout(ga25_dout),
    

    .NL(NL),

    .sdr_data(sdr_bg_dout),
    .sdr_addr(sdr_bg_addr),
    .sdr_req(sdr_bg_req),
    .sdr_rdy(sdr_bg_rdy),
    .sdr_64bit(sdr_bg_64bit),

    .vblank(vblank),
    .hblank(hblank),
    .vsync(vsync),
    .hsync(hsync),

    .color_out(ga25_color),

    .dbg_en_layers(dbg_en_layers),
    .dbg_solid_sprites(dbg_solid_sprites)
);

wire [15:0] sound_sample;
sound sound(
    .clk(clk_sys),
    .reset(~reset_n),

    .paused(paused),

    .m99(board_cfg.m99),

    .latch_wr(IOWR & cpu_word_addr[7:0] == 8'h00),
    .latch_din(cpu_mem_out[7:0]),
    
    .bram_addr(bram_addr),
    .bram_data(bram_data),
    .bram_wr(bram_wr),
    .bram_z80_cs(bram_cs[1]),
    .sample_addr_o(sample_addr_o),
    .sample_data_i(sample_data_i),

    .sound_out(sound_sample)
);

assign AUDIO_L = sound_sample;
assign AUDIO_R = sound_sample;

endmodule

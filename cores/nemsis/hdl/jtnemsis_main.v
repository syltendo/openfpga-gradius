/*

FPGA compatible core of arcade hardware by LMN-san, OScherler, Raki.

This core is available for hardware compatible with MiSTer.
Other FPGA systems may be supported by the time you read this.
This work is not mantained by the MiSTer project. Please contact the
core authors for issues and updates.

(c) LMN-san, OScherler, Raki 2020–2026.
SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
SPDX-License-Identifier: GPL-3.0-only
Project edit date: 2026-11-08.

The authors do not endorse or participate in illegal distribution
of copyrighted material. This work can be used with legally
obtained ROM dumps of games or with homebrew software for
the arcade platform.

This file license is GNU GPLv3.
You can read the whole license file at http://www.gnu.org/licenses/

*/

//================================================================================
//  Nemesis Main Module (68000 CPU board minus audio)
//================================================================================

`default_nettype none

module jtnemsis_main
(
    input         rst,
    input         clk,
    input         pxl_cen,
    input         cen_9,
    input         vblank,       // Existing preLVBL_n polarity: high while blank.
    input         v256,
    input         clk6,         // Physical 6 MHz clock level, not an enable.
    input         h1_n,
    input         h2,

    output        chacs_n,
    output        rw_n,
    output        uds_n,
    output        lds_n,
    output        inter_non,
    output        resolution_288_256,
    output        vflip,
    output        hflip,
    output        objram_n,
    output        vcs2,
    output        vcs1,
    output        vzcs,

    // Gradius Pocket addition: JP board mode (Japanese Gradius ROM
    // version on GX400 + GX456 addon board), auto-detected from the
    // downloaded ROM size in the game shell. Low = Nemesis board,
    // behavior identical to the stock core.
    input         jp_mode,

    output [18:1] main_addr,
    output        main_cs,      // Active high SDRAM request.
    input  [15:0] main_data,
    input         main_ok,

    // JP maindata tail (last 64kB) lives in SDRAM bank 1, past the
    // audio ROM, because the download map keeps the Nemesis offsets
    // so existing nemesis.rom files stay valid. Second bus on bank 1.
    output [16:1] tail_addr,
    output        tail_cs,
    input  [15:0] tail_data,
    input         tail_ok,

    // JP sound shared RAM (16kB), Z80-side port of the dual-port
    // RAMs below, wired through the game shell to the sound module.
    input  [13:0] sram2_addr,
    input  [ 7:0] sram2_din,
    input         sram2_we,
    output [ 7:0] sram2_q,

    output        sound_on_n,
    output        data_n,
    output [ 7:0] sound_db,
    // GX400 shared-RAM bus arbitration: the JP program sets latch
    // u13j q3 to halt the Z80 (BUSRQ) and polls 0x5d001 bit 0 for
    // the grant (BUSAK) before every shared-RAM access.
    output        snd_halt_req,
    input         snd_busak_n,

    output [15:1] video_addr,
    input  [15:0] video_din,    // Data entering main from the video bus.
    output [15:0] video_dout,   // Data driven from main onto the video bus.
    output [11:1] pal_cpu_addr,
    output [15:0] pal_cpu_din,
    output [ 1:0] pal_cpu_we,
    input  [15:0] pal_cpu_dout,
    input  [15:0] pal_video_dout,

    output reg [ 4:0] red,
    output reg [ 4:0] green,
    output reg [ 4:0] blue,

    input  [ 7:0] joystick1,
    input  [ 7:0] joystick2,
    input  [ 1:0] coin,
    input  [ 1:0] cab_1p,
    input  [23:0] dipsw,       // authentic DIP switches only
    // Quality-of-life settings, decoded from the status word in
    // jtnemsis_game (live, no reboot, except Stage/Loop/2P
    // Controls which reboot to attract there)
    input  [ 2:0] start_stage_sel, // 0 = stage 1 .. 6 = stage 7
    input  [ 1:0] start_loop,  // 0 = loop 1 .. 2 = loop 3 (3 clamps)
    input  [ 1:0] dip3_qol,    // DIP3 bits {19,17} as the game read them
    input         fast_on,     // Fast Mode
    input         turbo_shot_on,    // Weapon Assist Shot
    input         turbo_missile_on, // Weapon Assist Missile
    input         konami_on,   // Konami Code setting
    input         small_on,    // Hitbox=Small
    input         inv_on,      // Hitbox=Invincible
    input         pause_btn,   // Pause button (R), pressed level, either pad
    output        paused,      // button pause active (frozen game, image held)
    output        snd_window,  // Konami success sound: unmute in pause
    input         service,
    input         dip_pause,

    input  [ 7:0] debug_bus,
    output [ 7:0] st_dout,
    input  [ 3:0] ioctl_addr
    `ifdef JTFRAME_IOCTL_RD
    , output [ 7:0] ioctl_din
    `endif
);

// ---------------------------------------------------------------------------
// Signals
// ---------------------------------------------------------------------------

// clock enables
reg         cpu_cen, cpu_cenb;

// address and data buses
wire        as_n, rnw, vpa_n, int16_n, int32_n, u16f_d1, u16f_d2;
wire        cpu_halt_n, irq16_set, irq32_set;
wire        ram_lo_we, ram_hi_we, video_cs_n;
wire [ 7:0] u11k_latch_din, u13j_latch_din;
reg         dtack_n;
reg  [ 2:0] ipl_n;
wire [ 1:0] input_mux_sel;
wire [ 7:0] input_mux_a, input_mux_b, input_mux_c, input_mux_d;
wire        dtack_other_ff_n, dtack_vzure_objram_n, dtack_vram_chara_n;
wire        dtack_other_n;
wire        idt, vzure_objram_cs_n, vram_chara_cs_n, lanes_idle, clk6_1h_2h;
wire        u11k_q0, u11k_q1, u11k_q2, u11k_q3;
wire        u11k_q4, u11k_q5, u11k_q6, u11k_q7;
wire        u13j_q0, u13j_q1, u13j_q2, u13j_q3;
wire        u13j_q4, u13j_q5, u13j_q6, u13j_q7;
wire [ 7:0] u11k_ioctl_din, u13j_ioctl_din;
wire [23:1] cpu_addr;
wire [15:0] cpu_dout;
reg  [15:0] cpu_din_raw;
wire [15:0] cpu_din;
wire [ 7:0] ram_hi_dout, ram_lo_dout;
wire [ 7:0] u11k_out, u13j_out;
reg  [ 7:0] input_mux_out;

// chip selects
wire        prom_cs_n, ram_cs_n, chara, excs_n, pre_ram_cs_n,
            vzure, vramcs1, vramcs2, objram, color_ram, u11k_g_n, u13j_g_n,
            afe_n, input_mux_g_n, dip1_g_n, dip2_g_n,
            sram_cs_n, data_cs_n, test_g_n;
wire        sram_lo_we, sram_hi_we, addon_cs_n, addon_lo_we, addon_hi_we;
wire        data_n_dec;   // program /DATA before Konami sound override
wire [ 7:0] addon_hi_dout, addon_lo_dout;
wire        tail_sel;
reg         reg_ram_cs;
wire        u11k_mmr_cs, u13j_mmr_cs;
`ifdef SDRAM_FIX
wire        udsw_n, ldsw_n;
reg         dsn_dly;
`endif

assign u11k_latch_din = { 7'd0, cpu_dout[0] };
assign u13j_latch_din = { 7'd0, cpu_dout[8] };

`ifndef NOMAIN

// Combinational wiring
assign video_cs_n = &{ objram, vzure, vramcs1, vramcs2, chara };
assign irq16_set = ~int16_n;
assign irq32_set = ~int32_n;
assign ram_lo_we = &{ ~ram_cs_n, ~rnw, ~lds_n };
assign ram_hi_we = &{ ~ram_cs_n, ~rnw, ~uds_n };
assign cpu_halt_n = ~rst;
assign idt = 1'b1;
assign vzure_objram_cs_n = &{ vzure, objram };
assign vram_chara_cs_n = &{ idt, vramcs1, vramcs2, chara };
assign lanes_idle = &{ lds_n, uds_n };
assign clk6_1h_2h = ~|{ clk6, ~h1_n, h2 };
assign int16_n = u11k_out[0];
assign int32_n = u11k_out[1];
assign vpa_n = |{ ~cpu_addr[23], as_n };
// Nemesis ROM sits at download offset 0 (256kB). JP board: BIOS at
// offset 0 (64kB), maindata first 192kB at offset 0x10000, served
// through the 0x80000 window; the last 64kB of maindata is in SDRAM
// bank 1 (tail bus, bank byte offset 0x2000) to keep the Nemesis
// download offsets unchanged.
assign tail_sel = jp_mode & ~data_cs_n & cpu_addr[17:16] == 2'b11;
assign main_addr = !jp_mode    ? { 1'b0, cpu_addr[17:1] } :
                   ~data_cs_n  ? ( 18'h08000 + { 1'b0, cpu_addr[17:1] } ) :
                                 { 3'b0, cpu_addr[15:1] };
assign main_cs = ~prom_cs_n | ( ~data_cs_n & ~tail_sel );
assign tail_addr = 16'h1000 + { 1'b0, cpu_addr[15:1] };
assign tail_cs = tail_sel;
assign sram_lo_we = &{ ~sram_cs_n, ~rnw, ~lds_n };
assign sram_hi_we = &{ ~sram_cs_n, ~rnw, ~uds_n };
assign addon_cs_n = excs_n | ~jp_mode | cpu_addr[15] | cpu_addr[14];
assign addon_lo_we = &{ ~addon_cs_n, ~rnw, ~lds_n };
assign addon_hi_we = &{ ~addon_cs_n, ~rnw, ~uds_n };
`ifdef SDRAM_FIX
assign udsw_n = rnw | uds_n;
assign ldsw_n = rnw | lds_n;
assign ram_cs_n = dsn_dly ? reg_ram_cs : pre_ram_cs_n;
`else
assign ram_cs_n = pre_ram_cs_n;
`endif

// ---------------------------------------------------------------------------
// Inputs / Outputs
// ---------------------------------------------------------------------------

// chip select outputs to video
assign chacs_n      = chara;
assign vzcs         = vzure;
assign vcs1         = vramcs1;
assign vcs2         = vramcs2;
assign objram_n     = objram;

// address and data to video
assign rw_n         = rnw;
assign video_addr = cpu_addr[15:1];
assign video_dout = cpu_dout;

// data output to sound; the Konami success-sound injector
// (jtnemsis_konami_snd, below) can override the latch sequence
// with the power-up activation command byte 0x1e.
wire        konami_snd_db_ovr;
wire        konami_snd_data_n;
wire        konami_snd_on_n;
assign sound_db     = konami_snd_db_ovr ? 8'h1e : cpu_dout[7:0];
assign sound_on_n   = konami_snd_on_n;

assign u11k_mmr_cs = ~u11k_g_n;
assign u13j_mmr_cs = ~u13j_g_n;

// ---------------------------------------------------------------------------
// Input MUX
// ---------------------------------------------------------------------------

// MiSTer joystick input is active low, like the Nemesis buttons that are grounded with a pull-up.
// But there are optocouplers on the PCB that invert the signal, so we have to invert here too.
//
// ** 5 x Quad Optocoupler            **
// ** [PS2401-4] @ 2E, 2F, 2G, 2H, 2J **
// ** 8-Bit DIP Switch                **
// ** [DIP] @ 5G                      **
assign input_mux_a = { 3'b0, ~cab_1p[1], ~cab_1p[0], ~service, ~coin[1], ~coin[0] };
// --- Gradius Pocket additions (fork-only, not upstream) --------------------
// Weapon Assist (autofire), exposed as a Core Setting on Pocket
// through the Interact presets: Off / Turbo Shot / Turbo Missile /
// Both. Status bits 19 (Shot) and 29 (Missile), active-low,
// decoded in the shell with a pre-write guard so the zero status
// register reads Off; combinational on the inputs, so a change
// applies live at menu close. The Power-Up button is never
// pulsed by this gate.
// Turbo only during real gameplay: shadow the program mode
// byte $60001 and sub-state $60005 (JP addon RAM $70001 /
// $70005; same values in Nemesis US, Nemesis World and
// Gradius JP, Musashi-verified 2026-12-29). Real gameplay is
// mode 2 / sub-state 4 only; mode 0 is attract/title/ranking
// (name entry included), mode 1 is the demo (its gameplay
// also reaches sub-state 4, hence the mode check), mode 2
// sub-states 0-3 are init and 6/7 the death, continue
// countdown and game-over sequence. Outside gameplay
// Shot/Missile read as a plain steady press, so entering a
// name at Game Over is one press per letter again (Syl,
// 2026-12-29, same fix as Salamander). Odd bytes: low lane
// of the $60000/$60004 words. The Power-Up button is never
// pulsed by this gate, in or out of gameplay.
reg  [ 7:0] mode_r, sub_state_r;
wire        in_play = mode_r == 8'd2 & sub_state_r == 8'd4;
wire        mode_wr = ( ram_lo_we   & ~jp_mode & cpu_addr == 23'h30000 ) |
                      ( addon_lo_we &  jp_mode & cpu_addr == 23'h38000 );
wire        sub_state_wr = ( ram_lo_we   & ~jp_mode & cpu_addr == 23'h30002 ) |
                           ( addon_lo_we &  jp_mode & cpu_addr == 23'h38002 );
always @(posedge clk) begin
    if( rst ) begin
        mode_r      <= 8'd0;
        sub_state_r <= 8'd0;
    end else begin
        if( mode_wr )      mode_r      <= cpu_dout[7:0];
        if( sub_state_wr ) sub_state_r <= cpu_dout[7:0];
    end
end
wire turbo_shot    = in_play & turbo_shot_on;
wire turbo_missile = in_play & turbo_missile_on;

reg  [18:0] turbo_cnt;
always @(posedge clk) begin
    if( rst )
        turbo_cnt <= 19'd0;
    else if( pxl_cen )
        turbo_cnt <= turbo_cnt + 19'd1;
end
wire turbo_pulse = turbo_cnt[18];   // ~11.7 Hz square wave at 6.144 MHz cen

// Shot+Missile combo on the 4th button (X): merges into the raw
// inputs (active-low: forces the bit to 0 = pressed), then each
// weapon's Weapon Assist gate applies to its own input, so X
// autofires Shot, Missile, both or neither exactly as the
// individual buttons do in the selected mode; a weapon without
// assist stays held continuously while X is held.
wire combo1 = ~joystick1[7];
wire combo2 = ~joystick2[7];
// Hardware-proven function bits under the instance routing
// (map="YABX", button_map 0xF52103, Syl 2026-12-22 and
// 2026-12-28): Pocket B (bottom) arrives on joystick bit 6
// and is the Shot function in game, Pocket A (right) arrives
// on bit 5 and is Missile. The 2026-12-28 attempt to "fix"
// the routing to YBAX inverted Shot/Missile on hardware, so
// the routing stays and the Weapon Assist gates below pulse
// the bit each function actually arrives on. Do not swap
// these back from the MAME button numbering alone.
wire fire_raw1 = joystick1[5] & ~combo1; // Missile function (A)
wire bomb_raw1 = joystick1[6] & ~combo1; // Shot function (B)
wire fire_raw2 = joystick2[5] & ~combo2;
wire bomb_raw2 = joystick2[6] & ~combo2;
wire fire1 = turbo_missile ? ( fire_raw1 | ~turbo_pulse ) : fire_raw1;
wire bomb1 = turbo_shot    ? ( bomb_raw1 | ~turbo_pulse ) : bomb_raw1;
wire fire2 = turbo_missile ? ( fire_raw2 | ~turbo_pulse ) : fire_raw2;
wire bomb2 = turbo_shot    ? ( bomb_raw2 | ~turbo_pulse ) : bomb_raw2;

wire konami_power; // forced Power-up during a Konami grant (below)
assign input_mux_b = { 1'b0, ~bomb1, ~fire1, ~joystick1[4] | konami_power, ~joystick1[2], ~joystick1[3], ~joystick1[0], ~joystick1[1] };
assign input_mux_c = { 1'b0, ~bomb2, ~fire2, ~joystick2[4] | konami_power, ~joystick2[2], ~joystick2[3], ~joystick2[0], ~joystick2[1] };
// DIP3 byte as the game reads it: the top nibble is masked to
// its idle all-ones state (it carried Start Stage/Fast on the
// DIP word before the QoL move to the status word), bits 18/16
// are the real Service Mode field, and bits 19/17 are fed from
// the status word so the game sees exactly the byte it saw
// before the move (2P Controls cabinet switch on bit 17).
assign input_mux_d = { 4'hf, dip3_qol[1], dipsw[18], dip3_qol[0], dipsw[16] };

// --- Gradius Pocket additions (fork-only, not upstream) --------------------
// Start Stage selection, exposed as a Core Setting on Pocket through
// the Interact presets, encoded in status bits 20-22 (active-low:
// 111 = stage 1, the default, down to 001 = stage 7; decoded in
// the shell, changing it reboots to attract).
//
// The game tracks progress as an "area" index at work RAM 0x602cc
// (word). A game start runs the stage-init sequence at ROM 0x282a:
// it clears the area, loads area 0 data, queues a Bubble System
// load, then increments the area to 1 and loads that area's data.
// The seven stages begin at areas 1, 5, 8, 11, 15, 18 and 21 (the
// boundary table at ROM 0x7b06). Substituting the increment's
// result with the selected stage's first area therefore starts the
// game on that stage with its own data, checkpoint and music path
// intact; later areas, death respawn and continue all follow the
// stock code from there.
//
// The queued load needs the same treatment. Each stage's first
// (intro) area has no terrain; the first main area's terrain
// segment is loaded into a work RAM buffer (0x62000 or 0x63800)
// during the PREVIOUS stage's boss area, at its scroll checkpoint.
// The intro checkpoint load only fetches graphics/palette/object
// data. At a stock game start the area 0 load parameters
// (0x602c1 = 1 selects buffer 0x62000, 0x602d0 = 4 selects the
// load record) preload stage 1's segment, so jumping straight to
// a later intro left the main area decoding a stale, empty or
// wrong-stage terrain buffer: a wall of garbage tiles just after
// the intro passage. Substituting the area 0 parameters with the
// previous boss area's (buffer select + load record; the record
// index 0x602d2 is 0 in both) makes the already-queued,
// already-waited-on initial load preload the selected stage's
// first terrain segment into the buffer its main area reads,
// exactly as natural arrival (and the stock respawn reload) does.
// Stage 1 and stage 5 parameters are identical to stock.
//
// Arming: the coin/start code increments the in-game flag at
// 0x60042 from 0 to 1 when a game starts (attract mode keeps it
// cleared, a continue increments it past 1). The first word write
// of 1 to the area index after that is the stage-init increment.
// Attract/demo, continue and normal area progression never arm the
// substitution, so they behave exactly as stock.
wire [2:0] start_stage = start_stage_sel; // 0 = stage 1 .. 6 = stage 7
reg  [4:0] start_area;
reg        start_c1;    // terrain buffer select of previous boss area
reg  [7:0] start_d0;    // load record index of previous boss area
always @(*) begin
    case( start_stage )
        3'd1: begin start_area = 5'd5;  start_c1 = 1'b0; start_d0 = 8'd2;  end
        3'd2: begin start_area = 5'd8;  start_c1 = 1'b0; start_d0 = 8'd6;  end
        3'd3: begin start_area = 5'd11; start_c1 = 1'b0; start_d0 = 8'd8;  end
        3'd4: begin start_area = 5'd15; start_c1 = 1'b1; start_d0 = 8'd4;  end
        3'd5: begin start_area = 5'd18; start_c1 = 1'b1; start_d0 = 8'd12; end
        3'd6: begin start_area = 5'd21; start_c1 = 1'b1; start_d0 = 8'd14; end
        default: begin start_area = 5'd1; start_c1 = 1'b1; start_d0 = 8'd4; end
    endcase
end

// The JP program keeps the same variables at the same offsets in
// the GX456 addon work RAM (in-game flag 0x70042, area index word
// 0x702cc, load parameters 0x702c1 / 0x702d0, state byte 0x70005),
// with the same stage areas and preload parameters (boundary table
// at JP program 0x174ea: 1, 5, 8, 11, 15, 18, 21), verified in
// 68000 simulation of the JP ROM. So the same substitution runs on
// addon RAM writes in JP mode.
wire ram_wr = &{ ~ram_cs_n, ~rnw } & ~jp_mode;
wire addon_wr = &{ ~addon_cs_n, ~rnw } & jp_mode;
wire arm_wr = (ram_wr   & ~lds_n & cpu_addr == 23'h30021 |
               addon_wr & ~lds_n & cpu_addr == 23'h38021) & cpu_dout[7:0] == 8'd1;
wire area_wr = (ram_wr   & cpu_addr == 23'h30166 |
                addon_wr & cpu_addr == 23'h38166) & ~uds_n & ~lds_n & cpu_dout == 16'd1;
// Area 0 load parameter writes (ROM 0x7a40 / 0x7a6a), which happen
// after arming and before the area increment: 0x602c1 byte = 1 and
// 0x602d0 word = 4 are the stock stage 1 preload parameters.
wire c1_wr = (ram_wr   & cpu_addr == 23'h30160 |
              addon_wr & cpu_addr == 23'h38160) & ~lds_n & cpu_dout[7:0] == 8'd1;
wire d0_wr = (ram_wr   & cpu_addr == 23'h30168 |
              addon_wr & cpu_addr == 23'h38168) & ~uds_n & ~lds_n & cpu_dout == 16'd4;
// Disarm once gameplay is reached (state byte 0x60005 >= 4) or the
// in-game flag is cleared, so a continue that respawns at its
// checkpoint without the area increment cannot leave the
// substitution armed into normal play (e.g. the area 26 -> 1 loop).
wire disarm_wr = ~lds_n &
    ( (ram_wr   & ((cpu_addr == 23'h30002 & cpu_dout[7:0] >= 8'd4) |
                   (cpu_addr == 23'h30021 & cpu_dout[7:0] == 8'd0))) |
      (addon_wr & ((cpu_addr == 23'h38002 & cpu_dout[7:0] >= 8'd4) |
                   (cpu_addr == 23'h38021 & cpu_dout[7:0] == 8'd0))) );

// Start Loop selection (status bits 25:24, active-high, 0 = loop 1,
// also the pre-write status=0 state; changing it reboots to
// attract in the shell).
// Gradius has no loop variable: difficulty derives from the
// stages-completed counter at 0x602d7 (JP 0x702d7), cleared at
// player init and incremented once per stage clear. Presetting
// it to 0 / 7 / 14 reproduces loops 1 / 2 / 3 exactly -- rank
// and suicide bullets (none / ~50% / 100%) derive from it, and a
// natural loop transition strips power and resets the rank
// timer, so a fresh preset start equals arriving naked at loop
// N stage 1. Verified in 68000 simulation (World + JP, combo
// with Start Stage, attract/continue/death untouched).
// The counter is cleared 2-3 times in the armed window, in both
// player blocks (P1 0x602d7, P2 0x60317; JP +0x10000), so every
// clear-write while loop_armed is substituted, idempotently.
// loop_armed has its own flag because the area write disarms
// stage_armed before some of those clears.
wire [7:0] loop_preset = start_loop == 2'd1 ? 8'd7 :
                         start_loop == 2'd0 ? 8'd0 : 8'd14;
wire d7_wr = ~lds_n & cpu_dout[7:0] == 8'd0 &
    ( (ram_wr   & (cpu_addr == 23'h3016b | cpu_addr == 23'h3018b)) |
      (addon_wr & (cpu_addr == 23'h3816b | cpu_addr == 23'h3818b)) );
reg loop_armed;

reg stage_armed;
reg stage_sub_hold;
always @(posedge clk) begin
    if( rst ) begin
        stage_armed    <= 1'b0;
        stage_sub_hold <= 1'b0;
        loop_armed     <= 1'b0;
    end else begin
        if( arm_wr )
            loop_armed <= 1'b1;
        else if( disarm_wr )
            loop_armed <= 1'b0;
        if( arm_wr )
            stage_armed <= 1'b1;
        else if( area_wr | disarm_wr )
            stage_armed <= 1'b0;

        // A 68000 write strobe spans several clk cycles and the RAM
        // writes on every one of them, so keep substituting until
        // the strobe ends; otherwise the later cycles of the same
        // write would overwrite the area with the stock value 1.
        if( stage_armed & area_wr )
            stage_sub_hold <= 1'b1;
        else if( ~area_wr )
            stage_sub_hold <= 1'b0;
    end
end

wire stage_sub = area_wr & (stage_armed | stage_sub_hold);
// The parameter writes keep stage_armed set (only the area write
// disarms), so they need no hold register across their strobe.
wire [15:0] ram_din = loop_armed & d7_wr   ? { cpu_dout[15:8], loop_preset } :
                      stage_sub            ? { 11'd0, start_area } :
                      stage_armed & c1_wr  ? { cpu_dout[15:8], 7'd0, start_c1 } :
                      stage_armed & d0_wr  ? { 8'd0, start_d0 } :
                                             cpu_dout;
wire [15:0] addon_din = ram_din;   // same substitution, JP addon RAM

// --- Gradius Pocket addition (fork-only, not upstream) --------------------
// Konami Code (see jtnemsis_konami.v): the core recognises
// Up Up Down Down Left Right Left Right Shot Missile on the
// Shot/Missile functions and applies Missile + 2 more Options
// (up to the program maximum of 4) + Force Field once per life.
// Gated to a running game: the in-game flag
// at 0x60042 (JP 0x70042) is cleared in attract/demo and set from
// game start through continue, so the sequence is inert there;
// the Pocket menu (dip_pause low) and service mode also gate it.
// The once-per-life allowance re-arms on a new game, on game over
// (flag cleared) and when the game strips the power state at
// death (CPU writes of 0 to the power byte 0x602b4 or the Option
// count 0x600b4, JP +0x10000). A continue therefore gets a fresh
// allowance with its fresh ship.
wire flag_wr = ~lds_n &
    ( (ram_wr & cpu_addr == 23'h30021) |
      (addon_wr & cpu_addr == 23'h38021) );
wire strip_wr = ~uds_n & cpu_dout[15:8] == 8'd0 &
    ( (ram_wr   & (cpu_addr == 23'h3015a | cpu_addr == 23'h3005a)) |
      (addon_wr & (cpu_addr == 23'h3815a | cpu_addr == 23'h3805a)) );
reg ingame;
always @(posedge clk) begin
    if( rst )
        ingame <= 1'b0;
    else if( flag_wr )
        ingame <= cpu_dout[7:0] != 8'd0;
end
// Button pause (R): same freeze mechanism as the Pocket menu
// pause -- the vblank/IRQ gate below stops the game loop while
// video timing keeps rendering the held frame (frozen image, not
// black) and the sound clocks are gated in jtnemsis_game. Only
// toggles during a game with the Pocket menu closed; opening the
// menu while button-paused stacks both pauses and closing it
// returns to the button pause until R is pressed again. Game
// over / attract clears it, so it never carries into the next
// game. While paused the Konami press window is suspended, so
// the sequence can be entered calmly; death/continue cannot
// happen while the game loop is frozen.
reg paused_r;
reg pause_btn_d;
assign paused = paused_r;
always @(posedge clk) begin
    if( rst ) begin
        paused_r    <= 1'b0;
        pause_btn_d <= 1'b0;
    end else begin
        pause_btn_d <= pause_btn;
        if( !ingame )
            paused_r <= 1'b0;
        else if( pause_btn & ~pause_btn_d & dip_pause & service )
            paused_r <= ~paused_r;
    end
end
wire konami_rearm = arm_wr | strip_wr |
                    (flag_wr & cpu_dout[7:0] == 8'd0);
wire konami_enable = konami_on & ingame & dip_pause &
                     service & dipsw[18];  // service is active-low (idle 1); bit 18 low = Service Mode
wire        konami_inj_active;
wire [14:0] konami_inj_addr;
wire [ 7:0] konami_inj_data;
wire        konami_inj_we;
wire        konami_suppress_1e;
reg vblank_konami_d;
always @(posedge clk)
    vblank_konami_d <= vblank;
jtnemsis_konami u_konami(
    .rst        ( rst               ),
    .clk        ( clk               ),
    .pxl_cen    ( pxl_cen           ),
    .frame_tick ( vblank & ~vblank_konami_d ),
    .enable     ( konami_enable     ),
    .ingame     ( ingame            ),
    .hold_timer ( paused_r          ),
    .rearm      ( konami_rearm      ),
    .joystick1  ( joystick1         ),
    .joystick2  ( joystick2         ),
    .grant      ( jp_mode ? addon_cs_n : ram_cs_n ),
    .ram_q      ( jp_mode ? addon_hi_dout : ram_hi_dout ),
    .inj_active ( konami_inj_active ),
    .inj_addr   ( konami_inj_addr   ),
    .inj_data   ( konami_inj_data   ),
    .inj_we     ( konami_inj_we     ),
    .power_out  ( konami_power      ),
    .triggered  (                   ),
    .snd_req    ( konami_snd_req    ),
    .suppress_1e( konami_suppress_1e )
);
// Success sound: the game's own power-up activation sound
// (command byte 0x1e), injected on the sound latch once the
// grant completes, audible immediately even in button pause
// through the snd_window unmute in the game shell. Held while
// the Pocket menu is open; consumed by the single injection,
// so nothing replays on resume.
wire konami_snd_req;
reg vblank_snd_d;
always @(posedge clk)
    vblank_snd_d <= vblank;
jtnemsis_konami_snd u_konami_snd(
    .rst          ( rst              ),
    .clk          ( clk              ),
    .req          ( konami_snd_req   ),
    .menu_closed  ( dip_pause        ),
    .frame_tick   ( vblank & ~vblank_snd_d ),
    .suppress_1e  ( konami_suppress_1e ),
    .prog_byte    ( cpu_dout[7:0]    ),
    .data_n_in    ( data_n_dec       ),
    .sound_on_in  ( u13j_out[2]      ),
    .data_n_out   ( konami_snd_data_n ),
    .sound_on_out ( konami_snd_on_n  ),
    .db_override  ( konami_snd_db_ovr ),
    .snd_window   ( snd_window       )
);
assign data_n = konami_snd_data_n;

// Hitbox Normal/Small/Invincible (see jtnemsis_hitbox.v):
// substitutes ship collision window immediates (Small) or
// death-branch words (Invincible) on the CPU data bus while a
// game is running. Both follow the setting at once in game,
// mid-life included (the immediates are re-fetched on every
// collision run), and back to Normal just as fast. Attract/
// demo and the boot ROM checksum stay stock either way.
jtnemsis_hitbox u_hitbox(
    .rst           ( rst                             ),
    .clk           ( clk                             ),
    .small_on      ( small_on                        ),
    .inv_on        ( inv_on                          ),
    .jp_mode       ( jp_mode                         ),
    .arm_wr        ( arm_wr                          ),
    .flag_clear_wr ( flag_wr & cpu_dout[7:0] == 8'd0 ),
    .rnw           ( rnw                             ),
    .cpu_addr      ( cpu_addr                        ),
    .din_raw       ( cpu_din_raw                     ),
    .din           ( cpu_din                         ),
    .small_active  (                                 ),
    .inv_active    (                                 )
);

assign input_mux_sel = cpu_addr[2:1];

// The Nemesis board's optocouplers make its input ports active
// high, and its program reads them as-is. The GX400 board has no
// optocouplers: its ports are active low (MAME's KONAMI8 macros),
// and the JP program inverts IN0 right after reading it (program
// RAM 0x11606: not.b d7). Feeding the JP board the Nemesis
// polarity reads as every input pressed at once: the game starts
// on coin (start held), fires and triggers the power-up by
// itself, and directions cancel/invert. So invert the input
// ports in JP mode; the DIP3 byte (mux_d) is not an input port
// and keeps its polarity on both boards. The service bit
// (mux_a[2]) is the exception: it is already active low on the
// Nemesis board (no optocoupler on that line), so it passes
// through unchanged.
wire [7:0] mux_a = jp_mode ? input_mux_a ^ 8'hfb : input_mux_a;
wire [7:0] mux_b = jp_mode ? ~input_mux_b : input_mux_b;
wire [7:0] mux_c = jp_mode ? ~input_mux_c : input_mux_c;

// ** 4 x Dual 4-to-1 Line Multiplexer **
// ** [LS253] @ 3E, 3F, 3G, 3J         **
always @(*) begin
	case( input_mux_sel )
		2'b00: input_mux_out = mux_a;
		2'b01: input_mux_out = mux_b;
		2'b10: input_mux_out = mux_c;
		2'b11: input_mux_out = input_mux_d;
	endcase
end

// ---------------------------------------------------------------------------
// Address Decoding
// ---------------------------------------------------------------------------

// ** 3 x 3-to-8 Line Decoder **
// ** [LS138] @ 14J, 6J, 13G  **
// ** Tri 3-Input NOR Gate    **
// ** [LS27]  @ 16G           **
// ** Quad 2-Input NAND Gate  **
// ** [LS00]  @ 17J           **
// ** Hex Inverter            **
// ** [LS04]  @ 12G           **
// ** Quad 2-Input OR Gate    **
// ** [LS32]  @ 11E, 4J       **

// ---------------------------------------------------------------------------
// SDRAM Fix
// ---------------------------------------------------------------------------

// TODO: see if needed

`ifdef SDRAM_FIX

// ram_cs and vram_cs signals go down before DSWn signals
// that causes a false read request to the SDRAM. In order
// to avoid that a little bit of logic is needed:

always @(posedge clk) if( cpu_cen ) begin
	reg_ram_cs <= pre_ram_cs_n;
	dsn_dly    <= &{ udsw_n, ldsw_n }; // low if any DSWn was low
end
`endif

// ---------------------------------------------------------------------------
// CPU Clock Enables
// ---------------------------------------------------------------------------

// generate enPhi1 and enPhi2 for fx68k by advancing and delaying 9 MHz clock by 1 48 MHz clock
always @(posedge clk ) begin
	reg cpu_cen_dly;

	cpu_cen  <= cen_9;
	cpu_cen_dly <= cpu_cen;
	cpu_cenb <= cpu_cen_dly;
end

// ---------------------------------------------------------------------------
// CPU Data Bus Input
// ---------------------------------------------------------------------------

// Use = in always @(*) (like in jt_gng/sf).

// ** Triple 3-Input NAND Gate **
// ** [LS10] @ 16J             **
// ** Hex Inverter             **
// ** [LS04] @ 17G             **
// ** Dual 4-Input AND Gate    **
// ** [LS21] @ 12E             **

always @(*) begin
	case( 1'b0 )
		prom_cs_n:      cpu_din_raw = main_data;
		data_cs_n:      cpu_din_raw = tail_sel ? tail_data : main_data;
		ram_cs_n:       cpu_din_raw = { ram_hi_dout, ram_lo_dout };
		sram_cs_n:      cpu_din_raw = { 8'h00, sram_dout };
		addon_cs_n:     cpu_din_raw = { addon_hi_dout, addon_lo_dout };
		color_ram:      cpu_din_raw = pal_cpu_dout;
		dip1_g_n:       cpu_din_raw = { 8'h00, dipsw[7:0] };
		dip2_g_n:       cpu_din_raw = { 8'h00, dipsw[15:8] };
		test_g_n:       cpu_din_raw = { 8'h00, input_mux_d };
		input_mux_g_n:  cpu_din_raw = { 8'h00, input_mux_out };
		u11k_g_n:       cpu_din_raw = { 8'h00, u11k_out };
		u13j_g_n:       cpu_din_raw = { 8'h00, u13j_out };
		video_cs_n:     cpu_din_raw = video_din;
		default:        cpu_din_raw = jp_mode & cpu_addr[23:12] == 12'h05d
		                        ? { 15'd0, snd_busak_n } // 0x5d001 bit0: 1=Z80 owns bus
		                        : 16'hffff;
	endcase
end

// ---------------------------------------------------------------------------
// Addressable Latches
// ---------------------------------------------------------------------------

// ---------------------------------------------------------------------------
// dtack_n Generation
// ---------------------------------------------------------------------------

// from debug connector?
//
// ** Octal Buffer **
// ** [LS244] @ 7K **

// ** Triple 3-Input NAND Gate **
// ** [LS10] @ 16J             **
// ** Hex Inverter             **
// ** [LS04] @ 17G             **
// ** Quad 2-Input AND Gate    **
// ** [LS08] @ 11F             **

// ** Dual D Flip-Flop  **
// ** [LS74] @ 17E, top **

// ** Dual D Flip-Flop     **
// ** [LS74] @ 17E, bottom **

// ** Hex Inverter         **
// ** [LS04] @ 17G         **
// ** Tri 3-Input NOR Gate **
// ** [LS27]  @ 16G        **

// ** Dual D Flip-Flop **
// ** [LS74] @ 18F     **

// Schematic feeds prom_cs_n to both A and B selector inputs of mux
// so that it selects input D. In Verilog we can do it more explicitely
// by testing 3 signals and having a default case.
// 
// ** Dual 4-Line to 1-Line Data Selector/Multiplexer **
// ** [LS153] @ 16E                                   **
// --- Gradius Pocket addition: Fast setting ---------------------------
// Fast Mode setting (status bit 23, active-low, decoded in the
// shell; live, no reboot): Off = stock timing.
// On = CPU at 1.625x (see jtnemsis_gx400_cen, wired in the game
// shell from the same bit) plus zero-wait DTACK for the RAM/IO region
// below. Stock, that region waits for the next clk6 edge (the 17E top
// flop), so a faster CPU would spend part of its gain waiting on video
// edges; combinational lanes_idle removes that wait, as already proven
// on Salamander. PROM still waits for SDRAM, scroll/object and
// video/char RAM keep their video-timed paths. Game speed is
// frame-locked, so this only recovers dropped frames.
wire fast_cpu = fast_on;
assign dtack_other_n = fast_cpu ? lanes_idle : dtack_other_ff_n;

always @(*) begin
	case( { prom_cs_n & data_cs_n, vzure_objram_cs_n, vram_chara_cs_n } )
		3'b011:  dtack_n = ( lanes_idle | ~(tail_sel ? tail_ok : main_ok) ); // PROM (add ROM OK signal to wait for SDRAM ready)
		3'b101:  dtack_n = dtack_vzure_objram_n;   // VZURE or OBJRAM
		3'b110:  dtack_n = dtack_vram_chara_n;     // VRAMCS1-2, CHARA
		default: dtack_n = dtack_other_n;
	endcase
end

// ---------------------------------------------------------------------------
// Interrupt handling
// ---------------------------------------------------------------------------

// ** Hex D Flip-Flop    **
// ** [LS174] @ 17F, top **

// ** Hex D Flip-Flop       **
// ** [LS174] @ 17F, bottom **

// ** 10–Line to 4-Line Priority Encoder **
// ** [LS147] @ 16F                      **
// JP board IRQ4: the GX400 BIOS copies maindata chunks into program
// RAM from the IRQ4 handler (vector 0x70), one 128-byte chunk per
// interrupt, gated by latch bit u13j_q7 (written at 0x5e00e). The
// stock Nemesis board never raises IRQ4. MAME fires it at scanline
// 120; the falling edge of vblank (start of active display) is the
// closest existing timing signal and the copy timing is not
// critical. The handler clears the enable bit on entry and
// re-enables it while chunks remain, which clears the request.
reg vblank_d, irq4_req;
always @(posedge clk) begin
    vblank_d <= vblank;
    if( rst | ~jp_mode | ~u13j_out[7] )
        irq4_req <= 1'b0;
    else if( vblank_d & ~vblank )
        irq4_req <= 1'b1;
end

// Game loop runs only with the Pocket menu closed and the button
// pause off; either pause gates the interrupts (frozen game).
wire game_run = dip_pause & ~paused_r;
always @(*) begin
	if( irq4_req & game_run )
		ipl_n = 3'b011;
	else if( ~u16f_d2 & game_run )
		ipl_n = 3'b101;
	else if( ~u16f_d1 & game_run )
		ipl_n = 3'b110;
	else
		ipl_n = 3'b111;
end

// ---------------------------------------------------------------------------
// CPU
// ---------------------------------------------------------------------------

// ** Hex Inverter         **
// ** [LS04] @ 17G         **
// ** Quad 2-Input OR Gate **
// ** [LS32]  @ 15J        **

// ** 16-Bit Microprocessor **
// ** [68000] @ 14E         **

// ---------------------------------------------------------------------------
// ROM
// ---------------------------------------------------------------------------

// ---------------------------------------------------------------------------
// RAM
// ---------------------------------------------------------------------------

// ** 2 x CMOS 64 kbit SRAM **
// ** [8464] @ 16C, 17C     **
// ** Hex Inverter **
// ** [LS04] @ 17G **

// ** 2 x CMOS 64 kbit SRAM **
// ** [8464] @ 16A, 17A     **
// ** Hex Inverter **
// ** [LS04] @ 17G **

// Instances
jtnemsis_palram_if u_palram_if(
	.cpu_addr ( cpu_addr[11:1] ),
	.cpu_din  ( cpu_dout       ),
	.cs_n     ( color_ram      ),
	.rnw      ( rnw            ),
	.uds_n    ( uds_n          ),
	.lds_n    ( lds_n          ),
	.pal_addr ( pal_cpu_addr ),
	.pal_din  ( pal_cpu_din  ),
	.pal_we   ( pal_cpu_we   )
);

jtnemsis_68k_addr_dec u_addr_dec(
	.as_n           ( as_n           ),
	.lds_n          ( lds_n          ),
	.uds_n          ( uds_n          ),
	.cpu_addr       ( cpu_addr       ),
	.jp_mode        ( jp_mode        ),

	.prom_cs_n      ( prom_cs_n      ),
	.chara          ( chara          ),
	.excs_n         ( excs_n         ),
	.ram_cs_n       ( pre_ram_cs_n   ),
	.sram_cs_n      ( sram_cs_n      ),
	.data_cs_n      ( data_cs_n      ),
	.test_g_n       ( test_g_n       ),
	.vzure          ( vzure          ),
	.vramcs1        ( vramcs1        ),
	.vramcs2        ( vramcs2        ),
	.objram         ( objram         ),
	.color_ram      ( color_ram      ),
	.u11k_g_n       ( u11k_g_n       ),
	.u13j_g_n       ( u13j_g_n       ),
	.data_n         ( data_n_dec     ),
	.afe_n          ( afe_n          ),
	.input_mux_g_n  ( input_mux_g_n  ),
	.dip1_g_n       ( dip1_g_n       ),
	.dip2_g_n       ( dip2_g_n       )
);

jtframe_ff u_17e_top(
	.rst     ( rst        ),
	.clk     ( clk        ),
	.cen     ( 1'b1         ),
	.sigedge ( clk6       ),
	.set     ( lanes_idle        ),
	.clr     ( 1'b0         ),
	.din     ( lanes_idle        ),
	.q       ( dtack_other_ff_n ),
	.qn      (              )
);

jtframe_ff u_17e_bottom(
	.rst     ( rst               ),
	.clk     ( clk               ),
	.cen     ( 1'b1                ),
	.sigedge ( h1_n              ),
	.set     ( lanes_idle               ),
	.clr     ( 1'b0                ),
	.din     ( lanes_idle               ),
	.q       ( dtack_vzure_objram_n ),
	.qn      (                     )
);

jtframe_ff u_18f(
	.rst     ( rst             ),
	.clk     ( clk             ),
	.cen     ( 1'b1              ),
	.sigedge ( clk6_1h_2h        ),
	.set     ( lanes_idle             ),
	.clr     ( 1'b0              ),
	.din     ( dtack_other_n      ),
	.q       ( dtack_vram_chara_n ),
	.qn      (                   )
);

jtframe_ff u_17f_top(
	.rst     ( rst    ),
	.clk     ( clk    ),
	.cen     ( 1'b1     ),
	.sigedge ( vblank ),
	.set     ( irq16_set ),
	.clr     ( 1'b0     ),
	.din     ( 1'b0     ),
	.q       ( u16f_d2  ),
	.qn      (          )
);

jtframe_ff u_17f_bottom(
	.rst     ( rst    ),
	.clk     ( clk    ),
	.cen     ( 1'b1     ),
	.sigedge ( v256   ),
	.set     ( irq32_set ),
	.clr     ( 1'b0     ),
	.din     ( 1'b0     ),
	.q       ( u16f_d1  ),
	.qn      (          )
);

// Work RAM: 32kB on Nemesis (0x60000), 64kB program RAM on the JP
// board (0x10000). One 64kB RAM serves both; Nemesis addresses only
// the low half, exactly as before.
jtframe_ram #( .AW(15) ) u_ram_lo(
	.clk    ( clk                        ),
	.cen    ( 1'b1                         ),
	.addr   ( { jp_mode & cpu_addr[15], cpu_addr[14:1] } ),
	.data   ( ram_din[ 7:0]                ),
	.we     ( ram_lo_we ),
	.q      ( ram_lo_dout                  )
);

jtframe_ram #( .AW(15) ) u_ram_hi(
	.clk    ( clk                        ),
	.cen    ( 1'b1                         ),
	.addr   ( konami_inj_active & ~jp_mode ? konami_inj_addr
	                                       : { jp_mode & cpu_addr[15], cpu_addr[14:1] } ),
	.data   ( konami_inj_active & ~jp_mode ? konami_inj_data : ram_din[15:8] ),
	.we     ( konami_inj_active & ~jp_mode ? konami_inj_we : ram_hi_we ),
	.q      ( ram_hi_dout                  )
);

// JP addon (GX456) work RAM, 16kB at 0x70000.
jtframe_ram #( .AW(13) ) u_addon_lo(
	.clk    ( clk                        ),
	.cen    ( 1'b1                         ),
	.addr   ( cpu_addr[13:1]               ),
	.data   ( addon_din[ 7:0]              ),
	.we     ( addon_lo_we ),
	.q      ( addon_lo_dout                )
);

jtframe_ram #( .AW(13) ) u_addon_hi(
	.clk    ( clk                        ),
	.cen    ( 1'b1                         ),
	.addr   ( konami_inj_active & jp_mode ? konami_inj_addr[12:0]
	                                      : cpu_addr[13:1] ),
	.data   ( konami_inj_active & jp_mode ? konami_inj_data : addon_din[15:8] ),
	.we     ( konami_inj_active & jp_mode ? konami_inj_we : addon_hi_we ),
	.q      ( addon_hi_dout                )
);

// JP sound shared RAM, 16kB byte-wide dual-port. Hardware mapping
// (MAME sound_sharedram_word_r/w): 68k word W at 0x20000+2W holds
// Z80 byte W in its low byte; the high byte is not stored. The JP
// program uploads sound data with movep to odd addresses, which
// only lands correctly under this mapping.
wire [7:0] sram_dout;
jtframe_dual_ram #( .AW(14), .DW(8) ) u_sram(
	.clk0   ( clk            ),
	.data0  ( cpu_dout[ 7:0] ),
	.addr0  ( cpu_addr[14:1] ),
	.we0    ( sram_lo_we     ),
	.q0     ( sram_dout      ),
	.clk1   ( clk            ),
	.data1  ( sram2_din      ),
	.addr1  ( sram2_addr     ),
	.we1    ( sram2_we       ),
	.q1     ( sram2_q        )
);

`else

// Keep live generated MMR blocks at known addresses/data during scene playback.
assign cpu_addr = 23'd0;
assign cpu_dout = 16'd0;
assign chacs_n      = 1'b1;
assign objram_n     = 1'b1;
assign vcs1         = 1'b1;
assign vcs2         = 1'b1;
assign vzcs         = 1'b1;
assign rw_n         = 1'b1;
assign uds_n        = 1'b1;
assign lds_n        = 1'b1;
assign video_addr = 15'd0;
assign video_dout = 16'd0;
assign main_cs       = 1'b0;
assign main_addr     = 18'd0;
assign tail_cs       = 1'b0;
assign tail_addr     = 16'd0;
assign sram2_q_hi    = 8'd0;
assign sram2_q_lo    = 8'd0;
assign sound_on_n   = 1'b1;
assign data_n       = 1'b1;
assign sound_db     = 8'd0;
assign snd_halt_req = 1'b0;
assign snd_window   = 1'b0;
assign pal_cpu_addr = 11'd0;
assign pal_cpu_din  = 16'd0;
assign pal_cpu_we   = 2'b00;
assign u11k_mmr_cs = 1'b0;
assign u13j_mmr_cs = 1'b0;

`endif

// These outputs remain connected during NOMAIN scene runs so the generated
// MMR restore values continue to control the measured video hardware.
assign hflip     = u11k_out[2];
assign vflip     = u11k_out[3];
assign resolution_288_256   = u11k_out[4];
assign inter_non = u11k_out[5];

assign st_dout = debug_bus[1:0] == 2'd0 ? u11k_out :
                 debug_bus[1:0] == 2'd1 ? u13j_out :
                 debug_bus[1:0] == 2'd2 ? {2'b0, u11k_out[5:0]} : 8'd0;

// The LS259 enables are qualified by LDS/UDS in the address decoder. The
// measured RTL writes while selected even during read cycles, so rnw is held
// low here to preserve that addressable-latch behavior.

// ---------------------------------------------------------------------------
// COLOR RAM
// ---------------------------------------------------------------------------

// ** Quad 2-Input AND Gate   **
// ** [LS09] @ 4K, 4L, 5K, 5L **
assign u13j_out = {u13j_q7, u13j_q6, u13j_q5, u13j_q4,
                   u13j_q3, u13j_q2, u13j_q1, u13j_q0};

assign snd_halt_req = u13j_out[3];
assign u11k_out = {u11k_q7, u11k_q6, u11k_q5, u11k_q4,
                   u11k_q3, u11k_q2, u11k_q1, u11k_q0};

`ifdef JTFRAME_IOCTL_RD
assign ioctl_din = ioctl_addr[3] ? u13j_ioctl_din : u11k_ioctl_din;
`endif

always @( posedge clk ) if( pxl_cen ) begin
	red   <= pal_video_dout[4:0];
	green <= pal_video_dout[9:5];
	blue  <= pal_video_dout[14:10];
end

jtnemsis_u11k_mmr u11k_mmr(
	.rst        ( rst             ),
	.clk        ( clk             ),
	.cs         ( u11k_mmr_cs       ),
	.addr       ( cpu_addr[3:1]     ),
	.rnw        ( 1'b0              ),
	.din        ( u11k_latch_din ),
	.dout       (                   ),
	.u11k_q0    ( u11k_q0           ),
	.u11k_q1    ( u11k_q1           ),
	.u11k_q2    ( u11k_q2           ),
	.u11k_q3    ( u11k_q3           ),
	.u11k_q4    ( u11k_q4           ),
	.u11k_q5    ( u11k_q5           ),
	.u11k_q6    ( u11k_q6           ),
	.u11k_q7    ( u11k_q7           ),
	.ioctl_addr ( ioctl_addr[2:0]   ),
	.ioctl_din  ( u11k_ioctl_din    ),
	.debug_bus  ( 8'd0              ),
	.st_dout    (                   )
);

jtnemsis_u13j_mmr #(.SEEK(8)) u13j_mmr(
	.rst        ( rst             ),
	.clk        ( clk             ),
	.cs         ( u13j_mmr_cs       ),
	.addr       ( cpu_addr[3:1]     ),
	.rnw        ( 1'b0              ),
	.din        ( u13j_latch_din ),
	.dout       (                   ),
	.u13j_q0    ( u13j_q0           ),
	.u13j_q1    ( u13j_q1           ),
	.u13j_q2    ( u13j_q2           ),
	.u13j_q3    ( u13j_q3           ),
	.u13j_q4    ( u13j_q4           ),
	.u13j_q5    ( u13j_q5           ),
	.u13j_q6    ( u13j_q6           ),
	.u13j_q7    ( u13j_q7           ),
	.ioctl_addr ( ioctl_addr[2:0]   ),
	.ioctl_din  ( u13j_ioctl_din    ),
	.debug_bus  ( 8'd0              ),
	.st_dout    (                   )
);

`ifndef NOMAIN
fx68k u_cpu(
	.clk        ( clk       ), // input - 48 MHz
	.extReset   ( rst       ), // input - active high (real 68k reset is active low)
	.pwrUp      ( rst       ), // input
	.enPhi1     ( cpu_cen        ), // input
	.enPhi2     ( cpu_cenb       ), // input
	.HALTn      ( cpu_halt_n ), // input

	// Buses
	.eab        ( cpu_addr    ), // output
	.iEdb       ( cpu_din     ), // input
	.oEdb       ( cpu_dout    ), // output

	.eRWn       ( rnw         ), // output
	.LDSn       ( lds_n       ), // output
	.UDSn       ( uds_n       ), // output
	.ASn        ( as_n        ), // output
	.VPAn       ( vpa_n       ), // input

	.BERRn      ( 1'b1        ), // input

	// Bus arbitration
	.BRn        ( 1'b1        ), // input
	.BGACKn     ( 1'b1        ), // input

	.DTACKn     ( dtack_n      ), // input
	.IPL0n      ( ipl_n[0]    ), // input
	.IPL1n      ( ipl_n[1]    ), // input
	.IPL2n      ( ipl_n[2]    ), // input

	// Unused
	.BGn        (             ), // output
	.FC0        (             ), // output
	.FC1        (             ), // output
	.FC2        (             ), // output
	.oRESETn    (             ), // output
	.oHALTEDn   (             ), // output
	.VMAn       (             ), // output
	.E          (             )  // output
);
`endif

endmodule

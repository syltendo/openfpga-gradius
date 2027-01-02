/* SPDX-License-Identifier: GPL-3.0-or-later
   Bomber Man World / Bomber Man (Irem M90, 1991-1992) for the
   Analogue Pocket. A jtframe port of Martin Donlon's MiSTer core
   (Arcade-IremM90_MiSTer, GPL), whose board logic follows MAME's
   m90 driver. The YM2151 (jt51) and the jtframe framework are by
   Jotego.

   Download layout of the .rom file (single stream, 8-byte jtframe
   header first). Addresses below are FILE offsets; jtframe_dwnld
   subtracts JTFRAME_HEADER before comparing BA/PROM starts and
   driving prog_addr, so every start constant in macros.def and
   below is the file offset minus 8 (header-less space):
     0x000008  CPU ROM    (SDRAM bank 0, up to 512 kB)
     0x080008  GFX ROM    (SDRAM bank 1, 1 MB)
     0x180008  samples    (SDRAM bank 2, 128 kB; moved out of BRAM
                          to fit the Pocket's M10K budget)
     0x1A0008  sound CPU  (core BRAM, 64 kB)   -> bram_cs bit 1
     0x1B0008  CPU key    (core BRAM, 256 B)   -> bram_cs bit 0
     0x1B0108  board cfg  (1 byte, latched below)
   Everything from file 0x1A0008 on is the PROM tail
   (JTFRAME_PROM_START=0x1A0000 in header-less space):
   the framework hands those bytes to the game itself (prom_we).
   The SDRAM regions keep the core's own logical addressing; the
   adapters translate the core's absolute SDRAM addresses into bus
   word addresses. */

module jtm90_game(
    `include "jtframe_game_ports.inc" // see $JTFRAME/hdl/inc/jtframe_game_ports.inc
);

// Download ranges for the BRAM regions and the board cfg byte.
// These live in the PROM tail of the stream (JTFRAME_PROM_START):
// jtframe delivers PROM bytes to the game with prom_we and the
// header-less byte address on prog_addr, unlike SDRAM-bank writes,
// which arrive bank-relative and word-addressed on prog_addr.
// Header-less prog_addr space (file offset - JTFRAME_HEADER).
localparam [23:0] SNDCPU_BASE = 24'h1A0000,
                  CRYPT_BASE  = 24'h1B0000,
                  CFG_ADDR    = 24'h1B0100;

wire        ce_pix, ce_pix2;
wire [ 7:0] m90_r, m90_g, m90_b;
wire        m90_hs, m90_vs, m90_hb, m90_vb;
wire [15:0] m90_al, m90_ar;

wire [24:0] sdr_bg_addr_w, sdr_cpu_addr_w;
wire [63:0] bg_dout, cpu_dout;
wire        bg_req, bg_rdy, bg_64bit, cpu_req, cpu_rdy;

// Board configuration, latched from the download stream
// (bit7 secure, bit5 m99, bit4 rom_2mbit, bits[3:0] bank_mask).
// Default = Bomber Man World (0xa0) until a download provides it.
reg  [ 7:0] board_cfg = 8'ha0;
always @(posedge clk) begin
    if (prom_we && prog_addr == CFG_ADDR)
        board_cfg <= prog_data;
end

// Bomberman (Japan) shares board cfg 0x90 with Dynablaster /
// Atomic Punk but keeps its world/credits/lives variables at
// different RAM addresses (see m90.sv Start World), and the
// instance/ROM format carries no other per-set flag. Tell it
// apart by the first CPU ROM byte in the download stream
// (bank 0, word address 0, low byte first): the interrupt
// vector entry is 0xcc in Dynablaster/Atomic Punk, 0xd2 in
// Bomberman (Japan), 0x69 in the Bomber Man World sets. The
// following byte (0x08/0x06/0x0d) matches none of these, so
// latching on any of the three values is unambiguous.
reg japan_layout = 1'b0;
always @(posedge clk) begin
    if (prog_we && prog_ba == 2'd0 && prog_addr == 0 &&
        (prog_data == 8'hcc || prog_data == 8'hd2 ||
         prog_data == 8'h69))
        japan_layout <= (prog_data == 8'hd2);
end

// Button pause on R (button 3, JTFRAME_BUTTONS=3), every
// version, either pad: same freeze as the Pocket menu pause
// (pause_rq below gates the vblank interrupt and the sound
// clocks) but the frozen image stays visible at 75% brightness
// and the audio is muted; a second press resumes. R is ignored
// while the Pocket menu is open, so the menu pause (plain
// black, no JT logo) stacks on top and closing the menu
// returns to the button pause. A reset clears it, so a
// settings-change reboot boots running. See jtm90_pause.v.
wire btn_paused;
jtm90_pause u_pause(
    .clk       ( clk                          ),
    .rst       ( rst                          ),
    .pause_btn ( ~joystick1[6] | ~joystick2[6] ),
    .dip_pause ( dip_pause                    ),
    .r_in      ( m90_r                        ),
    .g_in      ( m90_g                        ),
    .b_in      ( m90_b                        ),
    .al_in     ( m90_al                       ),
    .ar_in     ( m90_ar                       ),
    .btn_paused( btn_paused                   ),
    .r_out     ( red                          ),
    .g_out     ( green                        ),
    .b_out     ( blue                         ),
    .al_out    ( fm_l                         ),
    .ar_out    ( fm_r                         )
);
assign HS    = m90_hs;
assign VS    = m90_vs;
assign LHBL  = ~m90_hb;
assign LVBL  = ~m90_vb;
assign pxl_cen  = ce_pix;
assign pxl2_cen = ce_pix2;
assign debug_view = 8'd0;

// BRAM download adapter: routes PROM-tail writes in the BRAM ranges
// to the core's bram port, exactly like the MiSTer top's rom_loader.
wire        in_sndcpu = prog_addr >= SNDCPU_BASE && prog_addr < CRYPT_BASE;
wire        in_crypt  = prog_addr >= CRYPT_BASE  && prog_addr < CFG_ADDR;
wire        bram_wr   = prom_we && (in_sndcpu || in_crypt);
wire [19:0] bram_addr = in_sndcpu ? prog_addr - SNDCPU_BASE :
                                    prog_addr - CRYPT_BASE;
wire [ 4:0] bram_cs   = in_sndcpu ? 5'b00010 :
                        in_crypt  ? 5'b00001 : 5'b00000;

jtm90_sdr_adapt #(.AW(16)) u_cpu_adapt (
    .clk       ( clk       ),
    .rst       ( rst       ),
    .sdr_addr  ( sdr_cpu_addr_w ),
    .sdr_dout  ( cpu_dout  ),
    .sdr_req   ( cpu_req   ),
    .sdr_rdy   ( cpu_rdy   ),
    .sdr_64bit ( 1'b1      ),
    .base      ( 25'h000000 ),
    .bus_cs    ( cpu_cs    ),
    .bus_addr  ( cpu_addr  ),
    .bus_data  ( cpu_data  ),
    .bus_ok    ( cpu_ok    )
);

jtm90_sdr_adapt #(.AW(17)) u_gfx_adapt (
    .clk       ( clk       ),
    .rst       ( rst       ),
    .sdr_addr  ( sdr_bg_addr_w ),
    .sdr_dout  ( bg_dout   ),
    .sdr_req   ( bg_req    ),
    .sdr_rdy   ( bg_rdy    ),
    .sdr_64bit ( bg_64bit  ),
    .base      ( 25'h400000 ),
    .bus_cs    ( gfx_cs    ),
    .bus_addr  ( gfx_addr  ),
    .bus_data  ( gfx_data  ),
    .bus_ok    ( gfx_ok    )
);

// Sample ROM: byte-wide reader over the third SDRAM bank
wire [16:0] sample_addr_w;
wire [ 7:0] sample_data_w;
wire [24:0] smp_sdr_addr;
wire [63:0] smp_sdr_dout;
wire        smp_sdr_req, smp_sdr_rdy;

jtm90_sdr_adapt #(.AW(14)) u_smp_adapt (
    .clk       ( clk       ),
    .rst       ( rst       ),
    .sdr_addr  ( smp_sdr_addr ),
    .sdr_dout  ( smp_sdr_dout ),
    .sdr_req   ( smp_sdr_req  ),
    .sdr_rdy   ( smp_sdr_rdy  ),
    .sdr_64bit ( 1'b1      ),
    .base      ( 25'h000000 ),
    .bus_cs    ( smp_cs    ),
    .bus_addr  ( smp_addr  ),
    .bus_data  ( smp_data  ),
    .bus_ok    ( smp_ok    )
);

jtm90_smp_reader u_smp_reader (
    .clk       ( clk       ),
    .rst       ( rst       ),
    .addr      ( sample_addr_w ),
    .data      ( sample_data_w ),
    .sdr_addr  ( smp_sdr_addr ),
    .sdr_data  ( smp_sdr_dout ),
    .sdr_req   ( smp_sdr_req  ),
    .sdr_rdy   ( smp_sdr_rdy  ),
    .sdr_64bit (             )
);


// Pocket settings in spare dipsw bits above the 16-bit game DSW.
// The CPU only reads dipsw[15:0] (through .dip_sw below), so bits
// 16+ are free. Both settings are active-low, so an all-ones
// DIP word -- PocketOS composes the word from all-ones and only
// preset variables clear bits -- means stock behaviour:
//   dipsw[18:16] Start World: ~value 0..5 = first..sixth world
//     (111 = first; substitution in m90.sv, all sets: Japan,
//     Africa, South America, North Pole, Eurasia, North
//     America in the World sets, World 1..World 6 in the first
//     game, which names no worlds).
//   dipsw[21] Power Boost: ~value 1 = On. Persistent
//     Off/On after Difficulty in every preset; Normal
//     game only, start/respawn with 2 bombs + flame 3,
//     Vs unchanged, timer untouched (see m90.sv).
//   dipsw[22] Unlimited Lives: ~value 1 = Unlimited,
//     top option of the Lives list (numeric Lives
//     options keep the bit set, so the composed
//     default and an all-ones word are stock lives).
//     Normal game only, coop included, Vs stock
//     (see m90.sv). dipsw[23] is spare.
//   dipsw[20:19] Player 1 is: ~value 0..3 = player slot 1..4,
//     whose colours in both games are White, Red, Blue, Yellow
//     (there is no Black slot). Pad 1 coin/start/joystick drive
//     the selected slot whole, like Salamander's Player 1 is, so
//     the HUD and credit side follow the slot. Pad 2 drives
//     White when pad 1 took another slot, otherwise Red (stock);
//     the remaining slots stay inactive. With the Cabinet DIP
//     set to 2 Player the Blue/Yellow slots cannot join, as on
//     the real cabinet; the default 4P Separate Coins can.
//     Bomberman (Japan) is a 2-player game outright (MAME
//     bombrman: 2 players, 2 coins, no Cabinet DIP): its program
//     never reads the P3/P4 coin/start bits, so Blue/Yellow
//     could not coin or start at all. Its preset only offers
//     White/Red; clamp here too so a Blue/Yellow value can
//     never leave pad 1 driving a slot the game ignores.
wire [2:0] start_world = ~dipsw[18:16];
wire power_boost = ~dipsw[21];
wire unlimited_lives = ~dipsw[22];
// No Speed Up setting: +1 skate is built into Power Boost.
wire [1:0] player_is_raw = ~dipsw[20:19];
wire [1:0] player_is   = (japan_layout && player_is_raw[1]) ?
                         2'd0 : player_is_raw;
wire [1:0] pad2_slot   = (player_is == 2'd0) ? 2'd1 : 2'd0;

// Only directions and the two game buttons reach the game:
// joystick bit 6 is the Pause button and must never leak into
// the slot inputs (m90.sv reads p1/p2_input[6] as a switch bit).
wire [9:0] pad1_input = { 4'b0000, ~joystick1[5:0] };
wire [9:0] pad2_input = { 4'b0000, ~joystick2[5:0] };
reg  [9:0] slot_input [0:3];
reg  [3:0] slot_coin;
reg  [3:0] slot_start;
integer si;
always @* begin
    for (si=0; si<4; si=si+1)
        slot_input[si] = 10'd0;
    slot_input[player_is] = pad1_input;
    slot_input[pad2_slot] = pad2_input;
    // jtframe coin/start lines are active-low, but the MiSTer
    // m90 core expects them active-high (its SYSTEM port and
    // P3/P4 switch bytes invert them for the CPU). Invert here:
    // passing them through made every idle coin/start look
    // pressed to the game, so Bomberman (Japan) auto-joined
    // the red player 2 on its Normal-mode join screen.
    slot_coin  = 4'b0000;
    slot_start = 4'b0000;
    slot_coin[player_is]  = ~coin[0];
    slot_coin[pad2_slot]  = ~coin[1];
    slot_start[player_is] = ~cab_1p[0];
    slot_start[pad2_slot] = ~cab_1p[1];
end

m90 u_m90 (
    .clk_sys        ( clk           ),
    .clk_ram        ( clk           ),
    .reset_n        ( ~rst          ),
    .ce_pix         ( ce_pix        ),
    .ce_pix2        ( ce_pix2       ),
    .board_cfg      ( board_cfg     ),
    .z80_reset_n    ( ~rst          ),
    .R              ( m90_r         ),
    .G              ( m90_g         ),
    .B              ( m90_b         ),
    .HSync          ( m90_hs        ),
    .VSync          ( m90_vs        ),
    .HBlank         ( m90_hb        ),
    .VBlank         ( m90_vb        ),
    .AUDIO_L        ( m90_al        ),
    .AUDIO_R        ( m90_ar        ),
    .coin           ( slot_coin     ),
    .start_buttons  ( slot_start    ),
    // jtframe joysticks are active-low, [BUTTONS+3:0], with the same
    // bit positions the core expects (0=right, 1=left, 2=down, 3=up,
    // 4/5=buttons); the core's upper input bits stay inactive
    .p1_input       ( slot_input[0] ),
    .p2_input       ( slot_input[1] ),
    .p3_input       ( slot_input[2] ),
    .p4_input       ( slot_input[3] ),
    // jtframe dipsw carries the MAME DSW value (preset values);
    // m90.sv expects MiSTer's active-low DIP bytes and inverts
    // them for the CPU read, with NL = dip_sw[8]. Invert here so
    // the CPU reads the DSW value and NL=0 (normal) at flip-off.
    .dip_sw         ( ~dipsw[23:0]  ),
    .start_world    ( start_world   ),
    .japan_layout   ( japan_layout  ),
    .power_boost    ( power_boost   ),
    .unlimited_lives( unlimited_lives ),
    // Pause while the Pocket menu is open (dip_pause is
    // jtframe's active-low pause: low in menu) or while the
    // R button pause is active. m90.sv gates the vblank
    // interrupt with it (the full MiSTer pause path blew the
    // Pocket fit) and pauses the sound; video timing keeps
    // running so the frozen image stays on screen.
    .pause_rq       ( ~dip_pause | btn_paused ),
    .cpu_paused     (               ),
    .cpu_turbo      ( 1'b0          ),
    .sdr_bg_addr    ( sdr_bg_addr_w ),
    .sdr_bg_dout    ( bg_dout       ),
    .sdr_bg_req     ( bg_req        ),
    .sdr_bg_rdy     ( bg_rdy        ),
    .sdr_bg_64bit   ( bg_64bit      ),
    .sdr_cpu_addr   ( sdr_cpu_addr_w ),
    .sdr_cpu_dout   ( cpu_dout      ),
    .sdr_cpu_req    ( cpu_req       ),
    .sdr_cpu_rdy    ( cpu_rdy       ),
    .clk_bram       ( clk           ),
    .bram_wr        ( bram_wr       ),
    .bram_data      ( prog_data     ),
    .bram_addr      ( bram_addr     ),
    .bram_cs        ( bram_cs       ),
    .sample_addr_o  ( sample_addr_w ),
    .sample_data_i  ( sample_data_w ),
    .ioctl_download ( 1'b0          ),
    .ioctl_index    ( 16'd0         ),
    .ioctl_wr       ( 1'b0          ),
    .ioctl_addr     ( 27'd0         ),
    .ioctl_dout     ( 8'd0          ),
    .ioctl_upload   ( 1'b0          ),
    .ioctl_upload_index (           ),
    .ioctl_din      (               ),
    .ioctl_rd       ( 1'b0          ),
    .ioctl_upload_req (             ),
    .hs_address     ( 20'd0         ),
    .hs_din         ( 8'd0          ),
    .hs_dout        (               ),
    .hs_write       ( 1'b0          ),
    .hs_read        ( 1'b0          ),
    .dbg_en_layers  ( 2'b11         ),
    .dbg_solid_sprites ( 1'b0       )
);

endmodule

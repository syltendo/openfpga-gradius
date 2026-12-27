/* SPDX-License-Identifier: GPL-3.0-or-later
   Quarth / Block Hole (Konami GX973, 1989) for the Analogue Pocket.
   A jtframe port of decoryah's MiSTer core (GPL-3.0), whose board
   logic follows MAME's blockhl.cpp; the K052109/K051960 chips and
   the 052526 CPU are Jotego's. */

module jtquarth_game(
    `include "jtframe_game_ports.inc" // see $JTFRAME/hdl/inc/jtframe_game_ports.inc
);

wire [ 7:0] snd_latch, cpu_dout, tilesys_dout, objsys_dout, pal_dout;
wire [ 7:0] st_main, st_video, st_snd;
wire        cpu_we, tilesys_cs, objsys_cs, pal_we, rmrd, rst8;
wire        tilesys_rom_dtack, obj_romrd, cpu_irq_n, snd_irq;

assign debug_view = st_main;
assign ram_din    = cpu_dout;

// Pocket additions: button pause on R (button 4, JTFRAME_BUTTONS=4)
// and Start Stage. The freeze is shared with the Pocket menu pause
// (dip_pause low in the menu): the vblank interrupt gate in
// jtquarth_main stops the game loop while video timing keeps
// rendering, and the sound clocks are gated below. The menu pause
// shows plain black (framework, JTFRAME_OSD_NOLOGO and
// -JTFRAME_CREDITS); the button pause keeps the frozen image at
// 75% brightness. Start Stage rides spare status bits 27:24; the
// all-ones pre-write sentinel decodes as stage 0.
wire        ingame, btn_paused;
wire        freeze = btn_paused | ~dip_pause;
wire [ 3:0] start_stage = dipsw == 32'hffff_ffff ? 4'd0 : dipsw[27:24];
wire [ 7:0] vid_r, vid_g, vid_b;
wire [15:0] snd_l, snd_r;

// Start Stage auto-start: changing Start Stage in the menu
// reboots onto the original attract/title flow, so the core
// then plays coin + Start 1P itself and lands directly in
// the chosen stage (see jtquarth_autostart). The injected
// inputs OR over the player's own, so manual coin/start
// still work and simply end the sequence early. Only coin 1
// and Start 1P are ever injected: the cooperation/versus
// selection after a 2P start, player 2 join and continue
// are untouched. LVBL is high during the visible frame, so
// its falling edge is the frame tick.
wire coin_inject, start_inject;
reg  lvbl_d;
always @(posedge clk) lvbl_d <= LVBL;

jtquarth_autostart u_autostart(
    .clk         ( clk          ),
    .rst         ( rst          ),
    .dip_pause   ( dip_pause    ),
    .service     ( service      ),
    .start_stage ( start_stage  ),
    .frame_tick  ( lvbl_d & ~LVBL ),
    .ingame      ( ingame       ),
    .coin_inject ( coin_inject  ),
    .start_inject( start_inject )
);

jtquarth_pause u_pause(
    .clk       ( clk                          ),
    .rst       ( rst                          ),
    .pause_btn ( ~joystick1[7] | ~joystick2[7] ),
    .dip_pause ( dip_pause                    ),
    .ingame    ( ingame                       ),
    .service   ( service                      ),
    .r_in      ( vid_r                        ),
    .g_in      ( vid_g                        ),
    .b_in      ( vid_b                        ),
    .al_in     ( snd_l                        ),
    .ar_in     ( snd_r                        ),
    .btn_paused( btn_paused                   ),
    .r_out     ( red                          ),
    .g_out     ( green                        ),
    .b_out     ( blue                         ),
    .al_out    ( fm_l                         ),
    .ar_out    ( fm_r                         )
);

jtquarth_main u_main(
    .rst            ( rst           ),
    .clk            ( clk           ),
    .cen24          ( cen24         ),
    .cpu_cen        (               ),

    .rom_addr       ( main_addr     ),
    .rom_data       ( main_data     ),
    .rom_cs         ( main_cs       ),
    .rom_ok         ( main_ok       ),
    .ram_we         ( ram_we        ),
    .ram_dout       ( ram_dout      ),
    .cpu_dout       ( cpu_dout      ),
    .cpu_we         ( cpu_we        ),

    .cab_1p         ( {cab_1p[1], cab_1p[0] | start_inject} ),
    .coin           ( {coin[1],   coin[0]   | coin_inject}  ),
    .service        ( service       ),
    .joystick1      ( joystick1[6:0] ),
    .joystick2      ( joystick2[6:0] ),
    .dipsw          ( dipsw[23:0]   ),
    .freeze         ( freeze        ),
    .start_stage    ( start_stage   ),
    .ingame         ( ingame        ),

    .rst8           ( rst8          ),
    .irq_n          ( cpu_irq_n     ),
    .tilesys_dout   ( tilesys_dout  ),
    .objsys_dout    ( objsys_dout   ),
    .pal_dout       ( pal_dout      ),
    .tilesys_rom_dtack( tilesys_rom_dtack ),
    .obj_romrd      ( obj_romrd     ),
    .obj_ok         ( lyro_ok       ),

    .rmrd           ( rmrd          ),
    .pal_we         ( pal_we        ),
    .tilesys_cs     ( tilesys_cs    ),
    .objsys_cs      ( objsys_cs     ),

    .snd_latch      ( snd_latch     ),
    .snd_irq        ( snd_irq       ),
    .st_dout        ( st_main       )
);

jtquarth_sound u_sound(
    .rst            ( rst           ),
    .clk            ( clk           ),
    .cen_fm         ( cen_fm & ~freeze ),
    .cen_fm2        ( cen_fm2 & ~freeze ),

    .snd_irq        ( snd_irq       ),
    .snd_latch      ( snd_latch     ),

    .rom_addr       ( snd_addr      ),
    .rom_cs         ( snd_cs        ),
    .rom_data       ( snd_data      ),
    .rom_ok         ( snd_ok        ),

    .fm_l           ( snd_l         ),
    .fm_r           ( snd_r         ),

    .debug_bus      ( debug_bus     ),
    .st_dout        ( st_snd        )
);

jtquarth_video u_video(
    .rst            ( rst           ),
    .clk            ( clk           ),
    .pxl_cen        ( pxl_cen       ),
    .pxl2_cen       ( pxl2_cen      ),
    .flip           ( dip_flip      ),

    .lhbl           ( LHBL          ),
    .lvbl           ( LVBL          ),
    .hs             ( HS            ),
    .vs             ( VS            ),

    .cpu_addr       ( main_addr[15:0] ),
    .cpu_dout       ( cpu_dout      ),
    .cpu_we         ( cpu_we        ),
    .tilesys_cs     ( tilesys_cs    ),
    .objsys_cs      ( objsys_cs     ),
    .pal_we         ( pal_we        ),
    .rmrd           ( rmrd          ),
    .tilesys_dout   ( tilesys_dout  ),
    .objsys_dout    ( objsys_dout   ),
    .pal_dout       ( pal_dout      ),
    .tilesys_rom_dtack( tilesys_rom_dtack ),
    .obj_romrd      ( obj_romrd     ),
    .irq_n          ( cpu_irq_n     ),
    .rst8           ( rst8          ),

    .lyrf_addr      ( lyrf_addr     ),
    .lyra_addr      ( lyra_addr     ),
    .lyrb_addr      ( lyrb_addr     ),
    .lyro_addr      ( lyro_addr     ),
    .lyrf_cs        ( lyrf_cs       ),
    .lyra_cs        ( lyra_cs       ),
    .lyrb_cs        ( lyrb_cs       ),
    .lyro_cs        ( lyro_cs       ),
    .lyrf_data      ( lyrf_data     ),
    .lyra_data      ( lyra_data     ),
    .lyrb_data      ( lyrb_data     ),
    .lyro_data      ( lyro_data     ),
    .lyra_ok        ( lyra_ok       ),
    .lyro_ok        ( lyro_ok       ),

    .red            ( vid_r         ),
    .green          ( vid_g         ),
    .blue           ( vid_b         ),

    .gfx_en         ( gfx_en        ),
    .debug_bus      ( debug_bus     ),
    .st_dout        ( st_video      )
);

endmodule

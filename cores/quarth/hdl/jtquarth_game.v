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

    .cab_1p         ( cab_1p[1:0]   ),
    .coin           ( coin[1:0]     ),
    .service        ( service       ),
    .joystick1      ( joystick1     ),
    .joystick2      ( joystick2     ),
    .dipsw          ( dipsw[23:0]   ),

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
    .cen_fm         ( cen_fm        ),
    .cen_fm2        ( cen_fm2       ),

    .snd_irq        ( snd_irq       ),
    .snd_latch      ( snd_latch     ),

    .rom_addr       ( snd_addr      ),
    .rom_cs         ( snd_cs        ),
    .rom_data       ( snd_data      ),
    .rom_ok         ( snd_ok        ),

    .fm_l           ( fm_l          ),
    .fm_r           ( fm_r          ),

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

    .red            ( red           ),
    .green          ( green         ),
    .blue           ( blue          ),

    .gfx_en         ( gfx_en        ),
    .debug_bus      ( debug_bus     ),
    .st_dout        ( st_video      )
);

endmodule

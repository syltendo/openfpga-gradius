/* SPDX-License-Identifier: GPL-3.0-or-later
   Quarth / Block Hole video: Jotego's K052109/K051962 tilemaps and
   K051960/K051937 sprites (the Aliens core's wrappers), wired as in
   decoryah's MiSTer core (Arcade-BlockHole_MiSTer, GPL-3.0) — the
   tile window uses his FIXED_MAP decode — but the graphics ROMs are
   served from SDRAM buses instead of block RAM: one 32-bit bus per
   tile layer over the same ROM image, one for the sprites, with
   decoryah's word address {colour[3:0], code/row} matching the
   MRA's sequential region layout. */

module jtquarth_video(
    input               rst,
    input               clk,
    input               pxl_cen,
    input               pxl2_cen,
    input               flip,

    output              lhbl,
    output              lvbl,
    output              hs,
    output              vs,

    // CPU interface
    input       [15:0]  cpu_addr,
    input       [ 7:0]  cpu_dout,
    input               cpu_we,
    input               tilesys_cs,
    input               objsys_cs,
    input               pal_we,
    input               rmrd,
    output      [ 7:0]  tilesys_dout,
    output      [ 7:0]  objsys_dout,
    output      [ 7:0]  pal_dout,
    output              tilesys_rom_dtack,
    output              obj_romrd,
    output              irq_n,
    output              rst8,

    // SDRAM buses (32-bit words)
    output      [16:2]  lyrf_addr,
    output      [16:2]  lyra_addr,
    output      [16:2]  lyrb_addr,
    output      [16:2]  lyro_addr,
    output              lyrf_cs,
    output              lyra_cs,
    output              lyrb_cs,
    output              lyro_cs,
    input       [31:0]  lyrf_data,
    input       [31:0]  lyra_data,
    input       [31:0]  lyrb_data,
    input       [31:0]  lyro_data,
    input               lyra_ok,
    input               lyro_ok,

    // pixels
    output      [ 7:0]  red,
    output      [ 7:0]  green,
    output      [ 7:0]  blue,

    input       [ 3:0]  gfx_en,
    input       [ 7:0]  debug_bus,
    output      [ 7:0]  st_dout
);

wire [ 8:0] hdump, vdump, vrender, vrender1;
wire [12:0] pre_f, pre_a, pre_b;
wire [ 7:0] col_f, col_a, col_b;
wire        blnk_f, blnk_a, blnk_b;
wire [ 7:0] pxl_f;
wire [11:0] pxl_a, pxl_b;
wire [ 7:0] st_scr, st_obj;

assign st_dout = debug_bus[5] ? st_obj : st_scr;

// Tile ROM word address, decoryah's layout: {colour low nibble, code/row}
assign lyrf_addr = { col_f[3:0], pre_f[10:0] };
assign lyra_addr = { col_a[3:0], pre_a[10:0] };
assign lyrb_addr = { col_b[3:0], pre_b[10:0] };

/* verilator tracing_off */
jtaliens_scroll #(.FIXED_MAP(1)) u_scroll(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .pxl_cen    ( pxl_cen   ),
    .pxl2_cen   ( pxl2_cen  ),

    .lhbl       ( lhbl      ),
    .lvbl       ( lvbl      ),
    .hs         ( hs        ),
    .vs         ( vs        ),

    .gfx_cs     ( tilesys_cs),
    .cpu_we     ( cpu_we    ),
    .cpu_addr   ( cpu_addr  ),
    .cpu_dout   ( cpu_dout  ),
    .tile_dout  ( tilesys_dout ),
    .cpu_rom_dtack( tilesys_rom_dtack ),
    .rst8       ( rst8      ),

    .rmrd       ( rmrd      ),
    .irq_n      ( irq_n     ),
    .firq_n     (           ),
    .nmi_n      (           ),
    .flip       ( flip      ),
    .e          (           ),
    .q          (           ),

    .hdump      ( hdump     ),
    .vdump      ( vdump     ),
    .vrender    ( vrender   ),
    .vrender1   ( vrender1  ),

    .lyra_addr  ( pre_a     ),
    .lyrb_addr  ( pre_b     ),
    .lyrf_addr  ( pre_f     ),
    .lyrf_cs    ( lyrf_cs   ),
    .lyra_cs    ( lyra_cs   ),
    .lyrb_cs    ( lyrb_cs   ),
    .lyrf_data  ( lyrf_data ),
    .lyra_data  ( lyra_data ),
    .lyrb_data  ( lyrb_data ),
    .lyrf_col   ( col_f     ),
    .lyra_col   ( col_a     ),
    .lyrb_col   ( col_b     ),
    .lyrf_extra (           ),
    .lyra_extra (           ),
    .lyrb_extra (           ),
    // jt051962 takes the colour bits 7:5 (the palette) through
    .lyrf_cg    ( {col_f[7:5], 5'd0} ),
    .lyra_cg    ( {col_a[7:5], 5'd0} ),
    .lyrb_cg    ( {col_b[7:5], 5'd0} ),
    .lyra_ok    ( lyra_ok   ),

    .lyrf_blnk_n( blnk_f    ),
    .lyra_blnk_n( blnk_a    ),
    .lyrb_blnk_n( blnk_b    ),
    .lyrf_pxl   ( pxl_f     ),
    .lyra_pxl   ( pxl_a     ),
    .lyrb_pxl   ( pxl_b     ),

    .ioctl_addr ( 15'd0     ),
    .ioctl_ram  ( 1'b0      ),
    .ioctl_din  (           ),
    .mmr_dump   (           ),
    .gfx_en     ( gfx_en    ),
    .debug_bus  ( debug_bus ),
    .st_dout    ( st_scr    )
);
/* verilator tracing_on */

// ------------------------------------------------------------------ sprites
wire [12:0] ocode;
wire [ 7:0] opal;
wire [11:0] pxl_o;
wire        blnk_o, o_shadow;

/* verilator tracing_off */
jtaliens_obj u_obj(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .pxl_cen    ( pxl_cen   ),

    .hs         ( hs        ),
    .vs         ( vs        ),
    .lvbl       ( lvbl      ),
    .lhbl       ( lhbl      ),
    .hdump      ( hdump     ),
    .vdump      ( vrender   ),

    .cs         ( objsys_cs ),
    .cpu_addr   ( cpu_addr[10:0] ),
    .cpu_dout   ( cpu_dout  ),
    .cpu_we     ( cpu_we    ),
    .cpu_din    ( objsys_dout ),

    .irq_n      (           ),
    .nmi_n      (           ),
    .romrd      ( obj_romrd ),
    .pal        ( opal      ),
    .code       ( ocode     ),
    .code_eff   ( {1'b0, ocode} ),
    .pal_eff    ( opal      ),
    .rom_addr   ( lyro_addr ),
    .rom_data   ( lyro_data ),
    .rom_ok     ( lyro_ok   ),
    .rom_cs     ( lyro_cs   ),

    .pxl        ( pxl_o     ),
    .blank_n    ( blnk_o    ),
    .shadow     ( o_shadow  ),

    .ioctl_addr ( 11'd0     ),
    .ioctl_ram  ( 1'b0      ),
    .ioctl_din  (           ),
    .dump_reg   (           ),
    .gfx_en     ( gfx_en    ),
    .debug_bus  ( debug_bus ),
    .st_dout    ( st_obj    )
);
/* verilator tracing_on */

jtquarth_colmix u_colmix(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .pxl_cen    ( pxl_cen   ),

    .pal_we     ( pal_we    ),
    .cpu_addr   ( cpu_addr[10:0] ),
    .cpu_dout   ( cpu_dout  ),
    .pal_dout   ( pal_dout  ),

    .lyrf_pxl   ( pxl_f     ),
    .lyrf_blnk_n( blnk_f    ),
    .lyra_pxl   ( pxl_a     ),
    .lyra_blnk_n( blnk_a    ),
    .lyrb_pxl   ( pxl_b     ),
    .lyrb_blnk_n( blnk_b    ),
    .lyro_pxl   ( pxl_o     ),
    .lyro_blnk_n( blnk_o    ),
    .shadow     ( o_shadow  ),

    .red        ( red       ),
    .green      ( green     ),
    .blue       ( blue      )
);

endmodule

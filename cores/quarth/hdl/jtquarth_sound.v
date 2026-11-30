/* SPDX-License-Identifier: GPL-3.0-or-later
   Quarth / Block Hole sound board, from decoryah's MiSTer core
   (Arcade-BlockHole_MiSTer, GPL-3.0), following MAME's audio_map:
   a Z80 at 3.579545 MHz and a YM2151 on the same clock.
     0000-7FFF ROM, 8000-87FF RAM, A000 the sound latch (read),
     C000-C001 the YM2151; E00C-E00D writes go nowhere.
   The main CPU's write to 1F88 raises the Z80's IRQ, held until
   the Z80 takes it (HOLD_LINE): cleared at the interrupt
   acknowledge cycle (M1 with IORQ). The YM2151's IRQ is not
   connected. MAME's mix: both channels at 0.60 into mono. */

module jtquarth_sound(
    input               rst,
    input               clk,
    input               cen_fm,
    input               cen_fm2,

    // communication with main CPU
    input               snd_irq,
    input       [ 7:0]  snd_latch,

    // ROM (SDRAM bank 1)
    output      [14:0]  rom_addr,
    output reg          rom_cs,
    input       [ 7:0]  rom_data,
    input               rom_ok,

    // Sound output (the board is mono: the mix goes to both)
    output signed [15:0] fm_l,
    output signed [15:0] fm_r,

    input       [ 7:0]  debug_bus,
    output      [ 7:0]  st_dout
);

wire [15:0] A;
wire [ 7:0] cpu_dout, ram_dout, fm_dout;
reg  [ 7:0] cpu_din;
wire        m1_n, mreq_n, iorq_n, rd_n, wr_n, rfsh_n;
reg         ram_cs, latch_cs, fm_cs;
reg         irq = 1'b0;

assign rom_addr = A[14:0];
assign st_dout  = A[15:8];

always @(posedge clk) begin
    if( rst )                   irq <= 1'b0;
    else if( snd_irq )          irq <= 1'b1;
    else if( !m1_n && !iorq_n ) irq <= 1'b0;
end

wire mem_acc = !mreq_n && rfsh_n;
always @* begin
    rom_cs   = mem_acc && !A[15] && !rd_n;
    ram_cs   = mem_acc && (A[15:11] == 5'b10000);
    latch_cs = mem_acc && (A[15:12] == 4'hA) && !rd_n;
    fm_cs    = mem_acc && (A[15:12] == 4'hC);
end

always @* begin
    case(1'b1)
        rom_cs:   cpu_din = rom_data;
        ram_cs:   cpu_din = ram_dout;
        latch_cs: cpu_din = snd_latch;
        fm_cs:    cpu_din = fm_dout;
        default:  cpu_din = 8'hff;
    endcase
end

jtframe_sysz80 #(.RAM_AW(11), .CLR_INT(0)) u_cpu(
    .rst_n      ( ~rst      ),
    .clk        ( clk       ),
    .cen        ( cen_fm    ),
    .cpu_cen    (           ),
    .int_n      ( ~irq      ),
    .nmi_n      ( 1'b1      ),
    .busrq_n    ( 1'b1      ),
    .m1_n       ( m1_n      ),
    .mreq_n     ( mreq_n    ),
    .iorq_n     ( iorq_n    ),
    .rd_n       ( rd_n      ),
    .wr_n       ( wr_n      ),
    .rfsh_n     ( rfsh_n    ),
    .halt_n     (           ),
    .busak_n    (           ),
    .A          ( A         ),
    .cpu_din    ( cpu_din   ),
    .cpu_dout   ( cpu_dout  ),
    .ram_dout   ( ram_dout  ),
    .ram_cs     ( ram_cs    ),
    .rom_cs     ( rom_cs    ),
    .rom_ok     ( rom_ok    )
);

/* verilator tracing_off */
wire signed [15:0] ym_l, ym_r;
jt51 u_fm(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .cen        ( cen_fm    ),
    .cen_p1     ( cen_fm2   ),
    .cs_n       ( !fm_cs    ),
    .wr_n       ( wr_n      ),
    .a0         ( A[0]      ),
    .din        ( cpu_dout  ),
    .dout       ( fm_dout   ),
    .ct1        (           ),
    .ct2        (           ),
    .irq_n      (           ),
    .sample     (           ),
    .left       (           ),
    .right      (           ),
    .xleft      ( ym_l      ),
    .xright     ( ym_r      )
);
/* verilator tracing_on */

// (L + R) * 0.60, as 0.59375 = 19 / 32, saturated (decoryah)
wire signed [16:0] sum  = ym_l + ym_r;
wire signed [21:0] mix  = sum * 22'sd19;
wire signed [16:0] mixs = mix[21:5];
reg  signed [15:0] mono;
always @(posedge clk)
    mono <= (mixs > 17'sd32767) ? 16'sd32767 :
            (mixs < -17'sd32768) ? -16'sd32768 : mixs[15:0];
assign fm_l = mono;
assign fm_r = mono;

endmodule

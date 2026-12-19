// Salamander Sound Test overlay.
// Date: 2026-12-19
//
// Draws a black bar across the bottom 36 lines (y 188..223) of the
// 256x224 picture while enabled, with three text lines:
//   y 190..196  "SOUND TEST <n>  PLAYING|STOPPED"  (5x7 font, x1)
//   y 199..212  track title, uppercase             (5x7 font, x2)
//   y 215..221  "< > TRACK   B PLAY/STOP"          (5x7 font, x1)
// When disabled the input RGB passes through unchanged.
//
// jtframe convention: LHBL/LVBL are high during blanking. x counts
// pxl_cen pulses while !LHBL and resets while LHBL; y increments on
// the LHBL rising edge while !LVBL and resets while LVBL. RGB
// alignment against the registered colmix output is approximate
// (within a pixel); this only affects the bar/text position.
`default_nettype none

module jtsala_soundtest_overlay(input clk, input rst, input pxl_cen, input enable, input [3:0] track, input japan, input playing, input LHBL, input LVBL, input [7:0] red_in, input [7:0] green_in, input [7:0] blue_in, output [7:0] red, output [7:0] green, output [7:0] blue);

// ------------------------------------------------------------ counters
reg [8:0] x, y;
reg       lhbl_d;

always @(posedge clk) begin
    if (rst) begin
        x      <= 9'd0;
        y      <= 9'd0;
        lhbl_d <= 1'b1;
    end else begin
        lhbl_d <= LHBL;
        if (LVBL)
            y <= 9'd0;
        else if (LHBL && !lhbl_d)
            y <= y + 9'd1;
        if (LHBL)
            x <= 9'd0;
        else if (pxl_cen)
            x <= x + 9'd1;
    end
end

// ------------------------------------------------------------ text content
reg [8*16-1:0] title;
reg [4:0]      title_len;

always @* begin
    case ({japan, track})
        // Salamander (world)
        5'b0_0001: begin title = "POWER OF ANGER";    title_len = 5'd14; end
        5'b0_0010: begin title = "FLY HIGH";          title_len = 5'd8;  end
        5'b0_0011: begin title = "PLANET RATIS";      title_len = 5'd12; end
        5'b0_0100: begin title = "STARFIELD";         title_len = 5'd9;  end
        5'b0_0101: begin title = "BURN THE WIND";     title_len = 5'd13; end
        5'b0_0110: begin title = "DESTROY THEM ALL";  title_len = 5'd16; end
        5'b0_0111: begin title = "POISON OF SNAKE";   title_len = 5'd15; end
        5'b0_1000: begin title = "PEACE AGAIN";       title_len = 5'd11; end
        5'b0_1001: begin title = "CRYSTAL FOREVER";   title_len = 5'd15; end
        // Life Force (Japan); track 8 is unused there
        5'b1_0001: begin title = "POWER OF ANGER";    title_len = 5'd14; end
        5'b1_0010: begin title = "THUNDERBOLT";       title_len = 5'd11; end
        5'b1_0011: begin title = "PLANET RATIS";      title_len = 5'd12; end
        5'b1_0100: begin title = "SLASH FIGHTER";     title_len = 5'd13; end
        5'b1_0101: begin title = "COMBAT";            title_len = 5'd6;  end
        5'b1_0110: begin title = "DESTROY THEM ALL";  title_len = 5'd16; end
        5'b1_0111: begin title = "POISON OF SNAKE";   title_len = 5'd15; end
        5'b1_1000: begin title = "CRYSTAL FOREVER";   title_len = 5'd15; end
        5'b1_1001: begin title = "CRYSTAL FOREVER";   title_len = 5'd15; end
        default:   begin title = "---";               title_len = 5'd3;  end
    endcase
end

wire [7:0] digit = (track >= 4'd1 && track <= 4'd9) ?
                   (8'h30 + {4'd0, track}) : "-";

// 21 characters: "SOUND TEST n  PLAYING" / "SOUND TEST n  STOPPED"
wire [8*21-1:0] line1 = {"SOUND TEST ", digit, "  ",
                          playing ? "PLAYING" : "STOPPED"};
// 23 characters
wire [8*23-1:0] hint  = "< > TRACK   B PLAY/STOP";

// ------------------------------------------------------------ font ROM
// 5x7 glyphs, rows top to bottom, leftmost pixel is the MSB of each row.
function font_pixel;
    input [7:0] ch;
    input [2:0] row;
    input [2:0] col;
    reg [34:0] g;
    reg [4:0]  rbits;
    begin
        case (ch)
                "A": g = 35'b01110100011000111111100011000110001;
                "B": g = 35'b11110100011000111110100011000111110;
                "C": g = 35'b01110100011000010000100001000101110;
                "D": g = 35'b11100100101000110001100011001011100;
                "E": g = 35'b11111100001000011110100001000011111;
                "F": g = 35'b11111100001000011110100001000010000;
                "G": g = 35'b01110100011000010111100011000101111;
                "H": g = 35'b10001100011000111111100011000110001;
                "I": g = 35'b01110001000010000100001000010001110;
                "J": g = 35'b00111000100001000010000101001001100;
                "K": g = 35'b10001100101010011000101001001010001;
                "L": g = 35'b10000100001000010000100001000011111;
                "M": g = 35'b10001110111010110101100011000110001;
                "N": g = 35'b10001110011010110011100011000110001;
                "O": g = 35'b01110100011000110001100011000101110;
                "P": g = 35'b11110100011000111110100001000010000;
                "Q": g = 35'b01110100011000110001101011001001101;
                "R": g = 35'b11110100011000111110101001001010001;
                "S": g = 35'b01111100001000001110000010000111110;
                "T": g = 35'b11111001000010000100001000010000100;
                "U": g = 35'b10001100011000110001100011000101110;
                "V": g = 35'b10001100011000110001100010101000100;
                "W": g = 35'b10001100011000110101101011010101010;
                "X": g = 35'b10001010100010000100001000101010001;
                "Y": g = 35'b10001100010101000100001000010000100;
                "Z": g = 35'b11111000010001000100010001000011111;
                "0": g = 35'b01110100011001110101110011000101110;
                "1": g = 35'b00100011000010000100001000010001110;
                "2": g = 35'b01110100010000100110010001000011111;
                "3": g = 35'b11111000100010000010000011000101110;
                "4": g = 35'b00010001100101010010111110001000010;
                "5": g = 35'b11111100001111000001000011000101110;
                "6": g = 35'b00110010001000011110100011000101110;
                "7": g = 35'b11111000010001000100010000100001000;
                "8": g = 35'b01110100011000101110100011000101110;
                "9": g = 35'b01110100011000101111000010001001100;
                " ": g = 35'b00000000000000000000000000000000000;
                "<": g = 35'b00010001000100010000010000010000010;
                ">": g = 35'b01000001000001000001000100010001000;
                "/": g = 35'b00001000100001000100010000100010000;
                "-": g = 35'b00000000000000001110000000000000000;

            default: g = 35'd0;
        endcase
        rbits = g[((3'd6 - row) * 5) +: 5];
        font_pixel = (col < 3'd5) ? rbits[3'd4 - col] : 1'b0;
    end
endfunction

// ------------------------------------------------------------ geometry
wire in_bar = enable && (x < 9'd256) &&
              (y >= 9'd188) && (y < 9'd224);

// Line 1: x1, cell 6 px, 21 chars = 126 px, start x = 65
wire       in1   = in_bar && (y >= 9'd190) && (y < 9'd197) &&
                   (x >= 9'd65) && (x < 9'd191);
wire [8:0] rel1  = x - 9'd65;
wire [4:0] idx1  = rel1 / 6;
wire [4:0] idx1c = (idx1 > 5'd20) ? 5'd20 : idx1;
wire [2:0] col1  = rel1 % 6;
wire [2:0] row1  = y[2:0] - 3'd6; // y-190, valid while in1 (190 = 23*8+6)

// Title: x2, cell 12 px, centered on its length
wire [8:0] title_w = {4'd0, title_len} * 9'd12;
wire [8:0] start2  = (9'd256 - title_w) >> 1;
wire       in2     = in_bar && (y >= 9'd199) && (y < 9'd213) &&
                     (x >= start2) && (x < start2 + title_w);
wire [8:0] rel2    = x - start2;
wire [4:0] idx2    = rel2 / 12;
wire [4:0] idx2c   = (idx2 >= title_len) ? (title_len - 5'd1) : idx2;
wire [2:0] col2    = (rel2 % 12) >> 1;
wire [2:0] row2    = (y - 9'd199) >> 1;

// Hint: x1, cell 6 px, 23 chars = 138 px, start x = 59
wire       in3   = in_bar && (y >= 9'd215) && (y < 9'd222) &&
                   (x >= 9'd59) && (x < 9'd197);
wire [8:0] rel3  = x - 9'd59;
wire [4:0] idx3  = rel3 / 6;
wire [4:0] idx3c = (idx3 > 5'd22) ? 5'd22 : idx3;
wire [2:0] col3  = rel3 % 6;
wire [2:0] row3  = y[2:0] - 3'd7; // y-215, valid while in3 (215 = 26*8+7)

// Character fetch (strings are right-aligned in their vectors)
reg [7:0] ch1, ch2, ch3;
always @* begin
    ch1 = line1[((8'd20 - {3'd0, idx1c}) << 3) +: 8];
    ch2 = title[(({3'd0, ((title_len - 5'd1) - idx2c)}) << 3) +: 8];
    ch3 = hint [((8'd22 - {3'd0, idx3c}) << 3) +: 8];
end

wire pix1 = in1 && font_pixel(ch1, row1, col1);
wire pix2 = in2 && font_pixel(ch2, row2, col2);
wire pix3 = in3 && font_pixel(ch3, row3, col3);

// ------------------------------------------------------------ output
reg [7:0] r_out, g_out, b_out;
always @* begin
    if (!in_bar) begin
        // Disabled (or above the bar): pass the game picture through.
        r_out = red_in;
        g_out = green_in;
        b_out = blue_in;
    end else if (y == 9'd188) begin
        r_out = 8'd0;   g_out = 8'd160; b_out = 8'd192; // top border
    end else if (pix2) begin
        r_out = 8'd255; g_out = 8'd255; b_out = 8'd255; // title, white
    end else if (pix1) begin
        r_out = 8'd255; g_out = 8'd208; b_out = 8'd64;  // header, amber
    end else if (pix3) begin
        r_out = 8'd160; g_out = 8'd200; b_out = 8'd255; // hint, pale blue
    end else begin
        r_out = 8'd0;   g_out = 8'd0;   b_out = 8'd0;   // bar, black
    end
end

assign red   = r_out;
assign green = g_out;
assign blue  = b_out;

endmodule
`default_nettype wire

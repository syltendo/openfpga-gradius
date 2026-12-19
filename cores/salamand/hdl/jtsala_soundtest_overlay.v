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
//
// One shared font lookup serves all three lines (only one line is
// active at a time) and characters come from case functions rather
// than wide string vectors: the first version's three font copies
// plus 128-bit string muxes made Quartus fit time explode.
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
function [4:0] title_len(input jp, input [3:0] t);
    case ({jp, t})
            {1'b0,4'd1}: title_len = 5'd14;
            {1'b0,4'd2}: title_len = 5'd8;
            {1'b0,4'd3}: title_len = 5'd12;
            {1'b0,4'd4}: title_len = 5'd9;
            {1'b0,4'd5}: title_len = 5'd13;
            {1'b0,4'd6}: title_len = 5'd16;
            {1'b0,4'd7}: title_len = 5'd15;
            {1'b0,4'd8}: title_len = 5'd11;
            {1'b0,4'd9}: title_len = 5'd15;
            {1'b1,4'd1}: title_len = 5'd14;
            {1'b1,4'd2}: title_len = 5'd11;
            {1'b1,4'd3}: title_len = 5'd12;
            {1'b1,4'd4}: title_len = 5'd13;
            {1'b1,4'd5}: title_len = 5'd6;
            {1'b1,4'd6}: title_len = 5'd16;
            {1'b1,4'd7}: title_len = 5'd15;
            {1'b1,4'd8}: title_len = 5'd15;
            {1'b1,4'd9}: title_len = 5'd15;
        default: title_len = 5'd3;
    endcase
endfunction

function [7:0] title_char(input jp, input [3:0] t, input [4:0] idx);
    case ({jp, t, idx})
            {1'b0,4'd1,5'd0}: title_char = "P";
            {1'b0,4'd1,5'd1}: title_char = "O";
            {1'b0,4'd1,5'd2}: title_char = "W";
            {1'b0,4'd1,5'd3}: title_char = "E";
            {1'b0,4'd1,5'd4}: title_char = "R";
            {1'b0,4'd1,5'd5}: title_char = " ";
            {1'b0,4'd1,5'd6}: title_char = "O";
            {1'b0,4'd1,5'd7}: title_char = "F";
            {1'b0,4'd1,5'd8}: title_char = " ";
            {1'b0,4'd1,5'd9}: title_char = "A";
            {1'b0,4'd1,5'd10}: title_char = "N";
            {1'b0,4'd1,5'd11}: title_char = "G";
            {1'b0,4'd1,5'd12}: title_char = "E";
            {1'b0,4'd1,5'd13}: title_char = "R";
            {1'b0,4'd2,5'd0}: title_char = "F";
            {1'b0,4'd2,5'd1}: title_char = "L";
            {1'b0,4'd2,5'd2}: title_char = "Y";
            {1'b0,4'd2,5'd3}: title_char = " ";
            {1'b0,4'd2,5'd4}: title_char = "H";
            {1'b0,4'd2,5'd5}: title_char = "I";
            {1'b0,4'd2,5'd6}: title_char = "G";
            {1'b0,4'd2,5'd7}: title_char = "H";
            {1'b0,4'd3,5'd0}: title_char = "P";
            {1'b0,4'd3,5'd1}: title_char = "L";
            {1'b0,4'd3,5'd2}: title_char = "A";
            {1'b0,4'd3,5'd3}: title_char = "N";
            {1'b0,4'd3,5'd4}: title_char = "E";
            {1'b0,4'd3,5'd5}: title_char = "T";
            {1'b0,4'd3,5'd6}: title_char = " ";
            {1'b0,4'd3,5'd7}: title_char = "R";
            {1'b0,4'd3,5'd8}: title_char = "A";
            {1'b0,4'd3,5'd9}: title_char = "T";
            {1'b0,4'd3,5'd10}: title_char = "I";
            {1'b0,4'd3,5'd11}: title_char = "S";
            {1'b0,4'd4,5'd0}: title_char = "S";
            {1'b0,4'd4,5'd1}: title_char = "T";
            {1'b0,4'd4,5'd2}: title_char = "A";
            {1'b0,4'd4,5'd3}: title_char = "R";
            {1'b0,4'd4,5'd4}: title_char = "F";
            {1'b0,4'd4,5'd5}: title_char = "I";
            {1'b0,4'd4,5'd6}: title_char = "E";
            {1'b0,4'd4,5'd7}: title_char = "L";
            {1'b0,4'd4,5'd8}: title_char = "D";
            {1'b0,4'd5,5'd0}: title_char = "B";
            {1'b0,4'd5,5'd1}: title_char = "U";
            {1'b0,4'd5,5'd2}: title_char = "R";
            {1'b0,4'd5,5'd3}: title_char = "N";
            {1'b0,4'd5,5'd4}: title_char = " ";
            {1'b0,4'd5,5'd5}: title_char = "T";
            {1'b0,4'd5,5'd6}: title_char = "H";
            {1'b0,4'd5,5'd7}: title_char = "E";
            {1'b0,4'd5,5'd8}: title_char = " ";
            {1'b0,4'd5,5'd9}: title_char = "W";
            {1'b0,4'd5,5'd10}: title_char = "I";
            {1'b0,4'd5,5'd11}: title_char = "N";
            {1'b0,4'd5,5'd12}: title_char = "D";
            {1'b0,4'd6,5'd0}: title_char = "D";
            {1'b0,4'd6,5'd1}: title_char = "E";
            {1'b0,4'd6,5'd2}: title_char = "S";
            {1'b0,4'd6,5'd3}: title_char = "T";
            {1'b0,4'd6,5'd4}: title_char = "R";
            {1'b0,4'd6,5'd5}: title_char = "O";
            {1'b0,4'd6,5'd6}: title_char = "Y";
            {1'b0,4'd6,5'd7}: title_char = " ";
            {1'b0,4'd6,5'd8}: title_char = "T";
            {1'b0,4'd6,5'd9}: title_char = "H";
            {1'b0,4'd6,5'd10}: title_char = "E";
            {1'b0,4'd6,5'd11}: title_char = "M";
            {1'b0,4'd6,5'd12}: title_char = " ";
            {1'b0,4'd6,5'd13}: title_char = "A";
            {1'b0,4'd6,5'd14}: title_char = "L";
            {1'b0,4'd6,5'd15}: title_char = "L";
            {1'b0,4'd7,5'd0}: title_char = "P";
            {1'b0,4'd7,5'd1}: title_char = "O";
            {1'b0,4'd7,5'd2}: title_char = "I";
            {1'b0,4'd7,5'd3}: title_char = "S";
            {1'b0,4'd7,5'd4}: title_char = "O";
            {1'b0,4'd7,5'd5}: title_char = "N";
            {1'b0,4'd7,5'd6}: title_char = " ";
            {1'b0,4'd7,5'd7}: title_char = "O";
            {1'b0,4'd7,5'd8}: title_char = "F";
            {1'b0,4'd7,5'd9}: title_char = " ";
            {1'b0,4'd7,5'd10}: title_char = "S";
            {1'b0,4'd7,5'd11}: title_char = "N";
            {1'b0,4'd7,5'd12}: title_char = "A";
            {1'b0,4'd7,5'd13}: title_char = "K";
            {1'b0,4'd7,5'd14}: title_char = "E";
            {1'b0,4'd8,5'd0}: title_char = "P";
            {1'b0,4'd8,5'd1}: title_char = "E";
            {1'b0,4'd8,5'd2}: title_char = "A";
            {1'b0,4'd8,5'd3}: title_char = "C";
            {1'b0,4'd8,5'd4}: title_char = "E";
            {1'b0,4'd8,5'd5}: title_char = " ";
            {1'b0,4'd8,5'd6}: title_char = "A";
            {1'b0,4'd8,5'd7}: title_char = "G";
            {1'b0,4'd8,5'd8}: title_char = "A";
            {1'b0,4'd8,5'd9}: title_char = "I";
            {1'b0,4'd8,5'd10}: title_char = "N";
            {1'b0,4'd9,5'd0}: title_char = "C";
            {1'b0,4'd9,5'd1}: title_char = "R";
            {1'b0,4'd9,5'd2}: title_char = "Y";
            {1'b0,4'd9,5'd3}: title_char = "S";
            {1'b0,4'd9,5'd4}: title_char = "T";
            {1'b0,4'd9,5'd5}: title_char = "A";
            {1'b0,4'd9,5'd6}: title_char = "L";
            {1'b0,4'd9,5'd7}: title_char = " ";
            {1'b0,4'd9,5'd8}: title_char = "F";
            {1'b0,4'd9,5'd9}: title_char = "O";
            {1'b0,4'd9,5'd10}: title_char = "R";
            {1'b0,4'd9,5'd11}: title_char = "E";
            {1'b0,4'd9,5'd12}: title_char = "V";
            {1'b0,4'd9,5'd13}: title_char = "E";
            {1'b0,4'd9,5'd14}: title_char = "R";
            {1'b1,4'd1,5'd0}: title_char = "P";
            {1'b1,4'd1,5'd1}: title_char = "O";
            {1'b1,4'd1,5'd2}: title_char = "W";
            {1'b1,4'd1,5'd3}: title_char = "E";
            {1'b1,4'd1,5'd4}: title_char = "R";
            {1'b1,4'd1,5'd5}: title_char = " ";
            {1'b1,4'd1,5'd6}: title_char = "O";
            {1'b1,4'd1,5'd7}: title_char = "F";
            {1'b1,4'd1,5'd8}: title_char = " ";
            {1'b1,4'd1,5'd9}: title_char = "A";
            {1'b1,4'd1,5'd10}: title_char = "N";
            {1'b1,4'd1,5'd11}: title_char = "G";
            {1'b1,4'd1,5'd12}: title_char = "E";
            {1'b1,4'd1,5'd13}: title_char = "R";
            {1'b1,4'd2,5'd0}: title_char = "T";
            {1'b1,4'd2,5'd1}: title_char = "H";
            {1'b1,4'd2,5'd2}: title_char = "U";
            {1'b1,4'd2,5'd3}: title_char = "N";
            {1'b1,4'd2,5'd4}: title_char = "D";
            {1'b1,4'd2,5'd5}: title_char = "E";
            {1'b1,4'd2,5'd6}: title_char = "R";
            {1'b1,4'd2,5'd7}: title_char = "B";
            {1'b1,4'd2,5'd8}: title_char = "O";
            {1'b1,4'd2,5'd9}: title_char = "L";
            {1'b1,4'd2,5'd10}: title_char = "T";
            {1'b1,4'd3,5'd0}: title_char = "P";
            {1'b1,4'd3,5'd1}: title_char = "L";
            {1'b1,4'd3,5'd2}: title_char = "A";
            {1'b1,4'd3,5'd3}: title_char = "N";
            {1'b1,4'd3,5'd4}: title_char = "E";
            {1'b1,4'd3,5'd5}: title_char = "T";
            {1'b1,4'd3,5'd6}: title_char = " ";
            {1'b1,4'd3,5'd7}: title_char = "R";
            {1'b1,4'd3,5'd8}: title_char = "A";
            {1'b1,4'd3,5'd9}: title_char = "T";
            {1'b1,4'd3,5'd10}: title_char = "I";
            {1'b1,4'd3,5'd11}: title_char = "S";
            {1'b1,4'd4,5'd0}: title_char = "S";
            {1'b1,4'd4,5'd1}: title_char = "L";
            {1'b1,4'd4,5'd2}: title_char = "A";
            {1'b1,4'd4,5'd3}: title_char = "S";
            {1'b1,4'd4,5'd4}: title_char = "H";
            {1'b1,4'd4,5'd5}: title_char = " ";
            {1'b1,4'd4,5'd6}: title_char = "F";
            {1'b1,4'd4,5'd7}: title_char = "I";
            {1'b1,4'd4,5'd8}: title_char = "G";
            {1'b1,4'd4,5'd9}: title_char = "H";
            {1'b1,4'd4,5'd10}: title_char = "T";
            {1'b1,4'd4,5'd11}: title_char = "E";
            {1'b1,4'd4,5'd12}: title_char = "R";
            {1'b1,4'd5,5'd0}: title_char = "C";
            {1'b1,4'd5,5'd1}: title_char = "O";
            {1'b1,4'd5,5'd2}: title_char = "M";
            {1'b1,4'd5,5'd3}: title_char = "B";
            {1'b1,4'd5,5'd4}: title_char = "A";
            {1'b1,4'd5,5'd5}: title_char = "T";
            {1'b1,4'd6,5'd0}: title_char = "D";
            {1'b1,4'd6,5'd1}: title_char = "E";
            {1'b1,4'd6,5'd2}: title_char = "S";
            {1'b1,4'd6,5'd3}: title_char = "T";
            {1'b1,4'd6,5'd4}: title_char = "R";
            {1'b1,4'd6,5'd5}: title_char = "O";
            {1'b1,4'd6,5'd6}: title_char = "Y";
            {1'b1,4'd6,5'd7}: title_char = " ";
            {1'b1,4'd6,5'd8}: title_char = "T";
            {1'b1,4'd6,5'd9}: title_char = "H";
            {1'b1,4'd6,5'd10}: title_char = "E";
            {1'b1,4'd6,5'd11}: title_char = "M";
            {1'b1,4'd6,5'd12}: title_char = " ";
            {1'b1,4'd6,5'd13}: title_char = "A";
            {1'b1,4'd6,5'd14}: title_char = "L";
            {1'b1,4'd6,5'd15}: title_char = "L";
            {1'b1,4'd7,5'd0}: title_char = "P";
            {1'b1,4'd7,5'd1}: title_char = "O";
            {1'b1,4'd7,5'd2}: title_char = "I";
            {1'b1,4'd7,5'd3}: title_char = "S";
            {1'b1,4'd7,5'd4}: title_char = "O";
            {1'b1,4'd7,5'd5}: title_char = "N";
            {1'b1,4'd7,5'd6}: title_char = " ";
            {1'b1,4'd7,5'd7}: title_char = "O";
            {1'b1,4'd7,5'd8}: title_char = "F";
            {1'b1,4'd7,5'd9}: title_char = " ";
            {1'b1,4'd7,5'd10}: title_char = "S";
            {1'b1,4'd7,5'd11}: title_char = "N";
            {1'b1,4'd7,5'd12}: title_char = "A";
            {1'b1,4'd7,5'd13}: title_char = "K";
            {1'b1,4'd7,5'd14}: title_char = "E";
            {1'b1,4'd8,5'd0}: title_char = "C";
            {1'b1,4'd8,5'd1}: title_char = "R";
            {1'b1,4'd8,5'd2}: title_char = "Y";
            {1'b1,4'd8,5'd3}: title_char = "S";
            {1'b1,4'd8,5'd4}: title_char = "T";
            {1'b1,4'd8,5'd5}: title_char = "A";
            {1'b1,4'd8,5'd6}: title_char = "L";
            {1'b1,4'd8,5'd7}: title_char = " ";
            {1'b1,4'd8,5'd8}: title_char = "F";
            {1'b1,4'd8,5'd9}: title_char = "O";
            {1'b1,4'd8,5'd10}: title_char = "R";
            {1'b1,4'd8,5'd11}: title_char = "E";
            {1'b1,4'd8,5'd12}: title_char = "V";
            {1'b1,4'd8,5'd13}: title_char = "E";
            {1'b1,4'd8,5'd14}: title_char = "R";
            {1'b1,4'd9,5'd0}: title_char = "C";
            {1'b1,4'd9,5'd1}: title_char = "R";
            {1'b1,4'd9,5'd2}: title_char = "Y";
            {1'b1,4'd9,5'd3}: title_char = "S";
            {1'b1,4'd9,5'd4}: title_char = "T";
            {1'b1,4'd9,5'd5}: title_char = "A";
            {1'b1,4'd9,5'd6}: title_char = "L";
            {1'b1,4'd9,5'd7}: title_char = " ";
            {1'b1,4'd9,5'd8}: title_char = "F";
            {1'b1,4'd9,5'd9}: title_char = "O";
            {1'b1,4'd9,5'd10}: title_char = "R";
            {1'b1,4'd9,5'd11}: title_char = "E";
            {1'b1,4'd9,5'd12}: title_char = "V";
            {1'b1,4'd9,5'd13}: title_char = "E";
            {1'b1,4'd9,5'd14}: title_char = "R";
        default: title_char = " ";
    endcase
endfunction

function [7:0] hint_char(input [4:0] idx);
    case (idx)
            5'd0: hint_char = "<";
            5'd1: hint_char = " ";
            5'd2: hint_char = ">";
            5'd3: hint_char = " ";
            5'd4: hint_char = "T";
            5'd5: hint_char = "R";
            5'd6: hint_char = "A";
            5'd7: hint_char = "C";
            5'd8: hint_char = "K";
            5'd9: hint_char = " ";
            5'd10: hint_char = " ";
            5'd11: hint_char = " ";
            5'd12: hint_char = "B";
            5'd13: hint_char = " ";
            5'd14: hint_char = "P";
            5'd15: hint_char = "L";
            5'd16: hint_char = "A";
            5'd17: hint_char = "Y";
            5'd18: hint_char = "/";
            5'd19: hint_char = "S";
            5'd20: hint_char = "T";
            5'd21: hint_char = "O";
            5'd22: hint_char = "P";
        default: hint_char = " ";
    endcase
endfunction

wire [7:0] digit = (track >= 4'd1 && track <= 4'd9) ?
                   (8'h30 + {4'd0, track}) : "-";

// "SOUND TEST n  PLAYING" / "SOUND TEST n  STOPPED", 21 chars
function [7:0] line1_char(input [4:0] idx, input [7:0] dig, input play);
    case (idx)
        5'd0: line1_char = "S"; 5'd1: line1_char = "O";
        5'd2: line1_char = "U"; 5'd3: line1_char = "N";
        5'd4: line1_char = "D"; 5'd5: line1_char = " ";
        5'd6: line1_char = "T"; 5'd7: line1_char = "E";
        5'd8: line1_char = "S"; 5'd9: line1_char = "T";
        5'd10: line1_char = " ";
        5'd11: line1_char = dig;
        5'd12: line1_char = " "; 5'd13: line1_char = " ";
        5'd14: line1_char = play ? "P" : "S";
        5'd15: line1_char = play ? "L" : "T";
        5'd16: line1_char = play ? "A" : "O";
        5'd17: line1_char = play ? "Y" : "P";
        5'd18: line1_char = play ? "I" : "P";
        5'd19: line1_char = play ? "N" : "E";
        5'd20: line1_char = play ? "G" : "D";
        default: line1_char = " ";
    endcase
endfunction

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

// Character index/column counters, advanced with x on pxl_cen so
// they always match the current pixel. No dividers: the first
// versions' /6 and /12 geometry plus wide string muxes made
// Quartus fit time explode (CI runs >25 min vs ~7 min stock).
reg [4:0] idx1, idx2, idx3;
reg [2:0] col1, col3;
reg [3:0] col12;

wire [4:0] tlen    = title_len(japan, track);
wire [8:0] title_w = {tlen, 3'b000} + {1'b0, tlen, 2'b00}; // len*12
wire [8:0] start2  = (9'd256 - title_w) >> 1;

always @(posedge clk) begin
    if (rst || LHBL) begin
        idx1 <= 5'd0; col1 <= 3'd0;
        idx2 <= 5'd0; col12 <= 4'd0;
        idx3 <= 5'd0; col3 <= 3'd0;
    end else if (pxl_cen) begin
        // Line 1: cell 6 px from x=65
        if (x == 9'd64) begin idx1 <= 5'd0; col1 <= 3'd0; end
        else if (x >= 9'd65 && x < 9'd190) begin
            if (col1 == 3'd5) begin col1 <= 3'd0; idx1 <= idx1 + 5'd1; end
            else col1 <= col1 + 3'd1;
        end
        // Title: cell 12 px from start2
        if (x == start2 - 9'd1) begin idx2 <= 5'd0; col12 <= 4'd0; end
        else if (x >= start2 && x < start2 + title_w - 9'd1) begin
            if (col12 == 4'd11) begin col12 <= 4'd0; idx2 <= idx2 + 5'd1; end
            else col12 <= col12 + 4'd1;
        end
        // Hint: cell 6 px from x=59
        if (x == 9'd58) begin idx3 <= 5'd0; col3 <= 3'd0; end
        else if (x >= 9'd59 && x < 9'd196) begin
            if (col3 == 3'd5) begin col3 <= 3'd0; idx3 <= idx3 + 5'd1; end
            else col3 <= col3 + 3'd1;
        end
    end
end

wire in1 = in_bar && (y >= 9'd190) && (y < 9'd197) &&
           (x >= 9'd65) && (x < 9'd191);
wire [2:0] row1 = y[2:0] - 3'd6; // y-190, valid while in1
wire in2 = in_bar && (y >= 9'd199) && (y < 9'd213) &&
           (x >= start2) && (x < start2 + title_w);
wire [2:0] col2 = col12[3:1];
wire [2:0] row2 = (y - 9'd199) >> 1;
wire in3 = in_bar && (y >= 9'd215) && (y < 9'd222) &&
           (x >= 9'd59) && (x < 9'd197);
wire [2:0] row3 = y[2:0] - 3'd7; // y-215, valid while in3

// One shared font lookup: only one line is active at a time.
wire [7:0] ch  = in2 ? title_char(japan, track, idx2) :
                 in1 ? line1_char(idx1, digit, playing) :
                       hint_char(idx3);
wire [2:0] row = in2 ? row2 : in1 ? row1 : row3;
wire [2:0] col = in2 ? col2 : in1 ? col1 : col3;
wire       pix = (in1 || in2 || in3) && font_pixel(ch, row, col);

// ------------------------------------------------------------ output
reg [7:0] r_out, g_out, b_out;
always @* begin
    if (!in_bar) begin
        r_out = red_in;
        g_out = green_in;
        b_out = blue_in;
    end else if (y == 9'd188) begin
        r_out = 8'd0;   g_out = 8'd160; b_out = 8'd192; // top border
    end else if (pix && in2) begin
        r_out = 8'd255; g_out = 8'd255; b_out = 8'd255; // title, white
    end else if (pix && in1) begin
        r_out = 8'd255; g_out = 8'd208; b_out = 8'd64;  // header, amber
    end else if (pix) begin
        r_out = 8'd160; g_out = 8'd200; b_out = 8'd255; // hint, pale blue
    end else begin
        r_out = 8'd0;   g_out = 8'd0;   b_out = 8'd0;   // bar, black
    end
end

// Registered output: breaks the counter->char->font->RGB path at
// one master clock (1/8 pixel), uniformly for bar and passthrough.
reg [7:0] red_r, green_r, blue_r;
always @(posedge clk) begin
    red_r   <= r_out;
    green_r <= g_out;
    blue_r  <= b_out;
end
assign red   = red_r;
assign green = green_r;
assign blue  = blue_r;

endmodule
`default_nettype wire

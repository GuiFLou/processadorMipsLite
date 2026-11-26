`timescale 1ns / 1ps

// Roda uma ROM solta do compilador (alvo padrão, nasce em 0) até o HLT.
// iverilog -P tb_rom.ROM='"x.txt"' ...; vvp -n /tmp/tb_rom +IN0=5 +OUT0=120 +NOUT=1
// Cada IN recebe o próximo +INk nos switches; cada OUT é comparado com +OUTk.
module tb_rom;
    parameter BTN_STABLE = 3;
    parameter ROM = "tb_rom.txt";

    reg         CLOCK_50;
    reg  [17:0] SW;
    reg  [3:0]  KEY;
    wire [6:0]  HEX0, HEX1, HEX2, HEX3, HEX4, HEX5, HEX6;
    wire [17:0] LEDR;
    wire [7:0]  LCD_DATA;
    wire        LCD_EN, LCD_RS, LCD_RW, LCD_ON, LCD_BLON;

    Processador_GUI_MIPS #(
        .CPU_DIV(1),
        .BTN_STABLE(BTN_STABLE),
        .ROM_FILE(ROM),
        .LCD_T_POWER(8),
        .LCD_T_INIT1(4),
        .LCD_T_INIT2(3),
        .LCD_T_CLEAR(6),
        .LCD_T_CMD(4),
        .LCD_T_SETUP(2),
        .LCD_T_EN(2)
    ) uut (
        .CLOCK_50(CLOCK_50), .SW(SW), .KEY(KEY),
        .HEX0(HEX0), .HEX1(HEX1), .HEX2(HEX2), .HEX3(HEX3),
        .HEX4(HEX4), .HEX5(HEX5), .HEX6(HEX6), .LEDR(LEDR),
        .LCD_DATA(LCD_DATA), .LCD_EN(LCD_EN), .LCD_RS(LCD_RS),
        .LCD_RW(LCD_RW), .LCD_ON(LCD_ON), .LCD_BLON(LCD_BLON)
    );

    initial CLOCK_50 = 1'b0;
    always #10 CLOCK_50 = ~CLOCK_50;

    integer n;
    integer fails;
    integer nin;
    integer nout;
    integer expected_outs;
    integer value;
    reg [8*8-1:0] key_name;

    task pulse_enter;
        begin
            KEY[1] = 1'b0;
            repeat (BTN_STABLE + 20) @(posedge CLOCK_50);
            KEY[1] = 1'b1;
            repeat (BTN_STABLE + 20) @(posedge CLOCK_50);
        end
    endtask

    initial begin
        fails = 0;
        nin = 0;
        nout = 0;
        if (!$value$plusargs("NOUT=%d", expected_outs))
            expected_outs = -1;
        SW = 18'd0;
        KEY = 4'b1110;
        repeat (20) @(posedge CLOCK_50);
        KEY[0] = 1'b1;

        for (n = 0; n < 2000000 && !LEDR[16]; n = n + 1) begin
            @(posedge uut.clk_cpu);
            if (uut.is_in) begin
                $sformat(key_name, "IN%0d=%%d", nin);
                if (!$value$plusargs(key_name, value)) begin
                    $display("FAIL IN %0d sem +IN%0d", nin, nin);
                    fails = fails + 1;
                    value = 0;
                end
                SW = value[17:0];
                pulse_enter;
                nin = nin + 1;
            end else if (uut.is_out) begin
                @(posedge uut.clk_cpu);
                $sformat(key_name, "OUT%0d=%%d", nout);
                if (!$value$plusargs(key_name, value))
                    $display("OUT %0d = %0d", nout, $signed(uut.out_reg));
                else if ($signed(uut.out_reg) !== value) begin
                    $display("FAIL OUT %0d = %0d, esperado %0d", nout,
                             $signed(uut.out_reg), value);
                    fails = fails + 1;
                end else
                    $display("PASS OUT %0d = %0d", nout, value);
                pulse_enter;
                nout = nout + 1;
            end
        end

        if (!LEDR[16]) begin
            $display("FAIL sem HLT, PC %0d", uut.pc);
            fails = fails + 1;
        end
        if (expected_outs >= 0 && nout != expected_outs) begin
            $display("FAIL %0d OUTs, esperado %0d", nout, expected_outs);
            fails = fails + 1;
        end
        if (fails == 0)
            $display("PASS tb_rom %0s", ROM);
        else
            $display("FAIL tb_rom %0s: %0d falhas", ROM, fails);
        $finish;
    end
endmodule

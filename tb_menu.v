`timescale 1ns / 1ps

// Roda a imagem de reset so.txt: boas-vindas, menu, a area na opcao 1,
// dois fatoriais na opcao 2 e a troca da folha. O IN e o OUT do programa
// viram trap; quem espera o KEY[1] é o kernel. Se so.cms mudar, so.txt
// precisa ser remontado antes.
module tb_menu;
    parameter BTN_STABLE = 3;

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
        .ROM_FILE("so.txt"),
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
    integer picks;
    integer redraw_pc;
    integer nout;
    integer sw_in;
    integer saw0;
    integer saw1;
    integer saw_timer;
    integer guard;
    integer out0;
    integer out1;
    integer wdiff;
    reg     saw_stall;

    task pulse_key;
        input integer idx;
        begin
            KEY[idx] = 1'b0;
            repeat (BTN_STABLE + 20) @(posedge CLOCK_50);
            KEY[idx] = 1'b1;
            repeat (BTN_STABLE + 20) @(posedge CLOCK_50);
        end
    endtask

    task wait_mode;
        input integer wanted;
        begin
            for (n = 0; n < 100000 && uut.disp_mode !== wanted; n = n + 1) begin
                @(posedge uut.clk_cpu);
                if (LEDR[17])
                    saw_stall = 1'b1;
            end
            if (uut.disp_mode !== wanted) begin
                $display("FAIL modo %0d, ficou %0d", wanted, uut.disp_mode);
                fails = fails + 1;
            end
        end
    endtask

    task wait_row;
        input integer mode;
        input integer sel;
        input integer idv;
        input integer kind;
        begin
            for (n = 0; n < 200000 && !(uut.disp_mode === mode[7:0] &&
                 uut.disp_sel === sel[4:0] && uut.disp_id === idv[9:0] &&
                 uut.disp_pid === kind[3:0]); n = n + 1) begin
                @(posedge uut.clk_cpu);
                if (LEDR[17])
                    saw_stall = 1'b1;
            end
            if (uut.disp_mode !== mode[7:0] || uut.disp_sel !== sel[4:0] ||
                uut.disp_id !== idv[9:0] || uut.disp_pid !== kind[3:0]) begin
                $display("FAIL linha modo %0d sel %0d num %0d tipo %0d, ficou %0d %0d %0d %0d",
                         mode, sel, idv, kind,
                         uut.disp_mode, uut.disp_sel, uut.disp_id, uut.disp_pid);
                fails = fails + 1;
            end
        end
    endtask

    task reboot;
        begin
            KEY[0] = 1'b0;
            repeat (BTN_STABLE + 40) @(posedge CLOCK_50);
            KEY[0] = 1'b1;
            repeat (BTN_STABLE + 40) @(posedge CLOCK_50);
            saw_stall = 1'b0;
        end
    endtask

    /* Espera o IN ou o OUT do kernel parado no KEY[1]. */
    task wait_io;
        input integer is_out;
        begin
            for (n = 0; n < 400000; n = n + 1) begin
                if (is_out) begin
                    if (uut.stall_out)
                        n = 400000;
                end else if (uut.stall_in)
                    n = 400000;
                @(posedge uut.clk_cpu);
            end
            /* out_reg é gravado nesta mesma borda. */
            #1;
            if (is_out && !uut.is_out) begin
                $display("FAIL esperava OUT, modo %0d", uut.disp_mode);
                fails = fails + 1;
            end
            if (!is_out && !uut.is_in) begin
                $display("FAIL esperava IN, modo %0d", uut.disp_mode);
                fails = fails + 1;
            end
        end
    endtask

    /* O software viu o Enter e reescreveu a tela, zerando o ack. */
    task wait_rearm;
        begin
            for (n = 0; n < 100000 && uut.disp_ack !== 1'b0; n = n + 1) begin
                @(posedge uut.clk_cpu);
                if (LEDR[17])
                    saw_stall = 1'b1;
            end
            if (uut.disp_ack !== 1'b0) begin
                $display("FAIL rearm: ack ficou 1 no modo %0d", uut.disp_mode);
                fails = fails + 1;
            end
        end
    endtask

    /* Para no ciclo do SW em 4091 que grava o modo pedido. */
    task wait_disp_sw;
        input integer wanted;
        begin
            @(posedge uut.clk_cpu);
            #1;
            for (n = 0; n < 100000 && !(uut.memWrite && uut.is_disp_ctx &&
                                        uut.rf_b[7:0] == wanted); n = n + 1) begin
                @(posedge uut.clk_cpu);
                #1;
            end
            if (n == 100000) begin
                $display("FAIL SW do modo %0d nao chegou", wanted);
                fails = fails + 1;
            end
        end
    endtask

    /* Um ciclo de enter_pulse no ciclo atual, como um KEY[1] que chega agora. */
    task enter_now;
        begin
            force uut.enter_pulse = 1'b1;
            @(posedge uut.clk_cpu);
            #1;
            release uut.enter_pulse;
        end
    endtask

    initial begin
        fails = 0;
        saw_stall = 1'b0;
        SW = 18'd0;
        KEY = 4'b1111;
        KEY[0] = 1'b0;
        repeat (40) @(posedge CLOCK_50);
        KEY[0] = 1'b1;

        wait_mode(8'd2);
        repeat (8) @(posedge CLOCK_50);
        if (uut.u_lcd.line1[0] !== "B") begin
            $display("FAIL boas-vindas");
            fails = fails + 1;
        end else
            $display("PASS boas-vindas");

        pulse_key(1);
        wait_mode(8'd1);
        if (uut.disp_sel !== 5'd0) begin
            $display("FAIL menu sel=%0d", uut.disp_sel);
            fails = fails + 1;
        end else
            $display("PASS menu");

        pulse_key(2);
        pulse_key(2);
        @(posedge uut.clk_cpu);
        if (uut.disp_mode !== 8'd1 || uut.disp_sel !== 5'd2) begin
            $display("FAIL andar ate ARQ: mode=%0d sel=%0d", uut.disp_mode, uut.disp_sel);
            fails = fails + 1;
        end
        pulse_key(1);
        wait_row(22, 0, 0, 0);
        pulse_key(2);
        wait_row(22, 1, 0, 1);
        $display("PASS arquivos: VOLTA e depois RAIZ");
        if (saw_stall) begin
            $display("FAIL menu entrou em IN/OUT");
            fails = fails + 1;
        end else
            $display("PASS menu sem IN/OUT");
        reboot();
        wait_mode(8'd2);
        pulse_key(1);
        wait_mode(8'd1);

        pulse_key(1);
        wait_row(20, 0, 0, 1);
        pulse_key(1);
        wait_row(50, 0, 0, 0);
        $display("PASS lista abre em VOLTA");
        pulse_key(2);
        wait_row(50, 1, 0, 3);
        pulse_key(2);
        wait_row(50, 2, 1, 3);
        /* Enter no mesmo ciclo do SW que redesenha a linha da area. */
        fork
            pulse_key(3);
            begin
                wait_disp_sw(8'd50);
                enter_now();
            end
        join
        wait_mode(8'd3);
        if (uut.disp_mode === 8'd3)
            $display("PASS Enter no SW do redesenho vale");
        if (uut.disp_id !== 10'd0 || uut.disp_pid !== 4'd0) begin
            $display("FAIL run: id=%0d pid=%0d", uut.disp_id, uut.disp_pid);
            fails = fails + 1;
        end else
            $display("PASS run da area, pid 0");
        if (uut.IMEM.mem[3072] !== uut.HD.storage[1 * 256]) begin
            $display("FAIL folha da area");
            fails = fails + 1;
        end else
            $display("PASS folha da area");

        wait_io(0);
        if (uut.disp_mode !== 8'd14 || uut.u_lcd.line1[15] !== "I" ||
            uut.user_mode || uut.cause_reg !== 32'd3 ||
            uut.DRAM.mem[1036] !== 32'd1536 || uut.DRAM.mem[1037] !== 32'd2298) begin
            $display("FAIL IN da base: modo %0d causa %0d gp %0d sp %0d",
                     uut.disp_mode, uut.cause_reg,
                     uut.DRAM.mem[1036], uut.DRAM.mem[1037]);
            fails = fails + 1;
        end else
            $display("PASS IN da base em trap, contexto salvo");
        SW = 18'd4;
        pulse_key(1);
        if (uut.disp_mode === 8'd1 || uut.disp_ack !== 1'b0) begin
            $display("FAIL Enter do IN confirmou o menu");
            fails = fails + 1;
        end else
            $display("PASS Enter do IN nao confirma o menu");

        wait_io(0);
        SW = 18'd6;
        pulse_key(1);
        wait_io(1);
        if (uut.disp_mode !== 8'd15 || uut.u_lcd.line1[15] !== "O" ||
            uut.out_reg !== 32'd12 ||
            uut.HEX0 !== 7'b0100100 ||
            uut.HEX1 !== 7'b1111001 ||
            uut.HEX2 !== 7'b1000000) begin
            $display("FAIL area: out=%0d HEX0=%b HEX1=%b", uut.out_reg, uut.HEX0, uut.HEX1);
            fails = fails + 1;
        end else
            $display("PASS area 4x6/2 = 12");
        pulse_key(1);
        wait_mode(8'd1);
        if (uut.out_reg !== 32'd12 ||
            uut.HEX0 !== 7'b1111111 || uut.HEX1 !== 7'b1111111 ||
            uut.HEX2 !== 7'b1111111 || uut.HEX3 !== 7'b1111111 ||
            uut.HEX4 !== 7'b1111111 || uut.HEX5 !== 7'b1111111 ||
            uut.HEX6 !== 7'b1111111) begin
            $display("FAIL o menu nao apagou o visor");
            fails = fails + 1;
        end else
            $display("PASS o menu apagou o visor");
        if (uut.RF.rf[28] !== 32'd0) begin
            $display("FAIL gp do kernel %0d", uut.RF.rf[28]);
            fails = fails + 1;
        end else
            $display("PASS voltou ao menu com gp 0");

        pulse_key(2);
        @(posedge uut.clk_cpu);
        pulse_key(1);
        wait_mode(8'd7);
        pulse_key(2);
        @(posedge uut.clk_cpu);
        if (uut.disp_sel !== 5'd1) begin
            $display("FAIL quantos sel=%0d", uut.disp_sel);
            fails = fails + 1;
        end else
            $display("PASS quantos N=2");
        pulse_key(1);

        wait_row(20, 0, 0, 1);
        pulse_key(1);
        wait_row(50, 0, 0, 0);
        pulse_key(1);
        wait_row(20, 0, 0, 1);
        $display("PASS VOLTA nao conta");
        pulse_key(1);
        wait_row(50, 0, 0, 0);
        pulse_key(2);
        pulse_key(2);
        pulse_key(2);
        wait_row(50, 3, 2, 3);
        $display("PASS lista no fatorial");
        pulse_key(1);
        wait_row(20, 0, 0, 1);
        pulse_key(1);
        wait_row(50, 0, 0, 0);
        pulse_key(2);
        pulse_key(2);
        pulse_key(2);
        wait_row(50, 3, 2, 3);
        pulse_key(1);

        wait_mode(8'd3);
        if (uut.disp_id !== 10'd2 || uut.disp_pid !== 4'd0) begin
            $display("FAIL rodada: id=%0d pid=%0d", uut.disp_id, uut.disp_pid);
            fails = fails + 1;
        end else
            $display("PASS rodada comeca no fatorial, pid 0");

        nout = 0;
        sw_in = 5;
        saw0 = 0;
        saw1 = 0;
        saw_timer = 0;
        guard = 0;
        while (guard < 2000000 && nout < 2) begin
            @(posedge uut.clk_cpu);
            #1;
            guard = guard + 1;
            if ((uut.disp_mode === 8'd3 || uut.disp_mode === 8'd14 ||
                 uut.disp_mode === 8'd15) && uut.disp_pid === 4'd0)
                saw0 = 1;
            if ((uut.disp_mode === 8'd3 || uut.disp_mode === 8'd14 ||
                 uut.disp_mode === 8'd15) && uut.disp_pid === 4'd1)
                saw1 = 1;
            if (uut.cause_reg === 32'd5)
                saw_timer = 1;
            if (uut.stall_in) begin
                SW = sw_in;
                if (sw_in == 5)
                    sw_in = 3;
                pulse_key(1);
            end else if (uut.stall_out) begin
                /* out_reg grava na borda em que o OUT já está no ar. */
                @(posedge uut.clk_cpu);
                #1;
                if (nout == 0)
                    out0 = uut.out_reg;
                else
                    out1 = uut.out_reg;
                nout = nout + 1;
                pulse_key(1);
            end
        end
        if (nout != 2 ||
            !((out0 == 120 && out1 == 6) || (out0 == 6 && out1 == 120))) begin
            $display("FAIL fatoriais out=%0d depois %0d (n=%0d ciclos=%0d)",
                     out0, out1, nout, guard);
            fails = fails + 1;
        end else
            $display("PASS fatoriais 120 e 6");
        if (saw0 != 1 || saw1 != 1 || saw_timer != 1) begin
            $display("FAIL preempcao pid0=%0d pid1=%0d timer=%0d",
                     saw0, saw1, saw_timer);
            fails = fails + 1;
        end else
            $display("PASS preempcao alterna o PID");

        /* Enter no SW que troca RUN por MENU não pode confirmar o MENU. */
        fork
            begin
                wait_disp_sw(8'd1);
                enter_now();
            end
        join
        repeat (200) @(posedge uut.clk_cpu);
        if (uut.disp_mode !== 8'd1 || uut.disp_ack !== 1'b0) begin
            $display("FAIL troca de modo herdou o Enter: modo %0d ack %b",
                     uut.disp_mode, uut.disp_ack);
            fails = fails + 1;
        end else
            $display("PASS troca de modo zera o Enter coincidente");

        wdiff = 0;
        for (n = 0; n < 768; n = n + 1)
            if (uut.HD.storage[(31 * 256) + n] !==
                uut.HD.storage[(34 * 256) + n])
                wdiff = 1;
        if (wdiff != 1) begin
            $display("FAIL janelas 31 e 34 iguais");
            fails = fails + 1;
        end else
            $display("PASS janelas dos dois PIDs diferentes");

        pulse_key(1);
        wait_row(20, 0, 0, 1);
        pulse_key(1);
        wait_row(50, 0, 0, 0);
        pulse_key(2);
        wait_row(50, 1, 0, 3);
        /* A seta ja e a da busca e o numero ainda e o da area.
         * O Enter chega antes do SW que redesenha. */
        fork
            pulse_key(2);
            begin
                for (n = 0; n < 100000 && !(uut.disp_sel === 5'd2 &&
                     uut.disp_id === 10'd0 && uut.disp_mode === 8'd50); n = n + 1) begin
                    @(posedge uut.clk_cpu);
                    #1;
                end
                enter_now();
            end
        join
        wait_mode(8'd3);
        if (uut.disp_mode !== 8'd3 || uut.disp_id !== 10'd1) begin
            $display("FAIL Enter antes do redesenho: modo %0d id %0d",
                     uut.disp_mode, uut.disp_id);
            fails = fails + 1;
        end else
            $display("PASS Enter antes do redesenho vale");
        if (uut.IMEM.mem[3072] !== uut.HD.storage[4 * 256]) begin
            $display("FAIL folha da busca");
            fails = fails + 1;
        end else
            $display("PASS segunda folha");
        wait_io(0);
        SW = 18'd1;
        pulse_key(1);
        repeat (30) @(posedge uut.clk_cpu);
        if (uut.disp_mode !== 8'd3) begin
            $display("FAIL IN da busca voltou ao modo %0d", uut.disp_mode);
            fails = fails + 1;
        end else
            $display("PASS IN da busca segue no programa");

        if (fails == 0)
            $display("PASS tb_menu");
        else
            $display("FAIL tb_menu (%0d)", fails);
        $finish;
    end
endmodule

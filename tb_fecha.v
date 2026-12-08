`timescale 1ns / 1ps

// O que a suíte anterior não fechava, com a imagem so.txt:
//   PID acima de 9 vira traço na linha 2 do modo 3;
//   o modo 29 desenha PASTA, tem 10 itens e a primeira linha é VOLTA;
//   os modos 14 e 15 repetem nome e PID, com I ou O na coluna 15, e têm 1 item;
//   cada PID guarda o próprio OUT; modos 3, 14 e 15 mostram esse valor;
//   sem marca o visor apaga; o modo 1 zera as marcas e conserva out_reg;
//   RUN, MLT e mover não mostram VOLTA na lista de pastas;
//   confirmar VOLTA na opção 3 volta ao modo 1 e não grava o disco.
module tb_fecha;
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

    integer fails, mark, n, wn, k, di, guard;
    integer stores, stores_at, sig_now, sig_at;
    integer saw3, bad3;
    reg [7:0] saved2 [0:15];

    /* Cmd 3 é RAM -> HD. Carregar o catálogo não entra na conta. */
    initial stores = 0;
    always @(posedge uut.clk_cpu) begin
        if (uut.hd_cmd_write && uut.rf_b === 32'd3)
            stores = stores + 1;
    end

    function [6:0] segdig;
        input integer d;
        begin
            case (d)
                0: segdig = 7'b1000000;
                1: segdig = 7'b1111001;
                2: segdig = 7'b0100100;
                3: segdig = 7'b0110000;
                4: segdig = 7'b0011001;
                5: segdig = 7'b0010010;
                6: segdig = 7'b0000010;
                7: segdig = 7'b1111000;
                8: segdig = 7'b0000000;
                9: segdig = 7'b0010000;
                default: segdig = 7'b1111111;
            endcase
        end
    endfunction

    task show_screen;
        integer c;
        begin
            $write("  tela \"");
            for (c = 0; c < 16; c = c + 1) $write("%c", uut.u_lcd.line1[c]);
            $write("\" / \"");
            for (c = 0; c < 16; c = c + 1) $write("%c", uut.u_lcd.line2[c]);
            $display("\"");
        end
    endtask

    task pulse_key;
        input integer idx;
        begin
            KEY[idx] = 1'b0;
            repeat (BTN_STABLE + 20) @(posedge CLOCK_50);
            KEY[idx] = 1'b1;
            repeat (BTN_STABLE + 20) @(posedge CLOCK_50);
        end
    endtask

    task reboot;
        begin
            KEY[0] = 1'b0;
            repeat (BTN_STABLE + 40) @(posedge CLOCK_50);
            KEY[0] = 1'b1;
            repeat (BTN_STABLE + 40) @(posedge CLOCK_50);
        end
    endtask

    task wait_mode;
        input integer wanted;
        begin
            for (wn = 0; wn < 800000 && uut.disp_mode !== wanted; wn = wn + 1)
                @(posedge uut.clk_cpu);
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
            for (wn = 0; wn < 800000 && !(uut.disp_mode === mode[7:0] &&
                 uut.disp_sel === sel[4:0] && uut.disp_id === idv[9:0] &&
                 uut.disp_pid === kind[3:0]); wn = wn + 1)
                @(posedge uut.clk_cpu);
            if (uut.disp_mode !== mode[7:0] || uut.disp_sel !== sel[4:0] ||
                uut.disp_id !== idv[9:0] || uut.disp_pid !== kind[3:0]) begin
                $display("FAIL linha modo %0d sel %0d num %0d tipo %0d, ficou %0d %0d %0d %0d",
                         mode, sel, idv, kind,
                         uut.disp_mode, uut.disp_sel, uut.disp_id, uut.disp_pid);
                fails = fails + 1;
            end
        end
    endtask

    task wait_line;
        input integer row;
        input [127:0] text;
        integer g, c, good;
        reg [7:0] expc, gotc;
        begin
            g = 0;
            good = 0;
            while (g < 8000 && !good) begin
                @(posedge CLOCK_50);
                good = 1;
                for (c = 0; c < 16; c = c + 1) begin
                    expc = text[8*(15-c) +: 8];
                    if (row == 1)
                        gotc = uut.u_lcd.line1[c];
                    else
                        gotc = uut.u_lcd.line2[c];
                    if (gotc !== expc)
                        good = 0;
                end
                g = g + 1;
            end
            if (!good) begin
                $display("FAIL texto da linha %0d", row);
                $write("  esperava \"");
                for (c = 0; c < 16; c = c + 1)
                    $write("%c", text[8*(15-c) +: 8]);
                $display("\"");
                show_screen();
                fails = fails + 1;
            end
        end
    endtask

    task choose_menu;
        input integer which;
        integer ck;
        begin
            for (ck = 0; ck < which; ck = ck + 1)
                pulse_key(2);
            @(posedge uut.clk_cpu);
            #1;
            if (uut.disp_mode !== 8'd1 || uut.disp_sel !== which) begin
                $display("FAIL menu opcao %0d, sel %0d modo %0d",
                         which, uut.disp_sel, uut.disp_mode);
                fails = fails + 1;
            end
            pulse_key(1);
        end
    endtask

    task sw_disp;
        input [7:0] mode;
        input [9:0] id;
        input [3:0] pidf;
        begin
            @(negedge uut.clk_cpu);
            force uut.memWrite     = 1'b1;
            force uut.is_disp_ctx  = 1'b1;
            force uut.alu_y        = 32'd4091;
            force uut.hd_freeze    = 1'b0;
            force uut.load_pending = 1'b0;
            force uut.rf_b = {10'b0, pidf, id, mode};
            @(posedge uut.clk_cpu);
            @(negedge uut.clk_cpu);
            release uut.memWrite;
            release uut.is_disp_ctx;
            release uut.alu_y;
            release uut.hd_freeze;
            release uut.load_pending;
            release uut.rf_b;
        end
    endtask

    task do_out;
        input [31:0] val;
        begin
            @(negedge uut.clk_cpu);
            force uut.is_out       = 1'b1;
            force uut.user_mode    = 1'b0;
            force uut.rf_a         = val;
            force uut.hd_freeze    = 1'b0;
            force uut.load_pending = 1'b0;
            @(posedge uut.clk_cpu);
            @(negedge uut.clk_cpu);
            release uut.is_out;
            release uut.user_mode;
            release uut.rf_a;
            release uut.hd_freeze;
            release uut.load_pending;
        end
    endtask

    task expect_num;
        input integer v;
        integer u, t, h;
        begin
            u = v % 10;
            t = (v / 10) % 10;
            h = (v / 100) % 10;
            if (uut.hex_blank !== 1'b0 || uut.out_reg !== v ||
                uut.HEX0 !== segdig(u) || uut.HEX1 !== segdig(t) ||
                uut.HEX2 !== segdig(h) || uut.HEX3 !== segdig(0) ||
                uut.HEX4 !== segdig(0) || uut.HEX5 !== segdig(0) ||
                uut.HEX6 !== segdig(0)) begin
                $display("FAIL visor %0d: out %0d blank %b HEX %b %b %b",
                         v, uut.out_reg, uut.hex_blank, uut.HEX0, uut.HEX1, uut.HEX2);
                fails = fails + 1;
            end
        end
    endtask

    task expect_blank;
        input integer kept;
        begin
            if (uut.hex_blank !== 1'b1 || uut.out_reg !== kept ||
                uut.HEX0 !== 7'b1111111 || uut.HEX1 !== 7'b1111111 ||
                uut.HEX2 !== 7'b1111111 || uut.HEX3 !== 7'b1111111 ||
                uut.HEX4 !== 7'b1111111 || uut.HEX5 !== 7'b1111111 ||
                uut.HEX6 !== 7'b1111111) begin
                $display("FAIL visor apagado: out %0d (guardado %0d) blank %b HEX0 %b",
                         uut.out_reg, kept, uut.hex_blank, uut.HEX0);
                fails = fails + 1;
            end
        end
    endtask

    /* Segura a CPU fora do display para a seta ser só do teste. */
    task quiet_cpu;
        begin
            force uut.memWrite   = 1'b0;
            force uut.enter_pulse = 1'b0;
            force uut.stall_io   = 1'b0;
            force uut.is_in      = 1'b0;
            force uut.is_out     = 1'b0;
        end
    endtask

    task release_quiet;
        begin
            release uut.memWrite;
            release uut.enter_pulse;
            release uut.stall_io;
            release uut.is_in;
            release uut.is_out;
            release uut.disp_mode;
            release uut.disp_id;
            release uut.disp_pid;
        end
    endtask

    task hold_sel0;
        begin
            force uut.disp_sel = 5'd0;
            repeat (4) @(posedge uut.clk_cpu);
            release uut.disp_sel;
        end
    endtask

    task save_line2;
        integer c;
        begin
            for (c = 0; c < 16; c = c + 1)
                saved2[c] = uut.u_lcd.line2[c];
        end
    endtask

    task same_line2;
        integer c;
        integer bad;
        begin
            bad = 0;
            for (c = 0; c < 16; c = c + 1)
                if (uut.u_lcd.line2[c] !== saved2[c])
                    bad = 1;
            if (bad) begin
                $display("FAIL a linha 2 nao repetiu o modo 3");
                show_screen();
                fails = fails + 1;
            end
        end
    endtask

    task step_sel;
        input integer key;
        input integer exp;
        begin
            pulse_key(key);
            @(posedge uut.clk_cpu);
            #1;
            if (uut.disp_sel !== exp[4:0]) begin
                $display("FAIL seta: sel %0d, esperava %0d (modo %0d itens %0d)",
                         uut.disp_sel, exp, uut.disp_mode, uut.disp_nitems);
                fails = fails + 1;
            end
        end
    endtask

    task show_run;
        input integer idv;
        input integer pidv;
        begin
            force uut.disp_mode = 8'd3;
            force uut.disp_id   = idv[9:0];
            force uut.disp_pid  = pidv[3:0];
        end
    endtask

    task disk_sig;
        output integer sig;
        begin
            sig = 0;
            for (di = 0; di < 16384; di = di + 1)
                sig = sig ^ uut.HD.storage[di];
        end
    endtask

    task wait_stall;
        input integer is_out;
        begin
            for (wn = 0; wn < 800000; wn = wn + 1) begin
                if (is_out) begin
                    if (uut.stall_out)
                        wn = 800000;
                end else if (uut.stall_in)
                    wn = 800000;
                @(posedge uut.clk_cpu);
            end
            #1;
            if (is_out && !uut.stall_out) begin
                $display("FAIL esperava OUT, modo %0d", uut.disp_mode);
                fails = fails + 1;
            end
            if (!is_out && !uut.stall_in) begin
                $display("FAIL esperava IN, modo %0d", uut.disp_mode);
                fails = fails + 1;
            end
        end
    endtask

    /* A lista de pastas de RUN, MLT e mover abre em RAIZ, sem VOLTA. */
    task pasta_sem_volta;
        input integer mode;
        input integer items;
        begin
            wait_row(mode, 0, 0, 1);
            wait_line(1, "PASTA           ");
            wait_line(2, ">RAIZ           ");
            if (uut.disp_nitems !== items[4:0] || uut.disp_pid === 4'd0) begin
                $display("FAIL pasta: itens %0d tipo %0d", uut.disp_nitems, uut.disp_pid);
                show_screen();
                fails = fails + 1;
            end
            pulse_key(2);
            @(posedge uut.clk_cpu);
            #1;
            if (items == 1) begin
                if (uut.disp_mode !== mode[7:0] || uut.disp_sel !== 5'd0 ||
                    uut.disp_pid !== 4'd1) begin
                    $display("FAIL a seta saiu de RAIZ: modo %0d sel %0d tipo %0d",
                             uut.disp_mode, uut.disp_sel, uut.disp_pid);
                    fails = fails + 1;
                end
                wait_line(2, ">RAIZ           ");
            end
        end
    endtask

    task boot_to_menu;
        begin
            wait_mode(2);
            pulse_key(1);
            wait_mode(1);
        end
    endtask

    initial begin
        fails = 0;
        SW = 18'd0;
        KEY = 4'b1111;
        KEY[0] = 1'b0;
        repeat (40) @(posedge CLOCK_50);
        KEY[0] = 1'b1;
        for (n = 0; n < 1000 && uut.rst !== 1'b0; n = n + 1)
            @(posedge CLOCK_50);
        mark = fails;

        /* OUT grava o slot do PID que já está na tela. PID 4 nunca imprimiu. */
        sw_disp(8'd15, 10'd0, 4'd0);
        do_out(32'd12);
        expect_num(12);
        sw_disp(8'd14, 10'd0, 4'd0);
        expect_num(12);
        sw_disp(8'd15, 10'd9, 4'd4);
        expect_blank(12);
        sw_disp(8'd3, 10'd0, 4'd0);
        expect_num(12);
        sw_disp(8'd1, 10'd0, 4'd0);
        expect_blank(12);
        sw_disp(8'd3, 10'd0, 4'd0);
        expect_blank(12);
        sw_disp(8'd14, 10'd0, 4'd0);
        expect_blank(12);
        sw_disp(8'd15, 10'd0, 4'd0);
        expect_blank(12);
        do_out(32'd6);
        expect_num(6);
        if (fails == mark)
            $display("PASS hardware: visor por PID, modo 1 esquece, OUT acende");
        mark = fails;

        quiet_cpu();

        /* Modo 29: PASTA, dez itens, primeira linha VOLTA. O 40 é PROG. */
        force uut.disp_mode = 8'd29;
        force uut.disp_id   = 10'd0;
        force uut.disp_pid  = 4'd0;
        hold_sel0();
        if (uut.disp_nitems !== 5'd10) begin
            $display("FAIL modo 29 tem %0d itens", uut.disp_nitems);
            fails = fails + 1;
        end
        wait_line(1, "PASTA           ");
        wait_line(2, ">VOLTA          ");
        if (uut.u_lcd.line1[1] === "R" || uut.u_lcd.line1[3] === "G") begin
            $display("FAIL modo 29 desenhou PROG");
            show_screen();
            fails = fails + 1;
        end
        step_sel(3, 9);
        step_sel(2, 0);
        for (k = 1; k <= 10; k = k + 1)
            step_sel(2, k == 10 ? 0 : k);
        wait_line(1, "PASTA           ");
        wait_line(2, ">VOLTA          ");
        force uut.disp_mode = 8'd40;
        hold_sel0();
        if (uut.disp_nitems !== 5'd1) begin
            $display("FAIL modo 40 tem %0d itens", uut.disp_nitems);
            fails = fails + 1;
        end
        wait_line(1, "PROG            ");
        wait_line(2, ">VOLTA          ");
        if (fails == mark)
            $display("PASS modo 29: PASTA, dez itens, primeira linha VOLTA");
        mark = fails;

        /* Traço só a partir de 10. 14 e 15 repetem a linha e têm um item. */
        show_run(0, 9);
        wait_line(2, "AREA PID 9      ");
        show_run(0, 10);
        wait_line(2, "AREA PID -      ");
        show_run(9, 7);
        wait_line(1, "RUN             ");
        wait_line(2, "SORT PID 7      ");
        save_line2();
        force uut.disp_mode = 8'd14;
        hold_sel0();
        if (uut.disp_nitems !== 5'd1) begin
            $display("FAIL modo 14 tem %0d itens", uut.disp_nitems);
            fails = fails + 1;
        end
        wait_line(1, "RUN            I");
        same_line2();
        step_sel(2, 0);
        step_sel(3, 0);
        force uut.disp_mode = 8'd15;
        if (uut.disp_nitems !== 5'd1) begin
            $display("FAIL modo 15 tem %0d itens", uut.disp_nitems);
            fails = fails + 1;
        end
        wait_line(1, "RUN            O");
        same_line2();
        step_sel(2, 0);
        step_sel(3, 0);

        show_run(1, 10);
        wait_line(2, "BUSCA PID -     ");
        save_line2();
        force uut.disp_mode = 8'd14;
        wait_line(1, "RUN            I");
        same_line2();
        force uut.disp_mode = 8'd15;
        wait_line(1, "RUN            O");
        same_line2();

        show_run(2, 15);
        wait_line(2, "FAT PID -       ");
        save_line2();
        force uut.disp_mode = 8'd14;
        wait_line(1, "RUN            I");
        same_line2();
        if (uut.disp_nitems !== 5'd1) begin
            $display("FAIL modo 14 do traco tem %0d itens", uut.disp_nitems);
            fails = fails + 1;
        end
        if (fails == mark)
            $display("PASS traco no PID e modos 14/15 com um item");

        release_quiet();
        reboot();
        boot_to_menu();

        /* Opção 3: confirmar VOLTA volta ao menu e não grava. */
        disk_sig(sig_at);
        stores_at = stores;
        choose_menu(2);
        wait_row(22, 0, 0, 0);
        wait_line(1, "PASTA           ");
        wait_line(2, ">VOLTA          ");
        pulse_key(1);
        wait_mode(1);
        repeat (1000) @(posedge uut.clk_cpu);
        disk_sig(sig_now);
        if (uut.disp_mode !== 8'd1 || stores !== stores_at ||
            sig_now !== sig_at || uut.HD.state !== 3'd0) begin
            $display("FAIL VOLTA: modo %0d gravacoes %0d->%0d sig %0d->%0d hd %0d",
                     uut.disp_mode, stores_at, stores, sig_at, sig_now, uut.HD.state);
            fails = fails + 1;
        end else
            $display("PASS VOLTA da opcao 3 volta ao menu sem gravar");

        /* Área 4x6. O modo 3 seguinte conserva o 12 aceso. O menu apaga. */
        choose_menu(0);
        pasta_sem_volta(20, 1);
        pulse_key(1);
        wait_row(50, 0, 0, 0);
        pulse_key(2);
        wait_row(50, 1, 0, 3);
        pulse_key(1);
        wait_mode(3);

        wait_stall(0);
        wait_line(1, "RUN            I");
        wait_line(2, "AREA PID 0      ");
        if (uut.disp_mode !== 8'd14 || uut.disp_nitems !== 5'd1) begin
            $display("FAIL IN da area: modo %0d itens %0d",
                     uut.disp_mode, uut.disp_nitems);
            fails = fails + 1;
        end
        SW = 18'd4;
        pulse_key(1);
        wait_stall(0);
        SW = 18'd6;
        pulse_key(1);
        wait_stall(1);
        wait_line(1, "RUN            O");
        wait_line(2, "AREA PID 0      ");
        expect_num(12);
        if (uut.disp_mode !== 8'd15 || uut.disp_nitems !== 5'd1) begin
            $display("FAIL OUT da area: modo %0d itens %0d",
                     uut.disp_mode, uut.disp_nitems);
            fails = fails + 1;
        end
        pulse_key(1);
        saw3 = 0;
        bad3 = 0;
        for (guard = 0; guard < 800000 && uut.disp_mode !== 8'd1; guard = guard + 1) begin
            @(posedge uut.clk_cpu);
            #1;
            if (uut.disp_mode === 8'd3)
                saw3 = 1;
            if (uut.disp_mode === 8'd3 || uut.disp_mode === 8'd14 ||
                uut.disp_mode === 8'd15) begin
                if (uut.hex_blank !== 1'b0 || uut.out_reg !== 32'd12 ||
                    uut.HEX0 !== segdig(2) || uut.HEX1 !== segdig(1))
                    bad3 = 1;
            end
        end
        expect_blank(12);
        if (uut.disp_mode !== 8'd1 || saw3 != 1 || bad3 != 0) begin
            $display("FAIL volta ao menu: modo %0d viu3 %0d visor %0d",
                     uut.disp_mode, saw3, bad3);
            fails = fails + 1;
        end else
            $display("PASS o menu apagou o 12 e o modo 3 tinha conservado");

        /* O próximo OUT acende de novo. O modo 14, antes dele, continua apagado. */
        choose_menu(0);
        pasta_sem_volta(20, 1);
        pulse_key(1);
        wait_row(50, 0, 0, 0);
        pulse_key(2);
        wait_row(50, 1, 0, 3);
        pulse_key(1);
        wait_stall(0);
        wait_line(1, "RUN            I");
        wait_line(2, "AREA PID 0      ");
        expect_blank(12);
        if (uut.disp_nitems !== 5'd1 || uut.disp_sel !== 5'd0) begin
            $display("FAIL modo 14 andou: itens %0d sel %0d",
                     uut.disp_nitems, uut.disp_sel);
            fails = fails + 1;
        end
        pulse_key(2);
        @(posedge uut.clk_cpu);
        #1;
        if (uut.disp_sel !== 5'd0 || uut.disp_mode !== 8'd14) begin
            $display("FAIL seta no IN: sel %0d modo %0d", uut.disp_sel, uut.disp_mode);
            fails = fails + 1;
        end
        SW = 18'd3;
        pulse_key(1);
        wait_stall(0);
        expect_blank(12);
        SW = 18'd4;
        pulse_key(1);
        wait_stall(1);
        wait_line(1, "RUN            O");
        wait_line(2, "AREA PID 0      ");
        expect_num(6);
        pulse_key(1);
        wait_mode(1);
        expect_blank(6);
        if (fails == mark)
            $display("PASS OUT seguinte acende 6 e o menu apaga de novo");
        mark = fails;

        /* MLT: a lista de pastas também abre em RAIZ. */
        choose_menu(1);
        wait_mode(7);
        pulse_key(1);
        pasta_sem_volta(20, 1);
        if (fails == mark)
            $display("PASS RUN e MLT nao mostram VOLTA");
        reboot();
        boot_to_menu();

        /* Mover: a lista de destino não tem VOLTA e ainda não grava. */
        mark = fails;
        disk_sig(sig_at);
        stores_at = stores;
        choose_menu(2);
        wait_row(22, 0, 0, 0);
        pulse_key(2);
        wait_row(22, 1, 0, 1);
        pulse_key(1);
        wait_row(50, 0, 0, 0);
        pulse_key(2);
        wait_row(50, 1, 0, 3);
        pulse_key(1);
        wait_row(9, 0, 0, 0);
        wait_line(2, ">MOVER          ");
        pulse_key(1);
        pasta_sem_volta(20, 1);
        repeat (1000) @(posedge uut.clk_cpu);
        disk_sig(sig_now);
        if (stores !== stores_at || sig_now !== sig_at || uut.HD.state !== 3'd0) begin
            $display("FAIL mover gravou: %0d->%0d sig %0d->%0d hd %0d",
                     stores_at, stores, sig_at, sig_now, uut.HD.state);
            fails = fails + 1;
        end
        if (fails == mark)
            $display("PASS mover nao mostra VOLTA e nao grava");

        if (fails == 0)
            $display("PASS tb_fecha");
        else
            $display("FAIL tb_fecha (%0d)", fails);
        $finish;
    end
endmodule

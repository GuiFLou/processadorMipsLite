`timescale 1ns / 1ps

// O que o tb_uso nao olhou, na imagem limpa. Todo programa que chega ao fim
// tem o resultado conferido nos 7 segmentos. O LCD continua sendo so a tela
// do SO. Cada simulacao recarrega hd_image.txt.
module tb_falta;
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

    integer fails, wn, round_base, hop, s, p, k, guard;
    integer nprog, timer_must, max_guard, check_switch;
    integer took [0:9];
    integer nin [0:9];
    integer ngot [0:9];
    integer nexp [0:9];
    integer wantid [0:9];
    integer seenp [0:9];
    integer booted [0:9];
    integer codeok [0:9];
    integer winok [0:9];
    integer feedv [0:159];
    integer expv [0:159];
    integer gotv [0:159];
    integer seen_n, outs, entry_timer, saw_timer, saw_alone, timer_bad;
    integer prev_user, arm0, arm1, epc0, epc1;
    integer saw_foreign0, saw_foreign1, resumes, inv_ok;
    integer pid_now, swv, got_sw, same_pid, watch_n;
    reg [31:0] snapw0 [0:767];
    reg [31:0] snapw1 [0:767];

    function [6:0] seg7;
        input integer dig;
        begin
            case (dig)
                0: seg7 = 7'b1000000;
                1: seg7 = 7'b1111001;
                2: seg7 = 7'b0100100;
                3: seg7 = 7'b0110000;
                4: seg7 = 7'b0011001;
                5: seg7 = 7'b0010010;
                6: seg7 = 7'b0000010;
                7: seg7 = 7'b1111000;
                8: seg7 = 7'b0000000;
                9: seg7 = 7'b0010000;
                default: seg7 = 7'b1111111;
            endcase
        end
    endfunction

    task check_digits;
        input integer val;
        integer v, place, bad;
        reg [3:0] d;
        reg [6:0] got;
        begin
            v = val;
            bad = 0;
            for (place = 0; place < 7; place = place + 1) begin
                d = v % 10;
                v = v / 10;
                case (place)
                    0: got = HEX0;
                    1: got = HEX1;
                    2: got = HEX2;
                    3: got = HEX3;
                    4: got = HEX4;
                    5: got = HEX5;
                    default: got = HEX6;
                endcase
                if (got !== seg7(d))
                    bad = 1;
            end
            if (bad) begin
                $display("FAIL o visor de 7 segmentos nao mostrou %0d", val);
                fails = fails + 1;
            end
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

    task keys;
        input integer idx;
        input integer npress;
        begin
            for (hop = 0; hop < npress; hop = hop + 1)
                pulse_key(idx);
        end
    endtask

    task wait_mode;
        input integer wanted;
        begin
            for (wn = 0; wn < 400000 && uut.disp_mode !== wanted; wn = wn + 1)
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
            for (wn = 0; wn < 400000 && !(uut.disp_mode === mode[7:0] &&
                 uut.disp_sel === sel[4:0] && uut.disp_id === idv[9:0] &&
                 uut.disp_pid === kind[3:0]); wn = wn + 1)
                @(posedge uut.clk_cpu);
            if (uut.disp_mode !== mode[7:0] || uut.disp_sel !== sel[4:0] ||
                uut.disp_id !== idv[9:0] || uut.disp_pid !== kind[3:0]) begin
                $display("FAIL linha modo %0d sel %0d num %0d tipo %0d, ficou %0d %0d %0d %0d",
                         mode, sel, idv, kind,
                         uut.disp_mode, uut.disp_sel, uut.disp_id, uut.disp_pid);
                $fflush();
                fails = fails + 1;
            end
        end
    endtask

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
                show_screen();
                fails = fails + 1;
            end
        end
    endtask

    task see;
        input integer row;
        input [127:0] text;
        begin
            repeat (30) @(posedge CLOCK_50);
            wait_line(row, text);
        end
    endtask

    task choose_menu;
        input integer which;
        integer kk;
        begin
            for (kk = 0; kk < which; kk = kk + 1)
                pulse_key(2);
            @(posedge uut.clk_cpu);
            #1;
            if (uut.disp_mode !== 8'd1 || uut.disp_sel !== which) begin
                $display("FAIL menu opcao %0d, sel %0d", which, uut.disp_sel);
                fails = fails + 1;
            end
            pulse_key(1);
        end
    endtask

    task boot_to_menu;
        begin
            wait_mode(2);
            see(1, "Bem vindo ao    ");
            see(2, "Guindows        ");
            pulse_key(1);
            wait_mode(1);
            see(1, "MENU            ");
            see(2, ">1 RUN          ");
        end
    endtask

    task reboot;
        begin
            KEY[0] = 1'b0;
            repeat (BTN_STABLE + 40) @(posedge CLOCK_50);
            KEY[0] = 1'b1;
            repeat (BTN_STABLE + 40) @(posedge CLOCK_50);
            boot_to_menu();
        end
    endtask

    task show_round;
        input [8*96-1:0] nome;
        integer i, j;
        begin
            if (fails == round_base) begin
                $write("PASS %0s", nome);
                for (i = 0; i < nprog; i = i + 1)
                    for (j = 0; j < ngot[i]; j = j + 1)
                        $write("  p%0d:%0d", i, gotv[i * 16 + j]);
                $display("");
            end else
                $display("FAIL %0s (%0d)", nome, fails - round_base);
            $fflush();
            round_base = fails;
        end
    endtask

    task mem_ok;
        input integer kind;
        input integer sector;
        output integer ok;
        integer i, addr;
        reg [31:0] got, exp;
        begin
            ok = 1;
            for (i = 0; i < 768; i = i + 1) begin
                addr = (sector + (i >> 8)) * 256 + (i & 8'hff);
                exp  = uut.HD.storage[addr];
                if (kind == 0)
                    got = uut.IMEM.mem[3072 + i];
                else
                    got = uut.DRAM.mem[1536 + i];
                if (got !== exp)
                    ok = 0;
            end
        end
    endtask

    task grab_window;
        input integer which;
        integer i;
        begin
            for (i = 0; i < 768; i = i + 1)
                if (which == 0)
                    snapw0[i] = uut.DRAM.mem[1536 + i];
                else
                    snapw1[i] = uut.DRAM.mem[1536 + i];
        end
    endtask

    function integer window_same;
        input integer which;
        integer i;
        begin
            window_same = 1;
            for (i = 0; i < 768; i = i + 1) begin
                if (which == 0) begin
                    if (uut.DRAM.mem[1536 + i] !== snapw0[i])
                        window_same = 0;
                end else if (uut.DRAM.mem[1536 + i] !== snapw1[i])
                    window_same = 0;
            end
        end
    endfunction

    task watch_switch;
        integer pid;
        begin
            if (!check_switch) begin
                prev_user = uut.user_mode;
            end else begin
                pid = uut.disp_pid;
                if (prev_user && uut.user_mode === 1'b0 && uut.cause_reg === 32'd5) begin
                    if (pid == 0) begin
                        epc0 = uut.epc;
                        grab_window(0);
                        arm0 = 1;
                        saw_foreign0 = 0;
                    end else if (pid == 1) begin
                        epc1 = uut.epc;
                        grab_window(1);
                        arm1 = 1;
                        saw_foreign1 = 0;
                    end
                end
                if (uut.user_mode === 1'b1) begin
                    if (arm0 && pid != 0 && !saw_foreign0) begin
                        saw_foreign0 = 1;
                        inv_ok = 1;
                        if (window_same(0)) begin
                            $display("FAIL o outro processo ficou com os dados do primeiro");
                            fails = fails + 1;
                        end
                    end
                    if (arm1 && pid != 1 && !saw_foreign1) begin
                        saw_foreign1 = 1;
                        inv_ok = 1;
                        if (window_same(1)) begin
                            $display("FAIL o outro processo ficou com os dados do segundo");
                            fails = fails + 1;
                        end
                    end
                    if (arm0 && pid == 0 && saw_foreign0) begin
                        if (uut.pc !== epc0) begin
                            $display("FAIL voltou em %0d, a interrupcao guardou %0d",
                                     uut.pc, epc0);
                            fails = fails + 1;
                        end
                        if (!window_same(0)) begin
                            $display("FAIL os dados do primeiro nao voltaram");
                            fails = fails + 1;
                        end
                        resumes = resumes + 1;
                        arm0 = 0;
                    end
                    if (arm1 && pid == 1 && saw_foreign1) begin
                        if (uut.pc !== epc1) begin
                            $display("FAIL voltou em %0d, a interrupcao guardou %0d",
                                     uut.pc, epc1);
                            fails = fails + 1;
                        end
                        if (!window_same(1)) begin
                            $display("FAIL os dados do segundo nao voltaram");
                            fails = fails + 1;
                        end
                        resumes = resumes + 1;
                        arm1 = 0;
                    end
                end
                prev_user = uut.user_mode;
            end
        end
    endtask

    task observe;
        integer pid, id, sector, ok;
        begin
            watch_switch();
            if (uut.cause_reg === 32'd5)
                saw_timer = 1;
            if (uut.user_mode === 1'b1 && uut.pc === 32'd3072 &&
                uut.disp_pid < 10 && !booted[uut.disp_pid]) begin
                pid = uut.disp_pid;
                id = uut.disp_id;
                booted[pid] = 1;
                sector = 1 + 3 * id;
                mem_ok(0, sector, ok);
                codeok[pid] = ok;
                mem_ok(1, 61, ok);
                winok[pid] = ok;
                if (pid == 0)
                    entry_timer = uut.timer_en;
            end
            if (uut.disp_mode === 8'd3 && uut.disp_pid < 10) begin
                pid = uut.disp_pid;
                if (!seenp[pid]) begin
                    seenp[pid] = 1;
                    seen_n = seen_n + 1;
                end
                if (uut.disp_id !== wantid[pid]) begin
                    $display("FAIL processo %0d mostrou o programa %0d",
                             pid, uut.disp_id);
                    fails = fails + 1;
                    wantid[pid] = uut.disp_id;
                end
            end
            if (timer_must == 0 && (uut.timer_en !== 1'b0 || uut.cause_reg === 32'd5))
                timer_bad = 1;
            if (nprog > 1 && seen_n == nprog &&
                uut.user_mode === 1'b1 && uut.timer_en === 1'b0)
                saw_alone = 1;
        end
    endtask

    task clear_round;
        integer i;
        begin
            outs = 0;
            seen_n = 0;
            entry_timer = 0;
            saw_timer = 0;
            saw_alone = 0;
            timer_bad = 0;
            prev_user = 0;
            arm0 = 0;
            arm1 = 0;
            saw_foreign0 = 0;
            saw_foreign1 = 0;
            resumes = 0;
            inv_ok = 0;
            for (i = 0; i < 10; i = i + 1) begin
                took[i] = 0;
                ngot[i] = 0;
                seenp[i] = 0;
                booted[i] = 0;
                codeok[i] = 0;
                winok[i] = 0;
            end
        end
    endtask

    task zero_plan;
        integer i, j;
        begin
            nprog = 0;
            timer_must = 0;
            check_switch = 0;
            max_guard = 500000;
            for (i = 0; i < 10; i = i + 1) begin
                nin[i] = 0;
                nexp[i] = 0;
                wantid[i] = 0;
                for (j = 0; j < 16; j = j + 1) begin
                    feedv[i * 16 + j] = 0;
                    expv[i * 16 + j] = 0;
                end
            end
        end
    endtask

    task give_input;
        begin
            pid_now = uut.disp_pid;
            if (uut.cause_reg !== 32'd3 || uut.user_mode !== 1'b0 ||
                uut.disp_mode !== 8'd14 || pid_now >= nprog) begin
                $display("FAIL entrada fora do programa em execucao");
                fails = fails + 1;
                swv = 0;
            end else if (took[pid_now] >= nin[pid_now]) begin
                $display("FAIL processo %0d pediu numero demais", pid_now);
                fails = fails + 1;
                swv = 0;
            end else begin
                swv = feedv[pid_now * 16 + took[pid_now]];
                took[pid_now] = took[pid_now] + 1;
            end
            if (uut.u_lcd.line1[0] !== "R" || uut.u_lcd.line1[1] !== "U" ||
                uut.u_lcd.line1[2] !== "N") begin
                $display("FAIL a entrada trocou a tela do sistema");
                show_screen();
                fails = fails + 1;
            end
            pulse_key(2);
            pulse_key(3);
            @(posedge uut.clk_cpu);
            #1;
            if (uut.disp_mode !== 8'd14 || uut.disp_sel !== 5'd0 ||
                uut.disp_pid !== pid_now || !uut.stall_in) begin
                $display("FAIL as setas na hora de digitar mudaram a tela");
                fails = fails + 1;
            end
            SW = swv;
            got_sw = 0;
            same_pid = 0;
            watch_n = 0;
            fork
                begin
                    while (watch_n < 300000 && !same_pid) begin
                        @(posedge uut.clk_cpu);
                        #1;
                        watch_n = watch_n + 1;
                        observe();
                        if (uut.DRAM.mem[1025] === swv && uut.disp_pid === pid_now)
                            got_sw = 1;
                        if (got_sw && uut.user_mode === 1'b1 &&
                            uut.disp_pid === pid_now && uut.disp_mode === 8'd3 &&
                            uut.DRAM.mem[1025] === swv)
                            same_pid = 1;
                    end
                end
                begin
                    pulse_key(1);
                end
            join
            if (!same_pid) begin
                $display("FAIL o numero %0d nao voltou ao mesmo processo", swv);
                fails = fails + 1;
                guard = max_guard;
            end
        end
    endtask

    task take_output;
        integer slot, expect;
        begin
            @(posedge uut.clk_cpu);
            #1;
            pid_now = uut.disp_pid;
            if (uut.cause_reg !== 32'd4 || uut.user_mode !== 1'b0 ||
                uut.disp_mode !== 8'd15) begin
                $display("FAIL a saida saiu da tela do sistema");
                fails = fails + 1;
            end
            if (uut.u_lcd.line1[0] !== "R" || uut.u_lcd.line1[1] !== "U" ||
                uut.u_lcd.line1[2] !== "N") begin
                $display("FAIL o resultado foi escrito no LCD");
                show_screen();
                fails = fails + 1;
            end
            if (uut.out_reg !== uut.DRAM.mem[1025]) begin
                $display("FAIL o visor nao mostrou o valor do processo %0d", pid_now);
                fails = fails + 1;
            end
            if (pid_now >= nprog || ngot[pid_now] >= nexp[pid_now]) begin
                $display("FAIL saida extra do processo %0d: %0d", pid_now, uut.out_reg);
                fails = fails + 1;
                expect = uut.out_reg;
            end else begin
                slot = pid_now * 16 + ngot[pid_now];
                expect = expv[slot];
                if (uut.out_reg !== expect) begin
                    $display("FAIL processo %0d mostrou %0d, esperava %0d",
                             pid_now, uut.out_reg, expect);
                    fails = fails + 1;
                end
                gotv[slot] = uut.out_reg;
                ngot[pid_now] = ngot[pid_now] + 1;
            end
            check_digits(uut.out_reg);
            pulse_key(2);
            pulse_key(3);
            @(posedge uut.clk_cpu);
            #1;
            if (uut.disp_mode !== 8'd15 || uut.disp_sel !== 5'd0 ||
                uut.disp_pid !== pid_now || !uut.stall_out) begin
                $display("FAIL as setas na hora da saida mudaram a tela");
                fails = fails + 1;
            end
            outs = outs + 1;
            pulse_key(1);
        end
    endtask

    task service_round;
        integer i, bad;
        begin
            clear_round();
            guard = 0;
            while (guard < max_guard &&
                   !(booted[0] && uut.disp_mode === 8'd1)) begin
                @(posedge uut.clk_cpu);
                #1;
                guard = guard + 1;
                observe();
                if (uut.stall_in)
                    give_input();
                else if (uut.stall_out)
                    take_output();
            end
            if (!(booted[0] && uut.disp_mode === 8'd1)) begin
                $display("FAIL a rodada nao voltou ao menu (modo %0d)", uut.disp_mode);
                fails = fails + 1;
            end else
                see(2, ">1 RUN          ");
            bad = 0;
            for (i = 0; i < nprog; i = i + 1) begin
                if (!booted[i] || !codeok[i] || !winok[i] || !seenp[i])
                    bad = 1;
                if (took[i] != nin[i] || ngot[i] != nexp[i])
                    bad = 1;
            end
            if (bad) begin
                $display("FAIL algum processo nao rodou o proprio programa ate o fim");
                fails = fails + 1;
            end
            if (uut.user_mode !== 1'b0 || uut.timer_en !== 1'b0) begin
                $display("FAIL o menu voltou com programa ou timer ainda ligados");
                fails = fails + 1;
            end
            if (timer_must == 0) begin
                if (entry_timer != 0 || timer_bad || seen_n != 1) begin
                    $display("FAIL houve corte com um processo so");
                    fails = fails + 1;
                end
            end else begin
                if (entry_timer != 1 || !saw_timer || !saw_alone) begin
                    $display("FAIL o corte nao separou os processos");
                    fails = fails + 1;
                end
            end
            if (check_switch) begin
                if (resumes < 1) begin
                    $display("FAIL ninguem voltou para a instrucao interrompida");
                    fails = fails + 1;
                end
                if (!inv_ok) begin
                    $display("FAIL nao houve troca com o outro processo em execucao");
                    fails = fails + 1;
                end
            end
        end
    endtask

    /* steps = quantas setas desde VOLTA. 1 area, 3 fatorial, 4 fibonacci. */
    task choose_steps;
        input integer steps;
        integer i;
        begin
            wait_row(20, 0, 0, 1);
            pulse_key(1);
            wait_row(50, 0, 0, 0);
            for (i = 0; i < steps; i = i + 1) begin
                pulse_key(2);
                wait_row(50, i + 1, i, 3);
            end
            pulse_key(1);
        end
    endtask

    task set_qty;
        input integer n;
        integer i;
        begin
            choose_menu(1);
            wait_row(7, 0, 0, 0);
            see(1, "QUANTOS         ");
            see(2, ">01             ");
            for (i = 1; i < n; i = i + 1) begin
                pulse_key(2);
                wait_row(7, i, 0, 0);
            end
            if (n == 10)
                see(2, ">10             ");
            pulse_key(1);
        end
    endtask

    task one_fat;
        input integer innum;
        input integer result;
        begin
            zero_plan();
            nprog = 1;
            timer_must = 0;
            max_guard = 500000;
            nin[0] = 1;
            nexp[0] = 1;
            wantid[0] = 2;
            feedv[0] = innum;
            expv[0] = result;
        end
    endtask

    task await_flag;
        input integer kind; // 0 entrada, 1 saida
        reg hit;
        begin
            guard = 0;
            hit = 0;
            while (guard < 800000 && !hit) begin
                @(posedge uut.clk_cpu);
                #1;
                guard = guard + 1;
                if (kind == 0)
                    hit = uut.stall_in;
                else
                    hit = uut.stall_out;
            end
            if (!hit) begin
                if (kind == 0)
                    $display("FAIL o programa nao pediu numero");
                else
                    $display("FAIL o programa nao mostrou resultado");
                fails = fails + 1;
            end
        end
    endtask

    task answer_and_resume;
        input integer val;
        integer pid, watch, ok;
        begin
            pid = uut.disp_pid;
            SW = val;
            ok = 0;
            watch = 0;
            fork
                begin
                    while (watch < 300000 && !ok) begin
                        @(posedge uut.clk_cpu);
                        #1;
                        watch = watch + 1;
                        if (uut.user_mode === 1'b1 && uut.disp_pid === pid &&
                            uut.DRAM.mem[1025] === val)
                            ok = 1;
                    end
                end
                begin
                    pulse_key(1);
                end
            join
            if (!ok) begin
                $display("FAIL o numero %0d nao voltou ao processo", val);
                fails = fails + 1;
            end
        end
    endtask

    initial begin
        fails = 0;
        round_base = 0;
        nprog = 0;
        SW = 18'd0;
        KEY = 4'b1111;
        KEY[0] = 1'b0;
        repeat (40) @(posedge CLOCK_50);
        KEY[0] = 1'b1;

        $display("-- textos do menu");
        $fflush();
        boot_to_menu();
        see(1, "MENU            ");
        see(2, ">1 RUN          ");
        pulse_key(2);
        see(1, "MENU            ");
        see(2, ">2 MLT          ");
        pulse_key(2);
        see(1, "MENU            ");
        see(2, ">3 ARQ          ");
        pulse_key(2);
        see(2, ">1 RUN          ");
        pulse_key(3);
        see(2, ">3 ARQ          ");
        pulse_key(3);
        see(2, ">2 MLT          ");
        pulse_key(3);
        see(1, "MENU            ");
        see(2, ">1 RUN          ");
        show_round("menu: as tres linhas dizem RUN, MLT e ARQ");

        /* Lista longa: a seta da a volta e cada nome continua legivel. */
        $display("-- lista");
        round_base = fails;
        choose_menu(0);
        wait_row(20, 0, 0, 1);
        see(1, "PASTA           ");
        see(2, ">RAIZ           ");
        pulse_key(1);
        wait_row(50, 0, 0, 0);
        see(1, "PROG            ");
        see(2, ">VOLTA          ");
        pulse_key(3);
        wait_row(50, 10, 9, 3);
        see(2, ">SORT           ");
        pulse_key(2);
        wait_row(50, 0, 0, 0);
        see(2, ">VOLTA          ");
        pulse_key(2);
        wait_row(50, 1, 0, 3);
        see(2, ">AREA           ");
        pulse_key(2);
        wait_row(50, 2, 1, 3);
        see(2, ">BUSCA          ");
        pulse_key(2);
        wait_row(50, 3, 2, 3);
        see(2, ">FAT            ");
        pulse_key(2);
        wait_row(50, 4, 3, 3);
        see(2, ">FIB            ");
        pulse_key(2);
        wait_row(50, 5, 4, 3);
        see(2, ">GCD            ");
        pulse_key(2);
        wait_row(50, 6, 5, 3);
        see(2, ">MEDIA          ");
        pulse_key(2);
        wait_row(50, 7, 6, 3);
        see(2, ">PRIMO          ");
        pulse_key(2);
        wait_row(50, 8, 7, 3);
        see(2, ">POT            ");
        pulse_key(2);
        wait_row(50, 9, 8, 3);
        see(2, ">DIG            ");
        pulse_key(2);
        wait_row(50, 10, 9, 3);
        see(2, ">SORT           ");
        pulse_key(2);
        wait_row(50, 0, 0, 0);
        pulse_key(2);
        wait_row(50, 1, 0, 3);
        see(2, ">AREA           ");
        pulse_key(1);
        zero_plan();
        nprog = 1;
        nin[0] = 2;
        nexp[0] = 1;
        wantid[0] = 0;
        feedv[0] = 4;
        feedv[1] = 6;
        expv[0] = 12;
        max_guard = 500000;
        service_round();
        show_round("lista da a volta; area 4x6 mostra 12 e as setas nao saem da tela");

        /* Reset no meio da conta, da entrada e da saida. */
        $display("-- reset na conta");
        round_base = fails;
        choose_menu(0);
        choose_steps(3);
        await_flag(0);
        answer_and_resume(5);
        guard = 0;
        while (guard < 200000 &&
               !(uut.user_mode === 1'b1 && !uut.stall_in && !uut.stall_out)) begin
            @(posedge uut.clk_cpu);
            guard = guard + 1;
        end
        if (!(uut.user_mode === 1'b1 && !uut.stall_in && !uut.stall_out)) begin
            $display("FAIL o fatorial nao chegou a calcular");
            fails = fails + 1;
        end
        reboot();
        if (uut.user_mode !== 1'b0 || uut.timer_en !== 1'b0) begin
            $display("FAIL o reset deixou programa rodando");
            fails = fails + 1;
        end
        nprog = 0;
        show_round("reset no meio da conta volta para as boas-vindas");

        $display("-- reset na entrada");
        round_base = fails;
        choose_menu(0);
        choose_steps(1);
        await_flag(0);
        if (uut.disp_mode !== 8'd14) begin
            $display("FAIL a entrada nao estava na tela de execucao");
            fails = fails + 1;
        end
        reboot();
        nprog = 0;
        show_round("reset no meio da entrada volta para as boas-vindas");

        $display("-- reset na saida");
        round_base = fails;
        choose_menu(0);
        choose_steps(3);
        await_flag(0);
        answer_and_resume(1);
        await_flag(1);
        @(posedge uut.clk_cpu);
        #1;
        if (uut.out_reg !== 32'd1 || uut.disp_mode !== 8'd15 ||
            uut.u_lcd.line1[15] !== "O") begin
            $display("FAIL a saida mostrou %0d na tela %0d, esperava 1 na tela RUN",
                     uut.out_reg, uut.disp_mode);
            fails = fails + 1;
        end
        check_digits(1);
        if (uut.u_lcd.line1[0] !== "R") begin
            $display("FAIL o 1 do fatorial foi para o LCD");
            show_screen();
            fails = fails + 1;
        end
        reboot();
        nprog = 0;
        show_round("reset no meio da saida: o 1 estava nos 7 segmentos e o LCD dizia RUN");

        /* Fibonacci e fatorial juntos. */
        $display("-- dois programas diferentes");
        round_base = fails;
        set_qty(2);
        choose_steps(4);
        choose_steps(3);
        zero_plan();
        nprog = 2;
        timer_must = 1;
        check_switch = 1;
        max_guard = 6000000;
        nin[0] = 1;
        nexp[0] = 8;
        wantid[0] = 3;
        feedv[0] = 8;
        expv[0] = 0; expv[1] = 1; expv[2] = 1; expv[3] = 2;
        expv[4] = 3; expv[5] = 5; expv[6] = 8; expv[7] = 13;
        nin[1] = 1;
        nexp[1] = 1;
        wantid[1] = 2;
        feedv[16] = 5;
        expv[16] = 120;
        service_round();
        show_round("fibonacci e fatorial: resultados, dados separados, volta na instrucao");

        $display("-- quantidade 1");
        round_base = fails;
        set_qty(1);
        choose_steps(3);
        one_fat(4, 24);
        service_round();
        show_round("multitarefa com um so: fatorial de 4 e 24, sem corte");

        for (k = 3; k <= 10; k = k + 1) begin
            $display("-- quantidade %0d", k);
            round_base = fails;
            set_qty(k);
            for (s = 0; s < k; s = s + 1)
                choose_steps(3);
            zero_plan();
            nprog = k;
            timer_must = 1;
            max_guard = 1500000 * k;
            for (p = 0; p < k; p = p + 1) begin
                nin[p] = 1;
                nexp[p] = 1;
                wantid[p] = 2;
                feedv[p * 16] = 5;
                expv[p * 16] = 120;
            end
            service_round();
            show_round("quantidade: cada fatorial de 5 mostra 120");
        end

        /* Pastas: nao, erro, renomear, devolver e executar. */
        $display("-- pasta vazia, nao");
        round_base = fails;
        choose_menu(2);
        wait_row(22, 0, 0, 0);
        pulse_key(2);
        wait_row(22, 1, 0, 1);
        pulse_key(2);
        wait_row(22, 2, 0, 4);
        see(2, ">CRIAR          ");
        pulse_key(1);
        wait_row(13, 0, 0, 0);
        see(2, ">LAB            ");
        pulse_key(1);
        wait_row(23, 0, 0, 0);
        pulse_key(2);
        pulse_key(2);
        wait_row(23, 2, 0, 2);
        see(2, ">LAB            ");
        pulse_key(1);
        wait_row(10, 0, 0, 0);
        see(2, ">ENTRA          ");
        keys(2, 2);
        wait_row(10, 2, 0, 0);
        see(2, ">APAGA          ");
        pulse_key(1);
        wait_row(11, 0, 0, 0);
        see(1, "CONFIRMA        ");
        see(2, ">SIM            ");
        pulse_key(2);
        wait_row(11, 1, 0, 0);
        see(2, ">NAO            ");
        pulse_key(1);
        wait_row(23, 0, 0, 0);
        pulse_key(2);
        pulse_key(2);
        wait_row(23, 2, 0, 2);
        see(2, ">LAB            ");
        pulse_key(1);
        wait_row(10, 0, 0, 0);
        pulse_key(1);
        wait_row(40, 0, 0, 0);
        see(2, ">VOLTA          ");
        pulse_key(1);
        wait_row(23, 0, 0, 0);
        nprog = 0;
        show_round("nao ao apagar pasta vazia: LAB continua e abre so com VOLTA");

        $display("-- mover e pasta cheia");
        round_base = fails;
        pulse_key(2);
        wait_row(23, 1, 0, 1);
        pulse_key(1);
        wait_row(50, 0, 0, 0);
        keys_wait_fat();
        pulse_key(1);
        wait_row(9, 0, 0, 0);
        see(2, ">MOVER          ");
        pulse_key(1);
        wait_row(21, 0, 0, 1);
        pulse_key(2);
        wait_row(21, 1, 0, 2);
        see(2, ">LAB            ");
        pulse_key(1);
        wait_row(23, 0, 0, 0);
        pulse_key(2);
        pulse_key(2);
        wait_row(23, 2, 0, 2);
        pulse_key(1);
        wait_row(10, 0, 0, 0);
        keys(2, 2);
        wait_row(10, 2, 0, 0);
        pulse_key(1);
        wait_mode(5);
        see(1, "ERR             ");
        see(2, "                ");
        if (uut.disp_mode === 8'd11) begin
            $display("FAIL a pasta cheia pediu confirmacao");
            fails = fails + 1;
        end
        pulse_key(1);
        wait_row(23, 0, 0, 0);
        pulse_key(2);
        pulse_key(2);
        wait_row(23, 2, 0, 2);
        see(2, ">LAB            ");
        nprog = 0;
        show_round("pasta cheia: as duas linhas sao ERR e em branco, LAB fica");

        $display("-- renomear pasta");
        round_base = fails;
        pulse_key(1);
        wait_row(10, 0, 0, 0);
        pulse_key(2);
        wait_row(10, 1, 0, 0);
        see(2, ">RENOME         ");
        pulse_key(1);
        wait_row(13, 0, 0, 0);
        see(2, ">LAB            ");
        keys(2, 3);
        wait_row(13, 3, 0, 0);
        see(2, ">NOTA           ");
        pulse_key(1);
        wait_row(23, 0, 0, 0);
        pulse_key(2);
        pulse_key(2);
        wait_row(23, 2, 3, 2);
        see(2, ">NOTA           ");
        nprog = 0;
        show_round("renomear: a pasta passa a se chamar NOTA");

        $display("-- devolver e executar");
        round_base = fails;
        pulse_key(1);
        wait_row(10, 0, 0, 0);
        pulse_key(1);
        wait_row(41, 0, 0, 0);
        pulse_key(2);
        wait_row(41, 1, 2, 3);
        see(2, ">FAT            ");
        pulse_key(1);
        wait_row(9, 0, 0, 0);
        pulse_key(1);
        wait_row(21, 0, 0, 1);
        see(2, ">RAIZ           ");
        pulse_key(1);
        wait_row(23, 0, 0, 0);
        reboot();
        choose_menu(0);
        wait_row(21, 0, 0, 1);
        see(2, ">RAIZ           ");
        pulse_key(1);
        wait_row(50, 0, 0, 0);
        pulse_key(2);
        wait_row(50, 1, 0, 3);
        pulse_key(2);
        wait_row(50, 2, 1, 3);
        pulse_key(2);
        wait_row(50, 3, 2, 3);
        see(2, ">FAT            ");
        pulse_key(1);
        one_fat(5, 120);
        service_round();
        show_round("fatorial de volta na raiz: a tela mostra FAT e o visor 120");

        $display("-- nomes depois de apagar");
        round_base = fails;
        choose_menu(2);
        wait_row(23, 0, 0, 0);
        pulse_key(2);
        wait_row(23, 1, 0, 1);
        pulse_key(1);
        wait_row(50, 0, 0, 0);
        pulse_key(2);
        wait_row(50, 1, 0, 3);
        see(2, ">AREA           ");
        pulse_key(1);
        wait_row(9, 0, 0, 0);
        keys(2, 2);
        wait_row(9, 2, 0, 0);
        see(2, ">APAGA          ");
        pulse_key(1);
        wait_row(11, 0, 0, 0);
        see(1, "CONFIRMA        ");
        see(2, ">SIM            ");
        pulse_key(1);
        wait_row(23, 0, 0, 0);
        reboot();
        choose_menu(0);
        wait_row(21, 0, 0, 1);
        pulse_key(1);
        wait_row(49, 0, 0, 0);
        see(2, ">VOLTA          ");
        pulse_key(2);
        wait_row(49, 1, 1, 3);
        see(2, ">BUSCA          ");
        pulse_key(2);
        wait_row(49, 2, 2, 3);
        see(2, ">FAT            ");
        pulse_key(2);
        wait_row(49, 3, 3, 3);
        see(2, ">FIB            ");
        pulse_key(2);
        wait_row(49, 4, 4, 3);
        see(2, ">GCD            ");
        pulse_key(2);
        wait_row(49, 5, 5, 3);
        see(2, ">MEDIA          ");
        pulse_key(2);
        wait_row(49, 6, 6, 3);
        see(2, ">PRIMO          ");
        pulse_key(2);
        wait_row(49, 7, 7, 3);
        see(2, ">POT            ");
        pulse_key(2);
        wait_row(49, 8, 8, 3);
        see(2, ">DIG            ");
        pulse_key(2);
        wait_row(49, 9, 9, 3);
        see(2, ">SORT           ");
        nprog = 0;
        show_round("depois de mover e apagar: busca, gcd, media, primo, pot e dig seguem legiveis");

        if (fails == 0)
            $display("PASS tb_falta");
        else
            $display("FAIL tb_falta (%0d)", fails);
        $finish;
    end

    /* Tres passos a partir de VOLTA, esperando cada nome. */
    task keys_wait_fat;
        begin
            pulse_key(2);
            wait_row(50, 1, 0, 3);
            pulse_key(2);
            wait_row(50, 2, 1, 3);
            pulse_key(2);
            wait_row(50, 3, 2, 3);
            see(2, ">FAT            ");
        end
    endtask
endmodule

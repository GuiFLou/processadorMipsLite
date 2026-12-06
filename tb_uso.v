`timescale 1ns / 1ps

// Sessao de quem usa o aparelho, com a imagem limpa (so.txt + hd_image.txt).
// Confere a tela, as pastas, o resultado no visor de 7 segmentos, um processo
// sem corte e dois com corte: a area de um nao fica com o outro, e a volta
// cai na instrucao interrompida. Cada simulacao recarrega o hd_image.txt.
// O que esta sessao nao cobre fica em tb_falta.
module tb_uso;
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

    integer fails, wn, round_base, hop, k, n;
    integer procs, timer_must, want_windows, max_guard;
    integer n_in0, n_in1, took0, took1, outs;
    integer in0 [0:3];
    integer in1 [0:3];
    integer out_pid [0:3];
    integer out_val [0:3];
    integer snap0, snap1, code0, code1, win0, win1;
    integer saw0, saw1, saw_timer, saw_alone, timer_bad;
    integer entry_timer, mashed, arrows_done, line_done;
    integer want_id0, want_id1, place0;
    integer exp0, exp1, check_switch;
    integer prev_user, arm0, arm1, epc0, epc1;
    integer saw_foreign0, saw_foreign1, resumes, inv_ok;
    integer pid_now, swv, got_sw, same_pid, watch_n, guard;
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

    /* No corte, guarda a area e o endereco. O outro nao pode herdar essa
       area. Na volta, os dois tem de ser os que foram guardados. */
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
                            $display("FAIL o segundo processo ficou com os dados do primeiro");
                            fails = fails + 1;
                        end
                    end
                    if (arm1 && pid != 1 && !saw_foreign1) begin
                        saw_foreign1 = 1;
                        inv_ok = 1;
                        if (window_same(1)) begin
                            $display("FAIL o primeiro processo ficou com os dados do segundo");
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

    task still_idle;
        begin
            if (uut.user_mode !== 1'b0 || uut.timer_en !== 1'b0 ||
                uut.disp_mode === 8'd3) begin
                $display("FAIL a navegacao disparou um programa (modo %0d)",
                         uut.disp_mode);
                fails = fails + 1;
            end
        end
    endtask

    task show_round;
        input [8*96-1:0] nome;
        integer i;
        begin
            if (fails == round_base) begin
                $write("PASS %0s", nome);
                for (i = 0; i < outs && i < 4; i = i + 1)
                    $write("  pid%0d:%0d", out_pid[i], out_val[i]);
                $display("");
            end else
                $display("FAIL %0s (%0d)", nome, fails - round_base);
            round_base = fails;
        end
    endtask

    /* Trio do programa na folha, ou janela zerada dos setores 61-63. */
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

    task windows_differ;
        output integer diff;
        integer i, a, b;
        begin
            diff = 0;
            for (i = 0; i < 768; i = i + 1) begin
                a = (31 + (i >> 8)) * 256 + (i & 8'hff);
                b = (34 + (i >> 8)) * 256 + (i & 8'hff);
                if (uut.HD.storage[a] !== uut.HD.storage[b])
                    diff = 1;
            end
        end
    endtask

    task expect_run_text;
        input integer idv;
        input integer pidv;
        integer nlen;
        integer k;
        reg ok;
        reg [7:0] expc [0:4];
        begin
            ok = 1;
            nlen = 4;
            if (uut.u_lcd.line1[0] !== "R" || uut.u_lcd.line1[1] !== "U" ||
                uut.u_lcd.line1[2] !== "N" || uut.u_lcd.line1[15] !== "I")
                ok = 0;
            case (idv)
                0: begin
                    nlen = 4;
                    expc[0] = "A"; expc[1] = "R"; expc[2] = "E"; expc[3] = "A";
                end
                1: begin
                    nlen = 5;
                    expc[0] = "B"; expc[1] = "U"; expc[2] = "S";
                    expc[3] = "C"; expc[4] = "A";
                end
                2: begin
                    nlen = 3;
                    expc[0] = "F"; expc[1] = "A"; expc[2] = "T";
                end
                9: begin
                    nlen = 4;
                    expc[0] = "S"; expc[1] = "O"; expc[2] = "R"; expc[3] = "T";
                end
                default: ok = 0;
            endcase
            for (k = 0; k < nlen; k = k + 1)
                if (uut.u_lcd.line2[k] !== expc[k])
                    ok = 0;
            if (uut.u_lcd.line2[nlen] !== " " ||
                uut.u_lcd.line2[nlen + 1] !== "P" ||
                uut.u_lcd.line2[nlen + 2] !== "I" ||
                uut.u_lcd.line2[nlen + 3] !== "D" ||
                uut.u_lcd.line2[nlen + 4] !== " " ||
                uut.u_lcd.line2[nlen + 5] !== (8'h30 + pidv))
                ok = 0;
            if (!ok) begin
                $display("FAIL a tela RUN nao mostrou a palavra %0d e o PID %0d",
                         idv, pidv);
                show_screen();
                fails = fails + 1;
            end
        end
    endtask

    task snapshot;
        integer pid, id, sector, ok;
        begin
            if (uut.user_mode === 1'b1 && uut.pc === 32'd3072) begin
                pid = uut.disp_pid;
                id  = uut.disp_id;
                if (pid == 0 && place0 >= 0)
                    id = place0;
                sector = 1 + 3 * id;
                mem_ok(0, sector, ok);
                if (pid == 0 && !snap0) begin
                    snap0 = 1;
                    code0 = ok;
                    mem_ok(1, 61, ok);
                    win0 = ok;
                    entry_timer = uut.timer_en;
                end
                if (pid == 1 && !snap1) begin
                    snap1 = 1;
                    code1 = ok;
                    mem_ok(1, 61, ok);
                    win1 = ok;
                end
            end
        end
    endtask

    task observe;
        begin
            watch_switch();
            snapshot();
            if (uut.cause_reg === 32'd5)
                saw_timer = 1;
            if (uut.disp_mode === 8'd3) begin
                if (uut.disp_pid === 4'd0) begin
                    saw0 = 1;
                    if (uut.disp_id !== want_id0) begin
                        $display("FAIL pid 0 mostrou o ID %0d", uut.disp_id);
                        fails = fails + 1;
                        want_id0 = uut.disp_id;
                    end
                end
                if (uut.disp_pid === 4'd1) begin
                    saw1 = 1;
                    if (uut.disp_id !== want_id1) begin
                        $display("FAIL pid 1 mostrou o ID %0d", uut.disp_id);
                        fails = fails + 1;
                        want_id1 = uut.disp_id;
                    end
                end
                if (uut.disp_pid > 4'd1) begin
                    $display("FAIL pid %0d fora da rodada", uut.disp_pid);
                    fails = fails + 1;
                end
            end
            if (timer_must == 0 && (uut.timer_en !== 1'b0 || uut.cause_reg === 32'd5))
                timer_bad = 1;
            if (procs == 2 && saw0 && saw1 &&
                uut.user_mode === 1'b1 && uut.timer_en === 1'b0)
                saw_alone = 1;
        end
    endtask

    task clear_round;
        begin
            took0 = 0;
            took1 = 0;
            outs = 0;
            snap0 = 0;
            snap1 = 0;
            code0 = 0;
            code1 = 0;
            win0 = 0;
            win1 = 0;
            entry_timer = 0;
            saw0 = 0;
            saw1 = 0;
            saw_timer = 0;
            saw_alone = 0;
            timer_bad = 0;
            mashed = 0;
            arrows_done = 0;
            line_done = 0;
            prev_user = 0;
            arm0 = 0;
            arm1 = 0;
            saw_foreign0 = 0;
            saw_foreign1 = 0;
            resumes = 0;
            inv_ok = 0;
        end
    endtask

    task give_input;
        begin
            pid_now = uut.disp_pid;
            if (uut.cause_reg !== 32'd3 || uut.user_mode !== 1'b0 ||
                uut.disp_mode !== 8'd14) begin
                $display("FAIL a entrada nao ficou no programa que estava na tela");
                fails = fails + 1;
            end
            if (!line_done && pid_now == 0) begin
                expect_run_text(want_id0, 0);
                line_done = 1;
            end
            if (pid_now == 0) begin
                if (took0 >= n_in0) begin
                    $display("FAIL o primeiro processo pediu numero demais");
                    fails = fails + 1;
                    swv = 0;
                end else begin
                    swv = in0[took0];
                    took0 = took0 + 1;
                end
            end else if (pid_now == 1) begin
                if (took1 >= n_in1) begin
                    $display("FAIL o segundo processo pediu numero demais");
                    fails = fails + 1;
                    swv = 0;
                end else begin
                    swv = in1[took1];
                    took1 = took1 + 1;
                end
            end else begin
                $display("FAIL entrada do pid %0d", pid_now);
                fails = fails + 1;
                swv = 0;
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
            end
        end
    endtask

    task take_output;
        begin
            @(posedge uut.clk_cpu);
            #1;
            pid_now = uut.disp_pid;
            if (uut.cause_reg !== 32'd4 || uut.user_mode !== 1'b0 ||
                uut.disp_mode !== 8'd15 || uut.u_lcd.line1[15] !== "O") begin
                $display("FAIL a saida saiu da tela RUN");
                fails = fails + 1;
            end
            if (uut.out_reg !== uut.DRAM.mem[1025]) begin
                $display("FAIL o visor nao mostrou o valor do processo %0d", pid_now);
                fails = fails + 1;
            end
            if (pid_now == 0 && uut.out_reg !== exp0) begin
                $display("FAIL resultado %0d do primeiro, esperava %0d",
                         uut.out_reg, exp0);
                fails = fails + 1;
            end
            if (pid_now == 1 && uut.out_reg !== exp1) begin
                $display("FAIL resultado %0d do segundo, esperava %0d",
                         uut.out_reg, exp1);
                fails = fails + 1;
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
            if (outs < 4) begin
                out_pid[outs] = pid_now;
                out_val[outs] = uut.out_reg;
            end
            outs = outs + 1;
            pulse_key(1);
        end
    endtask

    task service_round;
        integer words_ok;
        begin
            clear_round();
            guard = 0;
            while (guard < max_guard && !(snap0 && uut.disp_mode === 8'd1)) begin
                @(posedge uut.clk_cpu);
                #1;
                guard = guard + 1;
                observe();
                if (!mashed && snap0 && uut.disp_mode === 8'd3 &&
                    !uut.stall_in && !uut.stall_out) begin
                    mashed = 1;
                    pulse_key(2);
                    pulse_key(3);
                    @(posedge uut.clk_cpu);
                    #1;
                    if (uut.disp_mode === 8'd3 && uut.disp_sel !== 5'd0) begin
                        $display("FAIL as setas durante a execucao mudaram o item");
                        fails = fails + 1;
                    end
                end else if (uut.stall_in) begin
                    give_input();
                end else if (uut.stall_out) begin
                    take_output();
                end
            end

            if (!(snap0 && uut.disp_mode === 8'd1)) begin
                $display("FAIL a rodada nao voltou ao menu (modo %0d)", uut.disp_mode);
                fails = fails + 1;
            end else
                see(2, ">1 RUN          ");
            if (!snap0 || !code0)
                $display("FAIL o programa escolhido nao entrou na folha");
            if (!snap0 || !code0)
                fails = fails + 1;
            if (!win0) begin
                $display("FAIL o programa nao comecou com dados limpos");
                fails = fails + 1;
            end
            if (took0 != n_in0 || outs != procs) begin
                $display("FAIL entradas %0d/%0d ou saidas %0d/%0d",
                         took0, n_in0, outs, procs);
                fails = fails + 1;
            end
            if (uut.user_mode !== 1'b0 || uut.timer_en !== 1'b0) begin
                $display("FAIL o menu voltou com programa ou timer ainda ligados");
                fails = fails + 1;
            end
            if (timer_must == 0) begin
                if (entry_timer != 0 || timer_bad) begin
                    $display("FAIL houve corte com um processo so");
                    fails = fails + 1;
                end
                if (saw1) begin
                    $display("FAIL apareceu um segundo processo");
                    fails = fails + 1;
                end
            end else begin
                if (entry_timer != 1 || !saw_timer) begin
                    $display("FAIL o corte nao interrompeu a rodada");
                    fails = fails + 1;
                end
                if (!snap1 || !code1 || !win1 || !saw0 || !saw1) begin
                    $display("FAIL os dois processos nao chegaram a rodar");
                    fails = fails + 1;
                end
                if (took1 != n_in1) begin
                    $display("FAIL o segundo processo nao recebeu o numero");
                    fails = fails + 1;
                end
                if (!saw_alone) begin
                    $display("FAIL o ultimo processo nao seguiu sozinho");
                    fails = fails + 1;
                end
                if (want_windows) begin
                    windows_differ(words_ok);
                    if (!words_ok) begin
                        $display("FAIL os dois processos ficaram com os mesmos dados");
                        fails = fails + 1;
                    end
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

    initial begin
        fails = 0;
        place0 = -1;
        round_base = 0;
        outs = 0;
        SW = 18'd0;
        KEY = 4'b1111;
        KEY[0] = 1'b0;
        repeat (40) @(posedge CLOCK_50);
        KEY[0] = 1'b1;

        /* ---------- Menu ---------- */
        $display("-- menu");
        boot_to_menu();
        pulse_key(2);
        see(2, ">2 MLT          ");
        pulse_key(2);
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
        if (uut.disp_sel !== 0) begin
            $display("FAIL o menu parou na opcao %0d", uut.disp_sel);
            fails = fails + 1;
        end
        still_idle();
        show_round("menu: tres opcoes, a seta da a volta e para em executar");

        /* ---------- Criar a pasta e ve-la vazia ---------- */
        $display("-- criar pasta");
        round_base = fails;
        choose_menu(2);
        wait_row(22, 0, 0, 0);
        see(1, "PASTA           ");
        see(2, ">VOLTA          ");
        pulse_key(2);
        wait_row(22, 1, 0, 1);
        see(2, ">RAIZ           ");
        pulse_key(2);
        wait_row(22, 2, 0, 4);
        see(2, ">CRIAR          ");
        pulse_key(1);
        wait_row(13, 0, 0, 0);
        see(1, "NOME            ");
        see(2, ">LAB            ");
        pulse_key(1);
        wait_row(23, 0, 0, 0);
        pulse_key(2);
        wait_row(23, 1, 0, 1);
        pulse_key(2);
        wait_row(23, 2, 0, 2);
        see(2, ">LAB            ");
        pulse_key(1);
        wait_row(10, 0, 0, 0);
        see(2, ">ENTRA          ");
        pulse_key(1);
        wait_row(40, 0, 0, 0);
        see(1, "PROG            ");
        see(2, ">VOLTA          ");
        if (uut.disp_nitems !== 5'd1) begin
            $display("FAIL a pasta nova nao abriu vazia");
            fails = fails + 1;
        end
        pulse_key(2);
        pulse_key(3);
        @(posedge uut.clk_cpu);
        #1;
        if (uut.disp_mode !== 8'd40 || uut.disp_sel !== 0) begin
            $display("FAIL a seta saiu da pasta vazia");
            fails = fails + 1;
        end
        pulse_key(1);
        wait_row(23, 0, 0, 0);
        see(2, ">VOLTA          ");
        still_idle();
        show_round("criar: a pasta LAB abre so com VOLTA e a seta nao sai");

        /* ---------- Mover o fatorial, recusar apagar, cancelar ---------- */
        $display("-- mover e recusar");
        round_base = fails;
        pulse_key(2);
        wait_row(23, 1, 0, 1);
        see(2, ">RAIZ           ");
        pulse_key(1);
        wait_row(50, 0, 0, 0);
        see(2, ">VOLTA          ");
        /* A lista so troca o nome quando o kernel redesenha. A seta espera. */
        pulse_key(2);
        wait_row(50, 1, 0, 3);
        see(2, ">AREA           ");
        pulse_key(2);
        wait_row(50, 2, 1, 3);
        see(2, ">BUSCA          ");
        pulse_key(2);
        wait_row(50, 3, 2, 3);
        see(2, ">FAT            ");
        pulse_key(1);
        wait_row(9, 0, 0, 0);
        see(2, ">MOVER          ");
        pulse_key(1);
        wait_row(21, 0, 0, 1);
        see(2, ">RAIZ           ");
        pulse_key(2);
        wait_row(21, 1, 0, 2);
        see(2, ">LAB            ");
        if (uut.disp_nitems !== 5'd2) begin
            $display("FAIL mover ofereceu CRIAR");
            fails = fails + 1;
        end
        pulse_key(1);
        wait_row(23, 0, 0, 0);
        pulse_key(2);
        wait_row(23, 1, 0, 1);
        pulse_key(1);
        wait_row(49, 0, 0, 0);
        pulse_key(2);
        wait_row(49, 1, 0, 3);
        pulse_key(2);
        wait_row(49, 2, 1, 3);
        pulse_key(2);
        wait_row(49, 3, 3, 3);
        see(2, ">FIB            ");
        pulse_key(3);
        wait_row(49, 2, 1, 3);
        pulse_key(3);
        wait_row(49, 1, 0, 3);
        pulse_key(3);
        wait_row(49, 0, 0, 0);
        pulse_key(1);
        wait_row(23, 0, 0, 0);
        pulse_key(2);
        pulse_key(2);
        wait_row(23, 2, 0, 2);
        pulse_key(1);
        wait_row(10, 0, 0, 0);
        pulse_key(1);
        wait_row(41, 0, 0, 0);
        pulse_key(2);
        wait_row(41, 1, 2, 3);
        see(2, ">FAT            ");
        pulse_key(3);
        wait_row(41, 0, 0, 0);
        pulse_key(1);
        wait_row(23, 0, 0, 0);
        pulse_key(2);
        pulse_key(2);
        wait_row(23, 2, 0, 2);
        pulse_key(1);
        wait_row(10, 0, 0, 0);
        keys(2, 2);
        wait_row(10, 2, 0, 0);
        see(2, ">APAGA          ");
        pulse_key(1);
        wait_mode(5);
        see(1, "ERR             ");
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
        pulse_key(3);
        wait_row(23, 1, 0, 1);

        pulse_key(1);
        wait_row(49, 0, 0, 0);
        pulse_key(2);
        wait_row(49, 1, 0, 3);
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
        pulse_key(2);
        wait_row(11, 1, 0, 0);
        see(2, ">NAO            ");
        pulse_key(1);
        wait_row(23, 0, 0, 0);
        pulse_key(2);
        wait_row(23, 1, 0, 1);
        pulse_key(1);
        wait_row(49, 0, 0, 0);
        pulse_key(2);
        wait_row(49, 1, 0, 3);
        see(2, ">AREA           ");
        pulse_key(3);
        wait_row(49, 0, 0, 0);
        see(2, ">VOLTA          ");
        pulse_key(1);
        wait_row(23, 0, 0, 0);
        still_idle();
        show_round("mover: FAT sai da raiz; pasta cheia da ERR; NAO conserva AREA");

        /* ---------- Um processo, achado dentro da pasta ---------- */
        $display("-- sem preempcao");
        round_base = fails;
        reboot();
        choose_menu(0);
        wait_row(21, 0, 0, 1);
        see(2, ">RAIZ           ");
        if (uut.disp_nitems !== 5'd2) begin
            $display("FAIL executar ofereceu criar pasta");
            fails = fails + 1;
        end
        pulse_key(2);
        wait_row(21, 1, 0, 2);
        see(2, ">LAB            ");
        pulse_key(2);
        wait_row(21, 0, 0, 1);
        see(2, ">RAIZ           ");
        pulse_key(2);
        wait_row(21, 1, 0, 2);
        pulse_key(1);
        wait_row(41, 0, 0, 0);
        see(2, ">VOLTA          ");
        pulse_key(1);
        wait_row(21, 0, 0, 1);
        still_idle();
        pulse_key(2);
        wait_row(21, 1, 0, 2);
        pulse_key(1);
        wait_row(41, 0, 0, 0);
        pulse_key(2);
        wait_row(41, 1, 2, 3);
        see(2, ">FAT            ");
        pulse_key(1);
        if (uut.disp_mode === 8'd9 || uut.disp_mode === 8'd10) begin
            $display("FAIL executar abriu o menu de arquivo");
            fails = fails + 1;
        end
        wait_mode(3);
        if (uut.disp_id !== 10'd2 || uut.disp_pid !== 4'd0) begin
            $display("FAIL RUN palavra %0d pid %0d", uut.disp_id, uut.disp_pid);
            fails = fails + 1;
        end
        procs = 1;
        timer_must = 0;
        want_windows = 0;
        max_guard = 500000;
        n_in0 = 1;
        n_in1 = 0;
        in0[0] = 5;
        exp0 = 120;
        exp1 = 0;
        check_switch = 0;
        want_id0 = 2;
        want_id1 = 0;
        service_round();
        show_round("sem preempcao: FAT na pasta, timer desligado, volta ao menu");

        /* ---------- Dois processos, os dois achados na pasta ---------- */
        $display("-- preempcao");
        round_base = fails;
        choose_menu(1);
        wait_mode(7);
        see(1, "QUANTOS         ");
        see(2, ">01             ");
        pulse_key(2);
        see(2, ">02             ");
        pulse_key(1);
        wait_row(21, 0, 0, 1);
        pulse_key(2);
        wait_row(21, 1, 0, 2);
        pulse_key(1);
        wait_row(41, 0, 0, 0);
        pulse_key(2);
        wait_row(41, 1, 2, 3);
        pulse_key(1);
        wait_row(21, 0, 0, 1);
        pulse_key(2);
        wait_row(21, 1, 0, 2);
        pulse_key(1);
        wait_row(41, 0, 0, 0);
        pulse_key(2);
        wait_row(41, 1, 2, 3);
        pulse_key(1);
        procs = 2;
        timer_must = 1;
        want_windows = 1;
        max_guard = 2500000;
        n_in0 = 1;
        n_in1 = 1;
        in0[0] = 5;
        in1[0] = 3;
        exp0 = 120;
        exp1 = 6;
        check_switch = 1;
        want_id0 = 2;
        want_id1 = 2;
        service_round();
        show_round("preempcao: dois FAT na pasta, dados separados, volta na instrucao");

        /* ---------- Renomear. A tela RUN passa a mostrar SORT ---------- */
        $display("-- renomear");
        round_base = fails;
        choose_menu(2);
        wait_row(23, 0, 0, 0);
        pulse_key(2);
        pulse_key(2);
        wait_row(23, 2, 0, 2);
        pulse_key(1);
        wait_row(10, 0, 0, 0);
        pulse_key(1);
        wait_row(41, 0, 0, 0);
        pulse_key(2);
        wait_row(41, 1, 2, 3);
        see(2, ">FAT            ");
        pulse_key(1);
        wait_row(9, 0, 0, 0);
        pulse_key(2);
        wait_row(9, 1, 0, 0);
        see(2, ">RENOME         ");
        pulse_key(1);
        wait_row(12, 0, 0, 0);
        see(2, ">AREA           ");
        keys(2, 9);
        wait_row(12, 9, 0, 0);
        see(2, ">SORT           ");
        pulse_key(1);
        wait_row(23, 0, 0, 0);
        pulse_key(2);
        pulse_key(2);
        wait_row(23, 2, 0, 2);
        pulse_key(1);
        wait_row(10, 0, 0, 0);
        pulse_key(1);
        wait_row(41, 0, 0, 0);
        pulse_key(2);
        wait_row(41, 1, 9, 3);
        see(2, ">SORT           ");
        pulse_key(3);
        pulse_key(1);
        wait_row(23, 0, 0, 0);
        pulse_key(2);
        wait_row(23, 1, 0, 1);
        pulse_key(1);
        wait_row(49, 0, 0, 0);
        for (n = 1; n <= 9; n = n + 1) begin
            pulse_key(2);
            if (n < 3)
                wait_row(49, n, n - 1, 3);
            else
                wait_row(49, n, n, 3);
        end
        see(2, ">SORT           ");
        still_idle();
        outs = 0;
        show_round("renomear: a pasta e a raiz mostram SORT, e nada roda");

        reboot();
        round_base = fails;
        choose_menu(0);
        wait_row(21, 0, 0, 1);
        pulse_key(2);
        wait_row(21, 1, 0, 2);
        pulse_key(1);
        wait_row(41, 0, 0, 0);
        pulse_key(2);
        wait_row(41, 1, 9, 3);
        see(2, ">SORT           ");
        pulse_key(1);
        wait_mode(3);
        if (uut.disp_id !== 10'd9 || uut.disp_pid !== 4'd0) begin
            $display("FAIL depois do apelido RUN palavra %0d pid %0d",
                     uut.disp_id, uut.disp_pid);
            fails = fails + 1;
        end
        procs = 1;
        timer_must = 0;
        want_windows = 0;
        max_guard = 500000;
        n_in0 = 1;
        n_in1 = 0;
        in0[0] = 4;
        exp0 = 24;
        exp1 = 0;
        check_switch = 0;
        want_id0 = 9;
        want_id1 = 0;
        place0 = 2;
        service_round();
        place0 = -1;
        show_round("sem preempcao: a tela diz SORT e o PID 0");

        /* ---------- Apagar o programa e a pasta vazia ---------- */
        $display("-- apagar");
        round_base = fails;
        choose_menu(2);
        wait_row(23, 0, 0, 0);
        pulse_key(2);
        pulse_key(2);
        wait_row(23, 2, 0, 2);
        pulse_key(1);
        wait_row(10, 0, 0, 0);
        pulse_key(1);
        wait_row(41, 0, 0, 0);
        pulse_key(2);
        wait_row(41, 1, 9, 3);
        pulse_key(1);
        wait_row(9, 0, 0, 0);
        keys(2, 2);
        wait_row(9, 2, 0, 0);
        see(2, ">APAGA          ");
        pulse_key(1);
        wait_row(11, 0, 0, 0);
        see(2, ">SIM            ");
        pulse_key(1);
        wait_row(23, 0, 0, 0);
        pulse_key(2);
        pulse_key(2);
        wait_row(23, 2, 0, 2);
        pulse_key(1);
        wait_row(10, 0, 0, 0);
        pulse_key(1);
        wait_row(40, 0, 0, 0);
        see(2, ">VOLTA          ");
        if (uut.disp_nitems !== 5'd1) begin
            $display("FAIL o programa apagado continuou na pasta");
            fails = fails + 1;
        end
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
        wait_row(11, 0, 0, 0);
        see(2, ">SIM            ");
        pulse_key(1);
        wait_row(22, 0, 0, 0);
        if (uut.disp_nitems !== 5'd3) begin
            $display("FAIL a pasta vazia continuou na lista");
            fails = fails + 1;
        end
        pulse_key(2);
        pulse_key(2);
        wait_row(22, 2, 0, 4);
        see(2, ">CRIAR          ");
        still_idle();
        outs = 0;
        show_round("apagar: o programa some, a pasta vazia sai, fica CRIAR");

        reboot();
        round_base = fails;
        choose_menu(0);
        wait_row(20, 0, 0, 1);
        see(2, ">RAIZ           ");
        if (uut.disp_nitems !== 5'd1) begin
            $display("FAIL executar ainda mostrou a pasta apagada");
            fails = fails + 1;
        end
        pulse_key(1);
        wait_row(49, 0, 0, 0);
        if (uut.disp_nitems !== 5'd10) begin
            $display("FAIL a raiz nao ficou com nove programas");
            fails = fails + 1;
        end
        pulse_key(2);
        wait_row(49, 1, 0, 3);
        see(2, ">AREA           ");
        pulse_key(1);
        procs = 1;
        timer_must = 0;
        want_windows = 0;
        max_guard = 500000;
        n_in0 = 2;
        n_in1 = 0;
        in0[0] = 4;
        in0[1] = 6;
        exp0 = 12;
        exp1 = 0;
        check_switch = 0;
        want_id0 = 0;
        want_id1 = 0;
        service_round();
        show_round("sem preempcao: depois de apagar, AREA roda sozinha");

        /* ---------- O limite de oito pastas, visto na tela ---------- */
        $display("-- limite de pastas");
        round_base = fails;
        choose_menu(2);
        for (k = 0; k < 7; k = k + 1) begin
            wait_row(22 + k, 0, 0, 0);
            keys(2, k + 2);
            wait_row(22 + k, k + 2, 0, 4);
            see(2, ">CRIAR          ");
            pulse_key(1);
            wait_row(13, 0, 0, 0);
            keys(2, k);
            wait_row(13, k, 0, 0);
            pulse_key(1);
        end
        wait_row(29, 0, 0, 0);
        if (uut.disp_nitems !== 5'd10) begin
            $display("FAIL a lista de pastas tem %0d linhas", uut.disp_nitems);
            fails = fails + 1;
        end
        keys(2, 9);
        wait_row(29, 9, 0, 4);
        see(2, ">CRIAR          ");
        pulse_key(1);
        wait_mode(5);
        see(1, "ERR             ");
        pulse_key(1);
        wait_row(29, 0, 0, 0);
        if (uut.disp_nitems !== 5'd10) begin
            $display("FAIL o erro criou uma pasta");
            fails = fails + 1;
        end
        pulse_key(2);
        pulse_key(2);
        wait_row(29, 2, 0, 2);
        see(2, ">LAB            ");
        still_idle();
        outs = 0;
        show_round("oitava pasta: a tela diz ERR e a lista nao ganha linha");

        if (fails == 0)
            $display("PASS tb_uso");
        else
            $display("FAIL tb_uso (%0d)", fails);
        $finish;
    end
endmodule

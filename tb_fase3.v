`timescale 1ns / 1ps

// Criar, mover, renomear e apagar, olhando o setor 0. Para na tela RUN.
// A imagem nasce limpa. A sessao que responde o programa e volta ao menu
// e o tb_uso. Cada simulacao recarrega hd_image.txt.
module tb_fase3;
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

    integer fails, wn, round_base, hop, k;
    integer code0;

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
        input integer n;
        begin
            for (hop = 0; hop < n; hop = hop + 1)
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

    task choose_menu;
        input integer which;
        integer n;
        begin
            for (n = 0; n < which; n = n + 1)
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

    task boot_to_menu;
        begin
            wait_mode(2);
            repeat (30) @(posedge CLOCK_50);
            wait_line(1, "Bem vindo ao    ");
            pulse_key(1);
            wait_mode(1);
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
        input [8*72-1:0] nome;
        begin
            if (fails == round_base)
                $display("PASS %0s", nome);
            else
                $display("FAIL %0s (%0d)", nome, fails - round_base);
            round_base = fails;
        end
    endtask

    function integer code_xor;
        input integer unused;
        integer w, x;
        begin
            x = 0;
            for (w = 256; w < 31 * 256; w = w + 1)
                x = x ^ uut.HD.storage[w];
            code_xor = x;
        end
    endfunction

    task expect_word;
        input integer addr;
        input integer val;
        begin
            if (uut.HD.storage[addr] !== val) begin
                $display("FAIL disco[%0d]=%0d, esperava %0d",
                         addr, uut.HD.storage[addr], val);
                fails = fails + 1;
            end
        end
    endtask

    initial begin
        fails = 0;
        round_base = 0;
        SW = 18'd0;
        KEY = 4'b1111;
        KEY[0] = 1'b0;
        repeat (40) @(posedge CLOCK_50);
        KEY[0] = 1'b1;
        code0 = code_xor(0);
        boot_to_menu();
        expect_word(4, 1);
        expect_word(5, 0);

        /* Cria a pasta LAB e entra nela: so VOLTA. */
        $display("-- criar");
        choose_menu(2);
        wait_row(22, 0, 0, 0);
        pulse_key(2);
        wait_row(22, 1, 0, 1);
        pulse_key(2);
        wait_row(22, 2, 0, 4);
        pulse_key(1);
        wait_row(13, 0, 0, 0);
        repeat (30) @(posedge CLOCK_50);
        wait_line(2, ">LAB            ");
        pulse_key(1);
        wait_row(23, 0, 0, 0);
        expect_word(6, 1);
        expect_word(7, 0);
        pulse_key(2);
        pulse_key(2);
        wait_row(23, 2, 0, 2);
        repeat (30) @(posedge CLOCK_50);
        wait_line(2, ">LAB            ");
        pulse_key(1);
        wait_row(10, 0, 0, 0);
        pulse_key(1);
        wait_row(40, 0, 0, 0);
        repeat (30) @(posedge CLOCK_50);
        wait_line(2, ">VOLTA          ");
        if (uut.disp_nitems !== 5'd1) begin
            $display("FAIL a pasta nova nao estava vazia");
            fails = fails + 1;
        end
        pulse_key(1);
        wait_row(23, 0, 0, 0);
        show_round("criar: pasta LAB, lista so com VOLTA");

        /* Move BUSCA (lugar 1, ID 2) para a pasta. */
        $display("-- mover");
        pulse_key(2);
        wait_row(23, 1, 0, 1);
        pulse_key(1);
        wait_row(50, 0, 0, 0);
        keys(2, 2);
        wait_row(50, 2, 1, 3);
        repeat (30) @(posedge CLOCK_50);
        wait_line(2, ">BUSCA          ");
        pulse_key(1);
        wait_row(9, 0, 0, 0);
        pulse_key(1);
        wait_row(21, 0, 0, 1);
        pulse_key(2);
        wait_row(21, 1, 0, 2);
        pulse_key(1);
        wait_row(23, 0, 0, 0);
        expect_word(24, 1);
        expect_word(25, 1);
        expect_word(26, 2);
        expect_word(85, 1);
        if (code_xor(0) !== code0) begin
            $display("FAIL mover alterou o codigo");
            fails = fails + 1;
        end
        show_round("mover: BUSCA sai da raiz e o trio fica");

        /* Opcao 1 acha o mesmo ID na pasta. */
        $display("-- rodar depois de mover");
        reboot();
        choose_menu(0);
        wait_row(21, 0, 0, 1);
        pulse_key(1);
        wait_row(49, 0, 0, 0);
        keys(2, 2);
        wait_row(49, 2, 2, 3);
        keys(3, 2);
        wait_row(49, 0, 0, 0);
        pulse_key(1);
        wait_row(21, 0, 0, 1);
        pulse_key(2);
        wait_row(21, 1, 0, 2);
        pulse_key(1);
        if (uut.disp_mode === 8'd10) begin
            $display("FAIL a opcao 1 abriu o menu da pasta");
            fails = fails + 1;
        end
        wait_row(41, 0, 0, 0);
        pulse_key(2);
        wait_row(41, 1, 1, 3);
        pulse_key(1);
        wait_mode(3);
        if (uut.disp_id !== 10'd1 || uut.disp_pid !== 4'd0) begin
            $display("FAIL RUN palavra %0d pid %0d", uut.disp_id, uut.disp_pid);
            fails = fails + 1;
        end
        show_round("opcao 1: BUSCA na pasta, RUN com a palavra BUSCA");

        /* Renomeia a palavra para SORT. O ID continua 2. */
        $display("-- renomear programa");
        reboot();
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
        wait_row(41, 1, 1, 3);
        pulse_key(1);
        wait_row(9, 0, 0, 0);
        pulse_key(2);
        wait_row(9, 1, 0, 0);
        pulse_key(1);
        wait_row(12, 0, 0, 0);
        keys(2, 9);
        wait_row(12, 9, 0, 0);
        repeat (30) @(posedge CLOCK_50);
        wait_line(2, ">SORT           ");
        pulse_key(1);
        wait_row(23, 0, 0, 0);
        expect_word(85, 9);
        expect_word(26, 2);
        reboot();
        choose_menu(0);
        wait_row(21, 0, 0, 1);
        pulse_key(2);
        wait_row(21, 1, 0, 2);
        pulse_key(1);
        wait_row(41, 0, 0, 0);
        pulse_key(2);
        wait_row(41, 1, 9, 3);
        repeat (30) @(posedge CLOCK_50);
        wait_line(2, ">SORT           ");
        pulse_key(1);
        wait_mode(3);
        if (uut.disp_id !== 10'd9 || uut.disp_pid !== 4'd0) begin
            $display("FAIL depois do apelido RUN palavra %0d pid %0d",
                     uut.disp_id, uut.disp_pid);
            fails = fails + 1;
        end
        show_round("renomear programa: a tela diz SORT");

        /* Renomeia a pasta para NOTA. Apagar cheia da ERR e nao grava. */
        $display("-- renomear e recusar pasta");
        reboot();
        choose_menu(2);
        wait_row(23, 0, 0, 0);
        pulse_key(2);
        pulse_key(2);
        wait_row(23, 2, 0, 2);
        pulse_key(1);
        wait_row(10, 0, 0, 0);
        pulse_key(2);
        wait_row(10, 1, 0, 0);
        pulse_key(1);
        wait_row(13, 0, 0, 0);
        keys(2, 3);
        wait_row(13, 3, 0, 0);
        repeat (30) @(posedge CLOCK_50);
        wait_line(2, ">NOTA           ");
        pulse_key(1);
        wait_row(23, 0, 0, 0);
        pulse_key(2);
        pulse_key(2);
        wait_row(23, 2, 3, 2);
        repeat (30) @(posedge CLOCK_50);
        wait_line(2, ">NOTA           ");
        expect_word(7, 3);
        pulse_key(1);
        wait_row(10, 0, 0, 0);
        keys(2, 2);
        wait_row(10, 2, 0, 0);
        pulse_key(1);
        wait_mode(5);
        if (uut.disp_mode === 8'd11) begin
            $display("FAIL pasta cheia pediu SIM");
            fails = fails + 1;
        end
        repeat (30) @(posedge CLOCK_50);
        wait_line(1, "ERR             ");
        expect_word(6, 1);
        expect_word(7, 3);
        expect_word(25, 1);
        pulse_key(1);
        wait_row(23, 0, 0, 0);
        show_round("renomear pasta: NOTA; apagar cheia da ERR");

        /* Devolve o programa a raiz e apaga a pasta vazia. */
        $display("-- devolver e apagar");
        pulse_key(2);
        pulse_key(2);
        wait_row(23, 2, 3, 2);
        pulse_key(1);
        wait_row(10, 0, 0, 0);
        pulse_key(1);
        wait_row(41, 0, 0, 0);
        pulse_key(2);
        wait_row(41, 1, 9, 3);
        pulse_key(1);
        wait_row(9, 0, 0, 0);
        pulse_key(1);
        wait_row(21, 0, 0, 1);
        pulse_key(1);
        wait_row(23, 0, 0, 0);
        expect_word(25, 0);
        expect_word(26, 2);
        expect_word(85, 9);
        pulse_key(2);
        pulse_key(2);
        wait_row(23, 2, 3, 2);
        pulse_key(1);
        wait_row(10, 0, 0, 0);
        keys(2, 2);
        wait_row(10, 2, 0, 0);
        pulse_key(1);
        wait_row(11, 0, 0, 0);
        pulse_key(1);
        wait_row(22, 0, 0, 0);
        expect_word(6, 0);
        expect_word(25, 0);
        show_round("devolver: pasta vazia sai, programa volta a raiz");

        /* Sete pastas. A oitava da ERR antes da tela do nome. */
        $display("-- sete pastas");
        for (k = 0; k < 7; k = k + 1) begin
            wait_row(22 + k, 0, 0, 0);
            keys(2, k + 2);
            wait_row(22 + k, k + 2, 0, 4);
            pulse_key(1);
            wait_row(13, 0, 0, 0);
            keys(2, k);
            wait_row(13, k, 0, 0);
            pulse_key(1);
        end
        wait_row(29, 0, 0, 0);
        keys(2, 9);
        wait_row(29, 9, 0, 4);
        pulse_key(1);
        wait_mode(5);
        repeat (30) @(posedge CLOCK_50);
        wait_line(1, "ERR             ");
        for (k = 0; k < 7; k = k + 1) begin
            expect_word(6 + 2 * k, 1);
            expect_word(7 + 2 * k, k);
        end
        expect_word(4, 1);
        expect_word(5, 0);
        pulse_key(1);
        wait_row(29, 0, 0, 0);
        pulse_key(2);
        wait_row(29, 1, 0, 1);
        pulse_key(1);
        wait_row(50, 0, 0, 0);
        if (code_xor(0) !== code0) begin
            $display("FAIL o codigo mudou no fim");
            fails = fails + 1;
        end
        show_round("sete pastas: a oitava da ERR, a raiz nao tem menu");

        if (fails == 0)
            $display("PASS tb_fase3");
        else
            $display("FAIL tb_fase3 (%0d)", fails);
        $finish;
    end
endmodule

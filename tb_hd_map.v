`timescale 1ns / 1ps

// Confere a imagem do HD e a cópia de um setor para a folha da vez.

module tb_hd_map;
    reg clk;
    reg rst;
    reg [31:0] cmd_in, sector_in, addr_in;
    reg cmd_w, sector_w, addr_w;

    wire [31:0] cmd_out, sector_out, addr_out, status_out;
    wire [11:0] ram_addr, imem_addr;
    wire [31:0] ram_wdata, ram_rdata, imem_wdata;
    wire ram_we, imem_we;

    hd_sim hd (
        .clk(clk), .rst(rst),
        .reg_cmd_in(cmd_in),
        .reg_sector_in(sector_in),
        .reg_addr_in(addr_in),
        .cmd_write(cmd_w),
        .sector_write(sector_w),
        .addr_write(addr_w),
        .reg_cmd_out(cmd_out),
        .reg_sector_out(sector_out),
        .reg_addr_out(addr_out),
        .reg_status_out(status_out),
        .ram_addr_b(ram_addr),
        .ram_wdata_b(ram_wdata),
        .ram_rdata_b(ram_rdata),
        .ram_we_b(ram_we),
        .imem_addr_b(imem_addr),
        .imem_wdata_b(imem_wdata),
        .imem_we_b(imem_we)
    );

    data_ram ram (
        .clk(clk),
        .addr_a(12'd0), .wdata_a(32'd0), .rdata_a(), .we_a(1'b0),
        .addr_b(ram_addr), .wdata_b(ram_wdata), .rdata_b(ram_rdata), .we_b(ram_we)
    );

    inst_mem_rw #(.FILENAME("so.txt")) imem (
        .clk(clk),
        .addr_a(12'd0), .rdata_a(),
        .addr_b(imem_addr), .wdata_b(imem_wdata), .we_b(imem_we)
    );

    integer fails, n, bad;

    initial clk = 1'b0;
    always #5 clk = ~clk;

    task step;
        begin
            @(posedge clk);
            #1;
        end
    endtask

    // HD -> IMEM só aceita base na folha: 0 alcançaria o kernel e 3840
    // passaria da última folha. 3840 começa com um valor marcado, para uma
    // cópia indevida do setor 1 aparecer.
    task imem_refused(input [31:0] base);
        reg [31:0] before;
        begin
            imem.mem[base] = 32'hDEADBEEF;
            before = imem.mem[base];
            sector_in = 32'd1;
            sector_w = 1'b1;
            step();
            sector_w = 1'b0;
            addr_in = base;
            addr_w = 1'b1;
            step();
            addr_w = 1'b0;
            cmd_in = 32'd2;
            cmd_w = 1'b1;
            step();
            cmd_w = 1'b0;
            repeat (300) step();
            if (status_out !== 32'd3 || imem.mem[base] !== before) begin
                $display("FAIL IMEM base %0d status %0d", base, status_out);
                fails = fails + 1;
            end else
                $display("PASS IMEM base %0d recusada", base);
        end
    endtask

    initial begin
        fails = 0;
        rst = 1'b1;
        cmd_in = 32'd0;
        sector_in = 32'd0;
        addr_in = 32'd0;
        cmd_w = 1'b0;
        sector_w = 1'b0;
        addr_w = 1'b0;

        repeat (2) @(posedge clk);
        rst = 1'b0;
        step();

        if (hd.storage[0] !== 32'd20261013) begin
            $display("FAIL assinatura %0d", hd.storage[0]);
            fails = fails + 1;
        end else
            $display("PASS assinatura");

        sector_in = 32'd0;
        sector_w = 1'b1;
        step();
        sector_w = 1'b0;
        addr_in = 32'd3833;
        addr_w = 1'b1;
        step();
        addr_w = 1'b0;
        cmd_in = 32'd1;
        cmd_w = 1'b1;
        step();
        cmd_w = 1'b0;
        if (status_out !== 32'd3) begin
            $display("FAIL base 3833 status %0d", status_out);
            fails = fails + 1;
        end else
            $display("PASS base 3833 recusada");

        imem_refused(32'd0);
        imem_refused(32'd3840);

        for (n = 0; n < 256; n = n + 1)
            imem.mem[3072 + n] = 32'hDEADBEEF;
        sector_in = 32'd1;
        sector_w = 1'b1;
        step();
        sector_w = 1'b0;
        addr_in = 32'd3072;
        addr_w = 1'b1;
        step();
        addr_w = 1'b0;
        cmd_in = 32'd2;
        cmd_w = 1'b1;
        step();
        cmd_w = 1'b0;
        for (n = 0; n < 400 && status_out !== 32'd2; n = n + 1)
            step();
        if (status_out !== 32'd2) begin
            $display("FAIL dma status %0d apos %0d", status_out, n);
            fails = fails + 1;
        end else begin
            bad = 0;
            for (n = 0; n < 256; n = n + 1)
                if (imem.mem[3072 + n] !== hd.storage[256 + n])
                    bad = bad + 1;
            if (bad != 0 || imem.mem[3072] === 32'd0) begin
                $display("FAIL setor 1: %0d palavras diferentes, imem[3072]=%h", bad, imem.mem[3072]);
                fails = fails + 1;
            end else
                $display("PASS setor 1 inteiro na folha 3072");
        end

        // RAM -> HD usa leitura sincrona na porta B: confere PRIME,
        // pipeline e drenagem, principalmente as extremidades do setor.
        for (n = 0; n < 256; n = n + 1)
            ram.mem[512 + n] = 32'hA5000000 + n;

        sector_in = 32'd31;
        sector_w = 1'b1;
        step();
        sector_w = 1'b0;
        addr_in = 32'd512;
        addr_w = 1'b1;
        step();
        addr_w = 1'b0;
        cmd_in = 32'd3;
        cmd_w = 1'b1;
        step();
        cmd_w = 1'b0;
        for (n = 0; n < 400 && status_out !== 32'd2; n = n + 1)
            step();
        if (status_out !== 32'd2) begin
            $display("FAIL RAM->HD status %0d apos %0d", status_out, n);
            fails = fails + 1;
        end else if (hd.storage[31 * 256] !== 32'hA5000000 ||
                     hd.storage[31 * 256 + 1] !== 32'hA5000001 ||
                     hd.storage[31 * 256 + 254] !== 32'hA50000FE ||
                     hd.storage[31 * 256 + 255] !== 32'hA50000FF) begin
            $display("FAIL RAM->HD extremos %h %h %h %h",
                     hd.storage[31 * 256],
                     hd.storage[31 * 256 + 1],
                     hd.storage[31 * 256 + 254],
                     hd.storage[31 * 256 + 255]);
            fails = fails + 1;
        end else
            $display("PASS RAM->HD 256 palavras");

        // Le o mesmo setor de volta em outra faixa da RAM.
        for (n = 0; n < 256; n = n + 1)
            ram.mem[1024 + n] = 32'd0;

        addr_in = 32'd1024;
        addr_w = 1'b1;
        step();
        addr_w = 1'b0;
        cmd_in = 32'd1;
        cmd_w = 1'b1;
        step();
        cmd_w = 1'b0;
        for (n = 0; n < 400 && status_out !== 32'd2; n = n + 1)
            step();
        if (status_out !== 32'd2) begin
            $display("FAIL HD->RAM status %0d apos %0d", status_out, n);
            fails = fails + 1;
        end else if (ram.mem[1024] !== 32'hA5000000 ||
                     ram.mem[1025] !== 32'hA5000001 ||
                     ram.mem[1278] !== 32'hA50000FE ||
                     ram.mem[1279] !== 32'hA50000FF) begin
            $display("FAIL HD->RAM extremos %h %h %h %h",
                     ram.mem[1024], ram.mem[1025],
                     ram.mem[1278], ram.mem[1279]);
            fails = fails + 1;
        end else
            $display("PASS HD->RAM 256 palavras");

        if (fails == 0)
            $display("PASS tb_hd_map");
        else
            $display("FAIL tb_hd_map (%0d)", fails);
        $finish;
    end
endmodule

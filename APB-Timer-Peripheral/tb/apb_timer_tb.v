`timescale 1ns/1ps

module apb_timer_tb;
    reg PCLK = 0;
    always #5 PCLK = ~PCLK;

    reg PRESETn, PSEL, PENABLE, PWRITE;
    reg [7:0] PADDR;
    reg [31:0] PWDATA;
    wire [31:0] PRDATA;
    wire PREADY, PSLVERR, irq;
    integer checks = 0;
    reg [31:0] readback;

    localparam CTRL   = 8'h00;
    localparam LOAD   = 8'h04;
    localparam COUNT  = 8'h08;
    localparam STATUS = 8'h0c;
    apb_timer dut (
        .PCLK(PCLK), .PRESETn(PRESETn), .PSEL(PSEL),
        .PENABLE(PENABLE), .PWRITE(PWRITE), .PADDR(PADDR),
        .PWDATA(PWDATA), .PRDATA(PRDATA), .PREADY(PREADY),
        .PSLVERR(PSLVERR), .irq(irq)
    );

    task transfer;
        input wr;
        input [7:0] addr;
        input [31:0] data;
        input expected_error;
        output [31:0] result;
        begin
            @(negedge PCLK);
            PSEL = 1; PENABLE = 0; PWRITE = wr;
            PADDR = addr; PWDATA = data;
            #1;
            if (PREADY !== 1'b0 || PSLVERR !== 1'b0)
                $fatal(1, "Unexpected response in SETUP");
            @(negedge PCLK);
            PENABLE = 1;
            #1;
            if (PREADY !== 1'b1 || PSLVERR !== expected_error)
                $fatal(1, "ACCESS error addr=%h expected_error=%b actual=%b ready=%b",
                        addr, expected_error, PSLVERR, PREADY);
            result = PRDATA;
            @(posedge PCLK); #1;
            checks = checks + 1;
            // Leave PSEL set until the next setup/idle edge to test
            // legal back-to-back APB transfers with no idle cycle.
        end
    endtask

    task write_reg;
        input [7:0] addr;
        input [31:0] value;
        input expected_error;
        reg [31:0] unused;
        begin
            transfer(1, addr, value, expected_error, unused);
        end
    endtask

    task expect_reg;
        input [7:0] addr;
        input [31:0] expected;
        reg [31:0] value;
        begin
            transfer(0, addr, 32'b0, 0, value);
            if (value !== expected)
                $fatal(1, "READ addr=%h expected=%h actual=%h", addr, expected, value);
        end
    endtask

    task idle_bus;
        begin
            @(negedge PCLK);
            PSEL = 0; PENABLE = 0;
        end
    endtask

    task wait_irq;
        integer n;
        begin
            n = 0;
            while (irq !== 1'b1 && n < 40) begin
                @(posedge PCLK); #1;
                n = n + 1;
            end
            if (irq !== 1'b1) $fatal(1, "IRQ did not assert");
            checks = checks + 1;
        end
    endtask

    task expect_irq;
        input expected;
        begin
            #1;
            if (irq !== expected) $fatal(1, "IRQ expected=%b actual=%b", expected, irq);
            checks = checks + 1;
        end
    endtask

    initial begin
        $dumpfile("apb_timer.vcd");
        $dumpvars(0, apb_timer_tb);
        PRESETn = 0; PSEL = 0; PENABLE = 0; PWRITE = 0;
        PADDR = 0; PWDATA = 0;
        repeat (2) @(negedge PCLK);
        PRESETn = 1;

        // Reset values and back-to-back accesses.
        expect_reg(CTRL, 0);
        expect_reg(LOAD, 0);
        expect_reg(COUNT, 0);
        expect_reg(STATUS, 0);
        expect_irq(0);

        // Invalid inputs must not have register side effects.
        write_reg(LOAD, 12, 0);
        expect_reg(LOAD, 12);
        write_reg(COUNT, 99, 1);
        expect_reg(COUNT, 0);
        write_reg(8'h10, 77, 1);
        transfer(0, 8'h10, 0, 1, readback);
        transfer(0, 8'h02, 0, 1, readback); // misaligned
        expect_reg(LOAD, 12);

        // One-shot: CTRL enable + interrupt enable.
        write_reg(CTRL, 5, 0);
        transfer(0, COUNT, 0, 0, readback);
        if (!(readback > 0 && readback < 12))
            $fatal(1, "Countdown did not decrement, COUNT=%d", readback);
        idle_bus;
        wait_irq;
        expect_reg(COUNT, 0);
        expect_reg(STATUS, 1);
        expect_reg(CTRL, 4); // enable automatically cleared

        // Sticky status, IRQ mask/unmask, and W1C.
        write_reg(STATUS, 0, 0);
        expect_reg(STATUS, 1);
        write_reg(CTRL, 0, 0);
        expect_irq(0);
        expect_reg(STATUS, 1);
        write_reg(CTRL, 4, 0);
        expect_irq(1);
        write_reg(STATUS, 1, 0);
        expect_irq(0);
        expect_reg(STATUS, 0);

        // Periodic mode: countdown reloads and remains enabled.
        write_reg(LOAD, 3, 0);
        write_reg(CTRL, 7, 0);
        idle_bus;
        wait_irq;
        expect_reg(CTRL, 7);
        transfer(0, COUNT, 0, 0, readback);
        if (readback == 0 || readback > 3)
            $fatal(1, "Periodic COUNT out of range: %d", readback);
        write_reg(CTRL, 0, 0);
        write_reg(STATUS, 1, 0);
        expect_irq(0);
        expect_reg(STATUS, 0);

        // Zero load expires on the first enabled tick.
        write_reg(LOAD, 0, 0);
        write_reg(CTRL, 5, 0);
        idle_bus;
        wait_irq;
        expect_reg(COUNT, 0);
        expect_reg(STATUS, 1);
        idle_bus;

        // Reset clears registers and IRQ even after expiration.
        PRESETn = 0;
        repeat (2) @(negedge PCLK);
        PRESETn = 1;
        expect_reg(CTRL, 0);
        expect_reg(LOAD, 0);
        expect_reg(COUNT, 0);
        expect_reg(STATUS, 0);
        expect_irq(0);
        idle_bus;
        $display("ALL TESTS PASSED (%0d checks)", checks);
        $finish;
    end

    initial begin
        #10000;
        $fatal(1, "Simulation timeout");
    end
endmodule

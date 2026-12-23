`timescale 1ns/1ps

// APB3-style, 32-bit timer slave with zero extra wait states.
// PADDR is a byte offset within the peripheral.
module apb_timer (
    input  wire        PCLK,
    input  wire        PRESETn,
    input  wire        PSEL,
    input  wire        PENABLE,
    input  wire        PWRITE,
    input  wire [7:0]  PADDR,
    input  wire [31:0] PWDATA,
    output reg  [31:0] PRDATA,
    output wire        PREADY,
    output reg         PSLVERR,
    output wire        irq
);
    localparam CTRL   = 8'h00;
    localparam LOAD   = 8'h04;
    localparam COUNT  = 8'h08;
    localparam STATUS = 8'h0c;

    localparam IDLE = 1'b0, ACCESS = 1'b1;
    reg state;
    reg [7:0] addr_q;
    reg write_q;
    reg [31:0] data_q;

    // CTRL bits: [0] enable, [1] periodic, [2] interrupt enable.
    reg [2:0] control;
    reg [31:0] load_value;
    reg [31:0] count_value;
    reg expired;

    assign PREADY = (state == ACCESS) && PSEL && PENABLE;
    assign irq = expired && control[2];

    // Latch the request in SETUP and complete exactly once in ACCESS.
    always @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn) begin
            state   <= IDLE;
            addr_q  <= 8'b0;
            write_q <= 1'b0;
            data_q  <= 32'b0;
        end else begin
            case (state)
                IDLE: if (PSEL && !PENABLE) begin
                    addr_q  <= PADDR;
                    write_q <= PWRITE;
                    data_q  <= PWDATA;
                    state   <= ACCESS;
                end
                ACCESS: if (PREADY || !PSEL) state <= IDLE;
                default: state <= IDLE;
            endcase
        end
    end

    // Data/error are meaningful only during a completed APB access.
    always @(*) begin
        PRDATA = 32'b0;
        PSLVERR = 1'b0;
        if (PREADY) begin
            case (addr_q)
                CTRL:   if (!write_q) PRDATA = {29'b0, control};
                LOAD:   if (!write_q) PRDATA = load_value;
                COUNT:  if (write_q) PSLVERR = 1'b1;
                        else PRDATA = count_value;
                STATUS: if (!write_q) PRDATA = {31'b0, expired};
                default: PSLVERR = 1'b1; // includes misaligned addresses
            endcase
        end
    end

    wire valid_write = PREADY && write_q && !PSLVERR;
    wire write_ctrl = valid_write && addr_q == CTRL;
    wire write_load = valid_write && addr_q == LOAD;
    wire clear_status = valid_write && addr_q == STATUS && data_q[0];

    always @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn) begin
            control     <= 3'b0;
            load_value  <= 32'b0;
            count_value <= 32'b0;
            expired     <= 1'b0;
        end else begin
            if (write_load) load_value <= data_q;
            if (clear_status) expired <= 1'b0; // write-one-to-clear

            // A CTRL write takes priority over ticking: enable reloads
            // the countdown; disable pauses it. The status stays sticky.
            if (write_ctrl) begin
                control <= data_q[2:0];
                if (data_q[0]) count_value <= load_value;
            end else if (control[0]) begin
                if (count_value > 32'd1) begin
                    count_value <= count_value - 32'd1;
                end else begin
                    expired <= 1'b1; // expiration wins over simultaneous clear
                    if (control[1])
                        count_value <= load_value;
                    else begin
                        count_value <= 32'b0;
                        control[0] <= 1'b0; // one-shot automatic stop
                    end
                end
            end
        end
    end
endmodule

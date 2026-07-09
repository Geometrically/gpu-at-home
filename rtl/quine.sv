module quine
    import quine_pkg::*;
(
    input logic CLK100MHZ,
    output logic [3:0] VGA_R = 0,
    output logic [3:0] VGA_G = 0,
    output logic [3:0] VGA_B = 0,
    output logic VGA_HS = 1'b1,
    output logic VGA_VS = 1'b1
);

logic [1:0] count = '0;
wire clk_en = (count == 0);
always_ff @(posedge CLK100MHZ) count <= count + 1;

logic [$clog2(H_TOTAL):0] x = '0;
logic [$clog2(V_TOTAL):0] y = '0;

always_ff @(posedge CLK100MHZ) begin
    if (clk_en) begin
        if (x == H_TOTAL - 1) begin
            x <= '0;
            y <= (y == V_TOTAL - 1) ? '0 : y + 1;
        end else begin
            x <= x + 1;
        end
    end
end

wire active = (x < H_RES) && (y < V_RES);
// Raw values so they are 1-clock cycle delayed (memory read takes 1 clock cycle)
wire hs_raw = !(x >= 656 && x < 752);
wire vs_raw = !(y >= 490 && y < 492);

// Memory
logic [ADDR_WIDTH-1:0] raddr;
logic [DATA_WIDTH-1:0] rdata;

logic clr_we;
logic [ADDR_WIDTH-1:0] clr_waddr;

logic rend_we;
logic [ADDR_WIDTH-1:0] rend_waddr;
logic [DATA_WIDTH-1:0] rend_wdata;

wire rend_start = clk_en && (y == V_RES - 1) && (x == H_TOTAL - 1);

renderer rend (
    .clk(CLK100MHZ),
    .start(rend_start),
    .we(rend_we),
    .waddr(rend_waddr),
    .wdata(rend_wdata)
);

framebuf fb (
    .clk(CLK100MHZ),
    .we(clr_we || rend_we),
    .waddr(clr_we ? clr_waddr : rend_waddr),
    .wdata(clr_we ? 12'h000 : rend_wdata),
    .raddr(raddr),
    .rdata(rdata)
);

assign raddr = ADDR_WIDTH'(y * H_RES + x);

// Draw pixels
always_ff @(posedge CLK100MHZ) begin
    if (clk_en) begin
        {VGA_R, VGA_G, VGA_B} <= active ? rdata : 12'h000;
        VGA_HS <= hs_raw;
        VGA_VS <= vs_raw;

        clr_waddr <= raddr;
        clr_we <= active;
    end else begin
        clr_we <= 0;
    end
end

endmodule

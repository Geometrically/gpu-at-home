module framebuf
    import quine_pkg::*;
(
    input logic clk,
    input logic we,
    input logic [ADDR_WIDTH-1:0] waddr,
    input logic [DATA_WIDTH-1:0] wdata,
    input logic [ADDR_WIDTH-1:0] raddr,
    output logic [DATA_WIDTH-1:0] rdata
);
    // forces bram + vivado optimizer merging initial data
    (* ram_style = "block", cascade_height = 1 *)
    logic [DATA_WIDTH-1:0] mem [0:PIXELS-1];

    // relative to the build dir build/
    // initial $readmemh("../image_process/image.mem", mem);
    initial begin
        for (int i = 0; i < PIXELS; i++) begin
            mem[i] = '0;
        end
    end

    always_ff @(posedge clk) begin
        if (we) mem[waddr] <= wdata;
        rdata <= mem[raddr];
    end
endmodule

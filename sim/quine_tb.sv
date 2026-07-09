`timescale 1ns / 1ps

module quine_tb;
    logic clk = 1'b0;
    logic [3:0] vga_r, vga_g, vga_b;
    logic vga_hs, vga_vs;

    quine dut (
        .CLK100MHZ(clk),
        .VGA_R(vga_r),
        .VGA_G(vga_g),
        .VGA_B(vga_b),
        .VGA_HS(vga_hs),
        .VGA_VS(vga_vs)
    );

    always #5ns clk = ~clk;

    int unsigned fb_writes = 0;
    always @(posedge clk) if (dut.rend_we) fb_writes++;

    // Writes start @ y = 480 must finish by y=0 or writes get dropped
    int unsigned render_cycles = 0, dropped_writes = 0;
    logic was_rendering = 0;
    always @(posedge clk) begin
        was_rendering <= (dut.rend.state != 0);
        if (dut.rend.state != 0) render_cycles++;
        if (dut.rend_we && dut.clr_we) dropped_writes++;
        if (was_rendering && dut.rend.state == 0) begin
            $display("render done at scan line y=%0d (%0d cycles, %0d us); dropped writes so far: %0d",
                     dut.y, render_cycles, render_cycles / 100, dropped_writes);
            render_cycles = 0;
        end
    end

    // start angles
    initial begin
        int unsigned ax, ay;
        if ($value$plusargs("ang_x=%d", ax)) dut.rend.ang_x = 8'(ax);
        if ($value$plusargs("ang_y=%d", ay)) dut.rend.ang_y = 8'(ay);
    end

    initial begin
        $dumpfile("quine.fst");
        $dumpvars;
        // Two full frames: 800x525 pixel clocks per frame, 40ns per pixel at 25 MHz
        #(2 * 800 * 525 * 40ns);
        $display("framebuf writes over 2 frames: %0d", fb_writes);
        $finish;
    end
endmodule

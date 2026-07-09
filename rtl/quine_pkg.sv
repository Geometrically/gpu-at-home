package quine_pkg;
    localparam int H_RES = 640, H_TOTAL = 800;
    localparam int V_RES = 480, V_TOTAL = 525;

    localparam int PIXELS = H_RES * V_RES;
    localparam int DATA_WIDTH = 12; // RGB444
    localparam int ADDR_WIDTH = $clog2(PIXELS);
endpackage

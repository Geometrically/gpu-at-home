module renderer
    import quine_pkg::*;
(
    input logic clk,
    input logic start, // start at vblank
    output logic we,
    output logic [ADDR_WIDTH-1:0] waddr,
    output logic [DATA_WIDTH-1:0] wdata
);

typedef enum logic [3:0] {IDLE, UPDATE, LOOKUP, TRANSFORM_MATRIX, TRANSFORM_MATRIX2, PROJECT, PROJECT_LOOKUP, PROJECT_STORE, TRANSFORM_TRI, SETUP, RASTERIZE_SETUP, EDGE_INIT, RASTERIZE} state_t;
state_t state = IDLE;

localparam int CUBE_R = 90;  // half edge length, pixels
// near-vertex scale F/(D - R*sqrt(3)) must keep sy within V_RES/2, rasterizer has no clipping
localparam int CAMERA_D = 700;
localparam int FOCAL = 700;
localparam int SCREEN_CX = H_RES / 2, SCREEN_CY = V_RES / 2;

// sin rom = sin(2*pi*a/256) * 16383
logic signed [15:0] sin_rom [0:255];
initial for (int i = 0; i < 256; i++)
    sin_rom[i] = 16'($rtoi($sin(2.0 * 3.141592653589793 * i / 256.0) * 16383.0));

// rcp rom = FOCAL * 16384 / (CAMERA_D - z), indexed by z as 9-bit two's complement
logic signed [15:0] rcp_rom [0:511];
initial for (int i = 0; i < 512; i++)
    rcp_rom[i] = 16'($rtoi(FOCAL * 16384.0 / (CAMERA_D - (i < 256 ? i : i - 512))));

// All angle are out of 256, 256 = 2pi
logic [7:0] ang_x = '0, ang_y = '0;
logic signed [15:0] sin_x, cos_x, sin_y, cos_y;
logic signed [31:0] sxsy, sxcy, cxsy, cscy;  // sin_x*sin_y, sin_x*cos_y, cos_x*sin_y, cos_x*cos_y
// - x row: (cos_y, 0, sin_y)
//            ^ M00 ^M01 ^M02
// - y row: (sin_x·sin_y, cos_x, −sin_x·cosy)
//            ^M10       ^M11   ^M12
// - z row (-cos_x·sin_y, sin_x, cos_x·cos_y)
logic signed [8:0] m00, m02, m10, m11, m12, m20, m21, m22;

// 12 triangles x 3 vertex indices {a, b, c} [8:6]=a, [5:3]=b, [2:0]=c.
// counterclockwise viewed from outside the cube
localparam bit [8:0] TRIS [12] = '{
    {3'd4, 3'd6, 3'd7}, {3'd4, 3'd7, 3'd5}, // +X
    {3'd0, 3'd1, 3'd3}, {3'd0, 3'd3, 3'd2}, // -X
    {3'd2, 3'd3, 3'd7}, {3'd2, 3'd7, 3'd6}, // +Y
    {3'd0, 3'd4, 3'd5}, {3'd0, 3'd5, 3'd1}, // -Y
    {3'd1, 3'd5, 3'd7}, {3'd1, 3'd7, 3'd3}, // +Z
    {3'd0, 3'd2, 3'd6}, {3'd0, 3'd6, 3'd4}  // -Z
};
logic [3:0] tri_idx = 0;

// face colors same orders as triangles
localparam bit [11:0] PALETTE [6] = '{
    12'hF00, // +X red
    12'hF60, // -X orange
    12'hFFF, // +Y white
    12'hFF0, // -Y yellow
    12'h0C0, // +Z green
    12'h00F  // -Z blue
};

// triangle verts
logic signed [10:0] ax, ay, bx, by, cx, cy;
logic signed [19:0] areaP, areaQ;  // area = areaP - areaQ

// Vertex index bits {x,y,z} (1 = +R) pick add vs subtract of each m term
function automatic logic signed [8:0] vert_vx(input logic [2:0] v);
    return 9'((v[2] ? m00 : -m00) + (v[0] ? m02 : -m02));
endfunction
function automatic logic signed [8:0] vert_vy(input logic [2:0] v);
    return 9'((v[2] ? m10 : -m10) + (v[1] ? m11 : -m11) + (v[0] ? m12 : -m12));
endfunction
function automatic logic signed [8:0] vert_vz(input logic [2:0] v);
    return 9'((v[2] ? m20 : -m20) + (v[1] ? m21 : -m21) + (v[0] ? m22 : -m22));
endfunction

// projected screen coords per vertex: sx = CX + x'·F/(D − z')
logic [3:0] vert_idx = 0;
logic signed [8:0] vx, vy, vz;
logic signed [15:0] rcp; // F * 16384 / (D - z')
logic signed [10:0] vsx [8], vsy [8];

logic signed [10:0] drawX, startX, drawY, endX, endY;

// Edge functions are evaluated incrementally: edgeN(x,y) = eNdy*(y - vy) + eNdx*(x - vx),
// so a +1 x step adds eNdx and a +1 y step adds eNdy
logic signed [11:0] e0dx, e0dy, e1dx, e1dy, e2dx, e2dy;
logic signed [19:0] p0, q0, p1, q1, p2, q2;
logic signed [19:0] edge0, edge1, edge2; // at (drawX, drawY)
logic signed [19:0] edge0row, edge1row, edge2row; // at (startX, drawY)
logic [ADDR_WIDTH-1:0] waddr_row; // drawY * H_RES + startX

wire insideTriangle = (edge0 >= 0 && edge1 >= 0 && edge2 >= 0) || (edge0 <= 0 && edge1 <= 0 && edge2 <= 0);
assign we = (state == RASTERIZE) && insideTriangle;
logic was_inside;

always_ff @(posedge clk) begin
    case (state)
        IDLE: if (start) state <= UPDATE;
        UPDATE: begin
            ang_x <= ang_x + 8'd1;
            ang_y <= ang_y + 8'd2;
            state <= LOOKUP;
        end
        LOOKUP: begin
            sin_x <= sin_rom[ang_x];
            cos_x <= sin_rom[ang_x + 8'd64];// add pi/2
            sin_y <= sin_rom[ang_y];
            cos_y <= sin_rom[ang_y + 8'd64]; // add pi/2
            state <= TRANSFORM_MATRIX;
        end
        TRANSFORM_MATRIX: begin
            m00 <= (cos_y * CUBE_R + 32'sd8192) >>> 14;
            m02 <= (sin_y * CUBE_R + 32'sd8192) >>> 14;
            m11 <= (cos_x * CUBE_R + 32'sd8192) >>> 14;
            m21 <= (sin_x * CUBE_R + 32'sd8192) >>> 14;

            sxsy <= 32'(sin_x) * sin_y;
            sxcy <= 32'(sin_x) * cos_y;
            cxsy <= 32'(cos_x) * sin_y;
            cscy <= 32'(cos_x) * cos_y;
            state <= TRANSFORM_MATRIX2;
        end
        TRANSFORM_MATRIX2: begin
            m10 <= 9'((36'(sxsy) * CUBE_R + 36'sd134217728) >>> 28);
            m12 <= -9'((36'(sxcy) * CUBE_R + 36'sd134217728) >>> 28);
            m20 <= -9'((36'(cxsy) * CUBE_R + 36'sd134217728) >>> 28);
            m22 <= 9'((36'(cscy) * CUBE_R + 36'sd134217728) >>> 28);

            vert_idx <= 0;
            state <= PROJECT;
        end
        PROJECT: begin
            if (vert_idx == 8) begin
                tri_idx <= 0;
                state <= TRANSFORM_TRI;
            end else begin
                vx <= vert_vx(vert_idx[2:0]);
                vy <= vert_vy(vert_idx[2:0]);
                vz <= vert_vz(vert_idx[2:0]);
                state <= PROJECT_LOOKUP;
            end
        end
        PROJECT_LOOKUP: begin
            rcp <= rcp_rom[unsigned'(vz)];
            state <= PROJECT_STORE;
        end
        PROJECT_STORE: begin
            vsx[vert_idx[2:0]] <= 11'(SCREEN_CX + ((32'(vx) * rcp + 32'sd8192) >>> 14));
            vsy[vert_idx[2:0]] <= 11'(SCREEN_CY - ((32'(vy) * rcp + 32'sd8192) >>> 14));
            vert_idx <= vert_idx + 1;
            state <= PROJECT;
        end
        TRANSFORM_TRI: begin
            if (tri_idx == 12) begin
                // Done!
                state <= IDLE;
            end else begin
                ax <= vsx[TRIS[tri_idx][8:6]];
                ay <= vsy[TRIS[tri_idx][8:6]];
                bx <= vsx[TRIS[tri_idx][5:3]];
                by <= vsy[TRIS[tri_idx][5:3]];
                cx <= vsx[TRIS[tri_idx][2:0]];
                cy <= vsy[TRIS[tri_idx][2:0]];
                state <= SETUP;
            end
        end
        SETUP: begin
            areaP <= (bx - ax) * (cy - ay);
            areaQ <= (by - ay) * (cx - ax);

            e0dx <= ay - by;  e0dy <= bx - ax;
            e1dx <= by - cy;  e1dy <= cx - bx;
            e2dx <= cy - ay;  e2dy <= ax - cx;

            drawX <= ax < bx ? (ax < cx ? ax : cx) : (bx < cx ? bx : cx); // min(ax, bx, cx)
            startX <= ax < bx ? (ax < cx ? ax : cx) : (bx < cx ? bx : cx); // min(ax, bx, cx)
            endX <= ax > bx ? (ax > cx ? ax : cx) : (bx > cx ? bx : cx);  // max(ax, bx, cx)
            drawY <= ay < by ? (ay < cy ? ay : cy) : (by < cy ? by : cy);  // min(ay, by, cy)
            endY <= ay > by ? (ay > cy ? ay : cy) : (by > cy ? by : cy); // max(ay, by, cy)

            state <= RASTERIZE_SETUP;
        end
        RASTERIZE_SETUP: begin
            if (areaP >= areaQ) begin // same as area >= 0
                tri_idx <= tri_idx + 1;
                state <= TRANSFORM_TRI;
            end else begin
                p0 <= e0dy * (drawY - ay);  q0 <= e0dx * (drawX - ax);
                p1 <= e1dy * (drawY - by);  q1 <= e1dx * (drawX - bx);
                p2 <= e2dy * (drawY - cy);  q2 <= e2dx * (drawX - cx);

                waddr <= ADDR_WIDTH'(drawY * H_RES + drawX);
                waddr_row <= ADDR_WIDTH'(drawY * H_RES + drawX);

                wdata <= PALETTE[tri_idx[3:1]];
                was_inside <= 0;

                state <= EDGE_INIT;
            end
        end
        EDGE_INIT: begin
            edge0 <= p0 + q0;  edge0row <= p0 + q0;
            edge1 <= p1 + q1;  edge1row <= p1 + q1;
            edge2 <= p2 + q2;  edge2row <= p2 + q2;
            state <= RASTERIZE;
        end
        RASTERIZE: begin
            // skip if was inside triangle, triangle only has one edge to pass over (or if span is done)
            if (drawX == endX || (was_inside && !insideTriangle)) begin
                drawX <= startX;
                was_inside <= 0;

                edge0 <= edge0row + e0dy;  edge0row <= edge0row + e0dy;
                edge1 <= edge1row + e1dy;  edge1row <= edge1row + e1dy;
                edge2 <= edge2row + e2dy;  edge2row <= edge2row + e2dy;
                waddr <= waddr_row + ADDR_WIDTH'(H_RES);
                waddr_row <= waddr_row + ADDR_WIDTH'(H_RES);

                if (drawY == endY) begin
                    tri_idx <= tri_idx + 1;
                    state <= TRANSFORM_TRI;
                end else begin
                    drawY <= drawY + 1;
                end
            end else begin
                drawX <= drawX + 1;
                was_inside <= was_inside | insideTriangle;

                edge0 <= edge0 + e0dx;
                edge1 <= edge1 + e1dx;
                edge2 <= edge2 + e2dx;
                waddr <= waddr + 1;
            end
        end
    endcase
end

endmodule

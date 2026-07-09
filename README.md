# gpu-at-home

This is a project I made to test out display code on an FPGA. It displays a spinning 3D cube in full 3D space (no orthographic).

It draws everything during the vsync period of the FPGA, first calculating the rotation transformation matrix -> transforming vertices -> projecting onto screen space -> dividing into triangles -> rasterize triangles + draw to screen. The entire framebuffer fits in the BRAM of the FPGA.

FPGA used: Nexys A7-100T.

Run sim: `sim.bat`
Run build: `build.bat`
*vivado required to install!*

Also has some old code for drawing a static image (commented out in rtl/framebuf.sv)

Maybe will add some more stuff in the future (like ray tracing :D), so stay tuned

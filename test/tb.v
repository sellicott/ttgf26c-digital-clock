/* tb.v
 * Copyright (c) 2025 Samuel Ellicott
 * SPDX-License-Identifier: Apache-2.0
 *
 * Testbench for Tiny Tapeout digital clock project
 */

/* Set the timescale for a 1-unit delay to be a 1-clock delay at 100MHZ
 * Allow for 10GHz resolution for delays (0.01)
 */
`default_nettype none
`timescale 10ns / 100ps


// Assert helpers for ending the simulation early in failure
`define assert(signal, value) \
  if (signal !== value) begin \
    $display("ASSERTION FAILED in %m:\nEquality"); \
    $display("\t%d (expected) != %d (actual)", value, signal); \
    close(); \
  end

`define assert_cond(signal, cond, value) \
  if (!(signal cond value)) begin \
    $display("ASSERTION FAILED in %m:\nCondition:"); \
    $display("\n\texpected: %d\n\tactual: %d", value, signal); \
    close(); \
  end

/* This testbench just instantiates the module and makes some convenient wires
   that can be driven / tested by the cocotb test.py.
*/
module tb ();
  // cocotb interface signals
  reg test_done = 0;
  reg test_err  = 0; // asserted on failure

  // Watchdog Timer Interface
  reg  [15:0] wdt_limit_ns;
  reg  wdt_reset = 0;
  reg  wdt_run   = 0;

  wire [15:0] wdt_count_ns;
  wire [15:0] wdt_setpoint_ns;
  wire wdt_overflow;
  wire wdt_error;

  // global testbench signals
  localparam CLK_PERIOD    = 0.1;
  localparam TIMEOUT       = 500;

  // Dump the signals to a VCD file. You can view it with gtkwave or surfer.
  localparam STARTUP_DELAY = 5;
  initial begin
    $dumpfile("tb.fst");
    $dumpvars(0, tb);
    #STARTUP_DELAY
    init();

    reset_watchdog_ns(100);

    run_test();

    close();
  end

  // Wire up the inputs and outputs:
  reg clk;
  reg rst_n;
  reg ena;
  reg [7:0] ui_in;
  reg [7:0] uio_in;
  wire [7:0] uo_out;
  wire [7:0] uio_out;
  wire [7:0] uio_oe;

`ifdef GL_TEST
  wire VPWR = 1'b1;
  wire VGND = 1'b0;
`endif

  // Replace tt_um_example with your module name:
  tt_um_example user_project (
`ifdef GL_TEST
      .VPWR(VPWR),
      .VGND(VGND),
`endif
      .ui_in  (ui_in),    // Dedicated inputs
      .uo_out (uo_out),   // Dedicated outputs
      .uio_in (uio_in),   // IOs: Input path
      .uio_out(uio_out),  // IOs: Output path
      .uio_oe (uio_oe),   // IOs: Enable path (active high: 0=input, 1=output)
      .ena    (ena),      // enable - goes high when design is selected
      .clk    (clk),      // clock
      .rst_n  (rst_n)     // not reset
  );

  task clock_set_hours(input [4:0] hours_settime);
    begin : set_hours
      integer update_count;
      integer timeout;

      if (i_fast_set)
        timeout = TIMEOUT_SHORT;
      else
        timeout = TIMEOUT_LONG;

//      $display("Max Timeout: %d", timeout);

      i_set_hours = 1'h1;
      reset_timeout_counter();

      update_count = 0;
      while (clktime_hours < hours_settime
          && timeout_counter < timeout 
          && update_count < 30) begin

        @(posedge clk_set_stb);
//        $display("Current Set Time: %02d:%02d.%02d",
//                 clktime_hours,
//                 clktime_minutes,
//                 clktime_seconds);

        reset_timeout_counter();
        //repeat (6) @(posedge serial_load);
        repeat (150) @(posedge clk);  // this is because the gl simulation does weird things
        update_count = update_count + 1;
      end

      `assert_cond(update_count , <, 30);
      `assert_cond(timeout_counter, <, timeout);
      `assert(clktime_hours, hours_settime);
      @(posedge clk);
      run_timeout_counter = 1'h0;
      i_set_hours = 1'h0;
    end
  endtask

  task clock_set_minutes(input [5:0] minutes_settime);
    begin : set_minutes
      integer update_count;
      integer timeout;
      if (i_fast_set)
        timeout = TIMEOUT_SHORT;
      else
        timeout = TIMEOUT_LONG;

      i_set_minutes = 1'h1;
      reset_timeout_counter();

      update_count = 0;
      while (clktime_minutes != minutes_settime
          && timeout_counter <= timeout 
          && update_count < 70) begin

        @(posedge clk_set_stb);
        `assert_cond(timeout_counter, <, timeout);
//        $display("Current Set Time: %02d:%02d.%02d",
//                 clktime_hours,
//                 clktime_minutes,
//                 clktime_seconds);

        reset_timeout_counter();
        //repeat (6) @(posedge serial_load);
        repeat (150) @(posedge clk);  // this is because the gl simulation does weird things
        update_count = update_count + 1;
      end

      `assert_cond(update_count , <, 70);
      `assert_cond(timeout_counter, <, timeout);
      `assert(clktime_minutes, minutes_settime);
      @(posedge clk);
      run_timeout_counter = 1'h0;
      i_set_minutes = 1'h0;
    end
  endtask

  task clock_reset_seconds ();
    begin
      i_set_hours   = 1'h1;
      i_set_minutes = 1'h1;
      repeat(3) @(negedge clk_set_stb);
      `assert(clktime_seconds, 6'h0);
      @(posedge clk);
      i_set_hours   = 1'h0;
      i_set_minutes = 1'h0;
      run_timeout_counter = 1'h0;
    end
  endtask

  task run_test();
    begin: my_run_test
      integer update_count;
      // wait until the outputs are initilized
      reset_timeout_counter();
      repeat(5) @(posedge serial_load);
      i_fast_set = 1'h1;
      // set the hours and minutes
      $display("Set Hours");
      clock_set_hours(11);
      $display("Time Set: %02d:%02d.%02d", clktime_hours, clktime_minutes, clktime_seconds);

      $display("Set Minutes");
      clock_set_minutes(59);
      $display("Time Set: %02d:%02d.%02d", clktime_hours, clktime_minutes, clktime_seconds);

      $display("Reset Seconds");
      clock_reset_seconds();
      $display("Time Set: %02d:%02d.%02d", clktime_hours, clktime_minutes, clktime_seconds);

      // check that 12h mode is working
      $display("Check 12h Mode");
      i_12h_mode = 1'h1;
      i_fast_set = 1'h1;
      @(posedge clk_set_stb);
      clock_reset_seconds();
      $display("Time Set: %02d:%02d.%02d", clktime_hours, clktime_minutes, clktime_seconds);
      // we should be at 11:00:00
      `assert(clktime_hours, 5'd11); 
      `assert(clktime_minutes, 6'd59); 
      `assert(clktime_seconds, 6'd0); 
      @(posedge clk_set_stb);
      i_12h_mode = 1'h0;
      clock_reset_seconds();

      $display("Run Clock");
      repeat(61) @(posedge clk_1hz_stb);
      $display("Time Set: %02d:%02d.%02d", clktime_hours, clktime_minutes, clktime_seconds);

      // we should be at 12:00:00
      `assert(clktime_hours, 5'd12); 
      `assert(clktime_minutes, 6'd0); 
      `assert(clktime_seconds, 6'd0); 

      // check that 12h mode is working
      $display("Check 12h Mode");
      i_12h_mode = 1'h1;
      i_fast_set = 1'h1;
      @(posedge clk_set_stb);
      clock_reset_seconds();
      $display("Time Set: %02d:%02d.%02d", clktime_hours, clktime_minutes, clktime_seconds);
      // we should be at 11:00:00
      `assert(clktime_hours, 5'd12); 
      `assert(clktime_minutes, 6'd0); 
      `assert(clktime_seconds, 6'd0); 
      @(posedge clk_set_stb);
      i_12h_mode = 1'h0;
      clock_reset_seconds();

      // try rolling over the hours
      $display("Check 23->0 Rollover");
      $display("Set Hours");
      clock_set_hours(23);
      $display("Set Minutes");
      clock_set_minutes(59);
      $display("Reset Seconds");
      clock_reset_seconds();
      $display("Time Set: %02d:%02d.%02d", clktime_hours, clktime_minutes, clktime_seconds);

      // check that 12h mode is working
      $display("Check 12h Mode");
      i_12h_mode = 1'h1;
      i_fast_set = 1'h1;
      @(posedge clk_set_stb);
      clock_reset_seconds();
      $display("Time Set: %02d:%02d.%02d", clktime_hours, clktime_minutes, clktime_seconds);
      // we should be at 11:00:00
      `assert(clktime_hours, 5'd11); 
      `assert(clktime_minutes, 6'd59); 
      `assert(clktime_seconds, 6'd0); 
      @(posedge clk_set_stb);
      i_12h_mode = 1'h0;
      clock_reset_seconds();

      $display("Run Clock");
      repeat(61) @(posedge clk_1hz_stb);
      $display("Time Set: %02d:%02d.%02d", clktime_hours, clktime_minutes, clktime_seconds);

      // we should be at 00:00:00
      `assert(clktime_hours, 5'd0); 
      `assert(clktime_minutes, 6'd0); 
      `assert(clktime_seconds, 6'd0); 

      // check that 12h mode is working
      $display("Check 12h Mode");
      i_12h_mode = 1'h1;
      i_fast_set = 1'h1;
      @(posedge clk_set_stb);
      clock_reset_seconds();
      $display("Time Set: %02d:%02d.%02d", clktime_hours, clktime_minutes, clktime_seconds);
      // we should be at 12:00:00
      `assert(clktime_hours, 5'd12); 
      `assert(clktime_minutes, 6'd00); 
      `assert(clktime_seconds, 6'd0); 
      @(posedge clk_set_stb);
      i_12h_mode = 1'h0;
      clock_reset_seconds();

      // check the 12 to 1 rollover
      $display("Check 12->1 Rollover");
      $display("Set Minutes");
      clock_set_minutes(59);
      $display("Reset Seconds");
      clock_reset_seconds();
      $display("Time Set: %02d:%02d.%02d", clktime_hours, clktime_minutes, clktime_seconds);

      // check that 12h mode is working
      $display("Check 12h Mode");
      i_12h_mode = 1'h1;
      i_fast_set = 1'h1;
      @(posedge clk_set_stb);
      clock_reset_seconds();
      $display("Time Set: %02d:%02d.%02d", clktime_hours, clktime_minutes, clktime_seconds);
      // we should be at 12:00:00
      `assert(clktime_hours, 5'd12); 
      `assert(clktime_minutes, 6'd59); 
      `assert(clktime_seconds, 6'd0); 
      @(posedge clk_set_stb);
      i_12h_mode = 1'h0;
      clock_reset_seconds();

      $display("Run Clock");
      repeat(61) @(posedge clk_1hz_stb);
      $display("Time Set: %02d:%02d.%02d", clktime_hours, clktime_minutes, clktime_seconds);

      // we should be at 01:00:00
      `assert(clktime_hours, 5'd1); 
      `assert(clktime_minutes, 6'd0); 
      `assert(clktime_seconds, 6'd0); 

      // Try running through all the hours in 12h mode
      $display("Run hours set in 12h mode");
      i_set_hours = 1'h1;
      i_12h_mode  = 1'h1;
      reset_timeout_counter();

      update_count = 0;
      while (timeout_counter < TIMEOUT_SHORT
          && update_count < 24) begin

        @(posedge clk_set_stb);
        $display("Current Set Time: %02d:%02d.%02d",
                 clktime_hours,
                 clktime_minutes,
                 clktime_seconds);

        reset_timeout_counter();
        //repeat (6) @(posedge serial_load);
        repeat (150) @(posedge clk);  // this is because the gl simulation does weird things
        update_count = update_count + 1;
      end

      `assert_cond(timeout_counter, <, TIMEOUT_SHORT);
      @(posedge clk);
      run_timeout_counter = 1'h0;
      i_set_hours = 1'h0;
    end
  endtask

  task init();
    begin
      $display("Simulation Start");
      $display("Reset");

      repeat (2) @(posedge clk);
      rst_n = 1;
      $display("Run");
    end
  endtask

  task close();
    begin
      $display("Closing");
      test_done = 1'b1;
      repeat (10) @(posedge clk);
      $finish;
    end
  endtask

  function realtime time_diff (
    input realtime start_time,
    input realtime stop_time
  );
  begin
    time_diff = (stop_time - start_time)*10.0;
  end
  endfunction

  //-----------------------------Watchdog Timer Tasks----------------------- 
  
  watchdog_clock wdt_inst (
      .i_reset             (wdt_reset),
      .i_run               (wdt_run),
      .i_error_count_ns    (wdt_limit_ns),
      .o_watchdog_limit_ns (wdt_setpoint_ns),
      .o_watchdog_count_ns (wdt_count_ns),
      .o_overflow          (wdt_overflow),
      .o_error             (wdt_error)
  );

  task reset_watchdog_ns(
      input integer timeout_ns
  );
  begin
      wdt_limit_ns = timeout_ns;
      @(posedge clk);
      wdt_reset = 1'b1;
      @(posedge clk);
      wdt_reset = 1'b0;
  end
  endtask

  task start_watchdog();
      wdt_run = 1'b1;
  endtask

  task stop_watchdog();
      wdt_run = 1'b0;
  endtask

  always @(posedge wdt_overflow) begin : watchdog_overflow_stop
      $display("Watchdog Timer Overflow");
      close();
  end

  always @(posedge wdt_error) begin : watchdog_error_stop
      $display("Watchdog Timer Timeout Exceeded: %d (ns)", wdt_setpoint_ns);
      close();
  end

endmodule

module watchdog_clock (
    i_reset,
    i_run,
    i_error_count_ns,
    o_watchdog_limit_ns,
    o_watchdog_count_ns,
    o_overflow,
    o_error
);

// generate a 1GHZ watchdog clock
parameter WATCHDOG_CLK_PERIOD = 0.1;
parameter DEFAULT_COUNT_NS = 10;

input  wire i_reset;
input  wire i_run;
input  wire [15:0] i_error_count_ns;
output reg  [15:0] o_watchdog_limit_ns;
output reg  [15:0] o_watchdog_count_ns;
output reg         o_overflow;
output reg         o_error;

reg clk = 1'b0;

localparam MAX_COUNT = (1 << 16) -1;

// System Clock 
localparam CLK_HALF_PERIOD = WATCHDOG_CLK_PERIOD / 2;
always #(CLK_HALF_PERIOD) begin
    clk <= ~clk;
end

initial begin
    o_overflow <= 1'b0;
    o_error    <= 1'b0;
    o_watchdog_count_ns <= 16'd0;
    o_watchdog_limit_ns <= DEFAULT_COUNT_NS;
end

// On reset load the error count register
always @(posedge clk) begin
    if (i_reset) begin
        o_watchdog_limit_ns <= i_error_count_ns;
        o_overflow  <= 1'b0;
        o_error     <= 1'b0;
    end
    else if (i_run) begin
        o_overflow <= (o_watchdog_count_ns >= MAX_COUNT)
                   || o_overflow;

        o_error    <= (o_watchdog_count_ns >= o_watchdog_limit_ns)
                   || o_error;
    end
end

// Timeout Clock
always @(posedge clk) begin
    if (i_reset)
        o_watchdog_count_ns <= 16'd0;
    else if (i_run)
        o_watchdog_count_ns <= o_watchdog_count_ns + 1'd1;
end

endmodule

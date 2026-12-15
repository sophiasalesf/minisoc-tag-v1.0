import uvm_pkg::*;
`include "uvm_macros.svh"

import clock_agent_pkg::*;
import reset_agent_pkg::*;
import minisoc_env_pkg::*;
import minisoc_tests_pkg::*;

module top_tb;

  clock_if clk_if();
  reset_if rst_if();
  spi_if spi_vif();

  memory_data_if mem_vif();

  // Sinais internos ligados apenas para observacao do PLL.
  minisoc_pll_if pll_obs (
    .ref_clk(clk_if.clk),
    .sys_clk(dut.sys_clk),
    .locked(dut.pll_locked),
    .enabled(dut.spi_cfg_pll_enable),
    .div_sel(dut.spi_cfg_pll_div_sel)
  );

  // Observacao passiva do contexto de reset.
  minisoc_rst_if rst_probe (
    .rst_n(rst_if.rst_n),
    .sys_clk(dut.sys_clk),
    .sys_rst_n(dut.sys_rst_n),
    .locked(dut.pll_locked),
    .busy(dut.aes_busy_sys),
    .done_flag(dut.aes_done_sys),
    .error_flag(dut.aes_error_sys),
    .blocks_done(dut.aes_blocks_done_sys),
    .aes_state(dut.u_aes.state_q)
  );

  minisoc_top dut (
    .clk (clk_if.clk),
    .rst_n (rst_if.rst_n),

    .spi_sclk (spi_vif.sclk),
    .spi_cs_n (spi_vif.cs_n),
    .spi_mosi (spi_vif.mosi),
    .spi_miso (spi_vif.miso),

    .mem_clk (mem_vif.clk),
    .mem_i_data (mem_vif.i_data),
    .mem_i_wr_en (mem_vif.wr_en),
    .mem_i_addr (mem_vif.addr),
    .mem_o_data (mem_vif.o_data)
  );

  initial begin

    uvm_config_db #(virtual clock_if)::set(
      null,
      "uvm_test_top.env.clk_agent",
      "vif",
      clk_if
    );

    uvm_config_db #(virtual reset_if)::set(
      null,
      "uvm_test_top.env.rst_agent",
      "vif",
      rst_if
    );

    uvm_config_db #(virtual spi_if)::set(
      null,
      "uvm_test_top.env.spi_agt",
      "vif",
      spi_vif
    );

    uvm_config_db #(virtual memory_data_if)::set(
      null,
      "uvm_test_top.env.mem_agt",
      "vif",
      mem_vif
    );

    uvm_config_db #(virtual minisoc_pll_if)::set(
      null, "uvm_test_top", "pll_vif", pll_obs
    );

    uvm_config_db #(virtual minisoc_rst_if)::set(
      null, "uvm_test_top", "rst_obs", rst_probe
    );

    run_test();

  end

  initial begin
    if ($test$plusargs("ONDAS")) begin
      $dumpfile("captura.vcd");
      $dumpvars(1, top_tb.dut);
    end
  end

  `include "top_assertions.sv"

endmodule : top_tb
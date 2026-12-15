package minisoc_env_pkg;

  import uvm_pkg::*;
  `include "uvm_macros.svh"

  import clock_agent_pkg::*;
  import reset_agent_pkg::*;
  import spi_agent_pkg::*;
  import memory_data_agent_pkg::*;

  // Interface DPI-C do modelo de referencia AES
  import "DPI-C" function void c_aes_process(
    input  bit [127:0] key,
    input  bit [127:0] iv,
    input  bit [127:0] block_in,
    output bit [127:0] block_out,
    input  int mode,
    input  int is_decrypt
  );

  `include "minisoc_clock_checker.sv"
  `include "minisoc_reset_checker.sv"
  `include "minisoc_spi_checker.sv"
  `include "minisoc_memory_checker.sv"
  `include "minisoc_aes_coverage.sv"
  `include "minisoc_aes_scoreboard.sv"

  `include "minisoc_virtual_sequencer.sv"
  `include "minisoc_env.sv"

endpackage : minisoc_env_pkg
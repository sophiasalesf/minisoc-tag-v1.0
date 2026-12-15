`include "minisoc_pll_if.sv"

`include "minisoc_rst_if.sv"

package minisoc_tests_pkg;

  import uvm_pkg::*;
  `include "uvm_macros.svh"

  import clock_agent_pkg::*;
  import reset_agent_pkg::*;
  import spi_agent_pkg::*;
  import memory_data_agent_pkg::*;
  import minisoc_env_pkg::*;

  `include "minisoc_virtual_base_sequence.sv"
  `include "minisoc_spi_virtual_sequence.sv"
  `include "minisoc_memory_sequence.sv"
  `include "minisoc_aes_memory_sequence.sv"
  `include "minisoc_aes_virtual_sequence.sv"

  `include "minisoc_smoke_test.sv"
  `include "minisoc_spi_test.sv"
  `include "minisoc_memory_test.sv"
  `include "minisoc_aes_test.sv"
  `include "minisoc_mem_own_test.sv"
  
  `include "minisoc_pll_test.sv"

  `include "minisoc_rst_run_test.sv"

  `include "minisoc_random_test.sv"

  `include "minisoc_fsm_test.sv"

endpackage : minisoc_tests_pkg
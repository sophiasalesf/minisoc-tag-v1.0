// T-PLL / F02. Reutiliza clock, reset e SPI do ambiente existente.
class minisoc_pll_checker extends uvm_object;
  `uvm_object_utils(minisoc_pll_checker)

  virtual minisoc_pll_if vif;
  bit [7:0] seen;
  int unsigned errors;

  covergroup pll_cg with function sample(bit [1:0] sel, bit lock_value);
    option.per_instance = 1;
    divisor: coverpoint sel {
      bins div1 = {0}; bins div2 = {1}; bins div4 = {2}; bins div8 = {3};
    }
    lock_state: coverpoint lock_value { bins off_state = {0}; bins on_state = {1}; }
    div_lock: cross divisor, lock_state;
  endgroup

  function new(string name = "minisoc_pll_checker");
    super.new(name);
    pll_cg = new();
  endfunction

  function void fail(string msg);
    errors++;
    `uvm_error("CHK-06", msg)
  endfunction

  task check_state(bit [1:0] sel, bit active, bit [31:0] status, int cycles);
    int unsigned before_errors;
    longint unsigned initial_edges;
    time period_ps, expected_ps;
    before_errors = errors;
    expected_ps = 500 << sel;

    if (vif.div_sel !== sel || vif.enabled !== active)
      fail($sformatf("Configuracao incorreta: esperado sel=%b enable=%b, observado %b %b",
                     sel, active, vif.div_sel, vif.enabled));
    if (vif.locked !== active || status !== {31'b0, active})
      fail($sformatf("Lock esperado=%b interno=%b SYSTEM_STATUS=%08h",
                     active, vif.locked, status));

    if (active) begin
      // Limites da instancia RTL do minisoc_pll_mock v1.0.
      if (cycles < 8 || cycles > 31)
        fail($sformatf("Lock fora de 8..31 ciclos de referencia: %0d", cycles));
      repeat (8) begin
        vif.measure_period(period_ps);
        if (period_ps != expected_ps || vif.locked !== 1'b1)
          fail($sformatf("Divisor /%0d esperado=%0d ps medido=%0d ps lock=%b",
                         1 << sel, expected_ps, period_ps, vif.locked));
      end
      if (errors == before_errors)
        `uvm_info("CHK-06", $sformatf("Divisor /%0d lock=%0d ciclos periodo=%0d ps (8 medidas)",
                                    1 << sel, cycles, period_ps), UVM_LOW)
    end
    else begin
      initial_edges = vif.rises;
      repeat (32) begin
        @(negedge vif.ref_clk);
        #1ps;
        if (vif.locked !== 1'b0 || vif.sys_clk !== 1'b0 || vif.rises != initial_edges) begin
          fail("Clock ou lock ativo com PLL desligado");
          return;
        end
      end
      if (errors == before_errors)
        `uvm_info("CHK-06", $sformatf("Divisor /%0d desligado, clock bloqueado", 1 << sel), UVM_LOW)
    end
    if (errors == before_errors) begin
      pll_cg.sample(vif.div_sel, vif.locked);
      seen[{sel,active}] = 1;
    end
  endtask
endclass

class minisoc_pll_test extends minisoc_smoke_test;
  `uvm_component_utils(minisoc_pll_test)

  minisoc_pll_checker pll_check;
  spi_sequence wr;
  spi_read_sequence rd;

  function new(string name = "minisoc_pll_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    pll_check = minisoc_pll_checker::type_id::create("pll_check");
    if (!uvm_config_db #(virtual minisoc_pll_if)::get(this, "", "pll_vif", pll_check.vif))
      `uvm_fatal("T-PLL", "Interface de observacao do PLL ausente")
    wr = spi_sequence::type_id::create("wr");
    rd = spi_read_sequence::type_id::create("rd");
  endfunction

  task program_pll(bit [1:0] sel, bit active);
    wr.write_addr = 6'h0E;
    wr.write_data = {28'b0, sel, active, 1'b0};
    wr.start(env.spi_agt.sequencer);
  endtask

  task read_status(bit [1:0] sel, bit active, int cycles);
    rd.read_addr = 6'h0F;
    rd.start(env.spi_agt.sequencer);
    pll_check.check_state(sel, active, rd.received_data, cycles);
  endtask

  task exercise();
    int cycles;
    longint unsigned initial_early;
    initial_early = pll_check.vif.early_edges;
    for (int d = 0; d < 4; d++) begin
      program_pll(d[1:0], 0);
      read_status(d[1:0], 0, 0);
      fork
        pll_check.vif.measure_lock(cycles);
        program_pll(d[1:0], 1);
      join
      read_status(d[1:0], 1, cycles);
      // Desliga com o divisor atual antes de configurar o proximo.
      program_pll(d[1:0], 0);
      read_status(d[1:0], 0, 0);
    end
    if (pll_check.vif.early_edges != initial_early)
      pll_check.fail("Borda de sys_clk observada sem PLL_LOCKED");
    if (pll_check.seen != 8'hFF)
      pll_check.fail($sformatf("Combinacoes incompletas: %08b", pll_check.seen));
    `uvm_info("COV-05", $sformatf("Combinacoes validas=%0d/8 mask=%08b covergroup=%0.2f%%",
              $countones(pll_check.seen), pll_check.seen,
              pll_check.pll_cg.get_inst_coverage()), UVM_LOW)
    if (pll_check.errors == 0)
      `uvm_info("T-PLL", "PASS divisores /1 /2 /4 /8 e lock", UVM_LOW)
  endtask

  task run_phase(uvm_phase phase);
    phase.raise_objection(this);
    super.run_phase(phase);
    fork
      begin : bounded_test
        fork
          exercise();
          begin
            #1ms;
            `uvm_fatal("T-PLL", "Timeout de 1 ms aguardando SPI, lock ou sys_clk")
          end
        join_any
        disable fork;
      end
    join
    phase.drop_objection(this);
  endtask
endclass

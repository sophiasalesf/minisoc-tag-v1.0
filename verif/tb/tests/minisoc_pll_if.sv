// Observacao passiva. A interface nao dirige nenhum sinal do DUT.
interface minisoc_pll_if (
  input wire ref_clk, sys_clk, locked, enabled,
  input wire [1:0] div_sel
);
  timeunit 1ps;
  timeprecision 1ps;
  longint unsigned rises = 0;
  longint unsigned early_edges = 0;

  always @(posedge sys_clk) begin
    rises++;
    if (locked !== 1'b1) early_edges++;
  end

  // O SPI atualiza enabled por NBA. O PLL o amostra na borda seguinte.
  task automatic measure_lock(output int cycles);
    @(posedge enabled);
    @(posedge ref_clk);
    #1ps;
    cycles = 0;
    while (locked === 1'b0 && cycles < 32) begin
      @(posedge ref_clk);
      #1ps;
      cycles++;
    end
    if (locked !== 1'b1) cycles = -1;
  endtask

  task automatic measure_period(output time delta_ps);
    time t0;
    @(posedge sys_clk);
    t0 = $time;
    @(posedge sys_clk);
    delta_ps = $time - t0;
  endtask
endinterface

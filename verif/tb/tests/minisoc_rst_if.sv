// Observacao passiva dos dois dominios. O AES tem reset sincrono.
interface minisoc_rst_if (
  input wire rst_n, sys_clk, sys_rst_n, locked, busy, done_flag, error_flag,
  input wire [8:0] blocks_done,
  input wire [4:0] aes_state
);
  timeunit 1ps;
  timeprecision 1ps;
  int unsigned pulses = 0;
  logic was_busy, was_ready, was_locked;
  logic [8:0] previous_blocks;

  // Amostra na borda de assert, antes da atualizacao dos registradores por NBA.
  always @(negedge rst_n) begin
    pulses++;
    was_busy = busy;
    was_ready = sys_rst_n;
    was_locked = locked;
    previous_blocks = blocks_done;
  end
  // ST_DONE dura um ciclo. Distingue uma nova rejeicao de status antigo.
  int unsigned done_entries;
  always @(negedge sys_clk)
    if (sys_rst_n && aes_state === 5'd15) done_entries++;
endinterface

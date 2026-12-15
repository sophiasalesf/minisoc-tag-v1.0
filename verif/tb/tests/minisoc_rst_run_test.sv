// T-RST-RUN: reset inicial, ocioso e durante AES, seguido de recuperacao.
// Reutiliza os auxiliares SPI, os agentes e o modelo de referencia existentes.
class minisoc_rst_run_sequence extends minisoc_aes_virtual_sequence;
  `uvm_object_utils(minisoc_rst_run_sequence)
  virtual minisoc_rst_if obs;
  bit recovery;
  bit [2:0] seen;

  covergroup reset_cg with function sample(int ctx);
    option.per_instance = 1;
    reset_context: coverpoint ctx {
      bins startup = {0};
      bins idle_reset = {1};
      bins active_reset = {2};
    }
  endgroup

  function new(string name = "minisoc_rst_run_sequence");
    super.new(name);
    reset_cg = new();
  endfunction

  task expect_reg(bit [5:0] addr, bit [31:0] expected);
    bit [31:0] data;
    spi_read(addr, data);
    if (data !== expected)
      `uvm_fatal("RST_REG", $sformatf("addr=%02h esperado=%08h recebido=%08h", addr, expected, data))
  endtask

  task pulse(int ctx);
    int unsigned prior_count;
    prior_count = obs.pulses;
    rst_seq.start(p_sequencer.rst_seqr);
    if (obs.rst_n !== 1'b1 || obs.locked !== 1'b0 || obs.sys_rst_n !== 1'b0)
      `uvm_fatal("RST_RUN", "Reset externo, PLL ou reset interno incorreto apos o pulso")
    // O driver ja inicia rst_n em zero. O monitor confirma a duracao inicial.
    if (ctx != 0) begin
      if (obs.pulses != prior_count+1 || obs.was_ready !== 1'b1 ||
          obs.was_locked !== 1'b1 || obs.was_busy !== (ctx == 2))
        `uvm_fatal("RST_RUN", "Contexto do reset nao confirmado na borda de rst_n")
      if (ctx == 2 && ($isunknown(obs.previous_blocks) ||
                       obs.previous_blocks < 2 || obs.previous_blocks >= 16))
        `uvm_fatal("RST_RUN", "Operacao nao estava parcialmente concluida")
      `uvm_info("RST_RUN", $sformatf("Antes do reset: BUSY=%b BLOCKS_DONE=%0d",
                obs.was_busy, obs.previous_blocks), UVM_LOW)
    end
    expect_reg(6'h0E, 32'hC);
    expect_reg(6'h0F, 0);
    expect_reg(6'h0C, 0);
    expect_reg(6'h0B, 0);
    expect_reg(6'h0A, 1);
    for (int a=0; a<10; a++) expect_reg(a[5:0], 0);
    seen[ctx] = 1;
    reset_cg.sample(ctx);
    `uvm_info("RST_RUN", $sformatf("Reset contexto=%0d e valores SPI confirmados", ctx), UVM_LOW)
  endtask

  task restart_pll();
    spi_write(6'h0E, 32'hE);
    wait_pll_locked();
    // Com sys_clk ativo, os tres ciclos do reset interno ja puderam ocorrer.
    repeat (4) @(negedge obs.sys_clk);
    if ({obs.locked,obs.sys_rst_n,obs.busy,obs.done_flag,obs.error_flag,obs.blocks_done}
        !== {2'b11,12'b0})
      `uvm_fatal("RST_RUN", "Estado residual do AES apos retorno de sys_clk")
    expect_reg(6'h0C, 0);
    `uvm_info("RST_RUN", "PLL com lock, dominio liberado, AES ocioso e sem estado pendente", UVM_LOW)
  endtask

  task launch(int unsigned count, bit [127:0] aes_key, bit [127:0] data0);
    // A RAM nao e apagada pelo reset. Reescreve a faixa que sera processada.
    mem_seq.write_enable = 1;
    for (int b=0; b<count; b++) begin
      mem_seq.block_index = b[7:0];
      mem_seq.block_data = data0 ^ {16{b[7:0]}};
      mem_seq.start(p_sequencer.mem_seqr);
    end
    for (int i=0; i<4; i++) spi_write(i[5:0], aes_key[127-32*i -: 32]);
    for (int i=0; i<4; i++) spi_write(6'h04+i[5:0], iv[127-32*i -: 32]);
    spi_write(6'h0A, count);
    spi_write(6'h0E, 32'hF);
    spi_write(6'h0B, 32'h5); // CBC Encrypt, START
  endtask

  virtual task body();
    spi_write_seq = spi_sequence::type_id::create("spi_write_seq");
    spi_read_seq = spi_read_sequence::type_id::create("spi_read_seq");
    mem_seq = minisoc_aes_memory_sequence::type_id::create("mem_seq");
    if (!recovery) begin
      clk_seq = clock_sequence::type_id::create("clk_seq");
      rst_seq = reset_sequence::type_id::create("rst_seq");
      clk_seq.start(p_sequencer.clk_seqr);
      pulse(0);
      restart_pll();
      spi_write(6'h08, 32'h12345678);
      spi_write(6'h09, 32'hDEADBEEF);
      expect_reg(6'h09, 32'hDEADBEEF);
      @(negedge obs.sys_clk);
      #50ps;
      pulse(1);
      restart_pll();
      launch(16, ~key, ~plaintext);
      // Espera progresso real, sem depender do tempo de uma leitura SPI.
      wait (obs.busy === 1'b1 && obs.blocks_done >= 2 && obs.blocks_done < 16);
      @(negedge obs.sys_clk);
      #50ps;
      pulse(2);
    end
    else begin
      // Nao aplicar outro reset antes de verificar a recuperacao.
      restart_pll();
      blocks = 2;
      launch(blocks, key, plaintext);
      wait_aes_done();
      spi_write(6'h0E, 32'hE);
      mem_seq.write_enable = 0;
      for (int b=0; b<blocks; b++) begin
        mem_seq.block_index = b[7:0];
        mem_seq.start(p_sequencer.mem_seqr);
      end
    end
  endtask
endclass

class minisoc_rst_run_test extends minisoc_aes_test;
  `uvm_component_utils(minisoc_rst_run_test)
  function new(string name = "minisoc_rst_run_test", uvm_component parent = null);
    super.new(name,parent);
  endfunction

  task exercise();
    minisoc_rst_run_sequence seq;
    seq = minisoc_rst_run_sequence::type_id::create("seq");
    if (!uvm_config_db #(virtual minisoc_rst_if)::get(this,"","rst_obs",seq.obs))
      `uvm_fatal("RST_RUN","Interface de observacao ausente")
    if (env.aes_scoreboard == null)
      `uvm_fatal("RST_RUN","Scoreboard AES ausente")
    seq.start(env.virtual_sequencer);
    if (env.reset_checker.sample_count != 3 || seq.seen != 3'b111)
      `uvm_fatal("RST_RUN","O monitor deve confirmar tres pulsos")
    // O scoreboard existente valida uma operacao completa por check_phase.
    // Descarta apenas o historico anterior a recuperacao, ja verificado acima.
    env.aes_scoreboard.spi_fifo.flush();
    env.aes_scoreboard.mem_fifo.flush();
    env.aes_scoreboard.requested_mode = 1;
    env.aes_scoreboard.requested_decrypt = 0;
    env.aes_scoreboard.requested_blocks = 2;
    env.memory_checker.aes_words = 8;
    seq.recovery = 1;
    seq.start(env.virtual_sequencer);
    if (env.reset_checker.sample_count != 3)
      `uvm_fatal("RST_RUN","Reset inesperado na recuperacao")
    `uvm_info("COV-01", $sformatf("Contextos=3/3 mask=%03b covergroup=%0.2f%%",
               seq.seen, seq.reset_cg.get_inst_coverage()), UVM_LOW)
    `uvm_info("RST_RUN","Recuperacao executada sem reset adicional. Conferir AES_SB.", UVM_LOW)
  endtask

  virtual task run_phase(uvm_phase phase);
    phase.raise_objection(this);
    fork
      begin
        fork
          exercise();
          begin
            #2ms;
            `uvm_fatal("RST_RUN","Timeout aguardando reset, clock, BUSY ou recuperacao")
          end
        join_any
        disable fork;
      end
    join
    phase.drop_objection(this);
  endtask
endclass

// Explora transicoes por interfaces normais, sem forcar estado do DUT.
class minisoc_fsm_sequence extends minisoc_rst_run_sequence;
  `uvm_object_utils(minisoc_fsm_sequence)
  bit second_key;
  function new(string name="minisoc_fsm_sequence");
    super.new(name);
  endfunction

  task reject_cfg(int count, int md);
    int unsigned completions_before;
    completions_before = obs.done_entries;
    spi_write(6'h0A, count);
    spi_write(6'h0B, (md << 2) | 1);
    expect_reg(6'h0C, 32'h6); // DONE e ERROR, sem BUSY nem blocos
    // DONE e ERROR sao persistentes. Exigir nova entrada em ST_DONE.
    if (obs.done_entries != completions_before + 1)
      `uvm_fatal("FSM_CFG","Status antigo ou conclusao repetida")
    `uvm_info("FSM_CFG",$sformatf("Rejeitado modo=%0d blocos=%0d",md,count),UVM_LOW)
  endtask

  task interrupt_at(int target);
    // O driver SPI ainda aguarda o fim do frame quando o AES inicia.
    fork
      launch(1, key, plaintext);
      begin
        do @(negedge obs.sys_clk);
        while (obs.aes_state !== target[4:0]);
        // Aguardar a expansao de chave dentro de ST_AES_WAIT.
        if (target == 10) repeat (3) @(negedge obs.sys_clk);
        #50ps;
        if (obs.aes_state !== target[4:0] || obs.busy !== 1'b1)
          `uvm_fatal("FSM_RST","Estado alvo perdido antes do reset")
        rst_seq.start(p_sequencer.rst_seqr);
        if (obs.was_busy !== 1'b1 || obs.sys_rst_n !== 1'b0 || obs.locked !== 1'b0)
          `uvm_fatal("FSM_RST","Interrupcao nao confirmada")
      end
    join
    restart_pll();
    if (obs.aes_state !== 5'd0)
      `uvm_fatal("FSM_RST","AES nao retornou a ST_IDLE")
    `uvm_info("FSM_RST",$sformatf("Estado %0d interrompido e recuperado",target),UVM_LOW)
  endtask

  virtual task body();
    if (recovery) begin
      blocks = 2;
      launch(blocks, second_key ? ~key : key, plaintext);
      wait_aes_done();
      spi_write(6'h0E,32'hE);
      mem_seq.write_enable = 0;
      for (int b=0;b<blocks;b++) begin
        mem_seq.block_index = b;
        mem_seq.start(p_sequencer.mem_seqr);
      end
      return;
    end
    clk_seq = clock_sequence::type_id::create("clk_seq");
    rst_seq = reset_sequence::type_id::create("rst_seq");
    spi_write_seq = spi_sequence::type_id::create("spi_write_seq");
    spi_read_seq = spi_read_sequence::type_id::create("spi_read_seq");
    mem_seq = minisoc_aes_memory_sequence::type_id::create("mem_seq");
    clk_seq.start(p_sequencer.clk_seqr);
    rst_seq.start(p_sequencer.rst_seqr);
    restart_pll();
    // ST_RD0_REQ ate ST_WR3 na codificacao da versao 1.0.
    for (int t=1;t<=14;t++) interrupt_at(t);
    spi_write(6'h0E,32'hF);
    reject_cfg(0,0);
    reject_cfg(257,0);
    reject_cfg(1,6);
    reject_cfg(1,7);
    spi_write(6'h0E,32'hE);
  endtask
endclass

class minisoc_fsm_test extends minisoc_aes_test;
  `uvm_component_utils(minisoc_fsm_test)
  function new(string name="minisoc_fsm_test",uvm_component parent=null);
    super.new(name,parent);
  endfunction

  task exercise_fsm();
    minisoc_fsm_sequence seq;
    seq = minisoc_fsm_sequence::type_id::create("seq");
    if (!uvm_config_db #(virtual minisoc_rst_if)::get(this,"","rst_obs",seq.obs))
      `uvm_fatal("FSM","Falta interface de observacao")
    seq.start(env.virtual_sequencer);
    // As interrupcoes e rejeicoes acima nao geram blocos para o modelo.
    env.aes_scoreboard.spi_fifo.flush();
    env.aes_scoreboard.mem_fifo.flush();
    env.aes_scoreboard.requested_mode = 1;
    env.aes_scoreboard.requested_blocks = 2;
    env.memory_checker.aes_words = 8;
    seq.recovery = 1;
    for (int i=0;i<2;i++) begin
      seq.second_key = (i==1);
      seq.start(env.virtual_sequencer);
      env.aes_scoreboard.check_operation();
      if (env.aes_scoreboard.passed_ops != i+1)
        `uvm_fatal("FSM","Comparacao CBC ausente")
    end
    if (env.reset_checker.sample_count != 15)
      `uvm_fatal("FSM","Contagem de resets incorreta")
    `uvm_info("FSM","PASS 14 interrupcoes, 4 rejeicoes, 2 chaves sem reset intermediario",UVM_LOW)
  endtask

  task run_phase(uvm_phase phase);
    phase.raise_objection(this);
    fork
      begin
        fork
          exercise_fsm();
          begin
            #4ms;
            `uvm_fatal("FSM","Timeout no teste dirigido")
          end
        join_any
        disable fork;
      end
    join
    phase.drop_objection(this);
  endtask
endclass

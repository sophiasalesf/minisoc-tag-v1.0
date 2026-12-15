// Incluido no escopo de top_tb. Somente observacao.
int unsigned reset_samples, ram_reads, ram_writes, releases;
int unsigned locked_edges;

// A-01. O dominio AES pode estar sem clock. Verificar o reset do
// dominio e o bloqueio do START, sem exigir limpeza assincrona do datapath.
always @(negedge dut.clk) begin
  #1ps; // Aguarda estabilizacao dos sinais apos a borda
  if (dut.rst_n === 1'b0) begin
    reset_samples++;
    a01_reset: assert ({dut.sys_rst_n,dut.pll_locked,dut.aes_cfg_start_sys} === 3'b000)
      else `uvm_error("A-01","Dominio liberado, lock ou START durante reset")
  end
end

// A-02. Conferir as entradas e o resultado apos a atualizacao sincrona.
// A porta externa fica isolada quando o AES controla a RAM.
always @(posedge dut.mem_clk) begin : check_external_port
  logic [9:0] addr;
  logic [31:0] data_in, prev_out, prev_word;
  logic wr;
  if (dut.rst_n === 1'b1) begin
    addr = dut.mem_i_addr;
    wr = dut.mem_i_wr_en;
    data_in = dut.mem_i_data;
    prev_out = dut.mem_o_data;
    a02_input: assert (!$isunknown({dut.spi_cfg_mem_sel_aes,addr,wr}) &&
                       (!wr || !$isunknown(data_in)))
      else `uvm_error("A-02","Comando de memoria indefinido")
    if (dut.spi_cfg_mem_sel_aes === 1'b0) begin
      prev_word = dut.u_memory.memory[addr];
      #1ps;
      if (wr) begin
        ram_writes++;
        a02_write: assert (dut.u_memory.memory[addr] === data_in &&
                           dut.mem_o_data === prev_out)
          else `uvm_error("A-02","Escrita ou retencao da saida incorreta")
      end else begin
        ram_reads++;
        a02_read: assert (dut.mem_o_data === prev_word &&
                          dut.u_memory.memory[addr] === prev_word)
          else `uvm_error("A-02","Leitura sincrona incorreta ou alterou a RAM")
      end
    end else begin
      #1ps;
      a02_hold: assert (dut.mem_o_data === prev_out)
        else `uvm_error("A-02","Saida externa alterada sob posse do AES")
    end
  end
end

// A-03. Contagem independente das bordas apos lock. O clock pode parar.
always @(posedge dut.sys_clk or negedge dut.rst_n or negedge dut.pll_locked) begin
  if (!dut.rst_n || !dut.pll_locked) locked_edges = 0;
  else if (locked_edges < 3) locked_edges++;
end
always @(posedge dut.sys_rst_n) begin
  releases++;
  a03_release: assert (dut.rst_n === 1'b1 && dut.pll_locked === 1'b1 && locked_edges == 3)
    else `uvm_error("A-03","Liberacao antes de lock e tres bordas de sys_clk")
end

final begin
  $display("[ASSERT_AMOSTRAS] reset=%0d leituras=%0d escritas=%0d liberacoes=%0d",
           reset_samples,ram_reads,ram_writes,releases);
end

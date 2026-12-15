// Verificacao de 1 a 256 blocos AES-128 apos reset, nos seis modos.
// Instanciar somente no teste AES. Cada FIFO preserva a ordem da sua interface.
class minisoc_aes_scoreboard extends uvm_scoreboard;

  `uvm_component_utils(minisoc_aes_scoreboard)

  uvm_tlm_analysis_fifo #(spi_item) spi_fifo;
  uvm_tlm_analysis_fifo #(memory_data_item) mem_fifo;

  // O teste informa a intencao. O modelo usa os dados observados no SPI.
  minisoc_aes_coverage cov;
  int unsigned passed_ops;
  bit shuffled_writes;
  bit [2:0] requested_mode;
  bit requested_decrypt;
  int unsigned requested_blocks = 1;

  function new(string name = "minisoc_aes_scoreboard",
               uvm_component parent = null);
    super.new(name, parent);
    cov = new();
    spi_fifo = new("spi_fifo", this);
    mem_fifo = new("mem_fifo", this);
  endfunction

  function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    if (passed_ops == 0)
      check_operation();
    else if (spi_fifo.used() || mem_fifo.used())
      `uvm_error("AES_SB","Transacoes apos a ultima comparacao")
  endfunction

  // Uma chamada por operacao. O teste dirigido continua usando check_phase.
  function void check_operation();
    bit [1023:0] written;
    bit configured;
    spi_item s;
    memory_data_item m;
    bit [127:0] key, input_block, expected;
    bit [127:0] inputs_by_block [0:255];
    bit [127:0] chain_value, model_iv;
    int unsigned failures;
    bit decrypt;
    bit [2:0] mode;
    bit [127:0] iv;
    bit [63:0] counter;
    bit [3:0] iv_seen;
    bit [1:0] counter_seen;
    string names [0:5] = '{"ECB", "CBC", "PCBC", "CFB", "OFB", "CTR"};
    logic [127:0] observed;
    bit [3:0] key_seen;
    bit [8:0] num_blocks;
    bit [3:0] system_control;
    bit started, status_pending, completed;
    bit [5:0] pending_addr;

    while (spi_fifo.try_get(s)) begin
      if (s.nbits != 40) begin
        `uvm_error("AES_SB", "Frame SPI incompleto no teste AES")
        return;
      end

      // A resposta MISO pertence ao pedido do frame anterior.
      if (status_pending && pending_addr == 6'h0C && !started &&
          configured && s.read_data == 0)
        cov.spi_cg.sample(mode, decrypt, 0);
      if (status_pending && pending_addr == 6'h0C && started) begin
        if (s.read_data[2]) begin
          `uvm_error("AES_SB", "AES_STATUS indicou ERROR")
          return;
        end
        if (s.read_data[1] && !s.read_data[0] && s.read_data[11:3] == num_blocks) begin
          completed = 1;
          cov.spi_cg.sample(mode, decrypt, 1);
        end
      end
      status_pending = s.rwb && s.addr != 6'h3F;
      pending_addr = s.addr;
      if (s.rwb) continue;

      if (s.addr == 6'h0E)
        system_control = s.data[3:0];

      if (!started && s.addr <= 6'h03) begin
        key[127 - 32*s.addr -: 32] = s.data;
        key_seen[s.addr] = 1;
      end

      if (!started && s.addr >= 6'h04 && s.addr <= 6'h07) begin
        iv[127 - 32*s.addr[1:0] -: 32] = s.data;
        iv_seen[s.addr[1:0]] = 1;
      end

      if (!started && (s.addr == 6'h08 || s.addr == 6'h09)) begin
        counter[63 - 32*s.addr[0] -: 32] = s.data;
        counter_seen[s.addr[0]] = 1;
      end

      if (!started && s.addr == 6'h0A)
        num_blocks = s.data[8:0];

      if (s.addr == 6'h0B && !s.data[0] && !started) begin
        mode = s.data[4:2];
        decrypt = s.data[1];
        configured = 1;
      end

      // Identifica a operacao pelo registrador AES_CONTROL
      if (s.addr == 6'h0B && s.data[0]) begin

        mode = s.data[4:2];
        decrypt = s.data[1];
        if (mode != requested_mode || decrypt != requested_decrypt) begin
          `uvm_error("AES_SB", "MODE ou DECRYPT diferente do solicitado pelo teste")
          return;
        end

        if (started || mode > 5 || num_blocks != requested_blocks ||
            num_blocks == 0 || num_blocks > 256 ||
            (mode != 0 && iv_seen != 4'hF) ||
            (mode == 5 && counter_seen != 2'b11) ||
            key_seen != 4'hF || system_control[1:0] != 2'b11) begin

          `uvm_error("AES_SB", "START repetido ou configuracao AES invalida")
          return;

        end

        started = 1;

      end

    end

    if (!started || !completed || system_control[0]) begin
      `uvm_error("AES_SB", "Faltou START, conclusao dos blocos ou devolucao da RAM")
      return;
    end

    // Cada bloco ocupa quatro palavras. Nao usar 10 bits para o total de 1024.
    for (int a = 0; a < 4*num_blocks; a++) begin
      if (!mem_fifo.try_get(m)) begin
        `uvm_error("AES_SB", $sformatf("Faltou escrita no endereco %0d", a))
        return;
      end
      if (!m.wr_en || m.addr >= 4*num_blocks || written[m.addr] ||
          (!shuffled_writes && m.addr != a)) begin
        `uvm_error("AES_SB", $sformatf("Escrita invalida ou repetida no acesso %0d, addr=%0d wr=%b", a,m.addr,m.wr_en))
        return;
      end
      written[m.addr] = 1;
      inputs_by_block[m.addr/4][127 - 32*(m.addr%4) -: 32] = m.data;
      cov.mem_cg.sample(m.wr_en, m.addr);
    end

    chain_value = iv;
    failures = 0;
    for (int b = 0; b < num_blocks; b++) begin
      for (int w = 0; w < 4; w++) begin
        if (!mem_fifo.try_get(m)) begin
          `uvm_error("AES_SB", $sformatf("Faltou leitura no endereco %0d", 4*b+w))
          return;
        end
        if (m.wr_en || m.addr != 4*b+w) begin
          `uvm_error("AES_SB", $sformatf("Esperava leitura em %0d, addr=%0d wr=%b", 4*b+w,m.addr,m.wr_en))
          return;
        end
        if ($isunknown(m.read_data)) begin
          `uvm_error("AES_SB","Valor desconhecido na leitura de memoria")
          return;
        end
        cov.mem_cg.sample(m.wr_en, m.addr);
        observed[127 - 32*w -: 32] = m.read_data;
      end

      input_block = inputs_by_block[b];
      cov.aes_cg.sample(mode, decrypt, num_blocks, cov.classify(key), cov.classify(input_block));
      model_iv = (mode == 5) ? (iv ^ {64'b0, counter}) : chain_value;
      c_aes_process(key, model_iv, input_block, expected, mode, decrypt);

      if (observed !== expected) begin
        failures++;
        `uvm_error("AES_SB", $sformatf(
          "FAIL %s %s bloco=%0d entrada=%032h esperado=%032h recebido=%032h",
          names[mode], decrypt ? "Decrypt" : "Encrypt", b, input_block, expected, observed))
      end
      else if (b < 2 || b == num_blocks-1) begin
        `uvm_info("AES_BLOCK", $sformatf(
          "bloco=%0d entrada=%032h esperado=%032h recebido=%032h",
          b, input_block, expected, observed), UVM_LOW)
      end

      // A realimentacao usa apenas o modelo e as entradas, nunca a saida do DUT.
      case (mode)
        1, 3: chain_value = decrypt ? input_block : expected; // CBC e CFB
        2:    chain_value = input_block ^ expected;           // PCBC
        4:    chain_value = input_block ^ expected;           // OFB: recupera o fluxo
        5:    counter = counter + 64'd1;                      // CTR
        default: chain_value = '0;                            // ECB
      endcase
    end

    if (mem_fifo.used() != 0) begin
      `uvm_error("AES_SB", "Acessos extras a memoria no teste AES")
      return;
    end

    if (failures == 0) begin
      passed_ops++;
      `uvm_info("AES_SB", $sformatf(
        "PASS %s %s blocos=%0d", names[mode], decrypt ? "Decrypt" : "Encrypt",
        num_blocks), UVM_LOW)
    end
  endfunction

endclass : minisoc_aes_scoreboard

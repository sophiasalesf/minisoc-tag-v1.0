// Teste dirigido de um bloco AES-128 apos reset, nos seis modos.
// Instanciar somente no teste AES. Cada FIFO preserva a ordem da sua interface.
class minisoc_aes_scoreboard extends uvm_scoreboard;

  `uvm_component_utils(minisoc_aes_scoreboard)

  uvm_tlm_analysis_fifo #(spi_item) spi_fifo;
  uvm_tlm_analysis_fifo #(memory_data_item) mem_fifo;

  // O teste informa a intencao. O modelo usa os dados observados no SPI.
  bit [2:0] requested_mode;
  bit requested_decrypt;

  function new(string name = "minisoc_aes_scoreboard",
               uvm_component parent = null);
    super.new(name, parent);
    spi_fifo = new("spi_fifo", this);
    mem_fifo = new("mem_fifo", this);
  endfunction

  // A sequencia termina antes desta fase. try_get nao bloqueia se faltar um item.
  function void check_phase(uvm_phase phase);
    spi_item s;
    memory_data_item m;
    bit [127:0] key, input_block, expected;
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

    super.check_phase(phase);

    while (spi_fifo.try_get(s)) begin
      if (s.nbits != 40) begin
        `uvm_error("AES_SB", "Frame SPI incompleto no teste AES")
        return;
      end

      // A resposta MISO pertence ao pedido do frame anterior.
      if (status_pending && pending_addr == 6'h0C && started) begin
        if (s.read_data[2]) begin
          `uvm_error("AES_SB", "AES_STATUS indicou ERROR")
          return;
        end
        if (s.read_data[1] && !s.read_data[0] && s.read_data[11:3] == 9'd1)
          completed = 1;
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

      // Identifica a operacao pelo registrador AES_CONTROL
      if (s.addr == 6'h0B && s.data[0]) begin

        mode = s.data[4:2];
        decrypt = s.data[1];
        if (mode != requested_mode || decrypt != requested_decrypt) begin
          `uvm_error("AES_SB", "MODE ou DECRYPT diferente do solicitado pelo teste")
          return;
        end

        if (started || mode > 5 || num_blocks != 1 ||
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
      `uvm_error("AES_SB", "Faltou START, conclusao de um bloco ou devolucao da RAM")
      return;
    end

    // O teste dirigido escreve 0..3 e depois le 0..3.
    for (int i = 0; i < 8; i++) begin
      if (!mem_fifo.try_get(m)) begin
        `uvm_error("AES_SB", $sformatf("Faltou acesso MEMORY DATA %0d de 8", i+1))
        return;
      end
      if (m.addr != (i % 4) || m.wr_en != (i < 4)) begin
        `uvm_error("AES_SB", $sformatf("Acesso %0d inesperado: addr=%0d wr=%b",
                                       i+1, m.addr, m.wr_en))
        return;
      end
      if (m.wr_en)
        input_block[127 - 32*m.addr -: 32] = m.data;
      else
        observed[127 - 32*m.addr -: 32] = m.read_data;
    end

    if (mem_fifo.used() != 0) begin
      `uvm_error("AES_SB", "Acessos extras a memoria no teste AES")
      return;
    end

    // O wrapper CTR recebe o IV ja combinado com o contador do MiniSoC.
    if (mode == 5)
      iv = iv ^ {64'b0, counter};

    c_aes_process(key, iv, input_block, expected, mode, decrypt);

    // Compara a saida do DUT com o modelo de referencia
    if (observed !== expected) begin

      `uvm_error("AES_SB",
        $sformatf(
          "FAIL %s %s entrada=%032h esperado=%032h recebido=%032h",
          names[mode], decrypt ? "Decrypt" : "Encrypt",
          input_block, expected, observed
        ))

    end
    else begin

      `uvm_info("AES_SB",
        $sformatf(
          "PASS %s %s entrada=%032h esperado=%032h recebido=%032h",
          names[mode], decrypt ? "Decrypt" : "Encrypt",
          input_block, expected, observed
        ),
        UVM_LOW)

    end

  endfunction

endclass : minisoc_aes_scoreboard

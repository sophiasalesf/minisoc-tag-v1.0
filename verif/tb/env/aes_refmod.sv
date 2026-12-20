class aes_refmod extends uvm_component;

  `uvm_component_utils(aes_refmod)

  uvm_tlm_analysis_fifo #(spi_item) spi_fifo;
  uvm_tlm_analysis_fifo #(memory_data_item) mem_fifo;

  function new(string name = "aes_refmod",
               uvm_component parent = null);
    super.new(name, parent);
    spi_fifo = new("spi_fifo", this);
    mem_fifo = new("mem_fifo", this);
  endfunction

  function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    process_operation();
  endfunction

  function void process_operation();

    spi_item s;
    memory_data_item m;

    bit [127:0] key, iv;
    bit [63:0] counter;
    bit [2:0] mode;
    bit decrypt;
    int unsigned num_blocks;
    bit started;

    bit [127:0] inputs_by_block [0:255];
    bit [1023:0] written;

    bit [127:0] input_block, expected;
    bit [127:0] chain_value, model_iv;

    string names [0:5] =
      '{"ECB", "CBC", "PCBC", "CFB", "OFB", "CTR"};

    // Reconstrucao da configuracao observada no SPI
    while (spi_fifo.try_get(s)) begin

      if (s.rwb) continue;

      case (s.addr)

        6'h00, 6'h01, 6'h02, 6'h03:
          key[127 - 32*s.addr -: 32] = s.data;

        6'h04, 6'h05, 6'h06, 6'h07:
          iv[127 - 32*s.addr[1:0] -: 32] = s.data;

        6'h08, 6'h09:
          counter[63 - 32*s.addr[0] -: 32] = s.data;

        6'h0A:
          num_blocks = s.data[8:0];

        6'h0B:
          if (s.data[0]) begin
            mode = s.data[4:2];
            decrypt = s.data[1];
            started = 1;
            break;
          end

        default: ;

      endcase

    end

    if (!started || mode > 5 ||
        num_blocks == 0 || num_blocks > 256) begin
      `uvm_error("AES_REFMOD", "Configuracao AES invalida")
      return;
    end

    // Reconstrucao dos blocos escritos na memoria
    while (mem_fifo.try_get(m)) begin

      if (m.wr_en && m.addr < 4*num_blocks) begin

        inputs_by_block[m.addr/4]
          [127 - 32*(m.addr%4) -: 32] = m.data;

        written[m.addr] = 1;

      end

    end

    // Confirma que todos os dados de entrada foram recebidos
    for (int a = 0; a < 4*num_blocks; a++) begin
      if (!written[a]) begin
        `uvm_error("AES_REFMOD",
          $sformatf("Entrada ausente no endereco %0d", a))
        return;
      end
    end

    `uvm_info("AES_REFMOD", $sformatf(
      "Modo=%s Operacao=%s Blocos=%0d",
      names[mode], decrypt ? "Decrypt" : "Encrypt",
      num_blocks), UVM_LOW)

    `uvm_info("AES_REFMOD", $sformatf(
      "KEY=%032h IV=%032h COUNTER=%016h",
      key, iv, counter), UVM_LOW)

    chain_value = iv;

    // Processamento dos blocos pelo modelo original
    for (int b = 0; b < num_blocks; b++) begin

      input_block = inputs_by_block[b];

      model_iv = (mode == 5) ?
                 (iv ^ {64'b0, counter}) : chain_value;

      c_aes_process(key, model_iv, input_block,
                    expected, mode, decrypt);

      `uvm_info("AES_REFMOD", $sformatf(
        "Bloco=%0d Entrada=%032h Esperado=%032h",
        b, input_block, expected), UVM_LOW)

      // Encadeamento entre blocos
      case (mode)
        1, 3: chain_value = decrypt ? input_block : expected;
        2, 4: chain_value = input_block ^ expected;
        5:    counter = counter + 64'd1;
        default: chain_value = '0;
      endcase

    end

    `uvm_info("AES_REFMOD", $sformatf(
      "Processamento concluido: %0d bloco(s)",
      num_blocks), UVM_LOW)

  endfunction

endclass : aes_refmod

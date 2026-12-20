class minisoc_aes_virtual_sequence
  extends minisoc_virtual_base_sequence;

  `uvm_object_utils(minisoc_aes_virtual_sequence)

  clock_sequence clk_seq;
  reset_sequence rst_seq;
  spi_sequence spi_write_seq;
  spi_read_sequence spi_read_seq;
  minisoc_aes_memory_sequence mem_seq;

  // Seleciona criptografia ou descriptografia
  bit decrypt = 1'b0;

  // 0 ECB, 1 CBC, 2 PCBC, 3 CFB, 4 OFB, 5 CTR
  bit [2:0] mode;
  int unsigned blocks = 1;
  bit [127:0] iv = 128'hCCCCCCCCAAAAAAAAFFFFFFFFEEEEEEEE;
  bit [63:0] counter = 64'h0123456789ABCDEF;

  bit [127:0] key =
    128'h000102030405060708090A0B0C0D0E0F;

  bit [127:0] plaintext =
    128'h00112233445566778899AABBCCDDEEFF;

  // Ciphertexts calculados independentemente do DUT.
  // Indices: modo AES e indice do bloco.
  bit [127:0] ciphertext [0:5][0:1] = '{
    '{128'h69C4E0D86A7B0430D8CDB78070B4C55A, 128'hA9541C06F1C21125E44013531E18F406},
    '{128'hF6217F61B2D50A6AE6791F8C384B1E07, 128'h2441F9CA580FD1F9E3136EAC98712B4B},
    '{128'hF6217F61B2D50A6AE6791F8C384B1E07, 128'h4F036B899B85D2812671648D89EB8054},
    '{128'h79C571F93E6E91590576009881A3AB8E, 128'hC189740F44E71B7E39AFED8F6B4201DD},
    '{128'h79C571F93E6E91590576009881A3AB8E, 128'hFDDF6BFD23A78DE6815339BA8A1D0EB9},
    '{128'h7CD0C3B0EB1DF7A84BD8895AD8E33F56, 128'h2B4F35C88A973402251148C202FDEE49}
  };

  function new(string name = "minisoc_aes_virtual_sequence");
    super.new(name);
  endfunction

  // Escrita em registrador SPI
  task spi_write(bit [5:0] addr, bit [31:0] data);

    spi_write_seq.write_addr = addr;
    spi_write_seq.write_data = data;
    spi_write_seq.start(p_sequencer.spi_seqr);

  endtask

  // Leitura de registrador SPI
  task spi_read(input bit [5:0] addr,
                output bit [31:0] data);

    spi_read_seq.read_addr = addr;
    spi_read_seq.start(p_sequencer.spi_seqr);

    data = spi_read_seq.received_data;

  endtask

  // Aguarda a estabilizacao do PLL
  task wait_pll_locked();

    bit [31:0] status;

    repeat (20) begin

      spi_read(6'h0F, status);

      if (status[0]) begin
        `uvm_info("AES_SEQ", "PLL locked", UVM_LOW)
        return;
      end

    end

    `uvm_fatal("AES_SEQ", "Timeout aguardando PLL_LOCKED")

  endtask

  // Aguarda a conclusao da operacao AES
  task wait_aes_done();

    bit [31:0] status;

    repeat (20) begin

      spi_read(6'h0C, status);

      if (status[2])
        `uvm_fatal("AES_SEQ", "AES sinalizou erro")

      if (status[1] && !status[0]) begin

        if (status[11:3] != blocks)
          `uvm_fatal("AES_SEQ", "Quantidade de blocos incorreta")

        `uvm_info("AES_SEQ",
          $sformatf("AES concluido. STATUS=0x%08h", status),
          UVM_LOW)

        return;

      end

    end

    `uvm_fatal("AES_SEQ", "Timeout aguardando AES_DONE")

  endtask

  virtual task body();

    // Cria as sequences dos quatro agentes
    clk_seq = clock_sequence::type_id::create("clk_seq");
    rst_seq = reset_sequence::type_id::create("rst_seq");

    spi_write_seq = spi_sequence::type_id::create("spi_write_seq");
    spi_read_seq = spi_read_sequence::type_id::create("spi_read_seq");

    mem_seq = minisoc_aes_memory_sequence::type_id::create("mem_seq");

    // Inicializa clock e reset
    clk_seq.start(p_sequencer.clk_seqr);
    rst_seq.start(p_sequencer.rst_seqr);

    // Escreve os blocos na memoria em ordem crescente
    mem_seq.write_enable = 1'b1;

    for (int b = 0; b < blocks; b++) begin
      mem_seq.block_index = b[7:0];
      if (decrypt)
        mem_seq.block_data = ciphertext[mode][b];
      else
        mem_seq.block_data = plaintext ^ {16{b[7:0]}};
      mem_seq.start(p_sequencer.mem_seqr);
    end

    // Configura a chave AES de 128 bits
    for (int i = 0; i < 4; i++)
      spi_write(i[5:0], key[127 - (i * 32) -: 32]);

    if (mode != 0) begin
      for (int i = 0; i < 4; i++)
        spi_write(6'h04 + i[5:0], iv[127 - 32*i -: 32]);
    end

    if (mode == 5) begin
      spi_write(6'h08, counter[63:32]);
      spi_write(6'h09, counter[31:0]);
    end

    spi_write(6'h0A, blocks);

    // Habilita o PLL com divisor /8
    spi_write(6'h0E, 32'h0000000E);

    wait_pll_locked();

    // Transfere o controle da memoria para o AES
    spi_write(6'h0E, 32'h0000000F);

    // AES_CONTROL: MODE, DECRYPT e START
    spi_write(6'h0B, {27'b0, mode, decrypt, 1'b1});

    `uvm_info("AES_SEQ",
      $sformatf("START AES modo=%0d %s enviado", mode,
                decrypt ? "Decrypt" : "Encrypt"),
      UVM_LOW)

    wait_aes_done();

    // Devolve a memoria para a interface externa
    spi_write(6'h0E, 32'h0000000E);

    // A interface externa recuperou a memoria. Le todos os resultados.
    mem_seq.write_enable = 1'b0;
    for (int b = 0; b < blocks; b++) begin
      mem_seq.block_index = b[7:0];
      mem_seq.start(p_sequencer.mem_seqr);
    end

    `uvm_info("AES_SEQ", $sformatf("Blocos lidos: %0d", blocks), UVM_LOW)

  endtask

endclass : minisoc_aes_virtual_sequence

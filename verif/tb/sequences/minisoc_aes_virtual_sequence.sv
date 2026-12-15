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

  // Vetores de teste AES-128 ECB
  bit [127:0] key =
    128'h000102030405060708090A0B0C0D0E0F;

  bit [127:0] plaintext =
    128'h00112233445566778899AABBCCDDEEFF;

  bit [127:0] ciphertext =
    128'h69C4E0D86A7B0430D8CDB78070B4C55A;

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

        if (status[11:3] != 9'd1)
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

    // Seleciona o bloco de entrada conforme a operacao
    mem_seq.write_enable = 1'b1;
    mem_seq.block_index = 0;
    mem_seq.block_data = decrypt ? ciphertext : plaintext;
    mem_seq.start(p_sequencer.mem_seqr);

    `uvm_info("AES_SEQ",
      $sformatf("Bloco de entrada escrito: %032h",
                mem_seq.block_data),
      UVM_LOW)

    // Configura a chave AES de 128 bits
    for (int i = 0; i < 4; i++)
      spi_write(i[5:0], key[127 - (i * 32) -: 32]);

    // Configura um bloco
    spi_write(6'h0A, 32'h00000001);

    // Habilita o PLL com divisor /8
    spi_write(6'h0E, 32'h0000000E);

    wait_pll_locked();

    // Transfere o controle da memoria para o AES
    spi_write(6'h0E, 32'h0000000F);

    // AES_CONTROL: MODE=ECB, DECRYPT e START
    spi_write(6'h0B, {30'b0, decrypt, 1'b1});

    `uvm_info("AES_SEQ",
      $sformatf("START AES ECB %s enviado",
                decrypt ? "Decrypt" : "Encrypt"),
      UVM_LOW)

    wait_aes_done();

    // Devolve a memoria para a interface externa
    spi_write(6'h0E, 32'h0000000E);

    // Le o bloco processado
    mem_seq.write_enable = 1'b0;
    mem_seq.block_index = 0;
    mem_seq.start(p_sequencer.mem_seqr);

    `uvm_info("AES_SEQ", "Leitura do bloco concluida", UVM_LOW)

  endtask

endclass : minisoc_aes_virtual_sequence
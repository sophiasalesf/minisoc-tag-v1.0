class minisoc_aes_memory_sequence
  extends minisoc_memory_sequence;

  `uvm_object_utils(minisoc_aes_memory_sequence)

  // Operacao e bloco de dados de 128 bits
  bit write_enable;
  bit [127:0] block_data;

  // Indice do bloco na memoria
  bit [7:0] block_index;

  function new(string name = "minisoc_aes_memory_sequence");
    super.new(name);
  endfunction

  task body();

    bit [9:0] base_addr;

    // Cada bloco AES ocupa quatro palavras de 32 bits
    base_addr = {block_index, 2'b00};

    for (int i = 0; i < 4; i++) begin

      if (write_enable)
        send_access(
          1'b1,
          base_addr + i,
          block_data[127 - (i * 32) -: 32]
        );

      else
        send_access(
          1'b0,
          base_addr + i,
          32'b0
        );

    end

  endtask

endclass : minisoc_aes_memory_sequence
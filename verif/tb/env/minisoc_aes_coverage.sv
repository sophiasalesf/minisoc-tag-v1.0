// Cobertura das transacoes efetivamente consumidas pelo scoreboard.
// A cobertura nao substitui a comparacao com a referencia.
class minisoc_aes_coverage extends uvm_object;
  covergroup spi_cg with function sample(int md, bit dec, bit finished);
    option.per_instance = 1;
    cp_mode: coverpoint md { bins modes[] = {[0:5]}; }
    cp_operation: coverpoint dec { bins enc = {0}; bins dec_op = {1}; }
    cp_status: coverpoint finished { bins idle_state = {0}; bins done_state = {1}; }
    mode_op_status: cross cp_mode, cp_operation, cp_status;
  endgroup

  covergroup mem_cg with function sample(bit wr, int addr);
    option.per_instance = 1;
    cp_access: coverpoint wr { bins read_op = {0}; bins write_op = {1}; }
    cp_address: coverpoint addr {
      bins first_addr = {0}; bins second_addr = {1};
      bins interior = {[2:1021]}; bins penultimate = {1022}; bins last_addr = {1023};
    }
    valid_access: cross cp_access, cp_address;
  endgroup

  covergroup aes_cg with function sample(int md, bit dec, int count, int kc, int dc);
    option.per_instance = 1;
    cp_mode: coverpoint md { bins modes[] = {[0:5]}; }
    cp_operation: coverpoint dec { bins enc = {0}; bins dec_op = {1}; }
    operation_mode: cross cp_mode, cp_operation;
    cp_size: coverpoint count {
      bins single_block = {1}; bins few = {[2:16]};
      bins many = {[17:255]}; bins full_ram = {256};
    }
    cp_key: coverpoint kc { bins zero = {0}; bins ones = {1}; bins alt = {2}; bins mixed = {3}; }
    cp_data: coverpoint dc { bins zero = {0}; bins ones = {1}; bins alt = {2}; bins mixed = {3}; }
  endgroup

  function new();
    super.new("aes_coverage");
    spi_cg = new();
    mem_cg = new();
    aes_cg = new();
  endfunction

  function int classify(bit [127:0] value);
    if (value == '0) return 0;
    if (value == '1) return 1;
    if (value == {16{8'hAA}} || value == {16{8'h55}}) return 2;
    return 3;
  endfunction

  function void show_results();
    `uvm_info("COV-02",$sformatf("SPI modo x operacao x IDLE/DONE = %0.2f%%",spi_cg.get_inst_coverage()),UVM_LOW)
    `uvm_info("COV-03",$sformatf("RAM externa valida acesso x endereco = %0.2f%%",mem_cg.get_inst_coverage()),UVM_LOW)
    `uvm_info("COV-04",$sformatf("AES modo, operacao, tamanho, chave e dados = %0.2f%%",aes_cg.get_inst_coverage()),UVM_LOW)
  endfunction
endclass

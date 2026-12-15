class minisoc_aes_test extends uvm_test;

  `uvm_component_utils(minisoc_aes_test)

  minisoc_env env;

  function new(string name = "minisoc_aes_test",
               uvm_component parent = null);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);

    // Habilita a verificacao integrada do AES
    uvm_config_db #(bit)::set(
      this, "env", "aes_enabled", 1'b1
    );

    env = minisoc_env::type_id::create("env", this);

  endfunction

  task run_phase(uvm_phase phase);

    minisoc_aes_virtual_sequence virtual_seq;

    phase.raise_objection(this);

    if (env.aes_scoreboard == null)
      `uvm_fatal("AES_TEST", "Scoreboard AES nao foi criado")

    virtual_seq = minisoc_aes_virtual_sequence::type_id::create(
      "virtual_seq"
    );

    `uvm_info("AES_TEST",
              "Iniciando teste AES-128 ECB Encrypt",
              UVM_LOW)

    virtual_seq.start(env.virtual_sequencer);

    `uvm_info("AES_TEST",
              "Cenario AES-128 ECB executado",
              UVM_LOW)

    phase.drop_objection(this);

  endtask

endclass : minisoc_aes_test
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
    string decrypt_arg, mode_arg, blocks_arg;

    phase.raise_objection(this);

    if (env.aes_scoreboard == null)
      `uvm_fatal("AES_TEST", "Scoreboard AES nao foi criado")

    virtual_seq = minisoc_aes_virtual_sequence::type_id::create(
      "virtual_seq"
    );

    // Seleciona a operacao pelo terminal
    if (!$value$plusargs("AES_DECRYPT=%s", decrypt_arg))
      decrypt_arg = "0";

    // Valida o parametro recebido
    if (decrypt_arg != "0" && decrypt_arg != "1")
      `uvm_fatal("AES_TEST", "AES_DECRYPT deve ser 0 ou 1")

    if (!$value$plusargs("AES_MODE=%s", mode_arg))
      mode_arg = "0";

    if (mode_arg.len() != 1 || mode_arg.getc(0) < 48 || mode_arg.getc(0) > 53)
      `uvm_fatal("AES_TEST", "AES_MODE deve ser um digito de 0 a 5")

    if (!$value$plusargs("AES_BLOCKS=%s", blocks_arg))
      blocks_arg = "1";

    virtual_seq.blocks = blocks_arg.atoi();
    if (virtual_seq.blocks < 1 || virtual_seq.blocks > 256 ||
        blocks_arg != $sformatf("%0d", virtual_seq.blocks))
      `uvm_fatal("AES_TEST", "AES_BLOCKS deve ser inteiro de 1 a 256, sem zeros a esquerda")

    env.aes_scoreboard.requested_blocks = virtual_seq.blocks;
    env.memory_checker.aes_words = 4 * virtual_seq.blocks;

    virtual_seq.mode = mode_arg.atoi();
    virtual_seq.decrypt = (decrypt_arg == "1");

    env.aes_scoreboard.requested_mode = virtual_seq.mode;
    env.aes_scoreboard.requested_decrypt = virtual_seq.decrypt;

    `uvm_info("AES_TEST",
      $sformatf("Iniciando teste AES-128 modo=%0d %s",
                virtual_seq.mode, virtual_seq.decrypt ? "Decrypt" : "Encrypt"),
      UVM_LOW)

    virtual_seq.start(env.virtual_sequencer);

    `uvm_info("AES_TEST",
      $sformatf("Cenario AES-128 modo=%0d %s executado",
                virtual_seq.mode, virtual_seq.decrypt ? "Decrypt" : "Encrypt"),
      UVM_LOW)

    phase.drop_objection(this);

  endtask

endclass : minisoc_aes_test

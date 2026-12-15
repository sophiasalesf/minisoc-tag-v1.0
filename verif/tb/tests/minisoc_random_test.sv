// T-RANDOM: uma permutacao das 12 combinacoes por seed.
// Um reset por operacao. O clock e iniciado somente na primeira.
class minisoc_random_test extends minisoc_aes_test;
  `uvm_component_utils(minisoc_random_test)

  function new(string name = "minisoc_random_test", uvm_component parent = null);
    super.new(name,parent);
  endfunction

  task run_phase(uvm_phase phase);
    minisoc_aes_virtual_sequence seq;
    int pairs[12];
    int sizes[12];
    int keys[12];
    int data_kinds[12];
    int n;
    bit [127:0] k, v, word128;
    bit [63:0] ctr;
    int selection;
    int goal;
    phase.raise_objection(this);
    if (env.aes_scoreboard == null)
      `uvm_fatal("T-RANDOM","Scoreboard ausente")
    for (int i=0; i<12; i++) begin
      pairs[i] = i;
      sizes[i] = i % 4;
      keys[i] = i;
      data_kinds[i] = i;
    end
    pairs.shuffle();
    sizes.shuffle();
    keys.shuffle();
    data_kinds.shuffle();

    for (int i=0; i<12; i++) begin
      seq = minisoc_aes_virtual_sequence::type_id::create($sformatf("case_%0d",i));
      selection = pairs[i];
      goal = sizes[i];
      if (!std::randomize(n,k,v,ctr) with {
            n inside {[1:256]};
            (goal == 0) -> (n == 1);
            (goal == 1) -> (n inside {[2:16]});
            (goal == 2) -> (n inside {[17:255]});
            (goal == 3) -> (n == 256);
          }) begin
        `uvm_fatal("T-RANDOM","Falha ao sortear a configuracao")
      end
      seq.mode = selection / 2;
      seq.decrypt = selection % 2;
      seq.blocks = n;
      seq.reuse_clock = (i != 0);
      seq.iv = v;
      seq.counter = ctr;
      case (keys[i])
        0: seq.key = '0;
        1: seq.key = '1;
        2: seq.key = {16{8'hAA}};
        default: seq.key = k;
      endcase

      seq.payload = new[n];
      for (int b=0; b<n; b++) begin
        if (!std::randomize(word128))
          `uvm_fatal("T-RANDOM","Falha ao sortear dados")
        seq.payload[b] = word128;
      end
      case (data_kinds[i])
        0: seq.payload[0] = '0;
        1: seq.payload[0] = '1;
        2: seq.payload[0] = {16{8'h55}};
        default: ; // Mantem o bloco sorteado.
      endcase
      env.aes_scoreboard.shuffled_writes = 1;
      env.aes_scoreboard.requested_mode = seq.mode;
      env.aes_scoreboard.requested_decrypt = seq.decrypt;
      env.aes_scoreboard.requested_blocks = n;
      env.memory_checker.aes_words = 4*n;
      `uvm_info("T-RANDOM", $sformatf(
        "caso=%0d modo=%0d decrypt=%0b blocos=%0d key=%032h iv=%032h ctr=%016h entrada0=%032h",
        i+1,seq.mode,seq.decrypt,n,seq.key,v,ctr,seq.payload[0]),UVM_LOW)
      seq.start(env.virtual_sequencer);
      // Os drivers encerram os itens depois da publicacao dos monitores.
      env.aes_scoreboard.check_operation();
      if (env.aes_scoreboard.passed_ops != i+1)
        `uvm_fatal("T-RANDOM","Operacao sem confirmacao do scoreboard")
    end
    env.aes_scoreboard.cov.show_results();
    `uvm_info("T-RANDOM","PASS 12/12 operacoes comparadas",UVM_LOW)
    phase.drop_objection(this);
  endtask
endclass

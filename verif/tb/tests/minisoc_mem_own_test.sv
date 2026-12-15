// T-MEM-OWN / F07. A troca de mestre ocorre entre acessos, sem START.
// A especializacao do checker e usada somente nesta instancia de teste.
class minisoc_owner_checker extends minisoc_memory_checker;
  `uvm_component_utils(minisoc_owner_checker)

  bit aes_owns_ram;
  bit have_read;
  logic [31:0] last_read;
  int unsigned blocked_reads, blocked_writes;

  covergroup owner_cg with function sample(bit owner, bit wr);
    option.per_instance = 1;
    master: coverpoint owner { bins external_port = {0}; bins aes_port = {1}; }
    access_kind: coverpoint wr { bins rd = {0}; bins wr_op = {1}; }
    ownership_access: cross master, access_kind;
  endgroup

  function new(string name = "minisoc_owner_checker", uvm_component parent = null);
    super.new(name, parent);
    owner_cg = new();
  endfunction

  virtual function void write(memory_data_item t);
    owner_cg.sample(aes_owns_ram, t.wr_en);
    if (!aes_owns_ram) begin
      super.write(t);
      if (!t.wr_en) begin
        last_read = t.read_data;
        have_read = 1;
      end
    end
    else if (t.wr_en) begin
      // A tentativa externa nao deve atualizar o espelho da memoria.
      blocked_writes++;
      `uvm_info("MEM_OWN", $sformatf("Tentativa de escrita externa addr=%0d dado=%08h",
                                   t.addr, t.data), UVM_LOW)
    end
    else begin
      if (!have_read || $isunknown(last_read) || t.read_data !== last_read) begin
        `uvm_error("MEM_OWN", $sformatf("Saida externa deveria reter %08h, observado=%08h",
                                       last_read, t.read_data))
      end
      else begin
        blocked_reads++;
        `uvm_info("MEM_OWN", $sformatf("Saida externa reteve %08h", last_read), UVM_LOW)
      end
    end
  endfunction
endclass

class minisoc_owner_sequence extends minisoc_memory_sequence;
  `uvm_object_utils(minisoc_owner_sequence)
  int step;
  function new(string name = "minisoc_owner_sequence");
    super.new(name);
  endfunction

  virtual task body();
    case (step)
      0: begin
        send_access(1, 0,    32'h11223344);
        send_access(1, 1023, 32'hA5A55A5A);
        send_access(0, 1023, 0);
        send_access(0, 0,    0);
      end
      1: begin
        // A saida deve continuar com o dado do endereco 0.
        send_access(0, 1023, 0);
        send_access(1, 1023, 32'hDEADBEEF);
        send_access(0, 1023, 0);
      end
      2: begin
        // Verifica preservacao e confirma que a escrita voltou a funcionar.
        send_access(0, 1023, 0);
        send_access(0, 0,    0);
        send_access(1, 1023, 32'hCAFEBABE);
        send_access(0, 1023, 0);
      end
      default: `uvm_fatal("MEM_OWN", "Etapa de acesso invalida")
    endcase
  endtask
endclass

class minisoc_mem_own_test extends minisoc_smoke_test;
  `uvm_component_utils(minisoc_mem_own_test)

  minisoc_owner_checker owner_checker;

  function new(string name = "minisoc_mem_own_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    // Substitui apenas o checker local deste teste antes de criar o ambiente.
    minisoc_memory_checker::type_id::set_inst_override(
      minisoc_owner_checker::get_type(), "env.memory_checker", this);
    super.build_phase(phase);
  endfunction

  task select_owner(bit owner);
    spi_sequence wr;
    spi_read_sequence rd;
    bit [31:0] ctrl;
    wr = spi_sequence::type_id::create("wr");
    rd = spi_read_sequence::type_id::create("rd");
    ctrl = owner ? 32'hF : 32'hE;
    wr.write_addr = 6'h0E;
    wr.write_data = ctrl;
    wr.start(env.spi_agt.sequencer);
    rd.read_addr = 6'h0E;
    rd.start(env.spi_agt.sequencer);
    if (rd.received_data !== ctrl)
      `uvm_fatal("MEM_OWN", "SYSTEM_CONTROL diferente do solicitado")
    owner_checker.aes_owns_ram = rd.received_data[0];
    `uvm_info("MEM_OWN", $sformatf("MEM_SEL_AES confirmado=%0b", owner), UVM_LOW)
  endtask

  virtual task run_phase(uvm_phase phase);
    minisoc_owner_sequence seq;
    spi_read_sequence lock_rd;
    phase.raise_objection(this);
    if (!$cast(owner_checker, env.memory_checker))
      `uvm_fatal("MEM_OWN", "Checker de ownership ausente")
    super.run_phase(phase); // Clock e reset do smoke test
    seq = minisoc_owner_sequence::type_id::create("seq");
    lock_rd = spi_read_sequence::type_id::create("lock_rd");
    select_owner(0);
    lock_rd.read_addr = 6'h0F;
    lock_rd.start(env.spi_agt.sequencer);
    if (!lock_rd.received_data[0])
      `uvm_fatal("MEM_OWN", "PLL sem lock")
    seq.step = 0;
    seq.start(env.mem_agt.sequencer);
    select_owner(1);
    seq.step = 1;
    seq.start(env.mem_agt.sequencer);
    select_owner(0);
    seq.step = 2;
    seq.start(env.mem_agt.sequencer);
    `uvm_info("COV-06", $sformatf("Mestre x acesso externo = %0.2f%%",
              owner_checker.owner_cg.get_inst_coverage()), UVM_LOW)

    if (owner_checker.checked_reads != 5 || owner_checker.read_count != 5 ||
        owner_checker.write_count != 3 || owner_checker.blocked_reads != 2 ||
        owner_checker.blocked_writes != 1) begin
      `uvm_error("MEM_OWN", "Contagens incorretas ou dados de memoria divergentes")
    end
    else begin
      `uvm_info("MEM_OWN", "PASS: saida retida, dados preservados e acesso restaurado", UVM_LOW)
    end
    phase.drop_objection(this);
  endtask
endclass

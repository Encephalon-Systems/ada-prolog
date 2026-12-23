# ada-prolog

An ISO Prolog interpreter and compiler written in Ada 2022. The compiler
turns a Prolog program into Ada, which GNAT builds into a standalone native
executable. Its first job is to load the
knowledge packs of [Encephalon](https://github.com/Encephalon-Systems/Encephalon)
and give the same answers as Scryer Prolog, which Lexi embeds today.

## Status

All 35 knowledge packs (101 files) load with no errors. For every predicate
in every pack, `tools/compare-packs.sh` asks for all of its answers in both
systems and compares them. 32 packs match Scryer exactly. The other three
differ for known reasons:

* `outdoor_gear` and `school_supplies` define `common_name/2`, `noun_kind/2`
  and `everyday_use/2` in interleaved clauses with no `discontiguous/1`
  declaration. Scryer keeps only the last block of each predicate, so it
  sees 1 of 8 items in each pack. adaprolog keeps every clause and warns,
  as ISO 7.4.3 suggests.
* `zoology` has the same problem in about 40 predicates.
* `zoology`'s `same_taxon_rank/3` with all arguments unbound reaches the
  1,000,000-inference budget, but at different points in the two systems.
  Inferences are counted differently (Scryer runs meta-called control
  constructs through library code; adaprolog counts only real calls).

Outside the packs, adaprolog follows ISO where Scryer does not, in two
known cases:

* `clause(H, 4)` raises `type_error(callable, 4)` (ISO 8.8.1.3). Scryer
  fails.
* `clause/2` follows the logical update view: clauses asserted during the
  iteration are not seen. Scryer sees them, so
  `clause(p(X), _), asserta(p(0)), fail` loops forever there.

## Compiler

    bin/adaprolog --compile OUT_DIR [-o NAME] [--runtime SRC_DIR] [--no-build] file.pl ...

This loads the program as usual. Directives run and `op/3` and flags take
effect. It then writes the loaded program as an Ada package and runs
gprbuild, which produces `OUT_DIR/NAME`. The executable has adaprolog's
command line (`-g`, the toplevel, and loading more files), with the
program already loaded. Its `initialization/1` goals run when it starts.

    bin/adaprolog --compile /tmp/zoo -o zoology knowledge/zoology/main.pl
    /tmp/zoo/zoology -g 'findall(X, carnivore(X), L), writeq(L), nl'

What it generates (`OUT_DIR/compiled_clauses.adb`, the clause code, in
SPARK; `OUT_DIR/compiled_program.adb`, the tables, registration and the
wrappers that call the clause code):

* **Clause heads become native code**, WAM-style. Each head argument is
  matched by `Get_Atom`, `Get_Int`, `Get_Float` or `Get_Struct`. A
  structure is matched in read mode against an existing term, or built in
  write mode when the goal has a variable there. Repeated variables unify
  and single-use variables generate no code. Heads nested deeper than 24
  levels (long lists) are built and unified instead.
* **Clause code is SPARK** (see "Proving compiled programs" below). No
  function in it has a side effect: a term is built bottom-up into
  temporaries, and each head test is a procedure with an `OK` result.
* **Facts whose arguments are all atomic become constant tables.**
  425 of the packs' 501 predicates are tables.
* **Bodies are built as terms** and run by the same engine as the
  interpreter. Built-ins, cut, exceptions, inference counting and the
  logical update view therefore behave the same.
* The clause terms that `clause/2`, `listing/1` and `retract/1` need are
  not stored separately. `Prolog.Runtime.Define` makes each one by running
  the clause's code on a goal of fresh variables.
* Dynamic predicates are registered as terms and stay interpreted, since
  assert and retract change them. Operators the program defined or
  removed, the `double_quotes` and `unknown` flags, and `initialization/1`
  goals are recorded and replayed at startup.

Checks:

* `tests/run.sh` compiles `tests/compile.pl`. It covers quoting, extreme
  integers and floats, deep and partial lists, cut, if-then-else,
  catch/throw, dynamic and multifile predicates, op/3, and inference
  limits. It requires each goal in `tests/compile_goals.txt` to print
  exactly what the interpreter prints.
* `tools/compare-compiled.sh KNOWLEDGE_DIR` compiles each of the 35 Lexi
  packs to its own executable. It then compares every answer of every
  predicate with the interpreter, including inference counts under
  `call_with_inference_limit/3`. All 35 packs give identical answers
  (65,451 answers in total).

Speed, compiled against interpreted (same engine and built-ins, release builds, one run each after a warm-up):

| Workload | Interpreted | Compiled |
|----------|-------------|----------|
| naive reverse of 30 items, 100,000 times | 21.9 s | 13.0 s |
| every answer of every zoology predicate | 1.25 s | 0.92 s |
| start up with all packs loaded | 38 ms | 16 ms |

Building all 35 packs as one executable writes about 1 MB of Ada and
takes 11 s with gprbuild. The executable is 3.5 MB.

Not carried over from compile time: global variables (`nb_setval/2`),
and files that a directive opened or wrote. Files named on the
executable's command line are consulted as usual.

## SPARK

Seven units are written in SPARK and proved with gnatprove: no run-time
errors, plus the functional contracts below. `tools/prove.sh` runs the
proofs (1027 checks, all proved, about two minutes).

The SPARK units hold the logic and the interpreter keeps the state:
`Prolog.Atoms` holds one `Atom_Table` and `Prolog.Ops` one `Op_Table`,
and both call the proved operations.

| Unit | What is proved |
|------|----------------|
| `Prolog.Text` (UTF-8) | `Decode` only accepts well-formed sequences, and every multi-byte sequence it accepts is exactly `Encode` of the code point it returns. Code points stay at or below U+10FFFF. `Length` terminates and is at most the byte length. |
| `Prolog.Int_Ops` (64-bit arithmetic for `is/2`) | Each operation reports overflow exactly when the true result does not fit in 64 bits, and otherwise returns the true result, stated in 128-bit arithmetic. `div` satisfies `A = B * (A div B) + A mod B`. Shifts are defined through `*` and `div` by 2**N. |
| `Prolog.Atom_Tables` (the atom table) | `Name (Intern (S)) = S`. No other atom is named S, so atoms can be compared by number. Interning never changes an existing atom's name. When the table is full, nothing changes and Id = 0. It is a chained hash table whose hash function has a recursive ghost definition. |
| `Prolog.Op_Tables` (the operator table) | After `op/3` the operator has exactly its new definition, or none for priority 0. Every other (name, class) pair looks up as before. Kinds always match their class. `current_op/3` lists exactly the defined operators. |
| `Prolog.Float_Layout` (float output) | Scryer's decimal and exponent layout. The text always has a `.` between two digits, so it reads back as a float, never as an integer. |
| `Prolog.Mark_Bits` (the garbage collector's mark bitmap) | A survivor's new offset is exactly the number of marked cells before it, defined bit by bit. Each survivor moves down or stays, so sliding in order never overwrites one not yet copied. Survivors keep their order and never share an address, so saved heap tops still divide old cells from new. Setting a mark changes no other bit. |
| `Prolog.Lexical` (character classes, quoting) | `Needs_Quotes` matches a declarative statement of the rule (solo, letter-digit, or symbol-char atom). `Quote` returns a quoted atom with no raw control characters. |

Writing these found and fixed real bugs:
* `Decode` accepted lead bytes F5 to F7, which give codes above U+10FFFF
  that `Encode` could not encode again.
* `Decode` accepted overlong encodings.
* `1 >> 64`, `1 << -1` and `8 >> -1` raised `int_overflow`.
* `-9223372036854775808` could not be read.
* Floats needing one significant digit were never written that way:
  the smallest subnormal came out as `4.9e-324` instead of Scryer's
  `5.0e-324`.

Moving output off Text_IO's line bookkeeping also removed a stray blank
line that `-g` runs printed at exit.

### Proving compiled programs

The compiler writes each program's clause code in SPARK, against
`Prolog.Clause_API`, a SPARK interface to the heap.

    tools/prove-compiled.sh FILE.pl...

proves the generated code free of run-time errors. In particular, every
`Arg (S, I)` and `Set_Arg (S, I, V)` it contains has I within S's arity.
Release builds do not check this: `Arg` is a raw heap read, so a compiler
bug there would silently read or write a neighbouring term. Planting one
(`Arg (S1, 3)` for a pair) makes the proof fail. `tests/compile.pl` gives
367 checks, all proved, in seconds. The zoology pack's 55 non-table
predicates give 4,671 checks, all proved, in about 85 minutes. The SPARK
form costs no speed: naive reverse runs in the same time as with the
previous, non-SPARK generator (15.0 s for the workload below, on the
machine where it was measured).

What is trusted rather than proved is listed in `prolog-clause_api.ads`:
- the API body, which is the interpreter's heap;
- that a structure's header never changes once written, so `Arity_Of`
  takes no global state;
- the postconditions of `Get_Struct`, `Mk_Struct` and `New_Var`.

Fact tables stay data and are not part of the proof.

## Build

An [Alire](https://alire.ada.dev) crate: `alr build`, and `alr exec -- tests/run.sh`
(the compiler test runs gprbuild, which `alr exec` puts on the PATH). Without
Alire it needs GNAT and gprbuild (Debian/Ubuntu: `apt install gnat gprbuild`).

    gprbuild -P ada_prolog.gpr -j0               # optimised
    gprbuild -P ada_prolog.gpr -j0 -XBUILD=debug # assertions and container checks on
    tests/run.sh                                 # toplevel and compiler tests
    tools/prove.sh                               # SPARK proofs (needs gnatprove)
    tools/prove-compiled.sh FILE.pl              # prove a compiled program

Release builds read `release.adc`, which suppresses the containers'
tampering checks: with them every element reference into the clause
database and the engine's stacks was a controlled object, finalized on each
access. Debug builds keep them, and the test suites pass there.

After editing `src/prelude.pl`, run `tools/embed-prelude.sh` to regenerate
`src/prolog-prelude.ads`.

## Use

    bin/adaprolog [options] [file.pl ...]

    -g GOAL       run GOAL after loading (repeatable); no toplevel
    --packs DIR   load every pack under DIR (main.pl, else load.pl)
    --no-init     do not run initialization/1 goals
    -h            help

Without `-g` it reads queries from standard input and prints every
solution. Exit status is 1 if a file failed to load or a goal failed.

    bin/adaprolog --no-init --packs ../lexicon-grammaticae/crates/lexicon_enkyklios/knowledge \
      -g 'findall(X, carnivore(X), L), writeq(L), nl'

## Design

* `Prolog.Terms`: a heap of tagged cells (variable, atom, integer, float,
  structure header, functor) with a trail, so any cell, including global
  flags, can be undone on backtracking.
* Garbage collection: mark and slide, in `Prolog.Terms` (marking,
  forwarding, compaction) and `Prolog.Engine.Collect` (roots). It runs at
  the top of the goal loop, when no Ada variable holds a cell, and only
  above a floor: the heap top when the current `Run` began, lowered by
  backtracking. Built-ins that call the solver (`findall/3`, `catch/3`,
  ...) may keep cells below the floor in Ada variables, so those cells
  never move. Writes to existing cells are always trailed, so the trail
  lists every older cell that points above the floor. Roots are the
  frames a continuation can still reach, the choicepoints, and the trail.
  A trail entry is dropped when no choicepoint could undo it. Sliding
  keeps the order of the surviving cells, so a choicepoint's saved heap
  top still divides older cells from newer ones. Unreachable frames are
  dropped too, so a long deterministic recursion runs in bounded space.
  It collects when 4M cells lie above the floor, or twice the cells that
  survived the last collection if that is more.
  `ADAPROLOG_GC_THRESHOLD=N` changes the 4M (the stress tests use 1).
  `ADAPROLOG_GC_TRACE=1` prints one line per collection.
  `garbage_collect/0` forces a collection, and
  `statistics(garbage_collection, [Count, CellsReclaimed])` reports totals.
* `Prolog.Reader`: tokenizer and operator-precedence parser.
  `double_quotes` defaults to `chars`, as in Scryer.
* `Prolog.Writer`: `write`, `writeq`, `write_canonical`, with Scryer's
  spacing rules and its shortest round-trip float format. The digit
  search uses Text_IO; the layout is `Prolog.Float_Layout`.
* `Prolog.Database`: clauses stored off the heap, with the logical update
  view through generation numbers, and a hashed first-argument index. Each clause
  keeps its position for life (asserta'd clauses count down from -1),
  so choicepoints stay valid while clauses are added. Consulted
  predicates are static: assert, retract and abolish raise
  `permission_error(modify, static_procedure, PI)`, and `clause/2`
  raises `permission_error(access, private_procedure, PI)`, as in ISO
  and Scryer.
* `Prolog.Engine`: a goal stack and a choicepoint stack, with cut by
  choicepoint height. `catch/3`, `findall/3`, and
  `call_with_inference_limit/3` work the way Enkyklios uses them. Also
  consult, `use_module/1` on files (modules share one namespace), DCG,
  and `initialization/1`.
* `Prolog.Builtins`: the ISO built-ins and the common extras
  (`between/3`, `succ/2`, `msort/2`, `format/2`, `nb_setval/2`, ...).
* `src/prelude.pl`: lists library, `bagof/setof`, `aggregate_all/3`, DCG
  translation, `phrase/2,3`.

## Limitations

* The heap holds up to 64M live cells. Collection runs only between
  goals, so a single built-in that builds a huge term (`length(L, 100000000)`)
  can still overflow it. Atoms are never collected.
* Integers are 64-bit; overflow raises
  `evaluation_error(int_overflow)` where Scryer would return a bignum.
  No rationals. As in Scryer, `**` always returns a float and `^` stays
  integer.
* First-argument indexing hashes atoms, integers and functors; a call
  with a variable or a float there, and clauses added by asserta/1,
  are still scanned linearly.
* Compiled bodies still go through the engine's goal stack. There is no
  last-call optimisation, and arithmetic is not compiled inline.
* Modules are not separate namespaces. `library(_)` imports are accepted
  and ignored, because the lists library is built in.
* `read/1` reads standard input only; streams other than
  `user_input`/`user_output` are not implemented.

## Licence

MIT. See [LICENSE](LICENSE).

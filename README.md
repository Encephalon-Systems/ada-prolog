# ada-prolog

An ISO Prolog interpreter written in Ada 2022. Its first job is to load the
knowledge packs of [Lexicon Grammaticae](https://github.com/d4140n-4h3-1/Lexicon-Grammaticae)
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

## SPARK

Six units are written in SPARK and proved with gnatprove: no run-time
errors, plus the functional contracts below. `tools/prove.sh` runs the
proofs (906 checks, all proved, about four minutes).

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

## Build

Needs GNAT and gprbuild (Debian/Ubuntu: `apt install gnat gprbuild`).

    gprbuild -P ada_prolog.gpr -j0               # optimised
    gprbuild -P ada_prolog.gpr -j0 -XBUILD=debug # assertions on
    tests/run.sh                                 # toplevel regression test
    tools/prove.sh                               # SPARK proofs (needs gnatprove)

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
* `Prolog.Reader`: tokenizer and operator-precedence parser.
  `double_quotes` defaults to `chars`, as in Scryer.
* `Prolog.Writer`: `write`, `writeq`, `write_canonical`, with Scryer's
  spacing rules and its shortest round-trip float format. The digit
  search uses Text_IO; the layout is `Prolog.Float_Layout`.
* `Prolog.Database`: clauses stored off the heap, with the logical update
  view through generation numbers, and first-argument keys.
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

* No garbage collection: the heap only shrinks on backtracking. The heap
  holds up to 64M cells.
* Integers are 64-bit; overflow raises
  `evaluation_error(int_overflow)` where Scryer would return a bignum.
  No rationals. As in Scryer, `**` always returns a float and `^` stays
  integer.
* First-argument indexing is a linear scan with a key check.
* Modules are not separate namespaces. `library(_)` imports are accepted
  and ignored, because the lists library is built in.
* `read/1` reads standard input only; streams other than
  `user_input`/`user_output` are not implemented.

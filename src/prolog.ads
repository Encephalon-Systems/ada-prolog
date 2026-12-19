--  Ada Prolog: an ISO Prolog interpreter written in Ada.
--
--  The interpreter is organised as a set of child packages:
--
--    Prolog.Atoms     interned atom table
--    Prolog.Known     atoms the system itself refers to
--    Prolog.Terms     the heap, trail, unification and term ordering
--    Prolog.Ops       the operator table
--    Prolog.Reader    tokenizer and operator-precedence parser
--    Prolog.Writer    write/1, writeq/1, print/1 and write_canonical/1
--    Prolog.Arith     evaluation for is/2 and comparison
--    Prolog.Database  predicates and stored clauses
--    Prolog.Engine    the solver, control constructs, built-ins, consult
package Prolog with Pure is

   --  A Prolog error term travels inside this exception as a stored term
   --  (see Prolog.Engine.Raise_Ball); the message is only for debugging.
   Syntax_Error : exception;

end Prolog;

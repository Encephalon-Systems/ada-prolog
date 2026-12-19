with Prolog.Terms; use Prolog.Terms;

--  Arithmetic evaluation for is/2 and the comparison predicates.
--  Integers are 64-bit; overflow raises evaluation_error(int_overflow).
package Prolog.Arith is

   function Eval (T : Cell) return Cell;
   --  An Int or Flt cell.

   function Compare_Values (A, B : Cell) return Integer;
   --  -1, 0, 1 on two evaluated numbers.

end Prolog.Arith;

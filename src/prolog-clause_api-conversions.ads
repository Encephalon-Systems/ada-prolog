with Prolog.Terms;

--  For the non-SPARK side of a compiled program: the wrappers that register
--  the SPARK clause code with the database.
package Prolog.Clause_API.Conversions with SPARK_Mode => Off is
   function To_API (X : Prolog.Terms.Cell) return Cell with Inline;
   function From_API (X : Cell) return Prolog.Terms.Cell with Inline;
end Prolog.Clause_API.Conversions;

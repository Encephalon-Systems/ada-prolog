package body Prolog.Clause_API.Conversions with SPARK_Mode => Off is
   function To_API (X : Prolog.Terms.Cell) return Cell is (Cell (X));
   function From_API (X : Cell) return Prolog.Terms.Cell is
     (Prolog.Terms.Cell (X));
end Prolog.Clause_API.Conversions;

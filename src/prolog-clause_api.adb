with Prolog.Runtime;

package body Prolog.Clause_API with SPARK_Mode => Off is

   package T renames Prolog.Terms;
   use type T.Tag;

   function Up (X : T.Cell) return Cell is (Cell (X)) with Inline;
   function Down (X : Cell) return T.Cell is (T.Cell (X)) with Inline;

   function Arity_Of (X : Cell) return Natural is
     (if X.T = T.Str then T.Arity (Down (X)) else 0);

   function Arg (X : Cell; I : Positive) return Cell is (Up (T.Arg (Down (X), I)));

   function Atom (K : Positive) return Cell is (Up (Prolog.Runtime.C (K)));
   function Int (N : LLI) return Cell is (Up (T.Mk_Int (N)));
   function Flt (F : Long_Float) return Cell is (Up (T.Mk_Float (F)));

   procedure New_Var (V : out Cell) is
   begin
      V := Up (T.New_Var);
   end New_Var;

   procedure Get_Atom (X : Cell; K : Positive; OK : out Boolean) is
   begin
      OK := Prolog.Runtime.Get_Atom (Down (X), Prolog.Runtime.A (K));
   end Get_Atom;

   procedure Get_Int (X : Cell; N : LLI; OK : out Boolean) is
   begin
      OK := Prolog.Runtime.Get_Int (Down (X), N);
   end Get_Int;

   procedure Get_Float (X : Cell; F : Long_Float; OK : out Boolean) is
   begin
      OK := Prolog.Runtime.Get_Float (Down (X), F);
   end Get_Float;

   procedure Get_Struct
     (X : Cell; K : Positive; N : Positive; S : out Cell; Mode : out Match_Mode)
   is
      R : T.Cell;
      M : Prolog.Runtime.Match_Mode;
   begin
      Prolog.Runtime.Get_Struct (Down (X), Prolog.Runtime.A (K), N, R, M);
      S := Up (R);
      Mode := (case M is
                  when Prolog.Runtime.No_Match => No_Match,
                  when Prolog.Runtime.Read => Read,
                  when Prolog.Runtime.Write => Write);
   end Get_Struct;

   procedure Set_Arg (S : Cell; I : Positive; V : Cell) is
   begin
      T.Set_Arg (Down (S), I, Down (V));
   end Set_Arg;

   procedure Unify (X, Y : Cell; OK : out Boolean) is
   begin
      OK := T.Unify (Down (X), Down (Y));
   end Unify;

   function Down_All (A : Cell_Array) return T.Cell_Array is
      R : T.Cell_Array (1 .. A'Length);
   begin
      for I in R'Range loop
         R (I) := Down (A (A'First + I - 1));
      end loop;
      return R;
   end Down_All;

   procedure Mk_Struct (K : Positive; Args : Cell_Array; R : out Cell) is
      S : constant T.Cell := T.New_Struct (Prolog.Runtime.A (K), Args'Length);
   begin
      for I in Args'Range loop
         T.Set_Arg (S, I - Args'First + 1, Down (Args (I)));
      end loop;
      R := Up (S);
   end Mk_Struct;

   procedure Mk_List (Items : Cell_Array; Tail : Cell; R : out Cell) is
   begin
      R := Up (T.Mk_List (Down_All (Items), Down (Tail)));
   end Mk_List;

end Prolog.Clause_API;

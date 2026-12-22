private with Prolog.Terms;

--  The operations compiled clause code uses (Prolog.Compiler), as a SPARK
--  interface. Generated clause code is written in SPARK against it, so
--  gnatprove can check every compiled program: no run-time errors, and in
--  particular every argument it reads or writes, Arg (S, I) and
--  Set_Arg (S, I, V), lies inside S's arity. In a release build Arg is a
--  raw heap read, so a compiler bug there would otherwise read or write a
--  neighbouring term without any error.
--
--  The body is not SPARK: it is the interpreter's heap, and these
--  contracts about it are TRUSTED, not proved:
--
--  * Arity_Of reads a structure's header, which never changes once
--    written (binding writes variable cells only, and the collector runs
--    between goals, never inside clause code), so it is declared with no
--    global state.
--  * Atom (K) reads the program's atom table, fixed when the program
--    starts.
--  * The postconditions of Get_Struct, Mk_Struct and New_Var.

package Prolog.Clause_API
  with SPARK_Mode, Abstract_State => Heap_State
is

   type Cell is private;
   Null_Cell : constant Cell;

   type Cell_Array is array (Positive range <>) of Cell;
   type Match_Mode is (No_Match, Read, Write);
   subtype LLI is Long_Long_Integer;

   function Arity_Of (X : Cell) return Natural with Global => null, Inline;
   --  The arity of a structure; 0 for anything else (no dereferencing).

   function Arg (X : Cell; I : Positive) return Cell
     with Global => Heap_State, Pre => I <= Arity_Of (X), Inline;

   function Atom (K : Positive) return Cell with Global => null, Inline;
   --  The program's atom number K.
   function Int (N : LLI) return Cell with Global => null, Inline;
   function Flt (F : Long_Float) return Cell with Global => null, Inline;

   procedure New_Var (V : out Cell)
     with Global => (In_Out => Heap_State), Post => Arity_Of (V) = 0, Inline;

   procedure Get_Atom (X : Cell; K : Positive; OK : out Boolean)
     with Global => (In_Out => Heap_State), Inline;
   procedure Get_Int (X : Cell; N : LLI; OK : out Boolean)
     with Global => (In_Out => Heap_State), Inline;
   procedure Get_Float (X : Cell; F : Long_Float; OK : out Boolean)
     with Global => (In_Out => Heap_State), Inline;
   --  Unify X with a constant, binding X if it is a variable.

   procedure Get_Struct
     (X : Cell; K : Positive; N : Positive; S : out Cell; Mode : out Match_Mode)
     with Global => (In_Out => Heap_State),
          Post   => (if Mode /= No_Match then Arity_Of (S) = N), Inline;
   --  Read: X is already atom K / N, with arguments Arg (S, I). Write: X
   --  was a variable, now bound to a new structure S whose arguments are
   --  fresh variables, to be set with Set_Arg. No_Match: fail.

   procedure Set_Arg (S : Cell; I : Positive; V : Cell)
     with Global => (In_Out => Heap_State), Pre => I <= Arity_Of (S), Inline;

   procedure Unify (X, Y : Cell; OK : out Boolean)
     with Global => (In_Out => Heap_State), Inline;

   procedure Mk_Struct (K : Positive; Args : Cell_Array; R : out Cell)
     with Global => (In_Out => Heap_State),
          Pre    => Args'Length >= 1,
          Post   => Arity_Of (R) = Args'Length, Inline;

   procedure Mk_List (Items : Cell_Array; Tail : Cell; R : out Cell)
     with Global => (In_Out => Heap_State);

private
   pragma SPARK_Mode (Off);
   type Cell is new Prolog.Terms.Cell;
   Null_Cell : constant Cell := (T => Prolog.Terms.Int, Ival => 0);
end Prolog.Clause_API;
